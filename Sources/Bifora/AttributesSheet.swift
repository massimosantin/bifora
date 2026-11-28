import AppKit
import BiforaCore

/// Tools → Change Attributes (Cmd+I): the dates, the permission bits and
/// the Finder tags of the marked files, or of the one under the cursor.
/// What the files share fills the form; only what is changed is applied.
@MainActor
final class AttributesSheetController: NSWindowController, NSTokenFieldDelegate {
    private static var current: AttributesSheetController?

    #if DEBUG
    static var debugCurrent: AttributesSheetController? { current }
    #endif

    static func show(_ urls: [URL], on parent: NSWindow, done: @escaping () -> Void) {
        let controller = AttributesSheetController(urls: urls, done: done)
        current = controller
        guard let sheet = controller.window else { return }
        parent.beginSheet(sheet) { _ in
            MainActor.assumeIsolated { current = nil }
        }
    }

    private let urls: [URL]
    private let done: () -> Void
    private let shared: SharedAttributes

    private let modifiedBox = NSButton(checkboxWithTitle: L("Modificato:"), target: nil, action: nil)
    private let createdBox = NSButton(checkboxWithTitle: L("Creato:"), target: nil, action: nil)
    private let modifiedPicker = NSDatePicker()
    private let createdPicker = NSDatePicker()
    /// The nine permission boxes, by bit.
    private var bitBoxes: [Int: NSButton] = [:]
    private let octalLabel = NSTextField(labelWithString: "")
    private let tagsField = NSTokenField()
    private let someTagsLabel = NSTextField(labelWithString: "")
    private let recursiveBox = NSButton(checkboxWithTitle: L("Anche il contenuto delle cartelle"), target: nil, action: nil)
    private let statusLabel = NSTextField(wrappingLabelWithString: "")

