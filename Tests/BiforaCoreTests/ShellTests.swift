import Foundation
import Testing
@testable import BiforaCore

/// Runs a command with a bare zsh (no user configuration) and waits for it.
private func runShell(
    _ command: String, in directory: URL, terminateAfter delay: TimeInterval? = nil
) throws -> (output: String, result: ShellCommand.Result, seconds: TimeInterval) {
    final class Collected: @unchecked Sendable {
        var output = ""
        var result: ShellCommand.Result?
    }
    let collected = Collected()
    let done = DispatchSemaphore(value: 0)
    let shell = ShellCommand(command, directory: directory, loadsUserConfiguration: false)
    shell.onOutput = { collected.output += $0 }
    shell.onExit = {
        collected.result = $0
        done.signal()
    }
    let started = Date()
    try shell.start()
    if let delay {
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { shell.terminate() }
    }
    guard done.wait(timeout: .now() + 20) == .success, let result = collected.result else {
        shell.terminate()
        throw CocoaError(.userCancelled)
    }
    return (collected.output, result, Date().timeIntervalSince(started))
}

@Suite struct ShellQuoteTests {
    @Test func leavesPlainNamesAlone() {
        #expect(ShellQuote.quote("report-2026_v1.txt") == "report-2026_v1.txt")
        #expect(ShellQuote.quote("/Users/me/Città/è.txt") == "/Users/me/Città/è.txt")
    }

    @Test func quotesWhatTheShellWouldInterpret() {
        #expect(ShellQuote.quote("My File.txt") == "'My File.txt'")
        #expect(ShellQuote.quote("a$b") == "'a$b'")
        #expect(ShellQuote.quote("*.jpg") == "'*.jpg'")
        #expect(ShellQuote.quote("~backup") == "'~backup'")
        #expect(ShellQuote.quote("=ls") == "'=ls'")
        #expect(ShellQuote.quote("") == "''")
        #expect(ShellQuote.quote("l'altro file") == "'l'\\''altro file'")
    }

    @Test func quotedNamesReachTheCommandIntact() throws {
        let box = try Sandbox()
        let names = ["My File.txt", "l'altro $HOME.txt", "*.jpg", "a;b&c|d", "tab\there"]
        for name in names {
            let (output, result, _) = try runShell("print -rn -- \(ShellQuote.quote(name))", in: box.root)
            #expect(output == name)
            #expect(result.exitCode == 0)
        }
    }
}

@Suite struct TerminalTextTests {
    @Test func stripsEscapeSequences() {
        #expect(TerminalText.plain("\u{1B}[1;31mrosso\u{1B}[0m") == "rosso")
        #expect(TerminalText.plain("\u{1B}]1337;CurrentDir=/tmp\u{07}ciao") == "ciao")
        #expect(TerminalText.plain("\u{1B}]0;titolo\u{1B}\\ciao") == "ciao")
        #expect(TerminalText.plain("a\u{08}b\u{07}") == "ab")
    }

    @Test func normalisesLineEndings() {
        #expect(TerminalText.plain("uno\r\ndue\n") == "uno\ndue\n")
        #expect(TerminalText.plain("10%\r50%\r") == "10%\n50%\n")
        #expect(TerminalText.plain("a\tb") == "a\tb")
    }
}

@Suite struct ShellCommandTests {
    @Test func capturesOutputAndExitCode() throws {
        let box = try Sandbox()
        try box.file("a.txt")
        try box.file("b.txt")
        let (output, result, _) = try runShell("print -l *.txt; print -u2 errore; exit 3", in: box.root)
        #expect(output == "a.txt\nb.txt\nerrore\n")
        #expect(result.exitCode == 3)
        #expect(!result.wasTerminated)
    }

    @Test func runsInTheGivenDirectory() throws {
        let box = try Sandbox()
        try box.dir("sub")
        let (_, result, _) = try runShell("touch created.txt", in: box.url("sub"))
        #expect(box.exists("sub/created.txt"))
        #expect(result.directory?.path == box.url("sub").path)
    }

