import AppKit
import BiforaCore

@MainActor
protocol CommandLineDelegate: AnyObject {
    /// Return was pressed in the command line (with Shift: run in Terminal).
    func commandLineDidSubmit(_ commandLine: CommandLineView, inTerminal: Bool)
    /// Tab, or Esc on an empty line: the keyboard goes back to the file list.
    func commandLineWantsPanel(_ commandLine: CommandLineView)
    /// Ctrl+Return (name) or Ctrl+Shift+Return (full path) of the file under the cursor.
    func commandLine(_ commandLine: CommandLineView, wantsInsertionOfFullPath fullPath: Bool)
}

/// The line under the panels where commands are typed: a prompt with the
/// directory of the active panel and a field.
/// The field works both with the keyboard focus (normal editing, arrows walk
/// the history) and without it, fed by what is typed in the file list.
final class CommandLineView: NSView, NSTextFieldDelegate {
    weak var delegate: CommandLineDelegate?
    var history = CommandHistory()

    private let prompt = NSTextField(labelWithString: "")
    private let field = CommandField()

    /// Directory shown in the prompt: where the command will run.
    var directory: String = "" {
        didSet {
            prompt.stringValue = directory + " ❯"
            prompt.toolTip = directory
        }
    }

    var text: String {
        get { field.stringValue }
        set { setText(newValue) }
    }

    var isEmpty: Bool { field.stringValue.isEmpty }

    /// False where commands cannot run (a server that offers only SFTP):
    /// the field is dimmed and says why.
    private(set) var isAvailable = true

    func setAvailable(_ available: Bool, placeholder: String) {
        field.placeholderString = placeholder
        guard available != isAvailable else { return }
        isAvailable = available
        field.isEnabled = available
        if !available, isEditing { delegate?.commandLineWantsPanel(self) }
    }

    /// True while the field has the keyboard focus.
    var isEditing: Bool { field.currentEditor() != nil }

