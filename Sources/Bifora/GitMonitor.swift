import AppKit
import BiforaCore

/// Keeps the git state of one repository up to date for the panels that
/// show a folder inside it. Panels and tabs in the same repository share
/// one monitor, so `git status` runs once for all of them.
@MainActor
final class GitRepositoryMonitor {
    /// Posted, with the monitor as object, when `status` has changed.
    static let didChange = Notification.Name("Bifora.GitStatusDidChange")

    private struct Weak {
        weak var monitor: GitRepositoryMonitor?
    }

    /// The monitors in use, by root path. They live as long as a panel
    /// holds them.
    private static var monitors: [String: Weak] = [:]

    static func monitor(for location: GitLocation) -> GitRepositoryMonitor {
        let key = location.root.path
        if let existing = monitors[key]?.monitor { return existing }
        monitors = monitors.filter { $0.value.monitor != nil }
        let monitor = GitRepositoryMonitor(location)
        monitors[key] = Weak(monitor: monitor)
        return monitor
    }

    let root: URL
    /// The last state read; nil until the first answer, and when git fails.
    private(set) var status: GitStatus?
    /// The same, arranged for looking up the state of a path.
    private(set) var index: GitStateIndex?

    private var events: FileEventStream?
    private var running = false
    private var scheduled = false
    /// A change arrived while git was running: run again when it ends.
    private var stale = false
    private var answered = false
    private var earliestNextRun = Date.distantPast
    /// Whether the configuration has been checked for commands it would run.
    private var trusted = false
    /// The user did not trust it: git is not run for this repository.
    private var refused = false
    /// Real paths of the ignored folders, each ending with a slash.
    private var ignoredFolders: [String] = []
    private let realRoot: String

    private init(_ location: GitLocation) {
        root = location.root
        realRoot = Self.realPath(location.root.path)
        // The index and HEAD of a linked working tree are kept elsewhere.
        var watched = [location.root.path]
        let gitDirectory = Self.realPath(location.gitDirectory.path)
        if !gitDirectory.hasPrefix(realRoot + "/") { watched.append(gitDirectory) }
        events = FileEventStream(paths: watched) { [weak self] paths in
            self?.filesChanged(paths)
        }
        refresh()
    }

    private static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Reads the state again, soon. Requests that arrive together, or while
    /// git is running, become one run.
    func refresh() {
        if running {
            stale = true
            return
        }
        guard !scheduled else { return }
        scheduled = true
        let delay = max(0, earliestNextRun.timeIntervalSinceNow)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.run()
        }
    }

    private func filesChanged(_ paths: [String]) {
        // Build products and dependencies change all the time and cannot
        // change the state: nothing to read again for them.
        let onlyIgnored = !ignoredFolders.isEmpty && paths.allSatisfy { path in
            let folder = path.hasSuffix("/") ? path : path + "/"
            return ignoredFolders.contains { folder.hasPrefix($0) }
        }
        if !onlyIgnored { refresh() }
    }

    private func run() {
        scheduled = false
        guard !refused else { return }
        running = true
        let root = root
        let checks = !trusted
        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if checks {
                let risky = Git.riskyConfiguration(of: root)
                guard risky.isEmpty else {
                    DispatchQueue.main.async { self?.decide(risky) }
                    return
                }
            }
            let status = try? Git.status(of: root)
            let duration = Date().timeIntervalSince(started)
            DispatchQueue.main.async {
                self?.finished(status, duration: duration)
            }
        }
    }

    /// The configuration runs commands: they run only if the user trusts
    /// them, once for the same settings.
    private func decide(_ risky: [String]) {
        running = false
        stale = false
        let settings = risky.joined(separator: "\n")
        let lines = risky.map { $0.count > 200 ? String($0.prefix(200)) + "…" : $0 }.joined(separator: "\n")
        if Preferences.shared.trustedGitRepositories[root.path] == settings
            || Prompt.confirm(
                title: L("Il repository «%@» fa eseguire dei comandi", root.lastPathComponent),
                message: L("La sua configurazione fa eseguire a git questi comandi anche solo per leggerne lo stato:\n\n%@\n\nSe il repository non viene da una fonte di cui ti fidi, chi l'ha preparato può usarli per eseguire programmi sul tuo Mac. Senza fiducia, Bifora non mostra lo stato git di questo repository.", lines),
                okTitle: L("Fidati e mostra lo stato"), scriptable: true) {
            Preferences.shared.trustedGitRepositories[root.path] = settings
            trusted = true
            refresh()
        } else {
            refused = true
        }
    }

    private func finished(_ new: GitStatus?, duration: TimeInterval) {
        trusted = true
        running = false
        // A slow repository is read less often, so that git never takes
        // more than a fraction of the time.
        earliestNextRun = Date().addingTimeInterval(min(30, max(0.2, duration * 4)))
        if new != status || !answered {
            answered = true
            status = new
            index = new.map(GitStateIndex.init)
            ignoredFolders = (new?.entries ?? [])
                .filter { $0.state == .ignored && $0.isDirectory }
                .map { realRoot + "/" + $0.path + "/" }
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
        if stale {
            stale = false
            refresh()
        }
    }
}

