import AppKit
import BiforaCore

/// Bifora's own viewer, in the manner of Total Commander's Lister: text
/// with colours and line numbers, any file in hexadecimal, JSON and
/// property lists laid out, and a file that grows followed as it grows.
///
/// Texts up to `textLimit` are read whole into a text view. Larger ones
/// are shown a line at a time from an index of where their lines start,
/// and the hexadecimal view reads only the rows on screen, so a file of
/// any size opens at once.
@MainActor
final class ViewerWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate {
    enum Mode: Int, CaseIterable { case text, hex, formatted }

    /// Texts up to this size are read whole.
    static let textLimit: Int64 = 16 << 20
    /// Texts up to this many characters are coloured.
    static let colourLimit = 4_000_000
    /// Longer lines are cut in the list of a large file.
    private static let longestRowLine = 4_000

    private enum Rows { case lines, hex }

    private static var open: [ViewerWindowController] = []
    private static let frameKey = "ViewerWindowFrame"

    /// The viewer of `url`, or a new one. `displayPath` is where the file
    /// is shown to be, when that is not where it is read from (a file in
    /// an archive is read from a copy).
    /// With `line`, the viewer opens on that line, selected.
    /// With `formatted`, it opens laid out (Markdown as it reads).
    /// With `anchor`, a Markdown document opens on the heading of that name.
    /// With `follow`, it follows the end of the file as it grows, and
    /// `onClose` runs when its window closes (a log written meanwhile).
    static func show(_ url: URL, displayPath: String? = nil, line: Int? = nil, formatted: Bool = false,
                     anchor: String? = nil, follow: Bool = false, onClose: (() -> Void)? = nil) {
        if let viewer = open.first(where: { $0.url == url }) {
            viewer.pendingAnchor = anchor
            viewer.reload()
            if formatted { viewer.setMode(.formatted) }
            if let onClose {
                let previous = viewer.onClose
                viewer.onClose = { previous?(); onClose() }
            }
            viewer.window?.makeKeyAndOrderFront(nil)
            if let line { viewer.reveal(line: line) }
            return
        }
        let viewer = ViewerWindowController(url: url, displayPath: displayPath ?? url.path)
        if formatted { viewer.setMode(.formatted) }
        // A line to show, or an end to follow, belongs to the text as it is.
        if line != nil || follow, viewer.mode == .formatted { viewer.setMode(.text) }
        viewer.onClose = onClose
        viewer.pendingAnchor = anchor
        if follow {
            viewer.followBox.state = .on
            viewer.setFollowing(true)
        }
        open.append(viewer)
        viewer.showWindow(nil)
        viewer.window?.makeKeyAndOrderFront(nil)
        if let line { viewer.reveal(line: line) }
    }

    #if DEBUG
    static var debugFrontmost: ViewerWindowController? { open.last }
    #endif

    let url: URL
    private let displayPath: String
    private var mode: Mode = .text
    /// The viewer chose Formatted itself: if the file cannot be laid out
    /// after all, it shows the text without a complaint.
    private var formattedByDefault = false
    /// The heading to show once the Markdown is laid out.
    private var pendingAnchor: String?
    private var chosenEncoding: TextEncoding?
    private var detectedEncoding: TextEncoding = .utf8
    private var encoding: TextEncoding { chosenEncoding ?? detectedEncoding }
    private var isBinary = false
    private var fileSize: Int64 = 0
    private var fileIdentity: Int?
    private let language: SyntaxLanguage?
    /// The language of what the text view shows: the file's, or JSON or
    /// XML once laid out.
    private var shownLanguage: SyntaxLanguage?
    /// True while the text view shows Markdown laid out, not text; laid
    /// out at that size of the viewer's text.
    private var showsMarkdown = false
    private var markdownSize: CGFloat = 0
    private var formatKind: FormattedKind?
    private var reader: FileReader?
    private var firstLoad = true
    private var message: String?

    // The text view.
    private var showsText = true
    private var loadedBytes: Int64 = 0
    /// The start of a character cut in two at the end of what was read.
    private var pendingBytes = Data()
    private var truncated = false
    private var lineEnding = LineEnding.none
    private var highlightGeneration = 0

    // The list of rows.
    private var rows = Rows.lines
    private var lineIndex = LineIndex()
    private var indexing: StopFlag?
    private var searching: StopFlag?
    private var lastSearch = ""
    /// A line to show once the lines of a large file have been found.
    private var pendingLine: Int?

    private var followTimer: Timer?

    private let modeControl = NSSegmentedControl()
    private let encodingPopUp = NSPopUpButton()
    private let coloursBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let numbersBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let wrapBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let followBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let content = NSView()
    private let textScroll = NSScrollView()
    private let textView = SourceStyle.makeTextView()
    private var ruler: LineNumberGutter!
    private let rowsScroll = NSScrollView()
    private let rowsTable = RowsTableView()

