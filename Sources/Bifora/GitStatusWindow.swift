import AppKit
import BiforaCore

/// The "Status" window: what `git status` says about a repository, as a
/// list that follows the repository while it is open. The list can be
/// handed to a panel, where the files can be marked, staged and compared.
@MainActor
final class GitStatusWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = GitStatusWindowController()

    /// Shows a file of the list in a panel, cursor on it.
    var onReveal: ((URL) -> Void)?
    /// Hands the changed files of the repository to a panel.
    var onFill: ((URL, GitStatus) -> Void)?

    private final class Window: NSWindow {
        // Esc closes it, as it closes the differences.
        override func cancelOperation(_ sender: Any?) { performClose(sender) }
    }

    /// One line of the status: a path and what happened to it.
    private struct Row {
        let entry: GitEntry
        /// Conflicts first, then what is staged, what is not, what is new.
        var group: Int {
            switch entry.state {
            case .conflicted: return 0
            case .changed(let staged, _): return staged != nil ? 1 : 2
            case .untracked: return 3
            case .ignored: return 4
            }
        }
        /// The path as shown: a renamed file says where it was.
        var title: String {
            entry.originalPath.map { "\($0) → \(entry.path)" } ?? (entry.path + (entry.isDirectory ? "/" : ""))
        }
    }

    private enum Column: String {
        case state, path, description
    }

    private let branchLabel = ElasticLabel(labelWithString: "")
    private let summaryLabel = ElasticLabel(labelWithString: "")
    private let table = NSTableView()
    private let fillButton = NSButton(title: "", target: nil, action: nil)
    private let revealButton = NSButton(title: "", target: nil, action: nil)

    private var root: URL?
    private var monitor: GitRepositoryMonitor?
    private var rows: [Row] = []

    private init() {
        let window = Window(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.minSize = NSSize(width: 460, height: 260)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildContent(in: window)
        window.center()
        window.setFrameAutosaveName("GitStatusWindow")
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowClosed(_:)), name: NSWindow.willCloseNotification, object: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func buildContent(in window: NSWindow) {
        branchLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        branchLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.lineBreakMode = .byTruncatingTail

        func addColumn(_ column: Column, _ title: String, width: CGFloat, resizes: Bool = false) {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = title
            tableColumn.width = width
            tableColumn.minWidth = min(width, 40)
            tableColumn.resizingMask = resizes ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            table.addTableColumn(tableColumn)
        }
        addColumn(.state, L("Stato"), width: 52)
        addColumn(.path, L("File"), width: 280, resizes: true)
        addColumn(.description, L("Cosa è cambiato"), width: 270)
        table.dataSource = self
        table.delegate = self
        table.style = .fullWidth
        table.rowHeight = 20
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .sequentialColumnAutoresizingStyle
        table.target = self
        table.doubleAction = #selector(revealSelected(_:))
        table.menu = RowMenu(table: table) { [weak self] row in self?.rowMenu(row) ?? [] }

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        fillButton.title = L("Mostra nel pannello a fianco")
        fillButton.bezelStyle = .rounded
        fillButton.target = self
        fillButton.action = #selector(fillPanel(_:))
        revealButton.title = L("Vai al file")
        revealButton.bezelStyle = .rounded
        revealButton.target = self
        revealButton.action = #selector(revealSelected(_:))
        revealButton.keyEquivalent = "\r"

        let buttons = NSStackView(views: [fillButton, NSView(), revealButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        let stack = NSStackView(views: [branchLabel, summaryLabel, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            branchLabel.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            summaryLabel.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
        ])
        window.contentView = content
        window.initialFirstResponder = table
    }

    /// Opens the window on the repository at `location`, and keeps its
    /// list up to date from then on.
    func show(_ location: GitLocation) {
        if monitor?.root != location.root {
            let center = NotificationCenter.default
            if let monitor { center.removeObserver(self, name: GitRepositoryMonitor.didChange, object: monitor) }
            let watched = GitRepositoryMonitor.monitor(for: location)
            monitor = watched
            center.addObserver(
                self, selector: #selector(statusChanged(_:)), name: GitRepositoryMonitor.didChange, object: watched)
        }
        root = location.root
        monitor?.refresh()
        window?.title = L("Stato — %@", location.root.lastPathComponent)
        reload()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func statusChanged(_ notification: Notification) {
        reload()
    }

    /// Closed, it stops watching the repository.
    @objc private func windowClosed(_ notification: Notification) {
        if let monitor {
            NotificationCenter.default.removeObserver(self, name: GitRepositoryMonitor.didChange, object: monitor)
        }
        monitor = nil
        root = nil
        rows = []
    }

    private func reload() {
        let selected = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow].entry.path : nil
        let status = monitor?.status
        rows = (status?.entries ?? [])
            .filter { $0.state != .ignored }
            .map(Row.init)
            .sorted { ($0.group, $0.entry.path) < ($1.group, $1.entry.path) }
        table.reloadData()
        if let selected, let row = rows.firstIndex(where: { $0.entry.path == selected }) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else if !rows.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }

        if let status {
            branchLabel.stringValue = Self.branchLine(status)
            summaryLabel.stringValue = rows.isEmpty
                ? L("Nessuna modifica: la cartella di lavoro è pulita.")
                : Self.summary(rows)
        } else {
            branchLabel.stringValue = ""
            summaryLabel.stringValue = L("Lettura dello stato in corso…")
        }
        fillButton.isEnabled = status != nil && !rows.isEmpty
        revealButton.isEnabled = !rows.isEmpty
    }

    /// Where the repository is: branch, and how it stands with its remote.
    private static func branchLine(_ status: GitStatus) -> String {
        var parts: [String] = []
        if let branch = status.branch {
            parts.append(L("Branch: %@", branch))
        } else if let commit = status.commit {
            parts.append(L("Nessun branch: commit %@", String(commit.prefix(7))))
        }
        if status.commit == nil { parts.append(L("Nessun commit")) }
        if let upstream = status.upstream {
            parts.append(L("Segue %@: %d da inviare, %d da ricevere", upstream, status.ahead, status.behind))
        } else if status.branch != nil {
            parts.append(L("Non segue un branch remoto"))
        }
        if status.isMerging {
            parts.append(L("Merge da completare con un commit"))
        } else if let pending = status.pending {
            parts.append(L("Interrotto: %@. Risolti i conflitti, Git → Continua", pending.rawValue))
        }
        return parts.joined(separator: " — ")
    }

    private static func summary(_ rows: [Row]) -> String {
        var staged = 0, unstaged = 0, untracked = 0, conflicted = 0
        for row in rows {
            switch row.entry.state {
            case .changed(let inIndex, let inTree):
                if inIndex != nil { staged += 1 }
                if inTree != nil { unstaged += 1 }
            case .untracked: untracked += 1
            case .conflicted: conflicted += 1
            case .ignored: break
            }
        }
        var text = L("In stage: %d · Non in stage: %d · Non tracciati: %d", staged, unstaged, untracked)
        if conflicted > 0 { text += " · " + L("In conflitto: %d", conflicted) }
        return text
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, rows.indices.contains(row),
              let column = Column(rawValue: tableColumn.identifier.rawValue) else { return nil }
        let entry = rows[row].entry
        let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? FileCellView
            ?? FileCellView(
                identifier: tableColumn.identifier, showsIcon: false,
                alignment: column == .state ? .center : .left)
        switch column {
        case .state:
            cell.textField?.attributedStringValue = GitText.badge(.entry(entry.state))
        case .path:
            cell.textField?.stringValue = rows[row].title
            cell.textField?.lineBreakMode = .byTruncatingHead
            cell.textField?.toolTip = rows[row].title
        case .description:
            cell.textField?.stringValue = GitText.description(.entry(entry.state))
            cell.textField?.textColor = .secondaryLabelColor
            cell.textField?.lineBreakMode = .byTruncatingTail
            cell.textField?.toolTip = GitText.description(.entry(entry.state))
        }
        return cell
    }

    // MARK: - Actions

    /// The right click on a file of the status: stage it, take it back,
    /// go to it, copy its path.
    private func rowMenu(_ row: Int) -> [NSMenuItem] {
        guard rows.indices.contains(row) else { return [] }
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        return [
            add(L("Vai al file"), #selector(revealSelected(_:))),
            .separator(),
            add(L("Aggiungi allo stage"), #selector(stageSelected(_:))),
            add(L("Togli dallo stage"), #selector(unstageSelected(_:))),
            add(L("Scarta le modifiche…"), #selector(discardSelected(_:))),
            .separator(),
            add(L("Copia percorso"), #selector(copySelectedPaths(_:))),
        ]
    }

    private var chosenPaths: [String] {
        table.selectedRowIndexes.compactMap { rows.indices.contains($0) ? rows[$0].entry.path : nil }
    }

    @objc private func stageSelected(_ sender: Any?) {
        guard let root, !chosenPaths.isEmpty else { return NSSound.beep() }
        // As Stage in the Git menu: files that may hold secrets are named first.
        if Preferences.shared.protectsSecrets,
           SecretsWarning.ask(SecretsWarning.find(chosenPaths.map { root.appendingPathComponent($0) }),
                              before: L("aggiungerli allo stage di git"), offersExclude: false) == .cancel {
            return
        }
        do {
            try Git.stage(chosenPaths, in: root)
            monitor?.refresh()
        } catch {
            Prompt.error(error)
        }
    }

    @objc private func unstageSelected(_ sender: Any?) {
        guard let root, !chosenPaths.isEmpty else { return NSSound.beep() }
        do {
            try Git.unstage(chosenPaths, in: root)
            monitor?.refresh()
        } catch {
            Prompt.error(error)
        }
    }

    @objc private func discardSelected(_ sender: Any?) {
        guard let root, let status = monitor?.status, !chosenPaths.isEmpty else { return NSSound.beep() }
        let paths = chosenPaths
        guard MainWindowController.confirmDiscard(of: paths, status: status, in: root) else { return }
        do {
            try Git.discard(paths, in: root)
            monitor?.refresh()
        } catch {
            Prompt.error(error)
        }
    }

    @objc private func copySelectedPaths(_ sender: Any?) {
        guard let root else { return }
        copyToClipboard(chosenPaths.map { root.appendingPathComponent($0).path }.joined(separator: "\n"))
    }

    /// Shows the selected file in a panel, cursor on it. A deleted file
    /// has only its folder to show.
    @objc func revealSelected(_ sender: Any?) {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard let root, rows.indices.contains(row) else {
            NSSound.beep()
            return
        }
        onReveal?(root.appendingPathComponent(rows[row].entry.path))
    }

    /// Hands the list to the panel beside the one the command came from.
    @objc func fillPanel(_ sender: Any?) {
        guard let root, let status = monitor?.status, !rows.isEmpty else {
            NSSound.beep()
            return
        }
        onFill?(root, status)
    }

    #if DEBUG
    /// For the scripted checks: the two lines above the list, then its rows.
    var debugText: String {
        let lines = rows.map { row in
            "  \(GitText.badge(.entry(row.entry.state)).string)\t\(row.title)\t\(GitText.description(.entry(row.entry.state)))"
        }
        return ([branchLabel.stringValue, summaryLabel.stringValue] + lines).joined(separator: "\n")
    }

    func debugReveal(pathStartingWith prefix: String) -> Bool {
        guard let row = rows.firstIndex(where: { $0.entry.path.hasPrefix(prefix) }) else { return false }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        revealSelected(nil)
        return true
    }
    #endif
}
