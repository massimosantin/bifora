import Foundation

/// The commands of kubectl (and helm) Bifora runs for a cluster, as
/// arguments.
public enum KubeCommands {
    static func scope(_ context: String, _ namespace: String = "") -> [String] {
        (context.isEmpty ? [] : ["--context", context]) + (namespace.isEmpty ? [] : ["-n", namespace])
    }

    /// The log of a container: the last lines, then what comes while it
    /// runs; with `previous`, the container before the last restart.
    public static func logs(_ target: KubeTarget, pod: String, previous: Bool, tail: Int = 5000) -> [String] {
        scope(target.context, target.namespace) + ["logs", pod]
            + (target.container.isEmpty ? [] : ["-c", target.container])
            + (previous ? ["--previous"] : ["-f", "--tail=\(tail)"])
    }

    /// What kubectl takes for manifests: a folder with a kustomization is
    /// `-k`, files are `-f` each.
    public static func sources(_ paths: [String], isKustomization: (String) -> Bool) -> [String] {
        if paths.count == 1, isKustomization(paths[0]) { return ["-k", paths[0]] }
        return paths.flatMap { ["-f", $0] }
    }

    /// Whether a folder holds a kustomization.
    public static func isKustomization(_ folder: String) -> Bool {
        ["kustomization.yaml", "kustomization.yml", "Kustomization"].contains {
            FileManager.default.fileExists(atPath: (folder as NSString).appendingPathComponent($0))
        }
    }

    /// Whether a folder is a Helm chart.
    public static func isChart(_ folder: String) -> Bool {
        FileManager.default.fileExists(atPath: (folder as NSString).appendingPathComponent("Chart.yaml"))
    }

    public static func diff(context: String, sources: [String]) -> [String] {
        scope(context) + ["diff"] + sources
    }

    public static func apply(context: String, sources: [String]) -> [String] {
        scope(context) + ["apply"] + sources
    }

    public static func kustomize(_ folder: String) -> [String] { ["kustomize", folder] }

    /// `helm template` of a chart, named after its folder.
    public static func helmTemplate(_ chart: String) -> [String] {
        ["template", (chart as NSString).lastPathComponent, chart]
    }

    /// A port of this Mac to one of the pod: `8080:80`, or one number for
    /// both. Nil for what is not that.
    public static func ports(_ typed: String) -> (local: Int, remote: Int)? {
        let parts = typed.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let local = Int(parts[0]), let remote = Int(parts.last!),
              (1...65535).contains(local), (1...65535).contains(remote) else { return nil }
        return (local, remote)
    }

    public static func portForward(_ target: KubeTarget, pod: String, local: Int, remote: Int) -> [String] {
        scope(target.context, target.namespace) + ["port-forward", "pod/" + pod, "\(local):\(remote)"]
    }

    /// The ConfigMaps and Secrets of a namespace, in one go.
    public static func configData(context: String, namespace: String) -> [String] {
        scope(context, namespace) + ["get", "configmaps,secrets", "-o", "json", "--request-timeout=20s"]
    }
}

/// The `helm` of this Mac, if any.
public enum HelmTool {
    public static let executable: URL? = {
        let folders = DockerTool.candidateFolders(path: KubeTool.environment["PATH"], home: FileManager.default.homeDirectoryForCurrentUser)
        return folders.lazy.map { URL(fileURLWithPath: ($0 as NSString).appendingPathComponent("helm")) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }()
}

/// A ConfigMap or a Secret: its keys and their values, decoded.
public struct KubeConfigData: Equatable, Sendable {
    public enum Kind: String, Sendable { case configMap = "ConfigMap", secret = "Secret" }

    public let kind: Kind
    public let name: String
    public let created: Date?
    public let values: [String: Data]

    /// The objects of `get configmaps,secrets -o json`, by kind and name.
    public static func parse(_ json: Data) -> [KubeConfigData] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }
        let dates = ISO8601DateFormatter()
        return items.compactMap { item -> KubeConfigData? in
            guard let kind = (item["kind"] as? String).flatMap(Kind.init(rawValue:)),
                  let metadata = item["metadata"] as? [String: Any], let name = metadata["name"] as? String else { return nil }
            var values: [String: Data] = [:]
            let data = item["data"] as? [String: String] ?? [:]
            for (key, value) in data {
                // Secrets keep their values in base64, ConfigMaps as text.
                values[key] = kind == .secret ? Data(base64Encoded: value) ?? Data() : Data(value.utf8)
            }
            for (key, value) in item["binaryData"] as? [String: String] ?? [:] {
                values[key] = Data(base64Encoded: value) ?? Data()
            }
            return KubeConfigData(kind: kind, name: name, created: (metadata["creationTimestamp"] as? String).flatMap(dates.date(from:)),
                                  values: values)
        }.sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) }
    }
}

/// The ConfigMaps and Secrets of a namespace as folders, read only:
/// `/configmaps/<name>/<key>` and `/secrets/<name>/<key>`, each key a file
/// holding its value (a Secret's decoded). Read once per listing of the top.
public final class KubeConfigDataConnection: RemoteFileSystem, @unchecked Sendable {
    public let server: RemoteLocation
    public let tool: URL?
    /// Added to kubectl's environment (the tests give their own config).
    public var environment: [String: String] = [:]

    private let lock = NSLock()
    private var objects: [KubeConfigData]?
    private var running: KubernetesConnection?

    public static let folders = ["configmaps": KubeConfigData.Kind.configMap, "secrets": KubeConfigData.Kind.secret]

    public init(location: RemoteLocation, tool: URL? = KubeTool.executable) {
        server = location.server
        self.tool = tool
    }

