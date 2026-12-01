import AppKit
import BiforaCore

/// A table that opens its row with Return and goes up with Backspace.
private final class SpaceTableView: NSTableView {
    var onOpen: (() -> Void)?
    var onUp: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case Key.returnKey, Key.keypadEnter: onOpen?()
        case Key.backspace: onUp?()
        default: super.keyDown(with: event)
        }
    }
}

/// Lays out a window of the disk space: a line on top, the table, a line
/// of status and buttons below.
@MainActor
private func spaceLayout(in window: NSWindow, top: NSView, table: NSTableView, bottom: [NSView]) {
    table.usesAlternatingRowBackgroundColors = true
    table.style = .plain
    table.rowHeight = 20
    let scroll = NSScrollView()
    scroll.documentView = table
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .bezelBorder
    let spacer = NSView()
    spacer.setContentHuggingPriority(.init(1), for: .horizontal)
    var line = bottom
    line.insert(spacer, at: 1)
    let lower = NSStackView(views: line)
    let stack = NSStackView(views: [top, scroll, lower])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
    stack.translatesAutoresizingMaskIntoConstraints = false
    for view in [top, scroll, lower] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true }
    scroll.setContentHuggingPriority(.init(1), for: .vertical)
    let root = NSView()
    root.addSubview(stack)
    NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
        stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        stack.topAnchor.constraint(equalTo: root.topAnchor),
        stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
    ])
    window.contentView = root
}

@MainActor
private func spaceButton(_ title: String, _ action: Selector, target: AnyObject, tip: String) -> NSButton {
    let button = NSButton(title: title, target: target, action: action)
    button.bezelStyle = .rounded
    button.toolTip = tip
    return button
}

@MainActor
private func addColumns(_ table: NSTableView, _ columns: [(String, String, CGFloat)]) {
    for (identifier, title, width) in columns {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
        column.title = title
        column.width = width
        table.addTableColumn(column)
    }
}

@MainActor
private func number(_ value: Int) -> String {
    Preferences.shared.formatter.decimalNumber(Double(value), maxDecimals: 0)
}

// MARK: - What takes space