/// Calls `onChange` on the main queue with the folders in which something
/// changed, anywhere below `paths`.
final class FileEventStream {
    private var stream: FSEventStreamRef?
    private let onChange: ([String]) -> Void

    init?(paths: [String], onChange: @escaping ([String]) -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, eventPaths, _, _ in
            guard let info else { return }
            let stream = Unmanaged<FileEventStream>.fromOpaque(info).takeUnretainedValue()
            let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            stream.onChange(paths)
        }
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer))
        else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

/// How the git state is written in the panels.
@MainActor
enum GitText {
    private static var stagedColor: NSColor { AppTheme.shared.color(.gitStaged) }
    private static var unstagedColor: NSColor { AppTheme.shared.color(.gitUnstaged) }
    private static var conflictColor: NSColor { AppTheme.shared.color(.gitConflict) }

    /// The mark in the Git column: the letters of `git status`, green for
    /// what is staged and orange for what is not; a dot for a folder with
    /// changes inside.
    static func badge(_ state: GitRowState?) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        func piece(_ text: String, _ color: NSColor) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: color,
                .paragraphStyle: paragraph,
            ])
        }
        switch state {
        case .entry(.changed(let staged, let unstaged)):
            let text = NSMutableAttributedString()
            if let staged { text.append(piece(String(staged.rawValue), stagedColor)) }
            if let unstaged { text.append(piece(String(unstaged.rawValue), unstagedColor)) }
            return text
        case .entry(.conflicted): return piece("U", conflictColor)
        case .entry(.untracked): return piece("?", unstagedColor)
        case .folder(let changes):
            let color = changes.contains(.conflicted) ? conflictColor
                : changes.contains(.unstaged) ? unstagedColor : stagedColor
            return piece("●", color)
        case .entry(.ignored), nil: return NSAttributedString()
        }
    }

    /// The same in words, for the tooltip of the mark.
    static func description(_ state: GitRowState) -> String {
        switch state {
        case .entry(.changed(let staged, let unstaged)):
            var parts: [String] = []
            if let staged { parts.append(L("In stage: %@", name(staged))) }
            if let unstaged { parts.append(L("Non in stage: %@", name(unstaged))) }
            return parts.joined(separator: " · ")
        case .entry(.conflicted): return L("In conflitto")
        case .entry(.untracked): return L("Non tracciato")
        case .entry(.ignored): return L("Ignorato da git")
        case .folder(let changes):
            if changes.contains(.conflicted) { return L("Contiene conflitti") }
            if changes == .staged { return L("Contiene modifiche in stage") }
            if changes == .unstaged { return L("Contiene modifiche non in stage") }
            return L("Contiene modifiche in stage e non in stage")
        }
    }

    private static func name(_ change: GitChange) -> String {
        switch change {
        case .modified: return L("modificato")
        case .typeChanged: return L("tipo cambiato")
        case .added: return L("aggiunto")
        case .deleted: return L("eliminato")
        case .renamed: return L("rinominato")
        case .copied: return L("copiato")
        }
    }

    /// The branch as shown in the header of a panel: its name, the commits
    /// to push and to pull, how many paths have changed.
    static func summary(_ status: GitStatus) -> String {
        var text = status.branch ?? "(\(status.commit?.prefix(7) ?? "HEAD"))"
        if status.ahead > 0 { text += " ↑\(status.ahead)" }
        if status.behind > 0 { text += " ↓\(status.behind)" }
        let changes = status.changeCount
        if changes > 0 { text += " ●\(changes)" }
        return text
    }

    /// The menu items that go on with what git stopped halfway, or
    /// abandon it; they name it while there is one, with a capital in English.
    static func continueTitle(_ pending: GitPending?) -> String {
        guard let pending else { return L("Continua ciò che si è interrotto") }
        // A merge goes on with the dialog of its commit.
        return L("Continua il %1$@", pending.rawValue, pending.rawValue.capitalized) + (pending == .merge ? "…" : "")
    }

    static func abortTitle(_ pending: GitPending?) -> String {
        pending.map { L("Abbandona il %1$@…", $0.rawValue, $0.rawValue.capitalized) } ?? L("Abbandona ciò che si è interrotto…")
    }

    /// The same in words, for the tooltip of the header.
    static func details(_ status: GitStatus, root: URL) -> String {
        var lines = [L("Repository: %@", (root.path as NSString).abbreviatingWithTildeInPath)]
        if let branch = status.branch {
            lines.append(L("Branch: %@", branch))
        } else if let commit = status.commit {
            lines.append(L("Nessun branch: commit %@", String(commit.prefix(7))))
        }
        if status.commit == nil { lines.append(L("Nessun commit")) }
        if let upstream = status.upstream {
            lines.append(L("Segue %@: %d da inviare, %d da ricevere", upstream, status.ahead, status.behind))
        } else if status.branch != nil {
            lines.append(L("Non segue un branch remoto"))
        }
        lines.append(L("File modificati: %d", status.changeCount))
        return lines.joined(separator: "\n")
    }
}
