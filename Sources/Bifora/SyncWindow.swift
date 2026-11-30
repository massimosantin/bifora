import AppKit
import BiforaCore

/// The list of the synchronization window: it passes the keys that choose
/// an action to the window before the table handles them.
final class SyncTableView: NSTableView {
    var onKey: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}

/// The "Synchronize folders" window: two folders compared file by file,
/// down through their subfolders, one row per file that is on one side
/// only or differs, each with what synchronizing will do to it. The
/// action of every row can be changed before starting. It is not modal:
/// the panels stay usable meanwhile.
@MainActor
final class SyncWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate,
    NSWindowDelegate
{
    static let shared = SyncWindowController()

    /// Asked to show the two sides of a row in the panels: where each one
    /// is, or would go.
    var onReveal: ((_ left: URL, _ right: URL) -> Void)?
    /// Told that synchronizing changed files, so the panels read them again.
    var onChange: (() -> Void)?

    private let leftField = NSTextField()
    private let rightField = NSTextField()
    private let swapButton = NSButton()
    private let subfolders = NSButton(checkboxWithTitle: L("Sottocartelle"), target: nil, action: nil)
    private let byContent = NSButton(checkboxWithTitle: L("Per contenuto"), target: nil, action: nil)
    private let ignoreDates = NSButton(checkboxWithTitle: L("Ignora la data"), target: nil, action: nil)
    private let ignoreHour = NSButton(checkboxWithTitle: L("Ignora differenze di un'ora esatta"), target: nil, action: nil)
    private let hidden = NSButton(checkboxWithTitle: L("File nascosti"), target: nil, action: nil)
    private let patternField = NSTextField()
    private let direction = NSPopUpButton(frame: .zero, pullsDown: false)
    private let deleteExtra = NSButton(checkboxWithTitle: L("Elimina dalla destinazione ciò che manca nell'origine"), target: nil, action: nil)
    private let showEqual = NSButton(checkboxWithTitle: L("Uguali"), target: nil, action: nil)
    private let showDifferent = NSButton(checkboxWithTitle: L("Diversi"), target: nil, action: nil)
    private let showLeftOnly = NSButton(checkboxWithTitle: L("Solo a sinistra"), target: nil, action: nil)
    private let showRightOnly = NSButton(checkboxWithTitle: L("Solo a destra"), target: nil, action: nil)
    private let compareButton = NSButton(title: "", target: nil, action: nil)
    private let syncButton = NSButton(title: "", target: nil, action: nil)
    private let status = ElasticLabel(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let table = SyncTableView()

    /// The rows of the last comparison and the action chosen for each.
    private(set) var entries: [ComparisonEntry] = []
    private var actions: [SyncAction] = []
    /// The entries shown, as indexes into `entries`.
    private var visible: [Int] = []
    /// The two folders of the last comparison.
    private var leftRoot: URL?
    private var rightRoot: URL?
    private var comparison: DirectoryComparison?
    private var operation: SyncOperation?
    private var progressName = " "
    /// Waits for a synchronization under way to stop, when quitting.
    private var whenStopped: (() -> Void)?

    private enum Column: String, CaseIterable {
        case name, leftSize, leftDate, action, rightDate, rightSize
    }

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = L("Sincronizza cartelle")
        window.minSize = NSSize(width: 720, height: 420)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent(in: window)
        window.center()
        window.setFrameAutosaveName("SyncWindow")
        NotificationCenter.default.addObserver(
            self, selector: #selector(formatsChanged(_:)), name: Preferences.formatsDidChange, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Layout

    private func buildContent(in window: NSWindow) {
        func label(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.alignment = .right
            return label
        }
        func row(_ views: [NSView], spacing: CGFloat = 16) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal
            stack.spacing = spacing
            return stack
        }
        for field in [leftField, rightField, patternField] {
            field.usesSingleLineMode = true
            field.cell?.isScrollable = true
            field.target = self
            field.action = #selector(compareOrStop(_:))
        }
        patternField.placeholderString = L("Tutti i file, oppure per esempio *.jpg; *.png")
        patternField.widthAnchor.constraint(equalToConstant: 240).isActive = true

        swapButton.bezelStyle = .rounded
        swapButton.image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: L("Scambia"))
        swapButton.toolTip = L("Scambia le due cartelle")
        swapButton.target = self
        swapButton.action = #selector(swapFolders(_:))

        subfolders.state = .on
        for box in [subfolders, byContent, ignoreDates, ignoreHour, hidden] {
            box.target = self
            box.action = #selector(optionChanged(_:))
        }
        byContent.toolTip = L("Legge i file della stessa dimensione e li confronta byte per byte: più lento, ma esatto")
        ignoreHour.toolTip = L("Capita con i dischi formattati FAT dopo il cambio dell'ora legale")

        direction.addItems(withTitles: [L("Nei due sensi"), L("Da sinistra a destra"), L("Da destra a sinistra")])
        direction.target = self
        direction.action = #selector(directionChanged(_:))
        deleteExtra.target = self
        deleteExtra.action = #selector(directionChanged(_:))
        deleteExtra.toolTip = L("La destinazione diventa una copia esatta dell'origine: i file in più vanno nel Cestino e quelli diversi vengono sostituiti, anche se più recenti")

        for box in [showEqual, showDifferent, showLeftOnly, showRightOnly] {
            box.state = .on
            box.target = self
            box.action = #selector(filterChanged(_:))
        }
        showEqual.state = .off
        showLeftOnly.contentTintColor = Self.leftColor
        showRightOnly.contentTintColor = Self.rightColor
        showDifferent.contentTintColor = .systemRed

        // The swap button sits between the two paths, which take the width.
        let paths = NSStackView(views: [leftField, rightField])
        paths.orientation = .vertical
        paths.spacing = 8
        let pathRow = row([paths, swapButton], spacing: 8)
        pathRow.alignment = .centerY
        let pathLabels = NSStackView(views: [label(L("Sinistra:")), label(L("Destra:"))])
        pathLabels.orientation = .vertical
        pathLabels.alignment = .trailing
        pathLabels.spacing = 8 + 8
        let form = NSGridView(views: [
            [pathLabels, pathRow],
            [label(L("Confronta:")), row([subfolders, byContent, ignoreDates, ignoreHour, hidden])],
            [label(L("File:")), patternField],
            [label(L("Direzione:")), row([direction, deleteExtra])],
            [label(L("Mostra:")), row([showLeftOnly, showRightOnly, showDifferent, showEqual])],
        ])
        form.rowSpacing = 8
        form.columnSpacing = 8
        form.column(at: 0).xPlacement = .trailing
        form.rowAlignment = .firstBaseline
        form.translatesAutoresizingMaskIntoConstraints = false
        form.cell(for: pathRow)?.xPlacement = .fill
        form.cell(for: pathLabels)?.yPlacement = .center
        form.row(at: 0).rowAlignment = .none
        for index in 1...4 { form.cell(atColumnIndex: 1, rowIndex: index).xPlacement = .leading }

        let titles: [Column: (String, CGFloat)] = [
            .name: (L("Nome"), 300), .leftSize: (L("Dimensione"), 80), .leftDate: (L("Data"), 125),
            .action: ("", 44), .rightDate: (L("Data"), 125), .rightSize: (L("Dimensione"), 80),
        ]
        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = titles[column]?.0 ?? ""
            tableColumn.width = titles[column]?.1 ?? 100
            tableColumn.minWidth = column == .action ? 36 : 60
            switch column {
            case .leftSize, .rightSize: tableColumn.headerCell.alignment = .right
            case .action: tableColumn.headerCell.alignment = .center
            default: break
            }
            tableColumn.headerToolTip = [.leftSize, .leftDate].contains(column) ? L("Cartella di sinistra")
                : [.rightSize, .rightDate].contains(column) ? L("Cartella di destra") : nil
            tableColumn.resizingMask = column == .name ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            table.addTableColumn(tableColumn)
        }
        table.dataSource = self
        table.delegate = self
        table.style = .fullWidth
        table.rowHeight = 20
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.target = self
        table.action = #selector(rowClicked(_:))
        table.doubleAction = #selector(revealSelected(_:))
        table.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        bar.style = .bar
        bar.controlSize = .small
        bar.minValue = 0
        bar.maxValue = 1
        bar.isHidden = true
        bar.widthAnchor.constraint(equalToConstant: 160).isActive = true

        compareButton.bezelStyle = .rounded
        compareButton.target = self
        compareButton.action = #selector(compareOrStop(_:))
        syncButton.bezelStyle = .rounded
        syncButton.target = self
        syncButton.action = #selector(synchronizeOrStop(_:))
        // Cmd+Return: Return belongs to the list, where it shows the row
        // in the panels.
        syncButton.keyEquivalent = "\r"
        syncButton.keyEquivalentModifierMask = [.command]
        syncButton.toolTip = L("Sincronizza le cartelle, dopo una conferma (⌘↩)")

        let bottom = NSStackView(views: [status, bar, compareButton, syncButton])
        bottom.orientation = .horizontal
        bottom.spacing = 12
        bottom.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        for view in [form, scroll, bottom] { content.addSubview(view) }
        NSLayoutConstraint.activate([
            form.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            form.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            form.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: form.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            bottom.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            bottom.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            bottom.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
        ])
        window.contentView = content
        directionChanged(nil)
        updateControls()
    }

    // MARK: - Showing

    /// Brings the window up on two folders and compares them. While a
    /// synchronization runs it only comes to the front.
    func show(left: URL, right: URL, includeHidden: Bool) {
        if operation == nil {
            leftField.stringValue = (left.path as NSString).abbreviatingWithTildeInPath
            rightField.stringValue = (right.path as NSString).abbreviatingWithTildeInPath
            if comparison == nil, entries.isEmpty { hidden.state = includeHidden ? .on : .off }
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(table)
        if operation == nil { compare() }
    }

    /// Esc: stops what is running, else closes the window.
    override func cancelOperation(_ sender: Any?) {
        if let operation {
            operation.cancel()
        } else if let comparison {
            comparison.cancel()
        } else {
            close()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Closing would hide a synchronization still at work.
        if operation != nil {
            NSSound.beep()
            return false
        }
        comparison?.cancel()
        return true
    }

    /// True while a synchronization is changing files.
    var isBusy: Bool { operation != nil }

    /// Stops the synchronization, if one runs, and calls `done` once it
    /// has stopped.
    func stop(then done: @escaping () -> Void) {
        guard let operation else {
            done()
            return
        }
        whenStopped = done
        operation.cancel()
    }

    // MARK: - Comparing

    private func folder(in field: NSTextField) -> URL? {
        let typed = field.stringValue.trimmingCharacters(in: .whitespaces)
        let path = (typed as NSString).expandingTildeInPath
        var isDirectory: ObjCBool = false
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }

    private var options: ComparisonOptions {
        var options = ComparisonOptions()
        options.includeSubfolders = subfolders.state == .on
        options.byContent = byContent.state == .on
        options.ignoreDates = ignoreDates.state == .on
        options.ignoreHourShift = ignoreHour.state == .on
        options.includeHidden = hidden.state == .on
        options.pattern = patternField.stringValue
        return options
    }

    @objc private func compareOrStop(_ sender: Any?) {
        if let comparison {
            comparison.cancel()
        } else {
            compare()
        }
    }

    func compare() {
        guard operation == nil else { return }
        comparison?.cancel()
        guard let left = folder(in: leftField) else {
            show(problem: L("La cartella «%@» non esiste.", leftField.stringValue))
            return
        }
        guard let right = folder(in: rightField) else {
            show(problem: L("La cartella «%@» non esiste.", rightField.stringValue))
            return
        }
        guard left.path != right.path else {
            show(problem: L("A sinistra e a destra c'è la stessa cartella."))
            return
        }
        if Archive.locate(left) != nil || Archive.locate(right) != nil {
            show(problem: L("Si possono sincronizzare solo cartelle, non archivi."))
            return
        }
        let job = DirectoryComparison(left: left, right: right, options: options)
        comparison = job
        status.stringValue = L("Confronto in corso…")
        var lastUpdate = Date.distantPast
        job.onFolder = { [weak self] path in
            guard Date().timeIntervalSince(lastUpdate) > 0.1 else { return }
            lastUpdate = Date()
            DispatchQueue.main.async {
                guard let self, self.comparison === job else { return }
                self.status.stringValue = L("Confronto in corso… %@", path.isEmpty ? "." : path)
            }
        }
        updateControls()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Result { try job.run() }
            DispatchQueue.main.async {
                guard let self, self.comparison === job else { return }
                self.comparison = nil
                switch outcome {
                case .success(let list):
                    self.leftRoot = left
                    self.rightRoot = right
                    self.entries = list
                    self.proposeActions()
                case .failure(let error):
                    if error is CancellationError {
                        self.updateSummary()
                        self.status.stringValue = L("Confronto interrotto")
                    } else {
                        self.show(problem: error.localizedDescription)
                    }
                }
                self.updateControls()
            }
        }
    }

    /// Empties the list and says why.
    private func show(problem: String) {
        entries = []
        actions = []
        leftRoot = nil
        rightRoot = nil
        refilter()
        status.stringValue = problem
        updateControls()
    }

    /// Every row gets the action of the direction chosen; what was chosen
    /// by hand is lost.
    private func proposeActions() {
        let way = currentDirection
        let extra = way != .both && deleteExtra.state == .on
        actions = entries.map { $0.proposedAction(way, deleteExtra: extra) }
        refilter()
        updateSummary()
    }

    private var currentDirection: SyncDirection {
        switch direction.indexOfSelectedItem {
        case 1: return .leftToRight
        case 2: return .rightToLeft
        default: return .both
        }
    }

    @objc private func optionChanged(_ sender: Any?) {
        ignoreHour.isEnabled = ignoreDates.state == .off
        compare()
    }

    @objc private func directionChanged(_ sender: Any?) {
        deleteExtra.isEnabled = currentDirection != .both && operation == nil
        if !entries.isEmpty { proposeActions() }
    }

    @objc private func filterChanged(_ sender: Any?) {
        refilter()
    }

    @objc private func swapFolders(_ sender: Any?) {
        guard operation == nil else { return }
        let left = leftField.stringValue
        leftField.stringValue = rightField.stringValue
        rightField.stringValue = left
        compare()
    }

    // MARK: - Rows

    private enum Category { case leftOnly, rightOnly, different, equal }

    private static func category(_ state: ComparisonState) -> Category {
        switch state {
        case .leftOnly: return .leftOnly
        case .rightOnly: return .rightOnly
        case .equal: return .equal
        case .leftNewer, .rightNewer, .different, .kindMismatch, .unreadable: return .different
        }
    }

    private func isShown(_ state: ComparisonState) -> Bool {
        switch Self.category(state) {
        case .leftOnly: return showLeftOnly.state == .on
        case .rightOnly: return showRightOnly.state == .on
        case .different: return showDifferent.state == .on
        case .equal: return showEqual.state == .on
        }
    }

    /// Shows the rows the filters let through, keeping the selection.
    private func refilter() {
        let selected = Set(selectedEntries)
        visible = entries.indices.filter { isShown(entries[$0].state) }
        table.reloadData()
        let rows = IndexSet(visible.enumerated().filter { selected.contains($0.element) }.map(\.offset))
        table.selectRowIndexes(rows, byExtendingSelection: false)
    }

    /// The entries the selected rows show.
    private var selectedEntries: [Int] {
        table.selectedRowIndexes.compactMap { visible.indices.contains($0) ? visible[$0] : nil }
    }

    /// The entries an action applies to: those of the rows chosen (the one
    /// clicked, for the menu, if it is not among them), each with what a
    /// folder holds.
    private func chosenEntries(clicked: Int = -1) -> [Int] {
        var rows = table.selectedRowIndexes
        if clicked >= 0, !rows.contains(clicked) { rows = IndexSet(integer: clicked) }
        var chosen = Set<Int>()
        for row in rows where visible.indices.contains(row) {
            let index = visible[row]
            chosen.formUnion(index..<SyncPlan.subtreeEnd(of: index, in: entries))
        }
        return chosen.sorted()
    }

    /// Gives `action` to the entries chosen that allow it; with nil, each
    /// gets back the one the direction proposes.
    private func apply(_ action: SyncAction?, clicked: Int = -1) {
        let chosen = chosenEntries(clicked: clicked)
        guard !chosen.isEmpty else {
            NSSound.beep()
            return
        }
        let way = currentDirection
        let extra = way != .both && deleteExtra.state == .on
        var changed = false
        for index in chosen {
            let wanted = action ?? entries[index].proposedAction(way, deleteExtra: extra)
            if entries[index].allows(wanted), actions[index] != wanted {
                actions[index] = wanted
                changed = true
            }
        }
        if !changed, action != nil { NSSound.beep() }
        let rows = table.selectedRowIndexes
        table.reloadData(forRowIndexes: IndexSet(integersIn: 0..<visible.count), columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
        table.selectRowIndexes(rows, byExtendingSelection: false)
        updateSummary()
    }

    /// → and ← copy that way, = does nothing, Backspace deletes what is on
    /// one side only, Space goes back to the action proposed, Return shows
    /// the files in the panels.
    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control])
        guard modifiers.isEmpty, operation == nil else { return false }
        switch event.keyCode {
        case Key.right: apply(.copyToRight)
        case Key.left: apply(.copyToLeft)
        case Key.space: apply(nil)
        case Key.returnKey, Key.keypadEnter: revealSelected(nil)
        case Key.backspace, Key.forwardDelete:
            let chosen = chosenEntries()
            guard !chosen.isEmpty else { return false }
            // Only where the side is certain: a file on one side only.
            let sides = Set(chosen.map { entries[$0].left == nil ? SyncAction.deleteRight : entries[$0].right == nil ? .deleteLeft : .none })
            if sides.count == 1, let side = sides.first, side != .none { apply(side) } else { NSSound.beep() }
        default:
            switch event.charactersIgnoringModifiers {
            case "=": apply(SyncAction.none)
            case ">": apply(.copyToRight)
            case "<": apply(.copyToLeft)
            default: return false
            }
        }
        return true
    }

    /// A click on the action of a row turns it to the next one possible.
    @objc private func rowClicked(_ sender: Any?) {
        let row = table.clickedRow
        guard operation == nil, table.clickedColumn >= 0, visible.indices.contains(row),
              table.tableColumns[table.clickedColumn].identifier.rawValue == Column.action.rawValue else { return }
        let index = visible[row]
        let cycle: [SyncAction] = [.copyToRight, .copyToLeft, .none]
        let start = cycle.firstIndex(of: actions[index]) ?? cycle.count - 1
        let next = (1...cycle.count).lazy.map { cycle[(start + $0) % cycle.count] }.first { self.entries[index].allows($0) }
        if let next {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            apply(next, clicked: row)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard operation == nil else { return }
        let items: [(String, SyncAction?)] = [
            (L("Copia a destra →"), .copyToRight),
            (L("Copia a sinistra ←"), .copyToLeft),
            (L("Nessuna azione ="), SyncAction.none),
            (L("Elimina a sinistra"), .deleteLeft),
            (L("Elimina a destra"), .deleteRight),
        ]
        let chosen = chosenEntries(clicked: table.clickedRow)
        for (title, action) in items {
            let item = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action?.rawValue
            item.isEnabled = chosen.contains { entries[$0].allows(action ?? .none) }
            menu.addItem(item)
        }
        let proposed = NSMenuItem(title: L("Azione proposta"), action: #selector(menuAction(_:)), keyEquivalent: "")
        proposed.target = self
        menu.addItem(proposed)
        menu.addItem(.separator())
        let reveal = NSMenuItem(title: L("Mostra nei pannelli"), action: #selector(revealSelected(_:)), keyEquivalent: "")
        reveal.target = self
        menu.addItem(reveal)
        menu.autoenablesItems = false
    }

    @objc private func menuAction(_ sender: NSMenuItem) {
        apply((sender.representedObject as? String).flatMap(SyncAction.init(rawValue:)), clicked: table.clickedRow)
    }

    /// Shows the two sides of the row under the cursor in the panels.
    @objc private func revealSelected(_ sender: Any?) {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard visible.indices.contains(row), let leftRoot, let rightRoot else {
            NSSound.beep()
            return
        }
        let entry = entries[visible[row]]
        onReveal?(
            entry.left?.url ?? leftRoot.appendingPathComponent(entry.path),
            entry.right?.url ?? rightRoot.appendingPathComponent(entry.path))
    }

    // MARK: - Table

    private static let leftColor = NSColor.systemBlue
    private static let rightColor = NSColor.systemGreen

    func numberOfRows(in tableView: NSTableView) -> Int { visible.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, visible.indices.contains(row),
              let column = Column(rawValue: tableColumn.identifier.rawValue) else { return nil }
        let entry = entries[visible[row]]
        let action = actions[visible[row]]
        let alignment: NSTextAlignment = switch column {
        case .leftSize, .rightSize: .right
        case .action: .center
        default: .left
        }
        let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? FileCellView
            ?? FileCellView(identifier: tableColumn.identifier, showsIcon: column == .name, alignment: alignment)
        guard let field = cell.textField else { return cell }
        field.toolTip = nil
        field.font = alignment == .right ? .monospacedDigitSystemFont(ofSize: 12, weight: .regular) : .systemFont(ofSize: 12)

        func side(_ item: ComparedItem?, deleted: Bool, size: Bool) {
            let text: String
            if let item {
                text = size
                    ? (item.kind == .directory ? "<DIR>" : Format.columnSize(item.size))
                    : item.modified.map { Format.date($0) } ?? ""
            } else {
                text = ""
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            paragraph.lineBreakMode = .byTruncatingTail
            var attributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: Self.color(of: entry.state), .paragraphStyle: paragraph,
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
            ]
            if deleted {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attributes[.foregroundColor] = NSColor.systemRed
            }
            field.attributedStringValue = NSAttributedString(string: text, attributes: attributes)
        }

        switch column {
        case .name:
            let item = entry.left ?? entry.right
            cell.imageView?.image = item.map { PanelViewController.icon(forFile: $0.url) }
            field.stringValue = entry.path
            field.textColor = Self.color(of: entry.state)
            field.toolTip = Self.describe(entry.state)
        case .leftSize: side(entry.left, deleted: action == .deleteLeft, size: true)
        case .leftDate: side(entry.left, deleted: action == .deleteLeft, size: false)
        case .rightSize: side(entry.right, deleted: action == .deleteRight, size: true)
        case .rightDate: side(entry.right, deleted: action == .deleteRight, size: false)
        case .action:
            field.stringValue = Self.symbol(action, entry.state)
            field.font = .systemFont(ofSize: 13, weight: .bold)
            field.textColor = action == .deleteLeft || action == .deleteRight ? .systemRed
                : action == .none ? .secondaryLabelColor : .controlAccentColor
            field.toolTip = Self.describe(action)
        }
        return cell
    }

    private static func color(of state: ComparisonState) -> NSColor {
        switch state {
        case .leftOnly, .leftNewer: return leftColor
        case .rightOnly, .rightNewer: return rightColor
        case .equal: return .secondaryLabelColor
        case .different, .kindMismatch: return .systemRed
        case .unreadable: return .systemOrange
        }
    }

    private static func symbol(_ action: SyncAction, _ state: ComparisonState) -> String {
        switch action {
        case .copyToRight: return "→"
        case .copyToLeft: return "←"
        case .deleteLeft, .deleteRight: return "✕"
        case .none:
            switch state {
            case .equal: return "="
            case .unreadable: return "!"
            case .leftOnly, .rightOnly: return ""
            default: return "≠"
            }
        }
    }

    private static func describe(_ state: ComparisonState) -> String {
        switch state {
        case .leftOnly: return L("Solo a sinistra")
        case .rightOnly: return L("Solo a destra")
        case .equal: return L("Uguali")
        case .leftNewer: return L("Più recente a sinistra")
        case .rightNewer: return L("Più recente a destra")
        case .different: return L("Diversi, con la stessa data")
        case .kindMismatch: return L("Un file da una parte, una cartella dall'altra")
        case .unreadable: return L("Impossibile leggere la cartella")
        }
    }

    private static func describe(_ action: SyncAction) -> String {
        switch action {
        case .copyToRight: return L("Copia a destra")
        case .copyToLeft: return L("Copia a sinistra")
        case .deleteLeft: return L("Sposta nel Cestino a sinistra")
        case .deleteRight: return L("Sposta nel Cestino a destra")
        case .none: return L("Nessuna azione")
        }
    }

    @objc private func formatsChanged(_ notification: Notification) {
        table.reloadData()
    }

    // MARK: - Synchronizing

    private var plan: SyncPlan? {
        guard let leftRoot, let rightRoot, !entries.isEmpty else { return nil }
        return SyncPlan(entries: entries, actions: actions, left: leftRoot, right: rightRoot)
    }

    private func updateSummary() {
        guard leftRoot != nil else { return }
        var counts: [Category: Int] = [:]
        for entry in entries {
            counts[Self.category(entry.state), default: 0] += 1
        }
        var parts = [L(
            "Solo a sinistra: %d · solo a destra: %d · diversi: %d · uguali: %d",
            counts[.leftOnly] ?? 0, counts[.rightOnly] ?? 0, counts[.different] ?? 0, counts[.equal] ?? 0)]
        if let plan, !plan.isEmpty {
            parts.append(Self.describe(plan))
        } else {
            parts.append(L("Niente da sincronizzare"))
        }
        status.stringValue = parts.joined(separator: "  —  ")
        updateControls()
    }

    private static func describe(_ plan: SyncPlan) -> String {
        var parts: [String] = []
        if plan.filesToRight > 0 { parts.append("→ " + L("%d file (%@)", plan.filesToRight, Format.roundedBytes(plan.bytesToRight))) }
        if plan.filesToLeft > 0 { parts.append("← " + L("%d file (%@)", plan.filesToLeft, Format.roundedBytes(plan.bytesToLeft))) }
        let deletions = plan.deletionsLeft + plan.deletionsRight
        if deletions > 0 { parts.append("✕ " + L("%d da eliminare", deletions)) }
        if parts.isEmpty { parts.append(L("Solo cartelle da creare")) }
        return parts.joined(separator: "  ")
    }

    @objc private func synchronizeOrStop(_ sender: Any?) {
        if let operation {
            operation.cancel()
        } else {
            synchronize()
        }
    }

    private func synchronize() {
        guard comparison == nil, let plan, !plan.isEmpty, let leftRoot, let rightRoot else {
            NSSound.beep()
            return
        }
        var lines: [String] = []
        if plan.filesToRight > 0 {
            lines.append(L("Da copiare a destra: %d file (%@)", plan.filesToRight, Format.bytes(plan.bytesToRight)))
        }
        if plan.filesToLeft > 0 {
            lines.append(L("Da copiare a sinistra: %d file (%@)", plan.filesToLeft, Format.bytes(plan.bytesToLeft)))
        }
        if plan.deletionsLeft + plan.deletionsRight > 0 {
            lines.append(L("Da spostare nel Cestino: %d a sinistra, %d a destra", plan.deletionsLeft, plan.deletionsRight))
        }
        lines.append("")
        lines.append(L("I file già presenti dove vengono copiati sono sostituiti."))
        let deletes = !plan.removals.isEmpty
        guard Prompt.confirm(
            title: L("Sincronizzare «%1$@» e «%2$@»?", leftRoot.lastPathComponent, rightRoot.lastPathComponent),
            message: lines.joined(separator: "\n"), okTitle: L("Sincronizza"), destructive: deletes,
            scriptable: !deletes) else { return }

        let job = SyncOperation(plan)
        operation = job
        progressName = " "
        bar.isIndeterminate = true
        bar.isHidden = false
        bar.startAnimation(nil)
        status.stringValue = L("Sincronizzazione in corso…")
        updateControls()
        table.reloadData()

        job.onProgress = { [weak self] progress in
            DispatchQueue.main.async {
                guard let self, self.operation === job else { return }
                if let fraction = progress.fraction {
                    self.bar.isIndeterminate = false
                    self.bar.doubleValue = fraction
                }
                if !progress.currentName.isEmpty {
                    self.status.stringValue = L("Sincronizzazione in corso… %@", progress.currentName)
                }
            }
        }
        job.onError = { url, error in
            DispatchQueue.main.sync { Prompt.operationError(url: url, error: error) }
        }
        job.onTrashFailed = { url, error in
            DispatchQueue.main.sync { Prompt.trashFailed(url: url, error: error) }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let summary = job.run()
            DispatchQueue.main.async {
                guard let self else { return }
                self.finished(summary)
            }
        }
    }

    private func finished(_ summary: FileOperation.Summary) {
        operation = nil
        bar.stopAnimation(nil)
        bar.isHidden = true
        onChange?()
        if let done = whenStopped {
            whenStopped = nil
            done()
            return
        }
        if !summary.failures.isEmpty {
            var lines = summary.failures.prefix(8).map { "\($0.url.lastPathComponent): \($0.message)" }
            if summary.failures.count > 8 { lines.append(L("… e altri %d", summary.failures.count - 8)) }
            Prompt.inform(title: L("Alcuni file non sono stati sincronizzati"), message: lines.joined(separator: "\n"))
        }
        updateControls()
        // What it is like now.
        compare()
        if summary.cancelled { status.stringValue = L("Sincronizzazione interrotta") }
    }

    private func updateControls() {
        let syncing = operation != nil
        let comparing = comparison != nil
        compareButton.title = comparing ? L("Interrompi") : L("Confronta")
        compareButton.isEnabled = !syncing
        syncButton.title = syncing ? L("Interrompi") : L("Sincronizza…")
        syncButton.isEnabled = syncing || (!comparing && !(plan?.isEmpty ?? true))
        for control in [leftField, rightField, patternField, swapButton, subfolders, byContent, ignoreDates, hidden, direction] as [NSControl] {
            control.isEnabled = !syncing
        }
        ignoreHour.isEnabled = !syncing && ignoreDates.state == .off
        deleteExtra.isEnabled = !syncing && currentDirection != .both
    }

    #if DEBUG
    /// For the scripted checks: the status line, then one line per row
    /// shown: action, state, path.
    var debugText: String {
        var lines = ["sync: " + status.stringValue]
        for index in visible {
            let symbol = Self.symbol(actions[index], entries[index].state)
            lines.append("  \(symbol.isEmpty ? " " : symbol) \(entries[index].state.rawValue) \(entries[index].path)")
        }
        return lines.joined(separator: "\n")
    }

    /// Gives an action to the row with `path`; "proposed" goes back to the
    /// one of the direction.
    func debugSetAction(path: String, action: String) -> Bool {
        guard let index = entries.firstIndex(where: { $0.path == path }),
              let row = visible.firstIndex(of: index) else { return false }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        apply(action == "proposed" ? nil : SyncAction(rawValue: action))
        return true
    }

    /// "leftToRight", "rightToLeft" or "both", with "+delete" for a mirror.
    func debugSetDirection(_ value: String) {
        let parts = value.split(separator: "+")
        let index = ["both", "leftToRight", "rightToLeft"].firstIndex(of: String(parts.first ?? "")) ?? 0
        direction.selectItem(at: index)
        deleteExtra.state = parts.contains("delete") ? .on : .off
        directionChanged(nil)
        updateControls()
    }

    /// subfolders, content, dates, hour, hidden, pattern (with a value) or
    /// the filters equal, different, leftOnly, rightOnly.
    func debugSetOption(_ name: String, _ value: String) {
        let boxes: [String: NSButton] = [
            "subfolders": subfolders, "content": byContent, "dates": ignoreDates, "hour": ignoreHour,
            "hidden": hidden, "equal": showEqual, "different": showDifferent,
            "leftOnly": showLeftOnly, "rightOnly": showRightOnly,
        ]
        if name == "pattern" {
            patternField.stringValue = value
            compare()
        } else if let box = boxes[name] {
            box.state = value == "on" ? .on : .off
            if [showEqual, showDifferent, showLeftOnly, showRightOnly].contains(box) {
                filterChanged(nil)
            } else {
                optionChanged(nil)
            }
        }
    }

    func debugStart() { synchronize() }

    func debugReveal(path: String) -> Bool {
        guard let index = entries.firstIndex(where: { $0.path == path }),
              let row = visible.firstIndex(of: index) else { return false }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        revealSelected(nil)
        return true
    }
    #endif
}
