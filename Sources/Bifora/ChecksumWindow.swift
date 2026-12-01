import AppKit
import BiforaCore

/// Tools → Checksums: the MD5, SHA-1, SHA-256 and SHA-512 of the marked
/// files, compared with a value pasted in; or, on a file of checksums
/// (`.sha256`, `SHA256SUMS`…), the files it lists checked against it.
@MainActor
final class ChecksumWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
    NSTextFieldDelegate {
    private static var open: [ChecksumWindowController] = []

    #if DEBUG
    static var debugFrontmost: ChecksumWindowController? { open.last }
    #endif

    private enum Outcome {
        case pending, computed([ChecksumAlgorithm: String]), failed(String)
    }

    private struct Row {
        let name: String
        let url: URL
        /// From the file of checksums, when verifying.
        let expected: String?
        let expectedAlgorithm: ChecksumAlgorithm?
        var outcome = Outcome.pending
    }

    /// Computes the checksums of `files`.
    static func show(computing files: [URL]) {
        present(ChecksumWindowController(
            rows: files.map { Row(name: $0.lastPathComponent, url: $0, expected: nil, expectedAlgorithm: nil) },
            title: files.count == 1 ? L("Checksum di %@", files[0].lastPathComponent) : L("Checksum di %@ file", String(files.count)),
            verifying: nil))
    }

    /// Checks the files listed in a file of checksums.
    static func show(verifying list: URL) {
        let text = (try? Data(contentsOf: list)).map { TextSniffer.decode($0, as: .utf8) } ?? ""
        let folder = list.deletingLastPathComponent()
        let rows = ChecksumFile.parse(text).map {
            Row(name: $0.name, url: folder.appendingPathComponent($0.name), expected: $0.hash, expectedAlgorithm: $0.algorithm)
        }
        present(ChecksumWindowController(rows: rows, title: L("Verifica di %@", list.lastPathComponent), verifying: list))
    }

    private static func present(_ controller: ChecksumWindowController) {
        open.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.start()
    }

    private var rows: [Row]
    private let verifying: URL?
    private let stop = StopFlag()
    private var done = 0

    private let algorithmPopUp = NSPopUpButton()
    private let compareField = NSTextField()
    private let table = NSTableView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let copyButton = NSButton()
    private let saveButton = NSButton()

    private init(rows: [Row], title: String, verifying: URL?) {
        self.rows = rows
        self.verifying = verifying
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 420),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = title
        window.minSize = NSSize(width: 560, height: 260)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildViews(in: window)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var algorithm: ChecksumAlgorithm {
        ChecksumAlgorithm.allCases[max(0, algorithmPopUp.indexOfSelectedItem)]
    }

    // MARK: - Views

    private func buildViews(in window: NSWindow) {
        algorithmPopUp.addItems(withTitles: ChecksumAlgorithm.allCases.map(\.name))
        algorithmPopUp.selectItem(at: ChecksumAlgorithm.allCases.firstIndex(of: .sha256) ?? 0)
        algorithmPopUp.target = self
        algorithmPopUp.action = #selector(algorithmChanged(_:))
        compareField.placeholderString = L("Incolla qui il checksum atteso")
        compareField.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        compareField.delegate = self
        let top: NSStackView
        if verifying == nil {
            top = NSStackView(views: [NSTextField(labelWithString: L("Algoritmo:")), algorithmPopUp,
                                      NSTextField(labelWithString: L("Confronta con:")), compareField])
        } else {
            top = NSStackView(views: [NSTextField(labelWithString: L("Ogni file è confrontato con il checksum della lista."))])
        }

        let columns: [(String, String, CGFloat)] = verifying == nil
            ? [("name", L("File"), 220), ("hash", L("Checksum"), 520), ("result", "", 110)]
            : [("name", L("File"), 260), ("hash", L("Checksum atteso"), 440), ("result", L("Esito"), 150)]
        for (identifier, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.style = .plain
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        copyButton.title = L("Copia")
        copyButton.toolTip = L("Copia i checksum scelti, o tutti, come li scrive shasum")
        copyButton.action = #selector(copyChecksums(_:))
        saveButton.title = L("Salva…")
        saveButton.toolTip = L("Salva i checksum in un file, come li scrive shasum")
        saveButton.action = #selector(saveChecksums(_:))
        for button in [copyButton, saveButton] {
            button.bezelStyle = .rounded
            button.target = self
            button.isHidden = verifying != nil
        }
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [statusLabel, spacer, copyButton, saveButton])

        let stack = NSStackView(views: [top, scroll, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [top, scroll, bottom] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true }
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

    // MARK: - Computing

    private func start() {
        updateStatus()
        let jobs = rows.map(\.url)
        let flag = stop
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for (index, url) in jobs.enumerated() {
                if flag.isStopped { return }
                let outcome: Outcome
                do {
                    outcome = .computed(try Checksum.compute(url, shouldStop: { flag.isStopped }))
                } catch is CancellationError {
                    return
                } catch {
                    outcome = .failed(FileManager.default.fileExists(atPath: url.path)
                        ? error.localizedDescription : L("File assente"))
                }
                DispatchQueue.main.async {
                    guard let self, !flag.isStopped else { return }
                    self.rows[index].outcome = outcome
                    self.done += 1
                    self.table.reloadData(forRowIndexes: IndexSet(integer: index), columnIndexes: IndexSet(0..<self.table.numberOfColumns))
                    self.updateStatus()
                }
            }
        }
    }

    /// Whether a row agrees with what it is compared with: nil while there
    /// is nothing to compare or the checksum is not ready.
    private func agrees(_ row: Row) -> Bool? {
        guard case .computed(let hashes) = row.outcome else { return nil }
        if let expected = row.expected {
            guard let algorithm = row.expectedAlgorithm, let hash = hashes[algorithm] else { return false }
            return Checksum.matches(expected, hash)
        }
        let typed = compareField.stringValue
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        // Whatever the algorithm of the value pasted in.
        return hashes.values.contains { Checksum.matches(typed, $0) }
    }

    private func updateStatus() {
        let formatter = Preferences.shared.formatter
        func number(_ value: Int) -> String { formatter.decimalNumber(Double(value), maxDecimals: 0) }
        if done < rows.count {
            statusLabel.stringValue = L("Calcolo: %@ di %@ file…", number(done), number(rows.count))
            statusLabel.textColor = .secondaryLabelColor
            return
        }
        let results = rows.map(agrees)
        let failed = rows.filter { if case .failed = $0.outcome { return true } else { return false } }.count
        if verifying != nil {
            let good = results.filter { $0 == true }.count
            let bad = rows.count - good - failed
            statusLabel.stringValue = L("Corrispondono: %@; diversi: %@; assenti o illeggibili: %@", number(good), number(bad), number(failed))
            statusLabel.textColor = bad + failed > 0 ? .systemRed : .systemGreen
        } else if results.contains(where: { $0 != nil }) {
            let good = results.filter { $0 == true }.count
            statusLabel.stringValue = good > 0 ? L("Corrisponde: %@ di %@", number(good), number(rows.count)) : L("Nessun file corrisponde.")
            statusLabel.textColor = good > 0 ? .systemGreen : .systemRed
        } else {
            statusLabel.stringValue = L("File: %@", number(rows.count))
                + (failed > 0 ? "  ·  " + L("illeggibili: %@", number(failed)) : "")
            statusLabel.textColor = .secondaryLabelColor
        }
    }

    @objc private func algorithmChanged(_ sender: Any?) {
        table.reloadData()
    }

    func controlTextDidChange(_ notification: Notification) {
        table.reloadData()
        updateStatus()
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, rows.indices.contains(row) else { return nil }
        let field = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.allowsExpansionToolTips = true
            field.lineBreakMode = identifier.rawValue == "name" ? .byTruncatingMiddle : .byTruncatingTail
            field.isSelectable = identifier.rawValue == "hash"
            return field
        }()
        let item = rows[row]
        field.textColor = .labelColor
        field.font = identifier.rawValue == "hash" ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 12)
        switch identifier.rawValue {
        case "name":
            field.stringValue = item.name
            field.toolTip = item.url.path
        case "hash":
            if let expected = item.expected {
                field.stringValue = expected
            } else {
                switch item.outcome {
                case .pending:
                    field.stringValue = "…"
                    field.textColor = .secondaryLabelColor
                case .computed(let hashes):
                    field.stringValue = hashes[algorithm] ?? ""
                case .failed(let message):
                    field.stringValue = message
                    field.textColor = .systemRed
                }
            }
        default:
            switch (agrees(item), item.outcome) {
            case (_, .failed(let message)) where item.expected != nil:
                field.stringValue = message
                field.textColor = .systemRed
            case (true?, _):
                field.stringValue = "✓ " + L("corrisponde")
                field.textColor = .systemGreen
            case (false?, _):
                field.stringValue = "✗ " + L("diverso")
                field.textColor = .systemRed
            default:
                field.stringValue = ""
            }
        }
        return field
    }

    // MARK: - Copy and save

    /// `hash  name` lines of the rows chosen, or of all.
    private func lines(relativeTo folder: URL?) -> [(name: String, hash: String)] {
        let chosen = table.selectedRowIndexes.isEmpty ? IndexSet(rows.indices) : table.selectedRowIndexes
        return chosen.compactMap { index in
            guard case .computed(let hashes) = rows[index].outcome, let hash = hashes[algorithm] else { return nil }
            let name = folder.map { FileUtilities.relativePath(to: rows[index].url, from: $0) } ?? rows[index].name
            return (name, hash)
        }
    }

    @objc private func copyChecksums(_ sender: Any?) {
        let text = ChecksumFile.text(lines(relativeTo: nil))
        guard !text.isEmpty else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func saveChecksums(_ sender: Any?) {
        guard let window, let first = rows.first else { return }
        let panel = NSSavePanel()
        panel.directoryURL = first.url.deletingLastPathComponent()
        panel.nameFieldStringValue = rows.count == 1
            ? first.name + "." + algorithm.fileExtension
            : algorithm.rawValue.uppercased() + "SUMS"
        panel.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard response == .OK, let self, let url = panel.url else { return }
                let text = ChecksumFile.text(self.lines(relativeTo: url.deletingLastPathComponent()))
                do {
                    try Data(text.utf8).write(to: url)
                } catch {
                    Prompt.error(error)
                }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        stop.stop()
        Self.open.removeAll { $0 === self }
    }

    #if DEBUG
    var debugText: String {
        ([window?.title ?? "", statusLabel.stringValue] + rows.indices.map { index in
            let row = rows[index]
            var hash = ""
            if case .computed(let hashes) = row.outcome { hash = hashes[algorithm] ?? "" }
            let verdict = agrees(row).map { $0 ? "ok" : "different" } ?? "-"
            return "  \(row.name)  \(hash)  \(verdict)"
        }).joined(separator: "\n")
    }

    func debugCompare(_ value: String) {
        compareField.stringValue = value
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }
    #endif
}
