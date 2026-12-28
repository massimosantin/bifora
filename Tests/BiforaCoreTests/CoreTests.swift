import Foundation
import Testing
@testable import BiforaCore

/// A scratch directory removed when the fixture goes away.
final class Sandbox {
    let root: URL
    private let fm = FileManager.default

    init() throws {
        root = fm.temporaryDirectory
            .appendingPathComponent("BiforaTests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? fm.removeItem(at: root) }

    func url(_ relative: String) -> URL { root.appendingPathComponent(relative) }

    @discardableResult
    func file(_ relative: String, _ content: String = "x") throws -> URL {
        let target = url(relative)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: target, atomically: true, encoding: .utf8)
        return target
    }

    @discardableResult
    func dir(_ relative: String) throws -> URL {
        let target = url(relative)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }

    func read(_ relative: String) -> String? {
        try? String(contentsOf: url(relative), encoding: .utf8)
    }

    func exists(_ relative: String) -> Bool {
        (try? url(relative).checkResourceIsReachable()) ?? false
    }

    func names(_ relative: String = "") -> [String] {
        ((try? fm.contentsOfDirectory(atPath: url(relative).path)) ?? []).sorted()
    }
}

@Suite struct FileItemTests {
    @Test func splitsNameAndExtension() {
        func item(_ name: String, dir: Bool = false) -> FileItem {
            FileItem(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, isDirectory: dir)
        }
        #expect(item("report.final.pdf").baseName == "report.final")
        #expect(item("report.final.pdf").ext == "pdf")
        #expect(item(".gitignore").baseName == ".gitignore")
        #expect(item(".gitignore").ext == "")
        #expect(item("Makefile").ext == "")
        #expect(item("trailing.").baseName == "trailing.")
        #expect(item("my.folder", dir: true).baseName == "my.folder")
        #expect(item("my.folder", dir: true).ext == "")
    }
}

@Suite struct DirectoryLoaderTests {
    @Test func hidesHiddenFilesUnlessAsked() throws {
        let box = try Sandbox()
        try box.file("visible.txt")
        try box.file(".hidden")
        #expect(try DirectoryLoader.load(box.root, showHidden: false).map(\.name) == ["visible.txt"])
        #expect(try DirectoryLoader.load(box.root, showHidden: true).map(\.name).sorted() == [".hidden", "visible.txt"])
    }

    @Test func reportsSizesAndFollowsDirectorySymlinks() throws {
        let box = try Sandbox()
        try box.file("data.bin", "12345")
        try box.dir("real")
        try FileManager.default.createSymbolicLink(atPath: box.url("link").path, withDestinationPath: "real")

        let items = try DirectoryLoader.load(box.root, showHidden: false)
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })
        #expect(byName["data.bin"]?.size == 5)
        #expect(byName["data.bin"]?.isDirectory == false)
        #expect(byName["real"]?.isNavigable == true)
        #expect(byName["link"]?.isSymlink == true)
        #expect(byName["link"]?.isNavigable == true)
    }

    @Test func sortsDirectoriesFirst() throws {
        let box = try Sandbox()
        try box.file("b.txt", "1")
        try box.file("a10.txt", "333")
        try box.file("a2.md", "22")
        try box.dir("zeta")
        try box.dir("alpha")
        let items = try DirectoryLoader.load(box.root, showHidden: false)

        let byName = DirectoryLoader.sort(items, by: FileSortOrder(key: .name, ascending: true))
        #expect(byName.map(\.name) == ["alpha", "zeta", "a2.md", "a10.txt", "b.txt"])

        let byNameDesc = DirectoryLoader.sort(items, by: FileSortOrder(key: .name, ascending: false))
        #expect(byNameDesc.map(\.name) == ["zeta", "alpha", "b.txt", "a10.txt", "a2.md"])

        let bySizeDesc = DirectoryLoader.sort(items, by: FileSortOrder(key: .size, ascending: false))
        #expect(bySizeDesc.map(\.name) == ["alpha", "zeta", "a10.txt", "a2.md", "b.txt"])

        let byExt = DirectoryLoader.sort(items, by: FileSortOrder(key: .ext, ascending: true))
        #expect(byExt.map(\.name) == ["alpha", "zeta", "a2.md", "a10.txt", "b.txt"])
    }

    @Test func matchesWildcards() {
        #expect(Wildcard.matches("Photo.JPG", pattern: "*.jpg"))
        #expect(Wildcard.matches("notes.txt", pattern: "*.md; *.txt"))
        #expect(Wildcard.matches("Makefile", pattern: "*.*"))
        #expect(!Wildcard.matches("notes.txt", pattern: "*.md"))
        #expect(!Wildcard.matches("notes.txt", pattern: " ; "))
    }
}

