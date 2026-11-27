import AppKit

/// Key codes of the keys handled directly by the file list.
enum Key {
    static let returnKey: UInt16 = 36
    static let keypadEnter: UInt16 = 76
    static let tab: UInt16 = 48
    static let space: UInt16 = 49
    static let backspace: UInt16 = 51
    static let forwardDelete: UInt16 = 117
    static let insert: UInt16 = 114
    static let home: UInt16 = 115
    static let end: UInt16 = 119
    static let pageUp: UInt16 = 116
    static let pageDown: UInt16 = 121
    static let up: UInt16 = 126
    static let down: UInt16 = 125
    static let left: UInt16 = 123
    static let right: UInt16 = 124
    static let escape: UInt16 = 53
    static let keypadPlus: UInt16 = 69
    static let keypadMinus: UInt16 = 78
    static let keypadMultiply: UInt16 = 67
    static let f2: UInt16 = 120
    static let f3: UInt16 = 99
    static let f4: UInt16 = 118
    static let f5: UInt16 = 96
    static let f6: UInt16 = 97
    static let f7: UInt16 = 98
    static let f8: UInt16 = 100
    static let f9: UInt16 = 101
}

enum Format {
    static let size: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    static let date: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM/yyyy HH:mm"
        return formatter
    }()

    static func bytes(_ count: Int64) -> String { size.string(fromByteCount: count) }
}

/// The file list. The single selected row is the *cursor*; the
/// multi-selection ("marks") lives in `PanelViewController`.
final class FileTableView: NSTableView {
    weak var panel: PanelViewController?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { panel?.tableDidBecomeFirstResponder() }
        return accepted
    }

    override func keyDown(with event: NSEvent) {
        if panel?.handleKeyDown(event) == true { return }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let clickedRow = row(at: convert(event.locationInWindow, from: nil))
        if event.modifierFlags.contains(.command), clickedRow >= 0 {
            window?.makeFirstResponder(self)
            panel?.setCursor(clickedRow)
            panel?.toggleMark(at: clickedRow, advance: 0)
            return
        }
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let clickedRow = row(at: convert(event.locationInWindow, from: nil))
        window?.makeFirstResponder(self)
        if clickedRow >= 0 { panel?.setCursor(clickedRow) }
        return panel?.contextMenu()
    }

    // Cmd+A marks every item instead of selecting table rows.
    override func selectAll(_ sender: Any?) {
        NSApp.sendAction(#selector(MainWindowController.markAll(_:)), to: nil, from: self)
    }
}

/// Draws the cursor as a tinted frame so the red text of marked files stays
/// readable on it, and keeps cell text colours unchanged when selected.
final class CursorRowView: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override var isEmphasized: Bool {
        didSet { needsDisplay = true }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 0.5), xRadius: 3, yRadius: 3)
        if isEmphasized {
            NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
            path.fill()
            NSColor.controlAccentColor.setStroke()
            path.lineWidth = 1
            path.stroke()
        } else {
            NSColor.secondaryLabelColor.withAlphaComponent(0.14).setFill()
            path.fill()
        }
    }
}

final class FileCellView: NSTableCellView {
    init(identifier: NSUserInterfaceItemIdentifier, showsIcon: Bool, alignment: NSTextAlignment) {
        super.init(frame: .zero)
        self.identifier = identifier

        let label = NSTextField(labelWithString: "")
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = .byTruncatingMiddle
        label.alignment = alignment
        label.font = alignment == .right
            ? .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            : .systemFont(ofSize: 12)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(label)
        textField = label

        var constraints = [
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ]
        if showsIcon {
            let icon = NSImageView()
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.imageScaling = .scaleProportionallyUpOrDown
            addSubview(icon)
            imageView = icon
            constraints += [
                icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
                icon.centerYAnchor.constraint(equalTo: centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 16),
                icon.heightAnchor.constraint(equalToConstant: 16),
                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 5),
            ]
        } else {
            constraints.append(label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2))
        }
        NSLayoutConstraint.activate(constraints)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// A label that never asks for room: it takes the width its constraints give
/// it and truncates. Used wherever the text can be long (paths, tab titles),
/// so that the text cannot widen a pane and move the divider.
final class ElasticLabel: NSTextField {
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: super.intrinsicContentSize.height)
    }
}

/// The bar above each list: shows the current path and which panel is active.
final class PathHeaderView: NSView {
    private let label = ElasticLabel(labelWithString: "")
    var onClick: (() -> Void)?

    var path: String = "" {
        didSet {
            label.stringValue = path
            label.toolTip = path
        }
    }

    var isActive = false {
        didSet {
            label.textColor = isActive ? .alternateSelectedControlTextColor : .secondaryLabelColor
            needsDisplay = true
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.lineBreakMode = .byTruncatingHead
        label.textColor = .secondaryLabelColor
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let color: NSColor = isActive ? .controlAccentColor : .unemphasizedSelectedContentBackgroundColor
        layer?.backgroundColor = color.cgColor
    }

    // The label must not swallow the click.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) { onClick?() }
}

/// The F-key legend at the bottom of the window; every button is clickable.
final class FunctionKeyBar: NSView {
    init() {
        super.init(frame: .zero)
        let definitions: [(String, Selector)] = [
            ("F2 Aggiorna", #selector(MainWindowController.refresh(_:))),
            ("F3 Visualizza", #selector(MainWindowController.viewFile(_:))),
            ("F4 Modifica", #selector(MainWindowController.editFile(_:))),
            ("F5 Copia", #selector(MainWindowController.copyFiles(_:))),
            ("F6 Sposta", #selector(MainWindowController.moveFiles(_:))),
            ("F7 Nuova cartella", #selector(MainWindowController.newFolder(_:))),
            ("F8 Elimina", #selector(MainWindowController.trashFiles(_:))),
        ]
        let buttons = definitions.map { title, action -> NSButton in
            let button = NSButton(title: title, target: nil, action: action)
            button.bezelStyle = .smallSquare
            button.font = .systemFont(ofSize: 12)
            button.refusesFirstResponder = true
            button.lineBreakMode = .byTruncatingTail
            button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return button
        }
        let stack = NSStackView(views: buttons)
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            stack.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Calls `onChange` (throttled) when entries are added to, removed from or
/// renamed inside a directory.
final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject

    init?(url: URL, onChange: @escaping () -> Void) {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
        var pending = false
        source.setEventHandler {
            guard !pending else { return }
            pending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                pending = false
                onChange()
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    deinit { source.cancel() }
}