/// Tools → What Takes Space: the folder of the panel read once, then
/// shown a level at a time, largest first, down into any folder.
@MainActor
final class DiskUsageWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static var open: [DiskUsageWindowController] = []

    #if DEBUG
    static var debugFrontmost: DiskUsageWindowController? { open.last }
    #endif

    static func show(_ folder: URL, onReveal: @escaping (URL) -> Void) {
        let controller = DiskUsageWindowController(root: folder.standardizedFileURL, onReveal: onReveal)
        open.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.scan()
    }

    private let root: URL
    private let onReveal: (URL) -> Void
    private var tree: DiskUsageTree?
    private var folder: URL
    private var entries: [SpaceEntry] = []
    private let stop = StopFlag()

    private let table = SpaceTableView()
    private let pathLabel = NSTextField(labelWithString: "")
    private let upButton = NSButton()
    private let statusLabel = NSTextField(labelWithString: "")
    private var revealButton = NSButton()
    private var trashButton = NSButton()

    private init(root: URL, onReveal: @escaping (URL) -> Void) {
        self.root = root
        self.folder = root
        self.onReveal = onReveal
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = L("Cosa occupa spazio in %@", root.path == "/" ? "/" : root.lastPathComponent)
        window.minSize = NSSize(width: 480, height: 300)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        upButton.image = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: L("Cartella superiore"))
        upButton.bezelStyle = .rounded
        upButton.toolTip = L("Cartella superiore (⌫)")
        upButton.target = self
        upButton.action = #selector(goUp(_:))
        pathLabel.lineBreakMode = .byTruncatingHead
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let top = NSStackView(views: [upButton, pathLabel])

        addColumns(table, [("name", L("Nome"), 330), ("size", L("Su disco"), 100), ("share", L("Quota"), 200)])
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = false
        table.target = self
        table.doubleAction = #selector(openRow(_:))
        table.onOpen = { [weak self] in self?.openRow(nil) }
        table.onUp = { [weak self] in self?.goUp(nil) }

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        revealButton = spaceButton(L("Mostra nel pannello"), #selector(reveal(_:)), target: self,
                                   tip: L("Porta il pannello attivo sull'elemento scelto"))
        trashButton = spaceButton(L("Sposta nel Cestino"), #selector(trash(_:)), target: self,
                                  tip: L("Sposta nel Cestino l'elemento scelto"))
        spaceLayout(in: window, top: top, table: table, bottom: [statusLabel, revealButton, trashButton])
        window.center()
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func scan() {
        statusLabel.stringValue = L("Lettura…")
        let root = root, flag = stop
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tree = DiskUsage.scan(root, shouldStop: { flag.isStopped }) { count in
                DispatchQueue.main.async {
                    guard !flag.isStopped else { return }
                    self?.statusLabel.stringValue = L("Lettura… %@ cartelle", number(count))
                }
            }
            DispatchQueue.main.async {
                guard let self, !flag.isStopped else { return }
                self.tree = tree
                self.show(self.folder)
            }
        }
    }

    private func show(_ target: URL, selecting name: String? = nil) {
        guard let tree else { return }
        folder = target
        entries = DiskUsage.entries(of: target, in: tree)
        table.reloadData()
        let row = name.flatMap { name in entries.firstIndex { $0.name == name } } ?? 0
        if !entries.isEmpty {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
        window?.makeFirstResponder(table)
        update()
    }

    private var folderSize: Int64 { tree?.sizes[folder.path] ?? 0 }

    private func update() {
        pathLabel.stringValue = (folder.path as NSString).abbreviatingWithTildeInPath
        upButton.isEnabled = tree != nil && folder.path != root.path
        let chosen = table.selectedRow >= 0 && table.selectedRow < entries.count
        revealButton.isEnabled = chosen
        trashButton.isEnabled = chosen
        guard let tree else { return }
        var text = L("%@ su disco in %@ elementi", Format.bytes(folderSize), number(entries.count))
        if folder.path == root.path { text += "  ·  " + L("cartelle lette: %@", number(tree.folders)) }
        statusLabel.stringValue = text
    }

    @objc private func openRow(_ sender: Any?) {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard entries.indices.contains(row) else { return }
        let entry = entries[row]
        if entry.isDirectory {
            show(entry.url)
        } else {
            reveal(nil)
        }
    }

    @objc private func goUp(_ sender: Any?) {
        guard tree != nil, folder.path != root.path else { return NSSound.beep() }
        let name = folder.lastPathComponent
        show(folder.deletingLastPathComponent(), selecting: name)
    }

    @objc private func reveal(_ sender: Any?) {
        guard entries.indices.contains(table.selectedRow) else { return }
        onReveal(entries[table.selectedRow].url)
    }

    @objc private func trash(_ sender: Any?) {
        guard entries.indices.contains(table.selectedRow) else { return }
        let entry = entries[table.selectedRow]
        guard Prompt.confirm(
            title: L("Spostare «%@» nel Cestino?", entry.name),
            message: L("Libera %@ quando il Cestino viene svuotato.", Format.bytes(entry.size)),
            okTitle: L("Sposta nel Cestino"), scriptable: true) else { return }
        do {
            try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
        } catch {
            Prompt.error(error)
            return
        }
        tree?.remove(entry.url, size: entry.size)
        let row = table.selectedRow
        show(folder)
        if !entries.isEmpty {
            table.selectRowIndexes(IndexSet(integer: min(row, entries.count - 1)), byExtendingSelection: false)
        }
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableViewSelectionDidChange(_ notification: Notification) { update() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, entries.indices.contains(row) else { return nil }
        let entry = entries[row]
        let share = folderSize > 0 ? Double(entry.size) / Double(folderSize) : 0
        if identifier.rawValue == "share" {
            let bar = tableView.makeView(withIdentifier: identifier, owner: self) as? NSLevelIndicator ?? {
                let bar = NSLevelIndicator()
                bar.identifier = identifier
                bar.levelIndicatorStyle = .continuousCapacity
                bar.minValue = 0
                bar.maxValue = 1
                bar.fillColor = .controlAccentColor
                bar.warningValue = 2
                bar.criticalValue = 2
                return bar
            }()
            bar.doubleValue = share
            bar.toolTip = Preferences.shared.formatter.decimalNumber(share * 100, maxDecimals: 1) + "%"
            return bar
        }
        let field = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.allowsExpansionToolTips = true
            field.lineBreakMode = .byTruncatingMiddle
            field.font = .systemFont(ofSize: 12)
            if identifier.rawValue == "size" { field.alignment = .right }
            return field
        }()
        if identifier.rawValue == "name" {
            field.stringValue = entry.isDirectory ? entry.name + "/" : entry.name
            field.toolTip = entry.url.path
        } else {
            field.stringValue = Format.bytes(entry.size)
        }
        return field
    }

    func windowWillClose(_ notification: Notification) {
        stop.stop()
        Self.open.removeAll { $0 === self }
    }

    #if DEBUG
    var debugText: String {
        ([window?.title ?? "", pathLabel.stringValue, statusLabel.stringValue]
            + entries.map { "  \($0.isDirectory ? $0.name + "/" : $0.name)  \(Format.bytes($0.size))" }).joined(separator: "\n")
    }

    var debugReady: Bool { tree != nil }

    /// Goes into a folder by name, or up with "..".
    func debugOpen(_ name: String) {
        if name == ".." { return goUp(nil) }
        guard let row = entries.firstIndex(where: { $0.name == name }) else { return }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        openRow(nil)
    }

    func debugTrash(_ name: String) {
        guard let row = entries.firstIndex(where: { $0.name == name }) else { return }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        trash(nil)
    }
    #endif
}

