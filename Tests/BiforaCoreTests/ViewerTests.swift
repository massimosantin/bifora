import Foundation
import Testing
@testable import BiforaCore

@Suite struct TextDecodingTests {
    @Test func tellsTextFromBinary() {
        #expect(!TextSniffer.isBinary(Data("hello\nworld\r\n\tok \u{1B}[31mred\u{1B}[0m".utf8)))
        #expect(TextSniffer.isBinary(Data([0x50, 0x4B, 0x03, 0x04, 0x00, 0x00])))
        #expect(TextSniffer.isBinary(Data([1, 2, 3, 4, 5, 6, 65])))
        #expect(!TextSniffer.isBinary(Data()))
        // UTF-16 is full of zeros, but its byte order mark says it is text.
        #expect(!TextSniffer.isBinary(Data([0xFF, 0xFE, 0x41, 0x00, 0x42, 0x00])))
    }

    @Test func guessesTheEncoding() {
        #expect(TextSniffer.encoding(of: Data("plain".utf8)) == .utf8)
        #expect(TextSniffer.encoding(of: Data("città".utf8)) == .utf8)
        #expect(TextSniffer.encoding(of: Data([0x63, 0x69, 0x74, 0x74, 0xE0])) == .windowsLatin1)
        #expect(TextSniffer.encoding(of: Data([0xEF, 0xBB, 0xBF, 0x41])) == .utf8)
        #expect(TextSniffer.encoding(of: Data([0xFE, 0xFF, 0x00, 0x41])) == .utf16BigEndian)
        // A sample that cuts a character in two is still UTF-8.
        let cut = Data("abcè".utf8).dropLast()
        #expect(TextSniffer.encoding(of: Data(cut), isWholeFile: false) == .utf8)
        #expect(TextSniffer.encoding(of: Data(cut)) == .windowsLatin1)
        #expect(!TextSniffer.isValidUTF8(Data(cut)))
    }

    @Test func decodes() {
        #expect(TextSniffer.decode(Data([0xEF, 0xBB, 0xBF, 0x41, 0x42]), as: .utf8) == "AB")
        #expect(TextSniffer.decode(Data([0x63, 0x61, 0x66, 0xE8]), as: .windowsLatin1) == "cafè")
        #expect(TextSniffer.decode(Data([0xFF, 0xFE, 0x41, 0x00]), as: .utf16LittleEndian) == "A")
        // Bytes that are not UTF-8 do not lose the rest of the text.
        #expect(TextSniffer.decode(Data([0x41, 0xFF, 0x42]), as: .utf8) == "A\u{FFFD}B")
    }

    @Test func keepsCutCharactersForLater() {
        let data = Data("aè".utf8) // a, then two bytes
        #expect(TextSniffer.completePrefixLength(data, encoding: .utf8) == 3)
        #expect(TextSniffer.completePrefixLength(data.dropLast(), encoding: .utf8) == 1)
        #expect(TextSniffer.completePrefixLength(Data("€".utf8).prefix(2), encoding: .utf8) == 0)
        #expect(TextSniffer.completePrefixLength(Data([1, 2, 3]), encoding: .utf16LittleEndian) == 2)
        #expect(TextSniffer.completePrefixLength(Data(), encoding: .utf8) == 0)
    }

    @Test func findsLineEndings() {
        #expect(TextSniffer.lineEnding(of: "a\nb\n") == .lf)
        #expect(TextSniffer.lineEnding(of: "a\r\nb\r\n") == .crlf)
        #expect(TextSniffer.lineEnding(of: "a\rb") == .cr)
        #expect(TextSniffer.lineEnding(of: "a\nb\r\n") == .mixed)
        #expect(TextSniffer.lineEnding(of: "ab") == .none)
    }

    @Test func splitsLines() {
        #expect(TextLines.split("a\nb\r\nc\rd") == ["a", "b", "c", "d"])
        #expect(TextLines.split("a\n") == ["a"])
        #expect(TextLines.split("a\n\n") == ["a", ""])
        #expect(TextLines.split("\n") == [""])
        #expect(TextLines.split("") == [])
    }
}

