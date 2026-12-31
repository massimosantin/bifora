import AppKit
import BiforaCore

/// Markdown laid out as a reader sees it, in the viewer's Formatted mode:
/// headings, emphasis, lists, quotes, code, rules, tables and pictures, in
/// the colours of the theme.
@MainActor
enum MarkdownStyle {
    /// On the text of a heading: the name links reach it by.
    static let anchor = NSAttributedString.Key("BiforaMarkdownAnchor")

    /// `document` is the file laid out: its pictures are beside it, and
    /// drawn no wider than `pageWidth`.
    static func render(_ blocks: [MarkdownBlock], size: CGFloat, document: URL? = nil,
                       pageWidth: CGFloat = 560) -> NSAttributedString {
        let theme = AppTheme.shared
        let text = theme.color(.viewerText)
        let body = NSFont.systemFont(ofSize: size + 1)
        let mono = theme.viewerFont(size: size)
        let result = NSMutableAttributedString()

        for (index, block) in blocks.enumerated() {
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = body.pointSize * 0.6
            let quoteIndent = CGFloat(block.quoteDepth) * 16
            paragraph.firstLineHeadIndent = quoteIndent
            paragraph.headIndent = quoteIndent
            var font = body
            var color = block.quoteDepth > 0 ? theme.color(.dimmed) : text
            // A quote: a bar for each level, at the start of its lines.
            var prefix = String(repeating: "▎ ", count: block.quoteDepth)

            switch block.kind {
            case .paragraph:
                break
            case .heading(let level):
                let scale: [CGFloat] = [1.8, 1.5, 1.3, 1.15, 1.05, 1.0]
                font = .systemFont(ofSize: body.pointSize * scale[min(max(level, 1), 6) - 1], weight: .bold)
                paragraph.paragraphSpacingBefore = index == 0 ? 0 : body.pointSize * 0.8
                paragraph.paragraphSpacing = body.pointSize * 0.4
            case .listItem(let marker, let depth):
                let step: CGFloat = 22
                paragraph.firstLineHeadIndent = quoteIndent + step * CGFloat(depth - 1)
                paragraph.headIndent = quoteIndent + step * CGFloat(depth)
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: paragraph.headIndent)]
                paragraph.paragraphSpacing = body.pointSize * 0.25
                prefix += marker + "\t"
            case .code:
                font = mono
                paragraph.firstLineHeadIndent = quoteIndent + 12
                paragraph.headIndent = quoteIndent + 12
                paragraph.paragraphSpacing = 0
            case .rule:
                color = NSColor.separatorColor
            case .tableRow(let header):
                if header { font = .systemFont(ofSize: body.pointSize, weight: .semibold) }
                paragraph.tabStops = (1...12).map { NSTextTab(textAlignment: .left, location: quoteIndent + CGFloat($0) * 150) }
                paragraph.paragraphSpacing = body.pointSize * 0.2
            }

