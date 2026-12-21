import Foundation

/// A folder on a server reached with SFTP, `sftp://user@host:port/path`,
/// in a container of Docker or Podman, `docker://container/path`, or in a
/// container of a Kubernetes pod,
/// `k8s://pod/path?context=…&namespace=…&container=…`.
public struct RemoteLocation: Hashable, Sendable {
    /// `sftp`, `docker` or `k8s`.
    public var scheme: String
    public var user: String?
    public var host: String
    public var port: Int?
    /// Absolute; empty for the home folder of the user, until it is known.
    public var path: String
    /// For a pod: its cluster, namespace and container.
    public var kube: KubeTarget?

    public init(scheme: String = RemoteLocation.scheme, user: String? = nil, host: String, port: Int? = nil, path: String = "",
                kube: KubeTarget? = nil) {
        self.scheme = scheme
        self.user = user?.isEmpty == true ? nil : user
        self.host = host
        self.port = port
        self.path = path
        self.kube = kube
    }

    public static let scheme = "sftp"
    public static let dockerScheme = "docker"
    public static let kubernetesScheme = "k8s"
    /// The ConfigMaps and Secrets of a namespace, read only.
    public static let kubernetesConfigScheme = "k8scfg"
    public static let schemes: Set<String> = [scheme, dockerScheme, kubernetesScheme, kubernetesConfigScheme]

    /// Whether a typed text is the address of a server or of a container.
    public static func isAddress(_ text: String) -> Bool {
        schemes.contains { text.lowercased().hasPrefix($0 + "://") }
    }

    /// A container of Docker, Podman or Kubernetes: no user, no port.
    public var isContainer: Bool { scheme == Self.dockerScheme || isKubernetes }
    /// A pod, or the configuration of a namespace.
    public var isKubernetes: Bool { scheme == Self.kubernetesScheme || scheme == Self.kubernetesConfigScheme }
    public var isKubernetesConfig: Bool { scheme == Self.kubernetesConfigScheme }

    /// The ConfigMaps and Secrets of the namespace of `context`.
    public static func kubernetesConfig(context: String, namespace: String) -> RemoteLocation {
        RemoteLocation(scheme: kubernetesConfigScheme, host: namespace, kube: KubeTarget(context: context, namespace: namespace))
    }

