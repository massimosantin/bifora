import AppKit
import BiforaCore

extension URL {
    /// The path as the panels show it: `/tmp`, not `/private/tmp`.
    var shownPath: String {
        let path = standardizedFileURL.path
        for folder in ["/private/tmp/", "/private/var/", "/private/etc/"] where path.hasPrefix(folder) {
            return String(path.dropFirst("/private".count))
        }
        return path
    }
}

// MARK: - Menu

/// Commands → My Commands: the user's commands, the first nine on
/// Ctrl+Option+1…9, rebuilt whenever the list changes.
@MainActor
final class UserCommandsMenu: NSObject {
    static let shared = UserCommandsMenu()
    private weak var menu: NSMenu?

    func attach(_ menu: NSMenu) {
        self.menu = menu
        rebuild()
        NotificationCenter.default.addObserver(
            self, selector: #selector(commandsChanged(_:)), name: Preferences.userCommandsDidChange, object: nil)
    }

    @objc private func commandsChanged(_ notification: Notification) { rebuild() }

    private func rebuild() {
        guard let menu else { return }
        menu.removeAllItems()
        let commands = Preferences.shared.userCommands
        for (index, command) in commands.enumerated() {
            let item = NSMenuItem(title: command.name.isEmpty ? command.command : command.name,
                                  action: #selector(MainWindowController.runUserCommand(_:)),
                                  keyEquivalent: index < 9 ? String(index + 1) : "")
            item.keyEquivalentModifierMask = [.control, .option]
            item.tag = index
            item.toolTip = command.command
            menu.addItem(item)
        }
        if commands.isEmpty {
            menu.addItem(NSMenuItem(title: L("Nessun comando personale"), action: nil, keyEquivalent: ""))
        }
        menu.addItem(.separator())
        let edit = NSMenuItem(title: L("Modifica i comandi…"), action: #selector(editCommands(_:)), keyEquivalent: "")
        edit.target = self
        menu.addItem(edit)
    }

    @objc func editCommands(_ sender: Any?) {
        SettingsWindowController.shared.show()
        SettingsWindowController.shared.select("commands")
    }

    #if DEBUG
    var debugText: String {
        (menu?.items ?? []).filter { !$0.isSeparatorItem }.map { item in
            let key = item.keyEquivalent.isEmpty ? "" : "  [⌃⌥\(item.keyEquivalent)]"
            return "  \(item.title)\(key)"
        }.joined(separator: "\n")
    }
    #endif
}

// MARK: - Running

/// Background commands still running, kept alive until they end.
@MainActor private var backgroundCommands: [ShellCommand] = []

/// Ends the background commands still running: Bifora is quitting.
@MainActor func stopBackgroundUserCommands() {
    backgroundCommands.forEach { $0.hangUp() }
    backgroundCommands.removeAll()
}

extension MainWindowController {
    /// What the placeholders stand for, from the panels as they are.
    func userCommandContext() -> UserCommandContext {
        let panel = active, opposite = other
        func path(_ item: FileItem?) -> String? {
            guard let item, !item.isParentEntry, item.url.isFileURL else { return nil }
            return item.url.shownPath
        }
        let marked = panel.markedItems.compactMap(path)
        let cursor = path(panel.cursorItem)
        let directory = panel.workingDirectory
        return UserCommandContext(
            files: marked.isEmpty ? cursor.map { [$0] } ?? [] : marked,
            file: cursor ?? marked.first,
            directory: directory.shownPath,
            otherDirectory: opposite.isRemote ? nil : opposite.workingDirectory.shownPath,
            otherFile: opposite.isRemote ? nil : path(opposite.cursorItem),
            repository: Git.executable == nil ? nil : Git.locate(directory)?.root.shownPath)
    }

    @objc func runUserCommand(_ sender: Any?) {
        guard let item = sender as? NSMenuItem else { return }
        runUserCommand(at: item.tag)
    }

    /// Fills in the command, asks what `{ask:…}` wants and, if the
    /// command says so, whether to run it; then runs it where it says.
    func runUserCommand(at index: Int) {
        let commands = Preferences.shared.userCommands
        guard commands.indices.contains(index), !active.isRemote else { return NSSound.beep() }
        let command = commands[index]
        let name = command.name.isEmpty ? command.command : command.name
        let line: String
        do {
            line = try UserCommandTemplate.expand(command.command, context: userCommandContext()) { question in
                Prompt.text(title: name, message: question, defaultValue: "", okTitle: L("Esegui"))
            }
        } catch UserCommandError.cancelled {
            return
        } catch {
            Prompt.inform(title: L("Impossibile eseguire «%@»", name), message: error.localizedDescription)
            return
        }
        if command.asksFirst {
            guard Prompt.confirm(title: L("Eseguire «%@»?", name), message: line, okTitle: L("Esegui"), scriptable: true) else { return }
        }
        let directory = active.workingDirectory
        switch command.mode {
        case .console:
            guard !isCommandRunning else { return NSSound.beep() }
            addToHistory(line)
            runInConsole(line, directory: directory, panel: active)
        case .terminal:
            addToHistory(line)
            openInTerminal(line, directory: directory)
        case .background:
            runInBackground(line, name: name, directory: directory)
        }
    }

    /// Out of sight; the panels are read again when it ends, and only a
    /// failure is shown, with the end of what it wrote.
    private func runInBackground(_ line: String, name: String, directory: URL) {
        let shell = ShellCommand(line, directory: directory)
        let output = OutputTail()
        shell.onOutput = { output.append($0) }
        shell.onExit = { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    backgroundCommands.removeAll { $0 === shell }
                    guard let self else { return }
                    self.active.refresh()
                    self.other.refresh()
                    if result.exitCode == 0 {
                        self.active.showNotice(L("«%@» eseguito", name), details: line)
                    } else if !result.wasTerminated {
                        self.active.showNotice(L("«%@» non è riuscito (codice %d)", name, Int(result.exitCode)), details: line)
                        Prompt.inform(title: L("«%@» non è riuscito (codice %d)", name, Int(result.exitCode)),
                                      message: line + "\n\n" + output.text)
                    }
                    #if DEBUG
                    FileHandle.standardError.write(Data("background: \(name) → \(result.exitCode)\n".utf8))
                    #endif
                }
            }
        }
        do {
            try shell.start()
            backgroundCommands.append(shell)
            active.showNotice(L("«%@» in esecuzione…", name), details: line)
        } catch {
            Prompt.error(error)
        }
    }
}

