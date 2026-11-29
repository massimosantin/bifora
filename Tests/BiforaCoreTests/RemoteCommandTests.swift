import Foundation
import Testing
@testable import BiforaCore

@Suite struct RemoteCommandFilterTests {
    @Test func showsOnlyWhatTheCommandWrote() {
        var filter = RemoteCommandScript.Filter()
        let output = "Welcome to the server\n" + RemoteCommandScript.start + "one\ntwo\n" + "\u{1}BIFORA-PWD:/srv/app\u{1}"
        var shown = ""
        // In pieces of three, marks cut anywhere.
        var index = output.startIndex
        while index < output.endIndex {
            let next = output.index(index, offsetBy: 3, limitedBy: output.endIndex) ?? output.endIndex
            shown += filter.take(String(output[index..<next]))
            index = next
        }
        let (rest, folder) = filter.finish()
        #expect(shown + rest == "one\ntwo\n")
        #expect(folder == "/srv/app")
    }

    @Test func saysWhyWhenItNeverStarted() {
        var filter = RemoteCommandScript.Filter()
        #expect(filter.take("ssh: connect to host x port 22: Connection refused\n").isEmpty)
        let (rest, folder) = filter.finish()
        #expect(rest.contains("Connection refused"))
        #expect(folder == nil)

        // An exit inside the command: no folder, the output all there.
        var ended = RemoteCommandScript.Filter()
        let shown = ended.take(RemoteCommandScript.start + "bye\n")
        let end = ended.finish()
        #expect(shown + end.text == "bye\n" && end.folder == nil)
    }

    @Test func writesTheScript() {
        let script = RemoteCommandScript.make(command: "ls | wc -l", folder: "/srv/it's")
        #expect(script.contains("cd '/srv/it'\\''s' || exit 1\n{ ls | wc -l\n} </dev/null 2>&1\n"))
        #expect(RemoteCommandScript.make(command: "pwd", folder: "").contains("cd '.' || exit 1"))
    }
}

@Suite(.serialized) struct RemoteCommandServerTests {
    /// Runs `command` in `folder` through `connection`, waiting for its end.
    private func run(_ command: String, in folder: String, on connection: SFTPConnection) -> (output: String, result: ShellCommand.Result?) {
        let remote = RemoteCommand(command: command, folder: folder) {
            try connection.connect()
            guard let launch = connection.scriptLaunch() else { throw SFTPError.failed("no commands") }
            return launch
        }
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var output = ""
        var result: ShellCommand.Result?
        remote.onOutput = { text in lock.withLock { output += text } }
        remote.onExit = { value in
            lock.withLock { result = value }
            done.signal()
        }
        remote.start()
        _ = done.wait(timeout: .now() + 30)
        return lock.withLock { (output, result) }
    }

    @Test func runsCommandsOnTheServer() throws {
        for sftp in [true, false] {
            guard let server = try TestServer(sftp: sftp) else { return }
            let connection = server.connection()
            defer { connection.disconnect() }
            try connection.connect()
            #expect(connection.acceptsCommands == true)
            try server.box.file("remote/sub dir/a.txt", "a")
            let folder = server.box.url("remote").path

            let (output, result) = run("echo hello; cd 'sub dir' && ls; echo oops >&2", in: folder, on: connection)
            #expect(output == "hello\na.txt\noops\n")
            #expect(result?.exitCode == 0)
            // The folder the cd left it in, as the server writes it.
            #expect(result?.directory?.path.hasSuffix("/remote/sub dir") == true)

            let failed = run("exit 3", in: folder, on: connection)
            #expect(failed.result?.exitCode == 3 && failed.result?.directory == nil)
            let missing = run("ls", in: folder + "/missing", on: connection)
            #expect(missing.result?.exitCode == 1 && !missing.output.isEmpty)

            // In a terminal: ssh with a terminal, into the folder.
            let terminal = connection.terminalCommand(folder: folder, command: "make")
            #expect(terminal.hasPrefix("/usr/bin/ssh -t "))
            #expect(terminal.contains("&& make; exec \"$SHELL\" -l"))
        }
    }

    @Test func refusesCommandsWhereThereIsOnlySFTP() throws {
        guard let server = try TestServer(onlySFTP: true) else { return }
        let connection = server.connection()
        defer { connection.disconnect() }
        try connection.connect()
        #expect(connection.transport == .sftp)
        #expect(connection.acceptsCommands == false)
        #expect(connection.scriptLaunch() == nil)
        #expect(connection.sibling().acceptsCommands == false)
        let (output, result) = run("ls", in: "/", on: connection)
        #expect(result?.exitCode == 255 && output.contains("no commands"))
    }
}