    private final class Window: NSWindow {
        var keyHandler: ((NSEvent) -> Bool)?
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if keyHandler?(event) == true { return true }
            return super.performKeyEquivalent(with: event)
        }
        // Esc closes the viewer, as it closes a preview.
        override func cancelOperation(_ sender: Any?) { performClose(sender) }
    }

    private init(url: URL, displayPath: String) {
        self.url = url
        self.displayPath = displayPath
        language = SyntaxLanguage.forFile(named: (displayPath as NSString).lastPathComponent)
        let window = Window(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 520, height: 260)
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self
        window.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        window.title = (displayPath as NSString).lastPathComponent
        window.subtitle = (displayPath as NSString).deletingLastPathComponent
        buildViews(in: window)
        placeWindow(window)
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged(_:)), name: Preferences.viewerDidChange, object: nil)
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func placeWindow(_ window: NSWindow) {
        if let previous = Self.open.last?.window, previous.isVisible {
            window.setFrame(previous.frame, display: false)
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY)))
        } else if let saved = UserDefaults.standard.string(forKey: Self.frameKey) {
            window.setFrame(NSRectFromString(saved), display: false)
        } else {
            window.center()
        }
    }

    // MARK: - Views

    private func buildViews(in window: NSWindow) {
        modeControl.segmentCount = Mode.allCases.count
        for (index, title) in [L("Testo"), L("Esadecimale"), L("Formattato")].enumerated() {
            modeControl.setLabel(title, forSegment: index)
        }
        modeControl.setToolTip(L("Testo (⌘1)"), forSegment: 0)
        modeControl.setToolTip(L("Esadecimale (⌘2)"), forSegment: 1)
        modeControl.setToolTip(L("JSON e property list impaginati, Markdown come si legge (⌘3)"), forSegment: 2)
        modeControl.trackingMode = .selectOne
        modeControl.controlSize = .small
        modeControl.target = self
        modeControl.action = #selector(modeChosen(_:))

        encodingPopUp.controlSize = .small
        encodingPopUp.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        encodingPopUp.target = self
        encodingPopUp.action = #selector(encodingChosen(_:))
        encodingPopUp.toolTip = L("Codifica dei caratteri")

        for (box, title, action) in [
            (coloursBox, L("Colori"), #selector(coloursChanged(_:))),
            (numbersBox, L("Numeri di riga"), #selector(numbersChanged(_:))),
            (wrapBox, L("A capo"), #selector(wrapChanged(_:))),
            (followBox, L("Segui"), #selector(followChanged(_:))),
        ] {
            box.title = title
            box.controlSize = .small
            box.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            box.target = self
            box.action = action
        }
        followBox.toolTip = L("Segue il file mentre cresce, come tail -f")

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [modeControl, encodingPopUp, spacer, coloursBox, numbersBox, wrapBox, followBox])
        bar.orientation = .horizontal
        bar.spacing = 12
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)

        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let statusBar = NSStackView(views: [statusLabel])
        statusBar.edgeInsets = NSEdgeInsets(top: 3, left: 10, bottom: 4, right: 10)

        // The text view.
        textScroll.hasVerticalScroller = true
        textScroll.autohidesScrollers = true
        textScroll.borderType = .noBorder
        textScroll.documentView = textView
        textView.frame = NSRect(origin: .zero, size: textScroll.contentSize)
        ruler = LineNumberGutter(textView: textView, in: textScroll)

        // The list of rows.
        rowsTable.dataSource = self
        rowsTable.menu = RowMenu(table: rowsTable) { [weak self] _ in self?.contextItems() ?? [] }
        textView.delegate = self
        rowsTable.delegate = self
        rowsTable.headerView = nil
        rowsTable.style = .plain
        rowsTable.allowsMultipleSelection = true
        rowsTable.intercellSpacing = NSSize(width: 12, height: 0)
        rowsTable.columnAutoresizingStyle = .noColumnAutoresizing
        rowsTable.usesAlternatingRowBackgroundColors = false
        rowsTable.selectedText = { [weak self] in self?.selectedRowsText() }
        rowsScroll.documentView = rowsTable
        rowsScroll.hasVerticalScroller = true
        rowsScroll.hasHorizontalScroller = true
        rowsScroll.autohidesScrollers = true
        rowsScroll.borderType = .noBorder

        // The line numbers on the left of the text; the list of rows has
        // its own column of numbers and takes the whole width.
        content.addSubview(ruler)
        for view in [textScroll, rowsScroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: view === textScroll ? ruler.trailingAnchor : content.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: content.trailingAnchor),
                view.topAnchor.constraint(equalTo: content.topAnchor),
                view.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            ruler.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            ruler.topAnchor.constraint(equalTo: content.topAnchor),
            ruler.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        let topLine = NSBox()
        topLine.boxType = .separator
        let bottomLine = NSBox()
        bottomLine.boxType = .separator
        let stack = NSStackView(views: [bar, topLine, content, bottomLine, statusBar])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        for view in [bar, topLine, content, bottomLine, statusBar] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        content.setContentHuggingPriority(.init(1), for: .vertical)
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
        applyPreferences()
    }

    // MARK: - Loading

    /// Reads the file again from the start, keeping the mode.
    func reload() {
        indexing?.stop()
        searching?.stop()
        reader = FileReader(url: url)
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        fileSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        fileIdentity = (attributes?[.systemFileNumber] as? NSNumber)?.intValue
        let sample = reader?.bytes(0..<Int64(TextSniffer.sampleSize)) ?? Data()
        isBinary = TextSniffer.isBinary(sample)
        detectedEncoding = TextSniffer.encoding(of: sample, isWholeFile: fileSize <= Int64(sample.count))
        formatKind = FormattedKind.of(name: (displayPath as NSString).lastPathComponent, sample: sample)
        if fileSize > Self.textLimit, formatKind == .json { formatKind = nil }
        if firstLoad {
            firstLoad = false
            // What can be laid out opens laid out; Text and Hex are a choice.
            if formatKind != nil {
                mode = .formatted
                formattedByDefault = true
            } else if isBinary {
                mode = .hex
            }
        }
        if mode == .formatted, formatKind == nil { mode = .text }
        message = nil
        display()
    }

    private func display() {
        // Laid out, the content stands clear of the edges of the window.
        textView.textContainerInset = mode == .formatted ? NSSize(width: 24, height: 18) : SourceStyle.textInset
        switch mode {
        case .hex:
            showRows(.hex)
        case .text:
            if fileSize > Self.textLimit, encoding.hasSingleByteNewline {
                showRows(.lines)
            } else {
                showTextView()
                loadText()
            }
        case .formatted:
            showTextView()
            loadFormatted()
        }
        updateControls()
        updateStatus()
    }

    private func showTextView() {
        showsText = true
        textScroll.isHidden = false
        rowsScroll.isHidden = true
        ruler.showsNumbers = Preferences.shared.viewerLineNumbers
        window?.makeFirstResponder(textView)
    }

    private func loadText() {
        let limit = min(fileSize, Self.textLimit)
        let data = reader?.bytes(0..<limit) ?? Data()
        truncated = fileSize > limit
        let complete = TextSniffer.completePrefixLength(data, encoding: encoding)
        loadedBytes = Int64(complete)
        pendingBytes = data.subdata(in: complete..<data.count)
        shownLanguage = language
        setText(TextSniffer.decode(data.prefix(complete), as: encoding))
    }

    private func loadFormatted() {
        guard let kind = formatKind else { return }
        let data = reader?.bytes(0..<min(fileSize, Self.textLimit)) ?? Data()
        let encoding = self.encoding
        if kind == .markdown {
            loadMarkdown(TextSniffer.decode(data, as: encoding))
            return
        }
        setText("")
        message = L("Impaginazione…")
        Task.detached(priority: .userInitiated) {
            let result: String? = switch kind {
            case .json: PrettyFormat.json(TextSniffer.decode(data, as: encoding))
            case .propertyList: PrettyFormat.propertyList(data)
            case .markdown: nil
            }
            await MainActor.run { [weak self] in
                guard let self, self.mode == .formatted else { return }
                if let result {
                    self.message = nil
                    self.shownLanguage = kind == .json ? .json : .markup
                    self.setText(result)
                } else {
                    self.mode = .text
                    self.display()
                    let complaint = kind == .json ? L("Il file non è JSON valido.") : L("Il file non è una property list.")
                    self.message = self.formattedByDefault ? nil : complaint
                }
                self.updateControls()
                self.updateStatus()
            }
        }
    }

    /// Markdown laid out in the background, then shown as it reads.
    private func loadMarkdown(_ source: String) {
        setText("")
        message = L("Impaginazione…")
        let size = Preferences.shared.viewerFontSize
        Task.detached(priority: .userInitiated) {
            let blocks = MarkdownDocument.blocks(from: source)
            await MainActor.run { [weak self] in
                guard let self, self.mode == .formatted, self.formatKind == .markdown else { return }
                self.message = nil
                self.showsMarkdown = true
                self.markdownSize = size
                self.highlightGeneration += 1
                self.shownLanguage = nil
                self.ruler.showsNumbers = false
                // Paragraphs to be read wrap, whatever Wrap says for text.
                SourceStyle.setWraps(true, self.textView, in: self.textScroll)
                self.textView.textStorage?.setAttributedString(MarkdownStyle.render(
                    blocks, size: size, document: self.url, pageWidth: MarkdownStyle.pageWidth(of: self.textView, in: self.textScroll)))
                self.textView.setSelectedRange(NSRange(location: 0, length: 0))
                self.ruler.refresh()
                // The numbers are gone and the scroller is there: the text is as wide as what shows it.
                self.window?.layoutIfNeeded()
                self.textView.setFrameSize(NSSize(width: self.textScroll.contentSize.width, height: self.textView.frame.height))
                self.textView.scroll(.zero)
                if let anchor = self.pendingAnchor { MarkdownStyle.scroll(self.textView, toAnchor: anchor) }
                self.pendingAnchor = nil
                self.updateControls()
                self.updateStatus()
            }
        }
    }

    private func setText(_ text: String) {
        if showsMarkdown { SourceStyle.setWraps(Preferences.shared.viewerWraps, textView, in: textScroll) }
        showsMarkdown = false
        let font = SourceStyle.font()
        textView.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: SourceStyle.attributes(font: font)))
        textView.font = font
        ruler.font = .monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 2), weight: .regular)
        ruler.refresh()
        lineEnding = TextSniffer.lineEnding(of: text)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scroll(.zero)
        highlight()
        updateStatus()
    }

    /// Colours the text in the background; a newer text or a newer choice
    /// makes the colours of an older one go unused.
    private func highlight() {
        highlightGeneration += 1
        let generation = highlightGeneration
        guard let storage = textView.textStorage else { return }
        guard Preferences.shared.viewerColours, let language = shownLanguage,
              storage.length <= Self.colourLimit else {
            storage.addAttribute(.foregroundColor, value: AppTheme.shared.color(.viewerText), range: NSRange(location: 0, length: storage.length))
            return
        }
        let text = storage.string
        Task.detached(priority: .userInitiated) {
            let tokens = SyntaxHighlighter.tokens(in: text, language: language)
            await MainActor.run { [weak self] in
                guard let self, generation == self.highlightGeneration, let storage = self.textView.textStorage else { return }
                SourceStyle.apply(tokens, to: storage)
            }
        }
    }

    // MARK: - Rows

    private func showRows(_ kind: Rows) {
        showsText = false
        rows = kind
        textScroll.isHidden = true
        rowsScroll.isHidden = false
        ruler.showsNumbers = false
        textView.textStorage?.setAttributedString(NSAttributedString())
        configureColumns()
        if kind == .lines { startIndexing() }
        rowsTable.reloadData()
        window?.makeFirstResponder(rowsTable)
    }

    private func configureColumns() {
        for column in rowsTable.tableColumns { rowsTable.removeTableColumn(column) }
        let font = SourceStyle.font()
        let digit = ("0" as NSString).size(withAttributes: [.font: font]).width
        func add(_ identifier: String, _ characters: Int) {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.width = ceil(CGFloat(characters) * digit) + 4
            column.resizingMask = []
            rowsTable.addTableColumn(column)
        }
        switch rows {
        case .hex:
            add("offset", HexDump.offsetDigits(forSize: fileSize))
            add("hex", HexDump.bytesPerRow * 3)
            add("text", HexDump.bytesPerRow)
        case .lines:
            add("number", max(4, String(max(1, lineIndex.lineCount)).count))
            add("text", 400)
            rowsTable.tableColumns.first?.isHidden = !Preferences.shared.viewerLineNumbers
        }
        rowsTable.rowHeight = ceil(font.ascender - font.descender + font.leading) + 2
    }

    private func startIndexing() {
        indexing?.stop()
        let flag = StopFlag()
        indexing = flag
        lineIndex = LineIndex()
        message = L("Lettura delle righe…")
        let url = self.url
        Task.detached(priority: .userInitiated) {
            let index = (try? LineIndex.build(for: url, shouldStop: { flag.isStopped })) ?? LineIndex()
            await MainActor.run { [weak self] in
                guard let self, !flag.isStopped else { return }
                self.indexing = nil
                self.lineIndex = index
                self.message = nil
                self.configureColumns()
                self.rowsTable.reloadData()
                self.updateStatus()
                if self.followBox.state == .on { self.scrollToEnd() }
                if let line = self.pendingLine {
                    self.pendingLine = nil
                    self.select(row: line - 1)
                }
            }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        switch rows {
        case .hex: return Int((fileSize + Int64(HexDump.bytesPerRow) - 1) / Int64(HexDump.bytesPerRow))
        case .lines: return indexing == nil ? lineIndex.lineCount : 0
        }
    }

    private func rowText(_ row: Int, column: String) -> String {
        switch rows {
        case .hex:
            let start = Int64(row) * Int64(HexDump.bytesPerRow)
            let bytes = reader?.bytes(start..<min(fileSize, start + Int64(HexDump.bytesPerRow))) ?? Data()
            let parts = HexDump.row([UInt8](bytes), offset: start, offsetDigits: HexDump.offsetDigits(forSize: fileSize))
            switch column {
            case "offset": return parts.offset
            case "hex": return parts.hex
            default: return parts.text
            }
        case .lines:
            guard row < lineIndex.lineCount else { return "" }
            if column == "number" { return String(row + 1) }
            let range = lineIndex.range(ofLine: row)
            let end = min(range.upperBound, range.lowerBound + Int64(Self.longestRowLine * 4))
            var text = lineText(reader?.bytes(range.lowerBound..<end) ?? Data(), encoding: encoding)
            if text.count > Self.longestRowLine || end < range.upperBound {
                text = String(text.prefix(Self.longestRowLine)) + " …"
            }
            return text
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier else { return nil }
        let field: NSTextField
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            field = reused
        } else {
            field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.lineBreakMode = .byClipping
            field.cell?.truncatesLastVisibleLine = false
        }
        field.font = SourceStyle.font()
        let number = identifier.rawValue == "number" || identifier.rawValue == "offset"
        field.textColor = number ? .secondaryLabelColor : .textColor
        field.alignment = identifier.rawValue == "number" ? .right : .left
        field.stringValue = rowText(row, column: identifier.rawValue)
        return field
    }

    private func selectedRowsText() -> String? {
        let columns = rowsTable.tableColumns.filter { !$0.isHidden && $0.identifier.rawValue != "number" }
        return rowsTable.selectedRowIndexes.map { row in
            columns.map { rowText(row, column: $0.identifier.rawValue) }.joined(separator: "  ")
        }.joined(separator: "\n")
    }

    // MARK: - Following

    private func setFollowing(_ on: Bool) {
        followTimer?.invalidate()
        followTimer = nil
        guard on else { return }
        followTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkGrowth() }
        }
        checkGrowth()
        scrollToEnd()
    }

    /// Shows what was added to the file since it was read. A file that was
    /// replaced (a log rotated) or cut short is read again.
    private func checkGrowth() {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let identity = (attributes[.systemFileNumber] as? NSNumber)?.intValue
        if identity != fileIdentity || size < fileSize {
            reload()
            scrollToEnd()
            return
        }
        guard size > fileSize else { return }
        let old = fileSize
        fileSize = size
        reader?.forget(from: old)
        if showsText {
            guard mode == .text else { return }
            if size > Self.textLimit, encoding.hasSingleByteNewline {
                display()
            } else {
                appendText()
            }
        } else if rows == .lines {
            guard indexing == nil else { return }
            reader?.forget(from: lineIndex.length)
            lineIndex.add(reader?.bytes(lineIndex.length..<size) ?? Data())
            rowsTable.reloadData()
        } else {
            rowsTable.reloadData()
        }
        updateStatus()
        scrollToEnd()
    }

    private func appendText() {
        guard let storage = textView.textStorage else { return }
        let added = reader?.bytes(loadedBytes..<fileSize) ?? Data()
        loadedBytes = fileSize
        let bytes = pendingBytes + added
        let complete = TextSniffer.completePrefixLength(bytes, encoding: encoding)
        pendingBytes = bytes.subdata(in: complete..<bytes.count)
        guard complete > 0 else { return }
        let text = TextSniffer.decode(bytes.prefix(complete), as: encoding)
        storage.append(NSAttributedString(string: text, attributes: SourceStyle.attributes(font: SourceStyle.font())))
        ruler.refresh()
        highlight()
    }

    private func scrollToEnd() {
        guard followBox.state == .on else { return }
        if showsText {
            textView.scrollToEndOfDocument(nil)
        } else if rowsTable.numberOfRows > 0 {
            rowsTable.scrollRowToVisible(rowsTable.numberOfRows - 1)
        }
    }

    // MARK: - Controls

    private func updateControls() {
        modeControl.selectedSegment = mode.rawValue
        modeControl.setEnabled(formatKind != nil, forSegment: Mode.formatted.rawValue)
        encodingPopUp.removeAllItems()
        encodingPopUp.addItem(withTitle: L("Automatica (%@)", detectedEncoding.name))
        for encoding in TextEncoding.allCases { encodingPopUp.addItem(withTitle: encoding.name) }
        if let chosenEncoding, let index = TextEncoding.allCases.firstIndex(of: chosenEncoding) {
            encodingPopUp.selectItem(at: index + 1)
        } else {
            encodingPopUp.selectItem(at: 0)
        }
        encodingPopUp.isEnabled = mode == .text
        let textMode = showsText
        coloursBox.isEnabled = textMode && !showsMarkdown
        wrapBox.isEnabled = textMode && !showsMarkdown
        numbersBox.isEnabled = mode != .hex && !showsMarkdown
        followBox.isEnabled = mode != .formatted
    }

    private func updateStatus() {
        var parts: [String] = []
        let formatter = Preferences.shared.formatter
        if showsText {
            parts.append(L("Righe: %@", formatter.decimalNumber(Double(ruler.lineCount), maxDecimals: 0)))
        } else if rows == .lines, indexing == nil {
            parts.append(L("Righe: %@", formatter.decimalNumber(Double(lineIndex.lineCount), maxDecimals: 0)))
        }
        parts.append(Format.bytes(fileSize))
        if mode != .hex {
            parts.append(mode == .formatted ? "UTF-8" : encoding.name)
            if showsText, mode == .text, !lineEnding.name.isEmpty { parts.append(lineEnding.name) }
            if let shownLanguage, showsText { parts.append(shownLanguage.name) }
        }
        if showsText, truncated, mode == .text { parts.append(L("mostrati i primi %@", Format.bytes(Self.textLimit))) }
        if !showsText, rows == .lines { parts.append(L("file grande: mostrato una riga alla volta")) }
        if let message { parts.append(message) }
        statusLabel.stringValue = parts.joined(separator: "  ·  ")
    }

    private func applyPreferences() {
        let preferences = Preferences.shared
        coloursBox.state = preferences.viewerColours ? .on : .off
        numbersBox.state = preferences.viewerLineNumbers ? .on : .off
        wrapBox.state = preferences.viewerWraps ? .on : .off
        ruler.showsNumbers = preferences.viewerLineNumbers && showsText
        SourceStyle.setWraps(preferences.viewerWraps, textView, in: textScroll)
    }

    @objc private func preferencesChanged(_ notification: Notification) {
        let colours = coloursBox.state == .on
        applyPreferences()
        // Markdown is laid out again, in the new size.
        if showsMarkdown {
            ruler.showsNumbers = false
            SourceStyle.setWraps(true, textView, in: textScroll)
            if markdownSize != Preferences.shared.viewerFontSize { display() }
            return
        }
        let font = SourceStyle.font()
        if let storage = textView.textStorage, storage.length > 0, textView.font != font {
            let attributes = SourceStyle.attributes(font: font)
            storage.addAttributes([.font: font, .paragraphStyle: attributes[.paragraphStyle]!],
                                  range: NSRange(location: 0, length: storage.length))
            textView.font = font
            ruler.font = .monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 2), weight: .regular)
        }
        if colours != Preferences.shared.viewerColours { highlight() }
        if !showsText {
            configureColumns()
            rowsTable.reloadData()
        }
        ruler.needsDisplay = true
    }

    @objc private func modeChosen(_ sender: Any?) {
        setMode(Mode(rawValue: modeControl.selectedSegment) ?? .text)
    }

    private func setMode(_ new: Mode) {
        guard new != mode, new != .formatted || formatKind != nil else {
            updateControls()
            return
        }
        mode = new
        formattedByDefault = false
        message = nil
        if new == .formatted, followBox.state == .on {
            followBox.state = .off
            setFollowing(false)
        }
        display()
    }

    @objc private func encodingChosen(_ sender: Any?) {
        let index = encodingPopUp.indexOfSelectedItem
        chosenEncoding = index <= 0 ? nil : TextEncoding.allCases[index - 1]
        display()
    }

    @objc private func coloursChanged(_ sender: Any?) {
        Preferences.shared.viewerColours = coloursBox.state == .on
    }

    @objc private func numbersChanged(_ sender: Any?) {
        Preferences.shared.viewerLineNumbers = numbersBox.state == .on
    }

    @objc private func wrapChanged(_ sender: Any?) {
        Preferences.shared.viewerWraps = wrapBox.state == .on
    }

    @objc private func followChanged(_ sender: Any?) {
        setFollowing(followBox.state == .on)
    }

    // MARK: - Keys

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.function, .numericPad, .capsLock])
        if event.keyCode == Key.f3, flags.isEmpty {
            window?.performClose(nil)
            return true
        }
        if event.keyCode == Key.f4, flags.isEmpty {
            EditorLauncher.open([url], line: currentLine())
            return true
        }
        guard flags == .command || flags == [.command, .shift] else { return false }
        let shift = flags.contains(.shift)
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "w" where !shift: window?.performClose(nil)
        case "1" where !shift: setMode(.text)
        case "2" where !shift: setMode(.hex)
        case "3" where !shift: setMode(.formatted)
        case "f" where !shift: find()
        case "g": findAgain(backwards: shift)
        case "l" where !shift: goTo()
        case "r" where !shift: reload()
        case "=", "+": changeFontSize(by: 1)
        case "-" where !shift: changeFontSize(by: -1)
        case "0" where !shift: Preferences.shared.viewerFontSize = Preferences.defaultViewerFontSize
        default: return false
        }
        return true
    }

    /// The line the reader is at, from 1: where the selection is, else the
    /// first one on screen. Nil in hexadecimal and laid out, whose rows are
    /// not lines of the file.
    /// The right click on the text: the click becomes the place the
    /// items work from, unless it falls inside what is selected.
    /// The links of a Markdown document lead to its headings and to the
    /// files beside it.
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let link = link as? URL else { return false }
        return MarkdownStyle.follow(link, from: url, in: textView)
    }

    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        let selection = view.selectedRange()
        if charIndex != NSNotFound, !NSLocationInRange(charIndex, selection) || selection.length == 0 {
            view.setSelectedRange(NSRange(location: min(charIndex, (view.string as NSString).length), length: 0))
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        contextItems().forEach(menu.addItem)
        return menu
    }

    /// The editor and the path at the line, Go to Line, Find.
    private func contextItems() -> [NSMenuItem] {
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        let hasLines = currentLine() != nil
        return [
            add(hasLines ? L("Apri nell'editor a questa riga") : L("Apri nell'editor"), #selector(openInEditorFromMenu(_:))),
            hasLines ? add(L("Copia percorso e riga"), #selector(copyPathAndLine(_:))) : add(L("Copia percorso"), #selector(copyPathAndLine(_:))),
            .separator(),
            add(L("Vai alla riga…"), #selector(goToFromMenu(_:))),
            add(L("Cerca…"), #selector(findFromMenu(_:))),
        ]
    }

    @objc private func openInEditorFromMenu(_ sender: Any?) {
        EditorLauncher.open([url], line: currentLine())
    }

    @objc private func copyPathAndLine(_ sender: Any?) {
        copyToClipboard(currentLine().map { "\(displayPath):\($0)" } ?? displayPath)
    }

    @objc private func goToFromMenu(_ sender: Any?) { goTo() }
    @objc private func findFromMenu(_ sender: Any?) { find() }

    #if DEBUG
    var debugContextMenu: String {
        contextItems().filter { !$0.isSeparatorItem }.map { "  " + $0.title }.joined(separator: "\n")
    }
    #endif

    func currentLine() -> Int? {
        switch mode {
        case .hex, .formatted:
            return nil
        case .text where showsText:
            let selection = textView.selectedRange()
            var location = selection.location
            if selection.length == 0, location == 0, let layout = textView.layoutManager, let container = textView.textContainer {
                let glyphs = layout.glyphRange(forBoundingRect: textView.visibleRect, in: container)
                location = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil).location
            }
            return ruler.line(containing: location) + 1
        case .text:
            let row = rowsTable.selectedRow >= 0 ? rowsTable.selectedRow : rowsTable.rows(in: rowsTable.visibleRect).location
            return row + 1
        }
    }

    private func changeFontSize(by step: CGFloat) {
        let size = Preferences.shared.viewerFontSize + step
        guard Preferences.viewerFontSizes.contains(size) else {
            NSSound.beep()
            return
        }
        Preferences.shared.viewerFontSize = size
    }

    private func finderAction(_ action: NSTextFinder.Action) {
        let item = NSMenuItem()
        item.tag = action.rawValue
        textView.performTextFinderAction(item)
    }

    private func find() {
        if showsText {
            finderAction(.showFindInterface)
            return
        }
        guard let text = Prompt.text(
            title: L("Cerca"), message: L("Testo da cercare:"), defaultValue: lastSearch, okTitle: L("Cerca")),
            !text.isEmpty else { return }
        lastSearch = text
        searchRows(from: firstSelectedOffset())
    }

    private func findAgain(backwards: Bool) {
        if showsText {
            finderAction(backwards ? .previousMatch : .nextMatch)
            return
        }
        guard !backwards, !lastSearch.isEmpty else {
            NSSound.beep()
            return
        }
        let row = rowsTable.selectedRow
        let next = row < 0 ? 0 : offset(ofRow: row + 1)
        searchRows(from: next)
    }

    private func offset(ofRow row: Int) -> Int64 {
        switch rows {
        case .hex: return Int64(row) * Int64(HexDump.bytesPerRow)
        case .lines: return row < lineIndex.starts.count ? lineIndex.starts[row] : fileSize
        }
    }

    private func firstSelectedOffset() -> Int64 {
        let row = rowsTable.selectedRow
        return row < 0 ? 0 : offset(ofRow: row)
    }

    /// Looks for the text in the bytes of the file from `start` on, ignoring
    /// the case of plain letters, and goes back to the top once.
    private func searchRows(from start: Int64) {
        searching?.stop()
        let flag = StopFlag()
        searching = flag
        let needle = Data((lastSearch.data(using: encoding.stringEncoding) ?? Data(lastSearch.utf8)).map(Self.lowercased))
        let url = self.url
        message = L("Ricerca…")
        updateStatus()
        Task.detached(priority: .userInitiated) {
            var found = Self.search(needle, in: url, from: start, stop: flag)
            if found == nil, start > 0, !flag.isStopped { found = Self.search(needle, in: url, from: 0, stop: flag) }
            let result = found
            await MainActor.run { [weak self] in
                guard let self, !flag.isStopped else { return }
                self.searching = nil
                if let found = result {
                    self.message = nil
                    let row = self.rows == .hex ? Int(found / Int64(HexDump.bytesPerRow)) : self.lineIndex.line(containing: found)
                    self.select(row: row)
                } else {
                    self.message = L("«%@» non trovato", self.lastSearch)
                    NSSound.beep()
                }
                self.updateStatus()
            }
        }
    }

    nonisolated private static func lowercased(_ byte: UInt8) -> UInt8 {
        byte >= 65 && byte <= 90 ? byte + 32 : byte
    }

    nonisolated private static func search(_ needle: Data, in url: URL, from start: Int64, stop: StopFlag) -> Int64? {
        guard !needle.isEmpty, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: UInt64(start))) != nil else { return nil }
        var base = start
        var carry = Data()
        while !stop.isStopped, let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            let bytes = carry + Data(chunk.map(lowercased))
            if let range = bytes.range(of: needle) {
                return base - Int64(carry.count) + Int64(range.lowerBound)
            }
            // A fresh Data: a slice would keep the indexes of `bytes`.
            carry = Data(bytes.suffix(needle.count - 1))
            base += Int64(chunk.count)
        }
        return nil
    }

    private func select(row: Int) {
        guard row >= 0, row < rowsTable.numberOfRows else { return }
        rowsTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        rowsTable.scrollRowToVisible(min(rowsTable.numberOfRows - 1, row + 5))
        rowsTable.scrollRowToVisible(max(0, row - 5))
        rowsTable.scrollRowToVisible(row)
    }

    private func goTo() {
        if mode == .hex {
            guard let answer = Prompt.text(
                title: L("Vai all'offset"), message: L("Offset in esadecimale:"), defaultValue: "", okTitle: L("Vai")) else { return }
            var digits = answer.trimmingCharacters(in: .whitespaces).lowercased()
            if digits.hasPrefix("0x") { digits.removeFirst(2) }
            guard let offset = Int64(digits, radix: 16), offset >= 0, offset < max(1, fileSize) else {
                NSSound.beep()
                return
            }
            select(row: Int(offset / Int64(HexDump.bytesPerRow)))
            return
        }
        let count = showsText ? ruler.lineCount : lineIndex.lineCount
        guard count > 0, let answer = Prompt.text(
            title: L("Vai alla riga"), message: L("Numero della riga, da 1 a %@:", String(count)),
            defaultValue: "", okTitle: L("Vai")),
            let number = Int(answer.trimmingCharacters(in: .whitespaces)), number >= 1, number <= count else { return }
        reveal(line: number)
    }

    /// Selects a line, from 1, and brings it into view. In a large file
    /// whose lines are still being found, as soon as they are.
    func reveal(line number: Int) {
        guard mode == .text else { return }
        if showsText {
            guard number >= 1, number <= ruler.lineCount else { return }
            let start = ruler.starts[number - 1]
            let end = number < ruler.starts.count ? ruler.starts[number] : (textView.string as NSString).length
            let range = NSRange(location: start, length: max(0, end - start))
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
            textView.showFindIndicator(for: range)
            window?.makeFirstResponder(textView)
        } else if indexing != nil {
            pendingLine = number
        } else {
            select(row: number - 1)
        }
    }

    // MARK: - Window

    /// Runs when the window closes.
    private var onClose: (() -> Void)?

    func windowWillClose(_ notification: Notification) {
        onClose?()
        onClose = nil
        setFollowing(false)
        indexing?.stop()
        searching?.stop()
        if let frame = window?.frame { UserDefaults.standard.set(NSStringFromRect(frame), forKey: Self.frameKey) }
        NotificationCenter.default.removeObserver(self)
        Self.open.removeAll { $0 === self }
    }

    #if DEBUG
    /// For the snapshot debug aid: `viewerMode:1` shows the hexadecimal view.
    func debugSetMode(_ raw: Int) {
        if let mode = Mode(rawValue: raw) { setMode(mode) }
    }

    /// `viewerFollow:` turns following on; `viewerFind:` asks for a text
    /// (answered from `BIFORA_ANSWERS`) and looks for it.
    func debugFollow() {
        followBox.state = .on
        setFollowing(true)
    }

    func debugFind() { find() }

    /// `viewerEdit:` does what F4 does: the file in the editor, at the line.
    func debugEdit() {
        EditorLauncher.open([url], line: currentLine())
        FileHandle.standardError.write(Data("editor line: \(currentLine().map(String.init) ?? "none")\n".utf8))
    }

    /// `viewerLine:30` selects that line, as Go to Line does.
    func debugSelectLine(_ number: Int) { reveal(line: number) }

    /// `viewerLink:notes.md#part` follows that link, as a click on it does.
    func debugFollowLink(_ link: String) {
        let followed = URL(string: link).map { textView(textView, clickedOnLink: $0, at: 0) } ?? false
        let pictures = textView.textStorage?.string.filter { $0 == "\u{FFFC}" }.count ?? 0
        FileHandle.standardError.write(Data("link \(link): \(followed ? "followed" : "left to the system"), at \(Int(textScroll.contentView.bounds.minX)),\(Int(textScroll.contentView.bounds.minY)), wider by \(Int(textView.frame.width - textScroll.contentSize.width)), pictures \(pictures)\n".utf8))
    }

    var debugStatus: String {
        var status = statusLabel.stringValue
        if !showsText { status += "  [row \(rowsTable.selectedRow + 1)]" }
        if showsText { status += "  [last line: \(textView.string.split(separator: "\n").last ?? "")]" }
        return status
    }
    #endif
}