    private var target: KubeTarget { server.kube ?? KubeTarget(context: "", namespace: server.host) }

    /// Reads them all again.
    private func read() throws -> [KubeConfigData] {
        let connection = KubernetesConnection(pod: server, tool: tool)
        connection.environment = environment
        lock.withLock { running = connection }
        defer { lock.withLock { running = nil } }
        let json = try connection.run(KubeCommands.configData(context: target.context, namespace: target.namespace), timeout: 30)
        let parsed = KubeConfigData.parse(Data(json.utf8))
        lock.withLock { objects = parsed }
        return parsed
    }

    private func all() throws -> [KubeConfigData] {
        if let known = lock.withLock({ objects }) { return known }
        return try read()
    }

    /// The parts of a path: the kind's folder, the name, the key.
    private func parts(_ path: String) -> [String] {
        path.split(separator: "/").map(String.init)
    }

    private static let readOnly = SFTPError.failed(L("ConfigMap e Secret qui si possono solo leggere."))

    public func connect() throws {
        _ = try read()
    }

    public func list(_ path: String) throws -> [RemoteEntry] {
        let parts = parts(path)
        // The top is read again: the place to see what changed.
        let objects = parts.isEmpty ? try read() : try all()
        func folder(_ name: String, _ date: Date?) -> RemoteEntry {
            RemoteEntry(name: name, isDirectory: true, isSymlink: false, size: 0, modified: date, permissions: "r-xr-xr-x")
        }
        switch parts.count {
        case 0:
            return Self.folders.keys.sorted().map { folder($0, nil) }
        case 1:
            guard let kind = Self.folders[parts[0]] else { throw SFTPError.failed(L("«%@» non c'è più.", parts[0])) }
            return objects.filter { $0.kind == kind }.map { folder($0.name, $0.created) }
        case 2:
            guard let object = find(parts, in: objects) else { throw SFTPError.failed(L("«%@» non c'è più.", parts[1])) }
            return object.values.keys.sorted().map { key in
                RemoteEntry(name: key, isDirectory: false, isSymlink: false, size: Int64(object.values[key]?.count ?? 0),
                            modified: object.created, permissions: object.kind == .secret ? "r--------" : "r--r--r--")
            }
        default:
            throw SFTPError.failed(L("«%@» non c'è più.", (path as NSString).lastPathComponent))
        }
    }

    private func find(_ parts: [String], in objects: [KubeConfigData]) -> KubeConfigData? {
        guard parts.count >= 2, let kind = Self.folders[parts[0]] else { return nil }
        return objects.first { $0.kind == kind && $0.name == parts[1] }
    }

    public func home() throws -> String { "/" }

    public func tree(_ root: String) throws -> [RemoteTreeEntry] {
        var entries: [RemoteTreeEntry] = []
        func walk(_ folder: String, _ relative: String) throws {
            for entry in try list(folder) {
                let path = SFTPTransfer.join(folder, entry.name)
                let inner = relative.isEmpty ? entry.name : relative + "/" + entry.name
                entries.append(RemoteTreeEntry(path: path, relative: inner, isDirectory: entry.isDirectory, size: entry.size, modified: entry.modified))
                if entry.isDirectory { try walk(path, inner) }
            }
        }
        try walk(root, "")
        return entries
    }

    public func perform(_ steps: [TransferStep], onProgress: @escaping (TransferStep, Double) -> Void) throws {
        guard !steps.contains(where: { $0.kind == .upload || $0.kind == .makeRemoteFolder }) else { throw Self.readOnly }
        let objects = try all()
        for step in steps where step.kind == .makeLocalFolder {
            try FileManager.default.createDirectory(atPath: step.target, withIntermediateDirectories: true)
        }
        let copies = steps.filter(\.copiesFile)
        for (index, step) in copies.enumerated() {
            onProgress(step, Double(index) / Double(max(1, copies.count)))
            let parts = parts(step.source)
            guard parts.count == 3, let value = find(parts, in: objects)?.values[parts[2]] else {
                throw SFTPError.failed(L("«%@» non c'è più.", step.name))
            }
            try value.write(to: URL(fileURLWithPath: step.target))
            if let modified = step.modified { try? FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: step.target) }
        }
    }

    public func removeSources(of steps: [TransferStep]) throws { throw Self.readOnly }
    public func makeDirectory(_ path: String) throws { throw Self.readOnly }
    public func rename(_ moves: [(from: String, to: String)]) throws { throw Self.readOnly }
    public func remove(_ items: [(path: String, isDirectory: Bool)], onItem: (String) -> Void) throws { throw Self.readOnly }

    public func download(_ paths: [String], to directory: URL, onItem: (String) -> Void) throws {
        for path in paths {
            let name = (path as NSString).lastPathComponent
            onItem(name)
            let isFolder = parts(path).count < 3
            let item = RemoteTreeEntry(path: path, relative: name, isDirectory: isFolder, size: 0, modified: nil)
            let trees = isFolder ? [path: try tree(path)] : [:]
            try perform(SFTPTransfer.downloadSteps([item], trees: trees, into: directory)) { _, _ in }
        }
    }

    public func cancel() {
        lock.withLock { running }?.cancel()
    }

    public func sibling() -> RemoteFileSystem {
        let connection = KubeConfigDataConnection(location: server, tool: tool)
        connection.environment = environment
        return connection
    }

    public var note: String? { L("Sola lettura") }
    public var acceptsCommands: Bool? { false }
    public func scriptLaunch() -> RemoteLaunch? { nil }

    public func terminalLaunch(folder: String, command: String) -> RemoteLaunch {
        RemoteLaunch(executable: URL(fileURLWithPath: "/usr/bin/false"), arguments: [])
    }
}