// MARK: - Build folders

/// Tools → Clean Up Build Folders: the folders that build tools and
/// package managers make again by themselves, under the folder of the
/// panel (and Xcode's DerivedData, if asked), to move to the Trash.
@MainActor
final class CleanupWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static var open: [CleanupWindowController] = []

    #if DEBUG
    static var debugFrontmost: CleanupWindowController? { open.last }
    #endif

    static func show(_ folder: URL, onReveal: @escaping (URL) -> Void) {
        let controller = CleanupWindowController(root: folder.standardizedFileURL, onReveal: onReveal)
        open.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.scan()
    }

    private struct Row {
        let folder: BuildFolder
        var size: Int64?
        var modified: Date?
        /// Git keeps files in it: it is not offered.
        var tracked = false
        var chosen = true
    }

    private let root: URL
    private let onReveal: (URL) -> Void
    private var rows: [Row] = []
    private var stop = StopFlag()
    private var scanning = false
    private var trashing = false

    private let table = SpaceTableView()
    private let derivedDataBox = NSButton(checkboxWithTitle: L("Anche la DerivedData di Xcode"), target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private var revealButton = NSButton()
    private var trashButton = NSButton()

    private static let derivedDataKey = "cleanupIncludesDerivedData"

    private init(root: URL, onReveal: @escaping (URL) -> Void) {
        self.root = root
        self.onReveal = onReveal
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = L("Cartelle di build in %@", root.path == "/" ? "/" : root.lastPathComponent)
        window.minSize = NSSize(width: 560, height: 280)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let note = NSTextField(wrappingLabelWithString: L(
            "Cartelle che gli strumenti rifanno da soli: node_modules accanto a package.json, .build accanto a Package.swift, target accanto a Cargo.toml o pom.xml, bin e obj accanto a un progetto .NET, e altre. Vanno nel Cestino."))
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        derivedDataBox.target = self
        derivedDataBox.action = #selector(derivedDataChanged(_:))
        derivedDataBox.state = UserDefaults.standard.bool(forKey: Self.derivedDataKey) ? .on : .off
        derivedDataBox.toolTip = L("Le cartelle di ~/Library/Developer/Xcode/DerivedData, una per progetto")
        let top = NSStackView(views: [note, derivedDataBox])
        top.orientation = .vertical
        top.alignment = .leading

        addColumns(table, [("chosen", "", 24), ("project", L("Progetto"), 250), ("folder", L("Cartella"), 110),
                           ("tool", L("Strumento"), 150), ("size", L("Su disco"), 80), ("modified", L("Modificata"), 170)])
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        table.target = self
        table.doubleAction = #selector(reveal(_:))
        table.onOpen = { [weak self] in self?.reveal(nil) }

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        revealButton = spaceButton(L("Mostra nel pannello"), #selector(reveal(_:)), target: self,
                                   tip: L("Porta il pannello attivo sulla cartella scelta"))
        trashButton = spaceButton(L("Sposta nel Cestino"), #selector(trash(_:)), target: self,
                                  tip: L("Sposta nel Cestino le cartelle spuntate"))
        spaceLayout(in: window, top: top, table: table, bottom: [statusLabel, revealButton, trashButton])
        window.initialFirstResponder = table
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func derivedDataChanged(_ sender: Any?) {
        UserDefaults.standard.set(derivedDataBox.state == .on, forKey: Self.derivedDataKey)
        scan()
    }

    /// Finds the folders, then measures them one by one.
    private func scan() {
        stop.stop()
        let flag = StopFlag()
        stop = flag
        rows = []
        table.reloadData()
        scanning = true
        update()
        let root = root, withDerivedData = derivedDataBox.state == .on
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var lastReport = Date.distantPast
            var found = BuildFolders.find(in: root, shouldStop: { flag.isStopped }) { url in
                guard Date().timeIntervalSince(lastReport) > 0.2 else { return }
                lastReport = Date()
                DispatchQueue.main.async {
                    guard !flag.isStopped else { return }
                    self?.statusLabel.stringValue = L("Ricerca in %@…", (url.path as NSString).abbreviatingWithTildeInPath)
                }
            }
            if withDerivedData {
                let known = Set(found.map(\.url.path))
                found += BuildFolders.xcodeDerivedData().filter { !known.contains($0.url.path) }
            }
            DispatchQueue.main.async {
                guard let self, !flag.isStopped else { return }
                self.rows = found.map { Row(folder: $0) }
                self.table.reloadData()
                self.update()
            }
            for (index, folder) in found.enumerated() {
                if flag.isStopped { return }
                let tracked = BuildFolders.holdsTrackedFiles(folder.url)
                let size = DiskUsage.size(of: folder.url, shouldStop: { flag.isStopped })
                let modified = (try? folder.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                DispatchQueue.main.async {
                    guard let self, !flag.isStopped, self.rows.indices.contains(index) else { return }
                    self.rows[index].size = size
                    self.rows[index].modified = modified
                    self.rows[index].tracked = tracked
                    if tracked { self.rows[index].chosen = false }
                    self.table.reloadData(forRowIndexes: IndexSet(integer: index), columnIndexes: IndexSet(0..<self.table.numberOfColumns))
                    self.update()
                }
            }
            DispatchQueue.main.async {
                guard let self, !flag.isStopped else { return }
                self.scanning = false
                // The largest first, once all are measured.
                let selected = Set(self.table.selectedRowIndexes.map { self.rows[$0].folder.url })
                self.rows.sort { ($0.size ?? 0) > ($1.size ?? 0) }
                self.table.reloadData()
                self.table.selectRowIndexes(IndexSet(self.rows.indices.filter { selected.contains(self.rows[$0].folder.url) }),
                                            byExtendingSelection: false)
                self.update()
            }
        }
    }

    private var chosenRows: [Row] { rows.filter { $0.chosen && !$0.tracked } }

    private func update() {
        let chosen = chosenRows
        let chosenBytes = chosen.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        let allBytes = rows.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        trashButton.isEnabled = !scanning && !trashing && !chosen.isEmpty
        revealButton.isEnabled = !table.selectedRowIndexes.isEmpty
        if scanning && rows.isEmpty { return }
        var text = rows.isEmpty
            ? L("Nessuna cartella di build.")
            : L("Cartelle: %@, %@ in tutto  ·  spuntate: %@, %@", number(rows.count), Format.bytes(allBytes),
                number(chosen.count), Format.bytes(chosenBytes))
        let tracked = rows.filter(\.tracked).count
        if tracked > 0 { text += "  ·  " + L("con file tenuti da git, lasciate stare: %@", number(tracked)) }
        if scanning { text = L("Misura in corso…") + "  " + text }
        statusLabel.stringValue = text
    }

    private func projectName(_ folder: BuildFolder) -> String {
        if folder.tool == "Xcode", folder.url.deletingLastPathComponent().lastPathComponent == "DerivedData",
           folder.url.path.contains("/Library/Developer/Xcode/") {
            return "DerivedData: " + BuildFolders.derivedDataProject(folder.url.lastPathComponent)
        }
        let project = folder.project
        if project.path == root.path { return project.lastPathComponent }
        if project.path.hasPrefix(root.path + "/") {
            return String(project.path.dropFirst(root.path == "/" ? 1 : root.path.count + 1))
        }
        return (project.path as NSString).abbreviatingWithTildeInPath
    }

    @objc private func toggleChosen(_ sender: NSButton) {
        let row = table.row(for: sender)
        guard rows.indices.contains(row), !rows[row].tracked else { return }
        rows[row].chosen = sender.state == .on
        update()
    }

    @objc private func reveal(_ sender: Any?) {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRowIndexes.first ?? -1
        guard rows.indices.contains(row) else { return }
        onReveal(rows[row].folder.url)
    }

    @objc private func trash(_ sender: Any?) {
        let chosen = chosenRows
        guard !chosen.isEmpty else { return }
        let bytes = chosen.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        let tools = Array(Set(chosen.map(\.folder.tool))).sorted().joined(separator: ", ")
        guard Prompt.confirm(
            title: chosen.count == 1 ? L("Spostare «%@» nel Cestino?", chosen[0].folder.url.lastPathComponent)
                : L("Spostare %@ cartelle nel Cestino?", number(chosen.count)),
            message: L("Liberano %@ quando il Cestino viene svuotato. %@ le rifà alla prossima installazione o build.",
                       Format.bytes(bytes), tools),
            okTitle: L("Sposta nel Cestino"), scriptable: true) else { return }
        trashing = true
        update()
        let urls = chosen.map(\.folder.url)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var gone: [URL] = []
            var failure: Error?
            for url in urls {
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    gone.append(url)
                } catch {
                    failure = error
                }
                let count = gone.count
                DispatchQueue.main.async {
                    self?.statusLabel.stringValue = L("Nel Cestino: %@ di %@", number(count), number(urls.count))
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.trashing = false
                let removed = Set(gone)
                self.rows.removeAll { removed.contains($0.folder.url) }
                self.table.reloadData()
                self.update()
                if let failure { Prompt.error(failure) }
            }
        }
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableViewSelectionDidChange(_ notification: Notification) { update() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, rows.indices.contains(row) else { return nil }
        let item = rows[row]
        if identifier.rawValue == "chosen" {
            let box = tableView.makeView(withIdentifier: identifier, owner: self) as? NSButton ?? {
                let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleChosen(_:)))
                box.identifier = identifier
                return box
            }()
            box.state = item.chosen && !item.tracked ? .on : .off
            box.isEnabled = !item.tracked
            box.toolTip = item.tracked ? L("Git tiene dei file in questa cartella: non è solo una cartella di build") : nil
            return box
        }
        let field = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.allowsExpansionToolTips = true
            field.lineBreakMode = identifier.rawValue == "project" ? .byTruncatingHead : .byTruncatingTail
            field.font = .systemFont(ofSize: 12)
            if identifier.rawValue == "size" { field.alignment = .right }
            return field
        }()
        field.textColor = item.tracked ? .tertiaryLabelColor : .labelColor
        field.toolTip = nil
        switch identifier.rawValue {
        case "project":
            field.stringValue = projectName(item.folder)
            field.toolTip = item.folder.url.path
        case "folder": field.stringValue = item.folder.url.lastPathComponent
        case "tool": field.stringValue = item.folder.tool
        case "size": field.stringValue = item.size.map(Format.bytes) ?? "…"
        default: field.stringValue = item.modified.map(Format.date) ?? ""
        }
        return field
    }

    func windowWillClose(_ notification: Notification) {
        stop.stop()
        Self.open.removeAll { $0 === self }
    }

    #if DEBUG
    var debugText: String {
        ([window?.title ?? "", statusLabel.stringValue] + rows.map { row in
            let mark = row.tracked ? "git" : row.chosen ? "[x]" : "[ ]"
            return "  \(mark) \(projectName(row.folder))  \(row.folder.url.lastPathComponent)  \(row.folder.tool)  \(row.size.map(Format.bytes) ?? "…")"
        }).joined(separator: "\n")
    }

    var debugReady: Bool { !scanning && !trashing }

    /// Unticks the rows of the projects named.
    func debugUntick(_ projects: [String]) {
        for index in rows.indices where projects.contains(projectName(rows[index].folder)) { rows[index].chosen = false }
        table.reloadData()
        update()
    }

    func debugTrash() { trash(nil) }
    #endif
}
