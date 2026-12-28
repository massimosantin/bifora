import Foundation

/// Where a container of a pod is: the context of `~/.kube/config` (empty
/// for the current one), the namespace and the container (empty for the
/// pod's default one).
public struct KubeTarget: Hashable, Sendable {
    public var context: String
    public var namespace: String
    public var container: String

    public init(context: String, namespace: String, container: String = "") {
        self.context = context
        self.namespace = namespace
        self.container = container
    }
}

/// A pod as `kubectl get pods` lists it.
public struct KubePod: Equatable, Sendable {
    public let namespace: String
    public let name: String
    /// Running, Pending, Succeeded, Failed…
    public let phase: String
    public let containers: [String]

    public init(namespace: String, name: String, phase: String, containers: [String]) {
        self.namespace = namespace
        self.name = name
        self.phase = phase
        self.containers = containers
    }

    public var isRunning: Bool { phase == "Running" }

    /// Where a panel shows one of its containers.
    public func location(context: String, container: String = "") -> RemoteLocation {
        RemoteLocation(scheme: RemoteLocation.kubernetesScheme, host: name,
                       kube: KubeTarget(context: context, namespace: namespace, container: container))
    }
}

/// The variables of the user's login shell that an app opened from Finder
/// does not get: the PATH (where kubectl and the plugins of the clouds
/// are) and KUBECONFIG. Read once.
public enum LoginShell {
    public static let variables: [String: String] = read(["PATH", "KUBECONFIG"])

    static func read(_ names: [String]) -> [String: String] {
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        let script = names.map { "printf '\\n__BIFORA_%s=%s\\n' '\($0)' \"$\($0)\"" }.joined(separator: "; ")
        process.arguments = ["-l", "-i", "-c", script]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        let deadline = Date().addingTimeInterval(8)
        while process.isRunning && Date() < deadline { usleep(50_000) }
        if process.isRunning { process.terminate() }
        var found: [String: String] = [:]
        for line in String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n") {
            guard line.hasPrefix("__BIFORA_"), let equals = line.firstIndex(of: "=") else { continue }
            let name = String(line[line.index(line.startIndex, offsetBy: 9)..<equals])
            let value = String(line[line.index(after: equals)...])
            if names.contains(name), !value.isEmpty { found[name] = value }
        }
        return found
    }
}

/// The `kubectl` of this Mac and the environment it runs in.
public enum KubeTool {
    /// The first `kubectl` in the PATH of the login shell or in the usual
    /// folders (Homebrew, Docker Desktop, Rancher Desktop, OrbStack).
    public static func find(
        path: String? = ProcessInfo.processInfo.environment["PATH"],
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> URL? {
        for folder in DockerTool.candidateFolders(path: path, home: home) {
            let candidate = (folder as NSString).appendingPathComponent("kubectl")
            if isExecutable(candidate) { return URL(fileURLWithPath: candidate) }
        }
        return nil
    }

    public static let executable: URL? = find(path: environment["PATH"])

    /// This environment, with the PATH and KUBECONFIG of the login shell
    /// where this one has none.
    public static let environment: [String: String] = {
        var environment = ProcessInfo.processInfo.environment
        let login = LoginShell.variables
        let folders = DockerTool.candidateFolders(path: login["PATH"] ?? environment["PATH"],
                                                  home: FileManager.default.homeDirectoryForCurrentUser)
        environment["PATH"] = folders.joined(separator: ":")
        if environment["KUBECONFIG"]?.isEmpty ?? true, let config = login["KUBECONFIG"] { environment["KUBECONFIG"] = config }
        return environment
    }()
}

/// What `kubectl` prints, read back.
public enum KubeListing {
    /// The columns asked of `get pods`: namespace, name, phase, containers.
    public static let podColumns =
        "custom-columns=NS:.metadata.namespace,NAME:.metadata.name,PHASE:.status.phase,CONTAINERS:.spec.containers[*].name"

    /// The rows of `get pods --no-headers -o <podColumns>`, by namespace and name.
    public static func pods(_ output: String) -> [KubePod] {
        output.split(separator: "\n").compactMap { line -> KubePod? in
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard fields.count >= 3 else { return nil }
            let containers = fields.count > 3 ? fields[3].split(separator: ",").map(String.init).filter { $0 != "<none>" } : []
            return KubePod(namespace: fields[0], name: fields[1], phase: fields[2], containers: containers)
        }.sorted { ($0.namespace, $0.name) < ($1.namespace, $1.name) }
    }

    /// One name a line, as `config get-contexts -o name` writes them.
    public static func names(_ output: String) -> [String] {
        output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Whether `context` is one of `patterns` (`*prod*;live-*`, case aside):
    /// those where writing asks first.
    public static func matches(_ context: String, patterns: String) -> Bool {
        patterns.split(whereSeparator: { $0 == ";" || $0 == "," }).contains { raw in
            let pattern = raw.trimmingCharacters(in: .whitespaces).lowercased()
            return !pattern.isEmpty && fnmatch(pattern, context.lowercased(), 0) == 0
        }
    }
}

/// The files of a container of a pod, through `kubectl exec`: listings
/// with `ls`, copies with `cat` (no `tar` needed in the container), and
/// `mkdir`, `mv`, `rm` for the rest. The credentials are those kubectl
/// has, from `~/.kube/config`.
public final class KubernetesConnection: RemoteFileSystem, @unchecked Sendable {
    public let server: RemoteLocation
    public let tool: URL?
    /// Seconds a command may run.
    public var timeout: TimeInterval = 600
    /// Added to kubectl's environment (the tests give their own config).
    public var environment: [String: String] = [:]

