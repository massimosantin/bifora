import Foundation
import Testing
@testable import BiforaCore

/// A folder opened through a symbolic link is that folder, seen from the link.
@Suite struct LinkedFolderTests {
    /// `real` with two files and a subfolder; `link` to it, `chain` to the
    /// link, and `broken`, which leads nowhere.
    private func makeBox() throws -> Sandbox {
        let box = try Sandbox()
        try box.file("real/a.txt", "needle")
        try box.file("real/sub/b.txt", "needle")
        try box.file("real/.hidden", "x")
        let fm = FileManager.default
        try fm.createSymbolicLink(atPath: box.url("link").path, withDestinationPath: "real")
        try fm.createSymbolicLink(atPath: box.url("chain").path, withDestinationPath: "link")
        try fm.createSymbolicLink(atPath: box.url("broken").path, withDestinationPath: "nowhere")
        return box
    }

    @Test func listsTheFolderUnderTheLink() throws {
        let box = try makeBox()
        for name in ["link", "chain"] {
            let items = try DirectoryLoader.load(box.url(name), showHidden: false)
            #expect(Set(items.map(\.name)) == ["a.txt", "sub"])
            // Seen from the link, so that ".." goes back to where it is.
            #expect(items.allSatisfy { $0.url.deletingLastPathComponent().path == box.url(name).path })
            #expect(items.first { $0.name == "sub" }?.isNavigable == true)
            #expect(items.first { $0.name == "a.txt" }?.size == 6)
        }
        #expect(try DirectoryLoader.load(box.url("link/sub"), showHidden: false).map(\.name) == ["b.txt"])
        #expect(try DirectoryLoader.load(box.url("link"), showHidden: true).count == 3)
        #expect(throws: (any Error).self) { try DirectoryLoader.load(box.url("broken"), showHidden: false) }
        #expect(throws: (any Error).self) { try DirectoryLoader.load(box.url("real/a.txt"), showHidden: false) }
    }

    @Test func aLinkToAnApplicationIsAnApplication() throws {
        let box = try Sandbox()
        try box.file("Real.app/Contents/Info.plist")
        try FileManager.default.createSymbolicLink(atPath: box.url("Link.app").path, withDestinationPath: "Real.app")
        let items = try DirectoryLoader.load(box.root, showHidden: false)
        #expect(items.first { $0.name == "Link.app" }?.isPackage == true)
    }

    @Test func leavesPlainFoldersAlone() throws {
        let box = try makeBox()
        #expect(LinkedFolder.real(box.url("real")) == box.url("real"))
        #expect(LinkedFolder.real(box.url("broken")) == box.url("broken"))
        #expect(LinkedFolder.isFolder(box.url("chain")))
        #expect(!LinkedFolder.isFolder(box.url("broken")))
        #expect(!LinkedFolder.isFolder(box.url("real/a.txt")))
    }

    @Test func searchesInTheFolder() throws {
        let box = try makeBox()
        var criteria = SearchCriteria(directory: box.url("link"))
        criteria.name = "*.txt"
        let search = FileSearch(criteria)
        var found: [FileItem] = []
        search.onMatches = { found += $0 }
        _ = search.run()
        #expect(Set(found.map(\.url.path)) == [box.url("link/a.txt").path, box.url("link/sub/b.txt").path])

        let text = TextSearch(root: box.url("link"), gitRoot: nil, query: TextSearchQuery(text: "needle"))
        var matches: [TextMatch] = []
        text.onMatches = { matches += $0 }
        _ = text.run()
        #expect(Set(matches.map(\.path)) == ["a.txt", "sub/b.txt"])
    }

    @Test func aFoundLinkToAFolderIsAFolder() throws {
        let box = try makeBox()
        var criteria = SearchCriteria(directory: box.root)
        criteria.name = "link"
        let search = FileSearch(criteria)
        var found: [FileItem] = []
        search.onMatches = { found += $0 }
        _ = search.run()
        #expect(found.map(\.isNavigable) == [true])
    }

    @Test func comparesAndMeasuresTheFolder() throws {
        let box = try makeBox()
        let same = try DirectoryComparison(left: box.url("real"), right: box.url("link"), options: ComparisonOptions()).run()
        #expect(!same.isEmpty)
        #expect(same.allSatisfy { $0.left != nil && $0.right != nil })
        #expect(DiskUsage.scan(box.url("link")).folders == 2)
    }

    @Test func readsASelectedLinkForTheOtherUses() throws {
        let box = try makeBox()
        #expect(Set(ContextExport.collect([box.url("link")], base: box.root, gitRoot: nil).map(\.url.lastPathComponent)) == ["a.txt", "b.txt"])
        try box.file("real/sub/.env", "PASSWORD=x")
        #expect(Secrets.scan([box.url("link")]).map(\.url.lastPathComponent) == [".env"])
        let steps = SFTPTransfer.uploadSteps([box.url("link")], into: "/srv")
        #expect(steps.contains { $0.target == "/srv/link/sub/b.txt" })
    }

    /// git lists a link as one file: what it leads to, out of the repository,
    /// is read itself, and not the whole repository.
    @Test func inARepositoryReadsWhereALinkLeads() throws {
        let box = try Sandbox()
        try box.file("repo/own.txt", "needle")
        try box.file("repo/inner/here.txt", "needle")
        try box.file("outside/sub/far.txt", "needle")
        let fm = FileManager.default
        try fm.createSymbolicLink(atPath: box.url("repo/away").path, withDestinationPath: "../outside")
        try fm.createSymbolicLink(atPath: box.url("repo/near").path, withDestinationPath: "inner")
        try fm.createSymbolicLink(atPath: box.url("top").path, withDestinationPath: "repo")
        _ = try Git.run(["init", "-q"], in: box.url("repo"))

        func collected(_ item: String, _ root: String = "repo") -> [String] {
            ContextExport.collect([box.url(item)], base: box.url(root), gitRoot: box.url(root)).map(\.url.lastPathComponent)
        }
        #expect(collected("repo/away") == ["far.txt"])
        #expect(collected("repo/away/sub") == ["far.txt"])
        #expect(collected("repo/near") == ["here.txt"])
        #expect(collected("top/inner", "top") == ["here.txt"])
        #expect(collected("repo").contains("own.txt"))

        func found(_ folder: String, _ root: String = "repo") -> [String] {
            let search = TextSearch(root: box.url(folder), gitRoot: box.url(root), query: TextSearchQuery(text: "needle"))
            var matches: [TextMatch] = []
            search.onMatches = { matches += $0 }
            _ = search.run()
            return matches.map(\.path).sorted()
        }
        #expect(found("repo/away") == ["sub/far.txt"])
        #expect(found("repo/away/sub") == ["far.txt"])
        #expect(found("repo/near") == ["here.txt"])
        #expect(found("top", "top") == ["inner/here.txt", "own.txt"])
    }
}
