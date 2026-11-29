import Foundation
import Testing
@testable import BiforaCore

@Suite struct ArchiveNameTests {
    @Test func recognisesArchivesByName() {
        #expect(Archive.isArchiveName("foto.zip"))
        #expect(Archive.isArchiveName("Backup.TAR.GZ"))
        #expect(Archive.isArchiveName("a.7z"))
        #expect(!Archive.isArchiveName("note.txt"))
        #expect(!Archive.isArchiveName(".zip"))
        #expect(Archive.canCreate(named: "x.tgz"))
        #expect(!Archive.canCreate(named: "x.rar"))
        #expect(!Archive.canCreate(named: "x.txt"))
    }

    @Test func stripsTheWholeArchiveExtension() {
        #expect(Archive.baseName(of: "progetto.tar.gz") == "progetto")
        #expect(Archive.baseName(of: "progetto.zip") == "progetto")
        #expect(Archive.baseName(of: "v1.2.tgz") == "v1.2")
        #expect(Archive.baseName(of: "altro.docx") == "altro")
    }

    @Test func escapesGlobCharactersInMemberNames() {
        #expect(ArchiveJob.pattern(for: "dir/però [1]*.txt") == "dir/però \\[1\\]\\*.txt")
        #expect(ArchiveJob.pattern(for: "plain/name.txt") == "plain/name.txt")
    }
}

@Suite struct ArchiveListingTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func parsesTarListings() {
        let output = """
            -rw-r--r--  0 501    0           5 Nov 27 19:35 però [1]*.txt
            drwxr-xr-x  0 massimo wheel       0 Nov 27 19:35 ./Cartella uno/
            lrwxr-xr-x  0 massimo wheel       0 Nov 27 19:35 ./Cartella uno/link -> a.txt
            -rw-r--r--  0 Domain Users staff 1234567890 Jan 15  2023 Cartella uno/a b.txt
            -rw-r--r--  0 0      0          12 Dec  3 08:05 dicembre.txt
            -rw-r--r--  0 0      0           1 Nov 27 19:35 ../fuori.txt
            tar: a stray message
            """
        let entries = Archive.parse(output, now: date(2026, 11, 28), calendar: utc)
        #expect(entries.map(\.path) == [
            "però [1]*.txt", "Cartella uno", "Cartella uno/link", "Cartella uno/a b.txt", "dicembre.txt",
        ])
        #expect(entries[0].size == 5)
        #expect(entries[0].modified == date(2026, 11, 27, 19, 35))
        #expect(entries[1].isDirectory)
        #expect(entries[2].isSymlink)
        #expect(entries[3].size == 1_234_567_890)
        #expect(entries[3].modified == date(2023, 1, 15))
        // A month still to come this year belongs to last year.
        #expect(entries[4].modified == date(2025, 12, 3, 8, 5))
    }

    @Test func normalisesMemberPaths() {
        #expect(Archive.normalise("./a/b/") == "a/b")
        #expect(Archive.normalise("/abs/file") == "abs/file")
        #expect(Archive.normalise("a/../b") == nil)
        #expect(Archive.normalise("./") == nil)
    }

    @Test func addsTheDirectoriesTheArchiveLeavesOut() {
        func file(_ path: String, _ size: Int64) -> ArchiveEntry {
            ArchiveEntry(path: path, isDirectory: false, isSymlink: false, size: size, modified: nil)
        }
        let listing = ArchiveListing(entries: [file("a/b/c.txt", 3), file("a/d.txt", 4), file("top.txt", 1)])
        #expect(listing.children(of: "").map(\.path).sorted() == ["a", "top.txt"])
        #expect(listing.children(of: "a").map(\.path).sorted() == ["a/b", "a/d.txt"])
        #expect(listing.children(of: "a/b").map(\.path) == ["a/b/c.txt"])
        #expect(listing.containsDirectory(""))
        #expect(listing.containsDirectory("a/b"))
        #expect(!listing.containsDirectory("a/d.txt"))
        #expect(!listing.containsDirectory("nope"))
        #expect(listing.treeSize(of: "a") == 7)
        #expect(listing.treeSize(of: "") == 8)
    }
}

