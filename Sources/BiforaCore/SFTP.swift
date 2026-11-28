import Foundation

/// A folder on a server reached with SFTP: `sftp://user@host:port/path`.
public struct RemoteLocation: Hashable, Sendable {
    public var user: String?
    public var host: String
    public var port: Int?
    /// Absolute; empty for the home folder of the user, until it is known.
    public var path: String

    public init(user: String? = nil, host: String, port: Int? = nil, path: String = "") {
        self.user = user?.isEmpty == true ? nil : user
        self.host = host
        self.port = port
        self.path = path
    }

    public static let scheme = "sftp"

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, let host = url.host, !host.isEmpty else { return nil }
        let path = url.path
        self.init(user: url.user, host: host, port: url.port, path: path == "/" && url.absoluteString.hasSuffix(host) ? "" : path)
    }

    /// The address as a URL, which is what a panel and its tabs keep.
    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.user = user
        components.host = host
        components.port = port
        components.path = path
        return components.url ?? URL(string: "\(Self.scheme)://\(host)")!
    }

    /// What was typed to reach a server: `sftp://user@host:22/path`,
    /// `user@host:/path` as `scp` takes it, `host:2222`, or just `host` (a
    /// name of `~/.ssh/config` too).
    public static func parse(_ typed: String) -> RemoteLocation? {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !text.contains(" ") || text.lowercased().hasPrefix("sftp://") else { return nil }
        if text.lowercased().hasPrefix("sftp://") {
            return URL(string: text).flatMap(RemoteLocation.init(url:))
        }
        var rest = Substring(text)
        var user: String?
        if let at = rest.lastIndex(of: "@") {
            user = String(rest[..<at])
            rest = rest[rest.index(after: at)...]
        }
        var host = String(rest)
        var port: Int?
        var path = ""
        if let colon = rest.firstIndex(of: ":") {
            host = String(rest[..<colon])
            let after = String(rest[rest.index(after: colon)...])
            if let number = Int(after), (1...65535).contains(number) {
                port = number
            } else if after.hasPrefix("/") {
                path = after
            } else if !after.isEmpty {
                return nil
            }
        }
        guard !host.isEmpty, !host.contains("/") else { return nil }
        return RemoteLocation(user: user, host: host, port: port, path: path)
    }

    /// `user@host`, as ssh takes it.
    public var destination: String { user.map { "\($0)@\(host)" } ?? host }

    /// The server as a person reads it: `user@host` or `user@host:2222`.
    public var title: String { destination + (port.map { ":\($0)" } ?? "") }

    /// The same server, with no folder.
    public var server: RemoteLocation { RemoteLocation(user: user, host: host, port: port) }

    public var name: String {
        let last = (path as NSString).lastPathComponent
        return last.isEmpty || last == "/" ? title : last
    }

    public func child(_ name: String) -> RemoteLocation {
        var copy = self
        copy.path = path.hasSuffix("/") ? path + name : path + "/" + name
        return copy
    }

    /// The folder above; nil at the root.
    public var parent: RemoteLocation? {
        guard !path.isEmpty, path != "/" else { return nil }
        var copy = self
        let up = (path as NSString).deletingLastPathComponent
        copy.path = up.isEmpty ? "/" : up
        return copy
    }
}

/// A row of a remote folder.
public struct RemoteEntry: Equatable, Sendable {
    public let name: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let size: Int64
    public let modified: Date?
    /// As `ls -l` writes them: `rwxr-xr-x`.
    public let permissions: String
}

/// What `sftp` prints, read back.
public enum SFTPListing {
    private static let line = try! NSRegularExpression(
        pattern: #"^([-dlbcps])([-rwxsStT]{9})\S*\s+\S+\s+\S+\s+\S+\s+(\d+)\s+([A-Z][a-z]{2})\s+(\d{1,2})\s+(\d{1,2}:\d{2}|\d{4})\s(.*)$"#)
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// The rows of `ls -an <folder>` (with numeric owners, so that the
    /// format is the one of the client, the same whatever the server).
    public static func parse(_ output: String, now: Date = Date(), calendar: Calendar = .current) -> [RemoteEntry] {
        output.split(separator: "\n", omittingEmptySubsequences: true).compactMap { raw -> RemoteEntry? in
            let text = String(raw)
            guard !text.hasPrefix("sftp>"),
                  let match = line.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            func group(_ index: Int) -> String { String(text[Range(match.range(at: index), in: text)!]) }
            let full = group(7)
            let name = full.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? full
            guard name != ".", name != ".." else { return nil }
            let kind = group(1)
            return RemoteEntry(
                name: name, isDirectory: kind == "d", isSymlink: kind == "l",
                size: Int64(group(3)) ?? 0,
                modified: date(month: group(4), day: group(5), timeOrYear: group(6), now: now, calendar: calendar),
                permissions: group(2))
        }
    }

    static func date(month: String, day: String, timeOrYear: String, now: Date, calendar: Calendar) -> Date? {
        guard let monthIndex = months.firstIndex(of: month), let dayNumber = Int(day) else { return nil }
        var parts = DateComponents()
        parts.month = monthIndex + 1
        parts.day = dayNumber
        if timeOrYear.contains(":") {
            let time = timeOrYear.split(separator: ":")
            parts.hour = Int(time[0])
            parts.minute = Int(time[1])
            parts.year = calendar.component(.year, from: now)
            // A recent date written without its year: last year when this
            // year it would still have to come.
            if let date = calendar.date(from: parts), date > now.addingTimeInterval(86_400) {
                parts.year! -= 1
            }
        } else {
            parts.year = Int(timeOrYear)
        }
        return calendar.date(from: parts)
    }

    /// The folder of `pwd`: `Remote working directory: /home/me`.
    public static func workingDirectory(_ output: String) -> String? {
        output.split(separator: "\n").lazy.compactMap { line -> String? in
            guard let range = line.range(of: "Remote working directory: ") else { return nil }
            return String(line[range.upperBound...])
        }.first
    }
}

/// The commands sent to `sftp` in batch mode.
public enum SFTPCommand {
    /// A path as `sftp` reads it: every ASCII character other than letters,
    /// digits and `/._-` escaped with a backslash, which also keeps `*`,
    /// `?` and `[` from being taken as patterns.
    public static func escape(_ path: String) -> String {
        var result = ""
        for character in path {
            if character.isASCII, !(character.isLetter || character.isNumber || "/._-".contains(character)) {
                result.append("\\")
            }
            result.append(character)
        }
        return result
    }

