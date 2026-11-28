import Foundation
import Testing
@testable import BiforaCore

@Suite struct MultiRenameTests {
    private let folder = URL(fileURLWithPath: "/nowhere/Photos")

    private func entries(_ names: String...) -> [RenameEntry] {
        names.map { RenameEntry(url: folder.appendingPathComponent($0)) }
    }

    private func names(_ entries: [RenameEntry], _ options: RenameOptions) -> [String] {
        MultiRename.plan(entries, options: options).items.map(\.newName)
    }

    @Test func fillsTheMasks() {
        var options = RenameOptions()
        #expect(names(entries("a.txt", "Notes.MD"), options) == ["a.txt", "Notes.MD"])
        options.nameMask = "[P]-[C]-[N]"
        options.counterStart = 8
        options.counterStep = 2
        options.counterDigits = 3
        #expect(names(entries("a.txt", "b.txt"), options) == ["Photos-008-a.txt", "Photos-010-b.txt"])

        options = RenameOptions()
        options.nameMask = "[N2-4]_[N1]_[N5-]_[X]"
        options.extensionMask = ""
        #expect(names(entries("abcdefg.jpg"), options) == ["bcd_a_efg_[X]"])
        options.nameMask = "[N9-12]"
        options.extensionMask = "[E]"
        #expect(names(entries("abc.txt"), options) == [".txt"])
        // A name without an extension keeps having none.
        options.nameMask = "x[N]"
        #expect(names(entries("README", ".gitignore"), options) == ["xREADME", "x.gitignore"])
        // An open bracket with no end is left as it is.
        options.nameMask = "[N] [open"
        #expect(names(entries("a.txt"), options) == ["a [open.txt"])
    }

    @Test func writesTheDate() {
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second) = (2026, 3, 7, 9, 5, 2)
        let date = Calendar.current.date(from: parts)!
        var options = RenameOptions()
        options.nameMask = "[Y]-[M]-[D] [h].[m].[s] [N]"
        #expect(names([RenameEntry(url: folder.appendingPathComponent("p.jpg"), modified: date)], options)
            == ["2026-03-07 09.05.02 p.jpg"])
    }

    @Test func replacesAndChangesCase() {
        var options = RenameOptions()
        options.search = "IMG"
        options.replacement = "photo"
        #expect(names(entries("img_001.JPG"), options) == ["photo_001.JPG"])
        options.matchesCase = true
        #expect(names(entries("img_001.JPG"), options) == ["img_001.JPG"])

        options = RenameOptions()
        options.usesRegularExpression = true
        options.search = #"^(\w+)_(\d+)"#
        options.replacement = "$2-$1"
        #expect(names(entries("img_001.jpg"), options) == ["001-img.jpg"])

        options = RenameOptions()
        options.letterCase = .lower
        #expect(names(entries("My File.JPG"), options) == ["my file.jpg"])
        options.letterCase = .upper
        #expect(names(entries("My File.jpg"), options) == ["MY FILE.JPG"])
        options.letterCase = .firstUpper
        #expect(names(entries("mY fILE.jpg"), options) == ["My file.jpg"])
        options.letterCase = .words
        #expect(names(entries("my old file.txt"), options) == ["My Old File.Txt"])
    }

    @Test func findsConflicts() throws {
        var options = RenameOptions()
        options.nameMask = "same"
        let plan = MultiRename.plan(entries("a.txt", "b.txt"), options: options).items
        #expect(plan.map(\.status) == [.duplicate, .duplicate])

        options.nameMask = ""
        options.extensionMask = ""
        #expect(MultiRename.plan(entries("a.txt"), options: options).items.map(\.status) == [.invalid])
        options.nameMask = "a/b"
        options.extensionMask = "[E]"
        #expect(MultiRename.plan(entries("a.txt"), options: options).items.map(\.status) == [.invalid])

        options = RenameOptions()
        options.usesRegularExpression = true
        options.search = "(unclosed"
        let broken = MultiRename.plan(entries("a.txt"), options: options)
        #expect(broken.regexError != nil)
        #expect(broken.items.map(\.status) == [.unchanged])

        // A file on disk that is not renamed is in the way; one that is
        // renamed away, or the same file in other capitals, is not.
        let box = try Sandbox()
        try box.file("one.txt")
        try box.file("two.txt")
        try box.file("other.txt")
        let real = [RenameEntry(url: box.url("one.txt")), RenameEntry(url: box.url("two.txt"))]
        options = RenameOptions()
        options.search = "one"
        options.replacement = "other"
        #expect(MultiRename.plan(real, options: options).items.map(\.status) == [.exists, .unchanged])
        // Two names swapped: each target is renamed away.
        try box.file("1.txt")
        try box.file("2.txt")
        options = RenameOptions()
        options.nameMask = "[C]"
        let swapped = [RenameEntry(url: box.url("2.txt")), RenameEntry(url: box.url("1.txt"))]
        #expect(MultiRename.plan(swapped, options: options).items.map(\.status) == [.rename, .rename])
        options = RenameOptions()
        options.letterCase = .upper
        #expect(MultiRename.plan(real, options: options).items.map(\.status) == [.rename, .rename])
    }

    @Test func renamesSwapsAndUndoes() throws {
        let box = try Sandbox()
        try box.file("a.txt", "A")
        try box.file("b.txt", "B")
        try box.file("c.txt", "C")
        let all = ["a.txt", "b.txt", "c.txt"].map { RenameEntry(url: box.url($0)) }

        // a and b swap names; c gets capitals.
        var options = RenameOptions()
        options.usesRegularExpression = true
        options.search = "^a"
        options.replacement = "x"
        var plan = MultiRename.plan(all, options: options).items
        plan = [
            RenamePlanItem(entry: all[0], newName: "b.txt", status: .rename),
            RenamePlanItem(entry: all[1], newName: "a.txt", status: .rename),
            RenamePlanItem(entry: all[2], newName: "C.TXT", status: .rename),
        ]
        let outcomes = MultiRename.apply(plan)
        #expect(outcomes.allSatisfy { $0.error == nil })
        #expect(box.read("a.txt") == "B")
        #expect(box.read("b.txt") == "A")
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path).sorted() == ["C.TXT", "a.txt", "b.txt"])

        // And back.
        let undo = MultiRename.apply(MultiRename.undoPlan(outcomes))
        #expect(undo.allSatisfy { $0.error == nil })
        #expect(box.read("a.txt") == "A")
        #expect(box.read("b.txt") == "B")
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path).sorted() == ["a.txt", "b.txt", "c.txt"])

        // A file that went away meanwhile is reported, the others renamed.
        try FileManager.default.removeItem(at: box.url("c.txt"))
        let partial = MultiRename.apply([
            RenamePlanItem(entry: all[0], newName: "first.txt", status: .rename),
            RenamePlanItem(entry: all[2], newName: "third.txt", status: .rename),
        ])
        #expect(partial.first { $0.from == all[2].url }?.error != nil)
        #expect(box.read("first.txt") == "A")
    }
}