@Suite struct TransferPlanTests {
    @Test func copiesIntoExistingDirectory() throws {
        let box = try Sandbox()
        let src = try box.file("a.txt")
        let dest = try box.dir("dest")
        let pairs = try TransferPlan.resolve(sources: [src], typed: dest.path, relativeTo: box.root)
        #expect(pairs.map(\.destination.path) == [dest.appendingPathComponent("a.txt").path])
    }

    @Test func singleSourceWithNewNameIsARename() throws {
        let box = try Sandbox()
        let src = try box.file("a.txt")
        let pairs = try TransferPlan.resolve(sources: [src], typed: "b.txt", relativeTo: box.root)
        #expect(pairs.map(\.destination.path) == [box.url("b.txt").standardizedFileURL.path])
    }

    @Test func trailingSlashOrManySourcesMeanDirectory() throws {
        let box = try Sandbox()
        let a = try box.file("a.txt")
        let b = try box.file("b.txt")
        let slash = try TransferPlan.resolve(sources: [a], typed: "new/", relativeTo: box.root)
        #expect(slash[0].destination.path.hasSuffix("/new/a.txt"))
        let many = try TransferPlan.resolve(sources: [a, b], typed: "new", relativeTo: box.root)
        #expect(many.map { $0.destination.lastPathComponent } == ["a.txt", "b.txt"])
        #expect(many.allSatisfy { $0.destination.deletingLastPathComponent().lastPathComponent == "new" })
    }

    @Test func rejectsSameLocationAndSelfNesting() throws {
        let box = try Sandbox()
        let file = try box.file("a.txt")
        let dir = try box.dir("folder")
        #expect(throws: FileOperationError.sameFile("a.txt")) {
            try TransferPlan.resolve(sources: [file], typed: box.root.path, relativeTo: box.root)
        }
        #expect(throws: FileOperationError.intoItself("folder")) {
            try TransferPlan.resolve(sources: [dir], typed: "folder/sub/", relativeTo: box.root)
        }
        #expect(throws: FileOperationError.emptyDestination) {
            try TransferPlan.resolve(sources: [file], typed: "  ", relativeTo: box.root)
        }
    }

    @Test func tellsAMergeOfFoldersFromARename() throws {
        let box = try Sandbox()
        let dir = try box.dir("one")
        let file = try box.file("a.txt")
        #expect(TransferPlan.mergesFolders(dir, into: try box.dir("two")))
        #expect(!TransferPlan.mergesFolders(dir, into: box.url("free")))
        #expect(!TransferPlan.mergesFolders(dir, into: file))
        #expect(!TransferPlan.mergesFolders(file, into: dir))
        // Only the capitals change: the same folder.
        #expect(!TransferPlan.mergesFolders(dir, into: box.url("ONE")))
    }

    @Test func rejectsSelfNestingThroughALink() throws {
        let box = try Sandbox()
        let dir = try box.dir("folder/sub")
        try FileManager.default.createSymbolicLink(at: box.url("alias"), withDestinationURL: box.url("folder"))
        // The path typed does not start with the folder's own path.
        #expect(throws: FileOperationError.intoItself("folder")) {
            try TransferPlan.resolve(sources: [box.url("folder")], typed: "alias/sub/", relativeTo: box.root)
        }
        // Into a sibling is fine.
        #expect(try TransferPlan.resolve(sources: [dir], typed: "alias/", relativeTo: box.root).count == 1)
    }
}

@Suite struct FileOperationTests {
    @Test func copiesATreeKeepingSymlinks() throws {
        let box = try Sandbox()
        try box.file("src/one.txt", "one")
        try box.file("src/deep/two.txt", "two")
        try box.dir("src/empty")
        try FileManager.default.createSymbolicLink(atPath: box.url("src/link").path, withDestinationPath: "one.txt")

        let op = FileOperation.copy([TransferPair(source: box.url("src"), destination: box.url("out/copy"))])
        let summary = op.run()

        #expect(summary.failures.isEmpty && !summary.cancelled)
        #expect(box.read("out/copy/one.txt") == "one")
        #expect(box.read("out/copy/deep/two.txt") == "two")
        #expect(box.exists("out/copy/empty"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: box.url("out/copy/link").path) == "one.txt")
        #expect(box.read("src/one.txt") == "one")
    }

    @Test func reportsProgressUpToCompletion() throws {
        let box = try Sandbox()
        try box.file("src/a.txt", String(repeating: "a", count: 4096))
        try box.file("src/b.txt", String(repeating: "b", count: 4096))
        let op = FileOperation.copy([TransferPair(source: box.url("src"), destination: box.url("dst"))])
        var fractions: [Double] = []
        op.onProgress = { if let f = $0.fraction { fractions.append(f) } }
        _ = op.run()
        #expect(fractions.allSatisfy { $0 >= 0 && $0 <= 1 })
        #expect(fractions == fractions.sorted())
    }

