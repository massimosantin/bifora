import AppKit
import BiforaCore

/// Go → Go to File (Cmd+P): a box over the window, as the quick open of an
/// editor. A few letters of the name find any file of the repository (or
/// of the folder shown, outside one); Return takes the panel there,
/// Cmd+Return opens the editor, Option+Return the viewer.
@MainActor
final class QuickOpenController: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = QuickOpenController()

    /// Outside a repository the walk stops after this many files.
    static let fileLimit = 100_000

    var onReveal: ((URL) -> Void)?

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private let panel: Panel
    private let field = NSTextField()
    private let table = NSTableView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var root = URL(fileURLWithPath: "/")
    private var paths: [String] = []
    private var results: [FuzzyResult] = []
    private var generation = 0
    /// The files of the folders already read, and when.
    private var cache: [URL: (paths: [String], read: Date)] = [:]
    private var loading: StopFlag?

    private override init() {
        panel = Panel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        buildViews()
    }

    var window: NSWindow? { panel }

    private func buildViews() {
        field.font = .systemFont(ofSize: 18)
        field.placeholderString = L("Vai al file: qualche lettera del nome")
        field.focusRingType = .none
        field.bezelStyle = .roundedBezel
        field.delegate = self

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 34
        table.style = .plain
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(chooseRow(_:))
        table.refusesFirstResponder = true
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        table.backgroundColor = .clear

        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle

        let stack = NSStackView(views: [field, scroll, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 30, left: 14, bottom: 10, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [field, scroll, statusLabel] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            stack.topAnchor.constraint(equalTo: background.topAnchor),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        panel.contentView = background
    }

    // MARK: - Showing

    /// Opens the box over `window`, ready to look in `root`.
    func show(root: URL, over window: NSWindow) {
        if root != self.root { field.stringValue = "" }
        self.root = root
        let frame = window.frame
        panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - 70))
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
        load()
    }

    private func close() {
        loading?.stop()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    /// The files under the root: those git knows in a repository, else all
    /// but hidden ones and the folders of dependencies, up to a limit.
    private func load() {
        if let cached = cache[root], Date().timeIntervalSince(cached.read) < 60 {
            paths = cached.paths
            filter()
            return
        }
        loading?.stop()
        let flag = StopFlag()
        loading = flag
        paths = []
        results = []
        table.reloadData()
        statusLabel.stringValue = L("Lettura dei file…")
        let root = self.root
        let limit = Self.fileLimit
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let gitRoot = Git.executable == nil ? nil : Git.locate(root)?.root
            var found: [String]
            if let gitRoot, gitRoot.standardizedFileURL.path == root.standardizedFileURL.path,
               let listed = try? Git.listFiles(in: root, root: gitRoot) {
                found = listed.map { ContextExport.relativePath(of: $0, from: root) }
            } else {
                found = Self.walk(root, limit: limit, stop: flag)
            }
            found.sort()
            let paths = found
            DispatchQueue.main.async {
                guard let self, !flag.isStopped, self.root == root else { return }
                self.loading = nil
                self.cache[root] = (paths, Date())
                self.paths = paths
                self.filter()
            }
        }
    }

    nonisolated private static func walk(_ root: URL, limit: Int, stop: StopFlag) -> [String] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(
            at: LinkedFolder.real(root), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var files: [String] = []
        for case let url as URL in walker {
            if stop.isStopped || files.count >= limit { break }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if ContextExport.skippedFolders.contains(url.lastPathComponent) { walker.skipDescendants() }
            } else if values?.isRegularFile == true {
                files.append(ContextExport.relativePath(of: url, from: root))
            }
        }
        return files
    }

    // MARK: - Filtering

    func controlTextDidChange(_ notification: Notification) {
        filter()
    }

    private func filter() {
        generation += 1
        let generation = self.generation
        let query = field.stringValue
        let paths = self.paths
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ranked = query.trimmingCharacters(in: .whitespaces).isEmpty
                ? Array(paths.prefix(100)).map { FuzzyResult(path: $0, score: 0, positions: []) }
                : FuzzyMatch.rank(query, paths)
            DispatchQueue.main.async {
                guard let self, generation == self.generation else { return }
                self.results = ranked
                self.table.reloadData()
                if !ranked.isEmpty { self.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
                let formatter = Preferences.shared.formatter
                let count = formatter.decimalNumber(Double(paths.count), maxDecimals: 0)
                let folder = (self.root.path as NSString).abbreviatingWithTildeInPath
                self.statusLabel.stringValue = (self.loading == nil ? L("%@ file in %@", count, folder) : L("Lettura dei file…"))
                    + "  ·  " + L("↩ vai  ·  ⌘↩ editor  ·  ⌥↩ visualizzatore")
            }
        }
    }

    // MARK: - Keys

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            move(by: 1)
        case #selector(NSResponder.moveUp(_:)):
            move(by: -1)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            choose(row: table.selectedRow, modifiers: NSApp.currentEvent?.modifierFlags ?? [])
        case #selector(NSResponder.cancelOperation(_:)):
            close()
        default:
            return false
        }
        return true
    }

    private func move(by step: Int) {
        guard !results.isEmpty else { return }
        let row = min(max(0, table.selectedRow + step), results.count - 1)
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    @objc private func chooseRow(_ sender: Any?) {
        choose(row: table.clickedRow, modifiers: [])
    }

    private func choose(row: Int, modifiers: NSEvent.ModifierFlags) {
        guard results.indices.contains(row) else { return NSSound.beep() }
        let url = root.appendingPathComponent(results[row].path)
        close()
        if modifiers.contains(.command) {
            EditorLauncher.open([url])
        } else if modifiers.contains(.option) {
            ViewerWindowController.show(url)
        } else {
            onReveal?(url)
        }
    }

    // MARK: - Rows

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard results.indices.contains(row) else { return nil }
        let result = results[row]
        let characters = Array(result.path)
        let nameStart = (characters.lastIndex(of: "/").map { $0 + 1 }) ?? 0
        let matched = Set(result.positions)

        func text(_ range: Range<Int>, size: CGFloat, color: NSColor, weight: NSFont.Weight) -> NSAttributedString {
            let string = NSMutableAttributedString()
            for index in range {
                let bold = matched.contains(index)
                string.append(NSAttributedString(string: String(characters[index]), attributes: [
                    .font: NSFont.systemFont(ofSize: size, weight: bold ? .heavy : weight),
                    .foregroundColor: bold ? NSColor.controlAccentColor : color,
                ]))
            }
            return string
        }
        let name = NSTextField(labelWithAttributedString: text(nameStart..<characters.count, size: 13, color: .labelColor, weight: .medium))
        let folder = NSTextField(labelWithAttributedString: text(
            0..<max(0, nameStart - 1), size: 11, color: .secondaryLabelColor, weight: .regular))
        for label in [name, folder] { label.lineBreakMode = .byTruncatingMiddle }
        let icon = NSImageView(image: PanelViewController.icon(forFile: root.appendingPathComponent(result.path)))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let lines = NSStackView(views: [name, folder])
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 0
        let cell = NSStackView(views: [icon, lines])
        cell.spacing = 8
        cell.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        return cell
    }

    #if DEBUG
    func debugType(_ text: String) {
        field.stringValue = text
        filter()
    }

    var debugText: String {
        ([statusLabel.stringValue] + results.prefix(10).map { "  \($0.path)  (\($0.score))" }).joined(separator: "\n")
    }

    func debugChoose(modifiers: NSEvent.ModifierFlags) {
        choose(row: max(0, table.selectedRow), modifiers: modifiers)
    }

    /// The box stays when the app is not active, for the snapshot.
    func debugKeepOpen() { panel.hidesOnDeactivate = false }
    #endif
}
