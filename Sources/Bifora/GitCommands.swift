import AppKit
import BiforaCore

/// The commands of the Git menu. They apply to the repository the active
/// panel is in, and to its marked files or the one under the cursor.
extension MainWindowController {
    /// Whether a git command makes sense right now: never outside a
    /// repository, which is how the menu and the toolbar tell where they are.
    func canPerformGit(_ action: Selector?) -> Bool {
        guard !gitBusy, let status = active.gitStatus else { return false }
        switch action {
        case #selector(gitStage(_:)), #selector(gitUnstage(_:)), #selector(gitIgnore(_:)):
            return !active.gitTargets().isEmpty
        case #selector(gitStageAll(_:)), #selector(gitStashPush(_:)):
            return status.changeCount > 0
        case #selector(gitDiscard(_:)):
            return hasChangedTargets
        case #selector(gitStashChosen(_:)):
            return hasChangedTargets && status.pending == nil
        case #selector(gitBlame(_:)):
            return blameTarget != nil
        case #selector(gitOpenOnSite(_:)):
            return active.gitTargets().count <= 1
        case #selector(gitUntrack(_:)):
            return !trackedTargets().isEmpty
        case #selector(gitBranchFromCommit(_:)), #selector(gitTagCommit(_:)):
            return active.cursorCommit != nil
        case #selector(gitCherryPick(_:)), #selector(gitRevert(_:)):
            return active.cursorCommit != nil && status.pending == nil && !isOperationRunning
        case #selector(gitCommit(_:)):
            return status.canCommit || status.canAmend
        case #selector(gitContinue(_:)), #selector(gitAbort(_:)):
            return status.pending != nil && !isOperationRunning
        case #selector(gitFetch(_:)), #selector(gitPull(_:)), #selector(gitPush(_:)):
            return !isOperationRunning
        default: return true
        }
    }

    /// Whether the chosen files have changes to take away: before the first
    /// commit there is nothing to go back to.
    private var hasChangedTargets: Bool {
        active.gitStatus?.commit != nil && active.gitTargets().contains { target in
            switch target.state {
            case .entry(.changed), .entry(.untracked): return true
            case .folder(let changes): return !changes.isDisjoint(with: [.staged, .unstaged])
            default: return false
            }
        }
    }

