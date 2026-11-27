import Foundation

/// How a file differs from the last commit, with the letter `git status`
/// uses for it.
public enum GitChange: Character, Hashable, Sendable {
    case modified = "M"
    case typeChanged = "T"
    case added = "A"
    case deleted = "D"
    case renamed = "R"
    case copied = "C"
}

/// One line of `git status`: a path of the repository and what happened to it.
public struct GitEntry: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        /// Differs from the last commit: in the index (staged), in the
        /// working tree (not staged), or both.
        case changed(staged: GitChange?, unstaged: GitChange?)
        /// A merge left it for the user to resolve.
        case conflicted
        case untracked
        case ignored
    }

    /// Path from the root of the repository, without a trailing slash.
    public let path: String
    public let state: State
    /// True when git reported a whole directory (untracked or ignored)
    /// instead of the files inside it.
    public let isDirectory: Bool
    /// Where a renamed or copied file was before.
    public let originalPath: String?

    public init(path: String, state: State, isDirectory: Bool = false, originalPath: String? = nil) {
        self.path = path
        self.state = state
        self.isDirectory = isDirectory
        self.originalPath = originalPath
    }
}

/// What a folder holds, summed over the changes inside it.
public struct GitFolderChanges: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let staged = GitFolderChanges(rawValue: 1)
    /// Changes not staged, untracked files included.
    public static let unstaged = GitFolderChanges(rawValue: 2)
    public static let conflicted = GitFolderChanges(rawValue: 4)

    init(_ state: GitEntry.State) {
        switch state {
        case .changed(let staged, let unstaged):
            var changes: GitFolderChanges = []
            if staged != nil { changes.insert(.staged) }
            if unstaged != nil { changes.insert(.unstaged) }
            self = changes
        case .conflicted: self = .conflicted
        case .untracked: self = .unstaged
        case .ignored: self = []
        }
    }
}

/// What git says about one row of a panel.
public enum GitRowState: Hashable, Sendable {
    /// The row has a state of its own.
    case entry(GitEntry.State)
    /// A folder with changes somewhere inside.
    case folder(GitFolderChanges)
}

/// The git state of the rows of one directory, by name.
public struct GitDirectoryStates: Equatable, Sendable {
    /// Set when the directory itself is inside an untracked or ignored
    /// one: every row then has that state.
    public var whole: GitEntry.State?
    public var rows: [String: GitRowState]

    public init(whole: GitEntry.State? = nil, rows: [String: GitRowState] = [:]) {
        self.whole = whole
        self.rows = rows
    }

    public subscript(name: String) -> GitRowState? {
        whole.map { .entry($0) } ?? rows[name]
    }
}

/// The state of a repository: where it is and what has changed.
public struct GitStatus: Equatable, Sendable {
    /// The branch checked out; nil when HEAD points straight at a commit.
    public var branch: String?
    /// The commit checked out; nil in a repository with no commits yet.
    public var commit: String?
    /// The remote branch this one follows, as `origin/main`.
    public var upstream: String?
    /// Commits here that the upstream branch lacks, and the other way round.
    public var ahead = 0
    public var behind = 0
    public var entries: [GitEntry] = []

    public init() {}

    /// How many paths differ from the last commit, ignored ones aside.
    public var changeCount: Int {
        entries.reduce(0) { $0 + ($1.state == .ignored ? 0 : 1) }
    }

    /// The states of the rows of a directory. `prefix` is its path from the
    /// root of the repository, ending with a slash; empty for the root.
    public func states(inDirectory prefix: String) -> GitDirectoryStates {
        var result = GitDirectoryStates()
        var folders: [String: GitFolderChanges] = [:]
        let prefixLength = prefix.count

        /// `own` is false for a path that has no row to show (where a
        /// renamed file was): it only counts for the folders above it.
        func note(_ path: String, _ state: GitEntry.State, own: Bool) {
            guard path.hasPrefix(prefix) else { return }
            let rest = path.dropFirst(prefixLength)
            if let slash = rest.firstIndex(of: "/") {
                // Ignored files do not make a folder "changed".
                guard state != .ignored else { return }
                folders[String(rest[..<slash]), default: []].formUnion(GitFolderChanges(state))
            } else if own, !rest.isEmpty {
                result.rows[String(rest)] = .entry(state)
            }
        }

        for entry in entries {
            if entry.isDirectory, prefix.hasPrefix(entry.path + "/") {
                return GitDirectoryStates(whole: entry.state)
            }
            note(entry.path, entry.state, own: true)
            if let original = entry.originalPath {
                note(original, .changed(staged: .deleted, unstaged: nil), own: false)
            }
        }
        for (name, changes) in folders where result.rows[name] == nil && !changes.isEmpty {
            result.rows[name] = .folder(changes)
        }
        return result
    }
}

