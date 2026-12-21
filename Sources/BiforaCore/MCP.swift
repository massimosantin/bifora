import Foundation

/// What a tool of Bifora answers an agent.
public struct MCPToolResult: Equatable, Sendable {
    public let text: String
    public let isError: Bool

    public init(_ text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }

    public static func failure(_ text: String) -> MCPToolResult { MCPToolResult(text, isError: true) }
}

/// The tools Bifora offers to agents through the Model Context Protocol:
/// they read the panels and show files to the user, never change files.
public enum MCPTools {
    private static let panelProperty: [String: Any] = [
        "type": "string", "enum": ["active", "other", "left", "right"],
        "description": "Which panel: the active one (the default), the other one, the left or the right one.",
    ]

    public static let names = ["get_state", "get_selection", "show_path", "mark_files", "show_files", "view_file", "compare_files"]

    /// The definitions given in `tools/list`.
    public static var all: [[String: Any]] {
        func tool(_ name: String, _ title: String, _ description: String, _ properties: [String: Any] = [:],
                  required: [String] = [], readOnly: Bool = false) -> [String: Any] {
            var schema: [String: Any] = ["type": "object", "properties": properties]
            if !required.isEmpty { schema["required"] = required }
            return [
                "name": name, "title": title, "description": description, "inputSchema": schema,
                "annotations": ["readOnlyHint": readOnly, "destructiveHint": false, "openWorldHint": false],
            ]
        }
        let path: [String: Any] = ["type": "string", "description": "An absolute path on this Mac; ~ stands for the home folder."]
        let paths: [String: Any] = ["type": "array", "items": path, "description": "Absolute paths on this Mac."]
        return [
            tool("get_state", "Panels of Bifora",
                 "The two panels of Bifora, the user's file manager: the folder each one shows, which one is active, the file under the cursor and the files the user has marked.",
                 readOnly: true),
            tool("get_selection", "Files selected in Bifora",
                 "The absolute paths of the files the user has marked in a panel of Bifora, one a line; when nothing is marked, the file under the cursor. Use it when the user speaks of the files selected or open in Bifora.",
                 ["panel": panelProperty], readOnly: true),
            tool("show_path", "Show a folder or file",
                 "Shows a folder in a panel of Bifora, or the folder of a file with the cursor on the file, and brings Bifora to the front.",
                 ["path": path, "panel": panelProperty], required: ["path"]),
            tool("mark_files", "Mark files",
                 "Marks files of one folder in a panel of Bifora, going to that folder first, so that the user sees them selected and can copy, compare or open them.",
                 ["paths": paths, "panel": panelProperty], required: ["paths"]),
            tool("show_files", "List files",
                 "Shows a list of files, from any folders, in the active panel of Bifora, as a list of search results that the user can browse, view, compare and copy: for example the files an agent has changed.",
                 ["paths": paths], required: ["paths"]),
            tool("view_file", "View a file",
                 "Opens a text file in Bifora's viewer, with syntax colours and line numbers, at a line if given.",
                 ["path": path, "line": ["type": "integer", "minimum": 1, "description": "The line to show, from 1."]],
                 required: ["path"]),
            tool("compare_files", "Compare two files",
                 "Opens Bifora's comparison of two files side by side, their differences highlighted, so that the user can review a change.",
                 ["left": path, "right": path], required: ["left", "right"]),
        ]
    }

    public static let instructions = """
        Bifora is the user's file manager, with two panels, on this Mac. Use get_selection when the user refers to the files \
        selected or open in Bifora, and get_state to know which folders they are looking at. To show the user something, use \
        show_path, mark_files, show_files, view_file or compare_files: they only change what Bifora shows, never the files.
        """
}

/// The Model Context Protocol (JSON-RPC 2.0) as Bifora speaks it to an
/// agent: a message in, the reply out. The tools themselves run in the app.
public final class MCPServer: @unchecked Sendable {
    public static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private let version: String
    private let callTool: (String, [String: Any]) -> MCPToolResult

    public init(version: String, callTool: @escaping (String, [String: Any]) -> MCPToolResult) {
        self.version = version
        self.callTool = callTool
    }

