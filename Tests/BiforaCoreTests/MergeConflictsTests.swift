import Foundation
import Testing
@testable import BiforaCore

@Suite struct MergeConflictsTests {
    private let text = """
        first
        <<<<<<< HEAD
        ours 1
        ours 2
        =======
        theirs 1
        >>>>>>> feature
        middle
        <<<<<<< HEAD
        a
        ||||||| base
        o
        =======
        b
        >>>>>>> feature
        last

        """

    @Test func readsTheConflicts() throws {
        let file = try #require(ConflictedFile(text))
        #expect(file.conflicts.count == 2)
        #expect(file.conflicts[0].ours == ["ours 1", "ours 2"] && file.conflicts[0].theirs == ["theirs 1"])
        #expect(file.conflicts[0].oursLabel == "HEAD" && file.conflicts[0].theirsLabel == "feature")
        #expect(file.conflicts[1].base == ["o"] && file.conflicts[1].ours == ["a"] && file.conflicts[1].theirs == ["b"])
        #expect(file.parts == [.common(["first"]), .conflict(0), .common(["middle"]), .conflict(1), .common(["last"])])
        #expect(ConflictedFile("no markers\n") == nil)
        #expect(ConflictedFile("<<<<<<< HEAD\nnever closed\n=======\n") == nil)
    }

    @Test func resolvesAsChosen() throws {
        let file = try #require(ConflictedFile(text))
        #expect(file.resolved([0: .ours, 1: .theirs]) == "first\nours 1\nours 2\nmiddle\nb\nlast\n")
        #expect(file.resolved([0: .theirsThenOurs, 1: .oursThenTheirs]) == "first\ntheirs 1\nours 1\nours 2\nmiddle\na\nb\nlast\n")
        // What is not chosen keeps its markers.
        #expect(file.resolved([0: .theirs]).contains("<<<<<<< HEAD\na\n=======\nb\n>>>>>>> feature"))
        let crlf = try #require(ConflictedFile("x\r\n<<<<<<< HEAD\r\na\r\n=======\r\nb\r\n>>>>>>> f\r\n"))
        #expect(crlf.resolved([0: .theirs]) == "x\r\nb\r\n")
    }
}
