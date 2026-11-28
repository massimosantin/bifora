import AppKit
import BiforaCore

/// The app's side of the MCP server: while Settings allow it, it listens
/// on the socket that `Bifora --mcp` calls, and runs the tools on the
/// main window.
@MainActor
final class MCPService {
    static let shared = MCPService()

    weak var window: MainWindowController?
    private var listener: MCPSocketListener?

    /// Starts or stops listening as the setting says.
    func update() {
        guard Preferences.shared.acceptsAgents else { return stop() }
        guard listener == nil else { return }
        let listener = MCPSocketListener { name, arguments in
            // The tools work on the windows: on the main thread.
            nonisolated(unsafe) let arguments = arguments
            return DispatchQueue.main.sync {
                MainActor.assumeIsolated { MCPService.shared.run(name, arguments) }
            }
        }
        do {
            try listener.start()
            self.listener = listener
        } catch {
            NSLog("Bifora: the MCP server could not start: %@", error.localizedDescription)
        }
    }

    func stop() {
        listener?.stop()
        listener = nil
    }

    var isListening: Bool { listener?.isListening == true }

    private func run(_ name: String, _ arguments: [String: Any]) -> MCPToolResult {
        guard let window else { return .failure("Bifora has no window open.") }
        #if DEBUG
        FileHandle.standardError.write(Data("mcp: \(name)\n".utf8))
        #endif
        return window.runAgentTool(name, arguments)
    }

    /// The executable an agent starts: this app's own, with `--mcp`.
    static var executablePath: String {
        Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
    }

    /// The command that adds Bifora to Claude Code.
    static var claudeCommand: String {
        "claude mcp add --scope user bifora -- " + shellQuoted(executablePath) + " --mcp"
    }

    /// The entry for the JSON settings of other agents (Claude Desktop,
    /// Cursor…).
    static var jsonEntry: String {
        let path = executablePath.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return """
            "bifora": {
              "command": "\(path)",
              "args": ["--mcp"]
            }
            """
    }

    private static func shellQuoted(_ text: String) -> String {
        text.allSatisfy { $0.isLetter || $0.isNumber || "/._-+".contains($0) } ? text : "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// `Bifora --mcp`: the MCP server an agent starts, speaking on standard
/// input and output, that hands each tool to the running app.
enum MCPBridge {
    static func run() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let server = MCPServer(version: version) { name, arguments in call(name, arguments) }
        server.serve(readLine: { Swift.readLine(strippingNewline: true) }) { reply in
            FileHandle.standardOutput.write(Data((reply + "\n").utf8))
        }
    }

    private static let disabled = """
        Bifora does not take requests from agents. The user can allow them in Bifora → Settings → For Developers → \
        Editor and Agent → Agents.
        """

    /// The call through the socket; when Bifora is not open, it is opened
    /// in the background and asked again.
    private static func call(_ name: String, _ arguments: [String: Any]) -> MCPToolResult {
        if let result = try? MCPSocket.call(name, arguments: arguments) { return result }
        // The setting is read from the app's own preferences.
        guard UserDefaults.standard.bool(forKey: "acceptsAgents") else { return .failure(disabled) }
        let identifier = Bundle.main.bundleIdentifier ?? "it.santin.Bifora"
        if NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in }
        }
        for _ in 0..<60 {
            Thread.sleep(forTimeInterval: 0.25)
            if let result = try? MCPSocket.call(name, arguments: arguments) { return result }
        }
        return .failure("Bifora could not be reached. " + disabled)
    }
}
