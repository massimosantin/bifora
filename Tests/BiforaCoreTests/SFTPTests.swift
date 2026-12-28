import Foundation
import Testing
@testable import BiforaCore

@Suite struct SFTPParsingTests {
    @Test func readsAddresses() {
        let full = RemoteLocation.parse("sftp://me@example.com:2222/var/www")
        #expect(full == RemoteLocation(user: "me", host: "example.com", port: 2222, path: "/var/www"))
        #expect(RemoteLocation.parse("me@example.com:/srv/data") == RemoteLocation(user: "me", host: "example.com", path: "/srv/data"))
        #expect(RemoteLocation.parse("example.com:2200") == RemoteLocation(host: "example.com", port: 2200))
        #expect(RemoteLocation.parse("myserver") == RemoteLocation(host: "myserver"))
        #expect(RemoteLocation.parse("host:relative") == nil)
        #expect(RemoteLocation.parse("") == nil)
        #expect(RemoteLocation.parse("two words") == nil)

        let location = RemoteLocation(user: "me", host: "example.com", port: 2222, path: "/a dir/b")
        #expect(location.url.absoluteString == "sftp://me@example.com:2222/a%20dir/b")
        #expect(RemoteLocation(url: location.url) == location)
        #expect(RemoteLocation(url: URL(string: "sftp://example.com")!)?.path == "")
        #expect(location.title == "me@example.com:2222")
        #expect(location.name == "b")
        #expect(location.child("c.txt").path == "/a dir/b/c.txt")
        #expect(location.parent?.path == "/a dir")
        #expect(RemoteLocation(host: "h", path: "/x").parent?.path == "/")
        #expect(RemoteLocation(host: "h", path: "/").parent == nil)
        #expect(RemoteLocation(url: URL(fileURLWithPath: "/tmp")) == nil)
    }

    @Test func readsListings() {
        var parts = DateComponents()
        (parts.year, parts.month, parts.day) = (2026, 11, 28)
        let now = Calendar.current.date(from: parts)!
        let output = """
        sftp> ls -an /home/me
        drwxr-xr-x    ? 501      20            256 Nov 28 20:59 /home/me/.
        drwxr-xr-x    ? 0        0             448 Nov 20 09:00 /home/me/..
        drwxr-xr-x    ? 501      20             96 Nov 28 20:59 /home/me/dir one
        -rw-r--r--    ? 501      20           1234 Jan  1  2023 /home/me/hello.txt
        lrwxr-xr-x    ? 501      20              9 Dec 31 23:59 /home/me/link
        -rw-------    ? 501      20              2 Mar  4 10:05 /home/me/.secret
        garbage
        """
        let entries = SFTPListing.parse(output, now: now)
        #expect(entries.map(\.name) == ["dir one", "hello.txt", "link", ".secret"])
        #expect(entries.map(\.isDirectory) == [true, false, false, false])
        #expect(entries[2].isSymlink)
        #expect(entries[1].size == 1234)
        #expect(entries[1].permissions == "rw-r--r--")
        let calendar = Calendar.current
        #expect(calendar.component(.year, from: entries[1].modified!) == 2023)
        // December 31 with an hour, seen in November: last year.
        #expect(calendar.component(.year, from: entries[2].modified!) == 2025)
        #expect(calendar.component(.year, from: entries[3].modified!) == 2026)
        #expect(SFTPListing.workingDirectory("sftp> pwd\nRemote working directory: /home/me\n") == "/home/me")
    }

    @Test func escapesPaths() {
        #expect(SFTPCommand.escape("/a b/c[1]*?.txt") == #"/a\ b/c\[1\]\*\?.txt"#)
        #expect(SFTPCommand.escape(#"/q"u'o\te"#) == #"/q\"u\'o\\te"#)
        #expect(SFTPCommand.escape("/città/ok-1_2.txt") == "/città/ok-1_2.txt")
        #expect(SFTPCommand.download("/r x", to: "/l y") == #"get -pr /r\ x /l\ y"#)
    }
}

/// A private ssh server on localhost, as the user, with keys made for the
/// test: the connection, listings and every operation on a real server.
final class TestServer {
    let box: Sandbox
    let port: Int
    let options: [String]
    let user = NSUserName()
    private let pidFile: URL