@Suite struct LineIndexTests {
    @Test func findsLinesAcrossPieces() {
        var index = LineIndex()
        index.add(Data("one\ntw".utf8))
        index.add(Data("o\r\nthree".utf8))
        #expect(index.starts == [0, 4, 9])
        #expect(index.lineCount == 3)
        #expect(index.range(ofLine: 0) == 0..<3)
        #expect(index.range(ofLine: 1) == 4..<8) // "two\r": the \r goes when the line is shown
        #expect(index.range(ofLine: 2) == 9..<14)
        #expect(index.line(containing: 0) == 0)
        #expect(index.line(containing: 5) == 1)
        #expect(index.line(containing: 13) == 2)
    }

    @Test func countsLines() {
        var ending = LineIndex()
        ending.add(Data("a\nb\n".utf8))
        #expect(ending.lineCount == 2)
        #expect(LineIndex().lineCount == 0)
        var blank = LineIndex()
        blank.add(Data("\n".utf8))
        #expect(blank.lineCount == 1)
        #expect(blank.range(ofLine: 0) == 0..<0)
    }

    @Test func readsAFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let line = String(repeating: "x", count: 99) + "\n"
        try Data(String(repeating: line, count: 30_000).utf8).write(to: url) // 3 MB, several pieces
        let index = try LineIndex.build(for: url)
        #expect(index.lineCount == 30_000)
        #expect(index.range(ofLine: 29_999) == 2_999_900..<2_999_999)
        #expect(lineText(Data("abc\r".utf8), encoding: .utf8) == "abc")
    }
}

@Suite struct SyntaxTests {
    private func kinds(_ text: String, _ language: SyntaxLanguage) -> [String] {
        let ns = text as NSString
        return SyntaxHighlighter.tokens(in: text, language: language).map {
            "\($0.kind.rawValue):\(ns.substring(with: $0.range))"
        }
    }

    @Test func picksTheLanguageFromTheName() {
        #expect(SyntaxLanguage.forFile(named: "main.swift") == .swift)
        #expect(SyntaxLanguage.forFile(named: "App.TSX") == .javascript)
        #expect(SyntaxLanguage.forFile(named: "Makefile") == .makefile)
        #expect(SyntaxLanguage.forFile(named: ".zshrc") == .shell)
        #expect(SyntaxLanguage.forFile(named: "Info.plist") == .markup)
        #expect(SyntaxLanguage.forFile(named: ".env.local") == .config)
        #expect(SyntaxLanguage.forFile(named: "photo.jpg") == nil)
    }

    @Test func coloursCode() {
        let swift = kinds("let x = 42 // the answer\nlet s = \"a // b\"", .swift)
        #expect(swift == ["keyword:let", "number:42", "comment:// the answer", "keyword:let", "string:\"a // b\""])
        #expect(kinds("/* a\nb */ return", .c) == ["comment:/* a\nb */", "keyword:return"])
        #expect(kinds("#include <stdio.h>\nint x;", .c) == ["preprocessor:#include <stdio.h>", "keyword:int"])
        #expect(kinds("s = \"\"\"one\n\"two\"\n\"\"\"", .python) == ["string:\"\"\"one\n\"two\"\n\"\"\""])
        #expect(kinds("x = 'a\\'b' # note", .python) == ["string:'a\\'b'", "comment:# note"])
        // Numbers inside names are not numbers; exponents are.
        #expect(kinds("var1 = 1e-5 + 0x1F + 3.14", .javascript) == ["number:1e-5", "number:0x1F", "number:3.14"])
        // `$#` in a shell is not a comment.
        #expect(kinds("echo $# # count", .shell) == ["comment:# count"])
        #expect(kinds("SELECT name FROM t", .sql) == ["keyword:SELECT", "keyword:FROM"])
        // An unclosed string ends with its line.
        #expect(kinds("s = \"open\nreturn", .javascript) == ["string:\"open", "keyword:return"])
    }

