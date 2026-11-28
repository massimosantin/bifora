import AppKit
import BiforaCore

/// Fonts and colours of source text, in the viewer and in the comparison
/// of files.
@MainActor
enum SourceStyle {
    static func font() -> NSFont {
        .monospacedSystemFont(ofSize: Preferences.shared.viewerFontSize, weight: .regular)
    }

    /// Text in `font`, with tab stops every four characters.
    static func attributes(font: NSFont) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        let space = (" " as NSString).size(withAttributes: [.font: font]).width
        paragraph.tabStops = []
        paragraph.defaultTabInterval = space * 4
        return [.font: font, .foregroundColor: NSColor.textColor, .paragraphStyle: paragraph]
    }

    static func color(_ kind: SyntaxKind) -> NSColor {
        switch kind {
        case .comment: return .systemGreen
        case .string: return .systemRed
        case .number: return .systemBlue
        case .keyword: return .systemPink
        case .preprocessor: return .systemOrange
        case .tag: return .systemBlue
        case .attribute: return .systemTeal
        case .heading: return .systemPurple
        case .added: return .systemGreen
        case .removed: return .systemRed
        }
    }

    /// Colours the text with `tokens`, after taking away earlier colours.
    static func apply(_ tokens: [SyntaxToken], to storage: NSTextStorage) {
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: NSColor.textColor, range: whole)
        for token in tokens where NSMaxRange(token.range) <= storage.length {
            storage.addAttribute(.foregroundColor, value: color(token.kind), range: token.range)
        }
        storage.endEditing()
    }

    /// A text view that shows text as it is: not editable, no smart
    /// quotes or links, laid out only where it is seen so that long files
    /// open at once.
    static func makeTextView() -> NSTextView {
        let textView = NSTextView(usingTextLayoutManager: false)
        configure(textView)
        return textView
    }

    /// Sets up a text view (made with `usingTextLayoutManager: false`) as
    /// `makeTextView` does.
    static func configure(_ textView: NSTextView) {
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticLinkDetectionEnabled = false
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.backgroundColor = .textBackgroundColor
        textView.layoutManager?.allowsNonContiguousLayout = true
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
    }

    /// Lines are wrapped at the width of the view, or run on to the right.
    static func setWraps(_ wraps: Bool, _ textView: NSTextView, in scroll: NSScrollView) {
        guard let container = textView.textContainer else { return }
        scroll.hasHorizontalScroller = !wraps
        textView.isHorizontallyResizable = !wraps
        container.widthTracksTextView = wraps
        if wraps {
            textView.autoresizingMask = [.width]
            textView.setFrameSize(NSSize(width: scroll.contentSize.width, height: textView.frame.height))
            container.containerSize = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        } else {
            textView.autoresizingMask = []
            container.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
        textView.sizeToFit()
    }
}

/// The numbers of the lines, in a column beside a text view.
///
/// A view of its own, laid out next to the scroll view, and not an
/// `NSRulerView`: on recent macOS a vertical ruler keeps the text view and
/// even the controls elsewhere in the window from being drawn at all.
final class LineNumberGutter: NSView {
    private weak var textView: NSTextView?
    /// Where each line starts, in UTF-16 units.
    private(set) var starts: [Int] = [0]
    /// The number shown beside each line, nil for none (a gap in a
    /// comparison). Without labels the lines are numbered from 1.
    var labels: [Int?]? {
        didSet {
            updateWidth()
            needsDisplay = true
        }
    }
    var font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular) {
        didSet {
            updateWidth()
            needsDisplay = true
        }
    }
    /// False hides the column; the text then takes its place.
    var showsNumbers = true {
        didSet {
            isHidden = !showsNumbers
            updateWidth()
        }
    }
    private var widthConstraint: NSLayoutConstraint!

    init(textView: NSTextView, in scroll: NSScrollView) {
        self.textView = textView
        super.init(frame: .zero)
        // Since macOS 14 a view draws outside its bounds unless told not to,
        // and the area to draw can be larger than the view: the background
        // filled there would cover the views around.
        clipsToBounds = true
        translatesAutoresizingMaskIntoConstraints = false
        widthConstraint = widthAnchor.constraint(equalToConstant: 32)
        widthConstraint.isActive = true
        scroll.contentView.postsBoundsChangedNotifications = true
        textView.postsFrameChangedNotifications = true
        // Scrolling, and the text laid out again, move the lines.
        NotificationCenter.default.addObserver(
            self, selector: #selector(moved(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(
            self, selector: #selector(moved(_:)), name: NSView.frameDidChangeNotification, object: textView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    @objc private func moved(_ notification: Notification) {
        needsDisplay = true
    }

    /// The number of lines of the text, a final newline aside.
    var lineCount: Int {
        let length = (textView?.string as NSString?)?.length ?? 0
        guard length > 0 else { return 0 }
        return starts.last == length ? starts.count - 1 : starts.count
    }

    /// Reads where the lines start; call after changing the text.
    func refresh() {
        let units = textView?.string.utf16 ?? "".utf16
        var starts = [0]
        starts.reserveCapacity(units.count / 40)
        var index = 0
        var previous: UInt16 = 0
        for unit in units {
            if previous == 13, unit != 10 { starts.append(index) } // a CR alone ends a line
            if unit == 10 { starts.append(index + 1) }
            previous = unit
            index += 1
        }
        if previous == 13 { starts.append(index) }
        self.starts = starts
        updateWidth()
        needsDisplay = true
    }

    /// The line a character is on, from 0.
    func line(containing location: Int) -> Int {
        var low = 0, high = starts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= location { low = middle } else { high = middle - 1 }
        }
        return low
    }

    private func updateWidth() {
        guard showsNumbers else {
            widthConstraint.constant = 0
            return
        }
        let largest = labels.map { $0.compactMap { $0 }.max() ?? 0 } ?? lineCount
        let digits = String(max(largest, 99)).count
        let width = ("8" as NSString).size(withAttributes: [.font: font]).width
        let thickness = ceil(CGFloat(digits) * width + 14)
        if abs(widthConstraint.constant - thickness) > 0.5 { widthConstraint.constant = thickness }
    }

    override func draw(_ dirtyRect: NSRect) {
        let area = dirtyRect.intersection(bounds)
        NSColor.textBackgroundColor.setFill()
        area.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: area.minY, width: 1, height: area.height).fill()
        guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return }
        let length = (textView.string as NSString).length
        guard length > 0 else { return }
        let glyphs = layout.glyphRange(forBoundingRect: textView.visibleRect, in: container)
        let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        let originY = textView.textContainerOrigin.y
        var line = self.line(containing: characters.location)
        while line < starts.count {
            let start = starts[line]
            if start >= length || start > NSMaxRange(characters) { break }
            let fragment = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: start), effectiveRange: nil)
            let label: Int? = labels.map { line < $0.count ? $0[line] : nil } ?? line + 1
            if let label {
                let y = convert(NSPoint(x: 0, y: fragment.minY + originY), from: textView).y
                let text = String(label) as NSString
                let size = text.size(withAttributes: attributes)
                let lineHeight = min(fragment.height, layout.defaultLineHeight(for: textView.font ?? font))
                text.draw(at: NSPoint(x: bounds.width - size.width - 6, y: y + (lineHeight - size.height) / 2),
                          withAttributes: attributes)
            }
            line += 1
        }
    }
}

