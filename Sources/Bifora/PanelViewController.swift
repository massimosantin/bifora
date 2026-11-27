import AppKit
import BiforaCore

@MainActor
protocol PanelDelegate: AnyObject {
    func panelDidBecomeActive(_ panel: PanelViewController)
    func panelCursorDidChange(_ panel: PanelViewController)
    func panelWantsSwitch(_ panel: PanelViewController)
    func panelDidNavigate(_ panel: PanelViewController)
    /// A key pressed in the file list, offered to the command line first.
    func panel(_ panel: PanelViewController, interceptKey event: NSEvent) -> Bool
}

/// One of the two file panels: path header, file list, status line.
final class PanelViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    weak var delegate: PanelDelegate?
    let table = FileTableView()

    private let header = PathHeaderView()
    private let footer = ElasticLabel(labelWithString: "")
    private let scrollView = NSScrollView()

    private(set) var currentURL: URL
    private(set) var items: [FileItem] = []
    private(set) var sortOrder: FileSortOrder
    /// Names of the marked (multi-selected) items of the current directory.
    private var marked = Set<String>()
    /// Directory sizes computed on demand with Space, by name.
    private var computedSizes: [String: Int64] = [:]
    private var watcher: DirectoryWatcher?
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
        addColumn(.name, title: "Nome", width: 280, minWidth: 120, resizes: true)
        addColumn(.ext, title: "Est.", width: 56, minWidth: 36)
        addColumn(.size, title: "Dimensione", width: 86, minWidth: 60, alignment: .right)
        addColumn(.date, title: "Data", width: 126, minWidth: 80)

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
    }

    /// Short name shown on the tab of this panel.
    var tabTitle: String {
        currentURL.path == "/" ? "/" : currentURL.lastPathComponent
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
        var list = DirectoryLoader.sort(
            try DirectoryLoader.load(url, showHidden: showHidden), by: sortOrder)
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
        items = list
        marked.removeAll()
        computedSizes.removeAll()
        table.reloadData()
        restoreCursor(name: name, fallbackRow: 0)
        header.path = (target.path as NSString).abbreviatingWithTildeInPath
        updateFooter()
        watcher = DirectoryWatcher(url: target) { [weak self] in self?.refresh() }
        delegate?.panelDidNavigate(self)
        delegate?.panelCursorDidChange(self)
        return true
    }

    /// Reloads the current directory keeping cursor and marks where possible.
    /// Does nothing for a tab that has never been shown.
    func refresh(cursorOn name: String? = nil) {
        guard isViewLoaded else { return }
        var url = currentURL
        while url.path != "/" && !Self.isDirectory(url) {
            url = url.deletingLastPathComponent()
        }
        if url.path != currentURL.path {
            // The directory was removed or renamed: fall back to the nearest ancestor.
            navigate(to: url, recordHistory: false, presentErrors: false)
            return
        }
        guard let list = try? loadItems(url) else { return }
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

    /// Enter on the cursor: enter a directory, or open a file with its default app.
    func openCursorItem(enterPackages: Bool = false) {
        guard let item = cursorItem else { return }
        if item.isParentEntry {
            goParent()
        } else if item.isNavigable || (enterPackages && item.isDirectory) {
            navigate(to: item.url)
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
            ("Apri", #selector(MainWindowController.openItem(_:))),
            ("Apri in una nuova scheda", #selector(MainWindowController.openInNewTab(_:))),
            ("Visualizza", #selector(MainWindowController.viewFile(_:))),
            ("Modifica", #selector(MainWindowController.editFile(_:))),
            nil,
            ("Copia…", #selector(MainWindowController.copyFiles(_:))),
            ("Sposta/Rinomina…", #selector(MainWindowController.moveFiles(_:))),
            ("Rinomina…", #selector(MainWindowController.renameFile(_:))),
            ("Sposta nel Cestino", #selector(MainWindowController.trashFiles(_:))),
            nil,
            ("Nuova cartella…", #selector(MainWindowController.newFolder(_:))),
            ("Mostra nel Finder", #selector(MainWindowController.revealInFinder(_:))),
            ("Copia percorso", #selector(MainWindowController.copyPath(_:))),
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

    // MARK: - Table data

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        CursorRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, items.indices.contains(row),
              let key = SortKey(rawValue: column.identifier.rawValue) else { return nil }
        let item = items[row]
        let cell = tableView.makeView(withIdentifier: column.identifier, owner: nil) as? FileCellView
            ?? FileCellView(
                identifier: column.identifier,
                showsIcon: key == .name,
                alignment: key == .size ? .right : .left)

        let text: String
        switch key {
        case .name:
            text = item.baseName
            cell.imageView?.image = icon(for: item)
            cell.imageView?.alphaValue = item.isHidden ? 0.5 : 1
        case .ext:
            text = item.ext
        case .size:
            text = sizeText(for: item)
        case .date:
            text = item.isParentEntry ? "" : (item.modified.map(Format.date.string(from:)) ?? "")
        }
        cell.textField?.stringValue = text
        if marked.contains(item.name) {
            cell.textField?.textColor = .systemRed
        } else {
            cell.textField?.textColor = item.isHidden ? .secondaryLabelColor : .labelColor
        }
        return cell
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
        return NSWorkspace.shared.icon(forFile: item.url.path)
    }

    private func sizeText(for item: FileItem) -> String {
        if item.isParentEntry { return "" }
        if item.isDirectory {
            if let size = computedSizes[item.name] { return Format.bytes(size) }
            return item.isPackage ? "<PKG>" : "<DIR>"
        }
        return Format.bytes(item.size)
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
            text = "\(entries.count - folders) file, \(folders) cartelle — \(Format.bytes(total))"
        } else {
            let selection = entries.filter { marked.contains($0.name) }
            let selectedSize = selection.reduce(Int64(0)) { $0 + size(of: $1) }
            text = "Selezionati \(selection.count) di \(entries.count) — \(Format.bytes(selectedSize)) di \(Format.bytes(total))"
        }
        let values = try? currentURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage {
            text += "  ·  \(Format.bytes(free)) liberi"
        }
        footer.stringValue = text
    }
}
