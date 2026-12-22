import AppKit
import BiforaCore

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

/// The file list. The single selected row is the *cursor*; the
/// multi-selection ("marks") lives in `PanelViewController`.
final class FileTableView: NSTableView {
    weak var panel: PanelViewController?

    /// How long the button must stay down on a row, still, before its name
    /// can be edited in place.
    static let renameDelay: TimeInterval = 0.8

    /// The name being edited in place, if any.
    var inPlaceEditor: InPlaceEditor?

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
        // A long press on a row, the button held still: its name in a field.
        if event.clickCount == 1, event.modifierFlags.isDisjoint(with: [.shift, .control, .option, .command]),
           clickedRow >= 0, panel?.canRenameInPlace(row: clickedRow) == true {
            window?.makeFirstResponder(self)
            panel?.setCursor(clickedRow)
            if isLongPress(from: event) {
                panel?.beginRenameInPlace()
                return
            }
        }
        // The table would drag the one row under the mouse: the marked
        // files are dragged from here, all of them.
        if clickedRow >= 0, let urls = panel?.markedDragURLs(fromRow: clickedRow),
           pressEnd(from: event, until: .distantFuture) == .leftMouseDragged {
            let point = convert(event.locationInWindow, from: nil)
            let frame = NSRect(x: point.x - 16, y: point.y - 16, width: 32, height: 32)
            let dragged = urls.map { url -> NSDraggingItem in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                item.setDraggingFrame(frame, contents: NSWorkspace.shared.icon(forFile: url.path))
                return item
            }
            beginDraggingSession(with: dragged, event: event, source: self).draggingFormation = .pile
            return
        }
        super.mouseDown(with: event)
    }

    /// True when the button stays down on the row, still, for `renameDelay`.
    private func isLongPress(from event: NSEvent) -> Bool {
        pressEnd(from: event, until: Date(timeIntervalSinceNow: Self.renameDelay)) == nil
    }

    /// Waits for the button to come up or the mouse to move, and says
    /// which; nil when neither happened by `deadline`. What did happen
    /// stays in the queue for the usual handling (a click, a drag, a
    /// double click).
    private func pressEnd(from event: NSEvent, until deadline: Date) -> NSEvent.EventType? {
        guard let window else { return .leftMouseUp }
        let start = event.locationInWindow
        while true {
            guard let next = window.nextEvent(
                matching: [.leftMouseUp, .leftMouseDragged], until: deadline, inMode: .eventTracking, dequeue: false)
            else { return nil }
            let moved = hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y)
            guard next.type == .leftMouseDragged, moved < 4 else { return next.type }
            // A tremble of the hand: dropped, the wait goes on.
            _ = window.nextEvent(matching: .leftMouseDragged, until: .distantPast, inMode: .eventTracking, dequeue: true)
        }
    }

    override func reloadData() {
        super.reloadData()
        // The row may have moved, or gone.
        inPlaceEditor?.relocate()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let clickedRow = row(at: convert(event.locationInWindow, from: nil))
        window?.makeFirstResponder(self)
        if clickedRow >= 0 { panel?.setCursor(clickedRow) }
        guard let panel else { return nil }
        // Below the rows, or on "..": the folder itself.
        if clickedRow < 0 || panel.cursorItem?.isParentEntry == true { return panel.folderMenu() }
        return panel.isShowingHistory ? panel.commitMenu() : panel.contextMenu()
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

    /// The background of a row that stands out: a file changed lately.
    var tint: NSColor? {
        didSet { if tint != oldValue { needsDisplay = true } }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard let tint else { return }
        tint.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 0.5), xRadius: 3, yRadius: 3).fill()
    }

    override var isEmphasized: Bool {
        didSet { needsDisplay = true }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 0.5), xRadius: 3, yRadius: 3)
        let theme = AppTheme.shared
        if isEmphasized {
            let fill = theme.color(.cursor)
            fill.setFill()
            path.fill()
            // The border: the same colour, whole.
            (fill.usingColorSpace(.sRGB)?.withAlphaComponent(1) ?? NSColor.controlAccentColor).setStroke()
            path.lineWidth = 1
            path.stroke()
        } else {
            theme.color(.cursorInactive).setFill()
            path.fill()
        }
    }
}

