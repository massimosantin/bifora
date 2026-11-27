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
    private let field = NSTextField()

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

    /// True while the field has the keyboard focus.
    var isEditing: Bool { field.currentEditor() != nil }

    init() {
        super.init(frame: .zero)
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

        prompt.translatesAutoresizingMaskIntoConstraints = false
        prompt.font = font
        prompt.textColor = .secondaryLabelColor
        prompt.lineBreakMode = .byTruncatingHead
        prompt.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        prompt.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        field.translatesAutoresizingMaskIntoConstraints = false
        field.font = font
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
final class ConsoleView: NSView {
    var onStop: (() -> Void)?
    var onClose: (() -> Void)?

    private let title = ElasticLabel(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let stopButton = NSButton(title: L("Interrompi"), target: nil, action: nil)
    private let closeButton = NSButton()
    private let textView: NSTextView
    private let scrollView: NSScrollView

    private static let maximumLength = 400_000
    private static let font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    private static let boldFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)

    private(set) var isRunning = false

    init() {
        scrollView = NSTextView.scrollableTextView()
        textView = scrollView.documentView as? NSTextView ?? NSTextView()
        super.init(frame: .zero)

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.font = Self.font
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.usesFindBar = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder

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

    var isEmpty: Bool { (textView.textStorage?.length ?? 0) == 0 }

    /// The whole transcript, for copying or checking.
    var transcript: String { textView.string }

    // MARK: - Transcript

    /// Starts the section of a new command.
    func begin(command: String, directory: String) {
        if !isEmpty, !textView.string.hasSuffix("\n") { write("\n", color: .labelColor) }
        write("\(directory) ❯ \(command)\n", color: .controlAccentColor, font: Self.boldFont)
        title.stringValue = command
        title.toolTip = command
        status.stringValue = L("in esecuzione…")
        status.textColor = .secondaryLabelColor
        stopButton.isHidden = false
        isRunning = true
    }

    func append(_ text: String) {
        write(text, color: .labelColor)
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
        if !isEmpty, !textView.string.hasSuffix("\n") { write("\n", color: .labelColor) }
        write("[\(text)]\n", color: .secondaryLabelColor)
        status.stringValue = text
        status.textColor = failed ? .systemRed : .secondaryLabelColor
    }

    func clear() {
        textView.textStorage?.setAttributedString(NSAttributedString())
        if !isRunning {
            title.stringValue = ""
            status.stringValue = ""
        }
    }

    private func write(_ text: String, color: NSColor, font: NSFont = ConsoleView.font) {
        guard !text.isEmpty, let storage = textView.textStorage else { return }
        // Follow the output only if the user has not scrolled back to read.
        let follows = textView.visibleRect.maxY >= textView.bounds.maxY - 24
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
        if follows { textView.scrollToEndOfDocument(nil) }
    }

    @objc private func stopClicked(_ sender: Any?) { onStop?() }
    @objc private func closeClicked(_ sender: Any?) { onClose?() }
}
