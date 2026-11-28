import AppKit
import BiforaCore

/// Which columns each side shows, in which order, and how some of them
/// write their values. The same choices are in the menu of the column
/// headers of each panel.
final class ColumnsSettingsViewController: SettingsSectionViewController, NSTableViewDataSource, NSTableViewDelegate {
    /// The side whose columns are shown.
    var side: PanelSide = .left {
        didSet { if isViewLoaded, side != oldValue { reload() } }
    }

    private var sidePopUp = NSPopUpButton()
    private let table = NSTableView()
    private let upButton = NSButton(title: "", target: nil, action: nil)
    private let downButton = NSButton(title: "", target: nil, action: nil)
    private let copyButton = NSButton(title: "", target: nil, action: nil)
    private let resetButton = NSButton(title: "", target: nil, action: nil)
    private var permissionsPopUp = NSPopUpButton()
    private var ownerPopUp = NSPopUpButton()
    /// The name, the shown columns in their order, then the hidden ones.
    private var rows: [SortKey] = []
    private static let rowType = NSPasteboard.PasteboardType("it.santin.Bifora.column-row")
    private static let checkIdentifier = NSUserInterfaceItemIdentifier("check")

    private var layout: ColumnLayout { Preferences.shared.columns(for: side) }

    override func loadView() {
        sidePopUp = popUp(PanelSide.allCases.map(\.title), action: #selector(sideChosen(_:)))

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("column"))
        column.width = 240
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 20
        table.allowsMultipleSelection = false
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([Self.rowType])
        table.draggingDestinationFeedbackStyle = .gap
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: 260),
            scroll.heightAnchor.constraint(equalToConstant: 250),
        ])

        func button(_ button: NSButton, _ title: String, _ action: Selector) -> NSButton {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            return button
        }
        let moveButtons = NSStackView(views: [
            button(upButton, L("Sposta su"), #selector(moveColumnUp(_:))),
            button(downButton, L("Sposta giù"), #selector(moveColumnDown(_:))),
        ])
        let sideButtons = NSStackView(views: [
            button(copyButton, L("Copia nell'altro pannello"), #selector(copyToOtherSide(_:))),
            button(resetButton, L("Ripristina predefinite"), #selector(reset(_:))),
        ])
        for stack in [moveButtons, sideButtons] {
            stack.orientation = .horizontal
            stack.spacing = 8
        }

        permissionsPopUp = popUp([L("Simboli (rwxr-xr-x)"), L("Numero ottale (755)")], action: #selector(formatChosen(_:)))
        ownerPopUp = popUp([L("Per nome"), L("Per numero (uid e gid)")], action: #selector(formatChosen(_:)))

        addRow(L("Pannello:"), sidePopUp)
        addRow(L("Colonne:"), scroll)
        addRow(nil, moveButtons)
        addRow(nil, note(L("Spunta le colonne da mostrare e trascinale per cambiarne l'ordine. Ogni pannello ha le sue colonne, uguali per tutte le sue schede; si scelgono anche con il tasto destro sulle intestazioni delle colonne.")))
        addRow(nil, sideButtons)
        addRow(L("Permessi:"), permissionsPopUp)
        addRow(L("Proprietario e gruppo:"), ownerPopUp)
        finishLayout(width: 560)
        placeAtTop(scroll)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(preferencesChanged(_:)), name: Preferences.columnsDidChange, object: nil)
        center.addObserver(self, selector: #selector(preferencesChanged(_:)), name: Preferences.formatsDidChange, object: nil)
        reload()
    }

    @objc private func preferencesChanged(_ notification: Notification) {
        reload()
    }

    private func reload() {
        let selected = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
        let layout = self.layout
        rows = [.name] + layout.keys + SortKey.groups.joined().filter { !layout.contains($0) }
        table.reloadData()
        if let selected, let row = rows.firstIndex(of: selected) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        sidePopUp.selectItem(at: PanelSide.allCases.firstIndex(of: side) ?? 0)
        permissionsPopUp.selectItem(at: PermissionsStyle.allCases.firstIndex(of: Preferences.shared.permissionsStyle) ?? 0)
        ownerPopUp.selectItem(at: OwnerStyle.allCases.firstIndex(of: Preferences.shared.ownerStyle) ?? 0)
        copyButton.isEnabled = Preferences.shared.columns(for: side.other) != layout
        resetButton.isEnabled = layout != .standard
        updateButtons()
    }

    /// Rows of the shown columns other than the name: the ones that move.
    private func isMovable(_ row: Int) -> Bool {
        row >= 1 && row <= layout.columns.count
    }

    private func updateButtons() {
        let row = table.selectedRow
        upButton.isEnabled = isMovable(row) && row > 1
        downButton.isEnabled = isMovable(row) && row < layout.columns.count
    }

    private func save(_ layout: ColumnLayout, select key: SortKey?) {
        Preferences.shared.setColumns(layout, for: side)
        if let key, let row = rows.firstIndex(of: key) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
        updateButtons()
    }

    // MARK: - Actions

    @objc private func sideChosen(_ sender: Any?) {
        side = PanelSide.allCases[max(0, sidePopUp.indexOfSelectedItem)]
    }

    @objc private func formatChosen(_ sender: Any?) {
        Preferences.shared.permissionsStyle = PermissionsStyle.allCases[max(0, permissionsPopUp.indexOfSelectedItem)]
        Preferences.shared.ownerStyle = OwnerStyle.allCases[max(0, ownerPopUp.indexOfSelectedItem)]
    }

    @objc private func toggled(_ sender: NSButton) {
        guard rows.indices.contains(sender.tag) else { return }
        let key = rows[sender.tag]
        var layout = self.layout
        layout.toggle(key)
        save(layout, select: key)
    }

    private func move(_ offset: Int) {
        let row = table.selectedRow
        guard isMovable(row), isMovable(row + offset) else { return }
        var layout = self.layout
        layout.move(from: row - 1, to: row - 1 + offset)
        save(layout, select: rows[row])
    }

    @objc private func moveColumnUp(_ sender: Any?) { move(-1) }
    @objc private func moveColumnDown(_ sender: Any?) { move(1) }

    @objc private func copyToOtherSide(_ sender: Any?) {
        Preferences.shared.setColumns(layout, for: side.other)
    }

    @objc private func reset(_ sender: Any?) {
        save(.standard, select: nil)
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let key = rows[row]
        let check = tableView.makeView(withIdentifier: Self.checkIdentifier, owner: nil) as? NSButton
            ?? NSButton(checkboxWithTitle: "", target: self, action: #selector(toggled(_:)))
        check.identifier = Self.checkIdentifier
        check.title = key.title
        check.toolTip = key.help
        check.tag = row
        check.state = layout.contains(key) ? .on : .off
        // The name is always shown.
        check.isEnabled = key != .name
        return check
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard isMovable(row) else { return nil }
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.rowType)
        return item
    }

    /// A shown column goes between the other shown ones, after the name.
    func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo,
        proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard dropOperation == .above, draggedRow(info) != nil,
              row >= 1, row <= layout.columns.count + 1 else { return [] }
        return .move
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
        row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        guard let from = draggedRow(info) else { return false }
        // Indexes among the shown columns; the row taken out shifts the rest.
        let target = (from < row ? row - 1 : row) - 1
        var layout = self.layout
        let key = rows[from]
        layout.move(from: from - 1, to: target)
        save(layout, select: key)
        return true
    }

    private func draggedRow(_ info: NSDraggingInfo) -> Int? {
        guard let text = info.draggingPasteboard.string(forType: Self.rowType),
              let row = Int(text), isMovable(row) else { return nil }
        return row
    }
}
