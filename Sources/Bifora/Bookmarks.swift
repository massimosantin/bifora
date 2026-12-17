import AppKit
import BiforaCore

/// The bookmarks of the user, kept in the defaults and shared by both panels.
@MainActor
final class BookmarkStore {
    static let shared = BookmarkStore()
    static let didChangeNotification = Notification.Name("Bifora.BookmarksDidChange")

    private static let key = "bookmarks"
    private let defaults = UserDefaults.standard

    private(set) var list: BookmarkList

    private init() {
        list = BookmarkList(encoded: defaults.array(forKey: Self.key) as? [[String: String]])
    }

    /// Changes the list and saves it.
    func update(_ change: (inout BookmarkList) -> Void) {
        var changed = list
        change(&changed)
        guard changed != list else { return }
        list = changed
        defaults.set(changed.encoded, forKey: Self.key)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}

/// The bookmarks section of the settings: the list, to rename, reorder,
/// add to and remove from. Names and paths are edited in place.
final class BookmarksSettingsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let table = NSTableView()
    private let renameButton = NSButton(title: "", target: nil, action: nil)
    private let removeButton = NSButton(title: "", target: nil, action: nil)
    private let upButton = NSButton(title: "", target: nil, action: nil)
    private let downButton = NSButton(title: "", target: nil, action: nil)
    private var tabTitlesBox: NSButton?

    private var bookmarks: [Bookmark] { BookmarkStore.shared.list.items }

    override func loadView() {
        for (identifier, title, width) in [("title", L("Nome"), 170.0), ("path", L("Percorso"), 330.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 22
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        func button(_ button: NSButton, _ title: String, _ action: Selector) -> NSButton {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            return button
        }
        let addButton = button(NSButton(title: "", target: nil, action: nil), L("Aggiungi…"), #selector(add(_:)))
        let buttons = NSStackView(views: [
            addButton, button(renameButton, L("Rinomina"), #selector(rename(_:))),
            button(removeButton, L("Rimuovi"), #selector(remove(_:))),
            button(upButton, L("Sposta su"), #selector(moveBookmarkUp(_:))),
            button(downButton, L("Sposta giù"), #selector(moveBookmarkDown(_:))),
        ])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let tabTitles = NSButton(
            checkboxWithTitle: L("Sulle schede, il nome del segnalibro al posto di quello della cartella"),
            target: self, action: #selector(tabTitlesChanged(_:)))
        tabTitles.state = Preferences.shared.bookmarkTabTitles ? .on : .off
        tabTitles.toolTip = L("Il suggerimento della scheda mostra comunque il percorso completo.")
        tabTitles.translatesAutoresizingMaskIntoConstraints = false
        tabTitlesBox = tabTitles

        let note = NSTextField(wrappingLabelWithString: L(
            "I segnalibri si aprono con la stella di ogni pannello o con ⌃D. ⌘D aggiunge la cartella del pannello attivo."))
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView()
        for view in [scroll, buttons, tabTitles, note] { root.addSubview(view) }
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: SettingsWindowController.width),
            scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            scroll.heightAnchor.constraint(equalToConstant: 220),
            buttons.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 10),
            buttons.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            tabTitles.topAnchor.constraint(equalTo: buttons.bottomAnchor, constant: 14),
            tabTitles.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            tabTitles.trailingAnchor.constraint(lessThanOrEqualTo: scroll.trailingAnchor),
            note.topAnchor.constraint(equalTo: tabTitles.bottomAnchor, constant: 10),
            note.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            note.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            note.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
        ])
        view = root
        root.layoutSubtreeIfNeeded()
        preferredContentSize = root.fittingSize

        NotificationCenter.default.addObserver(
            self, selector: #selector(bookmarksChanged(_:)), name: BookmarkStore.didChangeNotification, object: nil)
        updateButtons()
    }

    @objc private func bookmarksChanged(_ notification: Notification) {
        let row = table.selectedRow
        table.reloadData()
        select(min(row, bookmarks.count - 1))
    }

    private func select(_ row: Int) {
        if bookmarks.indices.contains(row) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
        updateButtons()
    }

    private func updateButtons() {
        let row = table.selectedRow
        renameButton.isEnabled = bookmarks.indices.contains(row)
        removeButton.isEnabled = bookmarks.indices.contains(row)
        upButton.isEnabled = row > 0
        downButton.isEnabled = row >= 0 && row < bookmarks.count - 1
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { bookmarks.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, bookmarks.indices.contains(row) else { return nil }
        let field = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? NSTextField ?? {
            let field = NSTextField()
            field.identifier = tableColumn.identifier
            field.allowsExpansionToolTips = true
            field.isBordered = false
            field.drawsBackground = false
            field.isEditable = true
            field.lineBreakMode = .byTruncatingMiddle
            field.delegate = self
            return field
        }()
        let bookmark = bookmarks[row]
        field.stringValue = tableColumn.identifier.rawValue == "title"
            ? bookmark.title
            : (bookmark.path as NSString).abbreviatingWithTildeInPath
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    /// A name or a path was edited in place.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let row = table.row(for: field)
        guard bookmarks.indices.contains(row) else { return }
        let text = field.stringValue
        BookmarkStore.shared.update { list in
            if field.identifier?.rawValue == "title" {
                list.rename(at: row, to: text)
            } else {
                list.setPath(at: row, to: text)
            }
        }
        // Shows what was kept, in case the edit was refused or tidied up.
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integersIn: 0..<2))
    }

    // MARK: - Buttons

    @objc private func add(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("Aggiungi")
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            BookmarkStore.shared.update { list in panel.urls.forEach { list.add($0) } }
            self?.select((self?.bookmarks.count ?? 0) - 1)
        }
    }

    /// Edits the name of the selected bookmark in its row; Return keeps
    /// it, Esc leaves it as it was.
    @objc private func rename(_ sender: Any?) {
        let row = table.selectedRow
        guard bookmarks.indices.contains(row) else { return }
        table.editColumn(table.column(withIdentifier: NSUserInterfaceItemIdentifier("title")), row: row, with: nil, select: true)
    }

    @objc private func tabTitlesChanged(_ sender: NSButton) {
        Preferences.shared.bookmarkTabTitles = sender.state == .on
    }

    @objc private func remove(_ sender: Any?) {
        let row = table.selectedRow
        BookmarkStore.shared.update { $0.remove(at: row) }
    }

    #if DEBUG
    /// The rows and the option, as the section shows them.
    var debugText: String {
        let rows = bookmarks.indices.map { row -> String in
            let field = table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTextField
            return "  \(row == table.selectedRow ? ">" : " ")\(field?.stringValue ?? "?") — \(bookmarks[row].path)"
        }
        let option = tabTitlesBox?.state == .on ? "on" : "off"
        return (["segnalibri (impostazioni), nome sulle schede: \(option)"] + rows).joined(separator: "\n")
    }

    /// Selects a row and presses Rename.
    func debugRename(row: Int) {
        select(row)
        renameButton.performClick(nil)
    }

    /// Clicks the option of the tab titles.
    func debugToggleTabTitles() {
        tabTitlesBox?.performClick(nil)
    }
    #endif

    @objc private func moveBookmarkUp(_ sender: Any?) { move(by: -1) }
    @objc private func moveBookmarkDown(_ sender: Any?) { move(by: 1) }

    private func move(by offset: Int) {
        let row = table.selectedRow
        var target: Int?
        BookmarkStore.shared.update { target = $0.move(at: row, by: offset) }
        if let target { select(target) }
    }
}