    /// `sftp` false: a server that offers only its shell; `onlySFTP`: one
    /// that offers nothing else.
    init?(sftp: Bool = true, onlySFTP: Bool = false) throws {
        box = try Sandbox()
        let root = box.root
        func run(_ tool: String, _ arguments: [String]) -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return -1 }
            process.waitUntilExit()
            return process.terminationStatus
        }
        for (name, phrase) in [("hostkey", ""), ("client", ""), ("locked", "secret-phrase")] {
            guard run("/usr/bin/ssh-keygen", ["-q", "-t", "ed25519", "-N", phrase, "-f", root.appendingPathComponent(name).path]) == 0 else { return nil }
        }
        let keys = try String(contentsOf: root.appendingPathComponent("client.pub"), encoding: .utf8)
            + (try String(contentsOf: root.appendingPathComponent("locked.pub"), encoding: .utf8))
        try keys.write(to: root.appendingPathComponent("authorized_keys"), atomically: true, encoding: .utf8)
        port = Int.random(in: 20_000...29_999)
        pidFile = root.appendingPathComponent("sshd.pid")
        let config = """
        Port \(port)
        ListenAddress 127.0.0.1
        HostKey \(root.appendingPathComponent("hostkey").path)
        PidFile \(pidFile.path)
        AuthorizedKeysFile \(root.appendingPathComponent("authorized_keys").path)
        PasswordAuthentication no
        KbdInteractiveAuthentication no
        UsePAM no
        StrictModes no
        \(sftp ? "Subsystem sftp internal-sftp" : "")
        \(onlySFTP ? "ForceCommand internal-sftp" : "")

        """
        try config.write(to: root.appendingPathComponent("sshd_config"), atomically: true, encoding: .utf8)
        guard run("/usr/sbin/sshd", ["-f", root.appendingPathComponent("sshd_config").path]) == 0 else { return nil }
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: pidFile.path) { usleep(100_000) }
        options = ["-o", "IdentitiesOnly=yes", "-o", "UserKnownHostsFile=\(root.appendingPathComponent("known_hosts").path)",
                   "-o", "StrictHostKeyChecking=no", "-o", "PreferredAuthentications=publickey"]
    }

    func connection(key: String = "client") -> SFTPConnection {
        let connection = SFTPConnection(server: RemoteLocation(user: user, host: "127.0.0.1", port: port))
        connection.extraOptions = options + ["-i", box.root.appendingPathComponent(key).path]
        return connection
    }

    deinit {
        if let pid = try? String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let number = Int32(pid) {
            kill(number, SIGTERM)
        }
    }
}

