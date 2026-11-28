import AppKit
import BiforaCore

/// A text view that paints the background of whole rows: the colour of a
/// changed, added or removed line runs across the view, past its text.
final class DiffTextView: NSTextView {
    /// What the right click adds to the usual items of the text.
    var extraItems: ((DiffTextView) -> [NSMenuItem])?

    override func menu(for event: NSEvent) -> NSMenu? {
        // The click becomes the place the items work from.
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        if index != NSNotFound, !NSLocationInRange(index, selectedRange()) || selectedRange().length == 0 {
            setSelectedRange(NSRange(location: min(index, (string as NSString).length), length: 0))
        }
        window?.makeFirstResponder(self)
        let menu = super.menu(for: event) ?? NSMenu()
        let items = extraItems?(self) ?? []
        if !items.isEmpty, !menu.items.isEmpty { menu.addItem(.separator()) }
        items.forEach(menu.addItem)
        return menu
    }

    /// Where each row starts, in UTF-16 units, and its colour.
    var rowStarts: [Int] = []
    var rowColors: [NSColor?] = []

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layout = layoutManager, let container = textContainer, !rowStarts.isEmpty else { return }
        let length = (string as NSString).length
        let glyphs = layout.glyphRange(forBoundingRect: rect, in: container)
        let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var low = 0, high = rowStarts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if rowStarts[middle] <= characters.location { low = middle } else { high = middle - 1 }
        }
        var row = low
        while row < rowStarts.count, row < rowColors.count, rowStarts[row] <= NSMaxRange(characters) {
            if let color = rowColors[row] {
                let start = rowStarts[row]
                var area = start < length
                    ? layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: start), effectiveRange: nil)
                    : layout.extraLineFragmentRect
                area.origin.y += textContainerOrigin.y
                area.origin.x = rect.minX
                area.size.width = rect.width
                color.setFill()
                // Only inside the view: the area to draw can reach past it.
                area.intersection(bounds).fill(using: .sourceOver)
            }
            row += 1
        }
    }
}

/// Two files side by side, with what differs between them marked
/// (File → Compare Files, Shift+F3). Lines that only one file has face a
/// gap in the other, so the two sides scroll together line by line.
@MainActor
final class CompareWindowController: NSWindowController, NSWindowDelegate {
    private static var open: [CompareWindowController] = []
    private static let frameKey = "CompareWindowFrame"
    /// Larger files are compared byte by byte only.
    static let textLimit: Int64 = 16 << 20