@Suite struct ArchiveRoundTripTests {
    /// A tree with names that need care: spaces, accents, glob characters.
    private func makeTree(_ box: Sandbox) throws {
        try box.file("src/però [1]*.txt", "ciao")
        try box.file("src/Cartella uno/a.txt", "abc")
        try box.file("src/Cartella uno/sub/b.txt", "x")
        try box.file("src/Cartella uno/.nascosto", "h")
        try box.file("src/-trattino.txt", "t")
        try box.file("src/.DS_Store", "junk")
    }

    @Test(arguments: ["t.zip", "t.tar.gz", "t.7z", "t.tar"])
    func createsListsAndExtracts(name: String) throws {
        let box = try Sandbox()
        try makeTree(box)
        let archive = box.url(name)
        var added: [String] = []
        let create = try ArchiveJob.create(
            archive, from: box.url("src"), names: ["però [1]*.txt", "Cartella uno", "-trattino.txt", ".DS_Store"])
        create.onItem = { added.append($0) }
        try create.run()
        #expect(added.count >= 5)

        // Browsing: the top, then a directory.
        let top = try Archive.items(at: ArchiveLocation(archive: archive, innerPath: ""), showHidden: false)
        #expect(top.map(\.name).sorted() == ["-trattino.txt", "Cartella uno", "però [1]*.txt"])
        let folder = try #require(top.first { $0.name == "Cartella uno" })
        #expect(folder.isDirectory)
        #expect(folder.url.path == archive.appendingPathComponent("Cartella uno").path)
        let file = try #require(top.first { $0.name == "però [1]*.txt" })
        #expect(file.size == 4)
        #expect(file.modified != nil)

        let inside = ArchiveLocation(archive: archive, innerPath: "Cartella uno")
        #expect(try Archive.items(at: inside, showHidden: false).map(\.name).sorted() == ["a.txt", "sub"])
        #expect(try Archive.items(at: inside, showHidden: true).map(\.name).sorted() == [".nascosto", "a.txt", "sub"])
        #expect(try Archive.list(archive).treeSize(of: "Cartella uno") == 5)
        #expect(throws: ArchiveError.notFound("nope")) {
            try Archive.items(at: ArchiveLocation(archive: archive, innerPath: "nope"), showHidden: true)
        }

        // Extracting some members keeps their paths and leaves the rest.
        try box.dir("out")
        try ArchiveJob.extract(archive, paths: ["Cartella uno/sub", "però [1]*.txt"], to: box.url("out")).run()
        #expect(box.read("out/però [1]*.txt") == "ciao")
        #expect(box.read("out/Cartella uno/sub/b.txt") == "x")
        #expect(!box.exists("out/Cartella uno/a.txt"))

