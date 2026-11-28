import Foundation

/// A command of the user's own, run on the files of the panels: its line
/// holds placeholders such as `{files}` and `{other}`, filled in when it
/// runs.
public struct UserCommand: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        /// In the output pane, like the command line.
        case console
        /// In a window of the terminal chosen in the settings.
        case terminal
        /// Out of sight: only a failure is shown.
        case background
    }

    public var name: String
    public var command: String
    public var mode: Mode
    /// Shows the command, filled in, and asks before running it.
    public var asksFirst: Bool

    public init(name: String, command: String, mode: Mode = .console, asksFirst: Bool = false) {
        self.name = name
        self.command = command
        self.mode = mode
        self.asksFirst = asksFirst
    }

    /// A list kept in the preferences as JSON.
    public static func decode(_ data: Data?) -> [UserCommand] {
        data.flatMap { try? JSONDecoder().decode([UserCommand].self, from: $0) } ?? []
    }

    public static func encode(_ commands: [UserCommand]) -> Data {
        (try? JSONEncoder().encode(commands)) ?? Data()
    }
}

/// What the placeholders stand for, read from the panels when a command runs.
public struct UserCommandContext: Equatable, Sendable {
    /// The marked files of the active panel, else the one under the cursor.
    public var files: [String]
    /// The file under the cursor of the active panel.
    public var file: String?
    /// The folder of the active panel.
    public var directory: String
    /// The folder of the other panel, when it is on this Mac.
    public var otherDirectory: String?
    /// The file under the cursor of the other panel.
    public var otherFile: String?
    /// The top of the git repository of the active panel.
    public var repository: String?

    public init(files: [String], file: String?, directory: String, otherDirectory: String? = nil,
                otherFile: String? = nil, repository: String? = nil) {
        self.files = files
        self.file = file
        self.directory = directory
        self.otherDirectory = otherDirectory
        self.otherFile = otherFile
        self.repository = repository
    }
}

public enum UserCommandError: Error, LocalizedError, Equatable {
    /// A placeholder that does not exist, as `{fiels}`.
    case unknownPlaceholder(String)
    /// A placeholder with nothing to stand for, as `{otherFile}` when the
    /// other panel has no file under the cursor.
    case nothingFor(String)
    /// A question of `{ask:…}` was cancelled.
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .unknownPlaceholder(let name): return L("Segnaposto sconosciuto: {%@}", name)
        case .nothingFor(let name): return L("Niente da mettere al posto di {%@}", name)
        case .cancelled: return L("Annullato")
        }
    }
}

/// Fills in the placeholders of a command. Each value is quoted for the
/// shell, so it must not be put in quotes in the command; `{{` and `}}`
/// stand for the braces themselves.
public enum UserCommandTemplate {
    public static let placeholders = ["file", "files", "name", "base", "ext", "dir", "other", "otherFile", "repo"]

    /// The command with every placeholder filled; `ask` answers the
    /// questions of `{ask:Question}` (nil cancels), each asked once.
    public static func expand(
        _ template: String, context: UserCommandContext, ask: (String) -> String? = { _ in nil }
    ) throws -> String {
        var answers: [String: String] = [:]
        return try fill(template) { name in
            if name.hasPrefix("ask:") {
                let question = String(name.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                if let known = answers[question] { return ShellQuote.quote(known) }
                guard let answer = ask(question.isEmpty ? L("Valore:") : question) else { throw UserCommandError.cancelled }
                answers[question] = answer
                return ShellQuote.quote(answer)
            }
            func required(_ value: String?) throws -> String {
                guard let value, !value.isEmpty else { throw UserCommandError.nothingFor(name) }
                return value
            }
            let file = context.file ?? context.files.first
            switch name {
            case "file": return ShellQuote.quote(try required(file))
            case "files":
                guard !context.files.isEmpty else { throw UserCommandError.nothingFor(name) }
                return context.files.map(ShellQuote.quote).joined(separator: " ")
            case "name": return ShellQuote.quote((try required(file) as NSString).lastPathComponent)
            case "base":
                let fileName = (try required(file) as NSString).lastPathComponent
                return ShellQuote.quote(fileName.hasPrefix(".") ? fileName : (fileName as NSString).deletingPathExtension)
            case "ext":
                let fileName = (try required(file) as NSString).lastPathComponent
                return ShellQuote.quote(fileName.hasPrefix(".") ? "" : (fileName as NSString).pathExtension)
            case "dir": return ShellQuote.quote(context.directory)
            case "other": return ShellQuote.quote(try required(context.otherDirectory))
            case "otherFile": return ShellQuote.quote(try required(context.otherFile))
            case "repo": return ShellQuote.quote(try required(context.repository))
            default: throw UserCommandError.unknownPlaceholder(name)
            }
        }
    }

    /// The placeholders of a command that do not exist.
    public static func unknownPlaceholders(in template: String) -> [String] {
        var unknown: [String] = []
        _ = try? fill(template) { name in
            if !name.hasPrefix("ask:") && !placeholders.contains(name) { unknown.append(name) }
            return ""
        }
        return unknown
    }

    private static func fill(_ template: String, _ value: (String) throws -> String) throws -> String {
        var result = ""
        var index = template.startIndex
        while index < template.endIndex {
            let character = template[index]
            let next = template.index(after: index)
            if character == "{", next < template.endIndex, template[next] == "{" {
                result.append("{")
                index = template.index(after: next)
            } else if character == "}", next < template.endIndex, template[next] == "}" {
                result.append("}")
                index = template.index(after: next)
            } else if character == "{", let close = template[next...].firstIndex(of: "}") {
                result += try value(String(template[next..<close]))
                index = template.index(after: close)
            } else {
                result.append(character)
                index = next
            }
        }
        return result
    }
}