    /// The one file chosen, when git tracks it.
    private var blameTarget: String? {
        guard let root = active.gitRoot else { return nil }
        let targets = trackedTargets()
        var isDirectory: ObjCBool = false
        guard active.gitTargets().count == 1, let path = targets.first,
              FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path, isDirectory: &isDirectory),
              !isDirectory.boolValue else { return nil }
        return path
    }

    /// Who last changed each line of the chosen file, in a window of its
    /// own. A click on a commit shows what it changed in the file.
    @objc func gitBlame(_ sender: Any?) {
        guard let root = active.gitRoot, let path = blameTarget else { return NSSound.beep() }
        runGit({ try Git.blame(path, in: root) }, completion: { lines in
            DiffWindowController.blame.show(lines, title: (path as NSString).lastPathComponent) { commit in
                DispatchQueue.global(qos: .userInitiated).async {
                    // Whole: the file may have had another name then.
                    let outcome = Result { try Git.show(commit, in: root) }
                    DispatchQueue.main.async {
                        let name = String(commit.prefix(8))
                        switch outcome {
                        case .success(let patch):
                            DiffWindowController.shared.show([DiffSection(title: name, text: patch)], title: name)
                        case .failure(let error): Prompt.error(error)
                        }
                    }
                }
            }
        })
    }

    /// Runs git in the background; `completion` gets the result on the main
    /// queue. An error is shown, and the state of the repository read again.
    func runGit<Result>(
        _ work: @escaping () throws -> Result, completion: @escaping (Result) -> Void
    ) {
        guard !gitBusy else {
            NSSound.beep()
            return
        }
        gitBusy = true
        let panel = active
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Swift.Result { try work() }
            DispatchQueue.main.async {
                self?.gitBusy = false
                panel.refreshGit()
                switch outcome {
                case .success(let result): completion(result)
                case .failure(let error): Prompt.error(error)
                }
            }
        }
    }

    /// Ctrl+S: adds the changes of the chosen files to the index. A folder
    /// stands for everything inside it, deleted files included.
    @objc func gitStage(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        // Git refuses ignored files: they are left out without a word.
        let paths = active.gitTargets().filter { $0.state != .entry(.ignored) }.map(\.path)
        guard !paths.isEmpty else {
            NSSound.beep()
            return
        }
        let panel = active
        if Preferences.shared.protectsSecrets,
           SecretsWarning.ask(SecretsWarning.find(paths.map { root.appendingPathComponent($0) }),
                              before: L("aggiungerli allo stage di git"), offersExclude: false) == .cancel {
            return
        }
        runGit({ try Git.stage(paths, in: root) }, completion: { panel.clearMarks() })
    }

    /// Ctrl+U: takes the chosen files back out of the index. The
    /// files themselves are not touched.
    @objc func gitUnstage(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        // Git refuses paths with nothing staged: only those that have.
        let paths = active.gitTargets().filter { target in
            switch target.state {
            case .entry(.changed(let staged, _)): return staged != nil
            case .folder(let changes): return changes.contains(.staged)
            default: return false
            }
        }.map(\.path)
        guard !paths.isEmpty else {
            NSSound.beep()
            return
        }
        let panel = active
        runGit({ try Git.unstage(paths, in: root) }, completion: { panel.clearMarks() })
    }

    @objc func gitStageAll(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        guard changedFilesHaveNoSecrets(in: root) else { return }
        runGit({ try Git.stageAll(in: root) }, completion: {})
    }

    /// Takes the chosen files back to the last commit; as they are now they
    /// go to the Trash first.
    @objc func gitDiscard(_ sender: Any?) {
        guard let root = active.gitRoot, let status = active.gitStatus else { return }
        let paths = active.gitTargets().map(\.path)
        guard Self.confirmDiscard(of: paths, status: status, in: root) else { return }
        let panel = active
        runGit({ try Git.discard(paths, in: root) }, completion: { [weak self] in
            panel.clearMarks()
            self?.refresh(nil)
        })
    }

    /// The question before changes are discarded, with what happens to
    /// how many files. False, with a beep, when there is nothing to discard.
    static func confirmDiscard(of paths: [String], status: GitStatus, in root: URL) -> Bool {
        let (restored, removed) = Git.discardable(paths, status: status, in: root)
        let names = restored.map(\.path) + removed
        guard status.commit != nil, let first = names.first else {
            NSSound.beep()
            return false
        }
        var lines: [String] = []
        if !restored.isEmpty { lines.append(L("Tornano all'ultimo commit, anche con ciò che è in stage: %d", restored.count)) }
        if !removed.isEmpty { lines.append(L("Nuovi, mai in un commit, tolti dalla cartella: %d", removed.count)) }
        return Prompt.confirm(
            title: names.count == 1
                ? L("Scartare le modifiche di «%@»?", (first as NSString).lastPathComponent)
                : L("Scartare le modifiche di %d elementi?", names.count),
            message: lines.joined(separator: "\n") + "\n\n" + L("Come sono ora vanno nel Cestino, da cui si possono riprendere."),
            okTitle: L("Scarta"))
    }

    /// The files git sees changed or new, looked at for secrets before they
    /// all go into the index. False when the user stops there.
    private func changedFilesHaveNoSecrets(in root: URL) -> Bool {
        guard Preferences.shared.protectsSecrets, let status = active.gitStatus else { return true }
        let files = status.entries.map { root.appendingPathComponent($0.path) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        return SecretsWarning.ask(SecretsWarning.find(files), before: L("aggiungerli allo stage di git"), offersExclude: false) != .cancel
    }

    /// Cmd+Shift+K: asks for a message and commits what is in the index,
    /// or every change when asked to. The last commit can be made again
    /// instead; with nothing to commit that is all it does.
    @objc func gitCommit(_ sender: Any?) {
        guard let root = active.gitRoot, let status = active.gitStatus else { return }
        // Said before the message is written, not after.
        do {
            try Git.refuseConflictMarkers(in: status.entries.filter { $0.state == .conflicted }.map(\.path), of: root)
        } catch {
            return Prompt.error(error)
        }
        let last = status.canAmend ? try? Git.lastCommit(in: root) : nil
        guard status.canCommit || last != nil else { return NSSound.beep() }
        guard let answer = CommitDialog.ask(status: status, last: last) else { return }
        if answer.includeAll, !changedFilesHaveNoSecrets(in: root) { return }
        runGit({
            if answer.includeAll { try Git.stageAll(in: root) }
            return try Git.commit(message: answer.message, amend: answer.amend, in: root)
        }, completion: { [weak self] _ in
            self?.refresh(nil)
        })
    }

    /// Ctrl+T: the status of the repository in a window of its own: the
    /// branch, how it stands with its remote, and every changed file. From
    /// there the list can go to the panel beside the active one.
    @objc func gitShowStatus(_ sender: Any?) {
        guard let location = active.gitLocation, active.gitStatus != nil else {
            NSSound.beep()
            return
        }
        // "Beside" is fixed now: the window stays open while panels change.
        let beside = otherPane
        let status = GitStatusWindowController.shared
        status.onReveal = { [weak self] url in self?.reveal(url) }
        status.onFill = { [weak self] root, state in
            beside.current.showGitChanges(of: root, status: state)
            self?.window?.makeKeyAndOrderFront(nil)
            beside.current.focus()
        }
        status.show(location)
    }

    /// Ctrl+G: every changed file of the repository as the list of the
    /// active panel.
    @objc func gitShowChanges(_ sender: Any?) {
        if active.showGitChanges() { active.focus() } else { NSSound.beep() }
    }

    /// Ctrl+L: the history in the panel beside the active one, where
    /// Return on a commit opens its files. With files chosen it is their
    /// history; on "..", that of the folder shown.
    @objc func gitHistory(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        let targets = active.gitTargets()
        let folder = active.gitDirectoryPath
        let paths = targets.isEmpty ? (folder.isEmpty ? [] : [folder]) : targets.map(\.path)
        // Only a file can be followed through its renames.
        var isDirectory: ObjCBool = false
        let single = paths.count == 1 && !targets.isEmpty
            && FileManager.default.fileExists(atPath: root.appendingPathComponent(paths[0]).path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
        other.showHistory(GitHistoryRequest(root: root, paths: paths, follow: single))
        switchPanel(nil)
    }

    /// Option+F3: what has changed in the chosen files since the last
    /// commit; on "..", in the whole folder shown. On a commit of a
    /// history: what that commit changed.
    @objc func gitDiff(_ sender: Any?) {
        if let request = active.history {
            guard let commit = active.cursorCommit else {
                NSSound.beep()
                return
            }
            runGit({ try Git.show(commit.hash, paths: request.paths, in: request.root) }, completion: { patch in
                DiffWindowController.shared.show(
                    [DiffSection(title: commit.shortHash, text: patch)], title: commit.shortHash)
            })
            return
        }
        guard let root = active.gitRoot, let status = active.gitStatus else { return }
        let targets = active.gitTargets()
        let folder = active.gitDirectoryPath
        let paths = targets.isEmpty ? (folder.isEmpty ? [] : [folder]) : targets.map(\.path)
        let title: String
        if targets.count == 1 {
            title = (targets[0].path as NSString).lastPathComponent
        } else if targets.isEmpty {
            title = folder.isEmpty ? root.lastPathComponent : (folder as NSString).lastPathComponent
        } else {
            title = L("%d elementi", targets.count)
        }

        // Untracked files are not in any diff: each is shown as added.
        let scopes = paths.map { $0 + "/" }
        var untracked: [GitEntry] = status.entries.filter { entry in
            entry.state == .untracked
                && (paths.isEmpty || paths.contains(entry.path) || scopes.contains { entry.path.hasPrefix($0) })
        }
        // A file inside an untracked folder has no entry of its own.
        for target in targets where target.state == .entry(.untracked) && !untracked.contains(where: { $0.path == target.path }) {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(
                atPath: root.appendingPathComponent(target.path).path, isDirectory: &isDirectory)
            if exists { untracked.append(GitEntry(path: target.path, state: .untracked, isDirectory: isDirectory.boolValue)) }
        }

        runGit({ () -> [DiffSection] in
            var sections: [DiffSection] = []
            let staged = try Git.diff(paths, staged: true, in: root)
            if !staged.isEmpty { sections.append(DiffSection(title: L("In stage"), text: staged)) }
            let unstaged = try Git.diff(paths, staged: false, in: root)
            if !unstaged.isEmpty { sections.append(DiffSection(title: L("Non in stage"), text: unstaged)) }
            var added = ""
            for entry in untracked.prefix(DiffSection.untrackedLimit) {
                if entry.isDirectory {
                    added += L("Cartella non tracciata: %@", entry.path) + "\n"
                } else {
                    added += try Git.diffOfUntracked(entry.path, in: root)
                }
            }
            if untracked.count > DiffSection.untrackedLimit {
                added += L("… e altri %d", untracked.count - DiffSection.untrackedLimit) + "\n"
            }
            if !added.isEmpty { sections.append(DiffSection(title: L("Non tracciati"), text: added)) }
            return sections
        }, completion: { sections in
            DiffWindowController.shared.show(sections, title: title)
        })
    }
}

/// One part of what the differences window shows.
struct DiffSection {
    /// Untracked files shown in full; the others are only counted.
    static let untrackedLimit = 30

    let title: String
    let text: String
}

/// The window with the differences of the chosen files, coloured as a
/// patch: added lines green, removed lines red.
@MainActor
final class DiffWindowController: NSWindowController, NSTextViewDelegate {
    static let shared = DiffWindowController(frameName: "DiffWindow")
    /// The lines of a file with who changed them: apart, so that it stays
    /// while the other shows one of its commits.
    static let blame = DiffWindowController(frameName: "BlameWindow")

    /// Longer patches are cut: laying out megabytes of coloured text
    /// would freeze the window.
    private static let limit = 400_000

    private final class Window: NSWindow {
        // Esc closes it, as it closes a preview.
        override func cancelOperation(_ sender: Any?) { performClose(sender) }
    }

    private let textView = NSTextView()
    /// What a click on a commit does.
    private var openCommit: ((String) -> Void)?

    private init(frameName: String) {
        let window = Window(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 240)
        super.init(window: window)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.delegate = self
        textView.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .cursor: NSCursor.pointingHand]
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.backgroundColor = .textBackgroundColor
        // Lines are not wrapped: a patch reads by columns.
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = []
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = textView
        window.contentView = scroll
        window.initialFirstResponder = textView
        window.center()
        window.setFrameAutosaveName(frameName)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// What the window shows, as plain text.
    var text: String { textView.string }

    func show(_ sections: [DiffSection], title: String) {
        present(Self.render(sections), title: L("Differenze — %@", title))
    }

    /// The lines of a file, each after the commit that last changed it, with
    /// its date and author; its message is in the tooltip.
    func show(_ lines: [GitBlameLine], title: String, openCommit: @escaping (String) -> Void) {
        self.openCommit = openCommit
        present(Self.render(lines), title: L("Autori delle righe — %@", title))
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let hash = link as? String else { return false }
        openCommit?(hash)
        return true
    }

    #if DEBUG
    /// For the scripted checks: clicks the commit of a line, from 1.
    func debugClick(line: Int) {
        let lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(line - 1) else { return }
        let start = lines.prefix(line - 1).reduce(0) { $0 + ($1 as NSString).length + 1 }
        guard let link = textView.textStorage?.attribute(.link, at: start, effectiveRange: nil) else { return }
        textView.clicked(onLink: link, at: start)
    }
    #endif

    private func present(_ text: NSAttributedString, title: String) {
        window?.title = title
        textView.textStorage?.setAttributedString(text)
        textView.scroll(.zero)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private static func render(_ lines: [GitBlameLine]) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let result = NSMutableAttributedString()
        func add(_ text: String, _ color: NSColor, _ more: [NSAttributedString.Key: Any] = [:]) {
            result.append(NSAttributedString(
                string: text, attributes: more.merging([.font: font, .foregroundColor: color]) { old, _ in old }))
        }
        guard !lines.isEmpty else {
            add(L("Il file è vuoto."), .secondaryLabelColor)
            return result
        }
        let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let pending = L("non in un commit")
        let width = min(20, max(pending.count, lines.lazy.map { $0.commit?.author.count ?? 0 }.max() ?? 0))
        let digits = String(lines.count).count
        for (index, line) in lines.enumerated() {
            guard result.length < limit else {
                add(L("… il resto è stato tagliato: usa git blame dalla riga di comando."), .secondaryLabelColor)
                return result
            }
            // Dimmed while the commit is the one of the line above.
            let repeats = index > 0 && lines[index - 1].commit == line.commit
            let color: NSColor = repeats ? .tertiaryLabelColor : .secondaryLabelColor
            let author = String((line.commit?.author ?? pending).prefix(width)).padding(toLength: width, withPad: " ", startingAt: 0)
            if let commit = line.commit {
                let tip = "\(commit.subject)\n\(commit.author), \(Format.date(commit.date))"
                add(commit.shortHash, color, [.link: commit.hash, .toolTip: tip])
                add("  \(commit.date.formatted(day))  \(author)", color, [.toolTip: tip])
            } else {
                add(String(repeating: " ", count: 22) + author, color)
            }
            let number = String(index + 1)
            add("  " + String(repeating: " ", count: digits - number.count) + number + "  ", .tertiaryLabelColor)
            add(line.text + (index + 1 < lines.count ? "\n" : ""), .labelColor)
        }
        return result
    }

    private static func render(_ sections: [DiffSection]) -> NSAttributedString {
        let regular = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let bold = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        let result = NSMutableAttributedString()
        func add(_ line: Substring, _ color: NSColor, _ font: NSFont = regular) {
            result.append(NSAttributedString(
                string: line + "\n", attributes: [.font: font, .foregroundColor: color]))
        }
        guard !sections.isEmpty else {
            add(Substring(L("Nessuna differenza dall'ultimo commit.")), .secondaryLabelColor)
            return result
        }
        var room = limit
        for (index, section) in sections.enumerated() {
            if index > 0 { add("", .labelColor) }
            add(Substring("━━ \(section.title) ━━"), .labelColor, bold)
            for line in section.text.split(separator: "\n", omittingEmptySubsequences: false).dropLast(
                section.text.hasSuffix("\n") ? 1 : 0) {
                guard room > 0 else {
                    add(Substring(L("… il resto è stato tagliato: usa git diff dalla riga di comando.")), .secondaryLabelColor)
                    return result
                }
                room -= line.count + 1
                if line.hasPrefix("diff --git") {
                    add(line, .labelColor, bold)
                } else if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("index ")
                            || line.hasPrefix("new file") || line.hasPrefix("deleted file")
                            || line.hasPrefix("similarity") || line.hasPrefix("rename ") {
                    add(line, .secondaryLabelColor)
                } else if line.hasPrefix("@@") {
                    add(line, .systemBlue)
                } else if line.hasPrefix("+") {
                    add(line, .systemGreen)
                } else if line.hasPrefix("-") {
                    add(line, .systemRed)
                } else {
                    add(line, .labelColor)
                }
            }
        }
        return result
    }
}

/// The question asked before a commit: the message, and whether to commit
/// every change or only what is staged.
@MainActor
final class CommitDialog: NSObject, NSTextViewDelegate {
    struct Answer {
        let message: String
        /// Stage every change of the working tree first.
        let includeAll: Bool
        /// Make the last commit again instead of a new one.
        let amend: Bool
    }

    private let textView = NSTextView()
    private weak var commitButton: NSButton?
    private let includeAll = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let amend = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let warning = NSTextField(wrappingLabelWithString: "")
    private let alert = NSAlert()
    private let status: GitStatus
    /// The commit that can be made again; nil when none can.
    private let last: (message: String, isOnRemote: Bool)?
    private var notStaged = 0

    static func ask(status: GitStatus, last: (message: String, isOnRemote: Bool)?) -> Answer? {
        let dialog = CommitDialog(status: status, last: last)
        #if DEBUG
        if var scripted = DebugScript.nextAnswer(defaultValue: "") {
            // "@amend:" in front ticks the box that corrects the last commit.
            if scripted.hasPrefix("@amend:") {
                scripted.removeFirst(7)
                dialog.amend.state = .on
                dialog.amendChanged(nil)
            }
            return scripted.isEmpty ? nil : dialog.answer(scripted)
        }
        #endif
        guard dialog.alert.runModal() == .alertFirstButtonReturn else { return nil }
        let message = dialog.textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? nil : dialog.answer(message)
    }

    private func answer(_ message: String) -> Answer {
        Answer(message: message, includeAll: includeAll.state == .on, amend: amend.state == .on)
    }

    #if DEBUG
    /// For the scripted checks: the dialog as it would open, as a PNG.
    static func debugSnapshot(status: GitStatus, last: (message: String, isOnRemote: Bool)?, to path: String) {
        let dialog = CommitDialog(status: status, last: last)
        if dialog.textView.string.isEmpty { dialog.textView.string = "Fix the parser\n\nRenames were read as two files." }
        dialog.textDidChange(Notification(name: NSText.didChangeNotification))
        dialog.alert.layout()
        guard let view = dialog.alert.window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
    #endif

    private init(status: GitStatus, last: (message: String, isOnRemote: Bool)?) {
        self.status = status
        self.last = last
        super.init()
        let staged = status.entries.filter { entry in
            if case .changed(let staged, _) = entry.state { return staged != nil }
            return false
        }.count
        notStaged = status.entries.filter { entry in
            switch entry.state {
            case .changed(_, let unstaged): return unstaged != nil
            case .untracked, .conflicted: return true
            case .ignored: return false
            }
        }.count
        alert.informativeText = L("File in stage: %d. Con modifiche non in stage: %d.", staged, notStaged)
            + (status.isMerging ? "\n" + L("Questo commit completa il merge.") : "")
        let commit = alert.addButton(withTitle: L("Commit"))
        alert.addButton(withTitle: L("Annulla"))
        // Return starts a new line of the message: Cmd+Return commits.
        commit.keyEquivalent = "\r"
        commit.keyEquivalentModifierMask = [.command]
        commit.isEnabled = false

        let dialog = self
        dialog.commitButton = commit
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 130))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        dialog.textView.frame = NSRect(origin: .zero, size: scroll.contentSize)
        dialog.textView.isRichText = false
        dialog.textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        dialog.textView.isAutomaticQuoteSubstitutionEnabled = false
        dialog.textView.isAutomaticDashSubstitutionEnabled = false
        dialog.textView.isVerticallyResizable = true
        dialog.textView.autoresizingMask = [.width]
        dialog.textView.textContainerInset = NSSize(width: 2, height: 4)
        dialog.textView.delegate = dialog
        scroll.documentView = dialog.textView

        let all = includeAll
        all.title = L("Includi tutte le modifiche, anche i file nuovi")

        // With nothing to commit, correcting the last one is all there is.
        amend.title = L("Correggi l'ultimo commit invece di farne uno nuovo")
        amend.state = last != nil && !status.canCommit ? .on : .off
        amend.isEnabled = last != nil && status.canCommit
        amend.target = self
        amend.action = #selector(amendChanged(_:))
        warning.stringValue = L("È già su un remote: dopo la correzione git rifiuta il push, che va forzato dalla riga di comando.")
        warning.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        warning.textColor = .systemRed
        warning.preferredMaxLayoutWidth = 460

        var views: [NSView] = [scroll, all]
        if let last { views += last.isOnRemote ? [amend, warning] : [amend] }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = true
        stack.frame = NSRect(
            x: 0, y: 0, width: 460, height: 130 + views.dropFirst().reduce(0) { $0 + 8 + $1.fittingSize.height })
        scroll.widthAnchor.constraint(equalToConstant: 460).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 130).isActive = true
        alert.accessoryView = stack
        alert.window.initialFirstResponder = dialog.textView
        amendChanged(nil)
    }

    /// Correcting the last commit starts from its message, and may take
    /// nothing else in.
    @objc private func amendChanged(_ sender: Any?) {
        let amends = amend.state == .on
        let branch = status.branch ?? L("nessun branch")
        alert.messageText = amends ? L("Correggi l'ultimo commit su %@", branch) : L("Commit su %@", branch)
        if let last {
            if amends, textView.string.isEmpty {
                textView.string = last.message
            } else if !amends, textView.string == last.message {
                textView.string = ""
            }
        }
        let everything = status.commitsEverything && !amends
        if status.commitsEverything { includeAll.state = everything ? .on : .off }
        includeAll.isEnabled = !everything && notStaged > 0
        // Kept in the layout: the dialog does not change size.
        warning.alphaValue = amends ? 1 : 0
        textDidChange(Notification(name: NSText.didChangeNotification))
    }

    func textDidChange(_ notification: Notification) {
        commitButton?.isEnabled = !textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
