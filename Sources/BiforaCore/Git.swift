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

/// A status arranged for looking up the state of any path of the
/// repository: a file, or a folder with changes inside.
public struct GitStateIndex: Sendable {
    private var entries: [String: GitEntry] = [:]
    private var folders: [String: GitFolderChanges] = [:]

    public init(_ status: GitStatus) {
        for entry in status.entries {
            entries[entry.path] = entry
            // Ignored files do not make a folder "changed".
            if entry.state != .ignored { note(GitFolderChanges(entry.state), above: entry.path) }
            // Where a renamed file was there is nothing to show, but the
            // folders above it have lost a file.
            if let original = entry.originalPath { note(.staged, above: original) }
        }
    }

    private mutating func note(_ changes: GitFolderChanges, above path: String) {
        for slash in path.indices where path[slash] == "/" {
            folders[String(path[..<slash]), default: []].formUnion(changes)
        }
    }

    /// The state of `path` (from the root of the repository, no trailing
    /// slash); nil for a path git has nothing to say about.
    public func state(of path: String) -> GitRowState? {
        if let entry = entries[path] { return .entry(entry.state) }
        // Inside an untracked or ignored folder everything is like it.
        for slash in path.indices where path[slash] == "/" {
            if let above = entries[String(path[..<slash])], above.isDirectory { return .entry(above.state) }
        }
        if let changes = folders[path], !changes.isEmpty { return .folder(changes) }
        return nil
    }
}

/// What git stopped halfway, usually on a conflict, and waits to go on
/// with or to abandon. The raw value is the git command that does both.
public enum GitPending: String, Sendable {
    case merge
    case rebase
    case cherryPick = "cherry-pick"
    case revert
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
    /// What git has begun and not finished.
    public var pending: GitPending?
    /// A merge has begun and waits for its commit.
    public var isMerging: Bool { pending == .merge }
    /// Whether the last commit can be made again: there is one, and it is
    /// not the one something stopped halfway is building on.
    public var canAmend: Bool { commit != nil && pending == nil }

    public init() {}

    /// How many paths differ from the last commit, ignored ones aside.
    public var changeCount: Int {
        entries.reduce(0) { $0 + ($1.state == .ignored ? 0 : 1) }
    }

    /// Whether there is something to commit. A merge resolved with the
    /// files as they were changes nothing, yet its commit completes it.
    public var canCommit: Bool { changeCount > 0 || isMerging }

    /// With nothing staged a commit can only take every change, unless it
    /// completes a merge whose conflicts are all resolved.
    public var commitsEverything: Bool {
        let nothingStaged = !entries.contains {
            if case .changed(let staged, _) = $0.state { return staged != nil }
            return false
        }
        return nothingStaged && !(isMerging && !entries.contains { $0.state == .conflicted })
    }
}

/// One commit of the history.
public struct GitCommit: Hashable, Sendable {
    /// The full name of the commit.
    public let hash: String
    /// The short name git shows for it.
    public let shortHash: String
    /// The first line of the message.
    public let subject: String
    public let author: String
    public let date: Date
    /// Branches and tags that point at it, as `git log` decorates them:
    /// `HEAD -> main`, `origin/main`, `tag: v1.0`.
    public let refs: [String]

    public init(hash: String, shortHash: String, subject: String, author: String, date: Date, refs: [String] = []) {
        self.hash = hash
        self.shortHash = shortHash
        self.subject = subject
        self.author = author
        self.date = date
        self.refs = refs
    }
}

/// A repository elsewhere that this one exchanges commits with.
public struct GitRemote: Hashable, Sendable {
    public let name: String
    /// Where it fetches from.
    public let url: String
    /// Where it pushes to, when that is another address.
    public let pushURL: String?
}

/// A branch of the repository, or one seen on a remote.
public struct GitBranch: Hashable, Sendable {
    /// `main` for a local branch, `origin/main` for one of a remote.
    public let name: String
    public let isRemote: Bool
    /// True for the branch checked out.
    public let isCurrent: Bool
    /// The remote branch a local one follows.
    public let upstream: String?
}

/// A name given to a commit.
public struct GitTag: Hashable, Sendable {
    public let name: String
    /// When it was made; for a tag with no message, the date of its commit.
    public let date: Date
}

/// A working tree of a repository: the main one, or one added with
/// `git worktree add` that has a branch of its own checked out.
public struct GitWorktree: Hashable, Sendable {
    public let path: URL
    /// The commit checked out; nil in a bare repository.
    public let head: String?
    /// The branch checked out, without `refs/heads/`; nil when detached.
    public let branch: String?
    /// The first one listed: where the repository itself lives.
    public let isMain: Bool
    public let isBare: Bool
    public let isLocked: Bool
    /// Its folder is gone: `git worktree prune` forgets it.
    public let isPrunable: Bool

    public init(
        path: URL, head: String?, branch: String?, isMain: Bool,
        isBare: Bool = false, isLocked: Bool = false, isPrunable: Bool = false
    ) {
        self.path = path
        self.head = head
        self.branch = branch
        self.isMain = isMain
        self.isBare = isBare
        self.isLocked = isLocked
        self.isPrunable = isPrunable
    }
}

/// A line of a file and the commit that last changed it; nil when that
/// change is not in a commit yet.
public struct GitBlameLine: Hashable, Sendable {
    public let commit: GitCommit?
    public let text: String
}

/// Changes put aside with `git stash`.
public struct GitStash: Hashable, Sendable {
    /// How git names it: `stash@{0}` is the latest.
    public let name: String
    /// What it says about itself: `On main: message`.
    public let message: String
    public let date: Date
}

/// What a git command that talks to a remote said, for the user to read.
public struct GitReport: Equatable, Sendable {
    /// The command as it would be typed.
    public let command: String
    public let output: String
    public let succeeded: Bool
}

/// Stops a git command that is running: `cancel()` from any thread.
public final class GitCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool { lock.withLock { cancelled } }

    public func cancel() {
        lock.withLock {
            cancelled = true
            if let process, process.isRunning { process.terminate() }
        }
    }

    /// Ties the command to this object; ends it at once if `cancel()`
    /// came first.
    func attach(_ running: Process) {
        lock.withLock {
            process = running
            if cancelled, running.isRunning { running.terminate() }
        }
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

public enum GitError: Error, Equatable, LocalizedError {
    /// No git on this Mac.
    case unavailable
    /// git ended with an error; the text is what it said.
    case failed(String)
    /// The user stopped the command.
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .cancelled: return L("Operazione annullata.")
        case .unavailable: return L("Su questo Mac git non è installato.")
        case .failed(let message): return message.isEmpty ? L("git ha segnalato un errore.") : message
        }
    }
}

