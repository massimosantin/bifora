import AppKit
import BiforaCore

/// Markdown laid out as a reader sees it, in the viewer's Formatted mode:
/// headings, emphasis, lists, quotes, code, rules and tables, in the
/// colours of the theme.
@MainActor
enum MarkdownStyle {
    static func render(_ blocks: [MarkdownBlock], size: CGFloat) -> NSAttributedString {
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
}
