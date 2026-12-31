import AppKit
import BiforaCore
import Quartz
import UniformTypeIdentifiers

/// The quick view (Ctrl+Q): the other panel shows the file under the
/// cursor of the active one, and follows it. Text in the style of Bifora's
/// viewer, with colours and line numbers; JSON, property lists and Markdown
/// laid out; everything else, folders included, through Quick Look.
@MainActor
final class QuickViewView: NSView, NSTextViewDelegate {
    /// Texts are read up to this size; larger ones show their beginning.
    nonisolated static let textLimit = 1 << 20
    /// Texts up to this size are coloured.
    nonisolated static let colourLimit = 512 * 1024

    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let textScroll = NSScrollView()
    private let textView = SourceStyle.makeTextView()
    private let gutter: LineNumberGutter
    /// Text or laid out, for the files that can be shown both ways.
    private let formatControl = NSSegmentedControl()
    private var titleToEdge: NSLayoutConstraint!
    private var titleToControl: NSLayoutConstraint!
    private var quickLook: QLPreviewView?
    private var token = 0
    private(set) var shownURL: URL?

    #if DEBUG
    private(set) var debugMode = "empty"
    #endif

    override init(frame: NSRect) {
        gutter = LineNumberGutter(textView: textView, in: textScroll)
        super.init(frame: frame)
        wantsLayer = true
        titleLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byTruncatingHead
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center
        messageLabel.preferredMaxLayoutWidth = 200
        // The width of the side is the split's to decide, not the labels'.
        for label in [titleLabel, detailLabel, messageLabel] {
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        textScroll.hasVerticalScroller = true
        textScroll.hasHorizontalScroller = true
        textScroll.autohidesScrollers = true
        textScroll.borderType = .noBorder
        textScroll.documentView = textView
        textView.delegate = self
        textView.frame = NSRect(origin: .zero, size: textScroll.contentSize)
        SourceStyle.setWraps(Preferences.shared.viewerWraps, textView, in: textScroll)

        formatControl.segmentCount = 2
        formatControl.setLabel(L("Testo"), forSegment: 0)
        formatControl.setLabel(L("Formattato"), forSegment: 1)
        formatControl.trackingMode = .selectOne
        formatControl.controlSize = .small
        // The keys stay with the list the cursor is in.
        formatControl.refusesFirstResponder = true
        formatControl.target = self
        formatControl.action = #selector(formatChosen(_:))
        formatControl.setContentHuggingPriority(.required, for: .horizontal)

        for view in [titleLabel, detailLabel, formatControl, textScroll, gutter, messageLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            titleLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 18),
            formatControl.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            formatControl.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            gutter.topAnchor.constraint(equalTo: textScroll.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: textScroll.bottomAnchor),
            gutter.leadingAnchor.constraint(equalTo: leadingAnchor),
            textScroll.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 6),
            textScroll.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            textScroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            textScroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 30),
            messageLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -30),
        ])
        titleToEdge = titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        titleToControl = titleLabel.trailingAnchor.constraint(equalTo: formatControl.leadingAnchor, constant: -8)
        setFormatControl(visible: false)
        show(nil, reason: L("Nessun file sotto il cursore"))
        for name in [Preferences.viewerDidChange, AppTheme.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(styleChanged(_:)), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
    }

    /// The fonts, the colours or how files are shown changed.
    @objc private func styleChanged(_ notification: Notification) {
        if let shownURL { show(shownURL) }
    }

    @objc private func formatChosen(_ sender: Any?) {
        Preferences.shared.quickViewFormatted = formatControl.selectedSegment == 1
    }

    private func setFormatControl(visible: Bool) {
        formatControl.isHidden = !visible
        formatControl.selectedSegment = Preferences.shared.quickViewFormatted ? 1 : 0
        titleToEdge.isActive = !visible
        titleToControl.isActive = visible
    }

    /// Shows a file, or says why there is nothing to show.
    func show(_ url: URL?, reason: String? = nil) {
        token += 1
        shownURL = url
        guard let url else {
            setMode(.message)
            setFormatControl(visible: false)
            titleLabel.stringValue = ""
            detailLabel.stringValue = ""
            messageLabel.stringValue = reason ?? ""
            return
        }
        titleLabel.stringValue = url.lastPathComponent
        detailLabel.stringValue = (url.deletingLastPathComponent().shownPath as NSString).abbreviatingWithTildeInPath
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            show(nil, reason: L("Il file non c'è più"))
            return
        }
        if isDirectory.boolValue {
            setFormatControl(visible: false)
            showQuickLook(url)
            return
        }
        // Read away from the main thread: a slow disk must not stop the cursor.
        let current = token
        let formatted = Preferences.shared.quickViewFormatted
        let colours = Preferences.shared.viewerColours
        DispatchQueue.global(qos: .userInitiated).async {
            let content = Self.read(url, formatted: formatted, colours: colours)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.token == current else { return }
                self.setFormatControl(visible: content.hasTwoForms)
                switch content.form {
                case .text(let text, let tokens):
                    self.showText(text, tokens: tokens)
                case .markdown(let blocks):
                    self.showMarkdown(blocks)
                case .quickLook:
                    self.showQuickLook(url)
                }
                var detail = [(url.deletingLastPathComponent().shownPath as NSString).abbreviatingWithTildeInPath]
                if let size = content.size { detail.append(Format.bytes(Int64(size))) }
                if content.cut { detail.append(L("mostrato il primo MB")) }
                self.detailLabel.stringValue = detail.joined(separator: "  ·  ")
            }
        }
    }

    /// What there is to show of a file.
    private struct Content: Sendable {
        enum Form: Sendable {
            case text(String, [SyntaxToken])
            case markdown([MarkdownBlock])
            case quickLook
        }

        var form: Form
        var size: Int?
        var cut = false
        /// It can be shown as it is written and laid out.
        var hasTwoForms = false
    }

    /// The beginning of a file: as text, or laid out when it has such a form
    /// and is read whole; what is not text is for Quick Look.
    nonisolated private static func read(_ url: URL, formatted: Bool, colours: Bool) -> Content {
        let name = url.lastPathComponent
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Content(form: .quickLook) }
        defer { try? handle.close() }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let data = (try? handle.read(upToCount: textLimit)) ?? Data()
        let cut = size > data.count
        func tokens(_ text: String, _ language: SyntaxLanguage?) -> [SyntaxToken] {
            guard colours, text.utf8.count <= colourLimit, let language else { return [] }
            return SyntaxHighlighter.tokens(in: text, language: language)
        }

        let kind = cut ? nil : FormattedKind.of(name: name, sample: data.prefix(TextSniffer.sampleSize))
        if TextSniffer.isBinary(data.prefix(TextSniffer.sampleSize)) {
            // Of binary files, only property lists have something to read.
            guard kind == .propertyList, let xml = PrettyFormat.propertyList(data) else { return Content(form: .quickLook) }
            return Content(form: .text(xml, tokens(xml, .markup)), size: size)
        }
        let encoding = TextSniffer.encoding(of: data, isWholeFile: !cut)
        let usable = cut ? data.prefix(TextSniffer.completePrefixLength(data, encoding: encoding)) : data
        let text = TextSniffer.decode(Data(usable), as: encoding)
        let plain = Content.Form.text(text, tokens(text, SyntaxLanguage.forFile(named: name)))

        var laidOut: Content.Form?
        switch kind {
        case .json: laidOut = PrettyFormat.json(text).map { .text($0, tokens($0, .json)) }
        case .propertyList: laidOut = PrettyFormat.propertyList(data).map { .text($0, tokens($0, .markup)) }
        case .markdown: laidOut = .markdown(formatted ? MarkdownDocument.blocks(from: text) : [])
        case nil: break
        }
        // An RTF begins as JSON does, and is none.
        if laidOut == nil, readsAsDocument(name) { laidOut = .quickLook }
        guard let laidOut else { return Content(form: plain, size: size, cut: cut) }
        return Content(form: formatted ? laidOut : plain, size: size, cut: cut && !formatted, hasTwoForms: true)
    }

    /// Text only in how it is written: RTF and SVG, which Quick Look draws.
    nonisolated private static func readsAsDocument(_ name: String) -> Bool {
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else { return false }
        return type.conforms(to: .rtf) || type.conforms(to: .svg)
    }

    private enum Mode { case text, markdown, quickLook, message }

    private func setMode(_ mode: Mode) {
        textScroll.isHidden = mode != .text && mode != .markdown
        gutter.showsNumbers = mode == .text && Preferences.shared.viewerLineNumbers
        messageLabel.isHidden = mode != .message
        if mode != .quickLook {
            quickLook?.removeFromSuperview()
            quickLook = nil
        }
        // Wrapped lines follow the width the numbers leave.
        layoutSubtreeIfNeeded()
        textView.backgroundColor = AppTheme.shared.color(.viewerBackground)
        // Paragraphs to be read wrap, whatever Wrap says for text.
        SourceStyle.setWraps(mode == .markdown || Preferences.shared.viewerWraps, textView, in: textScroll)
        #if DEBUG
        debugMode = switch mode {
        case .text: "text"
        case .markdown: "markdown"
        case .quickLook: "quickLook"
        case .message: "message"
        }
        #endif
    }

    private func showText(_ text: String, tokens: [SyntaxToken]) {
        let font = SourceStyle.font()
        textView.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: SourceStyle.attributes(font: font)))
        if !tokens.isEmpty, let storage = textView.textStorage { SourceStyle.apply(tokens, to: storage) }
        gutter.font = .monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 2), weight: .regular)
        gutter.refresh()
        setMode(.text)
        textView.scroll(.zero)
    }

    /// The links of a Markdown document, as in the viewer.
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let link = link as? URL, let shownURL else { return false }
        return MarkdownStyle.follow(link, from: shownURL, in: textView)
    }

    private func showMarkdown(_ blocks: [MarkdownBlock]) {
        textView.textStorage?.setAttributedString(MarkdownStyle.render(
            blocks, size: Preferences.shared.viewerFontSize, document: shownURL,
            pageWidth: MarkdownStyle.pageWidth(of: textView, in: textScroll)))
        gutter.refresh()
        setMode(.markdown)
        textView.scroll(.zero)
    }

    private func showQuickLook(_ url: URL) {
        setMode(.quickLook)
        let preview = quickLook ?? {
            let view = QLPreviewView(frame: textScroll.frame, style: .normal) ?? QLPreviewView()
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: textScroll.topAnchor),
                view.leadingAnchor.constraint(equalTo: leadingAnchor),
                view.trailingAnchor.constraint(equalTo: trailingAnchor),
                view.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
            quickLook = view
            return view
        }()
        preview.previewItem = url as NSURL
    }

    #if DEBUG
    /// Presses Text (0) or Formatted (1).
    func debugPressFormat(_ segment: Int) {
        guard !formatControl.isHidden else { return }
        formatControl.selectedSegment = segment
        formatControl.sendAction(formatControl.action, to: formatControl.target)
    }

    var debugText: String {
        let first = textView.string.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        return "\(debugMode): \(titleLabel.stringValue)" + (debugMode == "text" || debugMode == "markdown" ? " | \(first) | \(gutter.showsNumbers ? gutter.lineCount : 0) numbers" : "")
            + (formatControl.isHidden ? "" : " | two forms")
            + (debugMode == "message" ? " | \(messageLabel.stringValue)" : "")
    }
    #endif
}

