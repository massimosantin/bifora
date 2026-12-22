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
final class PanelViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    weak var delegate: PanelDelegate?
    let table = FileTableView()
    /// The side of the window: the panel shows the columns chosen for it.
    let side: PanelSide
    /// The columns shown, as the settings of the side say.
    private var columns: ColumnLayout
    /// True while the columns of the table are being arranged as `columns`
    /// say, so that their moves and widths are not taken as the user's.
    private var arrangingColumns = false
    /// The columns whose details the rows were read with.
    private var detailsRead: Set<SortKey> = []

    private let header = PathHeaderView()
    private let footer = ElasticLabel(labelWithString: "")
    private let scrollView = NSScrollView()

    /// The directory shown. Inside an archive it is the URL of the archive
    /// followed by the path within it, which does not exist on disk.
    private(set) var currentURL: URL {
        didSet {
            guard currentURL != oldValue else { return }
            cloudShown = [:]
            cloudFolders = [:]
        }
    }
    /// Set while the panel shows the contents of an archive.
    private(set) var archive: ArchiveLocation?
    /// Set while the panel shows a folder of an SFTP server: `currentURL`
    /// is then its `sftp://` address and every row is on the server.
    private(set) var remote: RemoteLocation?
    var isRemote: Bool { remote != nil }
    /// Tells apart the answers of two remote listings.
    private var remoteToken = 0
    /// Set while the panel shows a list of files found by a search instead
    /// of the content of a directory. The files are real, from anywhere
    /// under `currentURL`; the name of each is its path from there, which
    /// tells apart files of the same name in different folders.
    private(set) var results: [FileItem]?
    var isShowingResults: Bool { results != nil }
    /// The rows shown: those of the folder that pass the quick filter.
    private(set) var items: [FileItem] = []
    /// Every row of the folder, whatever the quick filter.
    private var allItems: [FileItem] = []

    /// While the list is what differs from a branch or a commit: the
    /// repository and the name given.
    var comparison: (root: URL, ref: String)?

    /// Git → Compare with Branch or Commit: the files that differ from
    /// `ref`, as the list of this panel.
    func showComparison(_ found: [FileItem], in root: URL, ref: String) {
        showList(found, in: root, gitChanges: false)
        comparison = (root.standardizedFileURL, ref)
        header.path = L("%1$@ — rispetto a %2$@", (root.path as NSString).abbreviatingWithTildeInPath, ref)
    }

    /// What the quick filter keeps (see `QuickFilter`); empty for all.
    private(set) var quickFilter = ""
    let filterField = NSSearchField()
    private let filterBar = NSView()
    private var filterBarHeight: NSLayoutConstraint?

    /// The rows of a new list, through the quick filter.
    private func setRows(_ list: [FileItem]) {
        allItems = list
        items = quickFilter.isEmpty ? list : list.filter { $0.isParentEntry || QuickFilter.matches($0.name, filter: quickFilter) }
    }
    private(set) var sortOrder: FileSortOrder
    /// Names of the marked (multi-selected) items of the current directory.
    private var marked = Set<String>()
    /// Directory sizes computed on demand with Space, by name.
    private var computedSizes: [String: Int64] = [:]
    private var watcher: DirectoryWatcher?
    /// Where the directory is in a git repository, and who reads the state
    /// of that repository; nil outside one and in archives.
    private(set) var gitLocation: GitLocation?
    private var gitMonitor: GitRepositoryMonitor?
    /// True while the result list is the one of the files git sees
    /// changed, which follows the repository.
    private(set) var showsGitChanges = false
    /// Set while the list is the history of a repository: its rows are
    /// commits, not files, and no file command applies to them.
    private(set) var history: GitHistoryRequest?
    var isShowingHistory: Bool { history != nil }
    /// The commits listed, by the name of their row.
    private var commits: [String: GitCommit] = [:]
    /// Tells apart the answers of two requests for a history.
    private var historyToken = 0
    /// The head of the repository when the history was read.
    private var historyHead: String?
    /// The commit opened from a history, to go back to it with "..".
    private var openedCommit: (archive: URL, request: GitHistoryRequest, row: String)?
    /// Set while the panel shows the copy of an archive taken from a
    /// server: ".." at its top goes back to the server's folder, and the
    /// copy is removed as soon as the panel is out of it.
    private var openedArchiveCopy: (copy: URL, origin: URL, name: String)?
    private static let gitColumn = NSUserInterfaceItemIdentifier("git")
    private var backStack: [URL] = []
    private var forwardStack: [URL] = []

    var showHidden: Bool {
        didSet { if showHidden != oldValue, isViewLoaded { refresh() } }
    }

    var isActive = false {
        didSet { header.isActive = isActive }
    }

    /// The background of the path bar.
    var headerColor: NSColor { header.fillColor }

    init(startURL: URL, sortOrder: FileSortOrder, showHidden: Bool, side: PanelSide) {
        self.currentURL = startURL
        self.sortOrder = sortOrder
        self.showHidden = showHidden
        self.side = side
        self.columns = Preferences.shared.columns(for: side)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - View setup

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))

        header.translatesAutoresizingMaskIntoConstraints = false
        header.onClick = { [weak self] in self?.focus() }
        header.menuProvider = { [weak self] onBranch in onBranch ? self?.branchMenu() : self?.pathMenu() }
        header.onGitClick = { [weak self] in
            guard let self else { return }
            NSApp.sendAction(#selector(MainWindowController.showBranchMenu(_:)), to: nil, from: self.header.gitAnchor)
        }

        table.panel = self
        table.dataSource = self
        table.delegate = self
        table.style = .fullWidth
        table.rowHeight = AppTheme.shared.rowHeight
        table.backgroundColor = AppTheme.shared.color(.panelBackground)
        table.intercellSpacing = NSSize(width: 8, height: 0)
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = false
        // The name and git columns stay first; the others can be dragged.
        table.allowsColumnReordering = true
        table.allowsTypeSelect = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.target = self
        table.doubleAction = #selector(rowDoubleClicked(_:))
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: false)
        table.draggingDestinationFeedbackStyle = .regular
        addColumn(.name, resizes: true)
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
        // Every other column is there, hidden unless the side shows it.
        for key in SortKey.allCases where key != .name { addColumn(key) }
        let headerMenu = NSMenu()
        headerMenu.delegate = self
        table.headerView?.menu = headerMenu

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.font = .systemFont(ofSize: 11)
        footer.textColor = .secondaryLabelColor
        footer.lineBreakMode = .byTruncatingTail

        filterBar.translatesAutoresizingMaskIntoConstraints = false
        filterBar.isHidden = true
        filterField.translatesAutoresizingMaskIntoConstraints = false
        filterField.placeholderString = L("Filtro: parte del nome, o *.swift")
        filterField.controlSize = .small
        filterField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        filterField.delegate = self
        filterField.sendsSearchStringImmediately = true
        filterBar.addSubview(filterField)
        let barHeight = filterBar.heightAnchor.constraint(equalToConstant: 0)
        filterBarHeight = barHeight

        root.addSubview(header)
        root.addSubview(filterBar)
        root.addSubview(scrollView)
        root.addSubview(footer)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            filterBar.topAnchor.constraint(equalTo: header.bottomAnchor),
            filterBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            filterBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            barHeight,
            filterField.leadingAnchor.constraint(equalTo: filterBar.leadingAnchor, constant: 6),
            filterField.trailingAnchor.constraint(equalTo: filterBar.trailingAnchor, constant: -6),
            filterField.centerYAnchor.constraint(equalTo: filterBar.centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: filterBar.bottomAnchor),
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
        arrangeColumns()
        // A remembered directory may be gone (deleted, disk not mounted):
        // open the nearest ancestor that can still be read.
        var url = currentURL
        while !navigate(to: url, recordHistory: false, presentErrors: false), url.path != "/" {
            url = url.deletingLastPathComponent()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(gitPreferenceChanged(_:)), name: Preferences.gitDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged(_:)), name: AppTheme.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(columnsChanged(_:)), name: Preferences.columnsDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(recentPreferenceChanged(_:)), name: Preferences.recentChangesDidChange, object: nil)
        followRecentChanges()
        NotificationCenter.default.addObserver(
            self, selector: #selector(cloudPreferenceChanged(_:)), name: Preferences.cloudStateDidChange, object: nil)
    }

    /// A real directory for whatever needs one (running commands, opening
    /// a terminal): inside an archive, the directory the archive is in.
    var workingDirectory: URL {
        // Commands and terminals run on this Mac: on a server, in the home folder.
        if remote != nil { return FileManager.default.homeDirectoryForCurrentUser }
        return archive?.archive.deletingLastPathComponent() ?? currentURL
    }

    /// Short name shown on the tab of this panel.
    var tabTitle: String {
        if history != nil { return L("Cronologia") }
        if results != nil { return showsGitChanges ? L("Modifiche") : L("Risultati") }
        if let remote { return remote.name }
        // A cloud drive by the name of its service, as in the dropdown; a
        // bookmark still called like the folder does not hide it.
        let drive = archive == nil ? CloudDrives.title(ofRoot: currentURL) : nil
        if archive == nil, Preferences.shared.bookmarkTabTitles,
           let index = BookmarkStore.shared.list.index(of: currentURL) {
            let title = BookmarkStore.shared.list.items[index].title
            if drive == nil || title != currentURL.lastPathComponent { return title }
        }
        if let drive { return drive }
        return currentURL.path == "/" ? "/" : currentURL.lastPathComponent
    }

    private func addColumn(_ key: SortKey, resizes: Bool = false) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key.rawValue))
        column.title = key.title
        column.headerToolTip = key.help
        column.width = key.defaultWidth
        column.minWidth = key.minimumWidth
        column.isHidden = key != .name
        column.headerCell.alignment = key.isRightAligned ? .right : .left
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

    // MARK: - Columns

    /// Puts the shown columns after the name and the git state, in their
    /// order and with their widths, and hides the others.
    private func arrangeColumns() {
        arrangingColumns = true
        defer { arrangingColumns = false }
        var target = 2
        for entry in columns.columns {
            let index = table.column(withIdentifier: NSUserInterfaceItemIdentifier(entry.key.rawValue))
            guard index >= 0 else { continue }
            if index != target { table.moveColumn(index, toColumn: target) }
            let column = table.tableColumns[target]
            if abs(column.width - entry.width) >= 1 { column.width = entry.width }
            target += 1
        }
        updateColumnVisibility()
    }

    /// Shows the columns of the side, the git state inside a repository,
    /// and in a history only subjects and dates: the room goes to them.
    private func updateColumnVisibility() {
        var changed = false
        for column in table.tableColumns {
            let hidden: Bool
            if column.identifier == Self.gitColumn {
                hidden = gitStatus == nil || history != nil
            } else if let key = SortKey(rawValue: column.identifier.rawValue) {
                hidden = !columns.contains(key) || (history != nil && key != .name && key != .date)
            } else {
                continue
            }
            if column.isHidden != hidden {
                column.isHidden = hidden
                changed = true
            }
        }
        // The name column takes or gives back the room.
        if changed {
            let arranging = arrangingColumns
            arrangingColumns = true
            table.sizeToFit()
            arrangingColumns = arranging
        }
    }

    @objc private func columnsChanged(_ notification: Notification) {
        guard notification.userInfo?[Preferences.sideKey] as? String == side.rawValue else { return }
        let layout = Preferences.shared.columns(for: side)
        guard layout != columns else { return }
        columns = layout
        guard isViewLoaded else { return }
        arrangeColumns()
        if !columns.detailColumns.isSubset(of: detailsRead) {
            // A column that needs what the rows were read without.
            refresh()
        } else {
            table.reloadData(
                forRowIndexes: IndexSet(integersIn: 0..<items.count),
                columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
        }
    }

    /// Saves the columns as the user left them, for every tab of the side.
    private func keepColumns(_ layout: ColumnLayout) {
        guard layout != columns else { return }
        columns = layout
        Preferences.shared.setColumns(layout, for: side)
    }

    func tableViewColumnDidResize(_ notification: Notification) {
        guard !arrangingColumns, let column = notification.userInfo?["NSTableColumn"] as? NSTableColumn,
              let key = SortKey(rawValue: column.identifier.rawValue), key != .name,
              columns.contains(key) else { return }
        var layout = columns
        layout.setWidth(column.width, of: key)
        keepColumns(layout)
    }

    func tableViewColumnDidMove(_ notification: Notification) {
        guard !arrangingColumns else { return }
        var layout = columns
        layout.reorder(table.tableColumns.compactMap { SortKey(rawValue: $0.identifier.rawValue) })
        keepColumns(layout)
    }

    /// Name and git state stay where they are, and nothing goes before them.
    func tableView(_ tableView: NSTableView, shouldReorderColumn columnIndex: Int, toColumn newColumnIndex: Int) -> Bool {
        columnIndex >= 2 && (newColumnIndex < 0 || newColumnIndex >= 2)
    }

    /// The menu of the column headers: which columns this side shows.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        for (index, group) in SortKey.groups.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            for key in group {
                let item = NSMenuItem(title: key.title, action: #selector(toggleColumn(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = key.rawValue
                item.state = columns.contains(key) ? .on : .off
                item.toolTip = key.help
                // The name is always there.
                item.isEnabled = key != .name
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let entries: [(String, Selector, Bool)] = [
            (L("Copia nell'altro pannello"), #selector(copyColumnsToOtherSide(_:)),
             Preferences.shared.columns(for: side.other) != columns),
            (L("Ripristina colonne predefinite"), #selector(resetColumns(_:)), columns != .standard),
            (L("Impostazioni colonne…"), #selector(showColumnSettings(_:)), true),
        ]
        for (title, action, enabled) in entries {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            menu.addItem(item)
        }
    }

    @objc private func toggleColumn(_ sender: NSMenuItem) {
        guard let key = (sender.representedObject as? String).flatMap(SortKey.init(rawValue:)) else { return }
        var layout = columns
        layout.toggle(key)
        Preferences.shared.setColumns(layout, for: side)
    }

    @objc private func copyColumnsToOtherSide(_ sender: Any?) {
        Preferences.shared.setColumns(columns, for: side.other)
    }

    @objc private func resetColumns(_ sender: Any?) {
        Preferences.shared.setColumns(.standard, for: side)
    }

    @objc private func showColumnSettings(_ sender: Any?) {
        SettingsWindowController.shared.showColumns(of: side)
    }

    // MARK: - Navigation

    private func loadItems(_ url: URL) throws -> [FileItem] {
        // An archive has no details to read: those columns stay empty.
        detailsRead = columns.detailColumns
        let unsorted = try Archive.locate(url).map { try Archive.items(at: $0, showHidden: showHidden) }
            ?? DirectoryLoader.load(url, showHidden: showHidden, details: detailsRead)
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
        if let scheme = url.scheme?.lowercased(), RemoteLocation.schemes.contains(scheme) {
            guard let location = RemoteLocation(url: url) else { return false }
            navigateRemote(location, cursorOn: name, recordHistory: recordHistory, presentErrors: presentErrors)
            return true
        }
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
        remote = nil
        remoteToken += 1
        results = nil
        showsGitChanges = false
        history = nil
        commits = [:]
        historyToken += 1
        comparison = nil
        closeQuickFilter(refilter: false)
        setRows(list)
        marked.removeAll()
        forgetSizes()
        trackGit(readAgain: false)
        table.reloadData()
        restoreCursor(name: name, fallbackRow: 0)
        header.path = shownPath(of: target)
        header.isProduction = false
        updateFooter()
        watcher = DirectoryWatcher(url: target) { [weak self] in self?.refresh() }
        forgetArchiveCopyIfLeft()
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
                isHidden: item.isHidden, size: item.size, modified: item.modified, details: item.details)
        }
    }

    private func showList(_ found: [FileItem], in root: URL, gitChanges: Bool) {
        comparison = nil
        let base = root.standardizedFileURL
        let rows = listed(found, under: base)
        backStack.append(currentURL)
        forwardStack.removeAll()
        currentURL = base
        archive = nil
        remote = nil
        results = rows
        showsGitChanges = gitChanges
        history = nil
        commits = [:]
        historyToken += 1
        marked.removeAll()
        forgetSizes()
        watcher = nil
        closeQuickFilter(refilter: false)
        setRows(resultRows(rows))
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
        detailsRead = columns.detailColumns
        // A history keeps its own order: the newest commit first.
        return [FileItem(url: currentURL, name: "..", isDirectory: true, isParentEntry: true)]
            + (history == nil ? DirectoryLoader.sort(withDetails(list), by: sortOrder) : list)
    }

    /// The files of a list with the details the columns show, read again.
    private func withDetails(_ list: [FileItem]) -> [FileItem] {
        let wanted = columns.detailColumns
        guard !wanted.isEmpty else { return list }
        return list.map { item in
            var item = item
            item.details = FileDetails.read(item.url, for: wanted)
            return item
        }
    }

    /// Looks again at the files of a result list: those gone are dropped,
    /// sizes and dates brought up to date.
    private func reloadResults(_ list: [FileItem], cursorOn name: String?) {
        if history != nil {
            // Commits are not files: nothing to look for on disk.
            show(resultRows(list), cursorOn: name)
            return
        }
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
            size: item.size, modified: item.modified, details: item.details)
        results?[index] = renamed
        return renamed.name
    }

    /// Reloads the current directory keeping cursor and marks where possible.
    /// Does nothing for a tab that has never been shown.
    func refresh(cursorOn name: String? = nil) {
        guard isViewLoaded else { return }
        if let remote {
            navigateRemote(remote, cursorOn: name ?? cursorItem?.name, recordHistory: false, presentErrors: false)
            return
        }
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
            loadHistory(cursorOn: nil)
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
        let wanted = archive == nil && remote == nil && Preferences.shared.showsGit && Git.executable != nil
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
        updateColumnVisibility()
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
        // A new commit, or another branch: the history is no longer this one.
        if history != nil, gitStatus?.commit != historyHead { loadHistory(cursorOn: nil) }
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
        guard history == nil, let location = gitLocation else { return [] }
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
        showGitChanges(of: root, status: status)
        return true
    }

    /// The same for a repository this panel may not be in: the list of
    /// what `status` says has changed under `root`.
    func showGitChanges(of root: URL, status: GitStatus) {
        showList(Self.changedItems(status, root: root), in: root, gitChanges: true)
    }

    // MARK: - History

    /// Longest history listed.
    static let historyLimit = 2000

    /// Shows the history of a repository as the list of this panel, one
    /// row per commit. Return on a row opens the commit as a folder.
    func showHistory(_ request: GitHistoryRequest, cursorOn row: String? = nil) {
        comparison = nil
        let base = request.root.standardizedFileURL
        backStack.append(currentURL)
        forwardStack.removeAll()
        currentURL = base
        archive = nil
        results = []
        showsGitChanges = false
        history = request
        commits = [:]
        marked.removeAll()
        forgetSizes()
        watcher = nil
        closeQuickFilter(refilter: false)
        setRows(resultRows([]))
        trackGit(readAgain: false)
        table.reloadData()
        restoreCursor(name: nil, fallbackRow: 0)
        // The note goes last: a long path is cut at its start.
        let shown = (base.path as NSString).abbreviatingWithTildeInPath
        header.path = request.subject.isEmpty
            ? L("%@ — cronologia", shown) : L("%1$@ — cronologia di %2$@", shown, request.subject)
        updateFooter()
        delegate?.panelDidNavigate(self)
        delegate?.panelCursorDidChange(self)
        loadHistory(cursorOn: row, first: true)
    }

    /// Reads the commits in the background and lists them, keeping the
    /// cursor where it was unless `row` says where to put it.
    private func loadHistory(cursorOn row: String?, first: Bool = false) {
        guard let request = history else { return }
        historyToken += 1
        let token = historyToken
        let limit = Self.historyLimit
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Result { try Git.log(request.paths, of: request.ref, follow: request.follow, limit: limit, in: request.root) }
            DispatchQueue.main.async {
                guard let self, self.historyToken == token, self.history == request else { return }
                switch outcome {
                case .success(let list): self.list(list, cursorOn: row, first: first)
                case .failure(let error): if first { Prompt.error(error) }
                }
            }
        }
    }

    private func list(_ list: [GitCommit], cursorOn row: String?, first: Bool) {
        var rows: [FileItem] = []
        // The cursor follows its commit: a new tag or branch renames the row.
        var row = row
        let kept = row == nil ? cursorCommit?.hash : nil
        commits = [:]
        for commit in list {
            let refs = commit.refs.isEmpty ? "" : "  [" + commit.refs.joined(separator: ", ") + "]"
            let name = "\(commit.shortHash)  \(commit.subject)\(refs)"
            commits[name] = commit
            if commit.hash == kept { row = name }
            // Not a file: the address is one that no command can act on.
            rows.append(FileItem(
                url: GitSnapshots.placeholder(for: commit), name: name, isDirectory: false,
                modified: commit.date))
        }
        results = rows
        historyHead = gitStatus?.commit
        show(resultRows(rows), cursorOn: row)
        if first, row == nil { setCursor(rows.isEmpty ? 0 : 1) }
    }

    /// The commit on the row under the cursor of a history.
    var cursorCommit: GitCommit? {
        cursorItem.flatMap { commits[$0.name] }
    }

    /// Return on a commit: its files, as they were, in this panel. They
    /// are an archive like any other, so F5 copies an old version out.
    private func openCommit(_ commit: GitCommit, row: String) {
        guard let request = history else { return }
        let token = historyToken
        let archive = GitSnapshots.archive(for: commit, of: request.root)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Result { try GitSnapshots.make(commit, of: request.root) }
            DispatchQueue.main.async {
                guard let self, self.historyToken == token, self.history == request else { return }
                if case .failure(let error) = outcome {
                    Prompt.error(error)
                    return
                }
                // The history of one file opens on that file, where it is
                // still under that name.
                var shown = false
                if request.paths.count == 1, let path = request.paths.first {
                    let inside = archive.appendingPathComponent(path)
                    shown = self.navigate(
                        to: request.follow ? inside.deletingLastPathComponent() : inside,
                        cursorOn: request.follow ? inside.lastPathComponent : nil, presentErrors: false)
                }
                guard shown || self.navigate(to: archive) else { return }
                self.openedCommit = (archive, request, row)
            }
        }
    }

    private func isIgnoredByGit(_ item: FileItem) -> Bool {
        gitState(of: item) == .entry(.ignored)
    }

    #if DEBUG
    /// For the scripted checks: header, rows (the cursor marked) and
    /// status line.
    func debugRows() -> String {
        var lines = ["panel: " + header.path]
        for (row, item) in items.enumerated().prefix(40) {
            lines.append((row == table.selectedRow ? "> " : "  ") + item.name + (item.isDirectory ? "/" : ""))
        }
        if items.count > 40 { lines.append("  … \(items.count - 40) more") }
        lines.append("status: " + footer.stringValue)
        return lines.joined(separator: "\n")
    }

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
        setRows(list)
        let names = Set(list.map(\.name))
        marked.formIntersection(names)
        computedSizes = computedSizes.filter { names.contains($0.key) }
        table.reloadData()
        restoreCursor(name: cursorName, fallbackRow: row)
        updateFooter()
        checkRecentChanges(restart: true)
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var flag: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &flag) && flag.boolValue
    }

    // MARK: - SFTP

    /// Shows a folder of a server. The listing comes in the background,
    /// after connecting (and asking for a password) if needed;
    /// `onFailure` runs instead of showing an error.
    func navigateRemote(
        _ location: RemoteLocation, cursorOn name: String? = nil, recordHistory: Bool = true,
        presentErrors: Bool = true, onFailure: (() -> Void)? = nil
    ) {
        remoteToken += 1
        let token = remoteToken
        footer.stringValue = L("Connessione a %@…", location.title)
        let connection = RemoteSessions.shared.connection(for: location)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Result { () -> (RemoteLocation, [RemoteEntry]) in
                try RemoteSessions.connect(connection)
                var target = location
                if target.path.isEmpty { target.path = try connection.home() }
                return (target, try connection.list(target.path == "/" ? "/" : target.path + "/"))
            }
            DispatchQueue.main.async {
                guard let self, token == self.remoteToken else { return }
                switch outcome {
                case .success(let (target, entries)):
                    RemoteSessions.shared.remember(target)
                    self.showRemote(target, entries, cursorOn: name, recordHistory: recordHistory)
                case .failure(let error):
                    self.updateFooter()
                    if let onFailure {
                        onFailure()
                    } else if presentErrors, error as? SFTPError != .cancelled {
                        Prompt.error(error)
                    }
                    // A tab that has never shown anything: home instead.
                    if self.items.isEmpty {
                        self.navigate(to: FileManager.default.homeDirectoryForCurrentUser, recordHistory: false, presentErrors: false)
                    }
                }
            }
        }
    }

    private func showRemote(_ location: RemoteLocation, _ entries: [RemoteEntry], cursorOn name: String?, recordHistory: Bool) {
        let url = location.url
        let sameFolder = url == currentURL
        if recordHistory && !sameFolder {
            backStack.append(currentURL)
            forwardStack.removeAll()
        }
        let cursorName = name ?? (sameFolder ? cursorItem?.name : nil)
        let row = table.selectedRow
        currentURL = url
        remote = location
        archive = nil
        results = nil
        showsGitChanges = false
        history = nil
        commits = [:]
        historyToken += 1
        detailsRead = columns.detailColumns
        let rows = entries
            .filter { showHidden || !$0.name.hasPrefix(".") }
            .map { entry in
                FileItem(
                    url: location.child(entry.name).url, name: entry.name, isDirectory: entry.isDirectory,
                    isSymlink: entry.isSymlink, isHidden: entry.name.hasPrefix("."), size: entry.size, modified: entry.modified)
            }
        var list = DirectoryLoader.sort(rows, by: sortOrder)
        if let parent = location.parent {
            list.insert(FileItem(url: parent.url, name: "..", isDirectory: true, isParentEntry: true), at: 0)
        }
        if !sameFolder { closeQuickFilter(refilter: false) }
        setRows(list)
        let names = Set(list.map(\.name))
        if sameFolder { marked.formIntersection(names) } else { marked.removeAll() }
        forgetSizes()
        watcher = nil
        trackGit(readAgain: false)
        table.reloadData()
        restoreCursor(name: cursorName, fallbackRow: sameFolder ? row : 0)
        header.path = location.displayAddress
        header.isProduction = ProductionGuard.isProduction(location)
        updateFooter()
        forgetArchiveCopyIfLeft()
        delegate?.panelDidNavigate(self)
        delegate?.panelCursorDidChange(self)
    }

    /// Enters `copy`, an archive taken from the server folder `origin`
    /// where it is called `name`.
    func enterArchiveCopy(_ copy: URL, from origin: URL, name: String) {
        openedArchiveCopy = (copy.standardizedFileURL, origin, name)
        // A name that is not one of an archive was only tried as one.
        let known = Archive.isArchiveName(name)
        if !navigate(to: copy, presentErrors: known) {
            openedArchiveCopy = nil
            try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
            if !known { Self.sayNotAnArchive(name) }
        }
    }

    /// Open as Archive on a file that is not one Bifora can read.
    static func sayNotAnArchive(_ name: String) {
        Prompt.inform(title: L("«%@» non si apre come archivio", name),
                      message: L("Non è in un formato che Bifora sa leggere: zip (anche jar, apk, docx, epub…), tar con qualsiasi compressione, 7z, rar, cpio, iso e gli altri del tar di macOS."))
    }

    /// The path in the header: inside the copy of a server's archive, the
    /// address of the archive on the server rather than the copy's.
    private func shownPath(of target: URL) -> String {
        if let opened = openedArchiveCopy {
            let copy = opened.copy.path
            if target.path == copy || target.path.hasPrefix(copy + "/") {
                let server = opened.origin.appendingPathComponent(opened.name).absoluteString
                return (server.removingPercentEncoding ?? server) + String(target.path.dropFirst(copy.count))
            }
        }
        return (target.path as NSString).abbreviatingWithTildeInPath
    }

    /// Removes the copy of a server's archive once the panel is out of it,
    /// with the places in the history that lead into it.
    private func forgetArchiveCopyIfLeft() {
        guard let opened = openedArchiveCopy, archive?.archive.path != opened.copy.path else { return }
        openedArchiveCopy = nil
        // The copy is alone in a folder of its own.
        try? FileManager.default.removeItem(at: opened.copy.deletingLastPathComponent())
        let inside = opened.copy.path
        func leadsInside(_ url: URL) -> Bool {
            let path = url.standardizedFileURL.path
            return url.isFileURL && (path == inside || path.hasPrefix(inside + "/"))
        }
        backStack.removeAll(where: leadsInside)
        forwardStack.removeAll(where: leadsInside)
    }

    func goParent() {
        if let opened = openedArchiveCopy, let archive, archive.innerPath.isEmpty,
           archive.archive.path == opened.copy.path {
            // Out of the copy, back to the server's folder it came from.
            navigate(to: opened.origin, cursorOn: opened.name)
            return
        }
        if let opened = openedCommit, let archive, archive.innerPath.isEmpty,
           archive.archive.path == opened.archive.path {
            // Out of a commit, back to the history it was opened from.
            showHistory(opened.request, cursorOn: opened.row)
            return
        }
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
        } else if history != nil {
            if let commit = commits[item.name] { openCommit(commit, row: item.name) }
        } else if remote != nil {
            if item.isDirectory {
                navigate(to: item.url)
            } else if Archive.isArchiveName(item.name) || enterPackages {
                // Any file, with Shift+Cmd+Down: tried as an archive.
                send(#selector(MainWindowController.enterRemoteArchive(_:)))
            } else if item.isSymlink, let location = RemoteLocation(url: item.url) {
                // A link may lead to a folder: tried as one, else opened.
                navigateRemote(location, presentErrors: false) { [weak self] in
                    self?.send(#selector(MainWindowController.openRemoteFile(_:)))
                }
            } else {
                send(#selector(MainWindowController.openRemoteFile(_:)))
            }
        } else if item.isNavigable || (enterPackages && item.isDirectory) {
            navigate(to: item.url)
        } else if archive != nil {
            delegate?.panel(self, openArchived: item)
        } else if Archive.isArchiveName(item.name) {
            navigate(to: item.url)
        } else if enterPackages {
            if !navigate(to: item.url, presentErrors: false) { Self.sayNotAnArchive(item.name) }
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

    // MARK: - Rename in place

    /// Whether the name of a row can be edited where it is: a file or a
    /// folder, not `..`, nor a commit of a history, nor inside an archive.
    func canRenameInPlace(row: Int) -> Bool {
        items.indices.contains(row) && !items[row].isParentEntry && !isShowingHistory && archive == nil
    }

    /// A field over the name under the cursor; Return renames.
    func beginRenameInPlace() {
        let row = table.selectedRow
        guard canRenameInPlace(row: row) else { return }
        table.inPlaceEditor?.cancel()
        let item = items[row]
        // In a result list the name shown includes the folder.
        let name = isRemote ? item.name : item.url.lastPathComponent
        let url = item.url
        let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier(SortKey.name.rawValue))
        let label = column >= 0
            ? (table.view(atColumn: column, row: row, makeIfNecessary: false) as? NSTableCellView)?.textField
            : nil
        table.inPlaceEditor = InPlaceEditor(
            in: table, text: name, font: label?.font, selectBaseName: !item.isNavigable,
            locate: { [weak self] in self?.renameFrame(for: url) },
            commit: { [weak self] typed in
                guard let self, let item = self.items.first(where: { $0.url == url }) else { return }
                (self.view.window?.windowController as? MainWindowController)?.rename(item, in: self, to: typed)
            })
        if table.inPlaceEditor?.isEditing != true { table.inPlaceEditor = nil }
    }

    /// Where the field goes: over the name of the item's row, nil when the
    /// row is gone.
    private func renameFrame(for url: URL) -> NSRect? {
        let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier(SortKey.name.rawValue))
        guard column >= 0, let row = items.firstIndex(where: { $0.url == url }) else { return nil }
        var frame = table.frameOfCell(atColumn: column, row: row)
        if let label = (table.view(atColumn: column, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField {
            let start = label.convert(label.bounds, to: table).minX - 3
            frame.size.width = frame.maxX - start
            frame.origin.x = start
        }
        return frame.insetBy(dx: 0, dy: -1)
    }

    private func restoreCursor(name: String?, fallbackRow: Int) {
        let row = name.flatMap { wanted in items.firstIndex { $0.name == wanted } } ?? fallbackRow
        setCursor(row)
    }

    /// What a command applies to: the marked items, or else the one under the cursor.
    func targets() -> [URL] {
        // Commits are not files.
        guard history == nil else { return [] }
        if !marked.isEmpty {
            return items.filter { marked.contains($0.name) }.map(\.url)
        }
        if let item = cursorItem, !item.isParentEntry { return [item.url] }
        return []
    }

    var hasMarks: Bool { !marked.isEmpty }

    /// The marked rows, in the order of the list.
    var markedItems: [FileItem] { items.filter { marked.contains($0.name) } }

    func toggleMark(at row: Int, advance: Int) {
        guard items.indices.contains(row) else { return }
        let item = items[row]
        if !item.isParentEntry, history == nil {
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

    /// Marks exactly the rows with these names.
    func mark(names: Set<String>) {
        setMarks(names)
    }

    private func setMarks(_ names: Set<String>) {
        marked = history == nil ? names : []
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

    /// The job measuring all the folders, stopped when the panel moves.
    private var sizesJob: StopFlag?

    private func forgetSizes() {
        computedSizes.removeAll()
        sizesJob?.stop()
        sizesJob = nil
    }

    /// View → Calculate Folder Sizes: every folder of the panel, a row at a
    /// time; sorted by size, the folders then go by theirs.
    func computeAllSizes() {
        guard remote == nil, history == nil else {
            NSSound.beep()
            return
        }
        let folders = items.filter { $0.isDirectory && !$0.isParentEntry && computedSizes[$0.name] == nil }
        guard !folders.isEmpty else {
            resortBySize()
            return
        }
        if archive != nil {
            folders.forEach(computeSize(of:))
            resortBySize()
            return
        }
        sizesJob?.stop()
        let flag = StopFlag()
        sizesJob = flag
        let directory = currentURL.path
        let jobs = folders.map { ($0.name, $0.url) }
        showNotice(L("Calcolo delle dimensioni di %d cartelle…", jobs.count))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for (name, url) in jobs {
                if flag.isStopped { return }
                let size = FileOperation.treeSize(url, shouldStop: { flag.isStopped })
                DispatchQueue.main.async {
                    guard let self, !flag.isStopped, self.currentURL.path == directory,
                          let row = self.items.firstIndex(where: { $0.name == name }) else { return }
                    self.computedSizes[name] = size
                    self.reloadRow(row)
                    self.updateFooter()
                }
            }
            DispatchQueue.main.async {
                guard let self, !flag.isStopped, self.currentURL.path == directory else { return }
                self.sizesJob = nil
                self.resortBySize()
                let total = jobs.reduce(Int64(0)) { $0 + (self.computedSizes[$1.0] ?? 0) }
                self.showNotice(L("Cartelle: %d, in tutto %@", jobs.count, Format.bytes(total)))
            }
        }
    }

    private func resortBySize() {
        guard sortOrder.key == .size else { return }
        tableView(table, sortDescriptorsDidChange: table.sortDescriptors)
    }

    /// The size of the folder under the cursor, as Space computes it.
    func computeCursorSize() {
        if let item = cursorItem, item.isDirectory, !item.isParentEntry { computeSize(of: item) }
    }

    private func computeSize(of item: FileItem) {
        // On a server the size of a folder would mean reading all of it.
        guard remote == nil else { return }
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
        guard !allItems.isEmpty else { return }
        let cursorName = cursorItem?.name
        let parent = allItems.first { $0.isParentEntry }
        setRows((parent.map { [$0] } ?? [])
            + DirectoryLoader.sort(allItems.filter { !$0.isParentEntry }, by: sortOrder, folderSizes: computedSizes))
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
                // The folder to measure is the one marked, not the one below.
                let item = cursorItem
                toggleMark(at: row, advance: 1)
                if let item, item.isDirectory, !item.isParentEntry { computeSize(of: item) }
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

    // MARK: - Drag and drop

    private static let fileURLsOnly: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    /// Rows can be dragged to the other panel or to other apps. Files in
    /// an archive cannot: they are not on disk yet.
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard archive == nil, remote == nil, history == nil, items.indices.contains(row), !items[row].isParentEntry else { return nil }
        return items[row].url as NSURL
    }

    /// The list has a single cursor row, so the table drags one file.
    /// A drag that starts on a marked file takes all the marked ones:
    /// these, or nil when the table's own drag of the one row will do.
    func markedDragURLs(fromRow row: Int) -> [URL]? {
        guard tableView(table, pasteboardWriterForRow: row) != nil,
              marked.contains(items[row].name), marked.count > 1 else { return nil }
        return targets()
    }

    /// Where a drop on `row` would land: that row if it is a folder, else
    /// the directory shown. Nil when the drop makes no sense there.
    func dropDirectory(for urls: [URL], onRow row: Int?) -> URL? {
        // A result list is no place to put files in; an archive is when
        // Bifora can write it again, and the files do not come from it.
        guard remote == nil, results == nil, history == nil, !urls.isEmpty else { return nil }
        if let archive {
            let inside = archive.archive.standardizedFileURL.path + "/"
            guard ArchiveEdit.canEdit(archive.archive),
                  !urls.contains(where: { $0.standardizedFileURL.path.hasPrefix(inside) }) else { return nil }
        }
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
        let view = CursorRowView()
        view.tint = items.indices.contains(row) && isRecent(items[row]) ? AppTheme.shared.color(.recent) : nil
        return view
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
        let cell = tableView.makeView(withIdentifier: column.identifier, owner: nil) as? FileCellView
            ?? Self.makeCell(for: key)
        cell.toolTip = nil
        if history != nil, !item.isParentEntry {
            // A commit: its short name and subject, and its date.
            cell.showCloud(nil, isDirectory: false, dimmed: false)
            cell.imageView?.image = Self.commitIcon
            cell.imageView?.alphaValue = 1
            cell.textField?.font = AppTheme.shared.panelFont()
            cell.textField?.textColor = AppTheme.shared.color(.text)
            // The start of a subject says more than its end.
            cell.textField?.lineBreakMode = .byTruncatingTail
            switch key {
            case .name: cell.textField?.stringValue = item.name
            case .date: cell.textField?.stringValue = item.modified.map { Format.date($0) } ?? ""
            default: cell.textField?.stringValue = ""
            }
            cell.toolTip = key == .name ? commits[item.name].map { Self.describe($0) } : nil
            return cell
        }

        // Files git ignores are dimmed like the hidden ones.
        let dimmed = item.isHidden || isIgnoredByGit(item)
        cell.textField?.lineBreakMode = .byTruncatingMiddle
        if key == .name {
            cell.imageView?.image = icon(for: item)
            cell.imageView?.alphaValue = dimmed ? 0.5 : 1
            let state = cloudState(of: item)
            cloudShown[item.url.path] = state
            cell.showCloud(state, isDirectory: item.isDirectory, dimmed: dimmed)
            if state != nil { followCloud() }
        }
        let text = self.text(of: key, for: item)
        cell.textField?.stringValue = text
        let theme = AppTheme.shared
        cell.textField?.font = key == .permissions ? theme.panelFixedFont()
            : key.isRightAligned ? theme.panelDigitsFont() : theme.panelFont()
        let broken = key == .linkTarget && item.details?.linkIsBroken == true
        if marked.contains(item.name) {
            cell.textField?.textColor = theme.color(.marked)
        } else if broken {
            cell.textField?.textColor = theme.color(.brokenLink)
        } else if dimmed {
            cell.textField?.textColor = theme.color(.dimmed)
        } else if item.isDirectory {
            cell.textField?.textColor = theme.color(.folder)
        } else {
            cell.textField?.textColor = theme.fileColor(forName: item.name, isDirectory: false) ?? theme.color(.text)
        }
        if key == .name, isRecent(item) { cell.toolTip = recentDescription(of: item) }
        // A file that probably holds secrets: in purple, the tooltip says why.
        if key == .name, !item.isParentEntry, !item.isDirectory, Preferences.shared.protectsSecrets,
           !marked.contains(item.name), let kind = Secrets.kind(ofName: (item.name as NSString).lastPathComponent) {
            cell.textField?.textColor = AppTheme.shared.color(.secret)
            cell.toolTip = L("Probabilmente contiene segreti: %@", kind)
        }
        // A value cut short shows whole under the mouse (see FileCellView):
        // the tooltip is left for what the text itself does not say.
        if key == .linkTarget, broken { cell.toolTip = L("Link interrotto: %@", text) }
        return cell
    }

    private static func makeCell(for key: SortKey) -> FileCellView {
        let cell = FileCellView(
            identifier: NSUserInterfaceItemIdentifier(key.rawValue), showsIcon: key == .name,
            alignment: key.isRightAligned ? .right : .left)
        // Permission bits line up only in a fixed width font.
        if key == .permissions { cell.textField?.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular) }
        return cell
    }

    /// What the cell of `key` shows for a file.
    private func text(of key: SortKey, for item: FileItem) -> String {
        if item.isParentEntry { return key == .name ? nameParts(of: item).base : "" }
        switch key {
        case .name: return nameParts(of: item).base
        case .ext: return nameParts(of: item).ext
        case .size: return sizeText(for: item)
        case .date: return item.modified.map { Format.date($0) } ?? ""
        default: break
        }
        guard let details = item.details else { return "" }
        func date(_ value: Date?) -> String { value.map { Format.date($0) } ?? "" }
        switch key {
        case .created: return date(details.created)
        case .changed: return date(details.changed)
        case .accessed: return date(details.accessed)
        case .added: return date(details.added)
        case .kind: return details.kind ?? ""
        case .permissions: return Format.permissions(details)
        case .owner: return Format.owner(details)
        case .group: return Format.group(details)
        case .linkTarget: return details.linkTarget ?? ""
        case .tags: return details.tags.joined(separator: ", ")
        case .allocated: return item.isDirectory ? "" : Format.columnSize(details.allocated)
        case .flags: return details.flagNames
        case .links: return String(details.links)
        case .name, .ext, .size, .date: return ""
        }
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
        if history != nil { updateFooter() }
        delegate?.panelCursorDidChange(self)
    }

    private static let commitIcon = NSImage(
        systemSymbolName: "smallcircle.filled.circle", accessibilityDescription: "Commit")

    /// A commit in full, for the tooltip of its row and the status line.
    private static func describe(_ commit: GitCommit) -> String {
        "\(commit.shortHash) · \(commit.author) · \(Format.date(commit.date))"
    }

    private func icon(for item: FileItem) -> NSImage? {
        if item.isParentEntry { return NSImage(named: NSImage.folderName) }
        if archive != nil || remote != nil {
            // Nothing on this disk to ask: go by the kind of name.
            if item.isDirectory { return NSImage(named: NSImage.folderName) }
            return NSWorkspace.shared.icon(for: UTType(filenameExtension: item.ext) ?? .data)
        }
        return Self.icon(forFile: item.url)
    }

    /// The icon the system gives a file, except for a folder named like an
    /// application: the system would draw a broken application.
    static func icon(forFile url: URL) -> NSImage {
        if PackageCheck.isFolderNamedLikeBundle(url) { return NSWorkspace.shared.icon(for: .folder) }
        return NSWorkspace.shared.icon(forFile: url.path)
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

    // MARK: - Cloud

    /// The states the rows show, by path: only of the rows drawn.
    private var cloudShown: [String: CloudState] = [:]
    /// Which folders are of the cloud, as found while drawing.
    private var cloudFolders: [String: Bool] = [:]
    private var cloudTimer: Timer?

    /// Where the content of a row is, if it is in a cloud folder. Read as
    /// the row is drawn: it costs a few microseconds.
    private func cloudState(of item: FileItem) -> CloudState? {
        guard Preferences.shared.showsCloudState, !item.isParentEntry,
              archive == nil, remote == nil, history == nil else { return nil }
        #if DEBUG
        if let state = Self.debugCloud[item.name] { return state }
        #endif
        let folder = item.url.deletingLastPathComponent()
        let inCloud = cloudFolders[folder.path] ?? CloudFiles.isCloudFolder(folder)
        cloudFolders[folder.path] = inCloud
        return CloudFiles.state(of: item.url, inCloudFolder: inCloud)
    }

    /// While rows of the cloud are shown, every two seconds: a download
    /// changes the file alone, and its folder does not tell.
    private func followCloud() {
        guard cloudTimer == nil else { return }
        cloudTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                self.checkCloud()
            }
        }
    }

    private func checkCloud() {
        guard !cloudShown.isEmpty else {
            cloudTimer?.invalidate()
            cloudTimer = nil
            return
        }
        // Only the panel on show; a tab behind another waits.
        guard let window = view.window, window.occlusionState.contains(.visible) else { return }
        let rows = table.rows(in: table.visibleRect)
        guard rows.length > 0, let range = Range(rows) else { return }
        let changed = range.clamped(to: 0..<items.count).filter { row in
            cloudState(of: items[row]) != cloudShown[items[row].url.path]
        }
        reloadNames(IndexSet(changed))
    }

    /// Draws the names of some rows again; cursor and marks stay.
    private func reloadNames(_ rows: IndexSet) {
        let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier(SortKey.name.rawValue))
        guard !rows.isEmpty, column >= 0 else { return }
        table.reloadData(forRowIndexes: rows, columnIndexes: [column])
    }

    @objc private func cloudPreferenceChanged(_ notification: Notification) {
        cloudFolders = [:]
        reloadNames(IndexSet(integersIn: 0..<items.count))
    }

    #if DEBUG
    /// States given to names, for the scripted checks: only macOS can make
    /// a file of the cloud.
    static var debugCloud: [String: CloudState] = [:]

    /// The rows as drawn, with the mark over their icons.
    func debugCloudRows() -> String {
        let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier(SortKey.name.rawValue))
        let lines = items.indices.prefix(40).map { row -> String in
            let cell = table.view(atColumn: column, row: row, makeIfNecessary: true) as? FileCellView
            let shown = cell?.badgeView?.isHidden == false
            return "  \(shown ? cell?.badgeView?.toolTip ?? "?" : "-")\t\(items[row].name)"
        }
        return "cloud:\n" + lines.joined(separator: "\n")
    }
    #endif

    // MARK: - Recent changes

    /// Folders with something changed inside lately, by path.
    private var recentFolders = Set<String>()
    private var recentScan: StopFlag?
    private var recentTimer: Timer?

    /// From when changes are highlighted; nil when they are not.
    private var recentThreshold: Date? {
        let preferences = Preferences.shared
        guard preferences.highlightsRecentChanges, history == nil else { return nil }
        return RecentChanges.threshold(period: preferences.recentChangesPeriod, mark: preferences.recentChangesMark)
    }

    func isRecent(_ item: FileItem) -> Bool {
        guard !item.isParentEntry, let threshold = recentThreshold else { return false }
        return RecentChanges.isRecent(item.modified, since: threshold)
            || item.isDirectory && recentFolders.contains(item.url.path)
    }

    private func recentDescription(of item: FileItem) -> String {
        if let modified = item.modified, let threshold = recentThreshold, modified >= threshold {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = Locale(identifier: Localization.language)
            return L("Modificato %@", formatter.localizedString(for: modified, relativeTo: Date()))
        }
        return L("Contiene file modificati da poco")
    }

    /// Another theme, light or dark, or another font: the rows are drawn again.
    @objc private func themeChanged(_ notification: Notification) {
        table.rowHeight = AppTheme.shared.rowHeight
        table.backgroundColor = AppTheme.shared.color(.panelBackground)
        header.refreshColors()
        let row = table.selectedRow
        table.reloadData()
        if row >= 0, row < items.count { table.selectRowIndexes([row], byExtendingSelection: false) }
    }

    @objc private func recentPreferenceChanged(_ notification: Notification) {
        followRecentChanges()
        if recentThreshold == nil { recentFolders = [] }
        updateRecentRows()
        checkRecentChanges(restart: true)
    }

    /// While changes are highlighted, every few seconds: the folders are
    /// looked into again, files written in place are noticed, and rows
    /// whose change has become old lose their colour.
    private func followRecentChanges() {
        guard Preferences.shared.highlightsRecentChanges else {
            recentTimer?.invalidate()
            recentTimer = nil
            return
        }
        guard recentTimer == nil else { return }
        recentTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                // Only the panel on show; a tab behind another waits.
                guard self.view.window != nil else { return }
                self.checkRecentChanges()
            }
        }
    }

    private func updateRecentRows() {
        table.enumerateAvailableRowViews { view, row in
            guard let view = view as? CursorRowView, items.indices.contains(row) else { return }
            view.tint = isRecent(items[row]) ? AppTheme.shared.color(.recent) : nil
        }
        updateFooter()
    }

    /// Looks, in the background, into the folders of the list for recent
    /// changes, and at the dates of its files, which a file written in
    /// place changes without its folder telling.
    /// With `restart` a look already under way is dropped: the list changed.
    private func checkRecentChanges(restart: Bool = false) {
        guard let threshold = recentThreshold, isViewLoaded, remote == nil else { return }
        if restart {
            recentScan?.stop()
            recentScan = nil
        }
        guard recentScan == nil else { return }
        let flag = StopFlag()
        recentScan = flag
        let inArchive = archive != nil
        let folders = items.filter { $0.isDirectory && !$0.isParentEntry && !$0.isPackage && !$0.isSymlink }
            .map(\.url)
        let files = inArchive ? [] : items.filter { !$0.isDirectory && !$0.isParentEntry }.map { ($0.url, $0.modified) }
        Task.detached(priority: .utility) {
            var found = Set<String>()
            if !inArchive {
                for url in folders where !flag.isStopped {
                    if RecentChanges.folderHasChanges(url, since: threshold, shouldStop: { flag.isStopped }) {
                        found.insert(url.path)
                    }
                }
            }
            let stale = files.contains { url, known in
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate != known
            }
            let result = found
            await MainActor.run { [weak self] in
                guard let self, self.recentScan === flag else { return }
                self.recentScan = nil
                self.recentFolders = result
                if stale { self.refresh() } else { self.updateRecentRows() }
            }
        }
    }

    private var notice: String?
    private var noticeToken = 0

    /// A message in the status line for a few seconds, such as what a
    /// command has done; `details` is its tooltip.
    func showNotice(_ text: String, details: String? = nil) {
        notice = text
        noticeToken += 1
        let token = noticeToken
        footer.toolTip = details
        updateFooter()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.noticeToken == token else { return }
            self.notice = nil
            self.footer.toolTip = nil
            self.updateFooter()
        }
    }

    #if DEBUG
    /// For the scripted checks: the button pressed on a row and held, as
    /// the mouse would; the field opens once the delay is over.
    func debugLongPress(onItemNamed name: String) -> Bool {
        guard let row = items.firstIndex(where: { $0.name == name }), let window = view.window else { return false }
        let rect = table.rect(ofRow: row)
        let point = table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        guard let event = NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return false }
        table.mouseDown(with: event)
        return true
    }

    /// The text of the field that edits a name in place, if one is open.
    var debugRenameField: String? { table.inPlaceEditor?.text }
    #endif

    #if DEBUG
    var debugFooter: String { footer.stringValue + (footer.toolTip.map { "\n  " + $0.replacingOccurrences(of: "\n", with: "\n  ") } ?? "") }
    #endif

    private func updateFooter() {
        if let notice {
            footer.stringValue = notice
            return
        }
        if history != nil {
            // Who made the commit under the cursor, and how many there are.
            let count = items.count - 1
            var text = count >= Self.historyLimit ? L("I %d commit più recenti", count) : L("Commit: %d", count)
            if let commit = cursorCommit { text = Self.describe(commit) + "  ·  " + text }
            footer.stringValue = text
            return
        }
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
        if recentThreshold != nil {
            let recent = entries.filter { isRecent($0) }.count
            if recent > 0 { text += "  ·  " + L("Modificati da poco: %d", recent) }
        }
        let values = try? currentURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage {
            text += "  ·  " + L("%@ liberi", Format.roundedBytes(free))
        }
        // A server with no SFTP, worked with through its shell.
        if let remote, let note = RemoteSessions.shared.connection(for: remote).note {
            text += "  ·  " + note
        }
        if !quickFilter.isEmpty {
            let hidden = allItems.filter { !$0.isParentEntry }.count - entries.count
            text = L("Filtro «%@»: %d nascosti", quickFilter, hidden) + "  ·  " + text
        }
        footer.stringValue = text
    }
}

