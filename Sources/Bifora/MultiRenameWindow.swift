import AppKit
import BiforaCore

/// File → Multi-Rename (Ctrl+M): many files renamed at once, with a
/// preview of every new name before anything is touched, as Total
/// Commander's Multi-Rename Tool. A sheet on the main window.
@MainActor
final class MultiRenameController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
    NSTextFieldDelegate {
    private static var current: MultiRenameController?

    #if DEBUG
    static var debugCurrent: MultiRenameController? { current }
    #endif

    /// Shows the sheet on `parent` for `entries`; `done` runs after
    /// something was renamed, to refresh the panels.
    static func show(_ entries: [RenameEntry], on parent: NSWindow, done: @escaping () -> Void) {
        let controller = MultiRenameController(entries: entries, done: done)
        current = controller
        guard let sheet = controller.window else { return }
        parent.beginSheet(sheet) { _ in
            MainActor.assumeIsolated { current = nil }
        }
    }

    /// The files, with the names they have now: after a renaming the new ones.
    private var entries: [RenameEntry]
    private let done: () -> Void
    private var options = RenameOptions()
    private var plan: [RenamePlanItem] = []
    private var regexError: String?
    /// What the last renaming did, until it is undone.
    private var lastOutcomes: [RenameOutcome]?

    private let nameField = NSTextField()
    private let extensionField = NSTextField()
    private let searchField = NSTextField()
    private let replaceField = NSTextField()
    private let regexBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let caseBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let lettersPopUp = NSPopUpButton()
    private let startField = NSTextField()
    private let stepField = NSTextField()
    private let digitsPopUp = NSPopUpButton()
    private let placeholdersButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let table = NSTableView()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let renameButton = NSButton()
    private let undoButton = NSButton()
    private let closeButton = NSButton()

    private init(entries: [RenameEntry], done: @escaping () -> Void) {
        self.entries = entries
        self.done = done
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.minSize = NSSize(width: 620, height: 420)
        window.title = L("Rinomina multipla")
        super.init(window: window)
        window.delegate = self
        buildViews(in: window)
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Views

    private func field(_ field: NSTextField, _ value: String, width: CGFloat, monospaced: Bool = true) {
        field.stringValue = value
        field.delegate = self
        if monospaced { field.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular) }
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    private func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        return label
    }

    private func buildViews(in window: NSWindow) {
        field(nameField, options.nameMask, width: 300)
        field(extensionField, options.extensionMask, width: 120)
        field(searchField, "", width: 200)
        field(replaceField, "", width: 200)
        field(startField, "1", width: 50, monospaced: false)
        field(stepField, "1", width: 50, monospaced: false)

        placeholdersButton.addItem(withTitle: L("Segnaposto"))
        let placeholders: [(String, String)] = [
            ("[N]", L("[N] il nome")), ("[N1-3]", L("[N1-3] le lettere da 1 a 3 del nome")),
            ("[N4-]", L("[N4-] il nome dalla quarta lettera")), ("[E]", L("[E] l'estensione")),
            ("[C]", L("[C] il contatore")), ("[P]", L("[P] la cartella")),
            ("[Y]-[M]-[D]", L("[Y]-[M]-[D] la data di modifica")), ("[h].[m].[s]", L("[h].[m].[s] l'ora di modifica")),
        ]
        for (token, title) in placeholders {
            placeholdersButton.addItem(withTitle: title)
            placeholdersButton.lastItem?.representedObject = token
        }
        placeholdersButton.target = self
        placeholdersButton.action = #selector(insertPlaceholder(_:))
        placeholdersButton.controlSize = .small

        regexBox.title = L("Espressione regolare ($1 nella sostituzione)")
        caseBox.title = L("Maiuscole e minuscole distinte")
        for control in [regexBox, caseBox] {
            control.target = self
            control.action = #selector(optionChanged(_:))
        }
        lettersPopUp.addItems(withTitles: [
            L("Come sono"), L("tutte minuscole"), L("TUTTE MAIUSCOLE"), L("Iniziale maiuscola"), L("Iniziali Delle Parole"),
        ])
        digitsPopUp.addItems(withTitles: (1...6).map(String.init))
        for popUp in [lettersPopUp, digitsPopUp] {
            popUp.target = self
            popUp.action = #selector(optionChanged(_:))
        }

        let nameRow = NSStackView(views: [nameField, placeholdersButton])
        let searchRow = NSStackView(views: [searchField, label(L("Sostituisci con:")), replaceField])
        let counterRow = NSStackView(views: [
            label(L("da")), startField, label(L("passo")), stepField, label(L("cifre")), digitsPopUp,
        ])
        let grid = NSGridView(views: [
            [label(L("Nome:")), nameRow],
            [label(L("Estensione:")), extensionField],
            [label(L("Cerca:")), searchRow],
            [NSGridCell.emptyContentView, NSStackView(views: [regexBox, caseBox])],
            [label(L("Lettere:")), lettersPopUp],
            [label(L("Contatore:")), counterRow],
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline

        for (identifier, title) in [("old", L("Nome attuale")), ("new", L("Nome nuovo"))] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = 340
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.style = .plain
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        closeButton.title = L("Annulla")
        closeButton.keyEquivalent = "\u{1b}"
        closeButton.target = self
        closeButton.action = #selector(close(_:))
        undoButton.title = L("Annulla la rinomina")
        undoButton.target = self
        undoButton.action = #selector(undo(_:))
        undoButton.isHidden = true
        renameButton.title = L("Rinomina")
        renameButton.keyEquivalent = "\r"
        renameButton.target = self
        renameButton.action = #selector(rename(_:))
        for button in [closeButton, undoButton, renameButton] { button.bezelStyle = .rounded }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [statusLabel, spacer, undoButton, closeButton, renameButton])

        let stack = NSStackView(views: [grid, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [scroll, buttons] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160),
        ])
        window.contentView = root
        window.initialFirstResponder = nameField
    }

    // MARK: - Preview

    /// Reads the fields, makes the plan again and shows it.
    private func update() {
        options.nameMask = nameField.stringValue
        options.extensionMask = extensionField.stringValue
        options.search = searchField.stringValue
        options.replacement = replaceField.stringValue
        options.usesRegularExpression = regexBox.state == .on
        options.matchesCase = caseBox.state == .on
        options.letterCase = RenameCase.allCases[max(0, lettersPopUp.indexOfSelectedItem)]
        options.counterStart = Int(startField.stringValue.trimmingCharacters(in: .whitespaces)) ?? 1
        options.counterStep = Int(stepField.stringValue.trimmingCharacters(in: .whitespaces)) ?? 1
        options.counterDigits = max(1, digitsPopUp.indexOfSelectedItem + 1)
        (plan, regexError) = MultiRename.plan(entries, options: options)
        table.reloadData()

        let formatter = Preferences.shared.formatter
        func number(_ value: Int) -> String { formatter.decimalNumber(Double(value), maxDecimals: 0) }
        let changing = plan.filter { $0.status == .rename }.count
        let conflicts = plan.filter(\.isConflict).count
        var text = L("File: %@; cambiano nome: %@", number(plan.count), number(changing))
        if conflicts > 0 { text += "  ·  " + L("Conflitti: %@ (in rosso)", number(conflicts)) }
        if let regexError { text += "  ·  " + L("Espressione regolare non valida: %@", regexError) }
        statusLabel.stringValue = text
        statusLabel.textColor = conflicts > 0 || regexError != nil ? .systemRed : .secondaryLabelColor
        renameButton.isEnabled = changing > 0 && conflicts == 0 && regexError == nil
    }

    func controlTextDidChange(_ notification: Notification) {
        lastOutcomes = nil
        undoButton.isHidden = true
        update()
    }

    @objc private func optionChanged(_ sender: Any?) {
        update()
    }

    @objc private func insertPlaceholder(_ sender: Any?) {
        guard let token = placeholdersButton.selectedItem?.representedObject as? String else { return }
        let target = [nameField, extensionField].first { $0.currentEditor() != nil } ?? nameField
        window?.makeFirstResponder(target)
        if let editor = target.currentEditor() {
            editor.insertText(token)
        } else {
            target.stringValue += token
        }
        update()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { plan.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, plan.indices.contains(row) else { return nil }
        let item = plan[row]
        let field = tableView.makeView(withIdentifier: column.identifier, owner: self) as? NSTextField
            ?? NSTextField(labelWithString: "")
        field.identifier = column.identifier
        field.allowsExpansionToolTips = true
        field.lineBreakMode = .byTruncatingMiddle
        let isNew = column.identifier.rawValue == "new"
        // In a list of search results the folder tells files apart.
        field.stringValue = isNew ? item.newName : item.entry.name
        field.toolTip = nil
        field.textColor = .labelColor
        if isNew {
            switch item.status {
            case .unchanged:
                field.textColor = .secondaryLabelColor
            case .rename:
                break
            case .duplicate:
                field.textColor = .systemRed
                field.toolTip = L("Un altro file della cartella avrebbe lo stesso nome.")
            case .exists:
                field.textColor = .systemRed
                field.toolTip = L("Nella cartella c'è già un file con questo nome.")
            case .invalid:
                field.textColor = .systemRed
                field.toolTip = L("Un file non può chiamarsi così.")
            }
        } else {
            field.toolTip = item.entry.url.deletingLastPathComponent().path
        }
        return field
    }

    // MARK: - Renaming

    @objc private func rename(_ sender: Any?) {
        // The disk may have changed since the preview: plan again first.
        update()
        guard renameButton.isEnabled else {
            NSSound.beep()
            return
        }
        let outcomes = MultiRename.apply(plan)
        finish(outcomes, undoing: false)
    }

    @objc private func undo(_ sender: Any?) {
        guard let lastOutcomes else { return }
        finish(MultiRename.apply(MultiRename.undoPlan(lastOutcomes)), undoing: true)
    }

    private func finish(_ outcomes: [RenameOutcome], undoing: Bool) {
        done()
        // The preview goes on from the names the files have now.
        entries = entries.map { entry in
            outcomes.first { $0.from == entry.url }?.to.map { RenameEntry(url: $0, modified: entry.modified) } ?? entry
        }
        update()
        let failures = outcomes.filter { $0.error != nil }
        let renamed = outcomes.count - failures.count
        let formatter = Preferences.shared.formatter
        let count = formatter.decimalNumber(Double(renamed), maxDecimals: 0)
        if failures.isEmpty {
            if undoing {
                // Everything has its old name again: the sheet goes.
                close(nil)
                return
            }
            statusLabel.stringValue = L("Rinominati: %@.", count)
            statusLabel.textColor = .secondaryLabelColor
        } else {
            statusLabel.stringValue = L("Rinominati: %@; non rinominati: %@.", count,
                                        formatter.decimalNumber(Double(failures.count), maxDecimals: 0))
            statusLabel.textColor = .systemRed
            statusLabel.toolTip = failures.map { "\($0.from.lastPathComponent): \($0.error ?? "")" }.joined(separator: "\n")
        }
        lastOutcomes = undoing ? nil : outcomes
        undoButton.isHidden = lastOutcomes == nil
        renameButton.isEnabled = false
        closeButton.title = L("Fine")
    }

    @objc private func close(_ sender: Any?) {
        guard let window, let parent = window.sheetParent else { return }
        parent.endSheet(window)
    }

    #if DEBUG
    /// `renameSet:mask|ext|search|replace|regex 0/1|case index|start|step|digits`.
    func debugSet(_ fields: [String]) {
        let targets = [nameField, extensionField, searchField, replaceField]
        for (index, field) in targets.enumerated() where index < fields.count { field.stringValue = fields[index] }
        if fields.count > 4 { regexBox.state = fields[4] == "1" ? .on : .off }
        if fields.count > 5 { lettersPopUp.selectItem(at: Int(fields[5]) ?? 0) }
        if fields.count > 6 { startField.stringValue = fields[6] }
        if fields.count > 7 { stepField.stringValue = fields[7] }
        if fields.count > 8 { digitsPopUp.selectItem(at: max(0, (Int(fields[8]) ?? 1) - 1)) }
        update()
    }

    var debugText: String {
        ([statusLabel.stringValue] + plan.map { "  \($0.entry.name) → \($0.newName)  [\($0.status)]" }).joined(separator: "\n")
    }

    func debugRename() { rename(nil) }
    func debugUndo() { undo(nil) }
    #endif
}