    @Test func conflictCanSkipOrOverwrite() throws {
        let box = try Sandbox()
        try box.file("src/a.txt", "new")
        try box.file("dst/a.txt", "old")
        let pair = TransferPair(source: box.url("src/a.txt"), destination: box.url("dst/a.txt"))

        let skipping = FileOperation.copy([pair])
        skipping.onConflict = { _, _ in .skip }
        _ = skipping.run()
        #expect(box.read("dst/a.txt") == "old")

        let overwriting = FileOperation.copy([pair])
        overwriting.onConflict = { _, _ in .overwrite }
        _ = overwriting.run()
        #expect(box.read("dst/a.txt") == "new")
    }

    @Test func overwriteAllAsksOnlyOnce() throws {
        let box = try Sandbox()
        try box.file("src/a.txt", "A")
        try box.file("src/b.txt", "B")
        try box.file("dst/a.txt", "old")
        try box.file("dst/b.txt", "old")
        let op = FileOperation.copy([TransferPair(source: box.url("src"), destination: box.url("dst"))])
        var questions = 0
        op.onConflict = { _, _ in
            questions += 1
            return .overwriteAll
        }
        _ = op.run()
        #expect(questions == 1)
        #expect(box.read("dst/a.txt") == "A" && box.read("dst/b.txt") == "B")
    }

    @Test func cancelFromConflictStopsTheJob() throws {
        let box = try Sandbox()
        try box.file("src/a.txt", "A")
        try box.file("dst/a.txt", "old")
        let op = FileOperation.copy([TransferPair(source: box.url("src/a.txt"), destination: box.url("dst/a.txt"))])
        op.onConflict = { _, _ in .cancel }
        #expect(op.run().cancelled)
        #expect(box.read("dst/a.txt") == "old")
    }

    @Test func moveMergesIntoExistingDirectory() throws {
        let box = try Sandbox()
        try box.file("src/new.txt", "new")
        try box.file("src/sub/inner.txt", "inner")
        try box.file("dst/kept.txt", "kept")
        try box.file("dst/sub/other.txt", "other")

        let op = FileOperation.move([TransferPair(source: box.url("src"), destination: box.url("dst"))])
        let summary = op.run()

        #expect(summary.failures.isEmpty)
        #expect(box.names("dst") == ["kept.txt", "new.txt", "sub"])
        #expect(box.names("dst/sub") == ["inner.txt", "other.txt"])
        #expect(!box.exists("src"))
    }

    @Test func moveRenamesAndCanChangeOnlyTheCase() throws {
        let box = try Sandbox()
        try box.file("report.txt", "data")

        _ = FileOperation.move([TransferPair(source: box.url("report.txt"), destination: box.url("renamed.txt"))]).run()
        #expect(box.names() == ["renamed.txt"])

        let summary = FileOperation.move(
            [TransferPair(source: box.url("renamed.txt"), destination: box.url("RENAMED.txt"))]).run()
        #expect(summary.failures.isEmpty)
        #expect(box.names() == ["RENAMED.txt"])
        #expect(box.read("RENAMED.txt") == "data")
    }

    @Test func copyingAFileOntoItselfFailsWithoutDataLoss() throws {
        let box = try Sandbox()
        let file = try box.file("a.txt", "precious")
        let op = FileOperation.copy([TransferPair(source: file, destination: file)])
        op.onConflict = { _, _ in .overwrite }
        let summary = op.run()
        #expect(summary.failures.count == 1)
        #expect(box.read("a.txt") == "precious")
    }

    @Test func failuresDoNotStopTheRemainingItems() throws {
        let box = try Sandbox()
        try box.file("good.txt", "ok")
        let op = FileOperation.copy([
            TransferPair(source: box.url("missing.txt"), destination: box.url("out/missing.txt")),
            TransferPair(source: box.url("good.txt"), destination: box.url("out/good.txt")),
        ])
        let summary = op.run()
        #expect(summary.failures.map(\.url.lastPathComponent) == ["missing.txt"])
        #expect(box.read("out/good.txt") == "ok")
    }

    @Test func deletesPermanently() throws {
        let box = try Sandbox()
        try box.file("gone/inner.txt")
        try box.file("stay.txt")
        let summary = FileOperation.remove([box.url("gone")], toTrash: false).run()
        #expect(summary.failures.isEmpty)
        #expect(box.names() == ["stay.txt"])
    }

    @Test func cancelledBeforeStartDoesNothing() throws {
        let box = try Sandbox()
        try box.file("a.txt")
        let op = FileOperation.remove([box.url("a.txt")], toTrash: false)
        op.cancel()
        #expect(op.run().cancelled)
        #expect(box.exists("a.txt"))
    }