/// The last lines a background command wrote.
private final class OutputTail: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""

    func append(_ text: String) {
        lock.withLock {
            buffer += text
            if buffer.count > 4000 { buffer = String(buffer.suffix(3000)) }
        }
    }

    var text: String {
        lock.withLock { buffer.split(separator: "\n", omittingEmptySubsequences: false).suffix(15).joined(separator: "\n") }
    }
}

// MARK: - Settings

/// Settings → Commands: the list of the user's commands, and the one
/// chosen in it to edit, with what it would run now.
final class UserCommandsSettingsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let table = NSTableView()
    private let nameField = NSTextField()
    private let commandField = NSTextField()
    private var modePopUp = NSPopUpButton()
    private let asksBox = NSButton(checkboxWithTitle: L("Chiedi prima di eseguirlo"), target: nil, action: nil)
    private let preview = NSTextField(wrappingLabelWithString: "")
    private let removeButton = NSButton(title: L("Rimuovi"), target: nil, action: nil)
    private let upButton = NSButton(title: L("Sposta su"), target: nil, action: nil)
    private let downButton = NSButton(title: L("Sposta giù"), target: nil, action: nil)
    private var editors: [NSView] = []

    private var commands: [UserCommand] = Preferences.shared.userCommands

    private static let modeTitles: [(UserCommand.Mode, String)] = [
        (.console, L("Nel pannello dei comandi")), (.terminal, L("Nel Terminale")), (.background, L("In secondo piano")),
    ]

    /// Examples offered by Add, each a name and a command.
    private static let examples: [(String, String)] = [
        (L("Apri in Visual Studio Code"), "code {files}"),
        (L("Copia nell'altro pannello con rsync"), "rsync -av --progress {files} {other}"),
        (L("Archivio tar.gz"), "tar czf {ask:" + L("Nome dell'archivio") + "}.tar.gz {files}"),
        (L("Confronta con il file dell'altro pannello"), "diff -u {file} {otherFile}"),
        (L("Rendi eseguibile ed esegui"), "chmod +x {file} && {file}"),
    ]

    override func loadView() {
        let width = SettingsWindowController.width
        for (identifier, title, width) in [("key", "", 54.0), ("name", L("Nome"), 270.0), ("command", L("Comando"), 350.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 20
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let addButton = NSPopUpButton(frame: .zero, pullsDown: true)
        addButton.addItem(withTitle: L("Aggiungi"))
        addButton.addItem(withTitle: L("Comando vuoto"))
        addButton.menu?.addItem(.separator())
        for (name, command) in Self.examples {
            addButton.addItem(withTitle: name)
            addButton.lastItem?.toolTip = command
        }
        addButton.target = self
        addButton.action = #selector(add(_:))
        for (button, action) in [(removeButton, #selector(remove(_:))), (upButton, #selector(moveCommandUp(_:))), (downButton, #selector(moveCommandDown(_:)))] {
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        let buttons = NSStackView(views: [addButton, removeButton, upButton, downButton])

        nameField.placeholderString = L("Come appare nel menu")
        commandField.placeholderString = "code {files}"
        commandField.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        for field in [nameField, commandField] {
            field.delegate = self
            field.widthAnchor.constraint(equalToConstant: width - 160).isActive = true
        }
        modePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
        modePopUp.addItems(withTitles: Self.modeTitles.map(\.1))
        modePopUp.target = self
        modePopUp.action = #selector(edited(_:))
        modePopUp.toolTip = L("Nel pannello dei comandi l'output si vede sotto i pannelli; nel Terminale per i programmi che fanno domande; in secondo piano si vede solo se non riesce.")
        asksBox.target = self
        asksBox.action = #selector(edited(_:))
        asksBox.toolTip = L("Mostra il comando completo, con i file al posto dei segnaposto, e chiede conferma.")
        preview.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        preview.textColor = .secondaryLabelColor
        preview.preferredMaxLayoutWidth = width - 160
        // Room for three lines, whatever the command: the page keeps its height.
        preview.maximumNumberOfLines = 3
        preview.lineBreakMode = .byCharWrapping
        preview.cell?.truncatesLastVisibleLine = true
        preview.heightAnchor.constraint(equalToConstant: 3 * 14 + 2).isActive = true
        preview.widthAnchor.constraint(equalToConstant: width - 160).isActive = true

        let grid = NSGridView(views: [
            [label(L("Nome:")), nameField],
            [label(L("Comando:")), commandField],
            [NSGridCell.emptyContentView, preview],
            [label(L("Si esegue:")), modePopUp],
            [NSGridCell.emptyContentView, asksBox],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        editors = [nameField, commandField, modePopUp, asksBox]

        let help = NSTextField(wrappingLabelWithString: L(
            "Segnaposto: {files} i file segnati (o quello sotto il cursore), {file} quello sotto il cursore, {name}, {base} e {ext} il suo nome, {dir} la cartella del pannello, {other} quella dell'altro, {otherFile} il file sotto il cursore dell'altro, {repo} la radice del repository, {ask:Domanda} un valore chiesto al momento. Vanno scritti senza virgolette: Bifora le mette da sé. I primi nove comandi si eseguono con ⌃⌥1…9, tutti dal menu Comandi → Comandi personali."))
        help.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        help.textColor = .secondaryLabelColor
        help.preferredMaxLayoutWidth = width - 40

        let stack = NSStackView(views: [scroll, buttons, grid, help])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.setCustomSpacing(16, after: buttons)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.widthAnchor.constraint(equalToConstant: width),
            scroll.widthAnchor.constraint(equalToConstant: width - 40),
            scroll.heightAnchor.constraint(equalToConstant: 150),
            help.widthAnchor.constraint(equalToConstant: width - 40),
        ])
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
        NotificationCenter.default.addObserver(
            self, selector: #selector(commandsChanged(_:)), name: Preferences.userCommandsDidChange, object: nil)
        select(commands.isEmpty ? -1 : 0)
        root.layoutSubtreeIfNeeded()
        preferredContentSize = root.fittingSize
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        return field
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        // The panels may have moved: the preview follows them.
        updatePreview()
    }

    private var row: Int { table.selectedRow }

    @objc private func commandsChanged(_ notification: Notification) {
        guard notification.object as? Preferences === Preferences.shared, !saving else { return }
        commands = Preferences.shared.userCommands
        table.reloadData()
        select(min(row, commands.count - 1))
    }

    private var saving = false

    private func save() {
        saving = true
        Preferences.shared.userCommands = commands
        saving = false
    }

    private func select(_ index: Int) {
        if commands.indices.contains(index) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        } else {
            table.deselectAll(nil)
        }
        loadEditor()
    }

    /// The fields show the command chosen in the list.
    private func loadEditor() {
        let chosen = commands.indices.contains(row) ? commands[row] : nil
        nameField.stringValue = chosen?.name ?? ""
        commandField.stringValue = chosen?.command ?? ""
        modePopUp.selectItem(at: Self.modeTitles.firstIndex { $0.0 == chosen?.mode } ?? 0)
        asksBox.state = chosen?.asksFirst == true ? .on : .off
        for case let control as NSControl in editors { control.isEnabled = chosen != nil }
        removeButton.isEnabled = chosen != nil
        upButton.isEnabled = row > 0
        downButton.isEnabled = row >= 0 && row < commands.count - 1
        updatePreview()
    }

    /// What the command would run with the panels as they are now.
    private func updatePreview() {
        guard commands.indices.contains(row) else {
            preview.stringValue = commands.isEmpty ? L("Nessun comando: Aggiungi ne crea uno, anche da un esempio.") : ""
            preview.textColor = .secondaryLabelColor
            return
        }
        let template = commands[row].command
        let unknown = UserCommandTemplate.unknownPlaceholders(in: template)
        if !unknown.isEmpty {
            preview.stringValue = L("Segnaposto sconosciuti: %@", unknown.map { "{\($0)}" }.joined(separator: ", "))
            preview.textColor = .systemRed
            return
        }
        let controller = NSApp.windows.lazy.compactMap { $0.windowController as? MainWindowController }.first
        guard let context = controller?.userCommandContext() else {
            preview.stringValue = ""
            return
        }
        do {
            let line = try UserCommandTemplate.expand(template, context: context) { "‹\($0)›" }
            preview.stringValue = L("Adesso eseguirebbe: %@", line)
            preview.textColor = .secondaryLabelColor
        } catch {
            preview.stringValue = L("Adesso non si può eseguire: %@", error.localizedDescription)
            preview.textColor = .systemOrange
        }
    }

    // MARK: - Editing

    func controlTextDidChange(_ notification: Notification) { edited(nil) }

    @objc private func edited(_ sender: Any?) {
        guard commands.indices.contains(row) else { return }
        commands[row].name = nameField.stringValue
        commands[row].command = commandField.stringValue
        commands[row].mode = Self.modeTitles[max(0, modePopUp.indexOfSelectedItem)].0
        commands[row].asksFirst = asksBox.state == .on
        save()
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(0..<table.numberOfColumns))
        updatePreview()
    }

    @objc private func add(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        let exampleIndex = index - 3
        let command = Self.examples.indices.contains(exampleIndex)
            ? UserCommand(name: Self.examples[exampleIndex].0, command: Self.examples[exampleIndex].1)
            : UserCommand(name: L("Nuovo comando"), command: "")
        commands.append(command)
        save()
        table.reloadData()
        select(commands.count - 1)
        view.window?.makeFirstResponder(exampleIndex >= 0 ? commandField : nameField)
    }

    @objc private func remove(_ sender: Any?) {
        guard commands.indices.contains(row) else { return }
        let index = row
        commands.remove(at: index)
        save()
        table.reloadData()
        select(min(index, commands.count - 1))
    }

    @objc private func moveCommandUp(_ sender: Any?) { move(by: -1) }
    @objc private func moveCommandDown(_ sender: Any?) { move(by: 1) }

    private func move(by offset: Int) {
        let target = row + offset
        guard commands.indices.contains(row), commands.indices.contains(target) else { return }
        commands.swapAt(row, target)
        save()
        table.reloadData()
        select(target)
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { commands.count }

    func tableViewSelectionDidChange(_ notification: Notification) { loadEditor() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, commands.indices.contains(row) else { return nil }
        let field = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.allowsExpansionToolTips = true
            field.lineBreakMode = .byTruncatingTail
            return field
        }()
        let command = commands[row]
        switch identifier.rawValue {
        case "key":
            field.stringValue = row < 9 ? "⌃⌥\(row + 1)" : ""
            field.textColor = .secondaryLabelColor
        case "name":
            field.stringValue = command.name
            field.textColor = .labelColor
        default:
            field.stringValue = command.command
            field.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            field.textColor = .secondaryLabelColor
        }
        return field
    }
}