            let piece = NSMutableAttributedString()
            if case .rule = block.kind {
                piece.append(NSAttributedString(string: String(repeating: "─", count: 48)))
            } else {
                piece.append(NSAttributedString(string: prefix))
                for span in block.spans {
                    var span = span
                    if let image = span.image {
                        if let picture = Self.picture(image, width: span.imageWidth, pageWidth: pageWidth, document: document) {
                            let drawn = NSMutableAttributedString(attachment: picture)
                            let whole = NSRange(location: 0, length: drawn.length)
                            if !span.text.isEmpty { drawn.addAttribute(.toolTip, value: span.text, range: whole) }
                            if let link = span.link { drawn.addAttribute(.link, value: link, range: whole) }
                            piece.append(drawn)
                            continue
                        }
                        // Not drawn (not there, or on the network): its words lead to it.
                        if span.text.isEmpty { span.text = image.lastPathComponent }
                        span.link = span.link ?? image
                    }
                    var spanFont = font
                    if case .code = block.kind {} else if span.code {
                        spanFont = mono
                    } else {
                        var traits: NSFontDescriptor.SymbolicTraits = []
                        if span.bold { traits.insert(.bold) }
                        if span.italic { traits.insert(.italic) }
                        if !traits.isEmpty {
                            let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(traits))
                            spanFont = NSFont(descriptor: descriptor, size: font.pointSize) ?? font
                        }
                    }
                    var attributes: [NSAttributedString.Key: Any] = [.font: spanFont, .foregroundColor: color]
                    if span.code, block.kind != .code(language: nil) {
                        attributes[.backgroundColor] = text.withAlphaComponent(0.08)
                    }
                    if span.strikethrough { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                    if let link = span.link {
                        attributes[.link] = link
                        attributes[.toolTip] = link.absoluteString
                    }
                    piece.append(NSAttributedString(string: span.text, attributes: attributes))
                }
            }
            let whole = NSRange(location: 0, length: piece.length)
            piece.addAttribute(.paragraphStyle, value: paragraph, range: whole)
            if case .heading = block.kind {
                piece.addAttribute(anchor, value: MarkdownDocument.anchor(of: block.text), range: whole)
            }
            piece.enumerateAttribute(.font, in: whole) { value, range, _ in
                if value == nil { piece.addAttributes([.font: font, .foregroundColor: color], range: range) }
            }
            if index < blocks.count - 1 {
                piece.append(NSAttributedString(string: "\n", attributes: [.font: font, .paragraphStyle: paragraph]))
            }
            if case .code = block.kind {
                // The whole width of every line, and the usual space after the last one.
                piece.addAttribute(.backgroundColor, value: text.withAlphaComponent(0.06), range: NSRange(location: 0, length: piece.length))
                let lastLine = (piece.string as NSString).lineRange(for: NSRange(location: max(0, piece.length - 1), length: 0))
                let spaced = paragraph.mutableCopy() as! NSMutableParagraphStyle
                spaced.paragraphSpacing = body.pointSize * 0.6
                piece.addAttribute(.paragraphStyle, value: spaced, range: lastLine)
            }
            result.append(piece)
        }
        return result
    }

    /// Where a link or a picture of `document` is, when it is a file.
    private static func file(_ link: URL, document: URL?) -> URL? {
        if link.isFileURL { return link.standardizedFileURL }
        guard link.scheme == nil, !link.path.isEmpty, let document else { return nil }
        return URL(fileURLWithPath: link.path, relativeTo: document.deletingLastPathComponent()).standardizedFileURL
    }

    /// The room for a picture in a text view that wraps, with its scroller.
    /// shortcut: measured when the document is laid out, not when the window changes size; lay out again on resize if pictures must follow.
    static func pageWidth(of textView: NSTextView, in scroll: NSScrollView) -> CGFloat {
        max(100, scroll.contentSize.width - 2 * textView.textContainerInset.width - 2 * (textView.textContainer?.lineFragmentPadding ?? 5)
            - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy))
    }

    /// A picture kept in a file, as wide as asked and no wider than the
    /// page. Those on the network are not fetched: opening a file must
    /// not call anyone.
    private static func picture(_ url: URL, width: Double?, pageWidth: CGFloat, document: URL?) -> NSTextAttachment? {
        guard let file = file(url, document: document), let image = NSImage(contentsOf: file),
              image.size.width > 0 else { return nil }
        let scale = min(width.map { $0 / image.size.width } ?? 1, pageWidth / image.size.width)
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
        return attachment
    }

    /// Follows a link clicked in `document`, laid out in `textView`: to a
    /// heading of the document, to a folder (shown in the panel) or to a
    /// file (in a viewer, on the heading the link names; pictures and
    /// documents in their application). False when the link leads
    /// elsewhere, and the system opens it.
    static func follow(_ link: URL, from document: URL, in textView: NSTextView) -> Bool {
        if link.scheme == nil, link.path.isEmpty, let name = link.fragment {
            if !scroll(textView, toAnchor: name) { NSSound.beep() }
            return true
        }
        guard let file = file(link, document: document) else { return false }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory) else {
            NSSound.beep()
            return true
        }
        if isDirectory.boolValue {
            (NSApp.delegate as? AppDelegate)?.mainWindow?.reveal(file)
        } else if MainWindowController.readsBetterInQuickLook(file.lastPathComponent) {
            NSWorkspace.shared.open(file)
        } else {
            ViewerWindowController.show(file, anchor: link.fragment)
        }
        return true
    }

    /// Brings the heading with that name to the top of the view.
    @discardableResult
    static func scroll(_ textView: NSTextView, toAnchor name: String) -> Bool {
        guard let storage = textView.textStorage, let layout = textView.layoutManager,
              let container = textView.textContainer else { return false }
        let wanted = (name.removingPercentEncoding ?? name).lowercased()
        var found: NSRange?
        storage.enumerateAttribute(anchor, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            guard value as? String == wanted else { return }
            found = range
            stop.pointee = true
        }
        guard let found else { return false }
        layout.ensureLayout(for: container)
        let glyphs = layout.glyphRange(forCharacterRange: found, actualCharacterRange: nil)
        let top = layout.boundingRect(forGlyphRange: glyphs, in: container).minY + textView.textContainerOrigin.y
        textView.setSelectedRange(NSRange(location: found.location, length: 0))
        textView.scroll(NSPoint(x: 0, y: max(0, top - 8)))
        return true
    }
}