/// The mark over the icon of a file of a cloud folder: a cloud for what is
/// only there, a tick for what is on this Mac. Both have a white edge, to
/// stand out on any icon and background.
@MainActor
enum CloudBadge {
    static let size = NSSize(width: 14, height: 12)

    private static let blue = NSColor(srgbRed: 0, green: 0.47, blue: 0.95, alpha: 1)
    private static let green = NSColor(srgbRed: 0.13, green: 0.62, blue: 0.27, alpha: 1)
    private static let onlineOnly = make("cloud.fill", [blue], edge: "cloud.fill", inset: 1.2)
    private static let local = make("checkmark.circle.fill", [.white, green], edge: "circle.fill", inset: 1.4)

    static func image(for state: CloudState) -> NSImage {
        let image = state == .onlineOnly ? onlineOnly : local
        image.accessibilityDescription = description(of: state, isDirectory: false)
        return image
    }

    static func description(of state: CloudState, isDirectory: Bool) -> String {
        switch state {
        case .onlineOnly where isDirectory: return L("Solo nel cloud: macOS ne legge l'elenco quando la apri")
        case .onlineOnly: return L("Solo nel cloud: macOS lo scarica quando lo apri")
        case .local: return L("Disponibile su questo Mac")
        }
    }

    private static func make(_ name: String, _ colors: [NSColor], edge: String, inset: CGFloat) -> NSImage {
        func symbol(_ name: String, _ colors: [NSColor]) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(
                .init(pointSize: 24, weight: .semibold).applying(.init(paletteColors: colors)))
        }
        let back = symbol(edge, [.white]), front = symbol(name, colors)
        return NSImage(size: size, flipped: false) { bounds in
            func draw(_ image: NSImage?, in box: NSRect) {
                guard let image else { return }
                let scale = min(box.width / image.size.width, box.height / image.size.height)
                let width = image.size.width * scale, height = image.size.height * scale
                image.draw(in: NSRect(x: box.maxX - width, y: box.minY, width: width, height: height))
            }
            draw(back, in: bounds)
            draw(front, in: bounds.insetBy(dx: inset, dy: inset))
            return true
        }
    }
}