@Suite(.serialized) struct SFTPServerTests {
    @Test func browsesAndChangesARealServer() throws {
        guard let server = try TestServer() else { return }
        let connection = server.connection()
        defer { connection.disconnect() }
        try connection.connect()
        #expect(connection.isConnected())
        #expect(try !connection.home().isEmpty)

        let remote = server.box.url("remote").path
        try server.box.dir("remote")
        try server.box.file("remote/a file [1].txt", "one")
        try server.box.file("remote/sub/deep.txt", "deep")
        let names = try connection.list(remote).map(\.name).sorted()
        #expect(names == ["a file [1].txt", "sub"])

        // Down, up, rename, new folder, delete.
        try server.box.dir("local")
        try connection.download([remote + "/a file [1].txt", remote + "/sub"], to: server.box.url("local"))
        #expect(server.box.read("local/a file [1].txt") == "one")
        #expect(server.box.read("local/sub/deep.txt") == "deep")
        try server.box.file("up/new *.txt", "new")
        try connection.upload([server.box.url("up/new *.txt"), server.box.url("up")], to: remote)
        #expect(server.box.read("remote/new *.txt") == "new")
        #expect(server.box.read("remote/up/new *.txt") == "new")
        try connection.run([SFTPCommand.rename(remote + "/new *.txt", remote + "/renamed.txt"),
                            SFTPCommand.makeDirectory(remote + "/made")])
        #expect(server.box.exists("remote/renamed.txt"))
        #expect(server.box.exists("remote/made"))

        // A name taken is refused, and what has it stays as it was.
        try server.box.file("remote/kept.txt", "kept")
        let taken = SFTPError.failed(L("«%@» esiste già.", "kept.txt"))
        #expect(throws: taken) { try connection.rename([(remote + "/renamed.txt", remote + "/kept.txt")]) }
        #expect(server.box.read("remote/kept.txt") == "kept")
        #expect(server.box.exists("remote/renamed.txt"))
        #expect(throws: taken) { try connection.makeDirectory(remote + "/kept.txt") }
        #expect(throws: SFTPError.failed(L("«%@» esiste già.", "made"))) { try connection.makeDirectory(remote + "/made") }
        try connection.remove([(remote + "/sub", true), (remote + "/renamed.txt", false)])
        #expect(!server.box.exists("remote/sub"))
        #expect(!server.box.exists("remote/renamed.txt"))

        // Failures say why.
        #expect(throws: SFTPError.self) { try connection.list(remote + "/missing") }

        // A tree read a level at a time, and commands followed as they start.
        try server.box.file("remote/t/u/v.txt", "v")
        let tree = try connection.tree(remote + "/t")
        #expect(tree.map(\.relative).sorted() == ["u", "u/v.txt"])
        var started: [Int] = []
        try server.box.dir("local2")
        try connection.run([
            SFTPCommand.download(remote + "/t/u/v.txt", to: server.box.url("local2/v.txt").path),
            "-" + SFTPCommand.makeDirectory(remote + "/made"),
        ]) { started.append($0) }
        #expect(started == [0, 1])
        #expect(server.box.read("local2/v.txt") == "v")

        // A folder copied file by file, the taken places found first.
        let found = try connection.existing(in: remote, names: ["t", "nothing"])
        #expect(found[remote + "/t"]?.isDirectory == true)
        #expect(found[remote + "/t/u/v.txt"]?.size == 1)
        let entries = try connection.list(remote).filter { $0.name == "t" }
            .map { RemoteTreeEntry(path: remote + "/t", relative: "t", isDirectory: $0.isDirectory, size: $0.size, modified: $0.modified) }
        let plan = SFTPTransfer.downloadSteps(entries, trees: [remote + "/t": tree], into: server.box.url("local3"))
        var fractions: [Double] = []
        try connection.perform(plan) { _, fraction in fractions.append(fraction) }
        #expect(fractions == [0])
        #expect(server.box.read("local3/t/u/v.txt") == "v")
        let back = SFTPTransfer.uploadSteps([server.box.url("local3/t")], into: remote + "/made")
        try connection.perform(back) { _, _ in }
        #expect(server.box.read("remote/made/t/u/v.txt") == "v")
        try connection.run(SFTPTransfer.removalCommands(for: back.map {
            TransferStep(kind: $0.kind, source: $0.target, target: $0.source, size: $0.size)
        }))
        #expect(!FileManager.default.fileExists(atPath: server.box.url("remote/made/t").path))
    }

    @Test func asksForThePassphraseThroughAskpass() throws {
        guard let server = try TestServer() else { return }
        let connection = server.connection(key: "locked")
        defer { connection.disconnect() }
        let helper = server.box.url("askpass.sh")
        try "#!/bin/sh\necho \"$1\" >> \"\(server.box.url("prompts.txt").path)\"\necho secret-phrase\n"
            .write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        connection.environment = ["SSH_ASKPASS": helper.path, "SSH_ASKPASS_REQUIRE": "force", "DISPLAY": ":0"]
        try connection.connect()
        #expect(connection.isConnected())
        #expect(server.box.read("prompts.txt")?.contains("passphrase") == true)
    }

    @Test func failsWithoutTheRightKey() throws {
        guard let server = try TestServer() else { return }
        let connection = server.connection(key: "locked")
        connection.environment = ["SSH_ASKPASS": "/usr/bin/false", "SSH_ASKPASS_REQUIRE": "force"]
        #expect(throws: SFTPError.self) { try connection.connect() }
        #expect(!connection.isConnected())
    }
}

