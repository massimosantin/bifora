import Foundation
import Testing
@testable import BiforaCore

@Suite struct LaunchArgumentsTests {
    private func parse(_ arguments: String...) -> LaunchCommand {
        LaunchArguments.parse(arguments, workingDirectory: "/Users/me/project")
    }

    @Test func tellsTheCommandFromTheApp() {
        #expect(LaunchArguments.isCommandLine(["/usr/local/bin/bifora"]))
        #expect(LaunchArguments.isCommandLine(["bifora", "-l"]))
        #expect(LaunchArguments.isCommandLine(["/Applications/Bifora.app/Contents/MacOS/Bifora", "-r", "."]))
        #expect(LaunchArguments.isCommandLine(["/A/Bifora.app/Contents/MacOS/Bifora", "~/Documents"]))
        #expect(LaunchArguments.isCommandLine(["/A/Bifora", "--left=/tmp"]))
        #expect(LaunchArguments.isCommandLine(["/A/Bifora", "-x"]))
        #expect(LaunchArguments.isCommandLine(["/A/Bifora", "--nope"]))
        // The app as Finder, LaunchServices, Xcode or the MCP client start it.
        #expect(!LaunchArguments.isCommandLine(["/A/Bifora.app/Contents/MacOS/Bifora"]))
        #expect(!LaunchArguments.isCommandLine(["/A/Bifora", "--from-cli", "{}"]))
        #expect(!LaunchArguments.isCommandLine(["/A/Bifora", "--mcp"]))
        #expect(!LaunchArguments.isCommandLine(["/A/Bifora", "-leftTabs", "()", "-language", "en"]))
        #expect(!LaunchArguments.isCommandLine(["/A/Bifora", "-NSDocumentRevisionsDebugMode", "YES"]))
    }

    @Test func readsSidesAndPaths() {
        #expect(parse("-l") == .request(LaunchRequest(targets: [.init(side: .left, path: "/Users/me/project")])))
        #expect(parse("-l", "-r", "..") == .request(LaunchRequest(targets: [
            .init(side: .left, path: "/Users/me/project"), .init(side: .right, path: "/Users/me"),
        ])))
        #expect(parse("--right", "src/app", "-s") == .request(LaunchRequest(
            targets: [.init(side: .right, path: "/Users/me/project/src/app")], sameTab: true)))
        #expect(parse("--left=/tmp", "notes.txt") == .request(LaunchRequest(targets: [
            .init(side: .left, path: "/tmp"), .init(side: .active, path: "/Users/me/project/notes.txt"),
        ])))
        #expect(parse("-r", "sftp://me@host/var/www") == .request(LaunchRequest(targets: [.init(side: .right, path: "sftp://me@host/var/www")])))
        #expect(parse("--", "-odd name") == .request(LaunchRequest(targets: [.init(side: .active, path: "/Users/me/project/-odd name")])))
        #expect(parse() == .request(LaunchRequest()))
        if case .request(let request) = parse("-l", "~/x") {
            #expect(request.targets[0].path == NSHomeDirectory() + "/x")
        }
    }

    @Test func readsViewCompareAndTheRest() {
        #expect(parse("--view", "Sources/main.swift:42") == .request(LaunchRequest(view: "/Users/me/project/Sources/main.swift", viewLine: 42)))
        #expect(parse("--view", "a:b") == .request(LaunchRequest(view: "/Users/me/project/a:b")))
        #expect(parse("--compare", "a.txt", "/tmp/b.txt") == .request(LaunchRequest(compare: ["/Users/me/project/a.txt", "/tmp/b.txt"])))
        #expect(parse("--compare", "a.txt") == .failure("--compare vuole due file"))
        #expect(parse("--view") == .failure("--view vuole un file"))
        #expect(parse("-x") == .failure("Opzione sconosciuta: -x"))
        #expect(parse("-l", "-h") == .help)
        #expect(parse("--version") == .version)
        let request = LaunchRequest(targets: [.init(side: .left, path: "/a"), .init(side: .right, path: "sftp://h/x")], view: "/b", compare: ["/c", "/d"])
        #expect(LaunchRequest.decode(request.encoded()) == request)
        #expect(request.localPaths == ["/a", "/b", "/c", "/d"])
        #expect(LaunchRequest().isEmpty && !request.isEmpty)
    }
}
