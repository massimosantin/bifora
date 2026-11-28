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

    init?() throws {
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
        Subsystem sftp internal-sftp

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
        try connection.remove([(remote + "/sub", true), (remote + "/renamed.txt", false)])
        #expect(!server.box.exists("remote/sub"))
        #expect(!server.box.exists("remote/renamed.txt"))

        // Failures say why.
        #expect(throws: SFTPError.self) { try connection.list(remote + "/missing") }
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
