import Foundation
import Testing
@testable import BiforaCore

@Suite struct ChecksumTests {
    @Test func computesTheKnownValues() throws {
        let box = try Sandbox()
        try box.file("abc.txt", "abc")
        try box.file("empty.txt", "")
        let abc = try Checksum.compute(box.url("abc.txt"))
        #expect(abc[.md5] == "900150983cd24fb0d6963f7d28e17f72")
        #expect(abc[.sha1] == "a9993e364706816aba3e25717850c26c9cd0d89d")
        #expect(abc[.sha256] == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(abc[.sha512]?.hasPrefix("ddaf35a193617aba") == true)
        #expect(try Checksum.compute(box.url("empty.txt"))[.sha256]
            == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")

        // Larger than one piece, with progress.
        try Data(repeating: 7, count: 3 << 20).write(to: box.url("big.bin"))
        var seen: Int64 = 0
        _ = try Checksum.compute(box.url("big.bin"), progress: { seen = $0 })
        #expect(seen == 3 << 20)
        #expect(throws: CancellationError.self) { try Checksum.compute(box.url("big.bin"), shouldStop: { true }) }
    }

    @Test func comparesWrittenChecksums() {
        #expect(Checksum.matches("900150983CD24FB0D6963F7D28E17F72", "900150983cd24fb0d6963f7d28e17f72"))
        #expect(Checksum.matches(" 9001 5098 3cd2 4fb0d6963f7d28e17f72 ", "900150983cd24fb0d6963f7d28e17f72"))
        #expect(!Checksum.matches("", ""))
        #expect(!Checksum.matches("abc", "abd"))
        #expect(ChecksumAlgorithm.of(String(repeating: "a", count: 64)) == .sha256)
        #expect(ChecksumAlgorithm.of("abc") == nil)
    }

    @Test func readsAndWritesChecksumFiles() {
        let sha = String(repeating: "ab", count: 32)
        let md5 = String(repeating: "cd", count: 16)
        let text = """
        # made by hand
        \(sha)  release/app.zip
        \(md5) *notes.txt
        SHA256 (My File.dmg) = \(sha.uppercased())
        MD5 (x) = not-a-hash
        garbage line

        """
        let lines = ChecksumFile.parse(text)
        #expect(lines == [
            ChecksumFile.Line(hash: sha, name: "release/app.zip", algorithm: .sha256),
            ChecksumFile.Line(hash: md5, name: "notes.txt", algorithm: .md5),
            ChecksumFile.Line(hash: sha, name: "My File.dmg", algorithm: .sha256),
        ])
        #expect(ChecksumFile.text([(name: "a.txt", hash: md5)]) == "\(md5)  a.txt\n")
        #expect(ChecksumFile.isChecksumFile(named: "app.zip.sha256"))
        #expect(ChecksumFile.isChecksumFile(named: "SHA256SUMS"))
        #expect(!ChecksumFile.isChecksumFile(named: "main.swift"))
    }

    @Test func changesTheExecutableBits() throws {
        #expect(FileUtilities.executableMode(0o644, executable: true) == 0o755)
        #expect(FileUtilities.executableMode(0o600, executable: true) == 0o700)
        #expect(FileUtilities.executableMode(0o755, executable: false) == 0o644)
        let box = try Sandbox()
        let a = try box.file("a.sh"), b = try box.file("b.sh")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: a.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: b.path)
        func mode(_ url: URL) throws -> Int {
            (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
        }
        // One is not executable: both become so; then both stop being.
        #expect(try FileUtilities.toggleExecutable([a, b]))
        #expect(try mode(a) == 0o755)
        #expect(try !FileUtilities.toggleExecutable([a, b]))
        #expect(try mode(a) == 0o644)
        #expect(try mode(b) == 0o644)
    }

    @Test func findsRelativePaths() {
        func path(_ target: String, _ from: String) -> String {
            FileUtilities.relativePath(to: URL(fileURLWithPath: target), from: URL(fileURLWithPath: from))
        }
        #expect(path("/work/lib/a.txt", "/work/bin") == "../lib/a.txt")
        #expect(path("/work/a.txt", "/work") == "a.txt")
        #expect(path("/work", "/work") == ".")
        #expect(path("/other/x", "/work/deep/er") == "../../../other/x")
    }
}

@Suite struct AgentTests {
    @Test func knowsTheAgents() {
        #expect(AgentPreset.preset(for: " claude ")?.name == "Claude Code")
        #expect(AgentPreset.preset(for: "claude --continue") == nil)
        #expect(AgentPreset.known.contains { $0.command == AgentPreset.defaultCommand })
    }

    @Test func choosesTheFolder() {
        let folder = URL(fileURLWithPath: "/work/app/src")
        let root = URL(fileURLWithPath: "/work/app")
        #expect(AgentFolder.panel.resolve(folder, repositoryRoot: root) == folder)
        #expect(AgentFolder.repository.resolve(folder, repositoryRoot: root) == root)
        #expect(AgentFolder.repository.resolve(folder, repositoryRoot: nil) == folder)
    }

    @Test func runsTheCommandInTheFolder() {
        let script = TerminalScript.make(command: "claude", directory: URL(fileURLWithPath: "/work/My App"))
        #expect(script.contains("builtin cd -- '/work/My App' || exit 1\nclaude\n"))
    }
}
