import AppKit
import BiforaCore

/// The servers kept by the user, in the defaults. Their passwords are in
/// the Keychain.
@MainActor
final class ServerStore {
    static let shared = ServerStore()
    static let didChange = Notification.Name("Bifora.ServersDidChange")
    private static let key = "savedServers"

    private(set) var list: [SavedServer]

    private init() {
        list = UserDefaults.standard.data(forKey: Self.key).map(ServerLibrary.decode) ?? []
    }

    /// Keeps a server, new or changed.
    func save(_ server: SavedServer) {
        if let index = list.firstIndex(where: { $0.id == server.id }) { list[index] = server } else { list.append(server) }
        store()
    }

    func delete(_ id: String) {
        list.removeAll { $0.id == id }
        store()
    }

    /// The kept server of `location`, if any.
    func server(for location: RemoteLocation) -> SavedServer? {
        ServerLibrary.server(for: location, in: list)
    }

    private func store() {
        if let data = try? ServerLibrary.encode(list) { UserDefaults.standard.set(data, forKey: Self.key) }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

/// Go → Connect to SFTP Server (Ctrl+Cmd+K): the servers kept, by group,
/// those used lately and the hosts of `~/.ssh/config`; an address can be
/// typed too. Servers are added, changed, duplicated and deleted here.
@MainActor
final class ServersWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let shared = ServersWindowController()

    private enum Row {
        case header(String)
        case saved(SavedServer)
        case recent(RemoteLocation)
        case configured(String)

        var location: RemoteLocation? {
            switch self {
            case .header: return nil
            case .saved(let server): return server.location
            case .recent(let location): return location
            case .configured(let host): return RemoteLocation(host: host)
            }
        }
    }

    private var rows: [Row] = []
    private let table = NSTableView()
    private let address = NSTextField()
    private let newButton = NSButton(title: L("Nuovo…"), target: nil, action: nil)
    private let editButton = NSButton(title: L("Modifica…"), target: nil, action: nil)
    private let duplicateButton = NSButton(title: L("Duplica"), target: nil, action: nil)
    private let deleteButton = NSButton(title: L("Elimina"), target: nil, action: nil)
    private let cancelButton = NSButton(title: L("Annulla"), target: nil, action: nil)
    private let otherButton = NSButton(title: L("Nell'altro pannello"), target: nil, action: nil)
    private let connectButton = NSButton(title: L("Connetti"), target: nil, action: nil)
    /// Opens a location in the active panel, or with `true` in the other.
    private var open: ((RemoteLocation, Bool) -> Void)?
    private var editor: ServerEditor?

    /// The editor of a server, while it is open.
    var editorWindow: NSWindow? { editor?.window }

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 460),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
        window.title = L("Server SFTP")
        window.minSize = NSSize(width: 560, height: 320)
        window.isReleasedWhenClosed = false
        super.init(window: window)

        let label = NSTextField(labelWithString: L("Indirizzo:"))
        address.placeholderString = L("utente@server:/cartella, sftp://utente@server:2222/cartella o un host di ~/.ssh/config")
        address.delegate = self
        address.target = self
        address.action = #selector(connectHere(_:))
        let addressRow = NSStackView(views: [label, address])
        addressRow.spacing = 8

