import Foundation
import Testing
@testable import BiforaCore

/// The system takes for an application any folder whose name ends in ".app".
struct PackageCheckTests {
    @Test func folderNamedLikeAnApplicationIsAFolder() throws {
        let box = try Sandbox()
        try box.file("Nuwa.Lindale.App/README.md")
        try box.file("Real.app/Contents/Info.plist")
        try box.file("Notes.rtfd/TXT.rtf")
        let items = try DirectoryLoader.load(box.root, showHidden: false)
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })

        #expect(byName["Nuwa.Lindale.App"]?.isNavigable == true)
        #expect(byName["Nuwa.Lindale.App"]?.ext == "")
        #expect(byName["Real.app"]?.isPackage == true)
        #expect(byName["Notes.rtfd"]?.isPackage == true)
        #expect(PackageCheck.isFolderNamedLikeBundle(box.url("Nuwa.Lindale.App")))
        #expect(!PackageCheck.isFolderNamedLikeBundle(box.url("Real.app")))
    }

    @Test func searchEntersAFolderNamedLikeAnApplication() throws {
        let box = try Sandbox()
        try box.file("Nuwa.Lindale.App/inside.txt")
        try box.file("Real.app/Contents/Info.plist")
        let search = FileSearch(SearchCriteria(directory: box.root, name: "*.txt;Info.plist"))
        var found: [String] = []
        search.onMatches = { found += $0.map(\.name) }
        _ = search.run()
        #expect(found == ["inside.txt"])
    }
}
