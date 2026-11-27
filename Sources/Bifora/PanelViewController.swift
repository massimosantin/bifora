import AppKit
import BiforaCore
import UniformTypeIdentifiers

@MainActor
protocol PanelDelegate: AnyObject {
    func panelDidBecomeActive(_ panel: PanelViewController)
    func panelCursorDidChange(_ panel: PanelViewController)
    func panelWantsSwitch(_ panel: PanelViewController)
    func panelDidNavigate(_ panel: PanelViewController)
    /// A key pressed in the file list, offered to the command line first.
    func panel(_ panel: PanelViewController, interceptKey event: NSEvent) -> Bool
    /// Return on a file that is inside an archive.
    func panel(_ panel: PanelViewController, openArchived item: FileItem)
    /// Files were dropped on the panel, to be copied or moved into `directory`.
    func panel(_ panel: PanelViewController, receivedDrop urls: [URL], into directory: URL, move: Bool)
}

/// One of the two file panels: path header, file list, status line.
final class PanelViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    weak var delegate: PanelDelegate?
    let table = FileTableView()

    private let header = PathHeaderView()
    private let footer = ElasticLabel(labelWithString: "")
    private let scrollView = NSScrollView()

    /// The directory shown. Inside an archive it is the URL of the archive
    /// followed by the path within it, which does not exist on disk.
    private(set) var currentURL: URL
    /// Set while the panel shows the contents of an archive.
    private(set) var archive: ArchiveLocation?
    /// Set while the panel shows a list of files found by a search instead
    /// of the content of a directory. The files are real, from anywhere
    /// under `currentURL`; the name of each is its path from there, which
    /// tells apart files of the same name in different folders.
    private(set) var results: [FileItem]?
    var isShowingResults: Bool { results != nil }
    private(set) var items: [FileItem] = []
    private(set) var sortOrder: FileSortOrder
    /// Names of the marked (multi-selected) items of the current directory.
    private var marked = Set<String>()
    /// Directory sizes computed on demand with Space, by name.
    private var computedSizes: [String: Int64] = [:]
    private var watcher: DirectoryWatcher?
    /// Where the directory is in a git repository, and who reads the state
    /// of that repository; nil outside one and in archives.
    private var gitLocation: GitLocation?
    private var gitMonitor: GitRepositoryMonitor?
    /// True while the result list is the one of the files git sees
    /// changed, which follows the repository.
    private(set) var showsGitChanges = false
    private static let gitColumn = NSUserInterfaceItemIdentifier("git")
    private var backStack: [URL] = []
    private var forwardStack: [URL] = []

    var showHidden: Bool {
        didSet { if showHidden != oldValue, isViewLoaded { refresh() } }
    }

    var isActive = false {
        didSet { header.isActive = isActive }
    }

    init(startURL: URL, sortOrder: FileSortOrder, showHidden: Bool) {
        self.currentURL = startURL
        self.sortOrder = sortOrder
        self.showHidden = showHidden
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - View setup

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))

        header.translatesAutoresizingMaskIntoConstraints = false
        header.onClick = { [weak self] in self?.focus() }

        table.panel = self
        table.dataSource = self
        table.delegate = self
        table.style = .fullWidth
        table.rowHeight = 20
        table.intercellSpacing = NSSize(width: 8, height: 0)
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = false
        table.allowsColumnReordering = false
        table.allowsTypeSelect = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.target = self
        table.doubleAction = #selector(rowDoubleClicked(_:))
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: false)
        table.draggingDestinationFeedbackStyle = .regular
        addColumn(.name, title: L("Nome"), width: 280, minWidth: 120, resizes: true)
        // Shown only inside a git repository; it cannot be sorted by.
        let gitColumn = NSTableColumn(identifier: Self.gitColumn)
        gitColumn.title = "Git"
        gitColumn.headerToolTip = L("Stato del file nel repository git")
        gitColumn.width = 26
        gitColumn.minWidth = 26
        gitColumn.maxWidth = 40
        gitColumn.headerCell.alignment = .center
        gitColumn.resizingMask = [.userResizingMask]
        gitColumn.isHidden = true
        table.addTableColumn(gitColumn)
        addColumn(.ext, title: L("Est."), width: 56, minWidth: 36)
        addColumn(.size, title: L("Dimensione"), width: 86, minWidth: 60, alignment: .right)
        addColumn(.date, title: L("Data"), width: 126, minWidth: 80)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.font = .systemFont(ofSize: 11)
        footer.textColor = .secondaryLabelColor
        footer.lineBreakMode = .byTruncatingTail

        root.addSubview(header)
        root.addSubview(scrollView)
        root.addSubview(footer)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            footer.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 3),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -3),

            root.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
        ])
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        table.sortDescriptors = [NSSortDescriptor(key: sortOrder.key.rawValue, ascending: sortOrder.ascending)]
        // A remembered directory may be gone (deleted, disk not mounted):
        // open the nearest ancestor that can still be read.
        var url = currentURL
        while !navigate(to: url, recordHistory: false, presentErrors: false), url.path != "/" {
            url = url.deletingLastPathComponent()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(gitPreferenceChanged(_:)), name: Preferences.gitDidChange, object: nil)
    }

    /// A real directory for whatever needs one (running commands, opening
    /// a terminal): inside an archive, the directory the archive is in.
    var workingDirectory: URL {
        archive?.archive.deletingLastPathComponent() ?? currentURL
    }

    /// Short name shown on the tab of this panel.
    var tabTitle: String {
        if results != nil { return showsGitChanges ? L("Modifiche") : L("Risultati") }
        return currentURL.path == "/" ? "/" : currentURL.lastPathComponent
    }

    private func addColumn(
        _ key: SortKey, title: String, width: CGFloat, minWidth: CGFloat,
        alignment: NSTextAlignment = .left, resizes: Bool = false
    ) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key.rawValue))
        column.title = title
        column.width = width
        column.minWidth = minWidth
        column.headerCell.alignment = alignment
        column.sortDescriptorPrototype = NSSortDescriptor(key: key.rawValue, ascending: true)
        column.resizingMask = resizes ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
        table.addTableColumn(column)
    }

    func focus() {
        view.window?.makeFirstResponder(table)
    }

    func tableDidBecomeFirstResponder() {
        delegate?.panelDidBecomeActive(self)
    }

    // MARK: - Navigation

    private func loadItems(_ url: URL) throws -> [FileItem] {
        let unsorted = try Archive.locate(url).map { try Archive.items(at: $0, showHidden: showHidden) }
            ?? DirectoryLoader.load(url, showHidden: showHidden)
        var list = DirectoryLoader.sort(unsorted, by: sortOrder)
        if url.path != "/" { list.insert(.parentEntry(of: url), at: 0) }
        return list
    }

    /// Shows `url` in this panel. Returns false (leaving the panel unchanged)
    /// when the directory cannot be read.
    @discardableResult
    func navigate(
        to url: URL, cursorOn name: String? = nil,
        recordHistory: Bool = true, presentErrors: Bool = true
    ) -> Bool {
        let target = url.standardizedFileURL
        let list: [FileItem]
        do {
            list = try loadItems(target)
        } catch {
            if presentErrors { Prompt.error(error) }
            return false
        }
        if recordHistory && target.path != currentURL.path {
            backStack.append(currentURL)
            forwardStack.removeAll()
        }
        currentURL = target
        archive = Archive.locate(target)
        results = nil
        showsGitChanges = false
        items = list
        marked.removeAll()
        computedSizes.removeAll()
        trackGit(readAgain: false)
        table.reloadData()
        restoreCursor(name: name, fallbackRow: 0)
        header.path = (target.path as NSString).abbreviatingWithTildeInPath
        updateFooter()
        watcher = DirectoryWatcher(url: target) { [weak self] in self?.refresh() }
        delegate?.panelDidNavigate(self)
        delegate?.panelCursorDidChange(self)
        return true
    }

    /// Shows the files found by a search under `root` as the list of this
    /// panel. Every command then works on them as on the files of a
    /// directory; ".." goes back to `root`.
    func showResults(_ found: [FileItem], in root: URL) {
        showList(found, in: root, gitChanges: false)
    }

    /// Names the files of a list by their path from `base`.
    private func listed(_ found: [FileItem], under base: URL) -> [FileItem] {
        let prefix = base.path == "/" ? "/" : base.path + "/"
        return found.map { item -> FileItem in
            let path = item.url.standardizedFileURL.path
            return FileItem(
                url: item.url, name: path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path,
                isDirectory: item.isDirectory, isPackage: item.isPackage, isSymlink: item.isSymlink,
                isHidden: item.isHidden, size: item.size, modified: item.modified)
        }
    }

    private func showList(_ found: [FileItem], in root: URL, gitChanges: Bool) {
        let base = root.standardizedFileURL
        let rows = listed(found, under: base)
        backStack.append(currentURL)
        forwardStack.removeAll()
        currentURL = base
        archive = nil
        results = rows
        showsGitChanges = gitChanges
        marked.removeAll()
        computedSizes.removeAll()
        watcher = nil
        items = resultRows(rows)
        trackGit(readAgain: false)
        table.reloadData()
        restoreCursor(name: nil, fallbackRow: items.count > 1 ? 1 : 0)
        // The note goes last: a long path is cut at its start.
        let shown = (base.path as NSString).abbreviatingWithTildeInPath
        header.path = gitChanges ? L("%@ — file modificati", shown) : L("%@ — risultati della ricerca", shown)
        updateFooter()
        delegate?.panelDidNavigate(self)
        delegate?.panelCursorDidChange(self)
    }

    /// The rows of a result list: ".." (back to the directory), then the files.
    private func resultRows(_ list: [FileItem]) -> [FileItem] {
        [FileItem(url: currentURL, name: "..", isDirectory: true, isParentEntry: true)]
            + DirectoryLoader.sort(list, by: sortOrder)
    }

    /// Looks again at the files of a result list: those gone are dropped,
    /// sizes and dates brought up to date.
    private func reloadResults(_ list: [FileItem], cursorOn name: String?) {
        let fm = FileManager.default
        let current = list.compactMap { item -> FileItem? in
            guard let attributes = try? fm.attributesOfItem(atPath: item.url.path) else { return nil }
            return FileItem(
                url: item.url, name: item.name, isDirectory: item.isDirectory, isPackage: item.isPackage,
                isSymlink: item.isSymlink, isHidden: item.isHidden,
                size: item.isDirectory ? 0 : (attributes[.size] as? NSNumber)?.int64Value ?? item.size,
                modified: attributes[.modificationDate] as? Date ?? item.modified)
        }
        results = current
        show(resultRows(current), cursorOn: name)
    }

    /// The name to put the cursor on after `old` was renamed to `new`. In a
    /// result list the entry is renamed too, or it would drop out as gone.
    func noteRenamed(from old: URL, to new: URL) -> String {
        guard let list = results, let index = list.firstIndex(where: { $0.url == old }) else {
            return new.lastPathComponent
        }
        let item = list[index]
        let folder = item.name.contains("/") ? (item.name as NSString).deletingLastPathComponent + "/" : ""
        let renamed = FileItem(
            url: new, name: folder + new.lastPathComponent, isDirectory: item.isDirectory,
            isPackage: item.isPackage, isSymlink: item.isSymlink, isHidden: item.isHidden,
            size: item.size, modified: item.modified)
        results?[index] = renamed
        return renamed.name
    }

    /// Reloads the current directory keeping cursor and marks where possible.
    /// Does nothing for a tab that has never been shown.
    func refresh(cursorOn name: String? = nil) {
        guard isViewLoaded else { return }
        var url = currentURL
        while url.path != "/" && !Self.isDirectory(url) && Archive.locate(url) == nil {
            url = url.deletingLastPathComponent()
        }
        if url.path != currentURL.path {
            // The directory was removed or renamed: fall back to the nearest ancestor.
            navigate(to: url, recordHistory: false, presentErrors: false)
            return
        }
        // A command may have changed the repository, or made one.
        trackGit(readAgain: true)
        if let results {
            reloadResults(gitChangeItems() ?? results, cursorOn: name)
            return
        }
        guard let list = try? loadItems(url) else { return }
        show(list, cursorOn: name)
    }

    // MARK: - Git

    /// The state of the repository the directory is in; nil outside one,
    /// and until git has answered.
    var gitStatus: GitStatus? { gitMonitor?.status }

    /// Finds the repository of the directory shown and takes its state
    /// from the monitor of that repository. The caller reloads the rows.
    private func trackGit(readAgain: Bool) {
        let wanted = archive == nil && Preferences.shared.showsGitStatus && Git.executable != nil
        let location = wanted ? Git.locate(currentURL) : nil
        gitLocation = location
        if location?.root != gitMonitor?.root {
            let center = NotificationCenter.default
            if let gitMonitor {
                center.removeObserver(self, name: GitRepositoryMonitor.didChange, object: gitMonitor)
            }
            gitMonitor = location.map { GitRepositoryMonitor.monitor(for: $0) }
            if let gitMonitor {
                center.addObserver(
                    self, selector: #selector(gitStatusChanged(_:)),
                    name: GitRepositoryMonitor.didChange, object: gitMonitor)
            }
        } else if readAgain {
            gitMonitor?.refresh()
        }
        showGitStatus()
    }

    /// Shows or hides the Git column and the branch in the header.
    private func showGitStatus() {
        let status = gitStatus
        if let column = table.tableColumn(withIdentifier: Self.gitColumn), column.isHidden != (status == nil) {
            column.isHidden = status == nil
            // The name column takes or gives back the room.
            table.sizeToFit()
        }
        if let status, let root = gitLocation?.root {
            header.git = (GitText.summary(status), GitText.details(status, root: root))
        } else {
            header.git = nil
        }
    }

    /// What git says about a row. In a result list too: the name of a row
    /// is its path from the directory shown.
    func gitState(of item: FileItem) -> GitRowState? {
        guard !item.isParentEntry, let location = gitLocation, let index = gitMonitor?.index else { return nil }
        return index.state(of: location.prefix + item.name)
    }

    @objc private func gitStatusChanged(_ notification: Notification) {
        showGitStatus()
        if showsGitChanges, let changed = gitChangeItems() {
            // The list is the changes themselves: it follows them.
            reloadResults(changed, cursorOn: nil)
            return
        }
        // Only the cells: cursor, marks and scroll position stay.
        table.reloadData(
            forRowIndexes: IndexSet(integersIn: 0..<items.count),
            columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
    }

    @objc private func gitPreferenceChanged(_ notification: Notification) {
        refresh()
    }

    /// Asks for the state of the repository again, after a command that changed it.
    func refreshGit() {
        gitMonitor?.refresh()
    }

    /// The root of the repository the panel is in, once its state is known.
    var gitRoot: URL? {
        gitStatus == nil ? nil : gitLocation?.root
    }

    /// The directory shown as a path of the repository: empty at the root.
    var gitDirectoryPath: String {
        String((gitLocation?.prefix ?? "").dropLast())
    }

    /// What a git command applies to: the marked rows, or else the one
    /// under the cursor, as paths of the repository with their state.
    func gitTargets() -> [(path: String, state: GitRowState?)] {
        guard let location = gitLocation else { return [] }
        var chosen = items.filter { marked.contains($0.name) }
        if chosen.isEmpty, let item = cursorItem, !item.isParentEntry { chosen = [item] }
        return chosen.map { (location.prefix + $0.name, gitState(of: $0)) }
    }

    /// The files git sees changed, as rows of a result list; nil when the
    /// list shown is not that one. Deleted files have no row.
    private func gitChangeItems() -> [FileItem]? {
        guard showsGitChanges, let status = gitStatus, let root = gitLocation?.root else { return nil }
        return listed(Self.changedItems(status, root: root), under: root.standardizedFileURL)
    }

    private static func changedItems(_ status: GitStatus, root: URL) -> [FileItem] {
        let fm = FileManager.default
        return status.entries.compactMap { entry -> FileItem? in
            guard entry.state != .ignored else { return nil }
            let url = root.appendingPathComponent(entry.path)
            guard let attributes = try? fm.attributesOfItem(atPath: url.path) else { return nil }
            let isDirectory = attributes[.type] as? FileAttributeType == .typeDirectory
            return FileItem(
                url: url, name: url.lastPathComponent, isDirectory: isDirectory,
                isHidden: url.lastPathComponent.hasPrefix("."),
                size: isDirectory ? 0 : (attributes[.size] as? NSNumber)?.int64Value ?? 0,
                modified: attributes[.modificationDate] as? Date)
        }
    }

    /// Shows every changed file of the repository as the list of this
    /// panel, to mark, stage and compare them from one place. Returns
    /// false outside a repository.
    @discardableResult
    func showGitChanges() -> Bool {
        guard let status = gitStatus, let root = gitLocation?.root else { return false }
        showList(Self.changedItems(status, root: root), in: root, gitChanges: true)
        return true
    }

    private func isIgnoredByGit(_ item: FileItem) -> Bool {
        gitState(of: item) == .entry(.ignored)
    }

    #if DEBUG
    /// For the scripted checks: the branch line of the header, then one
    /// line per row that has a git mark.
    func debugGit() -> String {
        guard let status = gitStatus else { return "git: -" }
        var lines = ["git: " + GitText.summary(status) + (showsGitChanges ? " (changes)" : "")]
        for item in items where !item.isParentEntry {
            guard let state = gitState(of: item) else { continue }
            let mark = state == .entry(.ignored) ? "(ignored)" : GitText.badge(state).string
            lines.append("  \(mark)\t\(item.name)\t\(GitText.description(state))")
        }
        return lines.joined(separator: "\n")
    }
    #endif

    /// Replaces the rows keeping cursor, marks and computed sizes where possible.
    private func show(_ list: [FileItem], cursorOn name: String?) {
        let cursorName = name ?? cursorItem?.name
        let row = table.selectedRow
        items = list
        let names = Set(list.map(\.name))
        marked.formIntersection(names)
        computedSizes = computedSizes.filter { names.contains($0.key) }
        table.reloadData()
        restoreCursor(name: cursorName, fallbackRow: row)
        updateFooter()
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var flag: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &flag) && flag.boolValue
    }

    func goParent() {
        if results != nil {
            // Out of the result list, into the directory that was searched.
            navigate(to: currentURL)
            return
        }
        guard currentURL.path != "/" else { return }
        navigate(to: currentURL.deletingLastPathComponent(), cursorOn: currentURL.lastPathComponent)
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        let here = currentURL
        if navigate(to: previous, cursorOn: here.lastPathComponent, recordHistory: false) {
            forwardStack.append(here)
        }
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        let here = currentURL
        if navigate(to: next, recordHistory: false) {
            backStack.append(here)
        }
    }

    /// Enter on the cursor: enter a directory or an archive, or open a file
    /// with its default app. With `enterPackages` (Ctrl+PgDn) packages are
    /// entered too, and any file is tried as an archive: many formats (docx,
    /// epub, ipa…) are archives under another name.
    func openCursorItem(enterPackages: Bool = false) {
        guard let item = cursorItem else { return }
        if item.isParentEntry {
            goParent()
        } else if item.isNavigable || (enterPackages && item.isDirectory) {
            navigate(to: item.url)
        } else if archive != nil {
            delegate?.panel(self, openArchived: item)
        } else if Archive.isArchiveName(item.name) {
            navigate(to: item.url)
        } else if enterPackages {
            if !navigate(to: item.url, presentErrors: false) { NSSound.beep() }
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    @objc private func rowDoubleClicked(_ sender: Any?) {
        guard table.clickedRow >= 0 else { return }
        openCursorItem()
    }

    // MARK: - Cursor and marks

    var cursorItem: FileItem? {
        let row = table.selectedRow
        return items.indices.contains(row) ? items[row] : nil
    }

    func setCursor(_ row: Int) {
        guard !items.isEmpty else { return }
        let clamped = max(0, min(row, items.count - 1))
        table.selectRowIndexes(IndexSet(integer: clamped), byExtendingSelection: false)
        table.scrollRowToVisible(clamped)
    }

    private func restoreCursor(name: String?, fallbackRow: Int) {
        let row = name.flatMap { wanted in items.firstIndex { $0.name == wanted } } ?? fallbackRow
        setCursor(row)
    }

    /// What a command applies to: the marked items, or else the one under the cursor.
    func targets() -> [URL] {
        if !marked.isEmpty {
            return items.filter { marked.contains($0.name) }.map(\.url)
        }
        if let item = cursorItem, !item.isParentEntry { return [item.url] }
        return []
    }

    var hasMarks: Bool { !marked.isEmpty }

    func toggleMark(at row: Int, advance: Int) {
        guard items.indices.contains(row) else { return }
        let item = items[row]
        if !item.isParentEntry {
            if marked.contains(item.name) { marked.remove(item.name) } else { marked.insert(item.name) }
            reloadRow(row)
            updateFooter()
        }
        if advance != 0 { setCursor(row + advance) }
    }

    func markAll() {
        setMarks(Set(items.filter { !$0.isParentEntry }.map(\.name)))
    }

    func clearMarks() {
        setMarks([])
    }

    func invertMarks() {
        let all = Set(items.filter { !$0.isParentEntry }.map(\.name))
        setMarks(all.subtracting(marked))
    }

    /// Adds to (or removes from) the marks every item matching a wildcard pattern.
    func mark(matching pattern: String, select: Bool) {
        let matching = Set(items
            .filter { !$0.isParentEntry && Wildcard.matches($0.name, pattern: pattern) }
            .map(\.name))
        setMarks(select ? marked.union(matching) : marked.subtracting(matching))
    }

    private func setMarks(_ names: Set<String>) {
        marked = names
        let row = table.selectedRow
        table.reloadData()
        setCursor(row)
        updateFooter()
    }

    private func reloadRow(_ row: Int) {
        table.reloadData(
            forRowIndexes: IndexSet(integer: row),
            columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
    }

    private func computeSize(of item: FileItem) {
        let url = item.url
        let name = item.name
        if let location = archive {
            // Inside an archive the listing already has every size.
            guard let listing = try? Archive.list(location.archive),
                  let row = items.firstIndex(where: { $0.name == name }) else { return }
            let path = location.innerPath.isEmpty ? name : location.innerPath + "/" + name
            computedSizes[name] = listing.treeSize(of: path)
            reloadRow(row)
            updateFooter()
            return
        }
        let directory = currentURL.path
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let size = FileOperation.treeSize(url)
            DispatchQueue.main.async {
                guard let self, self.currentURL.path == directory,
                      let row = self.items.firstIndex(where: { $0.name == name }) else { return }
                self.computedSizes[name] = size
                self.reloadRow(row)
                self.updateFooter()
            }
        }
    }

    // MARK: - Sorting

    func setSort(_ key: SortKey) {
        let ascending = key == sortOrder.key ? !sortOrder.ascending : true
        table.sortDescriptors = [NSSortDescriptor(key: key.rawValue, ascending: ascending)]
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = tableView.sortDescriptors.first,
              let key = descriptor.key.flatMap(SortKey.init(rawValue:)) else { return }
        sortOrder = FileSortOrder(key: key, ascending: descriptor.ascending)
        guard !items.isEmpty else { return }
        let cursorName = cursorItem?.name
        let parent = items.first { $0.isParentEntry }
        items = (parent.map { [$0] } ?? [])
            + DirectoryLoader.sort(items.filter { !$0.isParentEntry }, by: sortOrder)
        table.reloadData()
        restoreCursor(name: cursorName, fallbackRow: 0)
    }

    // MARK: - Keyboard

    /// The keys of the file list. Returns false to let the table handle the
    /// event (arrows, type-to-select).
    func handleKeyDown(_ event: NSEvent) -> Bool {
        if delegate?.panel(self, interceptKey: event) == true { return true }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.keyCode
        let row = table.selectedRow

        if modifiers.isEmpty {
            switch key {
            case Key.returnKey, Key.keypadEnter:
                openCursorItem()
            case Key.backspace:
                goParent()
            case Key.tab:
                delegate?.panelWantsSwitch(self)
            case Key.space:
                toggleMark(at: row, advance: 0)
                if let item = cursorItem, item.isDirectory, !item.isParentEntry { computeSize(of: item) }
            case Key.insert:
                toggleMark(at: row, advance: 1)
            case Key.home:
                setCursor(0)
            case Key.end:
                setCursor(items.count - 1)
            case Key.pageUp:
                setCursor(row - rowsPerPage)
            case Key.pageDown:
                setCursor(row + rowsPerPage)
            case Key.keypadPlus:
                send(#selector(MainWindowController.markGroup(_:)))
            case Key.keypadMinus:
                send(#selector(MainWindowController.unmarkGroup(_:)))
            case Key.keypadMultiply:
                send(#selector(MainWindowController.invertMarks(_:)))
            case Key.f2:
                send(#selector(MainWindowController.refresh(_:)))
            case Key.f3:
                send(#selector(MainWindowController.viewFile(_:)))
            case Key.f4:
                send(#selector(MainWindowController.editFile(_:)))
            case Key.f5:
                send(#selector(MainWindowController.copyFiles(_:)))
            case Key.f6:
                send(#selector(MainWindowController.moveFiles(_:)))
            case Key.f7:
                send(#selector(MainWindowController.newFolder(_:)))
            case Key.f8, Key.forwardDelete:
                send(#selector(MainWindowController.trashFiles(_:)))
            default:
                return false
            }
            return true
        }

        if modifiers == .shift {
            switch key {
            case Key.down:
                toggleMark(at: row, advance: 1)
            case Key.up:
                toggleMark(at: row, advance: -1)
            case Key.tab:
                delegate?.panelWantsSwitch(self)
            case Key.f6:
                send(#selector(MainWindowController.renameFile(_:)))
            case Key.f8, Key.forwardDelete:
                send(#selector(MainWindowController.deleteFiles(_:)))
            default:
                return false
            }
            return true
        }

        if modifiers == [.control, .shift], key == Key.tab {
            send(#selector(MainWindowController.previousPanelTab(_:)))
            return true
        }

        if modifiers == .control {
            switch key {
            case Key.tab:
                send(#selector(MainWindowController.nextPanelTab(_:)))
            case Key.pageUp:
                goParent()
            case Key.pageDown:
                openCursorItem(enterPackages: true)
            default:
                return false
            }
            return true
        }

        if modifiers == .option {
            switch key {
            case Key.f5:
                send(#selector(MainWindowController.packFiles(_:)))
            case Key.f7:
                send(#selector(MainWindowController.findFiles(_:)))
            case Key.f9:
                send(#selector(MainWindowController.unpackFiles(_:)))
            default:
                return false
            }
            return true
        }
        return false
    }

    private var rowsPerPage: Int {
        let rowHeight = table.rowHeight + table.intercellSpacing.height
        return max(1, Int(scrollView.contentView.bounds.height / rowHeight) - 1)
    }

    private func send(_ action: Selector) {
        NSApp.sendAction(action, to: nil, from: table)
    }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        let entries: [(String, Selector)?] = [
            (L("Apri"), #selector(MainWindowController.openItem(_:))),
            (L("Apri in una nuova scheda"), #selector(MainWindowController.openInNewTab(_:))),
            (L("Visualizza"), #selector(MainWindowController.viewFile(_:))),
            (L("Modifica"), #selector(MainWindowController.editFile(_:))),
            nil,
            (L("Copia…"), #selector(MainWindowController.copyFiles(_:))),
            (L("Sposta/Rinomina…"), #selector(MainWindowController.moveFiles(_:))),
            (L("Rinomina…"), #selector(MainWindowController.renameFile(_:))),
            (L("Sposta nel Cestino"), #selector(MainWindowController.trashFiles(_:))),
            nil,
            (L("Comprimi…"), #selector(MainWindowController.packFiles(_:))),
            (L("Estrai…"), #selector(MainWindowController.unpackFiles(_:))),
            nil,
            (L("Nuova cartella…"), #selector(MainWindowController.newFolder(_:))),
            (L("Mostra nel Finder"), #selector(MainWindowController.revealInFinder(_:))),
            (L("Copia percorso"), #selector(MainWindowController.copyPath(_:))),
        ]
        for entry in entries {
            if let (title, action) = entry {
                menu.addItem(NSMenuItem(title: title, action: action, keyEquivalent: ""))
            } else {
                menu.addItem(.separator())
            }
        }
        return menu
    }

    // MARK: - Drag and drop

    private static let fileURLsOnly: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    /// Rows can be dragged to the other panel or to other apps. Files in
    /// an archive cannot: they are not on disk yet.
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard archive == nil, items.indices.contains(row), !items[row].isParentEntry else { return nil }
        return items[row].url as NSURL
    }

    /// The list has a single cursor row, so the table drags one file.
    /// Dragging a marked file takes all the marked ones along.
    func tableView(
        _ tableView: NSTableView, draggingSession session: NSDraggingSession,
        willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet
    ) {
        guard let row = rowIndexes.first, items.indices.contains(row),
              marked.contains(items[row].name), marked.count > 1 else { return }
        session.draggingPasteboard.clearContents()
        session.draggingPasteboard.writeObjects(targets() as [NSURL])
    }

    /// Where a drop on `row` would land: that row if it is a folder, else
    /// the directory shown. Nil when the drop makes no sense there.
    func dropDirectory(for urls: [URL], onRow row: Int?) -> URL? {
        // Neither an archive nor a result list is a place to put files in.
        guard archive == nil, results == nil, !urls.isEmpty else { return nil }
        if let row, items.indices.contains(row), items[row].isNavigable {
            let folder = items[row].url.standardizedFileURL
            // Not onto itself, nor where it already is.
            let pointless = urls.contains {
                $0.standardizedFileURL.path == folder.path
                    || $0.deletingLastPathComponent().standardizedFileURL.path == folder.path
            }
            return pointless ? nil : folder
        }
        let alreadyHere = urls.allSatisfy {
            $0.deletingLastPathComponent().standardizedFileURL.path == currentURL.path
        }
        return alreadyHere ? nil : currentURL
    }

    /// Copy unless the user asks to move with Command, as in the Finder.
    private func dropOperation(_ info: NSDraggingInfo) -> NSDragOperation {
        let mask = info.draggingSourceOperationMask
        if mask.contains(.copy) { return .copy }
        if mask.contains(.move) || mask.contains(.generic) { return .move }
        return []
    }

    private func droppedURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: Self.fileURLsOnly) as? [URL] ?? []
    }

    func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo,
        proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        let urls = droppedURLs(info)
        let operation = self.dropOperation(info)
        guard !operation.isEmpty else { return [] }
        if dropOperation == .on, items.indices.contains(row), items[row].isNavigable {
            if dropDirectory(for: urls, onRow: row) != nil { return operation }
        }
        // Anywhere else means "into this directory": light up the whole list.
        guard dropDirectory(for: urls, onRow: nil) != nil else { return [] }
        tableView.setDropRow(-1, dropOperation: .on)
        return operation
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
        row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        performDrop(
            of: droppedURLs(info), onRow: dropOperation == .on && row >= 0 ? row : nil,
            move: self.dropOperation(info) == .move)
    }

    /// Starts the copy or move of dropped files. It runs once the drag is
    /// over, so that its dialogs do not appear in the middle of it.
    @discardableResult
    func performDrop(of urls: [URL], onRow row: Int?, move: Bool) -> Bool {
        guard let directory = dropDirectory(for: urls, onRow: row) else { return false }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.focus()
            self.delegate?.panel(self, receivedDrop: urls, into: directory, move: move)
        }
        return true
    }

    // MARK: - Table data

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        CursorRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, items.indices.contains(row) else { return nil }
        let item = items[row]
        if column.identifier == Self.gitColumn {
            let cell = tableView.makeView(withIdentifier: column.identifier, owner: nil) as? FileCellView
                ?? FileCellView(identifier: column.identifier, showsIcon: false, alignment: .center)
            let state = gitState(of: item)
            cell.textField?.attributedStringValue = GitText.badge(state)
            cell.toolTip = state.map { GitText.description($0) }
            return cell
        }
        guard let key = SortKey(rawValue: column.identifier.rawValue) else { return nil }
        // Files git ignores are dimmed like the hidden ones.
        let dimmed = item.isHidden || isIgnoredByGit(item)
        let cell = tableView.makeView(withIdentifier: column.identifier, owner: nil) as? FileCellView
            ?? FileCellView(
                identifier: column.identifier,
                showsIcon: key == .name,
                alignment: key == .size ? .right : .left)

        let text: String
        switch key {
        case .name:
            text = nameParts(of: item).base
            cell.imageView?.image = icon(for: item)
            cell.imageView?.alphaValue = dimmed ? 0.5 : 1
        case .ext:
            text = nameParts(of: item).ext
        case .size:
            text = sizeText(for: item)
        case .date:
            text = item.isParentEntry ? "" : (item.modified.map { Format.date($0) } ?? "")
        }
        cell.textField?.stringValue = text
        if marked.contains(item.name) {
            cell.textField?.textColor = .systemRed
        } else {
            cell.textField?.textColor = dimmed ? .secondaryLabelColor : .labelColor
        }
        return cell
    }

    /// Name and extension as shown. In a result list the name carries the
    /// folder: only its last part can have an extension.
    private func nameParts(of item: FileItem) -> (base: String, ext: String) {
        guard results != nil, !item.isParentEntry, let slash = item.name.lastIndex(of: "/") else {
            return (item.baseName, item.ext)
        }
        let leaf = FileItem(
            url: item.url, name: String(item.name[item.name.index(after: slash)...]),
            isDirectory: item.isDirectory, isPackage: item.isPackage)
        return (String(item.name[...slash]) + leaf.baseName, leaf.ext)
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        guard items.indices.contains(row), !items[row].isParentEntry else { return nil }
        return items[row].name
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        delegate?.panelCursorDidChange(self)
    }

    private func icon(for item: FileItem) -> NSImage? {
        if item.isParentEntry { return NSImage(named: NSImage.folderName) }
        if archive != nil {
            // Nothing on disk to ask: go by the kind of name.
            if item.isDirectory { return NSImage(named: NSImage.folderName) }
            return NSWorkspace.shared.icon(for: UTType(filenameExtension: item.ext) ?? .data)
        }
        return NSWorkspace.shared.icon(forFile: item.url.path)
    }

    private func sizeText(for item: FileItem) -> String {
        if item.isParentEntry { return "" }
        if item.isDirectory {
            if let size = computedSizes[item.name] { return Format.columnSize(size) }
            return item.isPackage ? "<PKG>" : "<DIR>"
        }
        return Format.columnSize(item.size)
    }

    private func size(of item: FileItem) -> Int64 {
        item.isDirectory ? (computedSizes[item.name] ?? 0) : item.size
    }

    private func updateFooter() {
        let entries = items.filter { !$0.isParentEntry }
        let total = entries.reduce(Int64(0)) { $0 + size(of: $1) }
        var text: String
        if marked.isEmpty {
            let folders = entries.filter(\.isNavigable).count
            text = L("%d file, %d cartelle — %@", entries.count - folders, folders, Format.bytes(total))
        } else {
            let selection = entries.filter { marked.contains($0.name) }
            let selectedSize = selection.reduce(Int64(0)) { $0 + size(of: $1) }
            text = L(
                "Selezionati %d di %d — %@ di %@", selection.count, entries.count,
                Format.bytes(selectedSize), Format.bytes(total))
        }
        let values = try? currentURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage {
            text += "  ·  " + L("%@ liberi", Format.roundedBytes(free))
        }
        footer.stringValue = text
    }
}