/// Writing the `.gitignore` of a repository.
public enum GitIgnore {
    /// The line that ignores exactly `path` (from the root of the
    /// repository), with the characters that mean something in a pattern
    /// taken literally.
    public static func pattern(for path: String, isDirectory: Bool) -> String {
        var escaped = ""
        for character in path {
            if "\\*?[".contains(character) { escaped.append("\\") }
            escaped.append(character)
        }
        // Spaces at the end of a line are dropped unless escaped.
        var trailing = 0
        while escaped.hasSuffix(" ") {
            escaped.removeLast()
            trailing += 1
        }
        escaped += String(repeating: "\\ ", count: trailing)
        return "/" + escaped + (isDirectory ? "/" : "")
    }

    /// `text` with the patterns it does not have yet added at the end,
    /// one per line.
    public static func adding(_ patterns: [String], to text: String) -> String {
        var present = Set(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
        var result = text
        if !result.isEmpty, !result.hasSuffix("\n") { result += "\n" }
        for pattern in patterns where present.insert(pattern).inserted {
            result += pattern + "\n"
        }
        return result
    }

    /// Adds the paths to the `.gitignore` at the root of the repository,
    /// making the file if there is none. Returns the lines added: none for
    /// paths that were there already. A name with a line break in it
    /// cannot be written as a pattern and is left out.
    @discardableResult
    public static func add(_ paths: [(path: String, isDirectory: Bool)], in root: URL) throws -> [String] {
        let file = root.appendingPathComponent(".gitignore")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let patterns = paths
            .filter { !$0.path.contains(where: \.isNewline) }
            .map { pattern(for: $0.path, isDirectory: $0.isDirectory) }
        let new = adding(patterns, to: old)
        guard new != old else { return [] }
        // Written in place: the file may be a link, or have its own permissions.
        try new.write(to: file, atomically: false, encoding: .utf8)
        let before = Set(old.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
        var added: [String] = []
        for pattern in patterns where !before.contains(pattern) && !added.contains(pattern) { added.append(pattern) }
        return added
    }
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

    // MARK: - Trust

    /// The settings of the repository's own configuration, and of its
    /// submodules', that make git run a command of theirs even when it only
    /// reads the state, as `key=value` lines; empty when there are none. A
    /// repository that came in a zip or on a stick brings its `.git/config`,
    /// and `safe.directory` does not stop it: its files are the user's.
    public static func riskyConfiguration(of root: URL) -> [String] {
        let own = riskySettings(in: root)
        // Listing the submodules reads the index: only once the repository passed.
        guard own.isEmpty else { return own }
        guard let result = try? run(["-c", "core.fsmonitor=false", "submodule", "foreach", "--quiet", "--recursive", "pwd"], in: root),
              result.status == 0 else {
            return ["submodule: " + L("elenco non leggibile")]
        }
        return String(decoding: result.output, as: UTF8.self).split(separator: "\n")
            .flatMap { riskySettings(in: URL(fileURLWithPath: String($0), isDirectory: true)) }
    }

    /// The same for one repository, its own scopes only: what the user set
    /// in `~/.gitconfig` (git-lfs, for one) is theirs.
    static func riskySettings(in directory: URL) -> [String] {
        guard let result = try? run(["config", "--list", "--show-scope", "-z"], in: directory), result.status == 0 else {
            return [directory.lastPathComponent + ": " + L("configurazione non leggibile")]
        }
        // Records ended by NUL, in pairs: the scope, then "key\nvalue".
        let fields = String(decoding: result.output, as: UTF8.self).split(separator: "\0", omittingEmptySubsequences: false)
        return stride(from: 0, to: fields.count - 1, by: 2).compactMap { index -> String? in
            guard ["local", "worktree"].contains(fields[index]) else { return nil }
            let entry = fields[index + 1].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(entry[0]), value = entry.count > 1 ? String(entry[1]) : ""
            return runsCommand(key, value) ? key + "=" + value : nil
        }
    }

    /// Whether a setting names a command that `status`, `diff`, `blame` or a
    /// merge would run.
    static func runsCommand(_ key: String, _ value: String) -> Bool {
        let parts = key.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, !value.isEmpty, let name = parts.last else { return false }
        let named = parts.count >= 3
        switch parts[0] {
        // A boolean asks for the daemon of git itself; anything else is a command.
        case "core": return parts.count == 2 && name == "fsmonitor"
            && !["true", "false", "yes", "no", "on", "off"].contains(value.lowercased()) && Int(value) == nil
        case "filter": return named && ["clean", "smudge", "process"].contains(name)
        case "diff": return named && name == "textconv"
        case "merge": return named && name == "driver"
        default: return false
        }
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
        var status = parseStatus(result.output)
        if let gitDirectory = locate(root)?.gitDirectory {
            status.pending = pending(in: gitDirectory)
        }
        return status
    }

    /// What is halfway, from the files git leaves in its directory. A
    /// rebase comes first: it leaves those of the others too.
    private static func pending(in gitDirectory: URL) -> GitPending? {
        let marks: [(String, GitPending)] = [
            ("rebase-merge", .rebase), ("rebase-apply/rebasing", .rebase), ("MERGE_HEAD", .merge),
            ("CHERRY_PICK_HEAD", .cherryPick), ("REVERT_HEAD", .revert),
        ]
        return marks.first {
            FileManager.default.fileExists(atPath: gitDirectory.appendingPathComponent($0.0).path)
        }?.1
    }

    struct ToolResult {
        let status: Int32
        let output: Data
        let errors: String
    }

    /// Longest a git command that only reads may take before it is given up.
    static let timeout: TimeInterval = 60
    /// The same for a commit, whose hooks may run tests.
    static let commitTimeout: TimeInterval = 900

    /// Runs git in `directory` and waits for it to end. `input` is what
    /// git reads from its standard input.
    @discardableResult
    static func run(
        _ arguments: [String], in directory: URL, input: Data? = nil, timeout: TimeInterval = Git.timeout,
        cancellation: GitCancellation? = nil
    ) throws -> ToolResult {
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
        // Nor an editor that nobody could see: merges keep their message.
        environment["GIT_EDITOR"] = "true"
        environment["GIT_MERGE_AUTOEDIT"] = "no"
        for name in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"] { environment.removeValue(forKey: name) }
        process.environment = environment
        let feed = input.map { _ in Pipe() }
        process.standardInput = feed ?? FileHandle.nullDevice
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        cancellation?.attach(process)
        if let feed, let input {
            DispatchQueue.global(qos: .userInitiated).async {
                // Fails only if git ended without reading: its error says why.
                try? feed.fileHandleForWriting.write(contentsOf: input)
                try? feed.fileHandleForWriting.close()
            }
        }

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
        if cancellation?.isCancelled == true { throw GitError.cancelled }
        return ToolResult(
            status: process.terminationStatus, output: outputData,
            errors: String(decoding: errorData, as: UTF8.self))
    }

    /// Runs a git command that must succeed; returns what it wrote.
    private static func succeed(
        _ arguments: [String], in root: URL, input: Data? = nil, timeout: TimeInterval = Git.timeout
    ) throws -> String {
        let result = try run(arguments, in: root, input: input, timeout: timeout)
        guard result.status == 0 else {
            let said = result.errors.isEmpty ? String(decoding: result.output, as: UTF8.self) : result.errors
            throw GitError.failed(said.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return String(decoding: result.output, as: UTF8.self)
    }

    /// Paths handed to git on its standard input: as many as needed, and
    /// taken as they are, with no meaning given to `*` or `[`.
    private static func withPaths(
        _ command: [String], _ paths: [String], in root: URL, timeout: TimeInterval = Git.timeout
    ) throws {
        _ = try succeed(
            ["--literal-pathspecs"] + command + ["--pathspec-from-file=-", "--pathspec-file-nul"],
            in: root, input: Data(paths.map { $0 + "\0" }.joined().utf8), timeout: timeout)
    }

    // MARK: - Changing the index

    /// Adds to the index what has changed in `paths` (from the root; a
    /// folder stands for everything inside): new files, modifications and
    /// deletions. Git refuses paths it ignores.
    public static func stage(_ paths: [String], in root: URL) throws {
        guard !paths.isEmpty else { return }
        try refuseConflictMarkers(in: conflictedPaths(in: root).filter { file in
            paths.contains { file == $0 || file.hasPrefix($0 + "/") }
        }, of: root)
        try withPaths(["add", "-A"], paths, in: root)
    }

    /// The files a merge left in conflict, by path from the root.
    private static func conflictedPaths(in root: URL) throws -> [String] {
        try succeed(["diff", "--name-only", "--diff-filter=U", "-z"], in: root)
            .split(separator: "\0").map(String.init)
    }

    /// Staging a file in conflict tells git that it is resolved: throws,
    /// naming them, when some of `paths` still hold the markers git wrote.
    public static func refuseConflictMarkers(in paths: [String], of root: URL) throws {
        let open = paths.filter { path in
            guard let data = try? Data(contentsOf: root.appendingPathComponent(path), options: .mappedIfSafe) else { return false }
            return ["<<<<<<< ", ">>>>>>> "].contains {
                data.starts(with: Data($0.utf8)) || data.range(of: Data(("\n" + $0).utf8)) != nil
            }
        }
        guard !open.isEmpty else { return }
        var names = open.prefix(8).joined(separator: "\n")
        if open.count > 8 { names += "\n" + L("… e altri %d", open.count - 8) }
        throw GitError.failed(L("Ci sono ancora segni di conflitto in:\n%@\n\nRisolvi prima i conflitti, con Git → Risolvi conflitto… o nell'editor.", names))
    }

    /// Adds every change of the working tree to the index.
    public static func stageAll(in root: URL) throws {
        try refuseConflictMarkers(in: conflictedPaths(in: root), of: root)
        _ = try succeed(["add", "-A"], in: root)
    }

    /// Takes the changes of `paths` back out of the index; the files stay
    /// as they are. Git refuses paths it does not know.
    public static func unstage(_ paths: [String], in root: URL) throws {
        guard !paths.isEmpty else { return }
        // Before the first commit there is no HEAD to restore from.
        let hasCommits = try run(["rev-parse", "--verify", "-q", "HEAD"], in: root).status == 0
        try withPaths(hasCommits ? ["restore", "--staged"] : ["rm", "--cached", "-r", "-q"], paths, in: root)
    }

    /// Makes git forget `paths` (a folder stands for what is inside) and
    /// leaves the files on disk: the next commit removes them from the
    /// repository. Git refuses one whose staged content is nowhere else.
    public static func untrack(_ paths: [String], in root: URL) throws {
        guard !paths.isEmpty else { return }
        try withPaths(["rm", "--cached", "-r", "-q"], paths, in: root)
    }

    /// Commits what is in the index. Returns the short name of the new
    /// commit. Hooks run as from the command line, and what they print is
    /// the error when one of them refuses the commit. With `amend` the new
    /// commit takes the place of the last one.
    @discardableResult
    public static func commit(message: String, amend: Bool = false, in root: URL) throws -> String {
        _ = try succeed(["commit", "-q"] + (amend ? ["--amend"] : []) + ["-m", message], in: root, timeout: commitTimeout)
        return try succeed(["rev-parse", "--short", "HEAD"], in: root)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The whole message of the last commit, and whether a branch of a
    /// remote already has it.
    public static func lastCommit(in root: URL) throws -> (message: String, isOnRemote: Bool) {
        let message = try succeed(["log", "-1", "--format=%B"], in: root)
        let remote = try succeed(["for-each-ref", "--count=1", "--contains", "HEAD", "refs/remotes"], in: root)
        return (message.trimmingCharacters(in: .whitespacesAndNewlines), !remote.isEmpty)
    }

    // MARK: - Discarding changes

    /// What discarding the changes of `paths` (a folder stands for what is
    /// inside) does: `restored` go back to the last commit, `removed` are
    /// untracked and leave the folder. Files in conflict are left out, as
    /// are folders that take the place of a file, submodules among them.
    public static func discardable(
        _ paths: [String], status: GitStatus, in root: URL
    ) -> (restored: [GitEntry], removed: [String]) {
        var restored: [GitEntry] = []
        var removed: Set<String> = []
        for entry in status.entries {
            let chosen = paths.contains { entry.path == $0 || entry.path.hasPrefix($0 + "/") }
            switch entry.state {
            case .changed where chosen && !isFolder(root.appendingPathComponent(entry.path)): restored.append(entry)
            case .untracked:
                if chosen {
                    removed.insert(entry.path)
                } else if entry.isDirectory {
                    // Something inside a folder git does not look into.
                    removed.formUnion(paths.filter { $0.hasPrefix(entry.path + "/") })
                }
            default: break
            }
        }
        // What is inside a folder that goes, goes with it.
        return (restored, removed.filter { path in !removed.contains { path.hasPrefix($0 + "/") } }.sorted())
    }

    /// A real folder, not a link to one.
    private static func isFolder(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeDirectory
    }

    /// Puts an item in the Trash; returns where it is there.
    public static func moveToTrash(_ url: URL) throws -> URL? {
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        return trashed as URL?
    }

    /// Takes `paths` back to the last commit, staged changes included, and
    /// untracked ones away. The files as they are go to the Trash first
    /// (`trash`); if git then fails, or one cannot go there, they are put back.
    public static func discard(
        _ paths: [String], in root: URL, trash: (URL) throws -> URL? = Git.moveToTrash
    ) throws {
        let (restored, removed) = discardable(paths, status: try status(of: root), in: root)
        let fm = FileManager.default
        var moved: [(from: URL, to: URL)] = []
        do {
            for path in restored.map(\.path) + removed {
                let url = root.appendingPathComponent(path)
                // A deleted file has nothing to save.
                guard (try? fm.attributesOfItem(atPath: url.path)) != nil else { continue }
                if let place = try trash(url) { moved.append((url, place)) }
            }
            if !restored.isEmpty {
                // A renamed file comes back under its old name.
                try withPaths(
                    ["restore", "--source=HEAD", "--staged", "--worktree"],
                    restored.flatMap { [$0.path] + ($0.originalPath.map { [$0] } ?? []) }, in: root, timeout: commitTimeout)
            }
        } catch {
            for item in moved where !fm.fileExists(atPath: item.from.path) { try? fm.moveItem(at: item.to, to: item.from) }
            throw error
        }
    }

    // MARK: - Going on with what stopped halfway, or abandoning it

    /// Goes on with a rebase, cherry-pick or revert whose conflicts are
    /// resolved. It may stop again at the next commit.
    public static func resume(
        _ pending: GitPending, in root: URL, cancellation: GitCancellation? = nil
    ) throws -> GitReport {
        try report([pending.rawValue, "--continue"], in: root, cancellation: cancellation)
    }

    /// Goes back to how things were before it began.
    public static func abort(_ pending: GitPending, in root: URL) throws {
        _ = try succeed([pending.rawValue, "--abort"], in: root, timeout: commitTimeout)
    }

    /// Merges a branch into what is checked out. It stops on a conflict.
    public static func merge(_ branch: String, in root: URL, cancellation: GitCancellation? = nil) throws -> GitReport {
        try report(["merge", "--no-edit", try checked(branch)], in: root, cancellation: cancellation)
    }

    /// Makes on the branch checked out a commit with the changes of
    /// `commit`, or one that undoes them (`.revert`).
    public static func replay(
        _ kind: GitPending, commit: String, in root: URL, cancellation: GitCancellation? = nil
    ) throws -> GitReport {
        let before = try status(of: root).pending
        let arguments = [kind.rawValue] + (kind == .revert ? ["--no-edit"] : []) + [commit]
        let result = try report(arguments, in: root, cancellation: cancellation)
        // Changes that are already there leave nothing to commit, and git
        // waiting for an empty commit: what it said is enough.
        if !result.succeeded, before == nil, try status(of: root).pending == kind,
           try conflictedPaths(in: root).isEmpty, try run(["diff", "--cached", "--quiet"], in: root).status == 0 {
            try abort(kind, in: root)
        }
        return result
    }

    // MARK: - Differences

    /// The changes of `paths` (all of them when empty) as a patch: those
    /// in the index when `staged`, otherwise those not yet added to it.
    public static func diff(_ paths: [String], staged: Bool, in root: URL) throws -> String {
        var arguments = ["--literal-pathspecs", "diff", "--no-color", "--no-ext-diff"]
        if staged { arguments.append("--cached") }
        return try succeed(arguments + ["--"] + paths, in: root)
    }

    /// An untracked file as a patch that adds it.
    public static func diffOfUntracked(_ path: String, in root: URL) throws -> String {
        // Comparing with nothing "fails" with 1, as diff does when files differ.
        let result = try run(
            ["diff", "--no-color", "--no-ext-diff", "--no-index", "--", "/dev/null", path], in: root)
        guard result.status == 0 || result.status == 1 else {
            throw GitError.failed(result.errors.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return String(decoding: result.output, as: UTF8.self)
    }

    // MARK: - Making a repository

    /// Makes `directory` a repository. Its first branch is the one the
    /// user's configuration names, or `main`. With `ignoringSystemFiles` a
    /// `.gitignore` that leaves out `.DS_Store` is added, unless the
    /// directory has one already.
    public static func initialize(_ directory: URL, ignoringSystemFiles: Bool = false) throws {
        var arguments = ["init", "-q"]
        if try run(["config", "--get", "init.defaultBranch"], in: directory).status != 0 {
            arguments += ["-b", "main"]
        }
        _ = try succeed(arguments, in: directory)
        let ignore = directory.appendingPathComponent(".gitignore")
        if ignoringSystemFiles, !FileManager.default.fileExists(atPath: ignore.path) {
            try Data(".DS_Store\n".utf8).write(to: ignore)
        }
    }

    /// The folder `git clone` would make for an address: its last part,
    /// without `.git`. `git@host:me/project.git` gives `project`.
    public static func cloneName(for address: String) -> String {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        for suffix in ["/.git", ".git", ".bundle"] where text.hasSuffix(suffix) {
            text.removeLast(suffix.count)
            break
        }
        while text.hasSuffix("/") { text.removeLast() }
        let name = text.split(whereSeparator: { $0 == "/" || $0 == ":" }).last.map(String.init) ?? ""
        return name.isEmpty || name == "." || name == ".." ? "repository" : name
    }

    /// Copies the repository at `address` into a new folder `name` of
    /// `directory`. Git removes what it had made if it fails or is stopped.
    public static func clone(
        _ address: String, into directory: URL, name: String, cancellation: GitCancellation? = nil
    ) throws -> GitReport {
        let folder = try checked(name)
        guard !folder.contains("/") else { throw GitError.failed(L("«%@» non è un nome valido.", folder)) }
        return try report(["clone", "--", try checked(address), folder], in: directory, cancellation: cancellation)
    }

    // MARK: - Remotes

    /// A name or an address typed by the user, given to git as an
    /// argument: it must not be empty, nor read as an option.
    private static func checked(_ value: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-") else {
            throw GitError.failed(L("«%@» non è un nome valido.", trimmed))
        }
        return trimmed
    }

    public static func remotes(in root: URL) throws -> [GitRemote] {
        parseRemotes(try succeed(["remote", "-v"], in: root))
    }

    /// Reads the output of `git remote -v`: `name<TAB>url (fetch)`.
    static func parseRemotes(_ text: String) -> [GitRemote] {
        var names: [String] = []
        var fetch: [String: String] = [:]
        var push: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = String(parts[0])
            if !names.contains(name) { names.append(name) }
            if parts[1].hasSuffix(" (fetch)") { fetch[name] = String(parts[1].dropLast(8)) }
            if parts[1].hasSuffix(" (push)") { push[name] = String(parts[1].dropLast(7)) }
        }
        return names.map { name in
            let url = fetch[name] ?? push[name] ?? ""
            return GitRemote(name: name, url: url, pushURL: push[name].flatMap { $0 == url ? nil : $0 })
        }
    }

    public static func addRemote(_ name: String, url: String, in root: URL) throws {
        _ = try succeed(["remote", "add", try checked(name), try checked(url)], in: root)
    }

    public static func setRemoteURL(_ name: String, url: String, in root: URL) throws {
        _ = try succeed(["remote", "set-url", try checked(name), try checked(url)], in: root)
    }

    public static func removeRemote(_ name: String, in root: URL) throws {
        _ = try succeed(["remote", "remove", try checked(name)], in: root)
    }

    /// Longest a command that talks to a remote may take.
    static let networkTimeout: TimeInterval = 1800

    /// Runs a command whose words are worth showing: git reports what it
    /// fetched or pushed on its error output even when all went well.
    private static func report(
        _ arguments: [String], in root: URL, cancellation: GitCancellation?
    ) throws -> GitReport {
        let result = try run(arguments, in: root, timeout: networkTimeout, cancellation: cancellation)
        let text = (String(decoding: result.output, as: UTF8.self) + result.errors)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return GitReport(
            command: (["git"] + arguments).joined(separator: " "), output: text, succeeded: result.status == 0)
    }

    /// Brings what every remote has, without touching the working tree.
    public static func fetch(in root: URL, cancellation: GitCancellation? = nil) throws -> GitReport {
        try report(["fetch", "--all"], in: root, cancellation: cancellation)
    }

    /// Fetches and brings the branch checked out up to date, the way the
    /// user's configuration says (merge, rebase or fast-forward only).
    public static func pull(in root: URL, cancellation: GitCancellation? = nil) throws -> GitReport {
        try report(["pull", "--no-edit"], in: root, cancellation: cancellation)
    }

    /// Sends the branch checked out to the remote branch it follows. A
    /// branch that follows none is sent to `origin`, or to the only remote
    /// there is, and follows it from then on.
    public static func push(in root: URL, cancellation: GitCancellation? = nil) throws -> GitReport {
        if try run(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"], in: root).status == 0 {
            return try report(["push"], in: root, cancellation: cancellation)
        }
        let branch = try succeed(["symbolic-ref", "--short", "-q", "HEAD"], in: root)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let remote = try defaultRemote(
            in: root, several: L("Il branch non segue un branch remoto e i remote sono più di uno: invialo la prima volta dalla riga di comando."))
        return try report(["push", "-u", remote, branch], in: root, cancellation: cancellation)
    }

    /// Where to send what follows no remote: `origin`, or the only remote
    /// there is. With `several` and none of that name, that is the error.
    private static func defaultRemote(in root: URL, several: String) throws -> String {
        let names = try remotes(in: root).map(\.name)
        if names.contains("origin") { return "origin" }
        guard names.count == 1 else {
            throw GitError.failed(names.isEmpty ? L("Il repository non ha un remote a cui inviare.") : several)
        }
        return names[0]
    }

    // MARK: - Branches

    /// Local branches, then those of the remotes; the pointers of the
    /// remotes to their default branch (`origin/HEAD`) are left out.
    public static func branches(in root: URL) throws -> [GitBranch] {
        let format = ["%(refname)", "%(HEAD)", "%(upstream:short)", "%(symref)"].joined(separator: "%09")
        let text = try succeed(["for-each-ref", "--format=" + format, "refs/heads", "refs/remotes"], in: root)
        return text.split(separator: "\n").compactMap { line -> GitBranch? in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 4, fields[3].isEmpty else { return nil }
            let ref = fields[0]
            let isRemote = ref.hasPrefix("refs/remotes/")
            guard isRemote || ref.hasPrefix("refs/heads/") else { return nil }
            return GitBranch(
                name: String(ref.dropFirst(isRemote ? 13 : 11)), isRemote: isRemote,
                isCurrent: fields[1] == "*", upstream: fields[2].isEmpty ? nil : String(fields[2]))
        }
    }

    /// Checks out a local branch. Git refuses when changes not committed
    /// would be lost.
    public static func switchBranch(_ name: String, in root: URL) throws {
        _ = try succeed(["switch", try checked(name)], in: root)
    }

    /// Makes a local branch that follows a branch of a remote
    /// (`origin/topic` becomes `topic`) and checks it out.
    public static func trackBranch(_ remoteBranch: String, in root: URL) throws {
        _ = try succeed(["switch", "--track", try checked(remoteBranch)], in: root)
    }

    /// Makes a branch from `commit`, or from the one checked out, and
    /// switches to it.
    public static func createBranch(_ name: String, from commit: String? = nil, in root: URL) throws {
        _ = try succeed(["switch", "-c", try checked(name)] + (commit.map { [$0] } ?? []), in: root)
    }

    /// Deletes a local branch. Without `force` git refuses one whose
    /// commits are nowhere else; `isUnmerged` tells that refusal apart.
    public static func deleteBranch(_ name: String, force: Bool = false, in root: URL) throws {
        _ = try succeed(["branch", force ? "-D" : "-d", try checked(name)], in: root)
    }

    /// True for the error of `deleteBranch` on a branch not merged.
    public static func isUnmerged(_ error: Error) -> Bool {
        if case GitError.failed(let message) = error { return message.contains("not fully merged") }
        return false
    }

    // MARK: - Tags

    /// The tags, newest first.
    public static func tags(in root: URL) throws -> [GitTag] {
        try succeed(
            ["for-each-ref", "--sort=-creatordate", "--format=%(refname:strip=2)%09%(creatordate:unix)", "refs/tags"], in: root)
            .split(separator: "\n").map { line in
                let fields = line.split(separator: "\t")
                return GitTag(
                    name: String(fields[0]),
                    date: Date(timeIntervalSince1970: fields.count > 1 ? TimeInterval(fields[1]) ?? 0 : 0))
            }
    }

    /// Gives a name to `commit`, or to the one checked out. With a message
    /// the tag keeps it, with who made it and when.
    public static func createTag(_ name: String, message: String, at commit: String? = nil, in root: URL) throws {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try succeed(
            ["tag"] + (trimmed.isEmpty ? [] : ["-a", "-m", trimmed]) + [try checked(name)] + (commit.map { [$0] } ?? []),
            in: root)
    }

    /// Deletes a tag of this repository, not those of the remotes.
    public static func deleteTag(_ name: String, in root: URL) throws {
        _ = try succeed(["tag", "-d", try checked(name)], in: root)
    }

    /// Sends a tag to `origin`, or to the only remote there is.
    public static func pushTag(_ name: String, in root: URL, cancellation: GitCancellation? = nil) throws -> GitReport {
        let remote = try defaultRemote(
            in: root, several: L("I remote sono più di uno e nessuno si chiama origin: invia il tag dalla riga di comando."))
        return try report(["push", remote, "refs/tags/" + (try checked(name))], in: root, cancellation: cancellation)
    }

    // MARK: - Working trees

    /// The working trees of the repository, the main one first.
    public static func worktrees(in root: URL) throws -> [GitWorktree] {
        parseWorktrees(try succeed(["worktree", "list", "--porcelain"], in: root))
    }

    /// Reads `git worktree list --porcelain`: one block of lines for each
    /// working tree, blocks separated by an empty line.
    static func parseWorktrees(_ text: String) -> [GitWorktree] {
        var trees: [GitWorktree] = []
        for block in text.components(separatedBy: "\n\n") {
            var path: String?, head: String?, branch: String?
            var bare = false, locked = false, prunable = false
            for line in block.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
                let value = parts.count > 1 ? parts[1] : ""
                switch parts.first {
                case "worktree": path = value
                case "HEAD": head = value
                case "branch": branch = value.hasPrefix("refs/heads/") ? String(value.dropFirst(11)) : value
                case "bare": bare = true
                case "locked": locked = true
                case "prunable": prunable = true
                default: break
                }
            }
            guard let path else { continue }
            trees.append(GitWorktree(
                path: URL(fileURLWithPath: path, isDirectory: true), head: head, branch: branch,
                isMain: trees.isEmpty, isBare: bare, isLocked: locked, isPrunable: prunable))
        }
        return trees
    }

    /// Adds a working tree in `path` with `branch` checked out: a new
    /// branch from the commit checked out here when `createBranch`, else a
    /// branch that is not checked out anywhere yet.
    public static func addWorktree(at path: URL, branch: String, createBranch: Bool, in root: URL) throws {
        let name = try checked(branch)
        let arguments = createBranch
            ? ["worktree", "add", "-b", name, "--", path.path]
            : ["worktree", "add", "--", path.path, name]
        _ = try succeed(arguments, in: root)
    }

    /// Removes a working tree and its folder. Without `force` git refuses
    /// one with changes not committed or files it does not know;
    /// `isDirtyWorktree` tells that refusal apart.
    public static func removeWorktree(_ path: URL, force: Bool = false, in root: URL) throws {
        _ = try succeed(["worktree", "remove"] + (force ? ["--force"] : []) + ["--", path.path], in: root)
    }

    /// True for the error of `removeWorktree` on a working tree with changes.
    public static func isDirtyWorktree(_ error: Error) -> Bool {
        if case GitError.failed(let message) = error {
            return message.contains("modified or untracked files") || message.contains("use --force")
        }
        return false
    }

    /// Forgets the working trees whose folder is gone.
    public static func pruneWorktrees(in root: URL) throws {
        _ = try succeed(["worktree", "prune"], in: root)
    }

    /// Where a new working tree for `branch` goes by default: beside the
    /// repository, named after it and the branch (`Bifora-topic`).
    public static func suggestedWorktreePath(for branch: String, beside root: URL) -> URL {
        let safe = branch.map { $0 == "/" || $0 == ":" || $0 == " " ? "-" : $0 }
        return root.deletingLastPathComponent()
            .appendingPathComponent(root.lastPathComponent + "-" + String(safe), isDirectory: true)
    }

    // MARK: - Stash

    public static func stashes(in root: URL) throws -> [GitStash] {
        let text = try succeed(["stash", "list", "-z", "--format=%gd%x1f%gs%x1f%at"], in: root)
        return text.split(separator: "\0").compactMap { record -> GitStash? in
            let fields = record.split(separator: "\u{1F}", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3, let seconds = TimeInterval(fields[2]) else { return nil }
            return GitStash(
                name: String(fields[0]), message: String(fields[1]), date: Date(timeIntervalSince1970: seconds))
        }
    }

    /// Puts every change aside, new files included, and leaves the
    /// working tree as the last commit.
    public static func stash(message: String, in root: URL) throws {
        var arguments = ["stash", "push", "--include-untracked"]
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { arguments += ["-m", trimmed] }
        _ = try succeed(arguments, in: root)
    }

    /// Puts aside only the changes of `paths` (a folder stands for what is
    /// inside); what is staged elsewhere stays staged.
    ///
    /// Git alone would copy into the stash everything staged, whatever the
    /// paths, and stop halfway on a staged deletion or rename: the index is
    /// emptied of changes first, and put back as it was after.
    public static func stash(_ paths: [String], message: String, in root: URL) throws {
        let (restored, removed) = discardable(paths, status: try status(of: root), in: root)
        let tracked = restored.flatMap { [$0.path] + ($0.originalPath.map { [$0] } ?? []) }
        let chosen = tracked + removed
        guard !chosen.isEmpty else { throw GitError.failed(L("Non ci sono modifiche da mettere da parte.")) }
        let place = try succeed(["rev-parse", "--git-path", "index"], in: root).trimmingCharacters(in: .newlines)
        let index = URL(fileURLWithPath: place, relativeTo: URL(fileURLWithPath: root.path, isDirectory: true))
        let saved = try Data(contentsOf: index)
        func latest() throws -> Data { try run(["rev-parse", "-q", "--verify", "refs/stash"], in: root).output }
        let before = try latest()
        do {
            _ = try succeed(["restore", "--staged", "."], in: root)
            var command = ["stash", "push", "--include-untracked"]
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { command += ["-m", trimmed] }
            try withPaths(command, chosen, in: root, timeout: commitTimeout)
            // Git is content with nothing to do, as when only the index differs.
            guard try latest() != before else { throw GitError.failed(L("Non ci sono modifiche da mettere da parte.")) }
        } catch {
            try saved.write(to: index, options: .atomic)
            throw error
        }
        try saved.write(to: index, options: .atomic)
        try unstage(tracked, in: root)
    }

    /// Brings the changes of a stash back. With `keep` the stash stays;
    /// otherwise it is dropped, unless bringing it back met a conflict.
    public static func applyStash(_ name: String, keep: Bool, in root: URL) throws {
        _ = try succeed(["stash", keep ? "apply" : "pop", try checked(name)], in: root)
    }

    /// Throws a stash away, with the changes in it.
    public static func dropStash(_ name: String, in root: URL) throws {
        _ = try succeed(["stash", "drop", try checked(name)], in: root)
    }

    /// The changes of a stash as a patch.
    public static func showStash(_ name: String, in root: URL) throws -> String {
        try succeed(
            ["stash", "show", "-p", "--include-untracked", "--no-color", "--no-ext-diff", try checked(name)],
            in: root)
    }

    // MARK: - History

    /// Longest the export of a commit may take.
    static let exportTimeout: TimeInterval = 600

    private static let logFormat = ["%H", "%h", "%an", "%at", "%D", "%s"].joined(separator: "%x1f")

    /// The commits that lead to `ref`, or to what is checked out, newest
    /// first, `limit` at most. With `paths` only those that touched them; `follow` goes
    /// on through the renames of a single file.
    public static func log(
        _ paths: [String] = [], of ref: String? = nil, follow: Bool = false, limit: Int, in root: URL
    ) throws -> [GitCommit] {
        var arguments = ["--literal-pathspecs", "log", "-z", "--format=" + logFormat, "-n", String(limit)]
        if follow, paths.count == 1 { arguments.append("--follow") }
        if let ref { arguments.append(try checked(ref)) }
        let result = try run(arguments + ["--"] + paths, in: root)
        guard result.status == 0 else {
            // A repository with no commits has no history: not an error.
            if ref == nil, try run(["rev-parse", "--verify", "-q", "HEAD"], in: root).status != 0 { return [] }
            throw GitError.failed(result.errors.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return parseLog(result.output)
    }

    /// The commit a name stands for: a branch, a tag, `HEAD~3`, a hash.
    public static func commit(named ref: String, in root: URL) throws -> GitCommit {
        let result = try run(["log", "-1", "-z", "--format=" + logFormat, ref, "--"], in: root)
        guard result.status == 0, let commit = parseLog(result.output).first else {
            throw GitError.failed(L("«%@» non è un branch, un tag o un commit di questo repository.", ref))
        }
        return commit
    }

    /// What differs between `ref` and the files as they are now, under
    /// `folder` (a path of the repository, empty for all of it): files
    /// changed, added (also those git does not track yet) and removed.
    public static func changes(since ref: String, under folder: String, in root: URL) throws -> [(change: GitChange, path: String)] {
        let pathspec = folder.isEmpty ? "." : folder
        let diff = try run(["--literal-pathspecs", "diff", "-z", "--name-status", "--no-renames", ref, "--", pathspec], in: root)
        guard diff.status == 0 else { throw GitError.failed(diff.errors.trimmingCharacters(in: .whitespacesAndNewlines)) }
        var changes: [(change: GitChange, path: String)] = []
        let fields = String(decoding: diff.output, as: UTF8.self).split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        var index = 0
        while index + 1 < fields.count {
            let state: GitChange
            switch fields[index].first {
            case "A": state = .added
            case "D": state = .deleted
            default: state = .modified
            }
            changes.append((state, fields[index + 1]))
            index += 2
        }
        let untracked = try run(["--literal-pathspecs", "ls-files", "-z", "--others", "--exclude-standard", "--", pathspec], in: root)
        if untracked.status == 0 {
            for path in String(decoding: untracked.output, as: UTF8.self).split(separator: "\0").map(String.init)
            where !changes.contains(where: { $0.path == path }) {
                changes.append((.added, path))
            }
        }
        return changes.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// A file as it is in `ref`; nil when it is not there.
    public static func contents(of path: String, at ref: String, in root: URL) throws -> Data? {
        let result = try run(["show", ref + ":" + path], in: root)
        return result.status == 0 ? result.output : nil
    }

    /// Who last changed each line of a file, as it is on disk now.
    public static func blame(_ path: String, in root: URL) throws -> [GitBlameLine] {
        let result = try run(["blame", "--porcelain", "--", path], in: root)
        guard result.status == 0 else {
            throw GitError.failed(result.errors.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard !TextSniffer.isBinary(result.output.prefix(TextSniffer.sampleSize)) else {
            throw GitError.failed(L("«%@» non è un file di testo.", (path as NSString).lastPathComponent))
        }
        return parseBlame(result.output)
    }

    /// Reads the output of `git blame --porcelain`: for each line of the file
    /// the hash, what git knows of the commit the first time it is named, then
    /// the line after a tab.
    static func parseBlame(_ data: Data) -> [GitBlameLine] {
        var lines: [GitBlameLine] = []
        var commits: [String: GitCommit] = [:]
        var hash: String?
        var fields: [String: String] = [:]
        // Split as bytes: in a String, CR LF is one character.
        for raw in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            guard let current = hash else {
                hash = String(decoding: raw.prefix { $0 != 0x20 }, as: UTF8.self)
                continue
            }
            guard raw.first == 0x09 else {
                let field = String(decoding: raw, as: UTF8.self).split(separator: " ", maxSplits: 1)
                if field.count == 2 { fields[String(field[0])] = String(field[1]) }
                continue
            }
            if commits[current] == nil, current.contains(where: { $0 != "0" }) {
                commits[current] = GitCommit(
                    hash: current, shortHash: String(current.prefix(8)), subject: fields["summary"] ?? "",
                    author: fields["author"] ?? "",
                    date: Date(timeIntervalSince1970: fields["author-time"].flatMap(TimeInterval.init) ?? 0), refs: [])
            }
            let text = raw.last == 0x0D ? raw.dropFirst().dropLast() : raw.dropFirst()
            lines.append(GitBlameLine(commit: commits[current], text: String(decoding: text, as: UTF8.self)))
            hash = nil
            fields = [:]
        }
        return lines
    }

    // MARK: - On the site of the remote

    /// The page of a repository on the site its remote is on, from the
    /// address git uses: `git@host:owner/name.git`, `ssh://`, `https://`. Nil
    /// for a folder of a disk and for a host that is only a name in the
    /// configuration of ssh. A user name or a token in it is left out.
    static func site(of address: String) -> URLComponents? {
        var page = URLComponents()
        page.scheme = "https"
        var path: String
        if address.contains("://") {
            guard let parts = URLComponents(string: address), let scheme = parts.scheme?.lowercased(),
                  let host = parts.host, !host.isEmpty else { return nil }
            switch scheme {
            case "http", "https":
                page.scheme = scheme
                page.port = parts.port
            case "ssh", "git", "git+ssh", "ssh+git": guard host.contains(".") else { return nil }
            default: return nil
            }
            page.host = host
            path = parts.path
        } else {
            // A slash before the colon makes it the path of a folder.
            guard let colon = address.firstIndex(of: ":"), !address[..<colon].contains("/") else { return nil }
            let host = address[..<colon].split(separator: "@").last.map(String.init) ?? ""
            guard host.contains("."), host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") })
            else { return nil }
            page.host = host
            path = String(address[address.index(after: colon)...])
        }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix(".git") { path.removeLast(4) }
        guard !path.isEmpty else { return nil }
        page.path = "/" + path
        return page
    }

    /// What a page of the site shows.
    enum SitePage {
        case home
        case commit(String)
        /// The files of a branch or of a commit; an empty path is the root.
        case files(ref: String, isBranch: Bool, path: String, isFolder: Bool)
    }

    /// The address of a page. Sites are told by their name: one that is none
    /// of these is taken to be like GitHub.
    static func url(_ page: SitePage, on site: URLComponents) -> URL? {
        var site = site
        let host = site.host?.lowercased() ?? ""
        let isGitLab = host.contains("gitlab")
        let isBitbucket = host == "bitbucket.org"
        let isGitea = ["codeberg", "gitea", "forgejo"].contains { host.contains($0) }
        switch page {
        case .home: break
        case .commit(let hash):
            site.path += (isGitLab ? "/-/commit/" : isBitbucket ? "/commits/" : "/commit/") + hash
        case .files(let ref, let isBranch, let path, let isFolder):
            let kind = isFolder ? "tree" : "blob"
            site.path += isGitLab ? "/-/\(kind)/" : isBitbucket ? "/src/" : isGitea ? (isBranch ? "/src/branch/" : "/src/commit/") : "/\(kind)/"
            site.path += ref + (path.isEmpty ? "" : "/" + path)
        }
        return site.url
    }

    /// Where a file or folder (empty for the whole repository), or a commit,
    /// is seen on the site of the remote: on the branch followed, or else in
    /// the commit checked out. An error when the remote does not have it, as
    /// far as the last fetch or push knows.
    public static func webPage(path: String = "", commit: String? = nil, in root: URL) throws -> URL {
        let sites = try remotes(in: root)
        guard !sites.isEmpty else { throw GitError.failed(L("Il repository non ha remote.")) }
        func page(_ page: SitePage, _ remote: GitRemote) throws -> URL {
            guard let url = site(of: remote.url).flatMap({ url(page, on: $0) }) else {
                throw GitError.failed(L("Il remote «%@» non è su un sito che si possa aprire.", remote.name))
            }
            return url
        }
        /// What is at `path` in `ref`: whether it is a folder, nil when nothing is.
        func isFolder(in ref: String) throws -> Bool? {
            if path.isEmpty { return try run(["rev-parse", "-q", "--verify", ref + "^{commit}"], in: root).status == 0 ? true : nil }
            let entry = try run(["--literal-pathspecs", "ls-tree", ref, "--", path], in: root)
            guard entry.status == 0, !entry.output.isEmpty else { return nil }
            return !entry.output.starts(with: Data("100".utf8)) && !entry.output.starts(with: Data("120".utf8))
        }

        // The branch followed: the remote, the branch there, the one here that mirrors it.
        let head = try run(["symbolic-ref", "-q", "HEAD"], in: root)
        var followed: [String] = []
        if head.status == 0 {
            let branch = String(decoding: head.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            followed = try succeed(
                ["for-each-ref", "--format=%(upstream:remotename)%09%(upstream:remoteref)%09%(upstream)", branch], in: root)
                .trimmingCharacters(in: .newlines).components(separatedBy: "\t")
        }
        if commit == nil, followed.count == 3, followed[1].hasPrefix("refs/heads/"),
           let remote = sites.first(where: { $0.name == followed[0] }), let folder = try isFolder(in: followed[2]) {
            return try page(.files(ref: String(followed[1].dropFirst(11)), isBranch: true, path: path, isFolder: folder), remote)
        }

        let ordered = sites.filter { $0.name == followed.first } + sites.filter { $0.name == "origin" } + sites
        let hash = try commit ?? String(decoding: run(["rev-parse", "-q", "--verify", "HEAD"], in: root).output, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !hash.isEmpty, let folder = try commit == nil ? isFolder(in: hash) : true,
           let remote = try ordered.first(where: {
               !(try succeed(["for-each-ref", "--count=1", "--contains", hash, "refs/remotes/\($0.name)/"], in: root)).isEmpty
           }) {
            return try page(commit == nil ? .files(ref: hash, isBranch: false, path: path, isFolder: folder) : .commit(hash), remote)
        }
        guard commit == nil, path.isEmpty else {
            throw GitError.failed(L("«%@» non è ancora sul remote: prima va inviato con Push.",
                                    commit.map { String($0.prefix(8)) } ?? (path as NSString).lastPathComponent))
        }
        return try page(.home, ordered[0])
    }

    /// Reads the output of `git log -z` in `logFormat`.
    static func parseLog(_ data: Data) -> [GitCommit] {
        String(decoding: data, as: UTF8.self)
            .split(separator: "\0", omittingEmptySubsequences: true)
            .compactMap { record -> GitCommit? in
                let fields = record.split(separator: "\u{1F}", maxSplits: 5, omittingEmptySubsequences: false)
                guard fields.count == 6, let seconds = TimeInterval(fields[3]) else { return nil }
                return GitCommit(
                    hash: String(fields[0]), shortHash: String(fields[1]), subject: String(fields[5]),
                    author: String(fields[2]), date: Date(timeIntervalSince1970: seconds),
                    refs: fields[4].isEmpty ? [] : fields[4].components(separatedBy: ", "))
            }
    }

    /// Writes the files of a commit, as they were, into a tar archive.
    /// Files the repository marks `export-ignore` are left out.
    public static func export(_ commit: String, to archive: URL, in root: URL) throws {
        // Written beside and renamed, so that a half-written archive is
        // never taken for the commit.
        let partial = archive.appendingPathExtension("partial")
        defer { try? FileManager.default.removeItem(at: partial) }
        _ = try succeed(
            ["archive", "--format=tar", "-o", partial.path, commit], in: root, timeout: exportTimeout)
        _ = try? FileManager.default.removeItem(at: archive)
        try FileManager.default.moveItem(at: partial, to: archive)
    }

    /// A commit as git shows it: author, date, message and its changes as
    /// a patch, limited to `paths` when given.
    public static func show(_ commit: String, paths: [String] = [], in root: URL) throws -> String {
        try succeed(
            ["--literal-pathspecs", "show", "--no-color", "--no-ext-diff", "--format=medium", "--date=iso",
             commit, "--"] + paths,
            in: root)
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
