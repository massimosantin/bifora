import Foundation

/// A piece of the text of a Markdown block, with how it is written.
public struct MarkdownSpan: Equatable, Sendable {
    public var text: String
    public var bold = false
    public var italic = false
    public var code = false
    public var strikethrough = false
    public var link: URL?
    /// A picture stands here: `text` is what it is said to show.
    public var image: URL?
    /// How wide the picture is asked to be, in points.
    public var imageWidth: Double?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, code: Bool = false,
                strikethrough: Bool = false, link: URL? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.code = code
        self.strikethrough = strikethrough
        self.link = link
    }
}

/// A block of a Markdown document, as the viewer lays it out.
public struct MarkdownBlock: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case paragraph
        case heading(level: Int)
        /// `marker` is "•" or "3.", `depth` 1 for a list at the top.
        case listItem(marker: String, depth: Int)
        case code(language: String?)
        case rule
        /// One row of a table: its cells, in order.
        case tableRow(header: Bool)
    }

    public var kind: Kind
    /// For a table row, the cells are separated by a span holding a tab.
    public var spans: [MarkdownSpan]
    /// How many quotes the block is in.
    public var quoteDepth: Int

    public init(_ kind: Kind, _ spans: [MarkdownSpan], quoteDepth: Int = 0) {
        self.kind = kind
        self.spans = spans
        self.quoteDepth = quoteDepth
    }

    public var text: String { spans.map(\.text).joined() }
}

/// Markdown read with Foundation's parser (CommonMark with tables and
/// strikethrough) and turned into blocks.
public enum MarkdownDocument {
    public static func blocks(from source: String) -> [MarkdownBlock] {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: source, options: options) else {
            return [MarkdownBlock(.paragraph, [MarkdownSpan(source)])]
        }
        var blocks: [MarkdownBlock] = []
        // The identity of the block the last run belonged to, and of its table row.
        var lastBlock: Int?
        var lastRow: Int?
        for (intent, range) in parsed.runs[\.presentationIntent] {
            let components = intent?.components ?? []
            let spans = Self.spans(parsed[range])
            let quoteDepth = components.filter { $0.kind == .blockQuote }.count
            let block = components.first?.identity
            // A table: each cell is a run of its own; the cells of a row go together.
            if let row = components.first(where: { if case .tableRow = $0.kind { return true }
                                                   if case .tableHeaderRow = $0.kind { return true }
                                                   return false }) {
                let header = components.contains { $0.kind == .tableHeaderRow }
                if row.identity == lastRow, var current = blocks.popLast() {
                    current.spans.append(MarkdownSpan("\t"))
                    current.spans += spans
                    blocks.append(current)
                } else {
                    blocks.append(MarkdownBlock(.tableRow(header: header), spans, quoteDepth: quoteDepth))
                }
                lastRow = row.identity
                lastBlock = block
                continue
            }
            lastRow = nil
            // The runs of one block (split by links or emphasis) come one after the other.
            if let block, block == lastBlock, var current = blocks.popLast() {
                current.spans += spans
                blocks.append(current)
                continue
            }
            lastBlock = block
            blocks.append(MarkdownBlock(kind(of: components), spans, quoteDepth: quoteDepth))
        }
        // A code block ends with its own line break.
        return blocks.map { block in
            guard case .code = block.kind, var last = block.spans.last, last.text.hasSuffix("\n") else { return block }
            var trimmed = block
            last.text.removeLast()
            trimmed.spans[trimmed.spans.count - 1] = last
            return trimmed
        }
    }

    /// The name a heading is linked by (`#its-name`), as the sites that
    /// host Markdown write it.
    public static func anchor(of heading: String) -> String {
        String(heading.lowercased().compactMap { character -> Character? in
            if character == " " { return "-" }
            return character.isLetter || character.isNumber || character == "-" || character == "_" ? character : nil
        })
    }

    /// The pictures written as HTML (`<img src="…" alt="…">`) in a piece of it.
    private static func pictures(inHTML html: String) -> [MarkdownSpan] {
        html.matches(of: #/<img\b[^>]*>/#.ignoresCase()).compactMap { tag in
            func value(_ name: String) -> String? {
                guard let found = try? Regex("\\b\(name)\\s*=\\s*[\"']([^\"']*)[\"']").ignoresCase().firstMatch(in: tag.output) else { return nil }
                return found.output[1].substring.map(String.init)
            }
            guard let source = value("src"), let url = URL(string: source) else { return nil }
            var span = MarkdownSpan(value("alt") ?? "")
            span.image = url
            span.imageWidth = value("width").flatMap(Double.init)
            return span
        }
    }

    private static func kind(of components: [PresentationIntent.IntentType]) -> MarkdownBlock.Kind {
        for component in components {
            switch component.kind {
            case .header(let level): return .heading(level: level)
            case .codeBlock(let hint): return .code(language: hint)
            case .thematicBreak: return .rule
            case .listItem(let ordinal):
                // The list the item is in decides its marker; lists inside
                // lists make it deeper.
                let lists = components.filter { $0.kind == .orderedList || $0.kind == .unorderedList }
                let ordered = lists.first?.kind == .orderedList
                return .listItem(marker: ordered ? "\(ordinal)." : "•", depth: max(1, lists.count))
            default: continue
            }
        }
        return .paragraph
    }

    private static func spans(_ text: AttributedSubstring) -> [MarkdownSpan] {
        var spans: [MarkdownSpan] = []
        for run in text.runs {
            let inline = run.inlinePresentationIntent ?? []
            var piece = MarkdownSpan(String(text[run.range].characters))
            piece.bold = inline.contains(.stronglyEmphasized)
            piece.italic = inline.contains(.emphasized)
            piece.code = inline.contains(.code)
            piece.strikethrough = inline.contains(.strikethrough)
            piece.link = run.link
            piece.image = run.imageURL
            // HTML stays as it is written, but for the pictures in it.
            if inline.contains(.inlineHTML) || inline.contains(.blockHTML) {
                let pictures = Self.pictures(inHTML: piece.text)
                if !pictures.isEmpty {
                    spans += pictures
                    continue
                }
            }
            if inline.contains(.softBreak) || inline.contains(.lineBreak) {
                piece.text = inline.contains(.lineBreak) ? "\n" : " "
            }
            spans.append(piece)
        }
        return spans
    }
}