    @Test func asksBeforeDeletingWhatCannotGoToTheTrash() throws {
        let box = try Sandbox()
        for name in ["a.txt", "b.txt", "c.txt", "d.txt"] { try box.file(name) }
        let op = FileOperation.remove(["a.txt", "b.txt", "c.txt", "d.txt"].map(box.url), toTrash: true)
        op.moveToTrash = { _ in throw CocoaError(.featureUnsupported) }
        var answers: [FileOperation.TrashChoice] = [.skip, .delete, .deleteAll]
        var asked: [String] = []
        op.onTrashFailed = { url, _ in
            asked.append(url.lastPathComponent)
            return answers.removeFirst()
        }
        let summary = op.run()
        #expect(summary.failures.isEmpty)
        // "Delete all" answers for the ones after it too.
        #expect(asked == ["a.txt", "b.txt", "c.txt"])
        #expect(box.names() == ["a.txt"])
    }

    @Test func trashFailureWithoutAQuestionDeletesNothing() throws {
        let box = try Sandbox()
        try box.file("a.txt")
        let op = FileOperation.remove([box.url("a.txt")], toTrash: true)
        op.moveToTrash = { _ in throw CocoaError(.featureUnsupported) }
        #expect(op.run().failures.count == 1)
        #expect(box.exists("a.txt"))
    }

    @Test func cancellingTheTrashQuestionStops() throws {
        let box = try Sandbox()
        try box.file("a.txt")
        try box.file("b.txt")
        let op = FileOperation.remove([box.url("a.txt"), box.url("b.txt")], toTrash: true)
        op.moveToTrash = { _ in throw CocoaError(.featureUnsupported) }
        op.onTrashFailed = { _, _ in .cancel }
        #expect(op.run().cancelled)
        #expect(box.names() == ["a.txt", "b.txt"])
    }

    @Test func copiesALargeTree() throws {
        let box = try Sandbox()
        var expected: [String: String] = [:]
        for top in 0..<8 {
            var path = "src/top\(top)"
            for depth in 0..<(top % 5 + 1) {
                path += "/level \(depth)"
                for n in 0..<25 {
                    let name = "\(path)/file\(n).txt"
                    let content = String(repeating: "\(top)-\(depth)-\(n);", count: n * 40)
                    try box.file(name, content)
                    expected[name] = content
                }
            }
        }
        try box.dir("src/empty/inside")
        try box.file("src/.hidden", "h")
        try FileManager.default.createSymbolicLink(atPath: box.url("src/link").path, withDestinationPath: "top0")
        let op = FileOperation.copy([TransferPair(source: box.url("src"), destination: box.url("dst"))])
        var fractions: [Double] = []
        op.onProgress = { if let f = $0.fraction { fractions.append(f) } }
        let summary = op.run()
        #expect(summary.failures.isEmpty)
        for (name, content) in expected {
            #expect(box.read("dst" + name.dropFirst(3)) == content)
        }
        #expect(box.names("dst/empty") == ["inside"])
        #expect(box.read("dst/.hidden") == "h")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: box.url("dst/link").path) == "top0")
        #expect(fractions == fractions.sorted())
        #expect(fractions.last == 1)
    }

    @Test func movingKeepsTheFoldersDates() throws {
        let box = try Sandbox()
        try box.file("src/sub/a.txt")
        let old = Date(timeIntervalSince1970: 1_000_000_000)
        for path in ["src/sub", "src"] {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: box.url(path).path)
        }
        // Not a rename: the same way as across volumes, one item at a time.
        let op = FileOperation.move([TransferPair(source: box.url("src"), destination: box.url("dst"))])
        op.forcesCopy = true
        #expect(op.run().failures.isEmpty)
        #expect(!box.exists("src"))
        for path in ["dst/sub", "dst"] {
            let date = try FileManager.default.attributesOfItem(atPath: box.url(path).path)[.modificationDate] as? Date
            #expect(date == old)
        }
    }

    @Test func remakesNamedPipes() throws {
        let box = try Sandbox()
        try box.dir("src")
        #expect(mkfifo(box.url("src/pipe").path, 0o640) == 0)
        let summary = FileOperation.copy([TransferPair(source: box.url("src"), destination: box.url("dst"))]).run()
        #expect(summary.failures.isEmpty)
        var info = stat()
        #expect(lstat(box.url("dst/pipe").path, &info) == 0)
        #expect(info.st_mode & S_IFMT == S_IFIFO)
        #expect(info.st_mode & 0o777 == 0o640)
    }

    @Test func measuresTreeSize() throws {
        let box = try Sandbox()
        try box.file("t/a.txt", "12345")
        try box.file("t/sub/b.txt", "123")
        #expect(FileOperation.treeSize(box.url("t")) == 8)
        #expect(FileOperation.treeSize(box.url("t/a.txt")) == 5)
        #expect(FileOperation.treeSize(box.url("nope")) == 0)
    }
}
