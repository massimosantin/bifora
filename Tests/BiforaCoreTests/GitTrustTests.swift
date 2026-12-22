import Foundation
import Testing
@testable import BiforaCore

/// Repositories prepared to run a command, which leaves a file: it must not
/// be there after what Bifora does with them.
@Suite struct GitTrustTests {
    let box: Sandbox

    init() throws { box = try Sandbox() }

    /// git as an attacker or the user would run it: without the check.
    @discardableResult
    private func git(_ folder: String, _ arguments: String...) throws -> String {
        let result = try Git.launch(
            ["-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "protocol.file.allow=always"]
                + arguments, in: box.url(folder))
        #expect(result.status == 0, "git \(arguments.joined(separator: " ")): \(result.errors)")
        return String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    private func repository(_ name: String) throws -> URL {
        try box.file(name + "/a.txt", "a")
        try git(name, "init", "-q", "-b", "main")
        try git(name, "add", "-A")
        try git(name, "commit", "-q", "-m", "one")
        return box.url(name)
    }

    private var command: String { "touch '\(box.url("pwned").path)'; false" }
    private var ran: Bool { FileManager.default.fileExists(atPath: box.url("pwned").path) }

    private func expectUntrusted(_ settings: [String], _ body: () throws -> Void) {
        do {
            try body()
            Issue.record("git was run")
        } catch GitError.untrusted(_, let found) {
            #expect(found == settings)
        } catch {
            Issue.record(error)
        }
    }

    @Test func leavesAnOrdinaryRepositoryAlone() throws {
        let root = try repository("r")
        #expect(try Git.riskyConfiguration(of: root) == [])
        #expect(try Git.status(of: root).entries.isEmpty)
        // Outside a repository there is nothing to check.
        #expect(try Git.riskyConfiguration(of: box.root) == [])
    }

    @Test func nothingThatUsesGitSkipsTheCheck() throws {
        let root = try repository("r")
        try box.file("r/build/x", "x")
        try git("r", "add", "-A")
        try git("r", "config", "core.fsmonitor", command)
        let settings = ["core.fsmonitor=" + command]
        expectUntrusted(settings) { _ = try Git.status(of: root) }
        expectUntrusted(settings) { _ = try Git.listFiles(in: root, root: root) }
        expectUntrusted(settings) { _ = try Git.log([], of: nil, follow: false, limit: 5, in: root) }
        // Not known to be made by a tool only: it is not chosen for deletion.
        #expect(BuildFolders.holdsTrackedFiles(box.url("r/build")))
        #expect(!ran)
    }

    @Test func aPartialCloneDoesNotFetchWithItsOwnCommand() throws {
        let root = try repository("r")
        let tree = try git("r", "rev-parse", "HEAD^{tree}")
        try FileManager.default.removeItem(at: box.url("r/.git/objects/\(tree.prefix(2))/\(tree.dropFirst(2))"))
        for (key, value) in [("core.repositoryformatversion", "1"), ("extensions.partialClone", "origin"),
                             ("remote.origin.url", "ssh://h/x"), ("remote.origin.promisor", "true"), ("core.sshCommand", command)] {
            try git("r", "config", key, value)
        }
        expectUntrusted(["core.sshcommand=" + command]) { _ = try Git.status(of: root) }
        #expect(!ran)
    }

    @Test func theHistoryDoesNotRunTheProgramForSignatures() throws {
        let root = try repository("r")
        try git("r", "config", "log.showSignature", "true")
        try git("r", "config", "gpg.program", "/tmp/x")
        expectUntrusted(["gpg.program=/tmp/x"]) { _ = try Git.log([], of: nil, follow: false, limit: 5, in: root) }
    }

    @Test func findsTheCommandsOfSubmodulesWhateverTheirPath() throws {
        _ = try repository("sub")
        let root = try repository("r")
        // The second line is a folder that exists from "/", where the app starts.
        let odd = "x\nUsers"
        for path in ["s", odd] {
            // Not in .gitmodules: git enters them all the same.
            try git("r", "clone", "-q", box.url("sub").path, path)
            try git("r", "add", "--", path)
        }
        try git("r", "commit", "-q", "-m", "subs")
        #expect(try Git.riskyConfiguration(of: root) == [])
        #expect(try Git.status(of: root).entries.isEmpty)

        try git("r/" + odd, "config", "core.fsmonitor", command)
        expectUntrusted([odd + ": core.fsmonitor=" + command]) { _ = try Git.status(of: root) }
        // One in the repository does not hide those of its submodules.
        try git("r", "config", "filter.x.clean", "cat")
        expectUntrusted(["filter.x.clean=cat", odd + ": core.fsmonitor=" + command]) { _ = try Git.status(of: root) }
        #expect(!ran)
    }

    @Test func findsTheCommandsOfASubmoduleOfASubmodule() throws {
        let root = try repository("r")
        for (parent, child) in [("r/s", "t"), ("r", "s")] {
            _ = parent == "r" ? nil : try repository(parent)
            if parent != "r" { _ = try repository(parent + "/" + child) }
            try git(parent, "add", "--", child)
            try git(parent, "commit", "-q", "-m", "sub")
        }
        try git("r/s/t", "config", "core.fsmonitor", command)
        expectUntrusted(["s/t: core.fsmonitor=" + command]) { _ = try Git.status(of: root) }
        #expect(!ran)
    }

    @Test func checksAgainWhenTheConfigurationChanges() throws {
        let root = try repository("r")
        _ = try Git.status(of: root)
        try git("r", "config", "core.fsmonitor", command)
        expectUntrusted(["core.fsmonitor=" + command]) { _ = try Git.status(of: root) }
        try git("r", "config", "--unset", "core.fsmonitor")
        _ = try Git.status(of: root)
        // From a file of the working tree, that a pull can change.
        try git("r", "config", "include.path", "../shared")
        _ = try Git.status(of: root)
        try box.file("r/shared", "[core]\n\tfsmonitor = touch pwned\n")
        expectUntrusted(["core.fsmonitor=touch pwned"]) { _ = try Git.status(of: root) }
        #expect(!ran)
    }

    @Test func aDiffDoesNotRunTheHookOfTheIndex() throws {
        let root = try repository("r")
        let hook = try box.file("r/.git/hooks/post-index-change", "#!/bin/sh\n" + command)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        // Same content, another date: a diff would write the index for it.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: box.url("r/a.txt").path)
        #expect(try Git.diff(["a.txt"], staged: false, in: root).isEmpty)
        #expect(!ran)
    }

    @Test func runsWhatTheUserAccepted() throws {
        let root = try repository("r")
        try git("r", "config", "filter.x.clean", "cat")
        let path = root.path
        Git.trusts = { $0 == path && $1 == "filter.x.clean=cat" }
        defer { Git.trusts = { _, _ in false } }
        #expect(try Git.status(of: root).entries.isEmpty)
        // Only those: another one asks again.
        try git("r", "config", "filter.x.smudge", "cat")
        expectUntrusted(["filter.x.clean=cat", "filter.x.smudge=cat"]) { _ = try Git.status(of: root) }
    }
}