    private let lock = NSLock()
    private var running: Process?
    private var cancelled = false

    public init(pod: RemoteLocation, tool: URL? = KubeTool.executable) {
        server = pod.server
        self.tool = tool
    }

    private var target: KubeTarget { server.kube ?? KubeTarget(context: "", namespace: "") }
    private var pod: String { server.host }

    /// The context and namespace, as kubectl takes them.
    var scope: [String] {
        (target.context.isEmpty ? [] : ["--context", target.context]) + (target.namespace.isEmpty ? [] : ["-n", target.namespace])
    }

    /// `kubectl exec` of `command` in the container.
    func execArguments(_ command: [String], input: Bool = false, terminal: Bool = false) -> [String] {
        scope + ["exec"] + (input ? ["-i"] : []) + (terminal ? ["-t"] : []) + [pod]
            + (target.container.isEmpty ? [] : ["-c", target.container]) + ["--"] + command
    }

    private var processEnvironment: [String: String] {
        var environment = KubeTool.environment
        for (key, value) in self.environment { environment[key] = value }
        return environment
    }

    /// Runs kubectl; fails with what it wrote when it fails, unless
    /// `accepting` takes the status. What it writes goes to `onData` when
    /// given, else comes back; it reads `input` when given.
    @discardableResult
    func run(_ arguments: [String], input: FileHandle? = nil, accepting: (Int32) -> Bool = { $0 == 0 },
             timeout: TimeInterval? = nil, onData: ((Data) -> Void)? = nil) throws -> String {
        guard let tool else { throw SFTPError.failed(L("Non trovo kubectl su questo Mac.")) }
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.environment = processEnvironment
        process.standardInput = input ?? FileHandle.nullDevice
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
        var outputData = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            if let onData { onData(chunk) } else { outputData.append(chunk) }
        }
        reader.wait()
        process.waitUntilExit()
        lock.withLock { running = nil }
        if lock.withLock({ cancelled }) { throw SFTPError.cancelled }
        guard accepting(process.terminationStatus) else {
            throw SFTPError.failed(SFTPConnection.reason(String(decoding: errorData, as: UTF8.self)))
        }
        return String(decoding: outputData, as: UTF8.self)
    }

    /// A command in the container, in English and in UTC (its dates are
    /// read back as such).
    @discardableResult
    func exec(_ command: [String], accepting: (Int32) -> Bool = { $0 == 0 }) throws -> String {
        try run(execArguments(["env", "LC_ALL=C", "TZ=UTC0"] + command), accepting: accepting)
    }

    // MARK: - The cluster

    /// The contexts of `~/.kube/config`, and the current one.
    public static func contexts(tool: URL? = KubeTool.executable, environment: [String: String] = [:]) throws -> (all: [String], current: String?) {
        let connection = KubernetesConnection(pod: RemoteLocation(scheme: RemoteLocation.kubernetesScheme, host: "-"), tool: tool)
        connection.environment = environment
        let all = KubeListing.names(try connection.run(["config", "get-contexts", "-o", "name"], timeout: 15))
        let current = (try? connection.run(["config", "current-context"], timeout: 15))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (all, current?.isEmpty == false ? current : nil)
    }

    /// The pods of every namespace of `context` (empty: the current one).
    public static func pods(context: String, tool: URL? = KubeTool.executable, environment: [String: String] = [:]) throws -> [KubePod] {
        let connection = KubernetesConnection(pod: RemoteLocation(scheme: RemoteLocation.kubernetesScheme, host: "-"), tool: tool)
        connection.environment = environment
        let scope = context.isEmpty ? [] : ["--context", context]
        return KubeListing.pods(try connection.run(
            scope + ["get", "pods", "--all-namespaces", "--no-headers", "-o", KubeListing.podColumns, "--request-timeout=15s"], timeout: 20))
    }

    // MARK: - RemoteFileSystem

    public func connect() throws {
        let phase = try run(scope + ["get", "pod", pod, "-o", "jsonpath={.status.phase}", "--request-timeout=20s"], timeout: 30)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase == "Running" else {
            throw SFTPError.failed(L("Il pod «%@» non è in esecuzione (%@).", pod, phase.isEmpty ? "?" : phase))
        }
    }

    public func list(_ path: String) throws -> [RemoteEntry] {
        DockerListing.parse(try exec(["ls", "-lan", "--", path]), calendar: ShellScript.calendar)
    }

    public func home() throws -> String {
        let folder = (try? run(execArguments(["pwd"])))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return folder.hasPrefix("/") ? folder : "/"
    }