    private init(urls: [URL], done: @escaping () -> Void) {
        self.urls = urls
        self.done = done
        shared = FileAttributes.shared(urls)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                              styleMask: [.titled], backing: .buffered, defer: true)
        super.init(window: window)
        buildViews(in: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func buildViews(in window: NSWindow) {
        let title = NSTextField(labelWithString: urls.count == 1
            ? L("Attributi di «%@»", urls[0].lastPathComponent) : L("Attributi di %d elementi", urls.count))
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)

        for (box, picker, value) in [(modifiedBox, modifiedPicker, shared.modified), (createdBox, createdPicker, shared.created)] {
            picker.datePickerStyle = .textFieldAndStepper
            picker.datePickerElements = [.yearMonthDay, .hourMinuteSecond]
            picker.dateValue = value ?? Date()
            picker.isEnabled = false
            picker.target = self
            picker.action = #selector(dateEdited(_:))
            box.target = self
            box.action = #selector(dateBoxChanged(_:))
            box.toolTip = value == nil && urls.count > 1 ? L("Le date dei file sono diverse: spunta per dare a tutti questa.") : nil
        }
        let now = NSButton(title: L("Adesso"), target: self, action: #selector(setNow(_:)))
        now.bezelStyle = .rounded
        now.controlSize = .small

        // Owner, group, others × read, write, execute.
        let grid = NSGridView()
        grid.addRow(with: [NSGridCell.emptyContentView, NSTextField(labelWithString: L("Lettura")),
                           NSTextField(labelWithString: L("Scrittura")), NSTextField(labelWithString: L("Esecuzione"))])
        for (row, title) in [L("Proprietario"), L("Gruppo"), L("Altri")].enumerated() {
            var cells: [NSView] = [NSTextField(labelWithString: title)]
            for column in 0..<3 {
                let bit = FileAttributes.permissionBits[row * 3 + column]
                let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(bitChanged(_:)))
                box.allowsMixedState = true
                box.tag = bit
                switch shared.bits[bit] {
                case true?: box.state = .on
                case false?: box.state = .off
                case nil: box.state = .mixed
                }
                bitBoxes[bit] = box
                cells.append(box)
            }
            grid.addRow(with: cells)
        }
        grid.column(at: 0).xPlacement = .trailing
        for column in 1..<4 { grid.column(at: column).xPlacement = .center }
        grid.rowSpacing = 4
        grid.columnSpacing = 16
        octalLabel.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        octalLabel.textColor = .secondaryLabelColor
        updateOctal()

        tagsField.objectValue = shared.commonTags
        tagsField.delegate = self
        tagsField.placeholderString = L("Etichette del Finder")
        tagsField.widthAnchor.constraint(equalToConstant: 360).isActive = true
        someTagsLabel.textColor = .secondaryLabelColor
        someTagsLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        someTagsLabel.stringValue = shared.someTags.isEmpty ? "" : L("Solo su alcuni, restano: %@", shared.someTags.joined(separator: ", "))
        someTagsLabel.isHidden = shared.someTags.isEmpty

        let hasFolders = urls.contains { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        recursiveBox.isHidden = !hasFolders
        recursiveBox.toolTip = L("Date, permessi ed etichette vanno anche a tutto ciò che le cartelle contengono.")
        statusLabel.textColor = .systemRed
        statusLabel.isHidden = true

        let cancel = NSButton(title: L("Annulla"), target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let apply = NSButton(title: L("Applica"), target: self, action: #selector(apply(_:)))
        apply.keyEquivalent = "\r"
        let buttons = NSStackView(views: [NSView(), cancel, apply])
        buttons.views[0].setContentHuggingPriority(.init(1), for: .horizontal)

        let form = NSGridView(views: [
            [modifiedBox, modifiedPicker],
            [createdBox, NSStackView(views: [createdPicker, now])],
            [NSTextField(labelWithString: L("Permessi:")), grid],
            [NSGridCell.emptyContentView, octalLabel],
            [NSTextField(labelWithString: L("Etichette:")), tagsField],
            [NSGridCell.emptyContentView, someTagsLabel],
        ])
        form.column(at: 0).xPlacement = .trailing
        form.rowAlignment = .firstBaseline
        form.rowSpacing = 10

        let stack = NSStackView(views: [title, form, recursiveBox, statusLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        statusLabel.preferredMaxLayoutWidth = 460
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
    }

    @objc private func dateBoxChanged(_ sender: NSButton) {
        modifiedPicker.isEnabled = modifiedBox.state == .on
        createdPicker.isEnabled = createdBox.state == .on
    }

    @objc private func dateEdited(_ sender: NSDatePicker) {
        (sender === modifiedPicker ? modifiedBox : createdBox).state = .on
        dateBoxChanged(modifiedBox)
    }

    /// Both dates to now, ticked.
    @objc private func setNow(_ sender: Any?) {
        modifiedPicker.dateValue = Date()
        createdPicker.dateValue = Date()
        modifiedBox.state = .on
        createdBox.state = .on
        dateBoxChanged(modifiedBox)
    }

    @objc private func bitChanged(_ sender: NSButton) {
        // A click on a mixed box goes to on, not back to mixed.
        if sender.state == .mixed { sender.state = .on }
        updateOctal()
    }

    private func updateOctal() {
        var digits = ""
        for group in 0..<3 {
            let bits = FileAttributes.permissionBits[(group * 3)..<(group * 3 + 3)]
            if bits.contains(where: { bitBoxes[$0]?.state == .mixed }) {
                digits += "?"
            } else {
                digits += String(bits.reduce(0) { $0 + (bitBoxes[$1]?.state == .on ? $1 >> ((2 - group) * 3) : 0) })
            }
        }
        octalLabel.stringValue = digits
    }

    /// What the form asks: only what differs from what the files share.
    func change() -> AttributeChange {
        var change = AttributeChange()
        if modifiedBox.state == .on { change.modified = modifiedPicker.dateValue }
        if createdBox.state == .on { change.created = createdPicker.dateValue }
        for (bit, box) in bitBoxes {
            let before = shared.bits[bit]
            if box.state == .on, before != true { change.setBits |= bit }
            if box.state == .off, before != false { change.clearBits |= bit }
        }
        let tags = (tagsField.objectValue as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        change.addTags = tags.filter { !shared.commonTags.contains($0) }
        change.removeTags = shared.commonTags.filter { !tags.contains($0) }
        change.recursive = !recursiveBox.isHidden && recursiveBox.state == .on
        return change
    }

    @objc private func apply(_ sender: Any?) {
        let change = change()
        guard !change.isEmpty else { return close() }
        do {
            try FileAttributes.apply(change, to: urls)
        } catch {
            statusLabel.stringValue = error.localizedDescription
            statusLabel.isHidden = false
            done()
            return
        }
        done()
        close()
    }

    @objc private func cancel(_ sender: Any?) { close() }

    override func close() {
        guard let window, let parent = window.sheetParent else { return super.close() }
        parent.endSheet(window)
    }

    #if DEBUG
    /// `attributesSet:modified=2023-11-14 12:00|bits=+100-022|tags=Blue;Work|recursive`
    func debugSet(_ fields: [String]) {
        for field in fields {
            let parts = field.split(separator: "=", maxSplits: 1).map(String.init)
            switch parts.first {
            case "modified":
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd HH:mm"
                if let date = formatter.date(from: parts.count > 1 ? parts[1] : "") {
                    modifiedPicker.dateValue = date
                    modifiedBox.state = .on
                }
            case "bits":
                // bits=+100-004: octal groups, each set (+) or cleared (-).
                let text = parts.count > 1 ? parts[1] : ""
                let pattern = try! NSRegularExpression(pattern: "([+-])([0-7]+)")
                for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    guard let signRange = Range(match.range(at: 1), in: text), let digitsRange = Range(match.range(at: 2), in: text),
                          let bits = Int(text[digitsRange], radix: 8) else { continue }
                    for (bit, box) in bitBoxes where bits & bit != 0 { box.state = text[signRange] == "+" ? .on : .off }
                }
            case "tags":
                tagsField.objectValue = (parts.count > 1 ? parts[1] : "").split(separator: ";").map(String.init)
            case "recursive":
                recursiveBox.state = .on
            default:
                break
            }
        }
        updateOctal()
    }

    func debugApply() { apply(nil) }

    var debugText: String {
        let c = change()
        return "octal \(octalLabel.stringValue); set \(String(c.setBits, radix: 8)) clear \(String(c.clearBits, radix: 8)); "
            + "tags +\(c.addTags) -\(c.removeTags); modified \(c.modified.map { "\($0)" } ?? "-"); recursive \(c.recursive)"
    }
    #endif
}

extension MainWindowController {
    /// Tools → Change Attributes (Cmd+I).
    @objc func changeAttributes(_ sender: Any?) {
        let panel = active
        let urls = panel.targets()
        guard panel.archive == nil, !panel.isRemote, !panel.isShowingHistory, !urls.isEmpty, let window else {
            return NSSound.beep()
        }
        AttributesSheetController.show(urls, on: window) { [weak self] in self?.refresh(nil) }
    }
}
