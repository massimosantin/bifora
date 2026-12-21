import Foundation
import Testing
@testable import BiforaCore

@Suite struct MCPTests {
    private func json(_ text: String?) throws -> [String: Any] {
        let line = try #require(text)
        return try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
    }

    @Test func speaksTheProtocol() throws {
        var calls: [(String, [String: Any])] = []
        let server = MCPServer(version: "1.2.3") { name, arguments in
            calls.append((name, arguments))
            return name == "view_file" ? .failure("No such file") : MCPToolResult("/a\n/b")
        }

        // The handshake: the version asked when known, the tools offered.
        let hello = try json(server.handle(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#))
        let result = try #require(hello["result"] as? [String: Any])
        #expect(hello["id"] as? Int == 1)
        #expect(result["protocolVersion"] as? String == "2025-06-18")
        #expect((result["serverInfo"] as? [String: Any])?["version"] as? String == "1.2.3")
        #expect((result["capabilities"] as? [String: Any])?["tools"] != nil)
        let newer = try json(server.handle(#"{"jsonrpc":"2.0","id":"x","method":"initialize","params":{"protocolVersion":"2099-01-01"}}"#))
        #expect((newer["result"] as? [String: Any])?["protocolVersion"] as? String == MCPServer.protocolVersions[0])
        #expect(newer["id"] as? String == "x")

        // Notifications get no reply.
        #expect(server.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)

        let list = try json(server.handle(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        let tools = try #require((list["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == MCPTools.names)
        for tool in tools { #expect((tool["inputSchema"] as? [String: Any])?["type"] as? String == "object") }

        // A call goes to the app; its failure is a result, not an error.
        let call = try json(server.handle(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"get_selection","arguments":{"panel":"left"}}}"#))
        let content = try #require((call["result"] as? [String: Any])?["content"] as? [[String: Any]])
        #expect(content.first?["text"] as? String == "/a\n/b")
        #expect((call["result"] as? [String: Any])?["isError"] as? Bool == false)
        #expect(calls.last?.0 == "get_selection" && calls.last?.1["panel"] as? String == "left")
        let failed = try json(server.handle(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"view_file","arguments":{"path":"/x"}}}"#))
        #expect((failed["result"] as? [String: Any])?["isError"] as? Bool == true)

        // Errors of the protocol.
        let unknownTool = try json(server.handle(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"delete_everything"}}"#))
        #expect((unknownTool["error"] as? [String: Any])?["code"] as? Int == -32602)
        #expect(calls.count == 2)
        let unknownMethod = try json(server.handle(#"{"jsonrpc":"2.0","id":6,"method":"resources/list"}"#))
        #expect((unknownMethod["error"] as? [String: Any])?["code"] as? Int == -32601)
        let garbage = try json(server.handle("{nope"))
        #expect((garbage["error"] as? [String: Any])?["code"] as? Int == -32700)
        let ping = try json(server.handle(#"{"jsonrpc":"2.0","id":7,"method":"ping"}"#))
        #expect(ping["result"] != nil)

        // The loop answers line by line until the input ends.
        var input = [#"{"jsonrpc":"2.0","id":8,"method":"ping"}"#, "", #"{"jsonrpc":"2.0","method":"notifications/cancelled"}"#]
        var output: [String] = []
        server.serve(readLine: { input.isEmpty ? nil : input.removeFirst() }, write: { output.append($0) })
        #expect(output.count == 1)
    }

    @Test func callsTheAppThroughItsSocket() throws {
        let box = try Sandbox()
        // Short: a Unix socket path has a limit of about 100 bytes.
        let path = "/tmp/bifora-mcp-test-\(getpid())-\(UInt32.random(in: 0...99999))/socket"
        defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
        _ = box
        #expect(throws: MCPSocketError.self) { try MCPSocket.call("get_state", arguments: [:], path: path) }

        let listener = MCPSocketListener(path: path) { name, arguments in
            name == "show_path" ? MCPToolResult("shown \(arguments["path"] as? String ?? "")") : .failure("no")
        }
        try listener.start()
        var st = stat()
        #expect(lstat((path as NSString).deletingLastPathComponent, &st) == 0 && st.st_mode & 0o777 == 0o700)
        #expect(lstat(path, &st) == 0 && st.st_mode & 0o777 == 0o600)

        #expect(try MCPSocket.call("show_path", arguments: ["path": "/tmp/a b"], path: path) == MCPToolResult("shown /tmp/a b"))
        #expect(try MCPSocket.call("other", arguments: [:], path: path).isError)
        // Several at once.
        let results = Array(repeating: "", count: 8)
        let lock = NSLock()
        var answers = results
        DispatchQueue.concurrentPerform(iterations: 8) { index in
            let text = (try? MCPSocket.call("show_path", arguments: ["path": "\(index)"], path: path).text) ?? ""
            lock.withLock { answers[index] = text }
        }
        #expect(answers == (0..<8).map { "shown \($0)" })

        listener.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(throws: MCPSocketError.self) { try MCPSocket.call("show_path", arguments: [:], path: path) }
    }

    @Test func refusesAFolderOfSomeoneElse() throws {
        // /tmp itself belongs to root: a socket straight in it is refused.
        #expect(throws: MCPSocketError.unsafeFolder("/tmp")) { try MCPSocket.prepareFolder(of: "/tmp/socket") }
        #expect(throws: MCPSocketError.unsafeFolder("/tmp")) { try MCPSocket.prepare(folder: "/tmp") }
        // The folder of the ssh connections passes the same check.
        try SFTPConnection.prepareControlDirectory()
    }
}
