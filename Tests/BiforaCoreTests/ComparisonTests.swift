import Foundation
import Testing
@testable import BiforaCore

private extension Sandbox {
    /// A file with a given modification date.
    @discardableResult
    func file(_ relative: String, _ content: String, date: Date) throws -> URL {
        let url = try file(relative, content)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        return url
    }

    func compare(_ options: ComparisonOptions = ComparisonOptions()) throws -> [ComparisonEntry] {
        try DirectoryComparison(left: url("L"), right: url("R"), options: options).run()
    }
}

private func states(_ entries: [ComparisonEntry]) -> [String] {
    entries.map { "\($0.path) \($0.state.rawValue)" }
}

private let day = Date(timeIntervalSince1970: 1_700_000_000)

@Suite struct DirectoryComparisonTests {
    @Test func tellsWhatIsOnOneSideNewerOrEqual() throws {
        let box = try Sandbox()
        try box.file("L/same.txt", "abc", date: day)
        try box.file("R/same.txt", "abc", date: day)
        try box.file("L/newer.txt", "new", date: day.addingTimeInterval(60))
        try box.file("R/newer.txt", "old", date: day)
        try box.file("L/older.txt", "old", date: day)
        try box.file("R/older.txt", "new", date: day.addingTimeInterval(60))
        try box.file("L/size.txt", "abc", date: day)
        try box.file("R/size.txt", "abcd", date: day)
        try box.file("L/only-left.txt", "x")
        try box.file("R/only-right.txt", "x")

        #expect(states(try box.compare()) == [
            "newer.txt leftNewer", "older.txt rightNewer", "only-left.txt leftOnly",
            "only-right.txt rightOnly", "same.txt equal", "size.txt different",
        ])
    }

    @Test func listsWhatAFolderOnOneSideHolds() throws {
        let box = try Sandbox()
        try box.file("L/docs/a.txt", "a", date: day)
        try box.file("L/docs/deep/b.txt", "b", date: day)
        try box.file("R/docs/a.txt", "a", date: day)
        try box.file("L/new/inner/c.txt", "c")
        try box.file("R/z.txt", "z")
        try box.dir("R/empty")

        #expect(states(try box.compare()) == [
            "docs/deep leftOnly",
            "docs/deep/b.txt leftOnly",
            "docs/a.txt equal",
            "empty rightOnly",
            "new leftOnly", "new/inner leftOnly", "new/inner/c.txt leftOnly",
            "z.txt rightOnly",
        ])
    }

    @Test func withoutSubfoldersOnlyTheTopLevelCounts() throws {
        let box = try Sandbox()
        try box.file("L/docs/a.txt", "a")
        try box.file("R/docs/b.txt", "b")
        try box.file("L/new/c.txt", "c")
        var options = ComparisonOptions()
        options.includeSubfolders = false
        #expect(states(try box.compare(options)) == ["new leftOnly"])
    }

    @Test func byContentLooksInsideAndIgnoresDates() throws {
        let box = try Sandbox()
        try box.file("L/same.txt", "abc", date: day)
        try box.file("R/same.txt", "abc", date: day.addingTimeInterval(500))
        try box.file("L/changed.txt", "abc", date: day)
        try box.file("R/changed.txt", "abd", date: day)
        try box.file("L/later.txt", "abc", date: day.addingTimeInterval(500))
        try box.file("R/later.txt", "abd", date: day)
        var options = ComparisonOptions()
        options.byContent = true
        #expect(states(try box.compare(options)) == [
            "changed.txt different", "later.txt leftNewer", "same.txt equal",
        ])
        #expect(states(try box.compare()) == [
            "changed.txt equal", "later.txt leftNewer", "same.txt rightNewer",
        ])
    }

    @Test func datesCanBeIgnoredOrShiftedByAnHour() throws {
        let box = try Sandbox()
        try box.file("L/hour.txt", "abc", date: day.addingTimeInterval(3600))
        try box.file("R/hour.txt", "abc", date: day)
        try box.file("L/close.txt", "abc", date: day.addingTimeInterval(1.5))
        try box.file("R/close.txt", "abc", date: day)
        #expect(states(try box.compare()) == ["close.txt equal", "hour.txt leftNewer"])

        var shifted = ComparisonOptions()
        shifted.ignoreHourShift = true
        #expect(states(try box.compare(shifted)) == ["close.txt equal", "hour.txt equal"])

        var undated = ComparisonOptions()
        undated.ignoreDates = true
        #expect(states(try box.compare(undated)) == ["close.txt equal", "hour.txt equal"])
    }

    @Test func aFileAgainstAFolderIsAMismatch() throws {
        let box = try Sandbox()
        try box.file("L/thing", "x")
        try box.file("R/thing/inside.txt", "x")
        #expect(states(try box.compare()) == ["thing kindMismatch"])
    }

    @Test func hiddenFilesAndPatternsFilter() throws {
        let box = try Sandbox()
        try box.file("L/.secret", "x")
        try box.file("L/a.txt", "x")
        try box.file("L/b.md", "x")
        try box.file("L/sub/c.md", "x")
        try box.dir("R")
        #expect(states(try box.compare()) == ["sub leftOnly", "sub/c.md leftOnly", "a.txt leftOnly", "b.md leftOnly"])

        var options = ComparisonOptions()
        options.includeHidden = true
        options.pattern = "*.md; .*"
        #expect(states(try box.compare(options)) == ["sub leftOnly", "sub/c.md leftOnly", ".secret leftOnly", "b.md leftOnly"])
    }

    @Test func comparesSymbolicLinksByTarget() throws {
        let box = try Sandbox()
        try box.dir("L")
        try box.dir("R")
        let fm = FileManager.default
        try fm.createSymbolicLink(atPath: box.url("L/same").path, withDestinationPath: "target")
        try fm.createSymbolicLink(atPath: box.url("R/same").path, withDestinationPath: "target")
        try fm.createSymbolicLink(atPath: box.url("L/other").path, withDestinationPath: "/tmp")
        try fm.createSymbolicLink(atPath: box.url("R/other").path, withDestinationPath: "/var")
        let result = try box.compare()
        #expect(result.first { $0.path == "same" }?.state == .equal)
        #expect(result.first { $0.path == "other" }?.state != .equal)
    }

    @Test func matchesNamesWrittenInEitherUnicodeForm() {
        let composed = "caff\u{E8}"
        let decomposed = "caffe\u{300}"
        #expect(NameMatching.key(composed, caseSensitive: true) == NameMatching.key(decomposed, caseSensitive: true))
        #expect(NameMatching.key("Readme", caseSensitive: false) == NameMatching.key("README", caseSensitive: false))
        #expect(NameMatching.key("Readme", caseSensitive: true) != NameMatching.key("README", caseSensitive: true))
    }

    @Test func cancellingStops() throws {
        let box = try Sandbox()
        try box.file("L/a.txt", "x")
        try box.dir("R")
        let comparison = DirectoryComparison(left: box.url("L"), right: box.url("R"), options: ComparisonOptions())
        comparison.cancel()
        #expect(throws: CancellationError.self) { try comparison.run() }
    }
}