// MARK: - Quick filter

extension PanelViewController: NSSearchFieldDelegate {
    /// View → Quick Filter (Option+Cmd+F): the field above the list; again,
    /// with the field in use, it closes and every row comes back.
    func toggleQuickFilter() {
        if !filterBar.isHidden, view.window?.firstResponder === filterField.currentEditor() {
            closeQuickFilter(refilter: true)
            focus()
            return
        }
        filterBar.isHidden = false
        filterBarHeight?.constant = 28
        view.window?.makeFirstResponder(filterField)
    }

    /// Every row again, the field hidden; `refilter` shows the rows now.
    func closeQuickFilter(refilter: Bool) {
        guard !filterBar.isHidden || !quickFilter.isEmpty else { return }
        filterField.stringValue = ""
        filterBar.isHidden = true
        filterBarHeight?.constant = 0
        setQuickFilter("", reload: refilter)
    }

    /// Keeps the rows that match, the cursor on the same item when it is
    /// still there.
    func setQuickFilter(_ text: String, reload: Bool = true) {
        guard text != quickFilter else { return }
        quickFilter = text
        guard reload else { return }
        let cursorName = cursorItem?.name
        // Marks on hidden rows stay, for when they show again; commands
        // act on what is shown.
        setRows(allItems)
        table.reloadData()
        restoreCursor(name: cursorName, fallbackRow: items.count > 1 ? 1 : 0)
        updateFooter()
        delegate?.panelCursorDidChange(self)
    }

    func controlTextDidChange(_ notification: Notification) {
        guard (notification.object as? NSSearchField) === filterField else { return }
        setQuickFilter(filterField.stringValue)
    }

    /// Return or Down goes to the rows, keeping the filter; Esc closes it.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard control === filterField else { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:)):
            focus()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            closeQuickFilter(refilter: true)
            focus()
            return true
        default:
            return false
        }
    }

    #if DEBUG
    var debugQuickFilter: String { quickFilter }
    #endif
}
