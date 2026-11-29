import AppKit
import BiforaCore

/// What a long operation reports while it runs. The progress sheet shows it
/// while the operation holds the window; once it goes to the background the
/// operations panel shows it instead.
@MainActor
final class OperationProgress {
    let title: String
    /// Where the result goes (a folder, an archive): it tells apart the
    /// operations listed in the panel.
    let destination: String?
    private(set) var name = " "
    /// 0...1, or nil while the amount of work is unknown.
    private(set) var fraction: Double?
    private(set) var isCancelling = false
    /// True once the operation no longer holds the window.
    fileprivate(set) var isInBackground = false
    /// The panel whose marks name the files of the operation: they are
    /// cleared when it goes to the background, so the panel is free for
    /// the next thing.
    weak var marks: PanelViewController?
    /// Called after each change, for the view that shows it.
    fileprivate var onChange: (() -> Void)?
    private let onCancel: () -> Void

    init(title: String, destination: String? = nil, onCancel: @escaping () -> Void) {
        self.title = title
        self.destination = destination
        self.onCancel = onCancel
    }

    func update(_ progress: FileOperation.Progress) {
        guard !isCancelling else { return }
        if !progress.currentName.isEmpty { name = progress.currentName }
        if let value = progress.fraction { fraction = value }
        onChange?()
    }

    /// For work whose amount is not known: just the item in hand.
    func update(name: String) {
        guard !isCancelling else { return }
        self.name = name
        onChange?()
    }

    func cancel() {
        guard !isCancelling else { return }
        isCancelling = true
        name = L("Annullamento in corso…")
        onCancel()
        onChange?()
    }
}

/// The sheet shown while a long operation holds the window. With
/// `onBackground` it has a button that lets the operation go on in the
/// operations panel and gives the window back.
@MainActor
final class ProgressSheet: NSObject {
    let progress: OperationProgress
    private let panel: NSPanel
    private let nameLabel = NSTextField(labelWithString: " ")
    private let bar = NSProgressIndicator()
    private let onBackground: (() -> Void)?
    private weak var parent: NSWindow?

    init(progress: OperationProgress, onBackground: (() -> Void)?) {
        self.progress = progress
        self.onBackground = onBackground
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 124),
            styleMask: [.titled], backing: .buffered, defer: true)
        super.init()

        let titleLabel = NSTextField(labelWithString: progress.title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.textColor = .secondaryLabelColor
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bar.style = .bar
        bar.minValue = 0
        bar.maxValue = 1
        bar.isIndeterminate = true
        bar.startAnimation(nil)
        let cancel = NSButton(title: L("Annulla"), target: self, action: #selector(cancelClicked(_:)))
        cancel.keyEquivalent = "\u{1b}"
        // Both on the right, Cancel last as it always was.
        let buttons = NSStackView()
        if onBackground != nil {
            let background = NSButton(
                title: L("In secondo piano"), target: self, action: #selector(backgroundClicked(_:)))
            background.toolTip = L("L'operazione continua nel pannello delle operazioni e la finestra torna libera")
            buttons.addView(background, in: .trailing)
        }
        buttons.addView(cancel, in: .trailing)
        buttons.spacing = 8

        let stack = NSStackView(views: [titleLabel, nameLabel, bar, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.widthAnchor.constraint(equalToConstant: 460),
            bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            nameLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -40),
            buttons.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -20),
        ])
        panel.contentView = content
        progress.onChange = { [weak self] in self?.render() }
        render()
    }

    private func render() {
        nameLabel.stringValue = progress.name
        if let fraction = progress.fraction {
            bar.isIndeterminate = false
            bar.doubleValue = fraction
        }
    }

    func show(on window: NSWindow) {
        parent = window
        window.beginSheet(panel)
    }

    func close() {
        if let parent, panel.sheetParent === parent {
            parent.endSheet(panel)
        }
    }

    @objc private func cancelClicked(_ sender: Any?) {
        progress.cancel()
    }

    @objc func backgroundClicked(_ sender: Any?) {
        onBackground?()
    }
}

/// One operation in the operations panel.
@MainActor
private final class OperationRow: NSView {
    let progress: OperationProgress
    private let nameLabel = NSTextField(labelWithString: " ")
    private let bar = NSProgressIndicator()
    private let stop = NSButton()