    init() {
        super.init(frame: .zero)
        wantsLayer = true

        prompt.translatesAutoresizingMaskIntoConstraints = false
        prompt.lineBreakMode = .byTruncatingHead
        prompt.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        prompt.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        field.translatesAutoresizingMaskIntoConstraints = false
        field.extraItems = { [weak self] in self?.menuItems() ?? [] }
        field.delegate = self
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        // Without the focus a long line shows its end, where typing lands.
        field.lineBreakMode = .byTruncatingHead
        field.placeholderString = L("Comando zsh")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        addSubview(prompt)
        addSubview(field)
        NSLayoutConstraint.activate([
            prompt.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            prompt.centerYAnchor.constraint(equalTo: centerYAnchor),
            prompt.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.4),
            field.leadingAnchor.constraint(equalTo: prompt.trailingAnchor, constant: 6),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            field.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
        applyTheme()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged(_:)), name: AppTheme.didChange, object: nil)
    }

    @objc private func themeChanged(_ notification: Notification) { applyTheme() }

    /// The font and the colours of the theme; with no colours of its own,
    /// the field looks as macOS draws it.
    private func applyTheme() {
        let theme = AppTheme.shared
        let font = theme.consoleFont()
        prompt.font = font
        field.font = font
        prompt.textColor = theme.color(.dimmed)
        field.textColor = theme.color(.commandText)
        let own = theme.current.color(.commandBackground) != nil
        field.drawsBackground = own
        field.backgroundColor = own ? theme.color(.commandBackground) : .textBackgroundColor
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        var color = NSColor.clear.cgColor
        let background = AppTheme.shared.color(.commandBackground)
        effectiveAppearance.performAsCurrentDrawingAppearance { color = background.cgColor }
        layer?.backgroundColor = color
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Editing from outside

    /// Gives the field the keyboard focus, with the caret after the text.
    func focus() {
        guard window?.makeFirstResponder(field) == true else { return }
        moveCaretToEnd()
    }

    func clear() {
        setText("")
        history.resetBrowsing()
    }

    /// Inserts at the caret when the field is being edited, else at the end.
    func insert(_ string: String) {
        guard isAvailable else { return }
        if let editor = field.currentEditor() as? NSTextView {
            editor.insertText(string, replacementRange: editor.selectedRange())
        } else {
            field.stringValue += string
        }
    }

    /// Removes the last character: Backspace pressed in the file list.
    func deleteLastCharacter() {
        guard !field.stringValue.isEmpty else { return }
        field.stringValue.removeLast()
    }

    /// What the right click adds to the menu of the line: the commands
    /// run lately, what can be inserted, the terminal.
    private func menuItems() -> [NSMenuItem] {
        typealias M = MenuBuilder
        let recent = history.entries.suffix(15).reversed().map { entry -> NSMenuItem in
            let item = NSMenuItem(title: entry, action: #selector(useFromHistory(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry
            return item
        }
        var items: [NSMenuItem] = []
        if !recent.isEmpty { items.append(M.submenu(L("Cronologia"), Array(recent))) }
        items += [
            M.item(L("Inserisci nome del file"), #selector(MainWindowController.insertNameIntoCommandLine(_:))),
            M.item(L("Inserisci percorso del file"), #selector(MainWindowController.insertPathIntoCommandLine(_:))),
            M.item(L("Inserisci cartella corrente"), #selector(MainWindowController.insertDirectoryIntoCommandLine(_:))),
            .separator(),
            M.item(L("Esegui nel Terminale"), #selector(MainWindowController.runCommandLineInTerminal(_:))),
        ]
        let clear = NSMenuItem(title: L("Svuota la riga"), action: #selector(clearFromMenu(_:)), keyEquivalent: "")
        clear.target = self
        items.append(clear)
        return items
    }

    @objc private func useFromHistory(_ sender: NSMenuItem) {
        guard let entry = sender.representedObject as? String else { return }
        setText(entry)
    }

    @objc private func clearFromMenu(_ sender: Any?) {
        setText("")
    }

    #if DEBUG
    var debugMenu: String {
        menuItems().filter { !$0.isSeparatorItem }.map { "  \($0.title)" + ($0.submenu.map { " ▸ " + $0.items.map(\.title).joined(separator: ", ") } ?? "") }
            .joined(separator: "\n")
    }
    #endif

    private func setText(_ string: String) {
        field.stringValue = string
        if isEditing { moveCaretToEnd() }
    }

    private func moveCaretToEnd() {
        let length = (field.stringValue as NSString).length
        field.currentEditor()?.selectedRange = NSRange(location: length, length: 0)
    }

    // MARK: - Keys in the field

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        switch selector {
        case #selector(NSResponder.insertNewline(_:)),
             #selector(NSResponder.insertLineBreak(_:)),
             #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            if flags.contains(.control) {
                delegate?.commandLine(self, wantsInsertionOfFullPath: flags.contains(.shift))
            } else {
                delegate?.commandLineDidSubmit(self, inTerminal: flags.contains(.shift))
            }
        case #selector(NSResponder.moveUp(_:)):
            if let older = history.previous(current: text) { setText(older) }
        case #selector(NSResponder.moveDown(_:)):
            if let newer = history.next() { setText(newer) }
        case #selector(NSResponder.cancelOperation(_:)):
            if isEmpty { delegate?.commandLineWantsPanel(self) } else { clear() }
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            delegate?.commandLineWantsPanel(self)
        default:
            return false
        }
        return true
    }
}

/// The output of the commands run from the command line: a transcript that
/// keeps what earlier commands printed, with the state of the last one and a
/// button to interrupt it.
/// The line of the command: the right click adds Bifora's items to the
/// usual ones of a text field, while typing in it or not.
final class CommandField: NSTextField {
    var extraItems: (() -> [NSMenuItem])?

    private func extend(_ menu: NSMenu) -> NSMenu {
        let items = extraItems?() ?? []
        guard !items.isEmpty else { return menu }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        items.forEach(menu.addItem)
        return menu
    }

    /// While typing: the menu of the field editor.
    @objc func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        extend(menu)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        extend(super.menu(for: event) ?? NSMenu())
    }
}

final class ConsoleView: NSView, NSTextViewDelegate {
    var onStop: (() -> Void)?
    var onClose: (() -> Void)?
    /// Runs again the command shown last.
    var onRepeat: (() -> Void)?

    private let title = ElasticLabel(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let stopButton = NSButton(title: L("Interrompi"), target: nil, action: nil)
    private let closeButton = NSButton()
    private let textView: NSTextView
    private let scrollView: NSScrollView

    private static let maximumLength = 400_000
    private static var font: NSFont {
        let theme = AppTheme.shared
        return AppTheme.font(family: theme.consoleFontFamily, size: theme.consoleFontSize - 0.5)
            ?? .monospacedSystemFont(ofSize: theme.consoleFontSize - 0.5, weight: .regular)
    }

    private static var boldFont: NSFont {
        let theme = AppTheme.shared
        return AppTheme.font(family: theme.consoleFontFamily, size: theme.consoleFontSize - 0.5, weight: .semibold)
            ?? .monospacedSystemFont(ofSize: theme.consoleFontSize - 0.5, weight: .semibold)
    }

    private(set) var isRunning = false
    /// Whether the end of the output stays in sight. Only the user's own
    /// scrolling changes it: a console that is hidden, small or being
    /// resized says nothing about where the user wants to be.
    private var followsEnd = true

    init() {
        scrollView = NSTextView.scrollableTextView()
        textView = scrollView.documentView as? NSTextView ?? NSTextView()
        super.init(frame: .zero)

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.font = Self.font
        textView.backgroundColor = AppTheme.shared.color(.outputBackground)
        textView.textContainerInset = NSSize(width: 4, height: 4)
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged(_:)), name: AppTheme.didChange, object: nil)
        textView.usesFindBar = true
        textView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        NotificationCenter.default.addObserver(
            self, selector: #selector(userScrolled(_:)), name: NSScrollView.didLiveScrollNotification, object: scrollView)

        title.translatesAutoresizingMaskIntoConstraints = false
        title.font = Self.boldFont
        title.lineBreakMode = .byTruncatingMiddle

        status.translatesAutoresizingMaskIntoConstraints = false
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.setContentCompressionResistancePriority(.required, for: .horizontal)
        status.setContentHuggingPriority(.required, for: .horizontal)

        stopButton.translatesAutoresizingMaskIntoConstraints = false
        stopButton.bezelStyle = .smallSquare
        stopButton.controlSize = .small
        stopButton.font = .systemFont(ofSize: 11)
        stopButton.refusesFirstResponder = true
        stopButton.target = self
        stopButton.action = #selector(stopClicked(_:))
        stopButton.toolTip = L("Interrompe il comando in corso (⌃C)")
        stopButton.isHidden = true

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Chiudi l'output"))
        closeButton.isBordered = false
        closeButton.refusesFirstResponder = true
        closeButton.target = self
        closeButton.action = #selector(closeClicked(_:))
        closeButton.toolTip = L("Nasconde l'output (Esc)")

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        for view in [separator, title, status, stopButton, closeButton, scrollView] { addSubview(view) }
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),

            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            title.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            status.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 8),
            status.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            stopButton.leadingAnchor.constraint(equalTo: status.trailingAnchor, constant: 8),
            stopButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            closeButton.leadingAnchor.constraint(equalTo: stopButton.trailingAnchor, constant: 8),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 4),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16),

            scrollView.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func themeChanged(_ notification: Notification) {
        textView.backgroundColor = AppTheme.shared.color(.outputBackground)
    }

    private var isAtEnd: Bool { textView.visibleRect.maxY >= textView.bounds.maxY - 24 }

    /// Scrolling back to read stops following the output; scrolling to the
    /// end follows it again.
    @objc private func userScrolled(_ notification: Notification) {
        followsEnd = isAtEnd
    }

    /// Shown, made taller or shorter: the end stays in sight if it was
    /// followed.
    override func layout() {
        super.layout()
        guard followsEnd else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.followsEnd else { return }
            self.textView.scrollToEndOfDocument(nil)
        }
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        needsLayout = true
    }

    var isEmpty: Bool { (textView.textStorage?.length ?? 0) == 0 }

    /// The whole transcript, for copying or checking.
    var transcript: String { textView.string }

    // MARK: - Transcript

    /// Starts the section of a new command.
    func begin(command: String, directory: String) {
        if !isEmpty, !textView.string.hasSuffix("\n") { write("\n", color: AppTheme.shared.color(.outputText)) }
        // A new command is followed from its first line.
        followsEnd = true
        write("\(directory) ❯ \(command)\n", color: AppTheme.shared.color(.outputCommand), font: Self.boldFont)
        title.stringValue = command
        title.toolTip = command
        status.stringValue = L("in esecuzione…")
        status.textColor = .secondaryLabelColor
        stopButton.isHidden = false
        isRunning = true
    }

    func append(_ text: String) {
        write(text, color: AppTheme.shared.color(.outputText))
    }

    /// Closes the section of the running command with its outcome.
    func finish(exitCode: Int32, interrupted: Bool) {
        isRunning = false
        stopButton.isHidden = true
        if interrupted {
            setOutcome(L("interrotto"), failed: true)
        } else if exitCode != 0 {
            setOutcome(L("codice di uscita %d", Int(exitCode)), failed: true)
        } else {
            status.stringValue = L("completato")
            status.textColor = .secondaryLabelColor
        }
    }

    /// Closes the section of a command that could not even start.
    func fail(_ message: String) {
        isRunning = false
        stopButton.isHidden = true
        setOutcome(message, failed: true)
    }

    private func setOutcome(_ text: String, failed: Bool) {
        if !isEmpty, !textView.string.hasSuffix("\n") { write("\n", color: AppTheme.shared.color(.outputText)) }
        write("[\(text)]\n", color: AppTheme.shared.color(.dimmed))
        status.stringValue = text
        status.textColor = failed ? .systemRed : .secondaryLabelColor
    }

    /// The right click on the output: copy or save all of it, run the
    /// command again, stop it, clear.
    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        for item in menuItems() { menu.addItem(item) }
        return menu
    }

    private func menuItems() -> [NSMenuItem] {
        func add(_ title: String, _ action: Selector, enabled: Bool) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            return item
        }
        let command = title.stringValue
        return [
            add(L("Copia tutto"), #selector(copyAll(_:)), enabled: !isEmpty),
            add(L("Salva l'output…"), #selector(saveOutput(_:)), enabled: !isEmpty),
            .separator(),
            add(command.isEmpty ? L("Ripeti il comando") : L("Ripeti «%@»", command), #selector(repeatCommand(_:)),
                enabled: !command.isEmpty && !isRunning && onRepeat != nil),
            add(L("Interrompi"), #selector(stopClicked(_:)), enabled: isRunning),
            add(L("Cancella output"), #selector(clearFromMenu(_:)), enabled: !isEmpty),
        ]
    }

    @objc private func copyAll(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(textView.string, forType: .string)
    }

    @objc private func saveOutput(_ sender: Any?) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = L("output.txt")
        let text = textView.string
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try Data(text.utf8).write(to: url)
            } catch {
                Task { @MainActor in Prompt.error(error) }
            }
        }
    }

    @objc private func repeatCommand(_ sender: Any?) { onRepeat?() }

    @objc private func clearFromMenu(_ sender: Any?) { clear() }

    #if DEBUG
    var debugMenu: String {
        menuItems().filter { !$0.isSeparatorItem }.map { "  \($0.isEnabled ? "on " : "off") \($0.title)" }.joined(separator: "\n")
    }
    #endif

    func clear() {
        textView.textStorage?.setAttributedString(NSAttributedString())
        if !isRunning {
            title.stringValue = ""
            status.stringValue = ""
        }
    }

    private func write(_ text: String, color: NSColor, font: NSFont = ConsoleView.font) {
        guard !text.isEmpty, let storage = textView.textStorage else { return }
        storage.append(NSAttributedString(
            string: text, attributes: [.font: font, .foregroundColor: color]))
        if storage.length > Self.maximumLength {
            // Drop the oldest part, up to a line boundary.
            let excess = storage.length - Self.maximumLength * 3 / 4
            let lineEnd = (storage.string as NSString).range(
                of: "\n", range: NSRange(location: excess, length: storage.length - excess))
            let cut = lineEnd.location == NSNotFound ? excess : lineEnd.location + 1
            storage.deleteCharacters(in: NSRange(location: 0, length: cut))
        }
        // Followed unless the user has scrolled back to read.
        if followsEnd { textView.scrollToEndOfDocument(nil) }
    }

    @objc private func stopClicked(_ sender: Any?) { onStop?() }
    @objc private func closeClicked(_ sender: Any?) { onClose?() }
}