    public static func list(_ path: String) -> String { "ls -an " + escape(path) }
    public static func download(_ remote: String, to local: String) -> String { "get -pr " + escape(remote) + " " + escape(local) }
    public static func upload(_ local: String, to remote: String) -> String { "put -pr " + escape(local) + " " + escape(remote) }
    public static func makeDirectory(_ path: String) -> String { "mkdir " + escape(path) }
    public static func remove(_ path: String) -> String { "rm " + escape(path) }
    public static func removeDirectory(_ path: String) -> String { "rmdir " + escape(path) }
    public static func rename(_ from: String, _ to: String) -> String { "rename " + escape(from) + " " + escape(to) }
}

public enum SFTPError: Error, Equatable, LocalizedError {
    case failed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .cancelled: return L("Operazione annullata.")
        case .failed(let message): return message.isEmpty ? L("Il server non ha risposto come atteso.") : message
        }
    }
}

/// Talks to one server with the `ssh` and `sftp` of macOS. A master
/// connection is opened once (asking for a password through `SSH_ASKPASS`
/// when the server wants one) and every command after it goes through it,
/// fast and without asking again.
public final class SFTPConnection: @unchecked Sendable {
    public let server: RemoteLocation
    /// More options for ssh and sftp (the tests give their own key).
    public var extraOptions: [String] = []
    /// Added to the environment of ssh: `SSH_ASKPASS` and its company.
    public var environment: [String: String] = [:]
    /// Seconds a command may run.
    public var timeout: TimeInterval = 600

    private let lock = NSLock()
    private var running: Process?
    private var cancelled = false

    public init(server: RemoteLocation) {
        self.server = server.server
    }