    public init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), Self.schemes.contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        let path = url.path
        let isContainer = scheme != Self.scheme
        var kube: KubeTarget?
        if scheme == Self.kubernetesScheme || scheme == Self.kubernetesConfigScheme {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
            kube = KubeTarget(context: value("context"), namespace: value("namespace"), container: value("container"))
        }
        // No path, or only the slash after the host: the home folder.
        let bare = url.absoluteString.hasSuffix(host) || url.absoluteString.contains(host + "?")
        self.init(scheme: scheme, user: isContainer ? nil : url.user, host: host, port: isContainer ? nil : url.port,
                  path: path == "/" && bare ? "" : path, kube: kube)
    }

    /// The address as a URL, which is what a panel and its tabs keep.
    public var url: URL {
        var components = URLComponents()
        components.scheme = scheme
        components.user = user
        components.host = host
        components.port = port
        components.path = path
        if let kube {
            components.queryItems = [URLQueryItem(name: "context", value: kube.context),
                                     URLQueryItem(name: "namespace", value: kube.namespace),
                                     URLQueryItem(name: "container", value: kube.container)]
        }
        return components.url ?? URL(string: "\(scheme)://\(host)")!
    }

    /// What was typed to reach a server: `sftp://user@host:22/path`,
    /// `user@host:/path` as `scp` takes it, `host:2222`, or just `host` (a
    /// name of `~/.ssh/config` too).
    public static func parse(_ typed: String) -> RemoteLocation? {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !text.contains(" ") || isAddress(text) else { return nil }
        if isAddress(text) {
            return URL(string: text).flatMap(RemoteLocation.init(url:))
                ?? URL(string: text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? text)
                    .flatMap(RemoteLocation.init(url:))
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

    /// The server as a person reads it: `user@host` or `user@host:2222`;
    /// a pod as `namespace/pod`, with its container when one is named.
    public var title: String {
        if isKubernetesConfig { return host + " — ConfigMap, Secret" }
        if let kube {
            return (kube.namespace.isEmpty ? "" : kube.namespace + "/") + host + (kube.container.isEmpty ? "" : " › " + kube.container)
        }
        return destination + (port.map { ":\($0)" } ?? "")
    }

    /// The address as the header of a panel shows it: the URL, but a pod
    /// as `k8s://context/namespace/pod/container` and its folder.
    public var displayAddress: String {
        guard let kube else { return url.absoluteString.removingPercentEncoding ?? url.absoluteString }
        if isKubernetesConfig {
            return "k8s://" + [kube.context, kube.namespace].filter { !$0.isEmpty }.joined(separator: "/") + " (ConfigMap, Secret):" + (path.isEmpty ? "/" : path)
        }
        let parts = [kube.context, kube.namespace, host, kube.container].filter { !$0.isEmpty }
        return "k8s://" + parts.joined(separator: "/") + ":" + (path.isEmpty ? "~" : path)
    }

    /// The same server, with no folder.
    public var server: RemoteLocation { RemoteLocation(scheme: scheme, user: user, host: host, port: port, kube: kube) }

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
/// fast and without asking again. A server that offers no SFTP, only a
/// shell, is worked with through the commands of its shell instead.
public final class SFTPConnection: @unchecked Sendable {
    /// How the files are reached once connected.
    public enum Transport: Sendable { case sftp, shell }

    public let server: RemoteLocation
    /// More options for ssh and sftp (the tests give their own key).
    public var extraOptions: [String] = []
    /// Added to the environment of ssh: `SSH_ASKPASS` and its company.
    public var environment: [String: String] = [:]
    /// Seconds a command may run.
    public var timeout: TimeInterval = 600

    let lock = NSLock()
    private var running: Process?
    private var cancelled = false
    private var knownTransport: Transport?
    private var knownCommands: Bool?

    public init(server: RemoteLocation) {
        self.server = server.server
    }

    /// SFTP or the shell; nil until the server has been asked.
    public internal(set) var transport: Transport? {
        get { lock.withLock { knownTransport } }
        set { lock.withLock { knownTransport = newValue } }
    }

    /// Whether the server runs commands (one that offers only SFTP does
    /// not); nil until it has been asked.
    public internal(set) var acceptsCommands: Bool? {
        get { lock.withLock { knownCommands } }
        set { lock.withLock { knownCommands = newValue } }
    }

    /// Where the sockets of the master connections are: short, as a socket
    /// path must be, and only for this user.
    public static let controlDirectory = URL(fileURLWithPath: "/tmp/bifora-ssh-\(getuid())", isDirectory: true)

    /// Makes `controlDirectory`, or checks the one there: another account
    /// that made it first could put its own sockets and askpass.sh in it.
    public static func prepareControlDirectory() throws {
        do {
            try MCPSocket.prepare(folder: controlDirectory.path)
        } catch MCPSocketError.unsafeFolder(let folder) {
            throw SFTPError.failed(L("La cartella %@ non è solo tua: Bifora non vi apre connessioni ssh.", folder))
        }
    }

    /// Without a safe folder, an ssh in a terminal opens a connection of its own.
    private var controlOptions: [String] {
        (try? Self.prepareControlDirectory()) == nil ? ["-o", "ControlPath=none"]
            : ["-o", "ControlPath=\(Self.controlDirectory.path)/%C"]
    }

    /// The options of an ssh started in a terminal.
    var terminalOptions: [String] {
        controlOptions + extraOptions + portOption.ssh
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

    /// The arguments of an ssh that runs `command` on the server through
    /// the master connection.
    func shellArguments(_ command: String) -> [String] {
        ["-o", "ControlMaster=no", "-T"] + controlOptions + extraOptions + portOption.ssh + ["--", server.destination, command]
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
        if !isConnected() {
            let result = try run("/usr/bin/ssh", masterArguments(), timeout: 120)
            guard result.status == 0 else { throw SFTPError.failed(Self.reason(result.errors)) }
        }
        if transport == nil { transport = try probeTransport() }
    }

    /// SFTP when the server has it, else its shell when that answers.
    /// Through the master connection a refused SFTP only closes, with no
    /// reason given: the shell is then asked to tell itself.
    private func probeTransport() throws -> Transport {
        let result = try run("/usr/bin/sftp", sftpArguments(), input: Data("pwd\n".utf8), timeout: 60)
        let shell = try run("/usr/bin/ssh", shellArguments(ShellScript.probeCommand), timeout: 60)
        let answers = shell.status == 0 && shell.output.contains(ShellScript.probeAnswer)
        acceptsCommands = answers
        if result.status == 0 { return .sftp }
        if answers { return .shell }
        throw SFTPError.failed(Self.reason(result.errors))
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
        if transport == .shell { throw SFTPError.failed(L("Il server non offre SFTP.")) }
        let input = Data((commands.joined(separator: "\n") + "\n").utf8)
        let result = try run("/usr/bin/sftp", sftpArguments(), input: input, timeout: timeout)
        guard result.status == 0 else { throw SFTPError.failed(Self.reason(result.errors)) }
        return result.output
    }

    /// Runs commands as `run` does, calling `onCommand` with the index of
    /// each one as sftp starts it: what a progress bar needs.
    public func run(_ commands: [String], onCommand: @escaping (Int) -> Void) throws {
        try connect()
        if transport == .shell { throw SFTPError.failed(L("Il server non offre SFTP.")) }
        let input = Data((commands.joined(separator: "\n") + "\n").utf8)
        var index = -1
        let result = try run("/usr/bin/sftp", sftpArguments(), input: input, timeout: timeout) { line in
            guard line.hasPrefix("sftp> ") else { return }
            index += 1
            onCommand(index)
        }
        guard result.status == 0 else { throw SFTPError.failed(Self.reason(result.errors)) }
    }

    public func list(_ path: String) throws -> [RemoteEntry] {
        if try usesShell() { return try shellList(path) }
        return SFTPListing.parse(try run([SFTPCommand.list(path)]))
    }

    /// The home folder of the user on the server.
    public func home() throws -> String {
        if try usesShell() { return try shellHome() }
        return SFTPListing.workingDirectory(try run(["pwd"])) ?? "/"
    }

    /// Connected, and through the shell.
    func usesShell() throws -> Bool {
        try connect()
        return transport == .shell
    }

    /// Stops the command running.
    public func cancel() {
        lock.withLock {
            cancelled = true
            if let running, running.isRunning { running.terminate() }
        }
    }

    /// The useful line of what ssh or sftp wrote on failing.
    public static func reason(_ errors: String) -> String {
        let lines = errors.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Warning: Permanently added") && !$0.hasPrefix("sftp>") }
        return lines.last ?? ""
    }

    struct Result {
        let status: Int32
        let output: String
        let errors: String
    }

    /// Runs `tool`. What it is given comes from `input`, or is written by
    /// `feed` (on a thread of its own, which closes the handle after);
    /// what it writes goes to `onLine` a line at a time, to `onData` as it
    /// comes (and is not kept), or into the result.
    func run(
        _ tool: String, _ arguments: [String], input: Data? = nil, feed writer: ((FileHandle) -> Void)? = nil,
        timeout: TimeInterval, onLine: ((String) -> Void)? = nil, onData: ((Data) -> Void)? = nil
    ) throws -> Result {
        try Self.prepareControlDirectory()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        // English months in the listings.
        environment["LC_ALL"] = "C"
        for (key, value) in self.environment { environment[key] = value }
        process.environment = environment
        let feed = input != nil || writer != nil ? Pipe() : nil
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
        if let feed {
            DispatchQueue.global(qos: .userInitiated).async {
                if let input { try? feed.fileHandleForWriting.write(contentsOf: input) }
                writer?(feed.fileHandleForWriting)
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
            if let onData {
                while true {
                    let chunk = output.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    onData(chunk)
                }
            } else if let onLine {
                // Line by line as sftp writes them: each command it starts
                // is echoed first.
                var pending = Data()
                while true {
                    let chunk = output.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    outputData.append(chunk)
                    pending.append(chunk)
                    while let newline = pending.firstIndex(of: 10) {
                        onLine(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
                        pending = Data(pending[(newline + 1)...])
                    }
                }
            } else {
                outputData = output.fileHandleForReading.readDataToEndOfFile()
            }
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
        if try usesShell() { return try shellRemove(items, onItem: onItem) }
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
        if try usesShell() { return try shellDownload(paths, to: directory, onItem: onItem) }
        for path in paths {
            let name = (path as NSString).lastPathComponent
            onItem(name)
            try run([SFTPCommand.download(path, to: directory.appendingPathComponent(name).path)])
        }
    }

    /// Copies local files and folders into a folder of the server.
    public func upload(_ urls: [URL], to directory: String, onItem: (String) -> Void = { _ in }) throws {
        if try usesShell() {
            for url in urls {
                onItem(url.lastPathComponent)
                try perform(SFTPTransfer.uploadSteps([url], into: directory)) { _, _ in }
            }
            return
        }
        for url in urls {
            onItem(url.lastPathComponent)
            let target = directory.hasSuffix("/") ? directory + url.lastPathComponent : directory + "/" + url.lastPathComponent
            try run([SFTPCommand.upload(url.path, to: target)])
        }
    }
}


/// A file or folder somewhere under a folder of a server.
public struct RemoteTreeEntry: Equatable, Sendable {
    /// Absolute on the server.
    public let path: String
    /// From the folder the tree was read from.
    public let relative: String
    public let isDirectory: Bool
    public let size: Int64
    public let modified: Date?

    public init(path: String, relative: String, isDirectory: Bool, size: Int64, modified: Date?) {
        self.path = path
        self.relative = relative
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
    }
}

extension SFTPConnection {
    /// Everything under the folder `root`, read a level at a time: one run
    /// of sftp lists every folder of a level. Folders that cannot be read
    /// are left out.
    public func tree(_ root: String) throws -> [RemoteTreeEntry] {
        if try usesShell() { return try shellTree(root) }
        var entries: [RemoteTreeEntry] = []
        var level = [(path: root, relative: "")]
        while !level.isEmpty {
            let output = try run(level.map { "-" + SFTPCommand.list($0.path.hasSuffix("/") ? $0.path : $0.path + "/") })
            // Each listing comes after the echo of its command.
            var sections: [[Substring]] = []
            for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
                if line.hasPrefix("sftp> ") {
                    sections.append([])
                } else if !sections.isEmpty {
                    sections[sections.count - 1].append(line)
                }
            }
            var next: [(path: String, relative: String)] = []
            for (folder, lines) in zip(level, sections) {
                for entry in SFTPListing.parse(lines.joined(separator: "\n")) {
                    let path = folder.path.hasSuffix("/") ? folder.path + entry.name : folder.path + "/" + entry.name
                    let relative = folder.relative.isEmpty ? entry.name : folder.relative + "/" + entry.name
                    entries.append(RemoteTreeEntry(
                        path: path, relative: relative, isDirectory: entry.isDirectory, size: entry.size, modified: entry.modified))
                    if entry.isDirectory { next.append((path, relative)) }
                }
            }
            level = next
        }
        return entries
    }
}

/// What there is at a path: enough to tell a file from a folder and to
/// describe both sides of a conflict.
public struct FileFacts: Equatable, Sendable {
    public let isDirectory: Bool
    public let size: Int64
    public let modified: Date?

    public init(isDirectory: Bool, size: Int64 = 0, modified: Date? = nil) {
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
    }

    /// What is at a local path; nil when nothing is.
    public static func local(_ path: String) -> FileFacts? {
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]) else { return nil }
        return FileFacts(isDirectory: values.isDirectory == true, size: Int64(values.fileSize ?? 0), modified: values.contentModificationDate)
    }
}

/// One step of a copy between this Mac and a server: a folder to make or
/// a file to copy, with its size for the progress.
public struct TransferStep: Equatable, Sendable {
    public enum Kind: Sendable { case makeLocalFolder, makeRemoteFolder, download, upload }

    public let kind: Kind
    /// Where it comes from: remote for a download, local for an upload;
    /// for a folder, the folder it mirrors (empty when there is none).
    public let source: String
    /// Where it goes: local path for a download, remote for an upload.
    public let target: String
    public let size: Int64
    public let modified: Date?

    public init(kind: Kind, source: String = "", target: String, size: Int64 = 0, modified: Date? = nil) {
        self.kind = kind
        self.source = source
        self.target = target
        self.size = size
        self.modified = modified
    }

    public var name: String { (target as NSString).lastPathComponent }
    public var copiesFile: Bool { kind == .download || kind == .upload }
    public var facts: FileFacts { FileFacts(isDirectory: !copiesFile, size: size, modified: modified) }
}

/// Copies planned file by file, so that each conflict can be decided and
/// the progress shown.
public enum SFTPTransfer {
    static func join(_ folder: String, _ name: String) -> String {
        folder.hasSuffix("/") ? folder + name : folder + "/" + name
    }

    /// Files and folders of a server (`trees` holds what is under each
    /// folder, by its path) into a local folder.
    public static func downloadSteps(_ items: [RemoteTreeEntry], trees: [String: [RemoteTreeEntry]], into folder: URL) -> [TransferStep] {
        var steps: [TransferStep] = []
        for item in items {
            let target = join(folder.path, (item.path as NSString).lastPathComponent)
            guard item.isDirectory else {
                steps.append(TransferStep(kind: .download, source: item.path, target: target, size: item.size, modified: item.modified))
                continue
            }
            steps.append(TransferStep(kind: .makeLocalFolder, source: item.path, target: target))
            for entry in trees[item.path] ?? [] {
                let place = join(target, entry.relative)
                steps.append(entry.isDirectory
                    ? TransferStep(kind: .makeLocalFolder, source: entry.path, target: place)
                    : TransferStep(kind: .download, source: entry.path, target: place, size: entry.size, modified: entry.modified))
            }
        }
        return steps
    }

    /// Local files and folders into a folder of a server.
    public static func uploadSteps(_ urls: [URL], into folder: String) -> [TransferStep] {
        var steps: [TransferStep] = []
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        for url in urls {
            let target = join(folder, url.lastPathComponent)
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            guard isDirectory.boolValue else {
                let values = try? url.resourceValues(forKeys: Set(keys))
                steps.append(TransferStep(kind: .upload, source: url.path, target: target,
                                          size: Int64(values?.fileSize ?? 0), modified: values?.contentModificationDate))
                continue
            }
            steps.append(TransferStep(kind: .makeRemoteFolder, source: url.path, target: target))
            guard let walker = fm.enumerator(at: LinkedFolder.real(url), includingPropertiesForKeys: keys, options: []) else { continue }
            let base = url.standardizedFileURL.resolvingSymlinksInPath().path
            for case let file as URL in walker {
                let path = file.standardizedFileURL.resolvingSymlinksInPath().path
                let relative = path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : file.lastPathComponent
                let values = try? file.resourceValues(forKeys: Set(keys))
                if values?.isDirectory == true {
                    steps.append(TransferStep(kind: .makeRemoteFolder, source: file.path, target: join(target, relative)))
                } else if values?.isRegularFile == true {
                    steps.append(TransferStep(kind: .upload, source: file.path, target: join(target, relative),
                                              size: Int64(values?.fileSize ?? 0), modified: values?.contentModificationDate))
                }
            }
        }
        return steps
    }

    /// From one server to another through a local folder: what the
    /// download into `staging` puts there is then uploaded into `folder`.
    public static func uploadSteps(mirroring downloads: [TransferStep], from staging: URL, into folder: String) -> [TransferStep] {
        downloads.map { step in
            let relative = String(step.target.dropFirst(staging.path.count).drop { $0 == "/" })
            return TransferStep(kind: step.copiesFile ? .upload : .makeRemoteFolder, source: step.target,
                                target: join(folder, relative), size: step.size, modified: step.modified)
        }
    }

    /// The steps left once the places that are taken have been decided:
    /// `decide` says whether a file that is there already is replaced (it
    /// may throw to stop everything). A folder that exists is merged with;
    /// a file where a folder goes, or a folder where a file goes, cannot be
    /// replaced: that step (for a folder, with all it holds) is left out and
    /// its place listed in `blocked`.
    public static func resolve(
        _ steps: [TransferStep], existing: (String) -> FileFacts?, decide: (TransferStep, FileFacts) throws -> Bool
    ) rethrows -> (steps: [TransferStep], blocked: [String]) {
        var kept: [TransferStep] = []
        var blocked: [String] = []
        var blockedFolders: [String] = []
        for step in steps {
            if blockedFolders.contains(where: { step.target.hasPrefix($0 + "/") }) { continue }
            guard let found = existing(step.target) else {
                kept.append(step)
                continue
            }
            if step.copiesFile == found.isDirectory {
                blocked.append(step.target)
                if !step.copiesFile { blockedFolders.append(step.target) }
            } else if !step.copiesFile {
                kept.append(step)
            } else if try decide(step, found) {
                kept.append(step)
            }
        }
        return (kept, blocked)
    }

    /// The sftp commands of the steps that run on the server: copies keep
    /// their dates; a folder that exists already is not an error.
    public static func command(for step: TransferStep) -> String? {
        switch step.kind {
        case .download: return "get -p " + SFTPCommand.escape(step.source) + " " + SFTPCommand.escape(step.target)
        case .upload: return "put -p " + SFTPCommand.escape(step.source) + " " + SFTPCommand.escape(step.target)
        case .makeRemoteFolder: return "-" + SFTPCommand.makeDirectory(step.target)
        case .makeLocalFolder: return nil
        }
    }

    /// What deletes on the server the sources of the copied steps, once
    /// copied: their files, then their folders deepest first, which are left
    /// there when something skipped is still in them.
    public static func removalCommands(for steps: [TransferStep]) -> [String] {
        let files = steps.filter(\.copiesFile).map { SFTPCommand.remove($0.source) }
        let folders = steps.filter { !$0.copiesFile && !$0.source.isEmpty }.map(\.source)
            .sorted { $0.split(separator: "/").count > $1.split(separator: "/").count }
            .map { "-" + SFTPCommand.removeDirectory($0) }
        return files + folders
    }
}

extension SFTPConnection {
    /// Runs the steps that copy (folders on this Mac are made first),
    /// telling which one has started and how far the bytes have got.
    public func perform(_ steps: [TransferStep], onProgress: @escaping (TransferStep, Double) -> Void) throws {
        if try usesShell() { return try shellPerform(steps, onProgress: onProgress) }
        for step in steps where step.kind == .makeLocalFolder {
            try FileManager.default.createDirectory(atPath: step.target, withIntermediateDirectories: true)
        }
        let running = steps.filter { SFTPTransfer.command(for: $0) != nil }
        guard !running.isEmpty else { return }
        let total = Double(max(1, running.reduce(Int64(0)) { $0 + max($1.size, 1) }))
        var before: [Int64] = []
        var sum: Int64 = 0
        for step in running {
            before.append(sum)
            sum += max(step.size, 1)
        }
        try run(running.compactMap(SFTPTransfer.command(for:))) { index in
            guard running.indices.contains(index) else { return }
            onProgress(running[index], Double(before[index]) / total)
        }
    }
}