    @Test func reportsTheDirectoryLeftByCd() throws {
        let box = try Sandbox()
        try box.dir("sub/deep")
        let (output, result, _) = try runShell("cd sub/deep && print -r -- ok", in: box.root)
        #expect(output == "ok\n")
        #expect(result.directory?.path == box.url("sub/deep").path)

        let up = try runShell("cd ..", in: box.url("sub/deep")).result
        #expect(up.directory?.path == box.url("sub").path)

        let failed = try runShell("cd sub; false", in: box.root).result
        #expect(failed.exitCode == 1)
        #expect(failed.directory?.path == box.url("sub").path)

        let exited = try runShell("cd sub; exit 7", in: box.root).result
        #expect(exited.exitCode == 7)
        #expect(exited.directory?.path == box.url("sub").path)
    }

    @Test func failedCdStaysPut() throws {
        let box = try Sandbox()
        let (output, result, _) = try runShell("cd nowhere", in: box.root)
        #expect(output.contains("nowhere"))
        #expect(result.exitCode != 0)
        #expect(result.directory?.path == box.root.path)
    }

    @Test func reportsSyntaxErrorsOnLineOne() throws {
        let box = try Sandbox()
        let (output, result, _) = try runShell("echo 'unterminated", in: box.root)
        #expect(output.hasPrefix("zsh:1:"))
        #expect(result.exitCode != 0)
        #expect(result.directory == nil)

        let missing = try runShell("no-such-command-here", in: box.root)
        #expect(missing.output == "zsh:1: command not found: no-such-command-here\n")
        #expect(missing.result.exitCode == 127)
    }

    @Test func standardInputIsEmpty() throws {
        let box = try Sandbox()
        let (output, result, seconds) = try runShell("cat; print done", in: box.root)
        #expect(output == "done\n")
        #expect(result.exitCode == 0)
        #expect(seconds < 5)
    }

    @Test func deliversLargeAndNonASCIIOutputWhole() throws {
        let box = try Sandbox()
        let (output, _, _) = try runShell("repeat 30000 print -r -- 'però € 0123456789'", in: box.root)
        #expect(output.count == 30000 * "però € 0123456789\n".count)
        #expect(!output.contains("\u{FFFD}"))
    }

    @Test func terminateStopsTheWholeCommand() throws {
        let box = try Sandbox()
        let (output, result, seconds) = try runShell(
            "print start; sleep 30; print after; sleep 30", in: box.root, terminateAfter: 0.5)
        #expect(output == "start\n")
        #expect(result.wasTerminated)
        #expect(result.exitCode != 0)
        #expect(seconds < 5)
    }

    /// What Bifora does when it quits: the command ends at once, even one
    /// that ignores Ctrl+C, with what it started.
    @Test func hangUpEndsTheCommandAtOnce() throws {
        let box = try Sandbox()
        let shell = ShellCommand("trap '' INT; print start; sleep 30 & sleep 30", directory: box.root, loadsUserConfiguration: false)
        let done = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var result: ShellCommand.Result? }
        let box2 = Box()
        shell.onExit = {
            box2.result = $0
            done.signal()
        }
        let started = Date()
        try shell.start()
        Thread.sleep(forTimeInterval: 0.5)
        shell.hangUp()
        #expect(done.wait(timeout: .now() + 5) == .success)
        #expect(box2.result?.wasTerminated == true)
        #expect(Date().timeIntervalSince(started) < 3)
    }

    @Test func doesNotWaitForBackgroundJobs() throws {
        let box = try Sandbox()
        let (output, result, seconds) = try runShell("sleep 6 & print started", in: box.root)
        #expect(output == "started\n")
        #expect(result.exitCode == 0)
        #expect(seconds < 4)
    }

    @Test func missingDirectoryFailsToStart() throws {
        let box = try Sandbox()
        let shell = ShellCommand("true", directory: box.url("gone"), loadsUserConfiguration: false)
        #expect(throws: (any Error).self) { try shell.start() }
    }
}