    static func show(left: URL, right: URL, leftPath: String, rightPath: String) {
        if let window = open.first(where: { $0.left == left && $0.right == right }) {
            window.reload()
            window.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = CompareWindowController(left: left, right: right, leftPath: leftPath, rightPath: rightPath)
        open.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    #if DEBUG
    static var debugFrontmost: CompareWindowController? { open.last }
    var debugStatus: String { statusLabel.stringValue }
    #endif

    private let left: URL
    private let right: URL
    private var diff: LineDiff?
    private var blocks: [Range<Int>] = []
    private var currentBlock = -1
    private var generation = 0
    private var syncing = false

    private let leftLabel = NSTextField(labelWithString: "")
    private let rightLabel = NSTextField(labelWithString: "")
    private let previousButton = NSButton()
    private let nextButton = NSButton()
    private let whitespaceBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let split = NSSplitView()
    private let leftScroll = NSScrollView()
    private let rightScroll = NSScrollView()
    private let leftText = DiffTextView(usingTextLayoutManager: false)
    private let rightText = DiffTextView(usingTextLayoutManager: false)
    private var leftRuler: LineNumberGutter!
    private var rightRuler: LineNumberGutter!

    private final class Window: NSWindow {
        var keyHandler: ((NSEvent) -> Bool)?
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if keyHandler?(event) == true { return true }
            return super.performKeyEquivalent(with: event)
        }
        override func cancelOperation(_ sender: Any?) { performClose(sender) }
    }

    private init(left: URL, right: URL, leftPath: String, rightPath: String) {
        self.left = left
        self.right = right
        let window = Window(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 600, height: 300)
        window.tabbingMode = .disallowed
        window.title = L("Confronto: %@ ↔ %@", (leftPath as NSString).lastPathComponent, (rightPath as NSString).lastPathComponent)
        super.init(window: window)
        window.delegate = self
        window.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        leftLabel.stringValue = leftPath
        rightLabel.stringValue = rightPath
        buildViews(in: window)
        if let saved = UserDefaults.standard.string(forKey: Self.frameKey) {
            window.setFrame(NSRectFromString(saved), display: false)
        } else {
            window.center()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged(_:)), name: Preferences.viewerDidChange, object: nil)
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Views

    private func buildViews(in window: NSWindow) {
        for text in [leftText, rightText] {
            text.extraItems = { [weak self] view in self?.contextItems(for: view) ?? [] }
        }
        previousButton.image = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: L("Differenza precedente"))
        previousButton.toolTip = L("Differenza precedente (⌘↑)")
        previousButton.action = #selector(previousDifference(_:))
        nextButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: L("Differenza successiva"))
        nextButton.toolTip = L("Differenza successiva (⌘↓)")
        nextButton.action = #selector(nextDifference(_:))
        for button in [previousButton, nextButton] {
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.target = self
        }
        whitespaceBox.title = L("Ignora gli spazi")
        whitespaceBox.controlSize = .small
        whitespaceBox.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        whitespaceBox.target = self
        whitespaceBox.action = #selector(whitespaceChanged(_:))
        let reloadButton = NSButton(title: L("Ricarica"), target: self, action: #selector(reloadPressed(_:)))
        reloadButton.bezelStyle = .rounded
        reloadButton.controlSize = .small
        reloadButton.toolTip = L("Legge di nuovo i due file (⌘R)")

        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [previousButton, nextButton, statusLabel, spacer, whitespaceBox, reloadButton])
        bar.orientation = .horizontal
        bar.spacing = 10
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)

        for label in [leftLabel, rightLabel] {
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        split.isVertical = true
        split.dividerStyle = .thin
        for (scroll, text, label) in [(leftScroll, leftText, leftLabel), (rightScroll, rightText, rightLabel)] {
            SourceStyle.configure(text)
            scroll.hasVerticalScroller = true
            scroll.hasHorizontalScroller = true
            scroll.autohidesScrollers = true
            scroll.borderType = .noBorder
            scroll.documentView = text
            text.frame = NSRect(origin: .zero, size: scroll.contentSize)
            SourceStyle.setWraps(false, text, in: scroll)
            let ruler = LineNumberGutter(textView: text, in: scroll)
            if text === leftText { leftRuler = ruler } else { rightRuler = ruler }
            // Numbers, then the text.
            let body = NSStackView(views: [ruler, scroll])
            body.orientation = .horizontal
            body.spacing = 0
            body.alignment = .height
            NotificationCenter.default.addObserver(
                self, selector: #selector(scrolled(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)

            let header = NSStackView(views: [label])
            header.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
            let line = NSBox()
            line.boxType = .separator
            let side = NSStackView(views: [header, line, body])
            side.orientation = .vertical
            side.spacing = 0
            for view in [header, line, body] { view.widthAnchor.constraint(equalTo: side.widthAnchor).isActive = true }
            body.setContentHuggingPriority(.init(1), for: .vertical)
            scroll.setContentHuggingPriority(.init(1), for: .horizontal)
            split.addArrangedSubview(side)
        }

        noteLabel.alignment = .center
        noteLabel.font = .systemFont(ofSize: NSFont.systemFontSize + 1)
        noteLabel.textColor = .secondaryLabelColor
        noteLabel.isHidden = true

        let topLine = NSBox()
        topLine.boxType = .separator
        let stack = NSStackView(views: [bar, topLine, split, noteLabel])
        stack.orientation = .vertical
        stack.spacing = 0
        for view in [bar, topLine, split] { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        noteLabel.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        split.setContentHuggingPriority(.init(1), for: .vertical)
        // A plain view holds the stack: a stack as the content view of the
        // window does not lay out its controls in time for the first display.
        let root = NSView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        window.contentView = root
        window.initialFirstResponder = leftText
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.split.setPosition(self.split.bounds.width / 2, ofDividerAt: 0)
        }
    }

    // MARK: - Comparing

    private struct Side: Sendable {
        var lines: [String] = []
        var language: SyntaxLanguage?
        var size: Int64 = 0
        var isText = true
        var lineEnding = LineEnding.none
        var encoding = TextEncoding.utf8
    }

    private struct Outcome: Sendable {
        var left = Side()
        var right = Side()
        var diff: LineDiff?
        /// Where the bytes first differ; nil when they are the same.
        var firstDifference: Int64?
    }

    private func reload() {
        generation += 1
        let generation = self.generation
        let left = self.left, right = self.right
        let ignoringWhitespace = whitespaceBox.state == .on
        let leftName = (leftLabel.stringValue as NSString).lastPathComponent
        let rightName = (rightLabel.stringValue as NSString).lastPathComponent
        statusLabel.stringValue = L("Confronto…")
        let limit = Self.textLimit
        Task.detached(priority: .userInitiated) {
            func read(_ url: URL, _ name: String) -> Side {
                var side = Side()
                side.size = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
                side.language = SyntaxLanguage.forFile(named: name)
                guard side.size <= limit, let data = try? Data(contentsOf: url) else {
                    side.isText = false
                    return side
                }
                let sample = data.prefix(TextSniffer.sampleSize)
                guard !TextSniffer.isBinary(sample) else {
                    side.isText = false
                    return side
                }
                side.encoding = TextSniffer.encoding(of: sample, isWholeFile: data.count <= sample.count)
                let text = TextSniffer.decode(data, as: side.encoding)
                side.lineEnding = TextSniffer.lineEnding(of: text)
                side.lines = TextLines.split(text)
                return side
            }
            var outcome = Outcome()
            outcome.left = read(left, leftName)
            outcome.right = read(right, rightName)
            outcome.firstDifference = try? FileBytes.firstDifference(left, right)
            if outcome.left.isText, outcome.right.isText {
                outcome.diff = LineDiff.compare(outcome.left.lines, outcome.right.lines, ignoringWhitespace: ignoringWhitespace)
            }
            let result = outcome
            await MainActor.run { [weak self] in
                guard let self, generation == self.generation else { return }
                self.show(result)
            }
        }
    }

    private func show(_ outcome: Outcome) {
        diff = outcome.diff
        guard let diff else {
            showBytes(outcome)
            return
        }
        split.isHidden = false
        noteLabel.isHidden = true
        let font = SourceStyle.font()
        var attributes = SourceStyle.attributes(font: font)
        // Every row as tall as the others, on both sides, whatever the
        // characters in it: the two sides must stay level.
        if let paragraph = (attributes[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle {
            let height = leftText.layoutManager?.defaultLineHeight(for: font) ?? font.pointSize * 1.2
            paragraph.minimumLineHeight = height
            paragraph.maximumLineHeight = height
            attributes[.paragraphStyle] = paragraph
        }

        let changed = NSColor.systemYellow.withAlphaComponent(0.18)
        let removed = NSColor.systemRed.withAlphaComponent(0.14)
        let added = NSColor.systemGreen.withAlphaComponent(0.14)
        let gap = NSColor.secondaryLabelColor.withAlphaComponent(0.07)
        let strong = NSColor.systemOrange.withAlphaComponent(0.35)

        var leftLines: [String] = [], rightLines: [String] = []
        var leftLabels: [Int?] = [], rightLabels: [Int?] = []
        var leftColors: [NSColor?] = [], rightColors: [NSColor?] = []
        var leftMarks: [NSRange] = [], rightMarks: [NSRange] = []
        var leftStarts: [Int] = [], rightStarts: [Int] = []
        var leftLength = 0, rightLength = 0
        for row in diff.rows {
            let l = row.left.map { outcome.left.lines[$0] } ?? ""
            let r = row.right.map { outcome.right.lines[$0] } ?? ""
            leftStarts.append(leftLength)
            rightStarts.append(rightLength)
            if row.kind == .changed {
                let ranges = LineDiff.changedRanges(l, r)
                if ranges.left.length > 0 { leftMarks.append(NSRange(location: leftLength + ranges.left.location, length: ranges.left.length)) }
                if ranges.right.length > 0 { rightMarks.append(NSRange(location: rightLength + ranges.right.location, length: ranges.right.length)) }
            }
            leftLines.append(l)
            rightLines.append(r)
            leftLength += (l as NSString).length + 1
            rightLength += (r as NSString).length + 1
            leftLabels.append(row.left.map { $0 + 1 })
            rightLabels.append(row.right.map { $0 + 1 })
            switch row.kind {
            case .same:
                leftColors.append(nil)
                rightColors.append(nil)
            case .changed:
                leftColors.append(changed)
                rightColors.append(changed)
            case .removed:
                leftColors.append(removed)
                rightColors.append(gap)
            case .added:
                leftColors.append(gap)
                rightColors.append(added)
            }
        }

        for (text, ruler, lines, labels, colors, marks, starts, language) in [
            (leftText, leftRuler!, leftLines, leftLabels, leftColors, leftMarks, leftStarts, outcome.left.language),
            (rightText, rightRuler!, rightLines, rightLabels, rightColors, rightMarks, rightStarts, outcome.right.language),
        ] {
            let joined = lines.joined(separator: "\n")
            let storage = text.textStorage!
            storage.beginEditing()
            storage.setAttributedString(NSAttributedString(string: joined, attributes: attributes))
            for mark in marks where NSMaxRange(mark) <= storage.length {
                storage.addAttribute(.backgroundColor, value: strong, range: mark)
            }
            storage.endEditing()
            text.font = font
            text.rowStarts = starts
            text.rowColors = colors
            ruler.font = .monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 2), weight: .regular)
            ruler.refresh()
            ruler.labels = labels
            text.needsDisplay = true
            colour(text, language: language, length: storage.length)
        }

        blocks = diff.blocks
        currentBlock = -1
        updateStatus(outcome)
        leftText.scroll(.zero)
        rightText.scroll(.zero)
        if !blocks.isEmpty { go(toBlock: 0) }
        previousButton.isEnabled = blocks.count > 1
        nextButton.isEnabled = blocks.count > 1
    }

    private func colour(_ text: NSTextView, language: SyntaxLanguage?, length: Int) {
        guard Preferences.shared.viewerColours, let language, length <= ViewerWindowController.colourLimit else { return }
        let string = text.string
        let generation = self.generation
        Task.detached(priority: .userInitiated) {
            let tokens = SyntaxHighlighter.tokens(in: string, language: language)
            await MainActor.run { [weak self, weak text] in
                guard let self, let text, generation == self.generation, let storage = text.textStorage,
                      storage.length == length else { return }
                SourceStyle.apply(tokens, to: storage)
            }
        }
    }

    private func updateStatus(_ outcome: Outcome) {
        guard let diff else { return }
        if diff.isIdentical {
            if outcome.firstDifference == nil {
                statusLabel.stringValue = L("I file sono uguali.")
            } else if outcome.left.lineEnding != outcome.right.lineEnding {
                statusLabel.stringValue = L("Il testo è uguale; cambia solo il modo di andare a capo (%@ e %@).",
                                            outcome.left.lineEnding.name, outcome.right.lineEnding.name)
            } else if whitespaceBox.state == .on {
                statusLabel.stringValue = L("Il testo è uguale, a parte gli spazi.")
            } else {
                statusLabel.stringValue = L("Il testo è uguale; cambiano i byte (codifica, BOM o fine del file).")
            }
            return
        }
        let counts = diff.counts
        let formatter = Preferences.shared.formatter
        func number(_ value: Int) -> String { formatter.decimalNumber(Double(value), maxDecimals: 0) }
        statusLabel.stringValue = L("Righe cambiate: %@, aggiunte: %@, tolte: %@", number(counts.changed), number(counts.added), number(counts.removed))
            + "  ·  " + L("Blocchi di differenze: %@", number(blocks.count))
    }

    /// For binary files and files too large to compare line by line: only
    /// whether they are the same, and where they start to differ.
    private func showBytes(_ outcome: Outcome) {
        split.isHidden = true
        noteLabel.isHidden = false
        previousButton.isEnabled = false
        nextButton.isEnabled = false
        let large = outcome.left.size > Self.textLimit || outcome.right.size > Self.textLimit
        var lines = [large ? L("File troppo grandi per il confronto riga per riga: confrontati byte per byte.")
                           : L("File binari: confrontati byte per byte.")]
        if let offset = outcome.firstDifference {
            let hex = String(offset, radix: 16, uppercase: true)
            lines.append(L("I file sono diversi dal byte %@ (0x%@).",
                           Preferences.shared.formatter.decimalNumber(Double(offset), maxDecimals: 0), hex))
            if outcome.left.size != outcome.right.size {
                lines.append(L("Dimensioni: %@ e %@.", Format.bytes(outcome.left.size), Format.bytes(outcome.right.size)))
            }
            statusLabel.stringValue = L("I file sono diversi.")
        } else {
            lines.append(L("I file sono uguali."))
            statusLabel.stringValue = L("I file sono uguali.")
        }
        noteLabel.stringValue = lines.joined(separator: "\n")
    }

    // MARK: - Moving

    @objc private func scrolled(_ notification: Notification) {
        guard !syncing, let source = notification.object as? NSClipView else { return }
        let target = source === leftScroll.contentView ? rightScroll.contentView : leftScroll.contentView
        guard target.bounds.origin != source.bounds.origin else { return }
        syncing = true
        target.scroll(to: source.bounds.origin)
        (target.superview as? NSScrollView)?.reflectScrolledClipView(target)
        syncing = false
    }

    @objc private func nextDifference(_ sender: Any?) {
        guard !blocks.isEmpty else { return NSSound.beep() }
        go(toBlock: min(blocks.count - 1, currentBlock + 1))
    }

    @objc private func previousDifference(_ sender: Any?) {
        guard !blocks.isEmpty else { return NSSound.beep() }
        go(toBlock: max(0, currentBlock - 1))
    }

    private func go(toBlock index: Int) {
        guard index >= 0, index < blocks.count, let layout = leftText.layoutManager else { return }
        currentBlock = index
        let row = blocks[index].lowerBound
        let start = leftText.rowStarts[row]
        let length = (leftText.string as NSString).length
        let fragment = start < length
            ? layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: start), effectiveRange: nil)
            : layout.extraLineFragmentRect
        let visible = leftScroll.contentView.bounds.height
        let y = max(0, fragment.minY + leftText.textContainerOrigin.y - visible / 3)
        // Through the text view: the clip view starts under the line
        // numbers, and its own x of 0 would hide the first characters.
        leftText.scroll(NSPoint(x: 0, y: y))
        let range = NSRange(location: start, length: 0)
        leftText.setSelectedRange(range)
        if let rightStart = rightText.rowStarts.indices.contains(row) ? rightText.rowStarts[row] : nil {
            rightText.setSelectedRange(NSRange(location: rightStart, length: 0))
        }
        let total = blocks.count
        let formatter = Preferences.shared.formatter
        window?.subtitle = L("Differenza %@ di %@", formatter.decimalNumber(Double(index + 1), maxDecimals: 0),
                             formatter.decimalNumber(Double(total), maxDecimals: 0))
    }

    @objc private func whitespaceChanged(_ sender: Any?) { reload() }
    @objc private func reloadPressed(_ sender: Any?) { reload() }

    @objc private func preferencesChanged(_ notification: Notification) {
        // Size and colours of the text: drawn again from the files.
        reload()
    }

    /// F4: the file of the side with the keyboard, in the editor, at the
    /// line of the cursor (or the nearest line above it, past a gap).
    /// The right click on a side: that side in the editor, the
    /// differences, the sides swapped.
    private func contextItems(for view: DiffTextView) -> [NSMenuItem] {
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        return [
            add(L("Apri questo lato nell'editor"), #selector(openInEditorFromMenu(_:))),
            .separator(),
            add(L("Differenza successiva"), #selector(nextDifference(_:))),
            add(L("Differenza precedente"), #selector(previousDifference(_:))),
            .separator(),
            add(L("Scambia i lati"), #selector(swapSides(_:))),
        ]
    }

    @objc private func openInEditorFromMenu(_ sender: Any?) { openInEditor() }

    @objc private func swapSides(_ sender: Any?) {
        let frame = window?.frame
        Self.show(left: right, right: left, leftPath: rightLabel.stringValue, rightPath: leftLabel.stringValue)
        if let frame, let newer = Self.open.last, newer !== self { newer.window?.setFrame(frame, display: true) }
        close()
    }

    #if DEBUG
    var debugContextMenu: String {
        contextItems(for: leftText).filter { !$0.isSeparatorItem }.map { "  " + $0.title }.joined(separator: "\n")
    }
    #endif

    private func openInEditor() {
        let right = window?.firstResponder === rightText
        let text = right ? rightText : leftText
        let labels = (right ? rightRuler : leftRuler)?.labels ?? []
        var low = 0, high = text.rowStarts.count - 1
        let location = text.selectedRange().location
        while low < high {
            let middle = (low + high + 1) / 2
            if text.rowStarts[middle] <= location { low = middle } else { high = middle - 1 }
        }
        var row = min(low, labels.count - 1)
        while row > 0, labels[row] == nil { row -= 1 }
        EditorLauncher.open([right ? self.right : left], line: row >= 0 && row < labels.count ? labels[row] : nil)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.function, .numericPad, .capsLock])
        if event.keyCode == Key.f4, flags.isEmpty {
            openInEditor()
            return true
        }
        guard flags == .command || flags == [.command, .shift] else { return false }
        let shift = flags.contains(.shift)
        if !shift, event.keyCode == Key.down {
            nextDifference(nil)
            return true
        }
        if !shift, event.keyCode == Key.up {
            previousDifference(nil)
            return true
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "w" where !shift: window?.performClose(nil)
        case "r" where !shift: reload()
        case "f" where !shift, "g":
            let item = NSMenuItem()
            let action: NSTextFinder.Action = event.charactersIgnoringModifiers?.lowercased() == "f"
                ? .showFindInterface : shift ? .previousMatch : .nextMatch
            item.tag = action.rawValue
            let target = window?.firstResponder as? NSTextView ?? leftText
            target.performTextFinderAction(item)
        case "=", "+":
            Preferences.shared.viewerFontSize = min(Preferences.viewerFontSizes.upperBound, Preferences.shared.viewerFontSize + 1)
        case "-" where !shift:
            Preferences.shared.viewerFontSize = max(Preferences.viewerFontSizes.lowerBound, Preferences.shared.viewerFontSize - 1)
        case "0" where !shift:
            Preferences.shared.viewerFontSize = Preferences.defaultViewerFontSize
        default: return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        generation += 1
        if let frame = window?.frame { UserDefaults.standard.set(NSStringFromRect(frame), forKey: Self.frameKey) }
        NotificationCenter.default.removeObserver(self)
        Self.open.removeAll { $0 === self }
    }
}
