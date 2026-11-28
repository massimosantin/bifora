import Foundation
import Testing
@testable import BiforaCore

@Suite struct TextSearchTests {
    private func run(_ root: URL, git: URL? = nil, _ configure: (inout TextSearchQuery) -> Void) -> (TextSearch.Summary, [TextMatch]) {
        var query = TextSearchQuery(text: "")
        configure(&query)
        let search = TextSearch(root: root, gitRoot: git, query: query)
        var found: [TextMatch] = []
        search.onMatches = { found += $0 }
        return (search.run(), found)
    }

    @Test func findsLinesWithContext() throws {
        let box = try Sandbox()
        try box.file("src/a.swift", "import Foundation\nlet count = 1\n// count again\nprint(count)\n")
        try box.file("src/b.cs", "var Count = 2;\n")
        try box.file("notes.txt", "nothing here\n")
        try Data([0, 1, 2, 0x63, 0x6F, 0x75, 0x6E, 0x74]).write(to: box.url("blob.bin"))

        let (summary, found) = run(box.root) {
            $0.text = "count"
            $0.contextLines = 1
        }
        #expect(summary.files == 3)
        #expect(summary.matches == 4)
        #expect(summary.filesWithMatches == 2)
        #expect(found.map { "\($0.path):\($0.line)" } == ["src/a.swift:2", "src/a.swift:3", "src/a.swift:4", "src/b.cs:1"])
        let first = found[0]
        #expect(first.text == "let count = 1")
        #expect(first.range == NSRange(location: 4, length: 5))
        #expect(first.before == ["import Foundation"])
        #expect(first.after == ["// count again"])
        #expect(found[3].before.isEmpty)
        #expect(found[3].after.isEmpty)
    }

    @Test func honoursTheOptions() throws {
        let box = try Sandbox()
        try box.file("a.swift", "let count = 1\nlet counter = 2\nCOUNT\n")
        try box.file("b.cs", "count\n")

        #expect(run(box.root) { $0.text = "count"; $0.matchesCase = true }.1.map(\.line) == [1, 2, 1])
        #expect(run(box.root) { $0.text = "count"; $0.wholeWord = true }.1.map(\.line) == [1, 3, 1])
        #expect(run(box.root) { $0.text = "count"; $0.files = "*.cs" }.1.map(\.path) == ["b.cs"])
        #expect(run(box.root) { $0.text = #"count(er)? = \d"#; $0.isRegularExpression = true }.1.map(\.line) == [1, 2])
        // Plain text is taken literally.
        #expect(run(box.root) { $0.text = "count = 1" }.1.count == 1)
        #expect(run(box.root) { $0.text = "(" }.0.error == nil)
        #expect(run(box.root) { $0.text = "("; $0.isRegularExpression = true }.0.error != nil)
        #expect(run(box.root) { $0.text = "" }.0.files == 0)
    }

    @Test func leavesOutWhatIsIgnored() throws {
        let box = try Sandbox()
        try box.file(".gitignore", "*.log\nbuild/\n")
        try box.file("src/a.swift", "needle\n")
        try box.file("src/debug.log", "needle\n")
        try box.file("build/out.txt", "needle\n")
        try box.file("node_modules/x.js", "needle\n")
        try box.file(".hidden/h.txt", "needle\n")

        // Outside git: hidden files and the folders of dependencies and builds.
        #expect(run(box.root) { $0.text = "needle" }.1.map(\.path) == ["src/a.swift", "src/debug.log"])
        // Everything when asked.
        #expect(run(box.root) { $0.text = "needle"; $0.skipsIgnored = false }.1.count == 5)

        // In a repository: what git ignores.
        _ = try Git.run(["init", "-q"], in: box.root)
        #expect(run(box.root, git: box.root) { $0.text = "needle" }.1.map(\.path)
            == [".hidden/h.txt", "node_modules/x.js", "src/a.swift"])
        // Searching a subfolder: paths from there.
        #expect(run(box.url("src"), git: box.root) { $0.text = "needle" }.1.map(\.path) == ["a.swift"])
    }

    @Test func stopsAtTheLimitAndWhenCancelled() throws {
        let box = try Sandbox()
        try box.file("a.txt", String(repeating: "x\n", count: TextSearch.matchLimit + 5))
        let (summary, found) = run(box.root) { $0.text = "x" }
        #expect(summary.truncated)
        #expect(found.count == TextSearch.matchLimit)

        let search = TextSearch(root: box.root, gitRoot: nil, query: TextSearchQuery(text: "x"))
        search.cancel()
        #expect(search.run().cancelled)
    }
}