@Suite struct CommandHistoryTests {
    @Test func remembersCommandsWithoutDuplicates() {
        var history = CommandHistory(limit: 3)
        history.add("ls")
        history.add("  pwd  ")
        history.add("")
        history.add("ls")
        #expect(history.entries == ["pwd", "ls"])
        history.add("a")
        history.add("b")
        #expect(history.entries == ["ls", "a", "b"])
    }

    @Test func walksBackAndReturnsToTheDraft() {
        var history = CommandHistory(entries: ["one", "two", "three"])
        #expect(history.next() == nil)
        #expect(history.previous(current: "dra") == "three")
        #expect(history.previous(current: "three") == "two")
        #expect(history.previous(current: "two") == "one")
        #expect(history.previous(current: "one") == nil)
        #expect(history.next() == "two")
        #expect(history.next() == "three")
        #expect(history.next() == "dra")
        #expect(history.next() == nil)
    }

    @Test func addingRestartsBrowsing() {
        var history = CommandHistory(entries: ["one", "two"])
        _ = history.previous(current: "")
        _ = history.previous(current: "")
        history.add("three")
        #expect(history.previous(current: "x") == "three")
        var empty = CommandHistory()
        #expect(empty.previous(current: "x") == nil)
    }
}

@Suite struct TerminalScriptTests {
    @Test func runsTheCommandInTheDirectoryAndRemovesItself() throws {
        let box = try Sandbox()
        try box.dir("work dir")
        let emptyConfiguration = try box.dir("zdotdir")
        let script = box.url("run.command")
        try TerminalScript.make(command: "print -rn -- \"$PWD\" > here.txt", directory: box.url("work dir"))
            .write(to: script, atomically: true, encoding: .utf8)

        // Without a terminal the trailing interactive shell reads end of
        // file and exits at once; ZDOTDIR keeps the user's configuration out.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", script.path]
        process.environment = ["ZDOTDIR": emptyConfiguration.path, "PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        #expect(box.read("work dir/here.txt")?.hasSuffix("/work dir") == true)
        #expect(!box.exists("run.command"))
    }
}

@Suite struct TerminalAppTests {
    private let script = URL(fileURLWithPath: "/tmp/dir with space/Bifora-1.command")

    @Test func terminalIsTheDefaultAndOpensTheScript() throws {
        let terminal = try #require(TerminalApp.known.first)
        #expect(terminal.bundleIdentifier == TerminalApp.defaultIdentifier)
        #expect(terminal.launch == .openScript)
        #expect(terminal.arguments(script: script) == nil)
    }

    @Test func knownTerminalsGetTheScriptAsAnArgument() {
        func arguments(_ identifier: String) -> [String]? {
            TerminalApp.with(bundleIdentifier: identifier, name: "x").arguments(script: script)
        }
        #expect(arguments("com.googlecode.iterm2") == nil)
        #expect(arguments("com.mitchellh.ghostty") == ["-e", script.path])
        #expect(arguments("net.kovidgoyal.kitty") == [script.path])
        #expect(arguments("com.github.wez.wezterm") == ["start", "--", script.path])
        #expect(arguments("org.alacritty") == ["-e", script.path])
    }

    @Test func anyOtherApplicationOpensTheScript() {
        let other = TerminalApp.with(bundleIdentifier: "dev.warp.Warp-Stable", name: "Warp")
        #expect(other.name == "Warp")
        #expect(!other.isKnown)
        #expect(other.arguments(script: script) == nil)
        // Identifiers are matched without regard to case, as Launch
        // Services matches them.
        let iTerm = TerminalApp.with(bundleIdentifier: "com.googlecode.iTerm2", name: "iTerm")
        #expect(iTerm.isKnown)
        #expect(iTerm.name == "iTerm2")
    }

    @Test func identifiersAreUnique() {
        let identifiers = TerminalApp.known.map { $0.bundleIdentifier.lowercased() }
        #expect(Set(identifiers).count == identifiers.count)
    }
}
