import Foundation
import Testing
@testable import BiforaCore

@Suite struct ShellScriptTests {
    @Test func quotesForSh() {
        #expect(ShellScript.quote("/a b/c") == "'/a b/c'")
        #expect(ShellScript.quote("it's $HOME `x` *") == #"'it'\''s $HOME `x` *'"#)
        #expect(ShellScript.list("/srv/x y").hasSuffix("exec ls -lan -- '/srv/x y'\n"))
        #expect(ShellScript.rename("/a", "/b").contains("if [ -e '/b' ] || [ -h '/b' ]; then exit 3; fi"))
        // The command the login shell reads has no name in it, and no
        // backslash or quote that fish or csh would read otherwise.
        #expect(!ShellScript.uploadCommand.dropFirst(7).dropLast().contains("'"))
        #expect(!ShellScript.uploadCommand.contains("\\"))
    }

    @Test func beginsAnUpload() {
        let date = Date(timeIntervalSince1970: 1_764_374_400 + 3_723) // 2025-11-29 01:02:03 UTC
        #expect(ShellScript.uploadHeader(path: "/srv/a b", permissions: 0o100755, modified: date) == "/srv/a b\n755\n202511290102.03\n")
        #expect(ShellScript.uploadHeader(path: "/srv/x", permissions: 0o644, modified: nil) == "/srv/x\n644\n\n")
        #expect(ShellScript.uploadHeader(path: "/srv/two\nlines", permissions: 0o644, modified: nil) == nil)
    }

    @Test func leavesOutWhatComesBeforeTheMarker() {
        #expect(ShellScript.answer("Welcome!\n" + ShellScript.marker + "/home/me\n") == "/home/me\n")
        #expect(ShellScript.answer("plain") == "plain")

        // The marker split between chunks, noise before it, then the letter.
        let bytes = Array(Data(("motd\n" + ShellScript.marker + "xHELLO").utf8))
        var reader = ShellScript.DownloadReader()
        var file = Data()
        for index in stride(from: 0, to: bytes.count, by: 3) {
            file += reader.take(Data(bytes[index..<min(index + 3, bytes.count)]))
        }
        #expect(reader.foundMarker && reader.executable)
        #expect(String(decoding: file, as: UTF8.self) == "HELLO")

        var plain = ShellScript.DownloadReader()
        #expect(plain.take(Data((ShellScript.marker + "-").utf8)).isEmpty)
        #expect(!plain.executable)
        #expect(plain.take(Data("rest".utf8)) == Data("rest".utf8))
    }
}

@Suite(.serialized) struct SSHShellServerTests {
    @Test func usesSFTPWhenThereIsSome() throws {
        guard let server = try TestServer() else { return }
        let connection = server.connection()
        defer { connection.disconnect() }
        try connection.connect()
        #expect(connection.transport == .sftp)
        #expect(connection.note == nil)
    }

