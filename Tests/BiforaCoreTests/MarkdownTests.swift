import Foundation
import Testing
@testable import BiforaCore

@Suite struct MarkdownTests {
    private let document = """
        # Title

        Some **bold**, *italic*, `code` and ~~gone~~ text,
        with a [link](https://example.com).

        ## Steps

        1. First
        2. Second
           - inside

        - one
        - two

        > Quoted words

        ```swift
        let x = 1
        print(x)
        ```

        ---

        | Name | Size |
        |------|------|
        | a    | 1    |
        | b    | 2    |
        """

    @Test func readsTheBlocks() {
        let blocks = MarkdownDocument.blocks(from: document)
        let kinds = blocks.map(\.kind)
        #expect(kinds == [
            .heading(level: 1), .paragraph, .heading(level: 2),
            .listItem(marker: "1.", depth: 1), .listItem(marker: "2.", depth: 1), .listItem(marker: "•", depth: 2),
            .listItem(marker: "•", depth: 1), .listItem(marker: "•", depth: 1),
            .paragraph, .code(language: "swift"), .rule,
            .tableRow(header: true), .tableRow(header: false), .tableRow(header: false),
        ])
        #expect(blocks[0].text == "Title")
        #expect(blocks[3].text == "First" && blocks[5].text == "inside")
        #expect(blocks[8].text == "Quoted words" && blocks[8].quoteDepth == 1 && blocks[0].quoteDepth == 0)
        #expect(blocks[9].text == "let x = 1\nprint(x)")
        #expect(blocks[11].text == "Name\tSize" && blocks[13].text == "b\t2")
    }

    @Test func keepsHowWordsAreWritten() {
        let paragraph = MarkdownDocument.blocks(from: document)[1]
        func span(_ text: String) -> MarkdownSpan? { paragraph.spans.first { $0.text == text } }
        #expect(span("bold")?.bold == true && span("bold")?.italic == false)
        #expect(span("italic")?.italic == true)
        #expect(span("code")?.code == true)
        #expect(span("gone")?.strikethrough == true)
        #expect(span("link")?.link == URL(string: "https://example.com"))
        // The line break inside the paragraph is a space.
        #expect(paragraph.text.contains("text, with a link."))
    }

    @Test func findsPicturesAndAnchors() {
        let blocks = MarkdownDocument.blocks(from: """
            <p align="center">
              <img src="art/icon.svg" width="240" alt="An icon">
            </p>

            Seen ![a window](images/main%20window.png) and <b>bold</b>.
            """)
        #expect(blocks[0].spans.map(\.image) == [URL(string: "art/icon.svg")])
        #expect(blocks[0].text == "An icon" && blocks[0].spans[0].imageWidth == 240)
        let picture = blocks[1].spans.first { $0.image != nil }
        #expect(picture?.text == "a window" && picture?.image?.path == "images/main window.png")
        // Other HTML stays as it is written.
        #expect(blocks[1].text.contains("<b>bold</b>"))
        #expect(MarkdownDocument.anchor(of: "Part Two: what's new?") == "part-two-whats-new")
        #expect(MarkdownDocument.anchor(of: "Così è_stato 2") == "così-è_stato-2")
    }

    @Test func plainTextStaysAParagraph() {
        #expect(MarkdownDocument.blocks(from: "just words") == [MarkdownBlock(.paragraph, [MarkdownSpan("just words")])])
        #expect(MarkdownDocument.blocks(from: "").isEmpty)
    }
}
