import Foundation

/// A container running under Docker or Podman, as `ps` lists it.
public struct DockerContainer: Equatable, Sendable {
    public let name: String
    public let image: String
    public let status: String

    public init(name: String, image: String, status: String) {
        self.name = name
        self.image = image
        self.status = status
    }

    /// Where a panel shows it: its working folder, found once connected.
    public var location: RemoteLocation { RemoteLocation(scheme: RemoteLocation.dockerScheme, host: name) }
}

/// The command that talks to the containers: `docker`, else `podman`.
public enum DockerTool {
    /// Where they are put by Docker Desktop, OrbStack, Rancher Desktop,
    /// Podman and Homebrew: an app opened from the Finder has a short PATH.
    static func candidateFolders(path: String?, home: URL) -> [String] {
        let fromPath = (path ?? "").split(separator: ":").map(String.init)
        let known = ["/usr/local/bin", "/opt/homebrew/bin", "/opt/podman/bin",
                     home.appendingPathComponent(".orbstack/bin").path, home.appendingPathComponent(".docker/bin").path,
                     home.appendingPathComponent(".rd/bin").path, "/Applications/Docker.app/Contents/Resources/bin"]
        var seen = Set<String>()
        return (fromPath + known).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The first `docker` that runs (a link left by an app since removed
    /// does not), else the first `podman`.
    public static func find(
        path: String? = ProcessInfo.processInfo.environment["PATH"],
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> URL? {
        let folders = candidateFolders(path: path, home: home)
        for name in ["docker", "podman"] {
            for folder in folders {
                let candidate = (folder as NSString).appendingPathComponent(name)
                if isExecutable(candidate) { return URL(fileURLWithPath: candidate) }
            }
        }
        return nil
    }

    public static let executable: URL? = find()
}

/// What `ls` and `ps` print inside and about containers, read back.
public enum DockerListing {
    private static let device = try! NSRegularExpression(pattern: #"^([cb]\S*\s+\S+\s+\S+\s+\S+\s+)\d+,\s*\d+"#)

    /// The rows of `ls -lan`, of GNU or of BusyBox: as those of sftp, once
    /// links lose their target and devices their numbers.
    public static func parse(_ output: String, now: Date = Date(), calendar: Calendar = .current) -> [RemoteEntry] {
        SFTPListing.parse(output.split(separator: "\n", omittingEmptySubsequences: false).map(clean).joined(separator: "\n"),
                          now: now, calendar: calendar)
    }

    static func clean(_ line: Substring) -> String {
        var text = String(line)
        if text.hasPrefix("l"), let arrow = text.range(of: " -> ") {
            text = String(text[..<arrow.lowerBound])
        } else if text.hasPrefix("c") || text.hasPrefix("b") {
            text = device.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$10")
        }
        return text
    }

    /// Everything under `root` from `ls -lanR`: a line `folder:` starts
    /// the rows of each folder.
    public static func tree(_ output: String, root: String, now: Date = Date(), calendar: Calendar = .current) -> [RemoteTreeEntry] {
        let base = root.count > 1 && root.hasSuffix("/") ? String(root.dropLast()) : root
        var entries: [RemoteTreeEntry] = []
        var folder = base
        var rows: [Substring] = []
        func flush() {
            let prefix = base == "/" ? "/" : base + "/"
            for entry in parse(rows.joined(separator: "\n"), now: now, calendar: calendar) {
                let path = SFTPTransfer.join(folder, entry.name)
                guard path.hasPrefix(prefix) else { continue }
                entries.append(RemoteTreeEntry(path: path, relative: String(path.dropFirst(prefix.count)),
                                               isDirectory: entry.isDirectory, size: entry.size, modified: entry.modified))
            }
            rows = []
        }
        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasSuffix(":"), parse(String(line)).isEmpty, line.hasPrefix("/") {
                flush()
                folder = String(line.dropLast())
                if folder.count > 1, folder.hasSuffix("/") { folder.removeLast() }
            } else {
                rows.append(line)
            }
        }
        flush()
        return entries
    }

    /// `ps --format '{{.Names}}\t{{.Image}}\t{{.Status}}'`, by name.
    public static func containers(_ output: String) -> [DockerContainer] {
        output.split(separator: "\n").compactMap { line -> DockerContainer? in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard let name = fields.first, !name.isEmpty else { return nil }
            // Podman may list several names, with commas.
            let first = name.split(separator: ",").first.map(String.init) ?? name
            return DockerContainer(name: first, image: fields.count > 1 ? fields[1] : "", status: fields.count > 2 ? fields[2] : "")
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The time zone of this Mac as `TZ` says it to a container that has
    /// no zone files: `LOC-1` is an hour east of Greenwich.
    public static func posixTimeZone(_ zone: TimeZone = .current, at date: Date = Date()) -> String {
        let offset = zone.secondsFromGMT(for: date)
        let hours = abs(offset) / 3600, minutes = abs(offset) % 3600 / 60
        return "LOC" + (offset > 0 ? "-" : "+") + String(hours) + (minutes > 0 ? String(format: ":%02d", minutes) : "")
    }
}

/// The files of a container, through `docker exec` and `docker cp` (or
/// those of `podman`): the container needs `ls`, `mkdir`, `mv` and `rm`,
/// which all but the smallest images have.
public final class DockerConnection: RemoteFileSystem, @unchecked Sendable {
    public let server: RemoteLocation
    public let tool: URL?
    /// Seconds a command may run.
    public var timeout: TimeInterval = 600

    private let lock = NSLock()
    private var running: Process?
    private var cancelled = false

    public init(container: RemoteLocation, tool: URL? = DockerTool.executable) {
        server = container.server
        self.tool = tool
    }

    private var name: String { server.host }

    /// Runs the tool; fails with what it wrote when it fails, unless
    /// `accepting` takes the status.
    @discardableResult
    func run(_ arguments: [String], accepting: (Int32) -> Bool = { $0 == 0 }, timeout: TimeInterval? = nil) throws -> String {
        guard let tool else { throw SFTPError.failed(L("Non trovo docker né podman su questo Mac.")) }
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = DockerTool.candidateFolders(path: environment["PATH"], home: FileManager.default.homeDirectoryForCurrentUser)
            .joined(separator: ":")
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try lock.withLock {
            if cancelled { throw SFTPError.cancelled }
            try process.run()
            running = process
        }
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + (timeout ?? self.timeout), execute: watchdog)
        defer { watchdog.cancel() }
        var errorData = Data()
        let reader = DispatchGroup()
        reader.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errorData = errors.fileHandleForReading.readDataToEndOfFile()
            reader.leave()
        }
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        reader.wait()
        process.waitUntilExit()
        lock.withLock { running = nil }
        if lock.withLock({ cancelled }) { throw SFTPError.cancelled }
        guard accepting(process.terminationStatus) else {
            throw SFTPError.failed(SFTPConnection.reason(String(decoding: errorData, as: UTF8.self)))
        }
        return String(decoding: outputData, as: UTF8.self)
    }

    /// A command inside the container, in English and in the time of this Mac.
    @discardableResult
    func exec(_ command: [String], accepting: (Int32) -> Bool = { $0 == 0 }) throws -> String {
        try run(["exec", "-e", "LC_ALL=C", "-e", "TZ=" + DockerListing.posixTimeZone(), name] + command, accepting: accepting)
    }

    /// The running containers.
    public static func containers(tool: URL? = DockerTool.executable) throws -> [DockerContainer] {
        let connection = DockerConnection(container: RemoteLocation(scheme: RemoteLocation.dockerScheme, host: "-"), tool: tool)
        return DockerListing.containers(try connection.run(["ps", "--format", "{{.Names}}\t{{.Image}}\t{{.Status}}"], timeout: 15))
    }

    public func connect() throws {
        let state = try run(["inspect", "--format", "{{.State.Running}}", name], timeout: 30)
        guard state.trimmingCharacters(in: .whitespacesAndNewlines) == "true" else {
            throw SFTPError.failed(L("Il contenitore «%@» non è in esecuzione.", name))
        }
    }

    public func list(_ path: String) throws -> [RemoteEntry] {
        DockerListing.parse(try exec(["ls", "-lan", "--", path]))
    }

    public func home() throws -> String {
        let folder = (try? exec(["pwd"]))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return folder.hasPrefix("/") ? folder : "/"
    }

    public func tree(_ root: String) throws -> [RemoteTreeEntry] {
        // Folders that cannot be read make ls end with 1: the rest is there.
        DockerListing.tree(try exec(["ls", "-lanR", "--", root], accepting: { $0 <= 1 }), root: root)
    }

    public func perform(_ steps: [TransferStep], onProgress: @escaping (TransferStep, Double) -> Void) throws {
        for step in steps where step.kind == .makeLocalFolder {
            try FileManager.default.createDirectory(atPath: step.target, withIntermediateDirectories: true)
        }
        let folders = steps.filter { $0.kind == .makeRemoteFolder }.map(\.target)
        for chunk in stride(from: 0, to: folders.count, by: 200) {
            try exec(["mkdir", "-p", "--"] + folders[chunk..<min(chunk + 200, folders.count)])
        }
        let copies = steps.filter(\.copiesFile)
        let total = Double(max(1, copies.reduce(Int64(0)) { $0 + max($1.size, 1) }))
        var done: Int64 = 0
        for step in copies {
            onProgress(step, Double(done) / total)
            if step.kind == .download {
                try run(["cp", name + ":" + step.source, step.target])
            } else {
                try run(["cp", step.source, name + ":" + step.target])
            }
            done += max(step.size, 1)
        }
    }

    public func removeSources(of steps: [TransferStep]) throws {
        let files = steps.filter(\.copiesFile).map(\.source)
        for chunk in stride(from: 0, to: files.count, by: 200) {
            try exec(["rm", "-f", "--"] + files[chunk..<min(chunk + 200, files.count)])
        }
        // Deepest first; one that still holds something skipped stays.
        let folders = steps.filter { !$0.copiesFile && !$0.source.isEmpty }.map(\.source)
            .sorted { $0.split(separator: "/").count > $1.split(separator: "/").count }
        if !folders.isEmpty { _ = try exec(["rmdir", "--"] + folders, accepting: { _ in true }) }
    }

    public func makeDirectory(_ path: String) throws {
        try refuseTaken([path])
        try exec(["mkdir", "--", path])
    }

    public func rename(_ moves: [(from: String, to: String)]) throws {
        for move in moves {
            // mv would put it inside a folder of that name.
            if (try? exec(["ls", "-d", "--", move.to])) != nil {
                throw SFTPError.failed(L("«%@» esiste già.", (move.to as NSString).lastPathComponent))
            }
            try exec(["mv", "--", move.from, move.to])
        }
    }

    public func remove(_ items: [(path: String, isDirectory: Bool)], onItem: (String) -> Void = { _ in }) throws {
        for item in items {
            onItem((item.path as NSString).lastPathComponent)
            try exec(["rm", "-rf", "--", item.path])
        }
    }

    public func download(_ paths: [String], to directory: URL, onItem: (String) -> Void = { _ in }) throws {
        for path in paths {
            let local = directory.appendingPathComponent((path as NSString).lastPathComponent)
            onItem(local.lastPathComponent)
            try run(["cp", name + ":" + path, local.path])
        }
    }

    public func cancel() {
        lock.withLock {
            cancelled = true
            if let running, running.isRunning { running.terminate() }
        }
    }

    public var acceptsCommands: Bool? { tool != nil }

    public func scriptLaunch() -> RemoteLaunch? {
        guard let tool else { return nil }
        let path = DockerTool.candidateFolders(path: ProcessInfo.processInfo.environment["PATH"],
                                               home: FileManager.default.homeDirectoryForCurrentUser).joined(separator: ":")
        return RemoteLaunch(executable: tool, arguments: ["exec", "-i", name, "sh", "-s"], environment: ["PATH": path])
    }

    /// `exec -it` in the folder, with bash when the container has it.
    public func terminalLaunch(folder: String, command: String) -> RemoteLaunch {
        let shell = "if command -v bash >/dev/null 2>&1; then exec bash; else exec sh; fi"
        let script = command.isEmpty ? shell : command + "; " + shell
        let folderOption = folder.isEmpty ? [] : ["-w", folder]
        let path = DockerTool.candidateFolders(path: ProcessInfo.processInfo.environment["PATH"],
                                               home: FileManager.default.homeDirectoryForCurrentUser).joined(separator: ":")
        return RemoteLaunch(executable: tool ?? URL(fileURLWithPath: "/usr/local/bin/docker"),
                            arguments: ["exec", "-it"] + folderOption + [name, "sh", "-c", script], environment: ["PATH": path])
    }

    public func sibling() -> RemoteFileSystem {
        let connection = DockerConnection(container: server, tool: tool)
        connection.timeout = timeout
        return connection
    }
}