final class FileCellView: NSTableCellView {
    /// The mark at the lower right corner of the icon, if the cell has one.
    private(set) var badgeView: NSImageView?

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
        // Text cut short by the width of the column shows whole, over the
        // cell, while the mouse rests on it, as in the list of the Finder.
        label.allowsExpansionToolTips = true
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
            let badge = NSImageView()
            badge.translatesAutoresizingMaskIntoConstraints = false
            badge.imageScaling = .scaleNone
            badge.isHidden = true
            addSubview(badge)
            badgeView = badge
            constraints += [
                badge.trailingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 3),
                badge.bottomAnchor.constraint(equalTo: icon.bottomAnchor, constant: 2),
                badge.widthAnchor.constraint(equalToConstant: CloudBadge.size.width),
                badge.heightAnchor.constraint(equalToConstant: CloudBadge.size.height),
            ]
        } else {
            constraints.append(label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2))
        }
        NSLayoutConstraint.activate(constraints)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows where the content of a file of the cloud is; nil for any other.
    /// The words are on the icon only: the name keeps its own tooltip.
    func showCloud(_ state: CloudState?, isDirectory: Bool, dimmed: Bool) {
        badgeView?.isHidden = state == nil
        badgeView?.image = state.map { CloudBadge.image(for: $0) }
        badgeView?.alphaValue = dimmed ? 0.5 : 1
        let text = state.map { CloudBadge.description(of: $0, isDirectory: isDirectory) }
        badgeView?.toolTip = text
        imageView?.toolTip = text
    }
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
    private let gitIcon = NSImageView()
    private let gitLabel = NSTextField(labelWithString: "")
    private var rowEnd: NSLayoutConstraint?
    var onClick: (() -> Void)?
    /// A click on the branch, after `onClick`.
    var onGitClick: (() -> Void)?

    var path: String = "" {
        didSet {
            label.stringValue = path
            label.toolTip = path
        }
    }

    /// The branch of the repository the folder is in, shown at the right
    /// end with what it has to say (see `GitText.summary`); nil outside one.
    var git: (summary: String, details: String)? {
        didSet {
            gitLabel.stringValue = git?.summary ?? ""
            gitLabel.toolTip = git?.details
            gitIcon.toolTip = git?.details
            gitLabel.isHidden = git == nil
            gitIcon.isHidden = git == nil
        }
    }

    var isActive = false {
        didSet { refreshColors() }
    }

    /// A pod of a production context: the header is red.
    var isProduction = false {
        didSet { if isProduction != oldValue { needsDisplay = true } }
    }

    /// The colours of the theme, for an active or inactive panel.
    func refreshColors() {
        let color = AppTheme.shared.color(isActive ? .headerText : .dimmed)
        label.textColor = color
        gitLabel.textColor = color
        gitIcon.contentTintColor = color
        rowEnd?.constant = Self.rowEndInset
        needsDisplay = true
    }

    /// Room at the right end for the star of the pane, when it is there.
    private static var rowEndInset: CGFloat { AppTheme.shared.headerStyle == .pathStar ? -34 : -8 }

    /// The background, which the tabs joined to the bar share.
    var fillColor: NSColor {
        isProduction ? NSColor.systemRed.withAlphaComponent(isActive ? 1 : 0.55)
            : AppTheme.shared.color(isActive ? .headerActive : .headerInactive)
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.lineBreakMode = .byTruncatingHead
        label.textColor = .secondaryLabelColor

        gitIcon.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "Git")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        gitIcon.contentTintColor = .secondaryLabelColor
        gitIcon.isHidden = true
        gitLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        gitLabel.textColor = .secondaryLabelColor
        gitLabel.lineBreakMode = .byTruncatingTail
        gitLabel.isHidden = true
        // The path gives way first, then a long branch name.
        gitLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        gitLabel.setContentHuggingPriority(.required, for: .horizontal)
        gitIcon.setContentHuggingPriority(.required, for: .horizontal)
        gitIcon.setContentCompressionResistancePriority(.required, for: .horizontal)

        // A stack leaves the whole width to the path while the others are hidden.
        let row = NSStackView(views: [label, gitIcon, gitLabel])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 4
        row.setCustomSpacing(10, after: label)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        let rowEnd = row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Self.rowEndInset)
        self.rowEnd = rowEnd
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            rowEnd,
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            gitLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.5),
            heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let color = fillColor
        var cgColor = NSColor.clear.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { cgColor = color.cgColor }
        layer?.backgroundColor = cgColor
    }

    // The label must not swallow the click.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
        guard git != nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        let branch = gitIcon.convert(gitIcon.bounds, to: self).union(gitLabel.convert(gitLabel.bounds, to: self))
        if branch.insetBy(dx: -4, dy: -4).contains(point) { onGitClick?() }
    }

    /// Where a menu about the branch opens: under its name.
    var gitAnchor: NSView { gitLabel }

    /// The right click: true when it is on the branch.
    var menuProvider: ((Bool) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        onClick?()
        let point = convert(event.locationInWindow, from: nil)
        let branch = gitIcon.convert(gitIcon.bounds, to: self).union(gitLabel.convert(gitLabel.bounds, to: self))
        return menuProvider?(git != nil && branch.insetBy(dx: -4, dy: -4).contains(point))
    }
}

/// The F-key legend at the bottom of the window. Every button is clickable.
/// A right click on one lists what its key does alone and together with
/// Shift, Option, Control and Command, and runs the one chosen. While Shift
/// or Option is held, the labels show what the keys do with them and a
/// click runs that; keys that do nothing then are dimmed.
final class FunctionKeyBar: NSView {
    private struct Button {
        let number: Int
        let title: String
        let action: Selector
        let view: FunctionKeyButton
    }

    /// What a function key does with some modifiers.
    struct Command {
        let title: String
        let action: Selector
        let modifiers: NSEvent.ModifierFlags
    }

    private var buttons: [Button] = []
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    /// The modifiers the labels are showing.
    private(set) var shownModifiers: NSEvent.ModifierFlags = []