    /// Where the sockets of the master connections are: short, as a socket
    /// path must be, and only for this user.
    public static let controlDirectory: URL = {
        let url = URL(fileURLWithPath: "/tmp/bifora-ssh-\(getuid())", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }()

    private var controlOptions: [String] {
        ["-o", "ControlPath=\(Self.controlDirectory.path)/%C"]
    }

    private var portOption: (ssh: [String], sftp: [String]) {
        guard let port = server.port else { return ([], []) }
        return (["-p", String(port)], ["-P", String(port)])
    }

    /// The arguments of the ssh that opens the master connection.
    func masterArguments() -> [String] {
        ["-f", "-N", "-o", "ControlMaster=yes", "-o", "ControlPersist=600", "-o", "ServerAliveInterval=30",
         "-o", "ConnectTimeout=20"] + controlOptions + extraOptions + portOption.ssh + ["--", server.destination]
    }

    /// The arguments of an sftp that goes through the master connection.
    func sftpArguments() -> [String] {
        ["-b", "-", "-o", "ControlMaster=no"] + controlOptions + extraOptions + portOption.sftp + ["--", server.destination]
    }

    /// Whether a master connection to the server is open.
    public func isConnected() -> Bool {
        let result = try? run("/usr/bin/ssh", ["-O", "check"] + controlOptions + extraOptions + portOption.ssh
                              + ["--", server.destination], timeout: 10)
        return result?.status == 0
    }

    /// Opens the master connection, unless it is open already. The
    /// password, if the server wants one, is asked through `environment`.
    public func connect() throws {
        guard !isConnected() else { return }
        let result = try run("/usr/bin/ssh", masterArguments(), timeout: 120)
        guard result.status == 0 else { throw SFTPError.failed(Self.reason(result.errors)) }
    }

    /// Closes the master connection.
    public func disconnect() {
        _ = try? run("/usr/bin/ssh", ["-O", "exit"] + controlOptions + extraOptions + portOption.ssh
                     + ["--", server.destination], timeout: 10)
    }

    /// Runs commands of sftp, one per line; stops at the first that fails,
    /// unless it starts with `-`. Returns what sftp wrote.
    @discardableResult
    public func run(_ commands: [String]) throws -> String {
        try connect()
        let input = Data((commands.joined(separator: "\n") + "\n").utf8)
        let result = try run("/usr/bin/sftp", sftpArguments(), input: input, timeout: timeout)
        guard result.status == 0 else { throw SFTPError.failed(Self.reason(result.errors)) }
        return result.output
    }

    public func list(_ path: String) throws -> [RemoteEntry] {
        SFTPListing.parse(try run([SFTPCommand.list(path)]))
    }

    /// The home folder of the user on the server.
    public func home() throws -> String {
        SFTPListing.workingDirectory(try run(["pwd"])) ?? "/"
    }

    /// Stops the command running.
    public func cancel() {
        lock.withLock {
            cancelled = true
            if let running, running.isRunning { running.terminate() }
        }
    }

    /// The useful line of what ssh or sftp wrote on failing.
    static func reason(_ errors: String) -> String {
        let lines = errors.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Warning: Permanently added") && !$0.hasPrefix("sftp>") }
        return lines.last ?? ""
    }

    struct Result {
        let status: Int32
        let output: String
        let errors: String
    }

    private func run(_ tool: String, _ arguments: [String], input: Data? = nil, timeout: TimeInterval) throws -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        // English months in the listings.
        environment["LC_ALL"] = "C"
        for (key, value) in self.environment { environment[key] = value }
        process.environment = environment
        let feed = input.map { _ in Pipe() }
        process.standardInput = feed ?? FileHandle.nullDevice
        // ssh -f leaves a child in the background that keeps whatever it was
        // given open: its messages go to a file, read once it has returned.
        let detaches = arguments.contains("-f")
        let output = Pipe()
        let errors = Pipe()
        let errorFile = FileManager.default.temporaryDirectory.appendingPathComponent("bifora-ssh-\(UUID().uuidString).log")
        if detaches {
            FileManager.default.createFile(atPath: errorFile.path, contents: nil)
            process.standardOutput = FileHandle.nullDevice
            process.standardError = try FileHandle(forWritingTo: errorFile)
        } else {
            process.standardOutput = output
            process.standardError = errors
        }
        defer { if detaches { try? FileManager.default.removeItem(at: errorFile) } }
        try lock.withLock {
            if cancelled { throw SFTPError.cancelled }
            try process.run()
            running = process
        }
        if let feed, let input {
            DispatchQueue.global(qos: .userInitiated).async {
                try? feed.fileHandleForWriting.write(contentsOf: input)
                try? feed.fileHandleForWriting.close()
            }
        }
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        defer { watchdog.cancel() }

        var outputData = Data()
        var errorData = Data()
        if detaches {
            process.waitUntilExit()
            errorData = (try? Data(contentsOf: errorFile)) ?? Data()
        } else {
            // Both pipes are drained at once, or a chatty one would block.
            let reader = DispatchGroup()
            reader.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                errorData = errors.fileHandleForReading.readDataToEndOfFile()
                reader.leave()
            }
            outputData = output.fileHandleForReading.readDataToEndOfFile()
            reader.wait()
            process.waitUntilExit()
        }
        lock.withLock { running = nil }
        if lock.withLock({ cancelled }) { throw SFTPError.cancelled }
        return Result(
            status: process.terminationStatus, output: String(decoding: outputData, as: UTF8.self),
            errors: String(decoding: errorData, as: UTF8.self))
    }
}

extension SFTPConnection {
    /// Deletes files, and folders with everything inside them.
    public func remove(_ items: [(path: String, isDirectory: Bool)], onItem: (String) -> Void = { _ in }) throws {
        var commands: [String] = []
        func collect(_ path: String, isDirectory: Bool) throws {
            if isDirectory {
                for entry in try list(path) {
                    try collect(path + "/" + entry.name, isDirectory: entry.isDirectory)
                }
                commands.append(SFTPCommand.removeDirectory(path))
            } else {
                commands.append(SFTPCommand.remove(path))
            }
        }
        for item in items {
            onItem((item.path as NSString).lastPathComponent)
            try collect(item.path, isDirectory: item.isDirectory)
        }
        if !commands.isEmpty { try run(commands) }
    }

    /// Copies files and folders of the server into a local folder, each
    /// under its own name; folders with everything inside them.
    public func download(_ paths: [String], to directory: URL, onItem: (String) -> Void = { _ in }) throws {
        for path in paths {
            let name = (path as NSString).lastPathComponent
            onItem(name)
            try run([SFTPCommand.download(path, to: directory.appendingPathComponent(name).path)])
        }
    }

    /// Copies local files and folders into a folder of the server.
    public func upload(_ urls: [URL], to directory: String, onItem: (String) -> Void = { _ in }) throws {
        for url in urls {
            onItem(url.lastPathComponent)
            let target = directory.hasSuffix("/") ? directory + url.lastPathComponent : directory + "/" + url.lastPathComponent
            try run([SFTPCommand.upload(url.path, to: target)])
        }
    }
}
