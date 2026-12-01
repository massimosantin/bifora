import AppKit
import BiforaCore

/// Tools → Search in Files (Shift+Cmd+F): a text or a regular
/// expression looked for line by line in the files of a folder, as `grep`
/// does. The results are grouped by file; Return opens the editor at the
/// line, F3 the viewer there.
@MainActor
final class CodeSearchWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let shared = CodeSearchWindowController()

    /// Asked to show a file in the panels.
    var onReveal: ((URL) -> Void)?

    private enum Row {
        case file(path: String, url: URL, count: Int)
        case match(TextMatch)
        case context(url: URL, line: Int, text: String)
    }

    /// The results list: Return and F3 act on its row.
    private final class ResultsTable: NSTableView {
        var onOpen: (() -> Void)?
        var onView: (() -> Void)?
        override func keyDown(with event: NSEvent) {
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if flags.isEmpty, event.keyCode == Key.returnKey || event.keyCode == Key.keypadEnter {
                onOpen?()
            } else if flags.isEmpty, event.keyCode == Key.f3 {
                onView?()
            } else {
                super.keyDown(with: event)
            }
        }
    }

    private let searchField = NSTextField()
    private let filesField = NSTextField()
    private let folderLabel = NSTextField(labelWithString: "")
    private let regexBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let caseBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let wordBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let ignoredBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let contextPopUp = NSPopUpButton()
    private let startButton = NSButton()
    private let editorButton = NSButton()
    private let viewButton = NSButton()
    private let revealButton = NSButton()
    private let statusLabel = NSTextField(labelWithString: "")
    private let table = ResultsTable()

    private var root = URL(fileURLWithPath: "/")
    private var rows: [Row] = []
    private var search: TextSearch?
    private var generation = 0

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = L("Cerca nel testo")
        window.minSize = NSSize(width: 600, height: 380)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildViews(in: window)
        window.center()
        window.setFrameAutosaveName("CodeSearchWindow")
        updateButtons()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Views

    private func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        return label
    }

    private func buildViews(in window: NSWindow) {
        searchField.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        searchField.placeholderString = L("Testo o espressione regolare")
        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(startOrStop(_:))
        searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 380).isActive = true
        filesField.placeholderString = L("Tutti i file; per esempio *.swift; *.cs")
        filesField.target = self
        filesField.action = #selector(startOrStop(_:))
        filesField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.textColor = .secondaryLabelColor
        folderLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        regexBox.title = L("Espressione regolare")
        caseBox.title = L("Maiuscole e minuscole distinte")
        wordBox.title = L("Parola intera")
        ignoredBox.title = L("Salta i file che git ignora (fuori da un repository: nascosti, dipendenze, build)")
        ignoredBox.state = .on
        contextPopUp.addItems(withTitles: (0...3).map { L("Righe intorno: %@", String($0)) })
        contextPopUp.selectItem(at: 1)

        startButton.bezelStyle = .rounded
        startButton.target = self
        startButton.action = #selector(startOrStop(_:))
        startButton.keyEquivalent = "\r"

        let grid = NSGridView(views: [
            [label(L("Cerca:")), NSStackView(views: [searchField, startButton])],
            [NSGridCell.emptyContentView, NSStackView(views: [regexBox, caseBox, wordBox])],
            [label(L("Nei file:")), NSStackView(views: [filesField, contextPopUp])],
            [NSGridCell.emptyContentView, ignoredBox],
            [label(L("Cartella:")), folderLabel],
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.rowHeight = 18
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openInEditor(_:))
        table.menu = RowMenu(table: table) { [weak self] row in self?.rowMenu(row) ?? [] }
        table.onOpen = { [weak self] in self?.openInEditor(nil) }
        table.onView = { [weak self] in self?.viewSelected(nil) }
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        for (button, title, action) in [
            (editorButton, L("Apri nell'editor (↩)"), #selector(openInEditor(_:))),
            (viewButton, L("Visualizza (F3)"), #selector(viewSelected(_:))),
            (revealButton, L("Mostra nel pannello"), #selector(revealSelected(_:))),
        ] {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [statusLabel, spacer, revealButton, viewButton, editorButton])

        let stack = NSStackView(views: [grid, scroll, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [scroll, bottom] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        let rootView = NSView()
        rootView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: rootView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
        ])
        window.contentView = rootView
        window.initialFirstResponder = searchField
    }

    // MARK: - Showing

    /// Brings the window up, ready to search in `directory`.
    func show(directory: URL) {
        if search == nil {
            root = directory
            folderLabel.stringValue = (directory.path as NSString).abbreviatingWithTildeInPath
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(searchField)
    }

    /// Esc: stops a running search, else closes the window.
    override func cancelOperation(_ sender: Any?) {
        if search != nil { stop() } else { close() }
    }

    // MARK: - Searching

    @objc private func startOrStop(_ sender: Any?) {
        if search != nil {
            stop()
        } else {
            start()
        }
    }

    func start() {
        let text = searchField.stringValue
        guard !text.isEmpty else {
            NSSound.beep()
            return
        }
        var query = TextSearchQuery(text: text)
        query.isRegularExpression = regexBox.state == .on
        query.matchesCase = caseBox.state == .on
        query.wholeWord = wordBox.state == .on
        query.files = filesField.stringValue
        query.contextLines = max(0, contextPopUp.indexOfSelectedItem)
        query.skipsIgnored = ignoredBox.state == .on
        let gitRoot = Git.executable == nil ? nil : Git.locate(root)?.root
        let search = TextSearch(root: root, gitRoot: gitRoot, query: query)
        generation += 1
        let generation = self.generation
        search.onMatches = { [weak self] matches in
            DispatchQueue.main.async {
                guard let self, generation == self.generation else { return }
                self.add(matches)
            }
        }
        self.search = search
        rows = []
        table.reloadData()
        statusLabel.stringValue = L("Ricerca…")
        statusLabel.textColor = .secondaryLabelColor
        updateButtons()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let summary = search.run()
            DispatchQueue.main.async {
                guard let self, generation == self.generation else { return }
                self.finished(summary)
            }
        }
    }

    func stop() {
        search?.cancel()
    }

    private func add(_ matches: [TextMatch]) {
        guard let first = matches.first else { return }
        let wasEmpty = rows.isEmpty
        rows.append(.file(path: first.path, url: first.file, count: matches.count))
        var shownUpTo = 0
        for match in matches {
            // Context lines once each, even where two matches are near.
            for (offset, text) in match.before.enumerated() {
                let line = match.line - match.before.count + offset
                if line > shownUpTo { rows.append(.context(url: match.file, line: line, text: text)) }
            }
            rows.append(.match(match))
            shownUpTo = match.line
            for (offset, text) in match.after.enumerated() {
                let line = match.line + 1 + offset
                if !matches.contains(where: { $0.line == line }), line > shownUpTo {
                    rows.append(.context(url: match.file, line: line, text: text))
                    shownUpTo = line
                } else {
                    break
                }
            }
        }
        table.reloadData()
        if wasEmpty, let row = rows.firstIndex(where: { if case .match = $0 { return true } else { return false } }) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
    }

    private func finished(_ summary: TextSearch.Summary) {
        search = nil
        let formatter = Preferences.shared.formatter
        func number(_ value: Int) -> String { formatter.decimalNumber(Double(value), maxDecimals: 0) }
        if let error = summary.error {
            statusLabel.stringValue = L("Espressione regolare non valida: %@", error)
            statusLabel.textColor = .systemRed
        } else {
            var text = L("Righe trovate: %@ in %@ file; file letti: %@",
                         number(summary.matches), number(summary.filesWithMatches), number(summary.files))
            if summary.truncated { text += "  ·  " + L("ferma alle prime %@", number(TextSearch.matchLimit)) }
            if summary.cancelled { text += "  ·  " + L("interrotta") }
            statusLabel.stringValue = text
            statusLabel.textColor = .secondaryLabelColor
        }
        updateButtons()
        if !rows.isEmpty { window?.makeFirstResponder(table) }
    }

    private func updateButtons() {
        startButton.title = search == nil ? L("Cerca") : L("Ferma")
        let hasRow = table.selectedRow >= 0
        for button in [editorButton, viewButton, revealButton] { button.isEnabled = hasRow }
    }

    // MARK: - Results

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let field = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier("cell"), owner: self) as? NSTextField
            ?? {
                let field = NSTextField(labelWithString: "")
                field.identifier = NSUserInterfaceItemIdentifier("cell")
                field.allowsExpansionToolTips = true
                field.lineBreakMode = .byTruncatingTail
                return field
            }()
        let mono = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        let number = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        switch rows[row] {
        case .file(let path, _, let count):
            let text = NSMutableAttributedString(
                string: path, attributes: [.font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: NSColor.labelColor])
            text.append(NSAttributedString(
                string: "  (\(count))", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
            field.attributedStringValue = text
        case .match(let match):
            let text = NSMutableAttributedString(
                string: String(format: "%6d: ", match.line),
                attributes: [.font: number, .foregroundColor: NSColor.secondaryLabelColor])
            let line = NSMutableAttributedString(string: match.text, attributes: [.font: mono, .foregroundColor: NSColor.labelColor])
            if NSMaxRange(match.range) <= line.length {
                line.addAttributes([
                    .backgroundColor: NSColor.systemYellow.withAlphaComponent(0.45),
                    .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .bold),
                ], range: match.range)
            }
            text.append(line)
            field.attributedStringValue = text
        case .context(_, let lineNumber, let line):
            let text = NSMutableAttributedString(
                string: String(format: "%6d- ", lineNumber),
                attributes: [.font: number, .foregroundColor: NSColor.tertiaryLabelColor])
            text.append(NSAttributedString(string: line, attributes: [.font: mono, .foregroundColor: NSColor.secondaryLabelColor]))
            field.attributedStringValue = text
        }
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    /// The file and line of a row: a file row stands for its first match.
    private func target(of row: Int) -> (url: URL, line: Int)? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .match(let match): return (match.file, match.line)
        case .context(let url, let line, _): return (url, line)
        case .file(_, let url, _):
            if row + 1 < rows.count, let next = target(of: row + 1) { return (url, next.line) }
            return (url, 1)
        }
    }

    private var selectedTarget: (url: URL, line: Int)? {
        target(of: table.clickedRow >= 0 ? table.clickedRow : table.selectedRow)
    }

    /// The right click on a result: the editor, the viewer, the panel, the path.
    private func rowMenu(_ row: Int) -> [NSMenuItem] {
        guard target(of: row) != nil else { return [] }
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        return [
            add(L("Apri nell'editor"), #selector(openInEditor(_:))),
            add(L("Visualizza"), #selector(viewSelected(_:))),
            add(L("Mostra nel pannello"), #selector(revealSelected(_:))),
            .separator(),
            add(L("Copia percorso"), #selector(copySelectedPath(_:))),
            add(L("Copia percorso e riga"), #selector(copySelectedPathAndLine(_:))),
        ]
    }

    @objc private func copySelectedPath(_ sender: Any?) {
        guard let target = selectedTarget else { return NSSound.beep() }
        copyToClipboard(target.url.path)
    }

    @objc private func copySelectedPathAndLine(_ sender: Any?) {
        guard let target = selectedTarget else { return NSSound.beep() }
        copyToClipboard("\(target.url.path):\(target.line)")
    }

    #if DEBUG
    func debugRowMenu(_ row: Int) -> String {
        rowMenu(row).filter { !$0.isSeparatorItem }.map { "  " + $0.title }.joined(separator: "\n")
    }
    #endif

    @objc private func openInEditor(_ sender: Any?) {
        guard let target = selectedTarget else { return NSSound.beep() }
        EditorLauncher.open([target.url], line: target.line)
    }

    @objc private func viewSelected(_ sender: Any?) {
        guard let target = selectedTarget else { return NSSound.beep() }
        ViewerWindowController.show(target.url, line: target.line)
    }

    @objc private func revealSelected(_ sender: Any?) {
        guard let target = selectedTarget else { return NSSound.beep() }
        onReveal?(target.url)
    }

    #if DEBUG
    /// `codeSearch:text|files|regex|case|word|context|ignored` fills the form and starts.
    func debugSearch(_ fields: [String]) {
        searchField.stringValue = fields.first ?? ""
        filesField.stringValue = fields.count > 1 ? fields[1] : ""
        regexBox.state = fields.count > 2 && fields[2] == "1" ? .on : .off
        caseBox.state = fields.count > 3 && fields[3] == "1" ? .on : .off
        wordBox.state = fields.count > 4 && fields[4] == "1" ? .on : .off
        contextPopUp.selectItem(at: fields.count > 5 ? Int(fields[5]) ?? 1 : 1)
        ignoredBox.state = fields.count > 6 && fields[6] == "0" ? .off : .on
        start()
    }

    var debugText: String {
        ([statusLabel.stringValue] + rows.map { row -> String in
            switch row {
            case .file(let path, _, let count): return "  \(path) (\(count))"
            case .match(let match): return "    \(match.line): \(match.text)"
            case .context(_, let line, let text): return "    \(line)- \(text)"
            }
        }).joined(separator: "\n")
    }

    /// `codeSearchOpen:row` opens a row as Return does; `codeSearchView:row` as F3.
    func debugOpen(row: Int, viewing: Bool) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        if viewing { viewSelected(nil) } else { openInEditor(nil) }
    }
    #endif
}
