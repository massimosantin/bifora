import Foundation

/// A coding agent that runs in a terminal, started in the folder of a
/// panel by Commands → Launch Agent Here.
public struct AgentPreset: Equatable, Sendable {
    public let name: String
    /// The command typed in the terminal.
    public let command: String

    public static let known: [AgentPreset] = [
        AgentPreset(name: "Claude Code", command: "claude"),
        AgentPreset(name: "Codex", command: "codex"),
        AgentPreset(name: "Gemini CLI", command: "gemini"),
        AgentPreset(name: "Aider", command: "aider"),
        AgentPreset(name: "OpenCode", command: "opencode"),
    ]

    public static let defaultCommand = "claude"

    /// The preset of a command, if it is one of them exactly.
    public static func preset(for command: String) -> AgentPreset? {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        return known.first { $0.command == trimmed }
    }
}

/// Where the agent starts.
public enum AgentFolder: String, CaseIterable, Sendable {
    /// The folder the panel shows.
    case panel
    /// The top of the repository the panel is in; the folder shown outside one.
    case repository

    /// The folder for a panel showing `folder`, inside the repository at
    /// `repositoryRoot` if any.
    public func resolve(_ folder: URL, repositoryRoot: URL?) -> URL {
        self == .repository ? repositoryRoot ?? folder : folder
    }
}
