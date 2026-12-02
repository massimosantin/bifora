import AppKit
import BiforaCore

/// The "Find files" window: what to look for at the top, the files found
/// below. It is not modal: the panels stay usable
/// while a search runs, and the results stay there to come back to.
@MainActor
final class SearchWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let shared = SearchWindowController()

    /// Asked to show a found file in the panels.
    var onReveal: ((URL) -> Void)?
    /// Asked to show every file found as the list of a panel.
    var onFeed: (([FileItem], URL) -> Void)?

    private let nameField = NSTextField()
    private let directoryField = NSTextField()
    private let textField = NSTextField()
    private let subfolders = NSButton(checkboxWithTitle: L("Sottocartelle"), target: nil, action: nil)
    private let hidden = NSButton(checkboxWithTitle: L("File nascosti"), target: nil, action: nil)
    private let packages = NSButton(checkboxWithTitle: L("Dentro i pacchetti"), target: nil, action: nil)
    private let caseSensitive = NSButton(checkboxWithTitle: L("Distingui maiuscole e minuscole"), target: nil, action: nil)
    private let sizeMode = NSPopUpButton(frame: .zero, pullsDown: false)
    private let sizeField = NSTextField()
    private let sizeUnit = NSPopUpButton(frame: .zero, pullsDown: false)
    private let dateMode = NSPopUpButton(frame: .zero, pullsDown: false)
    private let fromPicker = NSDatePicker()
    private let toPicker = NSDatePicker()
    private let startButton = NSButton(title: "", target: nil, action: nil)
    private let revealButton = NSButton(title: "", target: nil, action: nil)
    private let feedButton = NSButton(title: "", target: nil, action: nil)

    /// Bytes in each unit of the size filter, in the order of its menu.
    private let unitSizes: [Double] = [1, 1e3, 1e6, 1e9]

    private enum DateFilter: Int {
        case any, today, lastWeek, lastMonth, lastYear, range
    }
    private let status = ElasticLabel(labelWithString: "")
    private let table = NSTableView()

    private(set) var results: [FileItem] = []
    private var search: FileSearch?
    /// `mdfind`, while Spotlight searches.
    private var spotlight: Process?
    private var spotlightCancelled = false
    private var isRunning: Bool { search != nil || spotlight != nil }
    /// Bifora in the folder; Spotlight in the folder; Spotlight on the whole Mac.
    private let engine = NSPopUpButton(frame: .zero, pullsDown: false)
    private var root = URL(fileURLWithPath: "/")

    private enum Column: String, CaseIterable {
        case name, folder, size, date
    }

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = L("Cerca file")
        window.minSize = NSSize(width: 560, height: 360)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildContent(in: window)
        window.center()
        window.setFrameAutosaveName("SearchWindow")
        NotificationCenter.default.addObserver(
            self, selector: #selector(formatsChanged(_:)), name: Preferences.formatsDidChange, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func buildContent(in window: NSWindow) {
        func label(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.alignment = .right
            return label
        }
        for field in [nameField, directoryField, textField] {
            field.delegate = self
            field.usesSingleLineMode = true
            field.cell?.isScrollable = true
            field.target = self
            field.action = #selector(startOrStop(_:))
        }
        nameField.placeholderString = L("Nome o modello, per esempio *.txt; relazione*")
        textField.placeholderString = L("Facoltativo: testo che il file deve contenere")
        subfolders.state = .on

        startButton.bezelStyle = .rounded
        startButton.target = self
        startButton.action = #selector(startOrStop(_:))
        startButton.keyEquivalent = "\r"
        revealButton.title = L("Vai al file")
        revealButton.bezelStyle = .rounded
        revealButton.target = self
        revealButton.action = #selector(revealSelected(_:))
        feedButton.title = L("Mostra nel pannello")
        feedButton.bezelStyle = .rounded
        feedButton.target = self
        feedButton.action = #selector(feedToPanel(_:))

        sizeMode.addItems(withTitles: [L("Qualsiasi dimensione"), L("Almeno"), L("Al massimo")])
        sizeUnit.addItems(withTitles: [L("byte"), "KB", "MB", "GB"])
        sizeUnit.selectItem(at: 2)
        sizeField.alignment = .right
        sizeField.widthAnchor.constraint(equalToConstant: 80).isActive = true
        sizeField.target = self
        sizeField.action = #selector(startOrStop(_:))
        dateMode.addItems(withTitles: [
            L("Qualsiasi data"), L("Oggi"), L("Ultimi 7 giorni"), L("Ultimi 30 giorni"), L("Ultimo anno"),
            L("Tra due date"),
        ])
        for picker in [fromPicker, toPicker] {
            picker.datePickerStyle = .textField
            picker.datePickerElements = .yearMonthDay
            picker.isBezeled = true
        }
        fromPicker.dateValue = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        toPicker.dateValue = Date()
        for popUp in [sizeMode, dateMode] {
            popUp.target = self
            popUp.action = #selector(filterModeChanged(_:))
        }
        let sizeRow = NSStackView(views: [sizeMode, sizeField, sizeUnit])
        sizeRow.orientation = .horizontal
        sizeRow.spacing = 8
        let dateRow = NSStackView(views: [dateMode, fromPicker, NSTextField(labelWithString: "–"), toPicker])
        dateRow.orientation = .horizontal
        dateRow.spacing = 8

        let options = NSStackView(views: [subfolders, hidden, packages, caseSensitive])
        options.orientation = .horizontal
        options.spacing = 16

        engine.addItems(withTitles: [L("Bifora, nella cartella"), L("Spotlight, nella cartella"), L("Spotlight, in tutto il Mac")])
        engine.target = self
        engine.action = #selector(engineChanged(_:))
        engine.toolTip = L("Spotlight cerca nel suo indice: è immediato anche su tutto il Mac, ma trova solo ciò che ha indicizzato e non i file nascosti.")

        let form = NSGridView(views: [
            [label(L("Cerca:")), nameField],
            [label(L("In:")), directoryField],
            [label(L("Con:")), engine],
            [label(L("Testo contenuto:")), textField],
            [label(L("Dimensione:")), sizeRow],
            [label(L("Modificato:")), dateRow],
            [NSGridCell.emptyContentView, options],
        ])
        form.rowSpacing = 8
        form.columnSpacing = 8
        form.column(at: 0).xPlacement = .trailing
        form.rowAlignment = .firstBaseline
        form.translatesAutoresizingMaskIntoConstraints = false

        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingMiddle

        let titles: [Column: (String, CGFloat)] = [
            .name: (L("Nome"), 280), .folder: (L("Cartella"), 220), .size: (L("Dimensione"), 90), .date: (L("Data"), 130),
        ]
        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = titles[column]?.0 ?? ""
            tableColumn.width = titles[column]?.1 ?? 100
            tableColumn.minWidth = 60
            tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: true)
            if column == .size { tableColumn.headerCell.alignment = .right }
            // Name and folder share the room; size and date keep theirs.
            let flexible = column == .name || column == .folder
            tableColumn.resizingMask = flexible ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            table.addTableColumn(tableColumn)
        }
        table.dataSource = self
        table.delegate = self
        table.style = .fullWidth
        table.rowHeight = 20
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        table.target = self
        table.doubleAction = #selector(revealSelected(_:))
        table.menu = RowMenu(table: table) { [weak self] row in self?.rowMenu(row) ?? [] }
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let bottom = NSStackView(views: [status, feedButton, revealButton, startButton])
        bottom.orientation = .horizontal
        bottom.spacing = 12
        bottom.translatesAutoresizingMaskIntoConstraints = false
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)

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
        // The text fields stretch; the filter rows keep their natural width.
        form.cell(for: sizeRow)?.xPlacement = .leading
        form.cell(for: dateRow)?.xPlacement = .leading
        form.cell(for: options)?.xPlacement = .leading
        form.cell(for: engine)?.xPlacement = .leading
        filterModeChanged(nil)
        updateButtons()
    }

    // MARK: - Showing

    /// Brings the window up, ready to search in `directory`.
    func show(directory: URL, includeHidden: Bool, spotlight: Bool = false) {
        if !isRunning {
            directoryField.stringValue = (directory.path as NSString).abbreviatingWithTildeInPath
            hidden.state = includeHidden ? .on : .off
            if spotlight {
                engine.selectItem(at: 2)
                engineChanged(nil)
            }
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(nameField)
    }

    /// Esc: stops a running search, else closes the window.
    override func cancelOperation(_ sender: Any?) {
        if isRunning { stop() } else { close() }
    }

    // MARK: - Searching

    private var criteria: SearchCriteria? {
        let typed = directoryField.stringValue.trimmingCharacters(in: .whitespaces)
        let path = (typed as NSString).expandingTildeInPath
        var isDirectory: ObjCBool = false
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            status.stringValue = L("La cartella «%@» non esiste.", directoryField.stringValue)
            return nil
        }
        var criteria = SearchCriteria(
            directory: URL(fileURLWithPath: path, isDirectory: true), name: nameField.stringValue,
            includeSubfolders: subfolders.state == .on, includeHidden: hidden.state == .on,
            searchPackages: packages.state == .on, text: textField.stringValue,
            caseSensitive: caseSensitive.state == .on)

        if sizeMode.indexOfSelectedItem > 0 {
            // Either decimal separator will do.
            let typed = sizeField.stringValue.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            guard let value = Double(typed), value >= 0 else {
                status.stringValue = L("Indica una dimensione valida.")
                return nil
            }
            let bytes = Int64((value * unitSizes[max(0, sizeUnit.indexOfSelectedItem)]).rounded())
            if sizeMode.indexOfSelectedItem == 1 { criteria.minimumSize = bytes } else { criteria.maximumSize = bytes }
        }

        let calendar = Calendar.current
        let now = Date()
        switch DateFilter(rawValue: dateMode.indexOfSelectedItem) ?? .any {
        case .any: break
        case .today: criteria.modifiedFrom = calendar.startOfDay(for: now)
        case .lastWeek: criteria.modifiedFrom = calendar.date(byAdding: .day, value: -7, to: now)
        case .lastMonth: criteria.modifiedFrom = calendar.date(byAdding: .day, value: -30, to: now)
        case .lastYear: criteria.modifiedFrom = calendar.date(byAdding: .year, value: -1, to: now)
        case .range:
            // Whole days: from the first instant of one to the last of the other.
            let first = min(fromPicker.dateValue, toPicker.dateValue)
            let last = max(fromPicker.dateValue, toPicker.dateValue)
            criteria.modifiedFrom = calendar.startOfDay(for: first)
            criteria.modifiedTo = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last))?
                .addingTimeInterval(-1)
        }
        return criteria
    }

    @objc private func filterModeChanged(_ sender: Any?) {
        let sized = sizeMode.indexOfSelectedItem > 0
        sizeField.isEnabled = sized
        sizeUnit.isEnabled = sized
        let ranged = dateMode.indexOfSelectedItem == DateFilter.range.rawValue
        fromPicker.isEnabled = ranged
        toPicker.isEnabled = ranged
        if sized, sender as? NSPopUpButton === sizeMode { window?.makeFirstResponder(sizeField) }
    }

    @objc private func engineChanged(_ sender: Any?) {
        directoryField.isEnabled = engine.indexOfSelectedItem != 2
        packages.isEnabled = engine.indexOfSelectedItem == 0
    }

    @objc private func startOrStop(_ sender: Any?) {
        if isRunning { stop() } else { start() }
    }

    func start() {
        guard !isRunning else { return }
        guard let criteria else {
            NSSound.beep()
            return
        }
        if engine.indexOfSelectedItem > 0 {
            startSpotlight(criteria, wholeMac: engine.indexOfSelectedItem == 2)
            return
        }
        root = criteria.directory
        results = []
        table.reloadData()
        status.stringValue = L("Ricerca in corso…")

        let search = FileSearch(criteria)
        self.search = search
        search.onMatches = { [weak self] items in
            DispatchQueue.main.async {
                guard let self, self.search === search else { return }
                self.results += items
                self.table.noteNumberOfRowsChanged()
            }
        }
        search.onDirectory = { [weak self] directory in
            DispatchQueue.main.async {
                guard let self, self.search === search else { return }
                self.status.stringValue = L(
                    "%d trovati — %@", self.results.count, (directory.path as NSString).abbreviatingWithTildeInPath)
            }
        }
        updateButtons()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let summary = search.run()
            DispatchQueue.main.async {
                guard let self, self.search === search else { return }
                self.search = nil
                self.finished(summary)
            }
        }
    }

    func stop() {
        search?.cancel()
        if let spotlight {
            spotlightCancelled = true
            spotlight.terminate()
        }
    }

    /// The same form through Spotlight's index, with `mdfind`.
    private func startSpotlight(_ criteria: SearchCriteria, wholeMac: Bool) {
        let arguments: [String]
        do {
            arguments = try SpotlightSearch.arguments(criteria, wholeMac: wholeMac)
        } catch {
            status.stringValue = error.localizedDescription
            NSSound.beep()
            return
        }
        root = wholeMac ? URL(fileURLWithPath: "/") : criteria.directory
        results = []
        table.reloadData()
        status.stringValue = L("Ricerca con Spotlight…")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        spotlight = process
        spotlightCancelled = false
        updateButtons()
        let limit = FileSearch.maximumResults
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var summary = FileSearch.Summary()
            var batch: [FileItem] = []
            var pending = Data()
            func deliver() {
                let found = batch
                batch = []
                DispatchQueue.main.async {
                    guard let self, self.spotlight === process else { return }
                    self.results += found
                    self.table.noteNumberOfRowsChanged()
                    self.status.stringValue = L("%d trovati", self.results.count)
                }
            }
            func take(_ line: Substring) {
                let path = String(line)
                guard !path.isEmpty, SpotlightSearch.keeps(path, criteria: criteria, wholeMac: wholeMac),
                      let item = Self.item(at: path) else { return }
                batch.append(item)
                summary.found += 1
                if batch.count >= 200 { deliver() }
            }
            do {
                try process.run()
            } catch {
                DispatchQueue.main.async {
                    self?.spotlight = nil
                    self?.status.stringValue = error.localizedDescription
                    self?.updateButtons()
                }
                return
            }
            let handle = output.fileHandleForReading
            while summary.found < limit {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                pending.append(chunk)
                guard let last = pending.lastIndex(of: 10) else { continue }
                let complete = pending[..<last]
                pending = Data(pending[(last + 1)...])
                for line in String(decoding: complete, as: UTF8.self).split(separator: "\n") where summary.found < limit { take(line) }
            }
            if summary.found >= limit {
                summary.truncated = true
                process.terminate()
            } else if !pending.isEmpty {
                take(Substring(String(decoding: pending, as: UTF8.self)))
            }
            process.waitUntilExit()
            deliver()
            DispatchQueue.main.async {
                guard let self, self.spotlight === process else { return }
                self.spotlight = nil
                summary.cancelled = self.spotlightCancelled
                self.finished(summary)
            }
        }
    }

    /// A row for a path Spotlight found; nil when it is gone.
    nonisolated private static func item(at path: String) -> FileItem? {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isHiddenKey, .fileSizeKey, .contentModificationDateKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
        let isDirectory = values.isDirectory ?? false || values.isSymbolicLink == true && LinkedFolder.isFolder(url)
        return FileItem(url: url, name: url.lastPathComponent, isDirectory: isDirectory, isPackage: PackageCheck.isPackage(url, systemSays: values.isPackage ?? false),
                        isSymlink: values.isSymbolicLink ?? false, isHidden: values.isHidden ?? false,
                        size: isDirectory ? 0 : Int64(values.fileSize ?? 0), modified: values.contentModificationDate)
    }

    private func finished(_ summary: FileSearch.Summary) {
        sortResults()
        table.reloadData()
        if summary.truncated {
            status.stringValue = L("Mostrati i primi %d risultati: restringi la ricerca.", results.count)
        } else if summary.cancelled {
            status.stringValue = L("%d trovati, ricerca interrotta", results.count)
        } else {
            status.stringValue = L("%d trovati", results.count)
        }
        updateButtons()
        if !results.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            window?.makeFirstResponder(table)
        }
    }

    private func updateButtons() {
        startButton.title = !isRunning ? L("Avvia ricerca") : L("Interrompi")
        revealButton.isEnabled = results.indices.contains(table.selectedRow)
        feedButton.isEnabled = !isRunning && !results.isEmpty
    }

    // MARK: - Results

    /// The folder of a result, relative to where the search started.
    private func folder(of item: FileItem) -> String {
        let parent = item.url.deletingLastPathComponent().standardizedFileURL.path
        let base = root.standardizedFileURL.path
        if parent == base { return "." }
        return parent.hasPrefix(base + "/") ? String(parent.dropFirst(base.count + 1)) : parent
    }

    private func sortResults() {
        guard let descriptor = table.sortDescriptors.first, let column = descriptor.key.flatMap(Column.init(rawValue:)) else {
            return
        }
        func ordered(_ a: FileItem, _ b: FileItem) -> Bool {
            switch column {
            case .name: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .folder: return folder(of: a).localizedStandardCompare(folder(of: b)) == .orderedAscending
            case .size: return a.size < b.size
            case .date: return (a.modified ?? .distantPast) < (b.modified ?? .distantPast)
            }
        }
        results.sort { descriptor.ascending ? ordered($0, $1) : ordered($1, $0) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        let selected = results.indices.contains(table.selectedRow) ? results[table.selectedRow].url : nil
        sortResults()
        table.reloadData()
        if let selected, let row = results.firstIndex(where: { $0.url == selected }) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, results.indices.contains(row),
              let column = Column(rawValue: tableColumn.identifier.rawValue) else { return nil }
        let item = results[row]
        let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? FileCellView
            ?? FileCellView(
                identifier: tableColumn.identifier, showsIcon: column == .name,
                alignment: column == .size ? .right : .left)
        switch column {
        case .name:
            cell.textField?.stringValue = item.name
            cell.imageView?.image = PanelViewController.icon(forFile: item.url)
        case .folder:
            cell.textField?.stringValue = folder(of: item)
        case .size:
            cell.textField?.stringValue = item.isDirectory ? "<DIR>" : Format.columnSize(item.size)
        case .date:
            cell.textField?.stringValue = item.modified.map { Format.date($0) } ?? ""
        }
        cell.textField?.toolTip = item.url.path
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    @objc private func formatsChanged(_ notification: Notification) {
        table.reloadData()
    }

    /// The right click on a file found.
    private func rowMenu(_ row: Int) -> [NSMenuItem] {
        guard results.indices.contains(row) else { return [] }
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        let isFolder = results[row].isDirectory
        return [
            add(L("Vai al file"), #selector(revealSelected(_:))),
            isFolder ? nil : add(L("Visualizza"), #selector(viewSelectedFile(_:))),
            isFolder ? nil : add(L("Modifica"), #selector(editSelectedFile(_:))),
            .separator(),
            add(L("Mostra nel Finder"), #selector(revealSelectedInFinder(_:))),
            add(L("Copia percorso"), #selector(copySelectedPaths(_:))),
        ].compactMap { $0 }
    }

    private var chosenResults: [FileItem] {
        table.selectedRowIndexes.compactMap { results.indices.contains($0) ? results[$0] : nil }
    }

    @objc private func viewSelectedFile(_ sender: Any?) {
        guard let file = chosenResults.first(where: { !$0.isDirectory }) else { return NSSound.beep() }
        ViewerWindowController.show(file.url)
    }

    @objc private func editSelectedFile(_ sender: Any?) {
        let files = chosenResults.filter { !$0.isDirectory }.map(\.url)
        guard !files.isEmpty else { return NSSound.beep() }
        EditorLauncher.open(files)
    }

    @objc private func revealSelectedInFinder(_ sender: Any?) {
        NSWorkspace.shared.activateFileViewerSelecting(chosenResults.map(\.url))
    }

    @objc private func copySelectedPaths(_ sender: Any?) {
        copyToClipboard(chosenResults.map(\.url.path).joined(separator: "\n"))
    }

    /// Shows the selected file in the active panel, cursor on it.
    @objc func revealSelected(_ sender: Any?) {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard results.indices.contains(row) else {
            NSSound.beep()
            return
        }
        onReveal?(results[row].url)
    }

    /// Hands every file found to the active panel.
    @objc func feedToPanel(_ sender: Any?) {
        guard !isRunning, !results.isEmpty else {
            NSSound.beep()
            return
        }
        onFeed?(results, root)
    }

    #if DEBUG
    /// For the scripted checks: fills the form and starts. `size` is
    /// "mode:value:unit" by menu positions ("1:1,5:1" = at least 1,5 KB);
    /// `date` the position in the date menu.
    func debugSearch(name: String, text: String, size: String = "", date: Int = 0, engine index: Int = 0) {
        engine.selectItem(at: index)
        engineChanged(nil)
        nameField.stringValue = name
        textField.stringValue = text
        let parts = size.split(separator: ":").map(String.init)
        sizeMode.selectItem(at: parts.count == 3 ? Int(parts[0]) ?? 0 : 0)
        if parts.count == 3 {
            sizeField.stringValue = parts[1]
            sizeUnit.selectItem(at: Int(parts[2]) ?? 0)
        }
        dateMode.selectItem(at: date)
        filterModeChanged(nil)
        start()
    }

    func debugReveal(row: Int) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        revealSelected(nil)
    }

    var debugStatus: String { status.stringValue }
    var debugResults: String { results.map { "  " + $0.url.path }.joined(separator: "\n") }
    #endif
}
