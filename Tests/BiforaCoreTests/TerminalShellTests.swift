import Foundation
import Testing
@testable import BiforaCore

@Suite struct TerminalShellTests {
    @Test func readsTheFolderOfAReport() {
        #expect(TerminalShell.folder(fromReport: "file://mac.local/Users/me/a%20b") == "/Users/me/a b")
        #expect(TerminalShell.folder(fromReport: "file:///tmp/citt%C3%A0") == "/tmp/città")
        #expect(TerminalShell.folder(fromReport: "/plain/path") == "/plain/path")
        #expect(TerminalShell.folder(fromReport: "http://example.com/x") == nil)
        #expect(TerminalShell.changeDirectory(to: "/a b/it's") == "\u{15} builtin cd -- '/a b/it'\\''s'\r")
        #expect(TerminalShell.language(for: Locale(identifier: "it_IT")) == "it_IT.UTF-8")
        #expect(TerminalShell.language(for: Locale(identifier: "en_US@rg=itzzzz")) == "en_US.UTF-8")
    }

    @Test func setsTheEnvironment() {
        let zdotdir = URL(fileURLWithPath: "/tmp/bifora-zsh")
        let plain = TerminalShell.environment(base: ["HOME": "/Users/me"], zdotdir: zdotdir, language: "it_IT.UTF-8")
        #expect(plain["ZDOTDIR"] == "/tmp/bifora-zsh" && plain["BIFORA_USER_ZDOTDIR"] == nil)
        #expect(plain["TERM"] == "xterm-256color" && plain["LANG"] == "it_IT.UTF-8")
        let own = TerminalShell.environment(base: ["ZDOTDIR": "/Users/me/.config/zsh", "LANG": "en_GB.UTF-8"], zdotdir: zdotdir, language: "x")
        #expect(own["BIFORA_USER_ZDOTDIR"] == "/Users/me/.config/zsh" && own["LANG"] == "en_GB.UTF-8")
    }

    /// A real zsh, login and interactive, on the files of Bifora: the
    /// user's files are read in order, the folder is reported at the
    /// prompt, and ZDOTDIR is the user's again at the end.
    @Test func readsTheUserFilesAndReportsTheFolder() throws {
        let box = try Sandbox()
        let bifora = box.url("bifora")
        try TerminalShell.install(in: bifora)
        try box.dir("user")
        for name in [".zshenv", ".zprofile", ".zshrc", ".zlogin"] {
            try box.file("user/" + name, "print -rn -- \(name.dropFirst())' '\n")
        }
        let folder = try box.dir("città e spazi")
        var environment = TerminalShell.environment(
            base: ProcessInfo.processInfo.environment.merging(["ZDOTDIR": box.url("user").path, "HOME": box.root.path]) { $1 },
            zdotdir: bifora, language: "en_US.UTF-8")
        environment["PS1"] = ""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: TerminalShell.shellPath)
        process.arguments = ["-l", "-i", "-c", "cd \(ShellQuote.quote(folder.path)); bifora_report_folder; print; print -r -- \"Z=${ZDOTDIR-unset}\""]
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.hasPrefix("zshenv zprofile zshrc zlogin "))
        let report = try #require(text.range(of: "\u{1B}]7;").map { String(text[$0.upperBound...].prefix { $0 != "\u{07}" }) })
        #expect(TerminalShell.folder(fromReport: report) == folder.path)
        #expect(text.contains("Z=" + box.url("user").path))
    }
}