        // Extracting everything.
        try box.dir("all")
        try ArchiveJob.extract(archive, paths: nil, to: box.url("all")).run()
        #expect(box.read("all/Cartella uno/a.txt") == "abc")
        #expect(box.read("all/-trattino.txt") == "t")
        #expect(box.read("all/Cartella uno/.nascosto") == "h")
    }

    @Test func findsTheArchiveInAPath() throws {
        let box = try Sandbox()
        try box.file("dir/a.zip", "not really a zip")
        try box.dir("dir/real")
        let standard = box.url("dir/a.zip").standardizedFileURL
        #expect(Archive.locate(box.url("dir/a.zip")) == ArchiveLocation(archive: standard, innerPath: ""))
        #expect(Archive.locate(box.url("dir/a.zip/x/y")) == ArchiveLocation(archive: standard, innerPath: "x/y"))
        #expect(Archive.locate(box.url("dir/real")) == nil)
        #expect(Archive.locate(box.url("dir")) == nil)
        #expect(Archive.locate(box.url("dir/gone/deeper")) == nil)
    }

    @Test func reportsFilesThatAreNotArchives() throws {
        let box = try Sandbox()
        try box.file("fake.zip", "plain text")
        #expect(throws: ArchiveError.self) { try Archive.list(box.url("fake.zip")) }
    }

    @Test func noticesWhenTheArchiveChanges() throws {
        let box = try Sandbox()
        try box.file("src/one.txt", "1")
        try box.file("src/two.txt", "22")
        let archive = box.url("c.zip")
        try ArchiveJob.create(archive, from: box.url("src"), names: ["one.txt"]).run()
        #expect(try Archive.list(archive).entries.map(\.path) == ["one.txt"])
        try FileManager.default.removeItem(at: archive)
        try ArchiveJob.create(archive, from: box.url("src"), names: ["one.txt", "two.txt"]).run()
        #expect(try Archive.list(archive).entries.map(\.path).sorted() == ["one.txt", "two.txt"])
    }

    @Test func failsOnMissingMembersAndCancellation() throws {
        let box = try Sandbox()
        try box.file("src/one.txt", "1")
        let archive = box.url("c.zip")
        try ArchiveJob.create(archive, from: box.url("src"), names: ["one.txt"]).run()
        try box.dir("out")
        #expect(throws: ArchiveError.self) {
            try ArchiveJob.extract(archive, paths: ["missing.txt"], to: box.url("out")).run()
        }
        let cancelled = ArchiveJob.extract(archive, paths: nil, to: box.url("out"))
        cancelled.cancel()
        #expect(throws: ArchiveError.cancelled) { try cancelled.run() }
        #expect(!box.exists("out/one.txt"))
    }

    @Test func protectsZipsWithAPassword() throws {
        let box = try Sandbox()
        try box.file("src/secret.txt", "the key is 42")
        try box.file("src/d/inner.txt", "inner")
        #expect(Archive.canEncrypt(named: "a.ZIP") && !Archive.canEncrypt(named: "a.7z") && !Archive.canEncrypt(named: ".zip"))
        #expect(throws: ArchiveError.cannotEncrypt("a.7z")) {
            try ArchiveJob.create(box.url("a.7z"), from: box.url("src"), names: ["secret.txt"], passphrase: "x")
        }

        let archive = box.url("locked.zip")
        try ArchiveJob.create(archive, from: box.url("src"), names: ["secret.txt", "d"], passphrase: "sesamo").run()
        // The names can be read without the password, not the contents.
        #expect(try Archive.list(archive).entries.map(\.path).sorted() == ["d", "d/inner.txt", "secret.txt"])
        let data = try Data(contentsOf: archive)
        #expect(data.range(of: Data("the key is 42".utf8)) == nil)

        try box.dir("none")
        #expect(throws: ArchiveError.needsPassphrase) { try ArchiveJob.extract(archive, paths: nil, to: box.url("none")).run() }
        try box.dir("wrong")
        #expect(throws: ArchiveError.needsPassphrase) {
            try ArchiveJob.extract(archive, paths: ["secret.txt"], to: box.url("wrong"), passphrase: "nope").run()
        }
        try box.dir("right")
        try ArchiveJob.extract(archive, paths: nil, to: box.url("right"), passphrase: "sesamo").run()
        #expect(try String(contentsOf: box.url("right/secret.txt"), encoding: .utf8) == "the key is 42")
        #expect(box.exists("right/d/inner.txt"))

        // A plain archive does not mind a password.
        let plain = box.url("plain.zip")
        try ArchiveJob.create(plain, from: box.url("src"), names: ["secret.txt"]).run()
        try box.dir("plain")
        try ArchiveJob.extract(plain, paths: nil, to: box.url("plain"), passphrase: "anything").run()
        #expect(box.exists("plain/secret.txt"))
        #expect(Archive.complainsOfPassphrase("a.txt: Incorrect passphrase: Unknown error: -1"))
        #expect(!Archive.complainsOfPassphrase("Can't create 'x'"))
    }
}
