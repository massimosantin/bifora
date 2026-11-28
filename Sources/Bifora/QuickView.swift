import AppKit
import BiforaCore
import Quartz

/// The quick view (Ctrl+Q): the other panel shows the file under the
/// cursor of the active one, and follows it. Text in the style of Bifora's
/// viewer, with colours and line numbers; everything else, folders
/// included, through Quick Look.
@MainActor
final class QuickViewView: NSView {
    /// Texts are read up to this size; larger ones show their beginning.
    nonisolated static let textLimit = 1 << 20
    /// Texts up to this size are coloured.
    nonisolated static let colourLimit = 512 * 1024

    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let textScroll = NSScrollView()
    private let textView = SourceStyle.makeTextView()
    private var gutter: LineNumberGutter?
    private var quickLook: QLPreviewView?
    private var token = 0
    private(set) var shownURL: URL?

    #if DEBUG
    private(set) var debugMode = "empty"
    #endif

    override init(frame: NSRect) {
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
        textView.frame = NSRect(origin: .zero, size: textScroll.contentSize)
        gutter = LineNumberGutter(textView: textView, in: textScroll)
        SourceStyle.setWraps(Preferences.shared.viewerWraps, textView, in: textScroll)

        for view in [titleLabel, detailLabel, textScroll, messageLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            textScroll.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 6),
            textScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            textScroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            textScroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 30),
            messageLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -30),
        ])
        show(nil, reason: L("Nessun file sotto il cursore"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
    }

    /// Shows a file, or says why there is nothing to show.
    func show(_ url: URL?, reason: String? = nil) {
        token += 1
        shownURL = url
        guard let url else {
            setMode(.message)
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
            showQuickLook(url)
            return
        }
        // Read away from the main thread: a slow disk must not stop the cursor.
        let current = token
        DispatchQueue.global(qos: .userInitiated).async {
            let text = Self.readText(url)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.token == current else { return }
                if let text {
                    self.showText(text, url: url)
                } else {
                    self.showQuickLook(url)
                }
            }
        }
    }

    /// The beginning of a text file, decoded; nil for what is not text.
    nonisolated static func readText(_ url: URL) -> (text: String, size: Int, cut: Bool)? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard let data = try? handle.read(upToCount: textLimit) else { return ("", 0, false) }
        guard !TextSniffer.isBinary(data.prefix(TextSniffer.sampleSize)) else { return nil }
        let cut = size > data.count
        let encoding = TextSniffer.encoding(of: data, isWholeFile: !cut)
        let usable = cut ? data.prefix(TextSniffer.completePrefixLength(data, encoding: encoding)) : data
        return (TextSniffer.decode(Data(usable), as: encoding), size, cut)
    }

    private enum Mode { case text, quickLook, message }

    private func setMode(_ mode: Mode) {
        textScroll.isHidden = mode != .text
        messageLabel.isHidden = mode != .message
        if mode != .quickLook {
            quickLook?.removeFromSuperview()
            quickLook = nil
        }
        #if DEBUG
        debugMode = mode == .text ? "text" : mode == .quickLook ? "quickLook" : "message"
        #endif
    }

    private func showText(_ read: (text: String, size: Int, cut: Bool), url: URL) {
        setMode(.text)
        var detail = (url.deletingLastPathComponent().shownPath as NSString).abbreviatingWithTildeInPath + "  ·  " + Format.bytes(Int64(read.size))
        if read.cut { detail += "  ·  " + L("mostrato il primo MB") }
        detailLabel.stringValue = detail
        let storage = textView.textStorage
        let font = SourceStyle.font()
        storage?.setAttributedString(NSAttributedString(string: read.text, attributes: SourceStyle.attributes(font: font)))
        if Preferences.shared.viewerColours, read.text.utf8.count <= Self.colourLimit,
           let language = SyntaxLanguage.forFile(named: url.lastPathComponent), let storage {
            SourceStyle.apply(SyntaxHighlighter.tokens(in: read.text, language: language), to: storage)
        }
        gutter?.isHidden = !Preferences.shared.viewerLineNumbers
        gutter?.needsDisplay = true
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
    var debugText: String {
        let first = textView.string.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        return "\(debugMode): \(titleLabel.stringValue)" + (debugMode == "text" ? " | \(first)" : "")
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