    /// The reply to one line sent by the client; nil for a notification,
    /// which gets none.
    public func handle(_ line: String) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) else {
            return encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        guard let message = object as? [String: Any], let method = message["method"] as? String else {
            // A reply of the client to a request of ours: none are sent.
            if let message = object as? [String: Any], message["result"] != nil || message["error"] != nil { return nil }
            return encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32600, "message": "Invalid Request"]])
        }
        guard let id = message["id"], !(id is NSNull) else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]
        func reply(_ result: [String: Any]) -> String { encode(["jsonrpc": "2.0", "id": id, "result": result]) }
        func failure(_ code: Int, _ text: String) -> String {
            encode(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": text]])
        }
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? ""
            return reply([
                "protocolVersion": Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0],
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "bifora", "title": "Bifora", "version": version],
                "instructions": MCPTools.instructions,
            ])
        case "ping":
            return reply([:])
        case "tools/list":
            return reply(["tools": MCPTools.all])
        case "tools/call":
            guard let name = params["name"] as? String else { return failure(-32602, "Missing tool name") }
            guard MCPTools.names.contains(name) else { return failure(-32602, "Unknown tool: \(name)") }
            let result = callTool(name, params["arguments"] as? [String: Any] ?? [:])
            return reply(["content": [["type": "text", "text": result.text]], "isError": result.isError])
        default:
            return failure(-32601, "Method not found: \(method)")
        }
    }

    private func encode(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else {
            return #"{"jsonrpc":"2.0","id":null,"error":{"code":-32603,"message":"Internal error"}}"#
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Answers the lines read until there are no more (the client closed
    /// standard input): the loop of `Bifora --mcp`.
    public func serve(readLine: () -> String?, write: (String) -> Void) {
        while let line = readLine() {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if let reply = handle(line) { write(reply) }
        }
    }
}

public enum MCPSocketError: Error, LocalizedError, Equatable {
    case unsafeFolder(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .unsafeFolder(let path): return "The folder \(path) is not this user's alone."
        case .failed(let reason): return reason
        }
    }
}

/// The way between `Bifora --mcp`, started by the agent, and the app the
/// user sees: a Unix socket in a folder only this user can open. A call is
/// one line of JSON each way.
public enum MCPSocket {
    /// `/tmp/bifora-mcp-<uid>/socket`: short enough for a Unix socket.
    public static var defaultPath: String { "/tmp/bifora-mcp-\(getuid())/socket" }

    /// Makes the folder of `path`, or checks one that is there: a folder,
    /// this user's, that nobody else can open.
    static func prepareFolder(of path: String) throws {
        try prepare(folder: (path as NSString).deletingLastPathComponent)
    }

    /// The same for the folder itself.
    static func prepare(folder: String) throws {
        if mkdir(folder, 0o700) != 0, errno != EEXIST { throw MCPSocketError.failed(String(cString: strerror(errno))) }
        var st = stat()
        guard lstat(folder, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid == getuid() else {
            throw MCPSocketError.unsafeFolder(folder)
        }
        if st.st_mode & 0o077 != 0 { chmod(folder, 0o700) }
    }

    static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { throw MCPSocketError.failed("Socket path too long: \(path)") }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return address
    }

    /// Reads up to the first newline, or the end.
    static func readLine(_ descriptor: Int32, limit: Int = 16 << 20) -> String? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while data.count < limit {
            let count = read(descriptor, &buffer, buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer[0..<count])
            if buffer[0..<count].contains(10) { break }
        }
        guard !data.isEmpty else { return nil }
        if let newline = data.firstIndex(of: 10) { data = data[..<newline] }
        return String(decoding: data, as: UTF8.self)
    }

    static func writeAll(_ descriptor: Int32, _ text: String) -> Bool {
        let bytes = Array((text + "\n").utf8)
        var sent = 0
        while sent < bytes.count {
            let count = bytes[sent...].withUnsafeBufferPointer { write(descriptor, $0.baseAddress, $0.count) }
            if count <= 0 { return false }
            sent += count
        }
        return true
    }

    /// Sends one call to the app and waits for its answer. Throws when
    /// nobody listens at `path`.
    public static func call(_ name: String, arguments: [String: Any], path: String = defaultPath,
                            timeout: TimeInterval = 60) throws -> MCPToolResult {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw MCPSocketError.failed(String(cString: strerror(errno))) }
        defer { close(descriptor) }
        var nosignal: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &nosignal, socklen_t(MemoryLayout<Int32>.size))
        var limit = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var address = try address(path)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw MCPSocketError.failed(String(cString: strerror(errno))) }
        let request = try JSONSerialization.data(withJSONObject: ["name": name, "arguments": arguments])
        guard writeAll(descriptor, String(decoding: request, as: UTF8.self)), let line = readLine(descriptor),
              let reply = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let text = reply["text"] as? String else {
            throw MCPSocketError.failed("Bifora did not answer.")
        }
        return MCPToolResult(text, isError: reply["isError"] as? Bool ?? false)
    }
}

/// The app's end of the socket: each connection is one call, answered by
/// `handler` (on a background thread).
public final class MCPSocketListener: @unchecked Sendable {
    public let path: String
    private let handler: @Sendable (String, [String: Any]) -> MCPToolResult
    private let lock = NSLock()
    private var descriptor: Int32 = -1

    public init(path: String = MCPSocket.defaultPath, handler: @escaping @Sendable (String, [String: Any]) -> MCPToolResult) {
        self.path = path
        self.handler = handler
    }

    public var isListening: Bool { lock.withLock { descriptor >= 0 } }

    public func start() throws {
        guard !isListening else { return }
        try MCPSocket.prepareFolder(of: path)
        unlink(path)
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw MCPSocketError.failed(String(cString: strerror(errno))) }
        var address = try MCPSocket.address(path)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(descriptor, 8) == 0 else {
            let reason = String(cString: strerror(errno))
            close(descriptor)
            throw MCPSocketError.failed(reason)
        }
        lock.withLock { self.descriptor = descriptor }
        let thread = Thread { [weak self] in self?.acceptLoop(descriptor) }
        thread.name = "Bifora MCP"
        thread.start()
    }

    public func stop() {
        let descriptor = lock.withLock { () -> Int32 in
            let old = self.descriptor
            self.descriptor = -1
            return old
        }
        guard descriptor >= 0 else { return }
        shutdown(descriptor, SHUT_RDWR)
        close(descriptor)
        unlink(path)
    }

    private func acceptLoop(_ descriptor: Int32) {
        while true {
            let client = accept(descriptor, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            // Only this user: the folder already says so, the peer confirms it.
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
                close(client)
                continue
            }
            var nosignal: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &nosignal, socklen_t(MemoryLayout<Int32>.size))
            let handler = handler
            DispatchQueue.global(qos: .userInitiated).async {
                defer { close(client) }
                guard let line = MCPSocket.readLine(client),
                      let request = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      let name = request["name"] as? String else { return }
                let result = handler(name, request["arguments"] as? [String: Any] ?? [:])
                let reply: [String: Any] = ["text": result.text, "isError": result.isError]
                guard let data = try? JSONSerialization.data(withJSONObject: reply) else { return }
                _ = MCPSocket.writeAll(client, String(decoding: data, as: UTF8.self))
            }
        }
    }

    deinit { stop() }
}
