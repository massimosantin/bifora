import Foundation
import Testing
@testable import BiforaCore

@Suite struct FileSearchTests {
    private func makeTree(_ box: Sandbox) throws {
        try box.file("relazione finale.txt", "Il bilancio è in ordine.")
        try box.file("Note.TXT", "niente di utile")
        try box.file("foto.jpg", "binario")
        try box.file("docs/relazione-bozza.md", "BILANCIO provvisorio")
        try box.file("docs/sub/appunti.txt", "bilancio dettagliato")
        try box.file("docs/.segreto.txt", "bilancio nascosto")
        try box.file(".nascosta/dentro.txt", "bilancio")
        try box.dir("relazioni vecchie")
    }

    private func search(_ box: Sandbox, _ adjust: (inout SearchCriteria) -> Void = { _ in }) -> [String] {
        var criteria = SearchCriteria(directory: box.root)
        adjust(&criteria)
        let search = FileSearch(criteria)
        var found: [FileItem] = []
        search.onMatches = { found += $0 }
        let summary = search.run()
        #expect(summary.found == found.count)
        let prefix = box.root.standardizedFileURL.path + "/"
        return found.map { String($0.url.standardizedFileURL.path.dropFirst(prefix.count)) }.sorted()
    }

    @Test func readsTheNameField() {
        #expect(FileSearch.pattern(fromTyped: "") == "*")
        #expect(FileSearch.pattern(fromTyped: "  ") == "*")
        #expect(FileSearch.pattern(fromTyped: "rel") == "*rel*")
        #expect(FileSearch.pattern(fromTyped: "*.txt; rel ;a?.md") == "*.txt;*rel*;a?.md")
    }

    @Test func findsByNameInTheWholeTree() throws {
        let box = try Sandbox()
        try makeTree(box)
        #expect(search(box) { $0.name = "*.txt" } == ["Note.TXT", "docs/sub/appunti.txt", "relazione finale.txt"])
        // Without wildcards the text may be anywhere in the name; folders match too.
        #expect(search(box) { $0.name = "relazion" }
            == ["docs/relazione-bozza.md", "relazione finale.txt", "relazioni vecchie"])
        #expect(search(box) { $0.name = "*.jpg; *.md" } == ["docs/relazione-bozza.md", "foto.jpg"])
        #expect(search(box) { $0.name = "nessuno" }.isEmpty)
    }

    @Test func respectsSubfoldersAndHiddenFiles() throws {
        let box = try Sandbox()
        try makeTree(box)
        #expect(search(box) { $0.name = "*.txt"; $0.includeSubfolders = false } == ["Note.TXT", "relazione finale.txt"])
        #expect(search(box) { $0.name = "*.txt"; $0.includeHidden = true } == [
            ".nascosta/dentro.txt", "Note.TXT", "docs/.segreto.txt", "docs/sub/appunti.txt", "relazione finale.txt",
        ])
        // No criteria: every visible file and folder.
        #expect(search(box).count == 8)
    }

    @Test func findsByContent() throws {
        let box = try Sandbox()
        try makeTree(box)
        #expect(search(box) { $0.text = "bilancio" }
            == ["docs/relazione-bozza.md", "docs/sub/appunti.txt", "relazione finale.txt"])
        #expect(search(box) { $0.text = "bilancio"; $0.caseSensitive = true }
            == ["docs/sub/appunti.txt", "relazione finale.txt"])
        #expect(search(box) { $0.text = "bilancio"; $0.name = "*.txt" } == ["docs/sub/appunti.txt", "relazione finale.txt"])
        #expect(search(box) { $0.text = "È IN ORDINE" } == ["relazione finale.txt"])
    }

    @Test func findsTextAcrossReadBoundariesAndInUTF16() throws {
        let box = try Sandbox()
        // The text straddles the first megabyte.
        let padding = String(repeating: "x", count: (1 << 20) - 4)
        let big = try box.file("grande.txt", padding + "cercami qui" + String(repeating: "y", count: 2000))
        #expect(FileSearch.file(big, contains: "cercami qui", caseSensitive: true))
        #expect(FileSearch.file(big, contains: "CERCAMI QUI", caseSensitive: false))
        #expect(!FileSearch.file(big, contains: "non c'è", caseSensitive: false))

        let windows = box.url("windows.txt")
        try "Testo salvato da Blocco note: perché".write(to: windows, atomically: true, encoding: .utf16)
        #expect(FileSearch.file(windows, contains: "blocco NOTE", caseSensitive: false))
        #expect(FileSearch.file(windows, contains: "perché", caseSensitive: true))
        #expect(!FileSearch.file(windows, contains: "assente", caseSensitive: false))
        #expect(!FileSearch.file(box.url("non-esiste.txt"), contains: "x", caseSensitive: false))
    }

    @Test func filtersBySize() throws {
        let box = try Sandbox()
        try box.file("piccolo.txt", String(repeating: "a", count: 10))
        try box.file("medio.txt", String(repeating: "a", count: 1500))
        try box.file("dir/grande.txt", String(repeating: "a", count: 50_000))
        #expect(search(box) { $0.minimumSize = 1500 } == ["dir/grande.txt", "medio.txt"])
        #expect(search(box) { $0.maximumSize = 1500 } == ["medio.txt", "piccolo.txt"])
        #expect(search(box) { $0.minimumSize = 11; $0.maximumSize = 49_999 } == ["medio.txt"])
        // With a size limit folders are left out, even a limit they would pass.
        #expect(search(box) { $0.minimumSize = 0 } == ["dir/grande.txt", "medio.txt", "piccolo.txt"])
        #expect(search(box) { $0.minimumSize = 1500; $0.name = "medio" } == ["medio.txt"])
    }

    @Test func filtersByDate() throws {
        let box = try Sandbox()
        func file(_ name: String, daysAgo: Double) throws {
            let url = try box.file(name)
            try FileManager.default.setAttributes(
                [.modificationDate: Date().addingTimeInterval(-daysAgo * 86_400)], ofItemAtPath: url.path)
        }
        try file("oggi.txt", daysAgo: 0)
        try file("settimana.txt", daysAgo: 5)
        try file("vecchio.txt", daysAgo: 400)
        let now = Date()
        #expect(search(box) { $0.modifiedFrom = now.addingTimeInterval(-7 * 86_400) } == ["oggi.txt", "settimana.txt"])
        #expect(search(box) { $0.modifiedTo = now.addingTimeInterval(-30 * 86_400) } == ["vecchio.txt"])
        #expect(search(box) {
            $0.modifiedFrom = now.addingTimeInterval(-10 * 86_400)
            $0.modifiedTo = now.addingTimeInterval(-86_400)
        } == ["settimana.txt"])
        #expect(search(box) { $0.modifiedFrom = now.addingTimeInterval(86_400) }.isEmpty)
    }

    @Test func stopsWhenCancelled() throws {
        let box = try Sandbox()
        try makeTree(box)
        let search = FileSearch(SearchCriteria(directory: box.root))
        search.cancel()
        let summary = search.run()
        #expect(summary.cancelled)
        #expect(summary.found == 0)
    }
}