    init(progress: OperationProgress) {
        self.progress = progress
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: progress.title + (progress.destination.map { " → \($0)" } ?? ""))
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        nameLabel.font = .systemFont(ofSize: 11)
        nameLabel.textColor = .secondaryLabelColor
        nameLabel.lineBreakMode = .byTruncatingMiddle
        bar.style = .bar
        bar.controlSize = .small
        bar.minValue = 0
        bar.maxValue = 1
        bar.isIndeterminate = true
        bar.startAnimation(nil)
        stop.bezelStyle = .regularSquare
        stop.isBordered = false
        stop.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L("Annulla"))
        stop.contentTintColor = .secondaryLabelColor
        stop.toolTip = L("Annulla")
        stop.target = self
        stop.action = #selector(stopClicked(_:))

        for view in [titleLabel, nameLabel, bar, stop] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        for label in [titleLabel, nameLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: stop.leadingAnchor, constant: -8),
            bar.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            bar.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: stop.leadingAnchor, constant: -8),
            nameLabel.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 4),
            nameLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            nameLabel.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            nameLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            stop.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stop.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            stop.widthAnchor.constraint(equalToConstant: 18),
            stop.heightAnchor.constraint(equalToConstant: 18),
        ])
        progress.onChange = { [weak self] in self?.render() }
        render()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func render() {
        nameLabel.stringValue = progress.name
        if let fraction = progress.fraction {
            bar.isIndeterminate = false
            bar.doubleValue = fraction
        }
        stop.isEnabled = !progress.isCancelling
    }

    @objc private func stopClicked(_ sender: Any?) {
        progress.cancel()
    }

    #if DEBUG
    var debugLine: String {
        let percent = progress.fraction.map { " \(Int(($0 * 100).rounded()))%" } ?? ""
        let destination = progress.destination.map { " → \($0)" } ?? ""
        return "\(progress.title)\(destination)\(percent) — \(progress.name)"
    }
    #endif
}

/// The small window listing the operations that run in the background,
/// each with its progress and a button to stop it. It comes up when one
/// starts and goes away when the last one ends; the Dock icon counts them.
@MainActor
final class OperationsPanel: NSWindowController {
    static let shared = OperationsPanel()

    private let stack = NSStackView()
    private let emptyLabel = NSTextField(labelWithString: L("Nessuna operazione in corso"))
    private var rows: [OperationRow] = []
    private static let width: CGFloat = 400

    private init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 80),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered, defer: true)
        panel.title = L("Operazioni in corso")
        panel.isFloatingPanel = true
        // Clicking its buttons leaves the keyboard to the main window.
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        super.init(window: panel)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.textColor = .secondaryLabelColor
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.widthAnchor.constraint(equalToConstant: Self.width),
        ])
        panel.contentView = content
        rebuild()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var isEmpty: Bool { rows.isEmpty }

    /// The operations running in the background, in the order they went there.
    var operations: [OperationProgress] { rows.map(\.progress) }

    /// Lists an operation that now runs in the background.
    func add(_ progress: OperationProgress) {
        guard !rows.contains(where: { $0.progress === progress }) else { return }
        progress.isInBackground = true
        progress.marks?.clearMarks()
        progress.marks = nil
        rows.append(OperationRow(progress: progress))
        rebuild()
        show()
    }

    /// Takes an operation that has ended off the list; the panel goes away
    /// with the last one.
    func remove(_ progress: OperationProgress) {
        guard let index = rows.firstIndex(where: { $0.progress === progress }) else { return }
        rows.remove(at: index)
        rebuild()
        if rows.isEmpty { window?.orderOut(nil) }
    }

    /// Brings the panel up without taking the keyboard from the main window.
    func show() {
        guard let window else { return }
        if !window.isVisible {
            if !window.setFrameUsingName("OperationsPanel") { placeNearMainWindow() }
            window.setFrameAutosaveName("OperationsPanel")
            fitHeight()
        }
        window.orderFront(nil)
    }

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if rows.isEmpty {
            let holder = NSView()
            holder.translatesAutoresizingMaskIntoConstraints = false
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(emptyLabel)
            NSLayoutConstraint.activate([
                holder.widthAnchor.constraint(equalToConstant: Self.width),
                holder.heightAnchor.constraint(equalToConstant: 56),
                emptyLabel.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
                emptyLabel.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
            ])
            stack.addArrangedSubview(holder)
        }
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let line = NSBox()
                line.boxType = .separator
                stack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
        }
        fitHeight()
        NSApp.dockTile.badgeLabel = rows.isEmpty ? nil : String(rows.count)
    }

    /// The window follows the number of rows, keeping its top edge.
    private func fitHeight() {
        guard let window, let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let height = stack.fittingSize.height
        var frame = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: Self.width, height: height))
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height
        window.setFrame(frame, display: true)
    }

    private func placeNearMainWindow() {
        guard let window, let main = NSApp.mainWindow ?? NSApp.windows.first(where: { $0 is MainWindow }) else {
            window?.center()
            return
        }
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: main.frame.maxX - size.width - 24, y: main.frame.minY + 60))
    }

    #if DEBUG
    var debugText: String {
        rows.isEmpty ? "(nessuna)" : rows.map(\.debugLine).joined(separator: "\n")
    }
    #endif
}
