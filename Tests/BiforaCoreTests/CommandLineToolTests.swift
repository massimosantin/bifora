import Foundation
import Testing
@testable import BiforaCore

@Suite struct CommandLineToolTests {
    @Test func choosesWhereTheLinkGoes() {
        let path = "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin:/Users/me/.local/bin:/Users/me/tools/bin:/Users/me/ro"
        let writable: Set<String> = ["/usr/local/bin", "/opt/homebrew/bin", "/Users/me/.local/bin", "/Users/me/tools/bin"]
        #expect(CommandLineTool.candidates(path: path, home: "/Users/me", isWritable: writable.contains)
            == ["/Users/me/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/Users/me/tools/bin"])
        #expect(CommandLineTool.candidates(path: "/usr/bin:/bin", home: "/Users/me", isWritable: { _ in true }).isEmpty)
    }

    @Test func installsAndFindsTheLink() throws {
        let box = try Sandbox()
        let first = try box.dir("first"), second = try box.dir("second")
        let app = try box.file("A.app/Contents/MacOS/Bifora", "#!")
        let path = first.path + ":" + second.path
        #expect(CommandLineTool.installed(path: path) == nil)

        let link = try CommandLineTool.install(executable: app.path, in: second.path)
        #expect(link == second.path + "/bifora")
        let found = try #require(CommandLineTool.installed(path: path))
        #expect(found.link == link && found.target == app.path)

        // Installed again from another copy: the link is replaced.
        let other = try box.file("B.app/Contents/MacOS/Bifora", "#!")
        try CommandLineTool.install(executable: other.path, in: second.path)
        #expect(CommandLineTool.installed(path: path)?.target == other.path)

        // A real file under the name is not touched.
        try box.file("first/bifora", "mine")
        #expect(throws: CommandLineToolError.occupied(first.path + "/bifora")) {
            try CommandLineTool.install(executable: app.path, in: first.path)
        }
        #expect(CommandLineTool.installed(path: path)?.target == nil)
        #expect(box.read("first/bifora") == "mine")
    }
}
