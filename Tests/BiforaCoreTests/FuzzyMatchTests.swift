import Foundation
import Testing
@testable import BiforaCore

@Suite struct FuzzyMatchTests {
    @Test func matchesLettersInOrder() {
        #expect(FuzzyMatch.match("pvc", "Sources/Bifora/PanelViewController.swift")?.positions == [15, 20, 24])
        #expect(FuzzyMatch.match("PVC", "Sources/Bifora/PanelViewController.swift") != nil)
        #expect(FuzzyMatch.match("cvp", "Sources/Bifora/PanelViewController.swift") == nil)
        #expect(FuzzyMatch.match("x", "abc") == nil)
        // Spaces are ignored.
        #expect(FuzzyMatch.match("panel view", "Sources/Bifora/PanelViewController.swift") != nil)
        // Letters across folders when the file name alone has not them all.
        #expect(FuzzyMatch.match("tcore", "Tests/BiforaCoreTests/CoreTests.swift") != nil)
        #expect(FuzzyMatch.match("", "anything")?.score == 0)
    }

    @Test func ranksWhatWasMeantFirst() {
        let paths = [
            "Sources/Bifora/Preview/vc.txt",
            "Sources/Bifora/PanelViewController.swift",
            "docs/private/viewer-config.md",
            "Sources/Bifora/PanelViews.swift",
        ]
        #expect(FuzzyMatch.rank("pvc", paths).first?.path == "Sources/Bifora/PanelViewController.swift")
        // In the name beats in the folders.
        #expect(FuzzyMatch.rank("viewer", ["viewer/a.txt", "src/ViewerWindow.swift"]).first?.path == "src/ViewerWindow.swift")
        // Letters in a row beat scattered ones.
        #expect(FuzzyMatch.rank("main", ["m_a_i_n.txt", "main.swift"]).first?.path == "main.swift")
        // The same match in a shorter path first.
        #expect(FuzzyMatch.rank("readme", ["docs/old/README.md", "README.md"]).map(\.path) == ["README.md", "docs/old/README.md"])
        #expect(FuzzyMatch.rank("a", (0..<500).map { "f\($0)a.txt" }, limit: 10).count == 10)
    }
}