    @Test func worksThroughTheShellWithoutSFTP() throws {
        guard let server = try TestServer(sftp: false) else { return }
        let connection = server.connection()
        defer { connection.disconnect() }
        try connection.connect()
        #expect(connection.transport == .shell)
        #expect(connection.note != nil)
        #expect(connection.sibling().note != nil)
        #expect(try connection.home().hasPrefix("/"))
        #expect(throws: SFTPError.self) { try connection.run(["pwd"]) }

        let remote = server.box.url("remote").path
        let odd = "it's $HOME [1] *.txt"
        try server.box.file("remote/" + odd, "odd")
        try server.box.file("remote/sub/deep.txt", "deep")
        // Three days ago: ls writes hour and minute only for recent dates.
        let old = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 60).rounded(.down) * 60 - 3 * 86_400)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: server.box.url("remote/sub/deep.txt").path)
        let entries = try connection.list(remote + "/")
        #expect(entries.map(\.name).sorted() == [odd, "sub"])
        #expect(entries.first { $0.name == odd }?.size == 3)
        // The date of the listing is the file's, whatever the zone.
        let deep = try connection.list(remote + "/sub").first
        #expect(deep.flatMap(\.modified).map { abs($0.timeIntervalSince(old)) < 60 } == true)
        #expect(throws: SFTPError.self) { try connection.list(remote + "/missing") }

        // Down, files and folders, with the executable bit and the date.
        try server.box.file("remote/run.sh", "#!/bin/sh\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: server.box.url("remote/run.sh").path)
        try server.box.dir("local")
        try connection.download([remote + "/" + odd, remote + "/sub", remote + "/run.sh"], to: server.box.url("local"))
        #expect(server.box.read("local/" + odd) == "odd")
        #expect(server.box.read("local/sub/deep.txt") == "deep")
        let local = try FileManager.default.attributesOfItem(atPath: server.box.url("local/run.sh").path)
        #expect((local[.posixPermissions] as? NSNumber)?.intValue == 0o755)
        let localDeep = try FileManager.default.attributesOfItem(atPath: server.box.url("local/sub/deep.txt").path)
        #expect((localDeep[.modificationDate] as? Date).map { abs($0.timeIntervalSince(old)) < 60 } == true)

        // Up, a large file too, keeping permissions and date.
        let large = String(repeating: "0123456789abcdef", count: 300_000)
        try server.box.file("up/big file.bin", large)
        try server.box.file("up/inner/x.sh", "x")
        try FileManager.default.setAttributes([.posixPermissions: 0o700, .modificationDate: old],
                                              ofItemAtPath: server.box.url("up/inner/x.sh").path)
        var fractions: [Double] = []
        try connection.perform(SFTPTransfer.uploadSteps([server.box.url("up")], into: remote)) { _, fraction in
            fractions.append(fraction)
        }
        #expect(server.box.read("remote/up/big file.bin") == large)
        let up = try FileManager.default.attributesOfItem(atPath: server.box.url("remote/up/inner/x.sh").path)
        #expect((up[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        #expect((up[.modificationDate] as? Date).map { abs($0.timeIntervalSince(old)) < 2 } == true)
        #expect(fractions.first == 0 && fractions.count > 2 && fractions == fractions.sorted())

        // A tree, and what is there already.
        let tree = try connection.tree(remote + "/up")
        #expect(tree.map(\.relative).sorted() == ["big file.bin", "inner", "inner/x.sh"])
        let found = try connection.existing(in: remote, names: ["up"])
        #expect(found[remote + "/up/inner/x.sh"]?.isDirectory == false)

        // Rename, new folder, delete; a name taken is not overwritten.
        try connection.rename([(remote + "/" + odd, remote + "/renamed.txt")])
        #expect(server.box.read("remote/renamed.txt") == "odd")
        #expect(throws: SFTPError.self) { try connection.rename([(remote + "/renamed.txt", remote + "/sub")]) }
        #expect(server.box.exists("remote/renamed.txt"))
        try connection.makeDirectory(remote + "/made")
        #expect(server.box.exists("remote/made"))
        #expect(throws: SFTPError.failed(L("«%@» esiste già.", "made"))) { try connection.makeDirectory(remote + "/made") }
        try connection.remove([(remote + "/sub", true), (remote + "/renamed.txt", false)])
        #expect(!server.box.exists("remote/sub") && !server.box.exists("remote/renamed.txt"))

        // After a move, the sources go: files, then the folders left empty.
        let moved = SFTPTransfer.downloadSteps(
            [RemoteTreeEntry(path: remote + "/up", relative: "up", isDirectory: true, size: 0, modified: nil)],
            trees: [remote + "/up": tree], into: server.box.url("moved"))
        try connection.perform(moved) { _, _ in }
        #expect(server.box.read("moved/up/inner/x.sh") == "x")
        try connection.removeSources(of: moved)
        #expect(!server.box.exists("remote/up"))
    }
}