/// A directory seen as part of a git working tree.
public struct GitLocation: Equatable, Sendable {
    /// The top directory of the working tree.
    public let root: URL
    /// Path of the directory from `root`, ending with a slash; empty at the root.
    public let prefix: String
    /// Where git keeps the index and HEAD of this working tree: `.git`, or
    /// for a linked working tree or a submodule the directory `.git` names.
    public let gitDirectory: URL
}

public enum GitError: Error, Equatable {
    /// No git on this Mac.
    case unavailable
    /// git ended with an error; the text is what it said.
    case failed(String)
}

/// Reading the state of git repositories with the `git` command.
public enum Git {
    /// The git to run, or nil when there is none.
    ///
    /// `/usr/bin/git` is avoided on purpose: on a Mac without developer
    /// tools it is a stub that opens Apple's "install the command line
    /// tools" dialog.
    public static let executable: URL? = findExecutable()

    static func findExecutable(developerDirectory: String? = activeDeveloperDirectory()) -> URL? {
        var candidates: [String] = []
        if let developerDirectory { candidates.append(developerDirectory + "/usr/bin/git") }
        candidates += [
            "/Library/Developer/CommandLineTools/usr/bin/git",
            "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
            "/opt/homebrew/bin/git",
            "/usr/local/bin/git",
        ]
        return candidates
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    /// The developer directory in use (Xcode or the Command Line Tools), as
    /// `xcode-select -p` tells it.
    static func activeDeveloperDirectory() -> String? {
        if let chosen = ProcessInfo.processInfo.environment["DEVELOPER_DIR"], !chosen.isEmpty { return chosen }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return process.terminationStatus == 0 && path.hasPrefix("/") ? path : nil
    }

    // MARK: - Finding the repository

    /// The working tree `directory` belongs to, found by walking up to the
    /// first directory that has a `.git`. Nil outside a repository and
    /// inside the `.git` directory itself.
    ///
    /// Nothing is run: it is cheap enough for every change of directory.
    public static func locate(_ directory: URL) -> GitLocation? {
        let fm = FileManager.default
        var url = directory.standardizedFileURL
        var below: [String] = []
        while true {
            let marker = url.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: marker.path, isDirectory: &isDirectory),
               let gitDirectory = isDirectory.boolValue ? repositoryDirectory(marker) : linkedDirectory(marker, root: url) {
                if below.last == ".git" { return nil }
                let inside = below.reversed().joined(separator: "/")
                return GitLocation(root: url, prefix: inside.isEmpty ? "" : inside + "/", gitDirectory: gitDirectory)
            }
            if url.path == "/" { return nil }
            below.append(url.lastPathComponent)
            url = url.deletingLastPathComponent()
        }
    }