@Suite struct SyncPlanTests {
    @Test func proposesActionsByDirection() {
        func entry(_ state: ComparisonState) -> ComparisonEntry {
            let item = ComparedItem(url: URL(fileURLWithPath: "/x"), name: "x", kind: .file)
            let left = state == .rightOnly ? nil : item
            let right = state == .leftOnly ? nil : item
            return ComparisonEntry(path: "x", left: left, right: right, state: state)
        }
        let both = ComparisonState.allCases.map { entry($0).proposedAction(.both) }
        #expect(both == [.copyToRight, .copyToLeft, .none, .copyToRight, .copyToLeft, .none, .none, .none])
        let oneWay = ComparisonState.allCases.map { entry($0).proposedAction(.leftToRight) }
        #expect(oneWay == [.copyToRight, .none, .none, .copyToRight, .none, .copyToRight, .none, .none])
        let mirror = ComparisonState.allCases.map { entry($0).proposedAction(.leftToRight, deleteExtra: true) }
        #expect(mirror == [.copyToRight, .deleteRight, .none, .copyToRight, .copyToRight, .copyToRight, .copyToRight, .none])
        let back = ComparisonState.allCases.map { entry($0).proposedAction(.rightToLeft, deleteExtra: true) }
        #expect(back == [.deleteLeft, .copyToLeft, .none, .copyToLeft, .copyToLeft, .copyToLeft, .copyToLeft, .none])
        #expect(!entry(.leftOnly).allows(.copyToLeft))
        #expect(!entry(.unreadable).allows(.copyToRight))
    }