/// Reads pieces of a file, keeping the last ones read, for the lists that
/// show a file a row at a time.
final class FileReader {
    static let pageSize: Int64 = 64 * 1024
    private let handle: FileHandle
    private var pages: [Int64: Data] = [:]
    private var order: [Int64] = []

    init?(url: URL) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        self.handle = handle
    }

    deinit { try? handle.close() }

    private func page(at start: Int64) -> Data {
        if let page = pages[start] { return page }
        guard (try? handle.seek(toOffset: UInt64(start))) != nil,
              let data = try? handle.read(upToCount: Int(Self.pageSize)) else { return Data() }
        pages[start] = data
        order.append(start)
        if order.count > 64 { pages[order.removeFirst()] = nil }
        return data
    }

    /// The bytes in `range`, fewer where the file ends first.
    func bytes(_ range: Range<Int64>) -> Data {
        var result = Data()
        var start = range.lowerBound / Self.pageSize * Self.pageSize
        while start < range.upperBound {
            let page = self.page(at: start)
            guard !page.isEmpty else { break }
            let from = Int(max(range.lowerBound, start) - start)
            let to = Int(min(range.upperBound, start + Int64(page.count)) - start)
            if from < to { result.append(page.subdata(in: from..<to)) }
            if page.count < Int(Self.pageSize) { break }
            start += Self.pageSize
        }
        return result
    }

    /// Forgets what was read at `offset` and after: the file has grown or changed there.
    func forget(from offset: Int64) {
        for start in pages.keys where start + Self.pageSize > offset { pages[start] = nil }
        order.removeAll { pages[$0] == nil }
    }
}

/// A list of rows read from a file as they come into view.
final class RowsTableView: NSTableView {
    /// The text of the selected rows, for Copy.
    var selectedText: (() -> String?)?

    @objc func copy(_ sender: Any?) {
        guard let text = selectedText?(), !text.isEmpty else {
            NSSound.beep()
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// The right click on the rows of a table: the clicked row is selected,
/// then the menu is made for it. Outside the rows there is none.
@MainActor
final class RowMenu: NSMenu, NSMenuDelegate {
    private weak var table: NSTableView?
    private let build: (Int) -> [NSMenuItem]

    init(table: NSTableView, build: @escaping (Int) -> [NSMenuItem]) {
        self.table = table
        self.build = build
        super.init(title: "")
        delegate = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        removeAllItems()
        guard let table, table.clickedRow >= 0 else { return }
        if !table.selectedRowIndexes.contains(table.clickedRow) {
            table.selectRowIndexes(IndexSet(integer: table.clickedRow), byExtendingSelection: false)
        }
        build(table.clickedRow).forEach(addItem)
    }

    #if DEBUG
    /// The items for a row, as the menu would show them.
    func debugItems(row: Int) -> String {
        build(row).filter { !$0.isSeparatorItem }.map { "  " + $0.title }.joined(separator: "\n")
    }
    #endif
}

/// Copies a text to the clipboard.
@MainActor
func copyToClipboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// A flag a background job looks at to know it should stop.
final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    var isStopped: Bool { lock.withLock { stopped } }
    func stop() { lock.withLock { stopped = true } }
}