    /// `directory` if it looks like the inside of a repository.
    private static func repositoryDirectory(_ directory: URL) -> URL? {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent("HEAD").path) ? directory : nil
    }

    /// The directory named by a `.git` file ("gitdir: <path>"), as linked
    /// working trees and submodules have.
    private static func linkedDirectory(_ file: URL, root: URL) -> URL? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let text = String(decoding: handle.readData(ofLength: 4096), as: UTF8.self)
        guard let line = text.split(whereSeparator: \.isNewline).first, line.hasPrefix("gitdir:") else { return nil }
        let path = line.dropFirst(7).trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty else { return nil }
        let url = path.hasPrefix("/")
            ? URL(fileURLWithPath: path, isDirectory: true)
            : root.appendingPathComponent(path, isDirectory: true)
        return repositoryDirectory(url.standardizedFileURL)
    }

    // MARK: - Reading the state

    /// The state of the repository whose working tree is at `root`.
    ///
    /// Reads only: git is told not to refresh the index on disk, so this
    /// never gets in the way of a git command running elsewhere.
    public static func status(of root: URL) throws -> GitStatus {
        let result = try run(
            ["status", "--porcelain=v2", "-z", "--branch", "--ignored=matching"], in: root)
        guard result.status == 0 else {
            throw GitError.failed(result.errors.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return parseStatus(result.output)
    }

    struct ToolResult {
        let status: Int32
        let output: Data
        let errors: String
    }

    /// Longest a git command may take before it is given up.
    static let timeout: TimeInterval = 60

    /// Runs git in `directory` and waits for it to end.
    @discardableResult
    static func run(_ arguments: [String], in directory: URL) throws -> ToolResult {
        guard let executable else { throw GitError.unavailable }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["-C", directory.path] + arguments
        var environment = ProcessInfo.processInfo.environment
        // Messages in English, no question asked on a terminal that is not
        // there, no write to the index, and no repository other than the
        // one found from the directory.
        environment["LC_ALL"] = "C"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        for name in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"] { environment.removeValue(forKey: name) }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()

        // A repository on a disk that stopped answering must not hold a
        // thread for ever.
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        defer { watchdog.cancel() }

        // Both pipes are drained at once, or a chatty one would block git.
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
        return ToolResult(
            status: process.terminationStatus, output: outputData,
            errors: String(decoding: errorData, as: UTF8.self))
    }

    /// Reads the output of `git status --porcelain=v2 -z --branch`.
    static func parseStatus(_ data: Data) -> GitStatus {
        var status = GitStatus()
        var records = String(decoding: data, as: UTF8.self)
            .split(separator: "\0", omittingEmptySubsequences: true)[...]

        /// The fields of a record: `count` words, then a path that may
        /// itself contain spaces.
        func fields(_ record: Substring, _ count: Int) -> [Substring]? {
            let parts = record.split(separator: " ", maxSplits: count, omittingEmptySubsequences: false)
            return parts.count == count + 1 ? parts : nil
        }
        func changes(_ pair: Substring) -> GitEntry.State? {
            guard pair.count == 2, let first = pair.first, let last = pair.last else { return nil }
            let staged = GitChange(rawValue: first)
            let unstaged = GitChange(rawValue: last)
            return staged == nil && unstaged == nil ? nil : .changed(staged: staged, unstaged: unstaged)
        }
        func whole(_ record: Substring, _ state: GitEntry.State) {
            let path = record.dropFirst(2)
            let isDirectory = path.hasSuffix("/")
            status.entries.append(GitEntry(
                path: String(isDirectory ? path.dropLast() : path), state: state, isDirectory: isDirectory))
        }

        while let record = records.popFirst() {
            switch record.first {
            case "#":
                let words = record.dropFirst(2).split(separator: " ", maxSplits: 1)
                guard words.count == 2 else { continue }
                let value = String(words[1])
                switch words[0] {
                case "branch.oid": status.commit = value == "(initial)" ? nil : value
                case "branch.head": status.branch = value == "(detached)" ? nil : value
                case "branch.upstream": status.upstream = value
                case "branch.ab":
                    for word in value.split(separator: " ") {
                        if word.hasPrefix("+") { status.ahead = Int(word.dropFirst()) ?? 0 }
                        if word.hasPrefix("-") { status.behind = Int(word.dropFirst()) ?? 0 }
                    }
                default: break
                }
            case "1":
                // 1 XY sub mH mI mW hH hI path
                guard let parts = fields(record, 8), let state = changes(parts[1]) else { continue }
                status.entries.append(GitEntry(path: String(parts[8]), state: state))
            case "2":
                // 2 XY sub mH mI mW hH hI Xscore path, then the old path
                // as a record of its own.
                let original = records.popFirst()
                guard let parts = fields(record, 9), let state = changes(parts[1]) else { continue }
                status.entries.append(GitEntry(
                    path: String(parts[9]), state: state, originalPath: original.map(String.init)))
            case "u":
                // u XY sub m1 m2 m3 mW h1 h2 h3 path
                guard let parts = fields(record, 10) else { continue }
                status.entries.append(GitEntry(path: String(parts[10]), state: .conflicted))
            case "?": whole(record, .untracked)
            case "!": whole(record, .ignored)
            default: break
            }
        }
        return status
    }
}