extension PaneController {
    /// Puts a view over the panels of this side, or takes it away (nil).
    func cover(with view: NSView?) {
        coveringView?.removeFromSuperview()
        coveringView = view
        // The panel stays under it, so the side keeps its size.
        guard let view else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        coverContainer.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: coverContainer.topAnchor),
            view.bottomAnchor.constraint(equalTo: coverContainer.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: coverContainer.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: coverContainer.trailingAnchor),
        ])
    }
}

extension MainWindowController {
    /// View → Quick View (Ctrl+Q): the other panel shows the file under the
    /// cursor; again, it goes back to its files.
    @objc func toggleQuickView(_ sender: Any?) {
        if quickViewPane != nil {
            closeQuickView()
            return
        }
        let pane = otherPane
        pane.cover(with: quickView)
        quickViewPane = pane
        updateQuickView()
    }

    func closeQuickView() {
        quickViewPane?.cover(with: nil)
        quickViewPane = nil
        quickView.show(nil)
    }

    /// The file under the cursor of the active panel, when it is a file on
    /// this Mac.
    func updateQuickView() {
        guard quickViewPane != nil else { return }
        let panel = active
        guard let item = panel.cursorItem, !item.isParentEntry else {
            quickView.show(nil, reason: L("Nessun file sotto il cursore"))
            return
        }
        guard panel.archive == nil, !panel.isRemote, !panel.isShowingHistory, item.url.isFileURL else {
            quickView.show(nil, reason: L("L'anteprima mostra i file di questo Mac: apri il file con F3."))
            return
        }
        guard item.url != quickView.shownURL else { return }
        quickView.show(item.url)
    }
}