    public func tree(_ root: String) throws -> [RemoteTreeEntry] {
        // Folders that cannot be read make ls end with 1: the rest is there.
        DockerListing.tree(try exec(["ls", "-lanR", "--", root], accepting: { $0 <= 1 }), root: root, calendar: ShellScript.calendar)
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
                try downloadFile(step.source, to: step.target, modified: step.modified)
            } else {
                try uploadFile(step.source, to: step.target)
            }
            done += max(step.size, 1)
        }
    }

    /// One file of the container here, with its date and, when it can be
    /// run there, the executable bit.
    func downloadFile(_ remote: String, to local: String, modified: Date?) throws {
        let fm = FileManager.default
        guard fm.createFile(atPath: local, contents: nil), let handle = FileHandle(forWritingAtPath: local) else {
            throw SFTPError.failed(L("Impossibile scrivere «%@».", local))
        }
        var reader = ShellScript.DownloadReader()
        var writeError: Error?
        let script = #"printf '\001BIFORA-DATA\001'; if [ -x "$1" ]; then printf x; else printf -; fi; exec cat -- "$1""#
        do {
            try run(execArguments(["sh", "-c", script, "sh", remote])) { chunk in
                let bytes = reader.take(chunk)
                guard !bytes.isEmpty, writeError == nil else { return }
                do { try handle.write(contentsOf: bytes) } catch { writeError = error }
            }
        } catch {
            try? handle.close()
            try? fm.removeItem(atPath: local)
            throw error
        }
        try? handle.close()
        if let writeError {
            try? fm.removeItem(atPath: local)
            throw writeError
        }
        var attributes: [FileAttributeKey: Any] = [.posixPermissions: reader.executable ? 0o755 : 0o644]
        if let modified { attributes[.modificationDate] = modified }
        try? fm.setAttributes(attributes, ofItemAtPath: local)
    }

    /// One local file into the container, with its permissions and date.
    func uploadFile(_ local: String, to remote: String) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: local)
        let permissions = String(((attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o644) & 0o7777, radix: 8)
        let stamp = (attributes[.modificationDate] as? Date).map(ShellScript.touchStamp) ?? ""
        guard let file = FileHandle(forReadingAtPath: local) else { throw SFTPError.failed(L("Impossibile leggere «%@».", local)) }
        defer { try? file.close() }
        let script = #"cat > "$1" || exit 1; chmod "$2" "$1" 2>/dev/null; [ -n "$3" ] && TZ=UTC0 touch -t "$3" "$1" 2>/dev/null; exit 0"#
        try run(execArguments(["sh", "-c", script, "sh", remote, permissions, stamp], input: true), input: file)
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
            var taken = false
            // mv would put it inside a folder of that name.
            let script = #"if [ -e "$2" ] || [ -h "$2" ]; then exit 3; fi; exec mv -- "$1" "$2""#
            try run(execArguments(["sh", "-c", script, "sh", move.from, move.to]), accepting: { status in
                taken = status == 3
                return status == 0 || taken
            })
            if taken { throw SFTPError.failed(L("«%@» esiste già.", (move.to as NSString).lastPathComponent)) }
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
            let name = (path as NSString).lastPathComponent
            onItem(name)
            guard let entry = DockerListing.parse(try exec(["ls", "-lndL", "--", path]), calendar: ShellScript.calendar).first else {
                throw SFTPError.failed(L("«%@» non c'è più.", name))
            }
            let item = RemoteTreeEntry(path: path, relative: name, isDirectory: entry.isDirectory, size: entry.size, modified: entry.modified)
            let trees = entry.isDirectory ? [path: try tree(path)] : [:]
            try perform(SFTPTransfer.downloadSteps([item], trees: trees, into: directory)) { _, _ in }
        }
    }

    public func cancel() {
        lock.withLock {
            cancelled = true
            if let running, running.isRunning { running.terminate() }
        }
    }

    public func sibling() -> RemoteFileSystem {
        let connection = KubernetesConnection(pod: server, tool: tool)
        connection.timeout = timeout
        connection.environment = environment
        return connection
    }

    public var acceptsCommands: Bool? { tool != nil }

    public func scriptLaunch() -> RemoteLaunch? {
        guard let tool else { return nil }
        return RemoteLaunch(executable: tool, arguments: execArguments(["sh", "-s"], input: true), environment: processEnvironment)
    }

    /// `kubectl exec -it` in the folder, with bash when the container has it.
    public func terminalLaunch(folder: String, command: String) -> RemoteLaunch {
        let shell = "if command -v bash >/dev/null 2>&1; then exec bash; else exec sh; fi"
        var script = folder.isEmpty ? "" : "cd " + ShellScript.quote(folder) + " 2>/dev/null; "
        if !command.isEmpty { script += command + "; " }
        script += shell
        return RemoteLaunch(executable: tool ?? URL(fileURLWithPath: "/opt/homebrew/bin/kubectl"),
                            arguments: execArguments(["sh", "-c", script], input: true, terminal: true), environment: processEnvironment)
    }
}