        for (identifier, title, width) in [("name", L("Nome"), 200.0), ("address", L("Indirizzo"), 270.0), ("notes", L("Note"), 160.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 20
        table.style = .plain
        table.target = self
        table.doubleAction = #selector(connectHere(_:))
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        for (button, action) in [(newButton, #selector(newServer(_:))), (editButton, #selector(editServer(_:))),
                                 (duplicateButton, #selector(duplicateServer(_:))), (deleteButton, #selector(deleteServer(_:))),
                                 (cancelButton, #selector(cancel(_:))), (otherButton, #selector(connectOther(_:))),
                                 (connectButton, #selector(connectHere(_:)))] {
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        cancelButton.keyEquivalent = "\u{1b}"
        connectButton.keyEquivalent = "\r"
        // Backspace, when the list has the keyboard.
        deleteButton.keyEquivalent = "\u{8}"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [newButton, editButton, duplicateButton, deleteButton, spacer, cancelButton, otherButton, connectButton])
        buttons.spacing = 8

        let stack = NSStackView(views: [addressRow, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [addressRow, scroll, buttons] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true
        }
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

        NotificationCenter.default.addObserver(forName: ServerStore.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows the window; the server chosen goes to `open`.
    func show(open: @escaping (RemoteLocation, Bool) -> Void) {
        self.open = open
        address.stringValue = ""
        reload()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        // The first server kept, ready for Return; else the address.
        if let first = rows.firstIndex(where: { if case .saved = $0 { return true }; return false }) {
            table.selectRowIndexes(IndexSet(integer: first), byExtendingSelection: false)
            window?.makeFirstResponder(table)
        } else {
            window?.makeFirstResponder(address)
        }
        updateButtons()
    }

    // MARK: - Rows

    private func reload(selecting id: String? = nil) {
        let previous = id ?? selectedServer?.id
        let saved = ServerStore.shared.list
        var list: [Row] = []
        for (group, servers) in ServerLibrary.grouped(saved) {
            list.append(.header(group.isEmpty ? L("Salvati") : group))
            list += servers.map(Row.saved)
        }
        let recent = RemoteSessions.shared.recent.filter { location in !saved.contains { $0.matches(location) } }
        if !recent.isEmpty {
            list.append(.header(L("Recenti")))
            list += recent.map(Row.recent)
        }
        let configured = RemoteSessions.shared.listedHosts.filter { host in
            !saved.contains { $0.host == host && $0.user.isEmpty } && !recent.contains { $0.host == host && $0.user == nil }
        }
        if !configured.isEmpty {
            list.append(.header("~/.ssh/config"))
            list += configured.map(Row.configured)
        }
        rows = list
        table.reloadData()
        if let previous, let index = rows.firstIndex(where: { if case .saved(let server) = $0 { return server.id == previous }; return false }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
        updateButtons()
    }

    private var selectedRow: Row? {
        rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
    }

    private var selectedServer: SavedServer? {
        if case .saved(let server)? = selectedRow { return server }
        return nil
    }

    private func updateButtons() {
        let row = selectedRow
        let typed = !address.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
        let isSaved = selectedServer != nil
        editButton.title = isSaved || row == nil ? L("Modifica…") : L("Salva…")
        editButton.isEnabled = row != nil
        duplicateButton.isEnabled = isSaved
        deleteButton.isEnabled = row != nil
        connectButton.isEnabled = typed || row != nil
        otherButton.isEnabled = connectButton.isEnabled
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .header = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        !self.tableView(tableView, isGroupRow: row)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let identifier = tableColumn?.identifier ?? NSUserInterfaceItemIdentifier("header")
        let field = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.allowsExpansionToolTips = true
            field.lineBreakMode = .byTruncatingTail
            return field
        }()
        field.toolTip = nil
        field.textColor = .labelColor
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        switch rows[row] {
        case .header(let title):
            field.stringValue = title
            field.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            field.textColor = .secondaryLabelColor
        case .saved(let server):
            switch identifier.rawValue {
            case "name": field.stringValue = server.title
            case "address": field.stringValue = server.address
            default:
                field.stringValue = server.notes.replacingOccurrences(of: "\n", with: " ")
                field.toolTip = server.notes.isEmpty ? nil : server.notes
            }
        case .recent(let location):
            field.stringValue = identifier.rawValue == "name" ? location.title
                : identifier.rawValue == "address" ? location.title + (location.path.isEmpty ? "" : ":" + location.path) : ""
        case .configured(let host):
            field.stringValue = identifier.rawValue == "name" ? host : identifier.rawValue == "address" ? host : ""
        }
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if table.selectedRow >= 0 { address.stringValue = "" }
        updateButtons()
    }

    func controlTextDidChange(_ notification: Notification) {
        if !address.stringValue.isEmpty { table.deselectAll(nil) }
        updateButtons()
    }

    // MARK: - Connecting

    /// The typed address, else the row chosen.
    private func target() -> RemoteLocation? {
        let typed = address.stringValue.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty {
            guard let location = RemoteLocation.parse(typed) else {
                Prompt.inform(title: L("Indirizzo non valido"),
                              message: L("Scrivi utente@server, utente@server:/cartella o sftp://utente@server/cartella."))
                return nil
            }
            return location
        }
        return selectedRow?.location
    }

    @objc private func connectHere(_ sender: Any?) {
        // A double click on nothing, or on the name of a group, does nothing.
        if sender as? NSTableView === table {
            guard rows.indices.contains(table.clickedRow), !tableView(table, isGroupRow: table.clickedRow) else { return }
        }
        connect(other: false)
    }

    @objc private func connectOther(_ sender: Any?) { connect(other: true) }

    private func connect(other: Bool) {
        guard let location = target() else { return }
        close()
        open?(location, other)
    }

    @objc private func cancel(_ sender: Any?) { close() }

    // MARK: - Keeping servers

    @objc private func newServer(_ sender: Any?) {
        var server = SavedServer()
        // What is typed, as a start.
        if let typed = RemoteLocation.parse(address.stringValue) { server = SavedServer(location: typed) }
        edit(server)
    }

    @objc private func editServer(_ sender: Any?) {
        switch selectedRow {
        case .saved(let server)?: edit(server)
        case .recent(let location)?: edit(SavedServer(location: location))
        case .configured(let host)?: edit(SavedServer(name: host, host: host))
        default: break
        }
    }

    @objc private func duplicateServer(_ sender: Any?) {
        guard var copy = selectedServer else { return }
        copy.id = UUID().uuidString
        copy.name = ServerLibrary.uniqueName(L("%@ (copia)", copy.title), among: ServerStore.shared.list)
        ServerStore.shared.save(copy)
        reload(selecting: copy.id)
    }

    @objc private func deleteServer(_ sender: Any?) {
        switch selectedRow {
        case .recent(let location)?:
            RemoteSessions.shared.forget(location)
            reload()
        case .configured(let host)?:
            RemoteSessions.shared.hide(host: host)
            reload()
        case .saved(let server)?:
            guard let window else { return }
            let alert = NSAlert()
            alert.messageText = L("Eliminare «%@» dai server salvati?", server.title)
            alert.informativeText = L("Il server resta raggiungibile con il suo indirizzo. Una password nel Portachiavi resta anch'essa: Modifica → Dimentica la toglie.")
            alert.addButton(withTitle: L("Elimina"))
            alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
            #if DEBUG
            if ProcessInfo.processInfo.environment["BIFORA_SNAPSHOT"] != nil {
                ServerStore.shared.delete(server.id)
                return
            }
            #endif
            alert.beginSheetModal(for: window) { response in
                guard response == .alertFirstButtonReturn else { return }
                MainActor.assumeIsolated { ServerStore.shared.delete(server.id) }
            }
        default: break
        }
    }

    private func edit(_ server: SavedServer) {
        guard let window else { return }
        let isNew = !ServerStore.shared.list.contains { $0.id == server.id }
        let editor = ServerEditor(server: server, isNew: isNew, groups: ServerLibrary.groups(ServerStore.shared.list)) { [weak self] saved in
            var kept = saved
            if kept.name.trimmingCharacters(in: .whitespaces).isEmpty {
                kept.name = ServerLibrary.uniqueName(kept.location.title, among: ServerStore.shared.list.filter { $0.id != kept.id })
            }
            ServerStore.shared.save(kept)
            self?.reload(selecting: kept.id)
            self?.editor = nil
        } onCancel: { [weak self] in
            self?.editor = nil
        }
        self.editor = editor
        editor.begin(on: window)
    }

    #if DEBUG
    /// The rows, one a line: `# group`, `name — address`.
    var debugRows: String {
        rows.map { row in
            switch row {
            case .header(let title): return "# " + title
            case .saved(let server): return server.title + " — " + server.address + (server.keyFile.isEmpty ? "" : " [" + server.keyFile + "]")
            case .recent(let location): return location.title + (location.path.isEmpty ? "" : ":" + location.path)
            case .configured(let host): return host
            }
        }.joined(separator: "\n")
    }

    func debugSelect(_ title: String) {
        guard let index = rows.firstIndex(where: { row in
            switch row {
            case .saved(let server): return server.title == title
            case .recent(let location): return location.title == title
            case .configured(let host): return host == title
            case .header: return false
            }
        }) else {
            FileHandle.standardError.write(Data("Server assente: \(title)\n".utf8))
            return
        }
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    }

    func debugType(_ text: String) {
        address.stringValue = text
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }

    /// Presses a button: new, edit, duplicate, delete, connect, other, cancel.
    func debugPress(_ name: String) {
        let buttons = ["new": newButton, "edit": editButton, "duplicate": duplicateButton, "delete": deleteButton,
                       "connect": connectButton, "other": otherButton, "cancel": cancelButton]
        guard let button = buttons[name], button.isEnabled else {
            FileHandle.standardError.write(Data("Pulsante assente o disattivato: \(name)\n".utf8))
            return
        }
        button.performClick(nil)
    }

    var debugEditor: ServerEditor? { editor }
    #endif
}

/// The sheet that changes one server: where it is, its key, its password
/// in the Keychain, its group and notes.
@MainActor
final class ServerEditor: NSObject {
    let window: NSPanel
    private var server: SavedServer
    private let onSave: (SavedServer) -> Void
    private let onCancel: () -> Void

    private let name = NSTextField()
    private let group = NSComboBox()
    private let host = NSTextField()
    private let user = NSTextField()
    private let port = NSTextField()
    private let folder = NSTextField()
    private let key = NSTextField()
    private let passwordState = NSTextField(labelWithString: "")
    private let forgetButton = NSButton(title: L("Dimentica"), target: nil, action: nil)
    private let password = NSSecureTextField()
    private let notes = NSTextView()
    private let problem = NSTextField(wrappingLabelWithString: "")

    init(server: SavedServer, isNew: Bool, groups: [String], onSave: @escaping (SavedServer) -> Void, onCancel: @escaping () -> Void) {
        self.server = server
        self.onSave = onSave
        self.onCancel = onCancel
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 420), styleMask: [.titled], backing: .buffered, defer: true)
        super.init()
        window.title = isNew ? L("Nuovo server") : L("Modifica server")

        name.stringValue = server.name
        name.placeholderString = L("Come lo vuoi chiamare")
        group.addItems(withObjectValues: groups)
        group.stringValue = server.group
        group.placeholderString = L("Nessuno")
        group.completes = true
        host.stringValue = server.host
        host.placeholderString = L("nome, indirizzo o host di ~/.ssh/config")
        user.stringValue = server.user
        user.placeholderString = L("quello del Mac o di ~/.ssh/config")
        port.stringValue = server.port.map(String.init) ?? ""
        port.placeholderString = "22"
        folder.stringValue = server.folder
        folder.placeholderString = L("la cartella Inizio")
        key.stringValue = server.keyFile
        key.placeholderString = L("quelle che ssh trova da sé")
        password.placeholderString = L("Nuova password, da salvare nel Portachiavi")
        notes.string = server.notes
        notes.isRichText = false
        notes.font = .systemFont(ofSize: NSFont.systemFontSize)
        notes.isVerticallyResizable = true
        notes.textContainer?.widthTracksTextView = true
        problem.textColor = .systemRed
        problem.isHidden = true

        let width: CGFloat = 330
        for field in [name, group, host, user, folder, password] as [NSView] {
            field.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        port.widthAnchor.constraint(equalToConstant: 80).isActive = true
        let choose = NSButton(title: L("Scegli…"), target: self, action: #selector(chooseKey(_:)))
        choose.bezelStyle = .rounded
        key.widthAnchor.constraint(equalToConstant: width - 90).isActive = true
        let keyRow = NSStackView(views: [key, choose])
        keyRow.spacing = 6
        forgetButton.bezelStyle = .rounded
        forgetButton.target = self
        forgetButton.action = #selector(forgetPassword(_:))
        let passwordRow = NSStackView(views: [passwordState, forgetButton])
        passwordRow.spacing = 8
        let notesScroll = NSScrollView()
        notesScroll.documentView = notes
        notesScroll.hasVerticalScroller = true
        notesScroll.borderType = .bezelBorder
        notes.minSize = NSSize(width: 0, height: 70)
        notes.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        notes.autoresizingMask = [.width]
        notesScroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        notesScroll.heightAnchor.constraint(equalToConstant: 76).isActive = true

        func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
        let grid = NSGridView(views: [
            [label(L("Nome:")), name],
            [label(L("Gruppo:")), group],
            [label(L("Server:")), host],
            [label(L("Utente:")), user],
            [label(L("Porta:")), port],
            [label(L("Cartella iniziale:")), folder],
            [label(L("Chiave SSH:")), keyRow],
            [label(L("Password:")), passwordRow],
            [NSGridCell.emptyContentView, password],
            [label(L("Note:")), notesScroll],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.row(at: 9).rowAlignment = .none
        grid.row(at: 9).yPlacement = .top

        let cancel = NSButton(title: L("Annulla"), target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: L("Salva"), target: self, action: #selector(save(_:)))
        save.keyEquivalent = "\r"
        for button in [cancel, save] { button.bezelStyle = .rounded }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, cancel, save])
        problem.preferredMaxLayoutWidth = 440

        let stack = NSStackView(views: [grid, problem, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        window.contentView = root
        window.setContentSize(root.fittingSize)
        window.initialFirstResponder = name.stringValue.isEmpty && host.stringValue.isEmpty ? host : name
        updatePasswordState()
    }

    func begin(on parent: NSWindow) {
        parent.beginSheet(window)
    }

    /// The server as the fields say.
    private var edited: SavedServer {
        var copy = server
        func text(_ field: NSTextField) -> String { field.stringValue.trimmingCharacters(in: .whitespaces) }
        copy.name = text(name)
        copy.group = group.stringValue.trimmingCharacters(in: .whitespaces)
        copy.host = text(host)
        copy.user = text(user)
        let portText = text(port)
        copy.port = portText.isEmpty ? nil : Int(portText) ?? -1
        copy.folder = text(folder)
        copy.keyFile = text(key)
        copy.notes = notes.string.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy
    }

    private func updatePasswordState() {
        let candidate = edited
        let known = candidate.problem == nil && Keychain.hasPassword(for: candidate.location.server)
        passwordState.stringValue = known ? L("Salvata nel Portachiavi") : L("Nessuna salvata")
        forgetButton.isEnabled = known
    }

    @objc private func chooseKey(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.message = L("La chiave privata per questo server")
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.key.stringValue = (url.path as NSString).abbreviatingWithTildeInPath }
        }
    }

    @objc private func forgetPassword(_ sender: Any?) {
        Keychain.delete(for: edited.location.server)
        updatePasswordState()
    }

    @objc private func save(_ sender: Any?) {
        let candidate = edited
        if let problem = candidate.problem {
            self.problem.stringValue = problem
            self.problem.isHidden = false
            window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
            return
        }
        if !password.stringValue.isEmpty { Keychain.save(password.stringValue, for: candidate.location.server) }
        window.sheetParent?.endSheet(window)
        onSave(candidate)
    }

    @objc private func cancel(_ sender: Any?) {
        window.sheetParent?.endSheet(window)
        onCancel()
    }

    #if DEBUG
    /// Sets a field: name, group, host, user, port, folder, key, notes.
    func debugSet(_ field: String, _ value: String) {
        switch field {
        case "name": name.stringValue = value
        case "group": group.stringValue = value
        case "host": host.stringValue = value
        case "user": user.stringValue = value
        case "port": port.stringValue = value
        case "folder": folder.stringValue = value
        case "key": key.stringValue = value
        case "notes": notes.string = value.replacingOccurrences(of: "\\n", with: "\n")
        default: FileHandle.standardError.write(Data("Campo assente: \(field)\n".utf8))
        }
        updatePasswordState()
    }

    func debugSave() { save(nil) }
    var debugProblem: String? { problem.isHidden ? nil : problem.stringValue }
    #endif
}
