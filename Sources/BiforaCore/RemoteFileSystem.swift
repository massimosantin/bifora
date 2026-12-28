import Foundation

/// The files of somewhere that is not this Mac, as a panel uses them: an
/// SFTP server or a container. What copies, renames and deletes there.
public protocol RemoteFileSystem: AnyObject, Sendable {
    /// The server or container, with no folder.
    var server: RemoteLocation { get }
    /// Ready to use: connected, or the container found running.
    func connect() throws
    func list(_ path: String) throws -> [RemoteEntry]
    /// The folder shown first: the home folder, the working one of a container.
    func home() throws -> String
    /// Everything under a folder, folders that cannot be read left out.
    func tree(_ root: String) throws -> [RemoteTreeEntry]
    /// Runs the steps that copy, telling which one has started and how far
    /// the whole has got.
    func perform(_ steps: [TransferStep], onProgress: @escaping (TransferStep, Double) -> Void) throws
    /// After a move: deletes there the sources of the steps copied, files
    /// first, then the folders left empty.
    func removeSources(of steps: [TransferStep]) throws
    func makeDirectory(_ path: String) throws
    func rename(_ moves: [(from: String, to: String)]) throws
    /// Deletes files, and folders with everything inside them.
    func remove(_ items: [(path: String, isDirectory: Bool)], onItem: (String) -> Void) throws
    /// Copies files and folders into a local folder, each under its name.
    func download(_ paths: [String], to directory: URL, onItem: (String) -> Void) throws
    /// Stops the command running.
    func cancel()
    /// A new connection like this one, for a job of its own.
    func sibling() -> RemoteFileSystem
    /// What the panel should say about how the files are reached, if
    /// anything.
    var note: String? { get }
    /// Whether the command line can run commands there: nil until known.
    var acceptsCommands: Bool? { get }
    /// How a script is handed to `sh` there, once connected; nil when it
    /// cannot be.
    func scriptLaunch() -> RemoteLaunch?
    /// The program that opens a shell there with a terminal, in `folder`,
    /// after running `command` if there is one.
    func terminalLaunch(folder: String, command: String) -> RemoteLaunch
}

extension RemoteFileSystem {
    /// The same, as a line for zsh on this Mac.
    public func terminalCommand(folder: String, command: String) -> String {
        let launch = terminalLaunch(folder: folder, command: command)
        return ([launch.executable.path] + launch.arguments).map(ShellQuote.quote).joined(separator: " ")
    }
}

extension RemoteFileSystem {
    public var note: String? { nil }

    /// What is in `folder` under each of `names`, and under those that are
    /// folders all they hold, by path: the places a copy into `folder` may
    /// find taken.
    public func existing(in folder: String, names: Set<String>) throws -> [String: FileFacts] {
        var found: [String: FileFacts] = [:]
        for entry in try list(folder) where names.contains(entry.name) {
            let path = SFTPTransfer.join(folder, entry.name)
            found[path] = FileFacts(isDirectory: entry.isDirectory, size: entry.size, modified: entry.modified)
            guard entry.isDirectory else { continue }
            for inner in try tree(path) {
                found[inner.path] = FileFacts(isDirectory: inner.isDirectory, size: inner.size, modified: inner.modified)
            }
        }
        return found
    }

    /// Throws when something is already at one of `paths`: sftp would
    /// replace a file without a word, and says only "Failure" for a folder.
    func refuseTaken(_ paths: [String]) throws {
        for (folder, places) in Dictionary(grouping: paths, by: { ($0 as NSString).deletingLastPathComponent }) {
            let present = Set(try list(folder).map(\.name))
            if let name = places.map({ ($0 as NSString).lastPathComponent }).first(where: present.contains) {
                throw SFTPError.failed(L("«%@» esiste già.", name))
            }
        }
    }
}

extension SFTPConnection: RemoteFileSystem {
    public func removeSources(of steps: [TransferStep]) throws {
        if try usesShell() { return try shellRemoveSources(of: steps) }
        let commands = SFTPTransfer.removalCommands(for: steps)
        if !commands.isEmpty { try run(commands) }
    }

    public func makeDirectory(_ path: String) throws {
        try refuseTaken([path])
        if try usesShell() {
            try shell(ShellScript.makeDirectory(path))
            return
        }
        try run([SFTPCommand.makeDirectory(path)])
    }

    public func rename(_ moves: [(from: String, to: String)]) throws {
        if try usesShell() { return try shellRename(moves) }
        try refuseTaken(moves.map(\.to))
        if !moves.isEmpty { try run(moves.map { SFTPCommand.rename($0.from, $0.to) }) }
    }

    public func sibling() -> RemoteFileSystem {
        let connection = SFTPConnection(server: server)
        connection.extraOptions = extraOptions
        connection.environment = environment
        connection.transport = transport
        connection.acceptsCommands = acceptsCommands
        return connection
    }

    /// Said in the panel when the server has no SFTP.
    public var note: String? {
        transport == .shell ? L("Senza SFTP, con la shell") : nil
    }

    public func scriptLaunch() -> RemoteLaunch? {
        guard acceptsCommands != false else { return nil }
        return RemoteLaunch(executable: URL(fileURLWithPath: "/usr/bin/ssh"), arguments: shellArguments(ShellScript.command),
                            environment: environment)
    }

    /// ssh with a terminal, through the connection that is open (or a new
    /// one, which asks in the terminal what it needs).
    public func terminalLaunch(folder: String, command: String) -> RemoteLaunch {
        var remote = folder.isEmpty ? "" : "cd " + ShellScript.quote(folder) + " && "
        if !command.isEmpty { remote += command + "; " }
        remote += #"exec "$SHELL" -l"#
        return RemoteLaunch(executable: URL(fileURLWithPath: "/usr/bin/ssh"),
                            arguments: ["-t"] + terminalOptions + ["--", server.destination, remote], environment: environment)
    }
}