@Suite struct SFTPTransferTests {
    @Test func plansDownloadsAndUploads() throws {
        let tree = [
            RemoteTreeEntry(path: "/srv/site/css", relative: "css", isDirectory: true, size: 0, modified: nil),
            RemoteTreeEntry(path: "/srv/site/css/a b.css", relative: "css/a b.css", isDirectory: false, size: 10, modified: nil),
            RemoteTreeEntry(path: "/srv/site/index.html", relative: "index.html", isDirectory: false, size: 20, modified: nil),
        ]
        let steps = SFTPTransfer.downloadSteps(
            [RemoteTreeEntry(path: "/srv/site", relative: "site", isDirectory: true, size: 0, modified: nil),
             RemoteTreeEntry(path: "/srv/notes.txt", relative: "notes.txt", isDirectory: false, size: 5, modified: nil)],
            trees: ["/srv/site": tree], into: URL(fileURLWithPath: "/local"))
        #expect(steps.map(\.kind) == [.makeLocalFolder, .makeLocalFolder, .download, .download, .download])
        #expect(steps.map(\.target) == ["/local/site", "/local/site/css", "/local/site/css/a b.css", "/local/site/index.html", "/local/notes.txt"])
        #expect(steps.filter(\.copiesFile).map(\.size).reduce(0, +) == 35)
        #expect(SFTPTransfer.command(for: steps[2]) == #"get -p /srv/site/css/a\ b.css /local/site/css/a\ b.css"#)
        #expect(SFTPTransfer.command(for: steps[0]) == nil)

        let box = try Sandbox()
        try box.file("up/one.txt", "1")
        try box.file("up/deep/two.txt", "22")
        try box.file("single.txt", "333")
        let up = SFTPTransfer.uploadSteps([box.url("up"), box.url("single.txt")], into: "/srv")
        let targets = Set(up.map(\.target))
        #expect(targets == ["/srv/up", "/srv/up/one.txt", "/srv/up/deep", "/srv/up/deep/two.txt", "/srv/single.txt"])
        #expect(up.first?.kind == .makeRemoteFolder)
        #expect(up.filter(\.copiesFile).map(\.size).reduce(0, +) == 6)
        #expect(SFTPTransfer.command(for: up[0]) == "-mkdir /srv/up")

        // Moving removes the copied files, then the folders deepest first.
        #expect(SFTPTransfer.removalCommands(for: steps) == [
            #"rm /srv/site/css/a\ b.css"#, "rm /srv/site/index.html", "rm /srv/notes.txt", "-rmdir /srv/site/css", "-rmdir /srv/site",
        ])

        // From one server to another: what lands in the staging folder goes on.
        let staged = SFTPTransfer.downloadSteps([tree[1]], trees: [:], into: URL(fileURLWithPath: "/tmp/stage"))
        let mirrored = SFTPTransfer.uploadSteps(mirroring: staged, from: URL(fileURLWithPath: "/tmp/stage"), into: "/dst")
        #expect(mirrored.last == TransferStep(kind: .upload, source: "/tmp/stage/a b.css", target: "/dst/a b.css", size: 10))
    }

    @Test func decidesWhatIsThereAlready() throws {
        let steps = [
            TransferStep(kind: .makeRemoteFolder, target: "/d/new"),
            TransferStep(kind: .upload, source: "/l/new/a", target: "/d/new/a", size: 1),
            TransferStep(kind: .makeRemoteFolder, target: "/d/old"),
            TransferStep(kind: .upload, source: "/l/old/b", target: "/d/old/b", size: 2),
            TransferStep(kind: .upload, source: "/l/old/c", target: "/d/old/c", size: 3),
            TransferStep(kind: .makeRemoteFolder, target: "/d/file"),
            TransferStep(kind: .upload, source: "/l/file/x", target: "/d/file/x", size: 4),
            TransferStep(kind: .upload, source: "/l/dir", target: "/d/dir", size: 5),
        ]
        let there: [String: FileFacts] = [
            "/d/old": FileFacts(isDirectory: true), "/d/old/b": FileFacts(isDirectory: false, size: 9),
            "/d/old/c": FileFacts(isDirectory: false), "/d/file": FileFacts(isDirectory: false), "/d/dir": FileFacts(isDirectory: true),
        ]
        var asked: [String] = []
        let result = SFTPTransfer.resolve(steps, existing: { there[$0] }) { step, found in
            asked.append(step.name)
            return step.name == "b"
        }
        #expect(asked == ["b", "c"])
        #expect(result.steps.map(\.target) == ["/d/new", "/d/new/a", "/d/old", "/d/old/b"])
        #expect(result.blocked == ["/d/file", "/d/dir"])
        // Cancelling stops at once.
        struct Stop: Error {}
        #expect(throws: Stop.self) { try SFTPTransfer.resolve(steps, existing: { there[$0] }) { _, _ in throw Stop() } }
    }
}
