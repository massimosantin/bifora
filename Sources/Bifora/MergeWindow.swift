import AppKit
import BiforaCore

/// Git → Resolve Conflict: a file left in conflict by a merge, one conflict
/// at a time, the two sides side by side; each is resolved with one side,
/// the other or both, and the file is saved and staged as resolved.
@MainActor
final class MergeWindowController: NSWindowController, NSWindowDelegate {
    private static var open: [MergeWindowController] = []

    #if DEBUG
    static var debugFrontmost: MergeWindowController? { open.last }
    #endif

    static func show(_ url: URL, file: ConflictedFile, root: URL, path: String, done: @escaping () -> Void) {
        if let window = open.first(where: { $0.url == url }) {
            window.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = MergeWindowController(url: url, file: file, root: root, path: path, done: done)
        open.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private let url: URL
    private let file: ConflictedFile
    private let root: URL
    private let path: String
    private let done: () -> Void
    private var choices: [Int: ConflictedFile.Choice] = [:]
    private var current = 0

    private let positionLabel = NSTextField(labelWithString: "")
    private let previousButton = NSButton()
    private let nextButton = NSButton()
    private let oursLabel = NSTextField(labelWithString: "")
    private let theirsLabel = NSTextField(labelWithString: "")
    private let oursText = SourceStyle.makeTextView()
    private let theirsText = SourceStyle.makeTextView()
    private let resultText = SourceStyle.makeTextView()
    private var choiceButtons: [NSButton] = []
    private let saveButton = NSButton()
    private let statusLabel = NSTextField(labelWithString: "")

    private init(url: URL, file: ConflictedFile, root: URL, path: String, done: @escaping () -> Void) {
        self.url = url
        self.file = file
        self.root = root
        self.path = path
        self.done = done
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = L("Conflitto: %@", url.lastPathComponent)
        window.subtitle = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        window.minSize = NSSize(width: 640, height: 420)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildViews(in: window)
        window.center()
        show(conflict: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func scroll(_ text: NSTextView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        text.frame = NSRect(origin: .zero, size: scroll.contentSize)
        SourceStyle.setWraps(false, text, in: scroll)
        return scroll
    }

    private func buildViews(in window: NSWindow) {
        previousButton.image = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: L("Conflitto precedente"))
        previousButton.toolTip = L("Conflitto precedente (⌘↑)")
        nextButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: L("Conflitto successivo"))
        nextButton.toolTip = L("Conflitto successivo (⌘↓)")
        for (button, action) in [(previousButton, #selector(previousConflict(_:))), (nextButton, #selector(nextConflict(_:)))] {
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            button.keyEquivalentModifierMask = .command
        }
        previousButton.keyEquivalent = String(UnicodeScalar(UInt16(NSUpArrowFunctionKey))!)
        nextButton.keyEquivalent = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!)
        positionLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let top = NSStackView(views: [previousButton, nextButton, positionLabel])

        for label in [oursLabel, theirsLabel] {
            label.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
        }
        let oursColumn = NSStackView(views: [oursLabel, scroll(oursText)])
        let theirsColumn = NSStackView(views: [theirsLabel, scroll(theirsText)])
        for column in [oursColumn, theirsColumn] {
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = 4
            column.views[1].widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        let sides = NSStackView(views: [oursColumn, theirsColumn])
        sides.distribution = .fillEqually
        sides.spacing = 10

        let titles: [(String, ConflictedFile.Choice, String)] = [
            (L("Usa la nostra"), .ours, "1"), (L("Usa la loro"), .theirs, "2"),
            (L("Entrambe, prima la nostra"), .oursThenTheirs, "3"), (L("Entrambe, prima la loro"), .theirsThenOurs, "4"),
        ]
        for (index, (title, _, key)) in titles.enumerated() {
            let button = NSButton(title: title, target: self, action: #selector(choose(_:)))
            button.bezelStyle = .rounded
            button.tag = index
            button.keyEquivalent = key
            button.keyEquivalentModifierMask = .command
            button.toolTip = title + " (⌘" + key + ")"
            choiceButtons.append(button)
        }
        let choicesRow = NSStackView(views: choiceButtons)

        let resultLabel = NSTextField(labelWithString: L("Il file che ne risulta:"))
        resultLabel.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
        resultLabel.textColor = .secondaryLabelColor
        let resultScroll = scroll(resultText)

        let editorButton = NSButton(title: L("Apri nell'editor"), target: self, action: #selector(openInEditor(_:)))
        editorButton.bezelStyle = .rounded
        editorButton.toolTip = L("Per risolvere a mano: il file com'è, con i suoi segni di conflitto.")
        let cancel = NSButton(title: L("Annulla"), target: self, action: #selector(cancel(_:)))
        cancel.bezelStyle = .rounded
        cancel.keyEquivalent = "\u{1b}"
        saveButton.title = L("Salva e segna risolto")
        saveButton.bezelStyle = .rounded
        saveButton.target = self
        saveButton.action = #selector(save(_:))
        saveButton.keyEquivalent = "s"
        saveButton.keyEquivalentModifierMask = .command
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [statusLabel, spacer, editorButton, cancel, saveButton])

        let stack = NSStackView(views: [top, sides, choicesRow, resultLabel, resultScroll, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [top, sides, choicesRow, resultScroll, bottom] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true
        }
        sides.heightAnchor.constraint(equalTo: resultScroll.heightAnchor, multiplier: 0.7).isActive = true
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

    private func setText(_ view: NSTextView, _ lines: [String]) {
        view.textStorage?.setAttributedString(NSAttributedString(
            string: lines.joined(separator: "\n"), attributes: SourceStyle.attributes(font: SourceStyle.font())))
        if let language = SyntaxLanguage.forFile(named: url.lastPathComponent), let storage = view.textStorage {
            SourceStyle.apply(SyntaxHighlighter.tokens(in: storage.string, language: language), to: storage)
        }
    }

    private func show(conflict index: Int) {
        current = max(0, min(index, file.conflicts.count - 1))
        let conflict = file.conflicts[current]
        oursLabel.stringValue = L("La nostra (%@)", conflict.oursLabel.isEmpty ? "HEAD" : conflict.oursLabel)
        theirsLabel.stringValue = L("La loro (%@)", conflict.theirsLabel)
        setText(oursText, conflict.ours)
        setText(theirsText, conflict.theirs)
        update()
    }

    private func update() {
        positionLabel.stringValue = L("Conflitto %1$d di %2$d", current + 1, file.conflicts.count)
        previousButton.isEnabled = current > 0
        nextButton.isEnabled = current < file.conflicts.count - 1
        let chosen = choices[current]
        let order: [ConflictedFile.Choice] = [.ours, .theirs, .oursThenTheirs, .theirsThenOurs]
        for (index, button) in choiceButtons.enumerated() {
            button.state = chosen == order[index] ? .on : .off
            button.bezelColor = chosen == order[index] ? .controlAccentColor : nil
        }
        let resolved = choices.count
        statusLabel.stringValue = L("Risolti: %1$d di %2$d", resolved, file.conflicts.count)
        saveButton.isEnabled = resolved == file.conflicts.count
        let text = file.resolved(choices)
        resultText.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: SourceStyle.attributes(font: SourceStyle.font())))
        if let language = SyntaxLanguage.forFile(named: url.lastPathComponent), let storage = resultText.textStorage, text.utf8.count < 512 * 1024 {
            SourceStyle.apply(SyntaxHighlighter.tokens(in: text, language: language), to: storage)
        }
        // The lines the conflict shown becomes, marked and in view.
        let range = resultRange(of: current, in: text as NSString)
        resultText.textStorage?.addAttribute(.backgroundColor,
                                             value: NSColor.controlAccentColor.withAlphaComponent(0.18), range: range)
        resultText.scrollRangeToVisible(range)
    }

    /// Where a conflict is in the resolved text: its chosen lines, or its
    /// markers while it is not chosen.
    private func resultRange(of conflict: Int, in text: NSString) -> NSRange {
        var before = 0
        var count = 0
        for part in file.parts {
            switch part {
            case .common(let lines):
                before += lines.count
            case .conflict(let index):
                let conflictLines = choices[index].map { ConflictedFile.lines(of: file.conflicts[index], $0).count }
                    ?? file.conflicts[index].ours.count + file.conflicts[index].theirs.count + 3
                if index == conflict { count = conflictLines; break }
                before += conflictLines
            }
            if count > 0 || (part == .conflict(conflict)) { break }
        }
        var location = 0
        for _ in 0..<before {
            let newline = text.range(of: "\n", range: NSRange(location: location, length: text.length - location))
            guard newline.location != NSNotFound else { return NSRange(location: text.length, length: 0) }
            location = NSMaxRange(newline)
        }
        var end = location
        for _ in 0..<count {
            let newline = text.range(of: "\n", range: NSRange(location: end, length: text.length - end))
            end = newline.location == NSNotFound ? text.length : NSMaxRange(newline)
        }
        return NSRange(location: location, length: end - location)
    }

    @objc private func choose(_ sender: NSButton) {
        let order: [ConflictedFile.Choice] = [.ours, .theirs, .oursThenTheirs, .theirsThenOurs]
        choices[current] = order[sender.tag]
        // On to the next conflict not resolved yet.
        if let next = (0..<file.conflicts.count).first(where: { $0 > current && choices[$0] == nil })
            ?? (0..<file.conflicts.count).first(where: { choices[$0] == nil }) {
            show(conflict: next)
        } else {
            update()
        }
    }

    @objc private func previousConflict(_ sender: Any?) { show(conflict: current - 1) }
    @objc private func nextConflict(_ sender: Any?) { show(conflict: current + 1) }

    @objc private func openInEditor(_ sender: Any?) {
        EditorLauncher.open([url], line: nil)
    }

    @objc private func cancel(_ sender: Any?) { close() }

    /// Writes the file as chosen and stages it, which tells git that the
    /// conflict is resolved.
    @objc private func save(_ sender: Any?) {
        guard choices.count == file.conflicts.count else { return NSSound.beep() }
        do {
            try Data(file.resolved(choices).utf8).write(to: url, options: .atomic)
            try Git.stage([path], in: root)
        } catch {
            Prompt.error(error)
            return
        }
        done()
        close()
    }

    func windowWillClose(_ notification: Notification) {
        Self.open.removeAll { $0 === self }
    }

    #if DEBUG
    /// `mergeChoose:1` presses the second choice for the conflict shown.
    func debugChoose(_ index: Int) {
        guard choiceButtons.indices.contains(index) else { return }
        choose(choiceButtons[index])
    }

    func debugSave() { save(nil) }

    var debugText: String {
        "\(positionLabel.stringValue) · \(statusLabel.stringValue) · \(oursLabel.stringValue) | \(theirsLabel.stringValue)\n"
            + file.resolved(choices)
    }
    #endif
}

extension MainWindowController {
    /// The file under the cursor when git says it is in conflict.
    func conflictedTarget() -> (url: URL, root: URL, path: String)? {
        let panel = active
        guard let root = panel.gitRoot, let item = panel.cursorItem, !item.isParentEntry, !item.isDirectory,
              panel.gitState(of: item) == .entry(.conflicted) else { return nil }
        return (item.url, root, ContextExport.relativePath(of: item.url, from: root))
    }

    /// Git → Resolve Conflict: the file under the cursor, when it is in conflict.
    @objc func gitResolveConflict(_ sender: Any?) {
        guard let target = conflictedTarget() else { return NSSound.beep() }
        let text = (try? Data(contentsOf: target.url)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        guard let file = ConflictedFile(text) else {
            Prompt.inform(title: L("Nessun segno di conflitto in «%@»", target.url.lastPathComponent),
                          message: L("Se l'hai già sistemato, aggiungilo allo stage (⌃S) per segnarlo risolto."))
            return
        }
        let panel = active
        MergeWindowController.show(target.url, file: file, root: target.root, path: target.path) {
            panel.refresh()
            panel.refreshGit()
        }
    }
}
