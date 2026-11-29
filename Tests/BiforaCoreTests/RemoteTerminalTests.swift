import Foundation
import Testing
@testable import BiforaCore

/// What the terminal needs of a server: whether it takes commands, and the
/// ssh that opens a shell there.
@Suite(.serialized) struct RemoteTerminalTests {
    @Test func knowsWhetherAServerTakesCommands() throws {
        for (sftp, onlySFTP, accepts) in [(true, false, true), (false, false, true), (true, true, false)] {
            guard let server = try TestServer(sftp: sftp, onlySFTP: onlySFTP) else { return }
            let connection = server.connection()
            defer { connection.disconnect() }
            try connection.connect()
            #expect(connection.acceptsCommands == accepts)
            #expect(connection.sibling().acceptsCommands == accepts)
        }
    }

    @Test func opensAShellWithATerminal() {
        let connection = SFTPConnection(server: RemoteLocation(user: "me", host: "nas", port: 2222))
        let launch = connection.terminalLaunch(folder: "/srv/it's", command: "")
        #expect(launch.executable.path == "/usr/bin/ssh")
        #expect(launch.arguments.first == "-t" && launch.arguments.contains("-p") && launch.arguments.contains("2222"))
        #expect(launch.arguments.suffix(3) == ["--", "me@nas", #"cd '/srv/it'\''s' && exec "$SHELL" -l"#])
        let line = connection.terminalCommand(folder: "", command: "make")
        #expect(line.hasPrefix("/usr/bin/ssh -t ") && line.hasSuffix(#"me@nas 'make; exec "$SHELL" -l'"#))

        let container = DockerConnection(container: RemoteLocation(scheme: RemoteLocation.dockerScheme, host: "web"),
                                         tool: URL(fileURLWithPath: "/usr/local/bin/docker"))
        let exec = container.terminalLaunch(folder: "/app", command: "")
        #expect(exec.arguments.prefix(5) == ["exec", "-it", "-w", "/app", "web"])
    }
}
