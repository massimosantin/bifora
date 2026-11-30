import Foundation
import Testing
@testable import BiforaCore

/// Changing what an archive holds: it is packed again in its own format.
struct ArchiveEditTests {
    private func paths(_ archive: URL) throws -> [String] {
        try Archive.list(archive).entries.filter { !$0.isDirectory }.map(\.path).sorted()
    }

    @Test(arguments: ["t.zip", "t.tar.gz", "t.7z", "t.tar"])
    func addsAndRemovesMembers(name: String) throws {
        let box = try Sandbox()
        try box.file("src/keep.txt", "k")
        try box.file("src/gone.txt", "g")
        try box.file("src/d/inner.txt", "i")
        try box.file("new/Nuwa.Lindale.App/README.md", "r")
        try box.file("new/però [1].txt", "nuovo")
        try box.file("new/keep.txt", "replaced")
        let archive = box.url(name)
        try ArchiveJob.create(archive, from: box.url("src"), names: ["keep.txt", "gone.txt", "d"]).run()

        try ArchiveEdit(archive, removing: ["gone.txt"], adding: [
            .init(source: box.url("new/Nuwa.Lindale.App"), member: "d/Nuwa.Lindale.App"),
            .init(source: box.url("new/però [1].txt"), member: "però [1].txt"),
            .init(source: box.url("new/keep.txt"), member: "keep.txt"),
        ]).run()

        #expect(try paths(archive) == ["d/Nuwa.Lindale.App/README.md", "d/inner.txt", "keep.txt", "però [1].txt"])
        try box.dir("out")
        try ArchiveJob.extract(archive, paths: nil, to: box.url("out")).run()
        #expect(box.read("out/keep.txt") == "replaced")
        #expect(box.read("out/però [1].txt") == "nuovo")
        // The scratch copy and the partial archive are gone.
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path).sorted() == ["new", "out", "src", name])
    }

    @Test func removingEverythingLeavesAnEmptyArchive() throws {
        let box = try Sandbox()
        try box.file("src/only.txt", "o")
        let archive = box.url("e.zip")
        try ArchiveJob.create(archive, from: box.url("src"), names: ["only.txt"]).run()
        try ArchiveEdit(archive, removing: ["only.txt"]).run()
        #expect(try Archive.list(archive).entries.isEmpty)
    }

    @Test func keepsTheArchiveWhenSomethingFails() throws {
        let box = try Sandbox()
        try box.file("src/a.txt", "a")
        let archive = box.url("k.zip")
        try ArchiveJob.create(archive, from: box.url("src"), names: ["a.txt"]).run()
        let before = try Data(contentsOf: archive)

        #expect(throws: ArchiveError.notFound("missing.txt")) {
            try ArchiveEdit(archive, removing: ["missing.txt"]).run()
        }
        let cancelled = ArchiveEdit(archive, removing: ["a.txt"])
        cancelled.cancel()
        #expect(throws: ArchiveError.cancelled) { try cancelled.run() }
        #expect(try Data(contentsOf: archive) == before)

        // Formats tar reads but cannot write stay read-only.
        try box.file("r.rar", "x")
        #expect(!ArchiveEdit.canEdit(box.url("r.rar")))
        #expect(throws: ArchiveError.readOnly) { try ArchiveEdit(box.url("r.rar"), removing: ["x"]).run() }
    }

    @Test func aProtectedZipStaysProtected() throws {
        let box = try Sandbox()
        try box.file("src/secret.txt", "the key is 42")
        try box.file("new/more.txt", "more secrets")
        let archive = box.url("locked.zip")
        try ArchiveJob.create(archive, from: box.url("src"), names: ["secret.txt"], passphrase: "sesamo").run()

        #expect(throws: ArchiveError.needsPassphrase) {
            try ArchiveEdit(archive, adding: [.init(source: box.url("new/more.txt"), member: "more.txt")]).run()
        }
        try ArchiveEdit(archive, adding: [.init(source: box.url("new/more.txt"), member: "more.txt")], passphrase: "sesamo").run()
        #expect(try paths(archive) == ["more.txt", "secret.txt"])
        let data = try Data(contentsOf: archive)
        #expect(data.range(of: Data("more secrets".utf8)) == nil)
        try box.dir("none")
        #expect(throws: ArchiveError.needsPassphrase) { try ArchiveJob.extract(archive, paths: nil, to: box.url("none")).run() }
    }
}