    init() {
        super.init(frame: .zero)
        let definitions: [(Int, String, Selector)] = [
            (2, L("F2 Aggiorna"), #selector(MainWindowController.refresh(_:))),
            (3, L("F3 Visualizza"), #selector(MainWindowController.viewFile(_:))),
            (4, L("F4 Modifica"), #selector(MainWindowController.editFile(_:))),
            (5, L("F5 Copia"), #selector(MainWindowController.copyFiles(_:))),
            (6, L("F6 Sposta"), #selector(MainWindowController.moveFiles(_:))),
            (7, L("F7 Nuova cartella"), #selector(MainWindowController.newFolder(_:))),
            (8, L("F8 Elimina"), #selector(MainWindowController.trashFiles(_:))),
        ]
        for (number, title, action) in definitions {
            let view = FunctionKeyButton(title: title, target: nil, action: action)
            view.bezelStyle = .smallSquare
            view.font = .systemFont(ofSize: 12)
            view.refusesFirstResponder = true
            view.lineBreakMode = .byTruncatingTail
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            view.menuProvider = { [weak self] in self?.menu(forKey: number) }
            buttons.append(Button(number: number, title: title, action: action, view: view))
        }
        let stack = NSStackView(views: buttons.map(\.view))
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
        monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.followModifiers(event.modifierFlags)
            return event
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// The labels go back to normal when the window stops being the one
    /// that gets the keys (a sheet, another window, another app).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { return }
        for name in [NSWindow.didResignKeyNotification, NSWindow.didBecomeKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: window, queue: .main
            ) { [weak self] _ in
                self?.followModifiers(NSEvent.modifierFlags)
            })
        }
    }

    private func followModifiers(_ flags: NSEvent.ModifierFlags) {
        show(modifiers: window?.isKeyWindow == true ? flags : [])
    }

    /// Shows the labels for `flags`. Only Shift and Option change them:
    /// Command is held for the menu shortcuts, and Control with a click is a
    /// right click.
    func show(modifiers flags: NSEvent.ModifierFlags) {
        var modifiers = flags.intersection([.shift, .option, .control, .command])
        if !modifiers.isDisjoint(with: [.control, .command]) { modifiers = [] }
        guard modifiers != shownModifiers else { return }
        shownModifiers = modifiers
        for button in buttons {
            if modifiers.isEmpty {
                button.view.title = button.title
                button.view.action = button.action
                button.view.isEnabled = true
            } else if let command = commands(forKey: button.number).first(where: { $0.modifiers == modifiers }) {
                var title = command.title
                if title.hasSuffix("…") { title.removeLast() }
                button.view.title = "F\(button.number) \(title)"
                button.view.action = command.action
                button.view.isEnabled = true
            } else {
                button.view.title = "F\(button.number)"
                button.view.isEnabled = false
            }
        }
    }

    /// What function key `number` does, alone first: read from the menu
    /// bar, so that it always matches the shortcuts there.
    func commands(forKey number: Int) -> [Command] {
        guard let button = buttons.first(where: { $0.number == number }),
              let scalar = UnicodeScalar(NSF1FunctionKey + number - 1) else { return [] }
        let key = String(Character(scalar))
        let relevant: NSEvent.ModifierFlags = [.shift, .option, .control, .command]
        var found: [Command] = []
        var titleOfMain: String?
        func collect(_ menu: NSMenu) {
            for item in menu.items {
                if let submenu = item.submenu, !item.isHidden { collect(submenu) }
                guard let action = item.action else { continue }
                if action == button.action, titleOfMain == nil { titleOfMain = item.title }
                guard item.keyEquivalent == key else { continue }
                let modifiers = item.keyEquivalentModifierMask.intersection(relevant)
                if !found.contains(where: { $0.modifiers == modifiers }) {
                    found.append(Command(title: item.title, action: action, modifiers: modifiers))
                }
            }
        }
        if let main = NSApp.mainMenu { collect(main) }
        // The file list handles some keys itself, F2 for one.
        if !found.contains(where: { $0.modifiers.isEmpty }) {
            let title = titleOfMain ?? String(button.title.drop { $0 != " " }.dropFirst())
            found.append(Command(title: title, action: button.action, modifiers: []))
        }
        func rank(_ flags: NSEvent.ModifierFlags) -> Int {
            (flags.contains(.shift) ? 1 : 0) + (flags.contains(.option) ? 2 : 0)
                + (flags.contains(.control) ? 4 : 0) + (flags.contains(.command) ? 8 : 0)
        }
        return found.sorted { rank($0.modifiers) < rank($1.modifiers) }
    }

    /// The menu of a button: the key alone, then with Shift and Option,
    /// then with Control and Command, each group apart.
    func menu(forKey number: Int) -> NSMenu {
        let menu = NSMenu()
        guard let scalar = UnicodeScalar(NSF1FunctionKey + number - 1) else { return menu }
        var group = -1
        for command in commands(forKey: number) {
            let thisGroup = command.modifiers.isEmpty ? 0
                : command.modifiers.isDisjoint(with: [.control, .command]) ? 1 : 2
            if group >= 0, thisGroup != group { menu.addItem(.separator()) }
            group = thisGroup
            let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: String(Character(scalar)))
            item.keyEquivalentModifierMask = command.modifiers
            menu.addItem(item)
        }
        return menu
    }

    /// Presses a button as a click would, with the labels as they are.
    func debugPress(key number: Int) -> Bool {
        guard let button = buttons.first(where: { $0.number == number }), button.view.isEnabled else { return false }
        button.view.performClick(nil)
        return true
    }

    var debugLabels: [String] { buttons.map { $0.view.isEnabled ? $0.view.title : "(\($0.view.title))" } }
}

/// A button of the F-key bar: its right-click menu is made when it opens.
final class FunctionKeyButton: NSButton {
    var menuProvider: (() -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?() ?? super.menu(for: event)
    }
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

/// The field over a row that edits a name in place: Return confirms, Esc
/// or a click elsewhere cancels.
@MainActor
final class InPlaceEditor: NSObject, NSTextFieldDelegate {
    private let field = NSTextField()
    private weak var table: NSTableView?
    private let locate: () -> NSRect?
    private let commit: (String) -> Void
    private var finished = false

    /// `locate` gives where the field goes, nil once the row is gone;
    /// `commit` gets the name typed.
    init(in table: NSTableView, text: String, font: NSFont?, selectBaseName: Bool,
         locate: @escaping () -> NSRect?, commit: @escaping (String) -> Void) {
        self.table = table
        self.locate = locate
        self.commit = commit
        super.init()
        field.stringValue = text
        field.font = font
        field.isBordered = true
        field.isBezeled = true
        field.bezelStyle = .squareBezel
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.lineBreakMode = .byClipping
        field.delegate = self
        guard let frame = locate() else { return }
        field.frame = frame
        table.addSubview(field)
        table.window?.makeFirstResponder(field)
        if selectBaseName, let editor = field.currentEditor() {
            let dot = (text as NSString).range(of: ".", options: .backwards)
            if dot.location != NSNotFound, dot.location > 0 {
                editor.selectedRange = NSRange(location: 0, length: dot.location)
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(columnsChanged(_:)), name: NSTableView.columnDidResizeNotification, object: table)
    }

    var isEditing: Bool { !finished && field.superview != nil }

    /// Follows the row after the list is reloaded, or gives up when it is gone.
    func relocate() {
        guard !finished else { return }
        if let frame = locate() { field.frame = frame } else { cancel() }
    }

    @objc private func columnsChanged(_ notification: Notification) { relocate() }

    func cancel() { finish(confirmed: false, refocus: false) }

    #if DEBUG
    /// For the scripted checks: the text in the field.
    var text: String { field.stringValue }
    #endif

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            finish(confirmed: true, refocus: true)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            finish(confirmed: false, refocus: true)
            return true
        default:
            return false
        }
    }

    /// The focus went elsewhere: a click outside the field.
    func controlTextDidEndEditing(_ notification: Notification) {
        finish(confirmed: false, refocus: false)
    }

    private func finish(confirmed: Bool, refocus: Bool) {
        guard !finished else { return }
        finished = true
        NotificationCenter.default.removeObserver(self)
        let text = field.stringValue
        if refocus, let table { table.window?.makeFirstResponder(table) }
        // Not while AppKit is still ending the editing that called here.
        DispatchQueue.main.async { [field] in field.removeFromSuperview() }
        if let table = table as? FileTableView, table.inPlaceEditor === self { table.inPlaceEditor = nil }
        if confirmed { commit(text) }
    }
}
