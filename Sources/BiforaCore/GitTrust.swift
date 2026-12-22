import Foundation

/// The commands a repository would have git run. A repository that came in a
/// zip or on a stick brings its `.git/config`, and `safe.directory` does not
/// stop it: its files are the user's. `Git.run` asks here before every
/// command, so that nothing that uses git can forget to.
extension Git {
    /// Whether the user accepted `settings` (a line each) for the repository
    /// at `root`. The app sets it once, before the first use of git.
    nonisolated(unsafe) public static var trusts: @Sendable (_ root: String, _ settings: String) -> Bool = { _, _ in false }

    static func requireTrust(in directory: URL) throws {
        let root = locate(directory)?.root ?? directory
        var risky = try riskyConfiguration(of: root)
        // A folder inside may itself be a bare repository, which git prefers.
        if root.path != directory.path {
            risky += try riskyConfiguration(of: directory).filter { !risky.contains($0) }
        }
        guard risky.isEmpty || trusts(root.path, risky.joined(separator: "\n")) else {
            throw GitError.untrusted(root: root, settings: risky)
        }
    }

    /// The settings of the repository's own configuration, and of its
    /// submodules', that make git run a command, as `key=value` lines (with
    /// the folder first for a submodule); empty when there are none, and
    /// outside a repository. Read again only when a file they come from changed.
    static func riskyConfiguration(of root: URL) throws -> [String] {
        if let known = TrustCache.shared.settings(of: root.path) { return known }
        var inspection = TrustInspection()
        try inspection.visit(root, name: "")
        TrustCache.shared.keep(inspection, for: root.path)
        return inspection.risky
    }

    /// Whether a setting names a command that git would run for something
    /// Bifora does. Hooks are not here: they run for what the user does, as
    /// in a terminal.
    static func runsCommand(_ key: String, _ value: String) -> Bool {
        let parts = key.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, !value.isEmpty, let name = parts.last else { return false }
        let named = parts.count >= 3
        switch parts[0] {
        case "core":
            // A boolean asks for the daemon of git itself; anything else is a command.
            if name == "fsmonitor" {
                return !["true", "false", "yes", "no", "on", "off"].contains(value.lowercased()) && Int32(value) == nil
            }
            // Not only for a fetch: in a partial clone, reading the state fetches what is missing.
            return ["sshcommand", "gitproxy", "askpass", "alternaterefscommand"].contains(name)
        case "filter": return named && ["clean", "smudge", "process"].contains(name)
        case "diff": return named ? ["textconv", "command"].contains(name) : name == "external"
        case "merge": return named && name == "driver"
        // The history runs it, with log.showSignature.
        case "gpg": return ["program", "defaultkeycommand"].contains(name)
        case "credential": return name == "helper"
        case "remote": return named && ["uploadpack", "receivepack", "vcs"].contains(name)
        // They let the address of a remote be a command (ext::).
        case "protocol": return ["protocol.allow", "protocol.ext.allow"].contains(key.lowercased()) && value.lowercased() != "never"
        case "submodule": return named && name == "update" && value.hasPrefix("!")
        case "sequence": return name == "editor"
        default: return false
        }
    }
}

/// One reading of the configuration of a repository and of its submodules.
private struct TrustInspection {
    private(set) var risky: [String] = []
    /// The files the answer depends on, as they were before reading them.
    private(set) var stamps: [String: FileStamp?] = [:]
    /// False when it also depends on files not in `stamps`.
    private(set) var isComplete = true
    private var seen = Set<[String]>()

    mutating func visit(_ directory: URL, name: String) throws {
        stamp(directory.path + "/.git")
        // Nothing here reads more than the configuration and the index.
        func ask(_ arguments: String...) throws -> Git.ToolResult {
            try Git.launch(["-c", "core.fsmonitor=false"] + arguments, in: directory, extra: ["GIT_NO_LAZY_FETCH": "1"])
        }
        func path(_ option: String) throws -> String? {
            let result = try ask("rev-parse", "--path-format=absolute", option)
            return result.status == 0 ? String(String(decoding: result.output, as: UTF8.self).dropLast()) : nil
        }
        // Not a repository, or one that git refuses: it has nothing to run.
        guard let own = try path("--git-dir"), let common = try path("--git-common-dir") else { return isComplete = false }
        let top = try path("--show-toplevel")
        guard seen.insert([own, top ?? ""]).inserted else { return }
        for file in [own + "/index", own + "/commondir", own + "/config.worktree", common + "/config"] { stamp(file) }

        let list = try ask("config", "--list", "--show-scope", "-z")
        guard list.status == 0 else { throw GitError.failed(list.errors) }
        // Records ended by NUL, in pairs: the scope, then "key\nvalue".
        let fields = String(decoding: list.output, as: UTF8.self).split(separator: "\0", omittingEmptySubsequences: false)
        for index in stride(from: 0, to: fields.count - 1, by: 2)
        // What the user set in ~/.gitconfig (git-lfs, for one) is theirs.
        where ["local", "worktree"].contains(fields[index]) {
            let entry = fields[index + 1].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(entry[0]), value = entry.count > 1 ? String(entry[1]) : ""
            if key.hasPrefix("include") { isComplete = false }
            if Git.runsCommand(key, value) { risky.append((name.isEmpty ? "" : name + ": ") + key + "=" + value) }
        }

        // A bare repository has no submodules.
        guard let top else { return }
        // From the index, as git does: `git submodule` stops at one that is not in .gitmodules.
        let index = try ask("ls-files", "--stage", "-z")
        guard index.status == 0 else { throw GitError.failed(index.errors) }
        for record in index.output.split(separator: 0) where record.starts(with: Data("160000 ".utf8)) {
            guard let tab = record.firstIndex(of: UInt8(ascii: "\t")) else { continue }
            let path = String(decoding: record[record.index(after: tab)...], as: UTF8.self)
            let folder = URL(fileURLWithPath: top + "/" + path, isDirectory: true)
            stamp(folder.path + "/.git")
            // Without .git it is not checked out, and git does not enter it.
            guard FileManager.default.fileExists(atPath: folder.path + "/.git") else { continue }
            try visit(folder, name: name.isEmpty ? path : name + "/" + path)
        }
    }

    private mutating func stamp(_ path: String) {
        if stamps[path] == nil { stamps.updateValue(FileStamp(path), forKey: path) }
    }
}

/// What changes in a file when it is written or replaced.
private struct FileStamp: Equatable {
    let inode: UInt64, size: Int64, seconds: Int, nanoseconds: Int

    init?(_ path: String) {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        (inode, size) = (UInt64(st.st_ino), Int64(st.st_size))
        (seconds, nanoseconds) = (st.st_ctimespec.tv_sec, st.st_ctimespec.tv_nsec)
    }
}

/// The last reading of each repository.
private final class TrustCache: @unchecked Sendable {
    static let shared = TrustCache()
    private let lock = NSLock()
    private var known: [String: TrustInspection] = [:]

    func settings(of root: String) -> [String]? {
        guard let inspection = lock.withLock({ known[root] }),
              inspection.stamps.allSatisfy({ FileStamp($0.key) == $0.value }) else { return nil }
        return inspection.risky
    }

    func keep(_ inspection: TrustInspection, for root: String) {
        lock.withLock { known[root] = inspection.isComplete ? inspection : nil }
    }
}