    @Test func coloursData() {
        #expect(kinds("{\"name\": \"Bifora\", \"n\": 2, \"ok\": true}", .json)
            == ["attribute:\"name\"", "string:\"Bifora\"", "attribute:\"n\"", "number:2", "attribute:\"ok\"", "keyword:true"])
        #expect(kinds("name: bifora # app\nlist:\n  - one", .yaml) == ["attribute:name", "comment:# app", "attribute:list"])
        #expect(kinds("[core]\n\teditor = vim", .config) == ["heading:[core]", "attribute:editor"])
    }

    @Test func coloursMarkup() {
        let xml = kinds("<!-- c --><key a=\"1\">x</key><br/>", .markup)
        #expect(xml == ["comment:<!-- c -->", "tag:<key", "attribute:a", "string:\"1\"", "tag:>",
                        "tag:</key", "tag:>", "tag:<br", "tag:/>"])
        #expect(kinds("1 < 2", .markup) == [])
    }

    @Test func coloursMarkdownAndPatches() {
        #expect(kinds("# Title\ntext `code` end\n```\nlet x\n```\n> quote", .markdown)
            == ["heading:# Title", "string:`code`", "string:```\nlet x\n```", "comment:> quote"])
        #expect(kinds("--- a/x\n+++ b/x\n@@ -1 +1 @@\n-old\n+new\n same", .patch)
            == ["heading:--- a/x", "heading:+++ b/x", "preprocessor:@@ -1 +1 @@", "removed:-old", "added:+new"])
        #expect(kinds("12:00 ERROR disk full, INFO retry", .log) == ["number:12", "number:00", "removed:ERROR", "preprocessor:INFO"])
    }
}

@Suite struct PrettyFormatTests {
    @Test func knowsWhatCanBeLaidOut() {
        func kind(_ name: String, _ text: String) -> FormattedKind? { .of(name: name, sample: Data(text.utf8)) }
        #expect(kind("a.json", "") == .json)
        #expect(kind("response", " \n{\"a\": 1}") == .json)
        #expect(kind("list.txt", "[1, 2]") == .json)
        #expect(kind("README.md", "# Title") == .markdown)
        #expect(kind("notes.md", "[link](a)") == .markdown)
        #expect(kind("Info.PLIST", "<?xml") == .propertyList)
        #expect(kind("settings", "bplist00\u{0}") == .propertyList)
        #expect(kind("main.swift", "import Foundation") == nil)
        #expect(FormattedKind.of(name: "a.json", sample: Data([0x7B, 0, 1, 2, 0])) == nil)
    }