    @Test func aWholeFolderIsOneStepAndAPartialOneIsMade() throws {
        let box = try Sandbox()
        try box.file("L/new/a.txt", "a")
        try box.file("L/new/b.txt", "bb")
        try box.file("L/part/a.txt", "a")
        try box.file("L/part/b.txt", "b")
        try box.dir("R")
        let entries = try box.compare()
        #expect(entries.map(\.path) == ["new", "new/a.txt", "new/b.txt", "part", "part/a.txt", "part/b.txt"])

        var actions = entries.map { $0.proposedAction(.both) }
        actions[5] = .none  // part/b.txt stays behind
        let plan = SyncPlan(entries: entries, actions: actions, left: box.url("L"), right: box.url("R"))
        let right = box.url("R").standardizedFileURL
        #expect(plan.directories == [right.appendingPathComponent("part")])
        #expect(plan.copies.map(\.destination) == [
            right.appendingPathComponent("new"), right.appendingPathComponent("part/a.txt"),
        ])
        #expect(plan.filesToRight == 3)
        #expect(plan.bytesToRight == 4)
    }

    @Test func runsCopiesBothWaysAndDeletions() throws {
        let box = try Sandbox()
        try box.file("L/newer.txt", "new", date: day.addingTimeInterval(60))
        try box.file("R/newer.txt", "old", date: day)
        try box.file("R/back.txt", "from right")
        try box.file("L/gone.txt", "x")
        try box.file("L/keep/inner.txt", "inner")
        try box.dir("R")
        let entries = try box.compare()
        var actions = entries.map { $0.proposedAction(.both) }
        if let gone = entries.firstIndex(where: { $0.path == "gone.txt" }) { actions[gone] = .deleteLeft }
        let plan = SyncPlan(entries: entries, actions: actions, left: box.url("L"), right: box.url("R"))
        #expect(plan.deletionsLeft == 1)

        let summary = SyncOperation(plan, toTrash: false).run()
        #expect(summary.failures.isEmpty && !summary.cancelled)
        #expect(box.read("R/newer.txt") == "new")
        #expect(box.read("L/back.txt") == "from right")
        #expect(box.read("R/keep/inner.txt") == "inner")
        #expect(!box.exists("L/gone.txt"))
        #expect(states(try box.compare()) == ["keep/inner.txt equal", "back.txt equal", "newer.txt equal"])
    }

    @Test func aFileReplacesAFolderWhenChosen() throws {
        let box = try Sandbox()
        try box.file("L/thing", "file")
        try box.file("R/thing/inside.txt", "x")
        let entries = try box.compare()
        let plan = SyncPlan(entries: entries, actions: [.copyToRight], left: box.url("L"), right: box.url("R"))
        _ = SyncOperation(plan, toTrash: false).run()
        #expect(box.read("R/thing") == "file")
    }
}

@Suite struct PanelComparisonTests {
    private func item(_ name: String, folder: Bool = false, size: Int64 = 1, at seconds: TimeInterval = 0) -> FileItem {
        FileItem(
            url: URL(fileURLWithPath: "/x/" + name), name: name, isDirectory: folder, size: size,
            modified: day.addingTimeInterval(seconds))
    }

    @Test func marksWhatTheOtherLacksAndTheNewer() {
        let left = [
            FileItem.parentEntry(of: URL(fileURLWithPath: "/x")),
            item("only.txt"), item("newer.txt", at: 100), item("same.txt"), item("size.txt", size: 2),
            item("dir", folder: true), item("mine", folder: true), item("Case.txt"),
        ]
        let right = [
            item("older.txt"), item("newer.txt"), item("same.txt", at: 1), item("size.txt", size: 3),
            item("dir", folder: true), item("theirs", folder: true), item("case.txt", at: 50),
        ]
        let marks = PanelComparison.marks(left: left, right: right, caseSensitive: false)
        #expect(marks.left == ["only.txt", "newer.txt", "size.txt", "mine"])
        #expect(marks.right == ["older.txt", "size.txt", "theirs", "case.txt"])

        let sensitive = PanelComparison.marks(left: left, right: right, caseSensitive: true)
        #expect(sensitive.left.contains("Case.txt") && sensitive.right.contains("case.txt"))
        #expect(PanelComparison.marks(left: [item("a")], right: [item("a")], caseSensitive: true).isEmpty)
    }
}
