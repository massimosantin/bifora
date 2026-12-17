import AppKit
import BiforaCore

/// What the Help menu opens.
extension AppDelegate {
    static let repository = URL(string: "https://github.com/massimosantin/bifora")!

    /// Help → Bifora Manual (Cmd+?): the PDF inside the app, in the
    /// language of the interface; on GitHub when the app has none.
    @objc func showManual(_ sender: Any?) {
        let name = Localization.language == "it" ? "Bifora-Manuale-it" : "Bifora-Manual-en"
        if let url = Bundle.main.url(forResource: name, withExtension: "pdf") {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(Self.repository.appendingPathComponent("blob/main/docs/manual/\(name).md"))
        }
    }

    /// Help → Keyboard Shortcuts: every key of the menus, in a window.
    @objc func showShortcuts(_ sender: Any?) {
        ShortcutsWindowController.shared.show()
    }

    /// Help → What's New in This Version: its release on GitHub.
    @objc func showReleaseNotes(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        NSWorkspace.shared.open(version.isEmpty ? Self.repository.appendingPathComponent("releases")
                                                : Self.repository.appendingPathComponent("releases/tag/v\(version)"))
    }

    /// Help → Acknowledgements: the notices of what Bifora uses, laid out
    /// in the viewer; on GitHub when the app has none.
    @objc func showAcknowledgements(_ sender: Any?) {
        guard let url = Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "md") else {
            NSWorkspace.shared.open(Self.repository.appendingPathComponent("blob/main/THIRD-PARTY-NOTICES.md"))
            return
        }
        ViewerWindowController.show(url, formatted: true)
    }

    @objc func showRepository(_ sender: Any?) {
        NSWorkspace.shared.open(Self.repository)
    }

    /// Help → Report a Problem: a new issue on GitHub, with the versions
    /// of Bifora and of macOS already written.
    @objc func reportIssue(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        var components = URLComponents(url: Self.repository.appendingPathComponent("issues/new"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "body", value: "\n\n---\nBifora \(version), macOS \(system)")]
        if let url = components?.url { NSWorkspace.shared.open(url) }
    }
}

/// The keys of the menus, read from the menus themselves, so the list is
/// never out of date; typing filters it.
@MainActor
final class ShortcutsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    static let shared = ShortcutsWindowController()

    private struct Row {
        let menu: String
        let command: String
        let keys: String
    }

    private var all: [Row] = []
    private var rows: [Row] = []
    private let table = NSTableView()
    private let search = NSSearchField()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = L("Scorciatoie da tastiera")
        window.minSize = NSSize(width: 420, height: 300)
        window.isReleasedWhenClosed = false
        super.init(window: window)

        search.placeholderString = L("Cerca un comando o un tasto")
        search.delegate = self
        for (identifier, title, width) in [("menu", L("Menu"), 190.0), ("command", L("Comando"), 270.0), ("keys", L("Tasti"), 120.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 20
        table.usesAlternatingRowBackgroundColors = true
        table.style = .plain
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let stack = NSStackView(views: [search, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [search, scroll] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true }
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
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The keys of the file list that no menu shows.
    private static var listKeys: [Row] {
        let list = L("Elenco dei file")
        return [
            (L("Cambia pannello"), "⇥, ⇧⇥"),
            (L("Seleziona e scendi"), "Insert"),
            (L("Seleziona e scendi (e misura una cartella)"), L("Spazio")),
            (L("Seleziona salendo o scendendo"), "⇧↑, ⇧↓"),
            (L("Cartella superiore"), "⌫"),
            (L("Prima e ultima riga"), "Home, End"),
            (L("Pagina su e giù"), "Page Up, Page Down"),
            (L("Svuota la riga di comando, poi nasconde l'output"), "⎋"),
        ].map { Row(menu: list, command: $0.0, keys: $0.1) }
    }

    func show() {
        all = Self.read(NSApp.mainMenu) + Self.listKeys
        filter()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(search)
    }

    /// Every item with keys, its menu (and submenu) named.
    private static func read(_ menu: NSMenu?, path: String = "") -> [Row] {
        guard let menu else { return [] }
        var rows: [Row] = []
        for item in menu.items where !item.isSeparatorItem {
            let here = item.submenu.map { path.isEmpty ? $0.title : path + " › " + item.title } ?? path
            if let submenu = item.submenu {
                if item.isHidden { continue }
                rows += read(submenu, path: here)
            } else if !item.keyEquivalent.isEmpty, !path.isEmpty {
                // A hidden item is a second key of the one before it.
                rows.append(Row(menu: path, command: item.title, keys: describe(item)))
            }
        }
        return rows
    }

    /// As the menus show the keys: ⌃⌥⇧⌘ and the key.
    static func describe(_ item: NSMenuItem) -> String {
        var text = ""
        let flags = item.keyEquivalentModifierMask
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        var key = item.keyEquivalent
        // A capital letter stands for Shift with it.
        if flags.contains(.shift) || (key.count == 1 && key != key.lowercased()) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        if let scalar = key.unicodeScalars.first, key.unicodeScalars.count == 1 {
            let code = Int(scalar.value)
            switch code {
            case NSF1FunctionKey...NSF35FunctionKey: key = "F\(code - NSF1FunctionKey + 1)"
            case NSUpArrowFunctionKey: key = "↑"
            case NSDownArrowFunctionKey: key = "↓"
            case NSLeftArrowFunctionKey: key = "←"
            case NSRightArrowFunctionKey: key = "→"
            case 0x0D: key = "↩"
            case 0x09: key = "⇥"
            case 0x08, 0x7F: key = "⌫"
            case 0x1B: key = "⎋"
            case 0x20: key = L("Spazio")
            default: key = key.uppercased()
            }
        }
        return text + key
    }

    private func filter() {
        let words = search.stringValue.lowercased().split(separator: " ").map(String.init)
        rows = words.isEmpty ? all : all.filter { row in
            let text = (row.menu + " " + row.command + " " + row.keys).lowercased()
            return words.allSatisfy(text.contains)
        }
        table.reloadData()
    }

    func controlTextDidChange(_ notification: Notification) { filter() }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, rows.indices.contains(row) else { return nil }
        let field = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.allowsExpansionToolTips = true
            field.lineBreakMode = .byTruncatingTail
            return field
        }()
        let entry = rows[row]
        switch identifier.rawValue {
        case "menu":
            field.stringValue = entry.menu
            field.textColor = .secondaryLabelColor
        case "command":
            field.stringValue = entry.command
            field.textColor = .labelColor
        default:
            field.stringValue = entry.keys
            field.textColor = .labelColor
            field.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }
        return field
    }

    #if DEBUG
    var debugText: String {
        all.map { "  \($0.menu) | \($0.command) | \($0.keys)" }.joined(separator: "\n")
    }
    #endif
}