    @Test func laysOutJSON() {
        let text = #"{"b":1,"a":[1,2,{}],"s":"x, {y}: \"z\"","e":[]}"#
        #expect(PrettyFormat.json(text) == """
        {
          "b": 1,
          "a": [
            1,
            2,
            {}
          ],
          "s": "x, {y}: \\"z\\"",
          "e": []
        }

        """)
        #expect(PrettyFormat.json("not json") == nil)
        #expect(PrettyFormat.json("{broken") == nil)
    }

    @Test func readsBinaryPropertyLists() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: ["name": "Bifora"], format: .binary, options: 0)
        #expect(PrettyFormat.isBinaryPropertyList(data))
        let xml = try #require(PrettyFormat.propertyList(data))
        #expect(xml.contains("<key>name</key>"))
        #expect(xml.contains("<string>Bifora</string>"))
        #expect(PrettyFormat.propertyList(Data("nope".utf8)) == nil)
    }

    @Test func dumpsBytes() {
        let row = HexDump.row(Array("Hello, world!\n".utf8), offset: 0x1F0, offsetDigits: 8)
        #expect(row.offset == "000001F0")
        #expect(row.hex == "48 65 6C 6C 6F 2C 20 77  6F 72 6C 64 21 0A      ")
        #expect(row.text == "Hello, world!.")
        #expect(HexDump.offsetDigits(forSize: 100) == 8)
        #expect(HexDump.offsetDigits(forSize: 0x1_0000_0001) == 9)
    }
}

@Suite struct TextDiffTests {
    @Test func linesUpTwoTexts() {
        let left = ["a", "b", "c", "d", "e"]
        let right = ["a", "B", "c", "e", "f"]
        let diff = LineDiff.compare(left, right)
        #expect(diff.rows == [
            DiffRow(.same, left: 0, right: 0),
            DiffRow(.changed, left: 1, right: 1),
            DiffRow(.same, left: 2, right: 2),
            DiffRow(.removed, left: 3, right: nil),
            DiffRow(.same, left: 4, right: 3),
            DiffRow(.added, left: nil, right: 4),
        ])
        #expect(diff.blocks == [1..<2, 3..<4, 5..<6])
        #expect(diff.counts == (changed: 1, added: 1, removed: 1))
        #expect(!diff.isIdentical)
    }

    @Test func comparesEdgeCases() {
        #expect(LineDiff.compare([], []).rows.isEmpty)
        #expect(LineDiff.compare(["a"], ["a"]).isIdentical)
        #expect(LineDiff.compare([], ["x", "y"]).rows == [DiffRow(.added, left: nil, right: 0), DiffRow(.added, left: nil, right: 1)])
        #expect(LineDiff.compare(["x"], []).rows == [DiffRow(.removed, left: 0, right: nil)])
        // More lines taken out than put in: the extra ones are removed.
        #expect(LineDiff.compare(["a", "x", "y", "z"], ["a", "w"]).rows == [
            DiffRow(.same, left: 0, right: 0),
            DiffRow(.changed, left: 1, right: 1),
            DiffRow(.removed, left: 2, right: nil),
            DiffRow(.removed, left: 3, right: nil),
        ])
    }

    @Test func canIgnoreWhitespace() {
        #expect(!LineDiff.compare(["if x {", "  y"], ["if  x {", "\ty"]).isIdentical)
        #expect(LineDiff.compare(["if x {", "  y"], ["if  x {", "\ty"], ignoringWhitespace: true).isIdentical)
    }

    @Test func findsTheChangedPartOfALine() {
        let ranges = LineDiff.changedRanges("let count = 10", "let total = 10")
        #expect(ranges.left == NSRange(location: 4, length: 5))
        #expect(ranges.right == NSRange(location: 4, length: 5))
        let grown = LineDiff.changedRanges("abc", "abXc")
        #expect(grown.left == NSRange(location: 2, length: 0))
        #expect(grown.right == NSRange(location: 2, length: 1))
    }

    @Test func comparesBytes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = folder.appendingPathComponent("a"), b = folder.appendingPathComponent("b"), c = folder.appendingPathComponent("c")
        try Data([1, 2, 3, 4]).write(to: a)
        try Data([1, 2, 3, 4]).write(to: b)
        try Data([1, 2, 9]).write(to: c)
        #expect(try FileBytes.firstDifference(a, b) == nil)
        #expect(try FileBytes.firstDifference(a, c) == 2)
        try Data([1, 2]).write(to: c)
        #expect(try FileBytes.firstDifference(a, c) == 2)
    }
}

@Suite struct RecentChangesTests {
    @Test func countsFromTheMarkOrThePeriod() {
        let now = Date(timeIntervalSince1970: 10_000)
        #expect(RecentChanges.threshold(period: 600, mark: nil, now: now) == Date(timeIntervalSince1970: 9_400))
        let mark = Date(timeIntervalSince1970: 5_000)
        #expect(RecentChanges.threshold(period: 600, mark: mark, now: now) == mark)
        #expect(RecentChanges.isRecent(Date(timeIntervalSince1970: 9_500), since: Date(timeIntervalSince1970: 9_400)))
        #expect(!RecentChanges.isRecent(Date(timeIntervalSince1970: 9_000), since: Date(timeIntervalSince1970: 9_400)))
        #expect(!RecentChanges.isRecent(nil, since: Date.distantPast))
    }

    @Test func findsChangesDeepInAFolder() throws {
        let box = try Sandbox()
        let old = Date().addingTimeInterval(-7200)
        func age(_ path: String) throws {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: box.url(path).path)
        }
        try box.file("quiet/a/b.txt")
        try box.file("busy/a/deep/c.txt")
        try box.file("gitonly/.git/index")
        for path in ["quiet/a/b.txt", "quiet/a", "quiet", "busy/a/deep", "busy/a", "busy",
                     "gitonly/.git", "gitonly"] { try age(path) }
        let hourAgo = Date().addingTimeInterval(-3600)
        #expect(!RecentChanges.folderHasChanges(box.url("quiet"), since: hourAgo))
        #expect(RecentChanges.folderHasChanges(box.url("busy"), since: hourAgo))
        // What git does in its own folder is not a change of the files.
        #expect(!RecentChanges.folderHasChanges(box.url("gitonly"), since: hourAgo))
        // A file just removed changes its folder.
        try FileManager.default.removeItem(at: box.url("quiet/a/b.txt"))
        #expect(RecentChanges.folderHasChanges(box.url("quiet"), since: hourAgo))
        // Past the limit the answer is no.
        #expect(!RecentChanges.folderHasChanges(box.url("busy"), since: hourAgo, limit: 1))
    }
}

@Suite struct ContextExportTests {
    @Test func writesMarkdownAndXML() throws {
        let box = try Sandbox()
        try box.file("src/a.swift", "let a = 1\n")
        try box.file("README.md", "Uses ```code``` and ````more````")
        let files = ContextExport.collect([box.url("src/a.swift"), box.url("README.md")], base: box.root, gitRoot: nil)
        #expect(files.map(\.path) == ["README.md", "src/a.swift"])

        let markdown = ContextExport.make(files, format: .markdown)
        #expect(markdown.text == """
        ## README.md

        `````markdown
        Uses ```code``` and ````more````
        `````

        ## src/a.swift

        ```swift
        let a = 1
        ```

        """)
        #expect(markdown.files == ["README.md", "src/a.swift"])
        #expect(markdown.estimatedTokens == (markdown.text.unicodeScalars.count + 3) / 4)

        let xml = ContextExport.make(Array(files.suffix(1)), format: .xml)
        #expect(xml.text == """
        <documents>
        <document>
        <source>src/a.swift</source>
        <document_content>
        let a = 1
        </document_content>
        </document>
        </documents>

        """)
        #expect(ContextExport.make([], format: .xml).text.isEmpty)
    }

    @Test func leavesOutWhatDoesNotBelong() throws {
        let box = try Sandbox()
        try box.file("app/main.c", "int main(void) { return 0; }\n")
        try box.file("app/.env", "SECRET=1\n")
        try box.file("app/node_modules/lib/index.js", "module.exports = 1\n")
        try box.file("app/big.txt", String(repeating: "x", count: 2000))
        try Data([0, 1, 2, 3]).write(to: box.url("app/blob.bin"))
        try box.file("app/z.txt", String(repeating: "y", count: 500))

        // Outside git: hidden files and the folders of dependencies are left out.
        let files = ContextExport.collect([box.url("app")], base: box.url("app"), gitRoot: nil)
        #expect(files.map(\.path) == ["big.txt", "blob.bin", "main.c", "z.txt"])
        let result = ContextExport.make(files, format: .markdown, fileLimit: 1000, totalLimit: 400)
        #expect(result.files == ["main.c"])
        #expect(result.skipped == [
            SkippedFile(path: "big.txt", reason: .tooLarge),
            SkippedFile(path: "blob.bin", reason: .binary),
            SkippedFile(path: "z.txt", reason: .overLimit),
        ])
        // A hidden file chosen by hand is kept: it was asked for.
        #expect(ContextExport.collect([box.url("app/.env")], base: box.url("app"), gitRoot: nil).map(\.path) == [".env"])
        // Paths outside the base are written whole; the same file once.
        let twice = ContextExport.collect([box.url("app/main.c"), box.url("app/main.c")], base: box.url("other"), gitRoot: nil)
        #expect(twice.count == 1)
        #expect(twice[0].path.hasSuffix("/app/main.c"))
    }

    @Test func followsGitInARepository() throws {
        let box = try Sandbox()
        try box.file(".gitignore", "*.log\nsecret/\n")
        try box.file("src/a.swift", "a")
        try box.file("src/debug.log", "noise")
        try box.file("src/new.swift", "untracked")
        try box.file("secret/key.txt", "k")
        let neutral = ["-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"]
        _ = try Git.run(["init", "-q"], in: box.root)
        _ = try Git.run(neutral + ["add", ".gitignore", "src/a.swift"], in: box.root)
        _ = try Git.run(neutral + ["commit", "-q", "-m", "one"], in: box.root)

        let all = ContextExport.collect([box.root], base: box.root, gitRoot: box.root)
        #expect(all.map(\.path) == [".gitignore", "src/a.swift", "src/new.swift"])
        let folder = ContextExport.collect([box.url("src")], base: box.root, gitRoot: box.root)
        #expect(folder.map(\.path) == ["src/a.swift", "src/new.swift"])
        // An ignored file chosen by hand is kept.
        #expect(ContextExport.collect([box.url("src/debug.log")], base: box.root, gitRoot: box.root).map(\.path) == ["src/debug.log"])
    }

    @Test func picksFenceAndLanguage() {
        #expect(ContextExport.fence(for: "plain") == "```")
        #expect(ContextExport.fence(for: "a ```` b") == "`````")
        #expect(ContextExport.language(of: "x/View.tsx") == "tsx")
        #expect(ContextExport.language(of: "Makefile") == "makefile")
        #expect(ContextExport.language(of: "notes.txt") == "")
        #expect(ContextExport.language(of: "main.go") == "go")
    }
}

@Suite struct EditorTests {
    private let file = URL(fileURLWithPath: "/work/My App/main.swift")
    private let app = URL(fileURLWithPath: "/Applications/Editor.app")

    @Test func opensAtALine() {
        let code = Editor.with(bundleIdentifier: "com.microsoft.VSCode", name: "x")
        #expect(code.name == "Visual Studio Code")
        #expect(code.launch(file, line: 12, application: app) == .url(URL(string: "vscode://file/work/My%20App/main.swift:12")!))
        #expect(code.launch(file, line: nil, application: app) == .open([file]))

        let textMate = Editor.with(bundleIdentifier: "com.macromates.TextMate", name: "x")
        #expect(textMate.launch(file, line: 3, application: app)
            == .url(URL(string: "txmt://open?url=file:///work/My%2520App/main.swift&line=3")!))

        let xcode = Editor.with(bundleIdentifier: "com.apple.dt.Xcode", name: "x")
        #expect(xcode.launch(file, line: 7, application: app)
            == .run(URL(fileURLWithPath: "/usr/bin/xed"), ["--line", "7", "/work/My App/main.swift"]))

        let rider = Editor.with(bundleIdentifier: "com.jetbrains.rider", name: "x")
        let executable = URL(fileURLWithPath: "/Applications/Rider.app/Contents/MacOS/rider")
        #expect(rider.launch(file, line: 9, application: app, executable: executable)
            == .run(executable, ["--line", "9", "/work/My App/main.swift"]))
        #expect(rider.launch(file, line: 9, application: app) == .open([file]))

        // A tool that is not in the bundle: the file is just opened.
        let zed = Editor.with(bundleIdentifier: "dev.zed.Zed", name: "x")
        #expect(zed.launch(file, line: 4, application: app) == .open([file]))
    }

    @Test func unknownEditorsGetTheFile() {
        let other = Editor.with(bundleIdentifier: "org.example.Writer", name: "Writer")
        #expect(other.name == "Writer")
        #expect(other.lines == .none)
        #expect(other.launch(file, line: 5, application: app) == .open([file]))
    }
}
