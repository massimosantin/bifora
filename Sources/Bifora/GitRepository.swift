import AppKit
import BiforaCore

/// The submenus of the Git menu that list what a repository has: they are
/// filled when opened, by the window whose active panel is in it.
@MainActor
final class GitMenuList: NSObject, NSMenuDelegate {
    enum Kind {
        case branches, stashes, tags, remotes, worktrees
    }

    static let branches = GitMenuList(.branches)
    static let stashes = GitMenuList(.stashes)
    static let tags = GitMenuList(.tags)
    static let remotes = GitMenuList(.remotes)
    static let worktrees = GitMenuList(.worktrees)

    private let kind: Kind

    private init(_ kind: Kind) {
        self.kind = kind
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let controller = NSApp.windows.lazy.compactMap { $0.windowController as? MainWindowController }.first
        menu.removeAllItems()
        guard let controller, controller.fill(menu, with: kind) else {
            // An item with no action is dimmed: the menu says why it is empty.
            menu.addItem(NSMenuItem(title: L("Il pannello attivo non è in un repository git"), action: nil, keyEquivalent: ""))
            return
        }
    }
}

/// Fetch, pull and push, and what the submenus of the Git menu and the
/// commits of a history do.
extension MainWindowController {
    // MARK: - Making a repository

    /// Whether a repository can be made where the active panel is: in a
    /// real folder, and for "Create" one that is not in a repository yet.
    func canMakeRepository(_ action: Selector?) -> Bool {
        guard Git.executable != nil, !gitBusy, !isOperationRunning,
              active.archive == nil, !active.isShowingResults else { return false }
        return action == #selector(gitClone(_:)) || Git.locate(active.currentURL) == nil
    }

    /// Makes the folder shown a repository: from then on the panel shows
    /// its state and the other commands of the menu apply.
    @objc func gitInit(_ sender: Any?) {
        guard canMakeRepository(#selector(gitInit(_:))) else {
            NSSound.beep()
            return
        }
        let directory = active.currentURL
        guard Prompt.confirm(
            title: L("Creare un repository git in «%@»?", directory.lastPathComponent),
            message: L("I file restano come sono: viene aggiunta la cartella nascosta .git e, se manca, un file .gitignore che lascia fuori i .DS_Store del Finder."),
            okTitle: L("Crea"), scriptable: true) else { return }
        change(directory, { try Git.initialize(directory, ignoringSystemFiles: true) })
    }

    /// Copies a repository from an address into a new folder of the one shown.
    @objc func gitClone(_ sender: Any?) {
        guard canMakeRepository(#selector(gitClone(_:))) else {
            NSSound.beep()
            return
        }
        let directory = active.currentURL
        let panel = active
        guard let address = Prompt.text(
            title: L("Clona repository"),
            message: L("Indirizzo del repository da clonare (per esempio git@github.com:nome/progetto.git):"),
            defaultValue: "", okTitle: L("Continua"))?.trimmingCharacters(in: .whitespacesAndNewlines),
            !address.isEmpty else { return }
        guard let name = Prompt.text(
            title: L("Clona repository"), message: L("Nome della cartella da creare in %@:", directory.lastPathComponent),
            defaultValue: Git.cloneName(for: address), okTitle: L("Clona"))?.trimmingCharacters(in: .whitespaces),
            !name.isEmpty else { return }
        runLong(title: L("Clonazione in corso"), in: directory, { try Git.clone(address, into: $0, name: name, cancellation: $1) }) { report in
            if report.succeeded { panel.refresh(cursorOn: name) }
        }
    }

    /// Adds the chosen files and folders to the .gitignore of the repository.
    @objc func gitIgnore(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        let targets = active.gitTargets().filter { $0.state != .entry(.ignored) }
        guard !targets.isEmpty else {
            NSSound.beep()
            return
        }
        let paths = targets.map { target -> (path: String, isDirectory: Bool) in
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: root.appendingPathComponent(target.path).path, isDirectory: &isDirectory)
            return (target.path, isDirectory.boolValue)
        }
        // Git goes on following what it already tracks, ignored or not.
        let tracked = trackedTargets()
        let panel = active
        change(root, { try GitIgnore.add(paths, in: root) }, then: { [weak self] in
            panel.clearMarks()
            if !tracked.isEmpty {
                self?.untrack(tracked, in: root, title: L("Già seguiti da git: %d. Smettere di tracciarli?", tracked.count))
            }
        })
    }

    /// The chosen files and folders that git tracks, or may hold files it
    /// does; those in conflict are for the merge to settle first.
    func trackedTargets() -> [String] {
        active.gitTargets().filter { target in
            switch target.state {
            case .entry(.untracked), .entry(.ignored), .entry(.conflicted): return false
            case .folder(let changes): return !changes.contains(.conflicted)
            default: return true
            }
        }.map(\.path)
    }

    /// Git forgets the chosen files, which stay on disk.
    @objc func gitUntrack(_ sender: Any?) {
        let paths = trackedTargets()
        guard let root = active.gitRoot, let first = paths.first else { return NSSound.beep() }
        untrack(paths, in: root, title: paths.count == 1
            ? L("Smettere di tracciare «%@»?", (first as NSString).lastPathComponent)
            : L("Smettere di tracciare %d elementi?", paths.count))
    }

    private func untrack(_ paths: [String], in root: URL, title: String) {
        guard Prompt.confirm(
            title: title,
            message: L("Qui i file restano sul disco, ma il prossimo commit li toglie dal repository: chi lo riceve con un pull se li vede eliminare."),
            okTitle: L("Smetti di tracciare"), scriptable: true) else { return }
        let panel = active
        change(root, { try Git.untrack(paths, in: root) }, then: { panel.clearMarks() })
    }

    // MARK: - Talking to the remotes

    /// Runs a git command that may take long, with a sheet to stop it.
    /// What git said goes to the output pane.
    private func runLong(
        title: String, in directory: URL, _ work: @escaping (URL, GitCancellation) throws -> GitReport,
        completion: ((GitReport) -> Void)? = nil
    ) {
        guard !gitBusy, !isOperationRunning else {
            NSSound.beep()
            return
        }
        gitBusy = true
        let cancellation = GitCancellation()
        let progress = beginOperation(title: title) { cancellation.cancel() }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Result { try work(directory, cancellation) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.gitBusy = false
                self.endOperation(progress)
                // A pull changes the files; all of them move the branch.
                self.refresh(nil)
                switch outcome {
                case .success(let report):
                    self.showInConsole(report, directory: directory)
                    completion?(report)
                case .failure(GitError.cancelled): break
                case .failure(let error): Prompt.error(error)
                }
            }
        }
    }

    private func runWithRemote(title: String, _ work: @escaping (URL, GitCancellation) throws -> GitReport) {
        guard let root = active.gitRoot else {
            NSSound.beep()
            return
        }
        runLong(title: title, in: root, work)
    }

    @objc func gitFetch(_ sender: Any?) {
        runWithRemote(title: L("Fetch in corso")) { try Git.fetch(in: $0, cancellation: $1) }
    }

    @objc func gitPull(_ sender: Any?) {
        runWithRemote(title: L("Pull in corso")) { try Git.pull(in: $0, cancellation: $1) }
    }

    @objc func gitPush(_ sender: Any?) {
        runWithRemote(title: L("Push in corso")) { try Git.push(in: $0, cancellation: $1) }
    }

    /// The chosen file or folder, the folder shown on "..", or the commit
    /// under the cursor of a history, in the browser.
    @objc func gitOpenOnSite(_ sender: Any?) {
        let targets = active.gitTargets()
        guard let root = active.gitRoot, targets.count <= 1 else { return NSSound.beep() }
        let commit = active.cursorCommit?.hash
        let path = targets.first?.path ?? active.gitDirectoryPath
        runGit({ try Git.webPage(path: path, commit: commit, in: root) }, completion: { page in
            #if DEBUG
            // A scripted check says where it would go, and opens nothing.
            if ProcessInfo.processInfo.environment["BIFORA_SNAPSHOT"] != nil {
                FileHandle.standardError.write(Data("page: \(page.absoluteString)\n".utf8))
                return
            }
            #endif
            NSWorkspace.shared.open(page)
        })
    }

    // MARK: - What stopped halfway

    /// Goes on with the rebase, cherry-pick or revert that stopped. A
    /// merge is completed by its commit.
    @objc func gitContinue(_ sender: Any?) {
        guard let pending = active.gitStatus?.pending else { return NSSound.beep() }
        if pending == .merge { return gitCommit(sender) }
        runWithRemote(title: GitText.continueTitle(pending)) { try Git.resume(pending, in: $0, cancellation: $1) }
    }

    @objc func gitAbort(_ sender: Any?) {
        guard let root = active.gitRoot, let pending = active.gitStatus?.pending else { return NSSound.beep() }
        guard Prompt.confirm(
            title: L("Abbandonare il %@?", pending.rawValue),
            message: L("I file tornano com'erano prima che iniziasse. I conflitti già risolti e ciò che è stato messo in stage da allora vanno persi.")
                + "\n\n" + L("L'operazione non può essere annullata."),
            okTitle: L("Abbandona"), destructive: true, scriptable: true) else { return }
        change(root, { try Git.abort(pending, in: root) })
    }

    /// Runs a quick git command in the background, then reads everything
    /// again. `recover` gets the error first and returns true if it has
    /// dealt with it; otherwise the error is shown.
    private func change(
        _ root: URL, _ work: @escaping () throws -> Void, recover: ((Error) -> Bool)? = nil,
        then: (() -> Void)? = nil
    ) {
        guard !gitBusy else {
            NSSound.beep()
            return
        }
        gitBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Result { try work() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.gitBusy = false
                self.refresh(nil)
                switch outcome {
                case .success: then?()
                case .failure(let error): if recover?(error) != true { Prompt.error(error) }
                }
            }
        }
    }

    // MARK: - Filling the submenus

    /// Fills one of the lists of the Git menu. False outside a repository.
    func fill(_ menu: NSMenu, with kind: GitMenuList.Kind) -> Bool {
        guard let root = active.gitRoot else { return false }
        switch kind {
        case .branches: fillBranches(menu, root: root)
        case .stashes: fillStashes(menu, root: root)
        case .tags: fillTags(menu, root: root)
        case .remotes: fillRemotes(menu, root: root)
        case .worktrees: fillWorktrees(menu, root: root)
        }
        return true
    }

    private func entry(_ title: String, _ action: Selector?, _ value: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.representedObject = value
        return item
    }

    private func value(of sender: Any?) -> String? {
        (sender as? NSMenuItem)?.representedObject as? String
    }

    private func fillBranches(_ menu: NSMenu, root: URL) {
        let branches = (try? Git.branches(in: root)) ?? []
        let local = branches.filter { !$0.isRemote }
        if !local.contains(where: \.isCurrent), let commit = active.gitStatus?.commit {
            menu.addItem(entry(L("Nessun branch: commit %@", String(commit.prefix(7))), nil))
        }
        for branch in local {
            let item = entry(branch.name, #selector(gitSwitchBranch(_:)), branch.name)
            item.state = branch.isCurrent ? .on : .off
            if let upstream = branch.upstream { item.toolTip = L("Segue %@", upstream) }
            menu.addItem(item)
        }
        // Branches of the remotes that have no local branch yet.
        let names = Set(local.map(\.name))
        let onlyRemote = branches.filter { branch in
            branch.isRemote && !names.contains(String(branch.name.drop { $0 != "/" }.dropFirst()))
        }
        if !onlyRemote.isEmpty {
            let holder = entry(L("Branch dei remote"), nil)
            let submenu = NSMenu()
            for branch in onlyRemote {
                submenu.addItem(entry(branch.name, #selector(gitTrackBranch(_:)), branch.name))
            }
            holder.submenu = submenu
            menu.addItem(holder)
        }
        menu.addItem(.separator())
        menu.addItem(entry(L("Nuovo branch…"), #selector(gitNewBranch(_:))))
        let others = local.filter { !$0.isCurrent }
        let elsewhere = others + branches.filter(\.isRemote)
        if let status = active.gitStatus, let commit = status.commit, !elsewhere.isEmpty {
            menu.addItem(MenuBuilder.submenu(
                L("Unisci in «%@»", status.branch ?? String(commit.prefix(7))),
                elsewhere.map { entry($0.name + "…", #selector(gitMerge(_:)), $0.name) }))
            menu.addItem(MenuBuilder.submenu(
                L("Mostra la cronologia di"), elsewhere.map { entry($0.name, #selector(gitHistoryOf(_:)), $0.name) }))
        }
        if !others.isEmpty {
            let holder = entry(L("Elimina branch"), nil)
            let submenu = NSMenu()
            for branch in others {
                submenu.addItem(entry(branch.name + "…", #selector(gitDeleteBranch(_:)), branch.name))
            }
            holder.submenu = submenu
            menu.addItem(holder)
        }
    }

    private func fillStashes(_ menu: NSMenu, root: URL) {
        let stashes = (try? Git.stashes(in: root)) ?? []
        menu.addItem(entry(L("Metti da parte le modifiche…"), #selector(gitStashPush(_:))))
        menu.addItem(entry(L("Metti da parte i file scelti…"), #selector(gitStashChosen(_:))))
        // With nothing put aside there is nothing to take back: no action, dimmed.
        menu.addItem(entry(
            L("Riprendi le ultime messe da parte"), stashes.isEmpty ? nil : #selector(gitStashPop(_:)), stashes.first?.name))
        guard !stashes.isEmpty else { return }
        menu.addItem(.separator())
        for stash in stashes {
            let holder = entry("\(stash.message) — \(Format.date(stash.date))", nil)
            let submenu = NSMenu()
            submenu.addItem(entry(L("Applica e conserva"), #selector(gitStashApply(_:)), stash.name))
            submenu.addItem(entry(L("Riprendi"), #selector(gitStashPop(_:)), stash.name))
            submenu.addItem(entry(L("Mostra differenze"), #selector(gitStashShow(_:)), stash.name))
            submenu.addItem(.separator())
            submenu.addItem(entry(L("Elimina…"), #selector(gitStashDrop(_:)), stash.name))
            holder.submenu = submenu
            menu.addItem(holder)
        }
    }

    /// The tags, newest first, each with what can be done with it.
    private func fillTags(_ menu: NSMenu, root: URL) {
        // A repository with no commits has nothing to name.
        menu.addItem(entry(L("Nuovo tag…"), active.gitStatus?.commit == nil ? nil : #selector(gitNewTag(_:))))
        let tags = (try? Git.tags(in: root)) ?? []
        guard !tags.isEmpty else { return }
        menu.addItem(.separator())
        for tag in tags {
            menu.addItem(MenuBuilder.submenu("\(tag.name) — \(Format.date(tag.date))", [
                entry(L("Mostra cronologia"), #selector(gitHistoryOf(_:)), tag.name),
                entry(L("Invia al remote"), #selector(gitPushTag(_:)), tag.name),
                .separator(),
                entry(L("Elimina…"), #selector(gitDeleteTag(_:)), tag.name),
            ]))
        }
    }

    private func fillRemotes(_ menu: NSMenu, root: URL) {
        let remotes = (try? Git.remotes(in: root)) ?? []
        for remote in remotes {
            let holder = entry("\(remote.name) — \(remote.url)", nil)
            let submenu = NSMenu()
            submenu.addItem(entry(L("Cambia indirizzo…"), #selector(gitEditRemote(_:)), remote.name))
            submenu.addItem(entry(L("Rimuovi…"), #selector(gitRemoveRemote(_:)), remote.name))
            holder.submenu = submenu
            menu.addItem(holder)
        }
        if !remotes.isEmpty { menu.addItem(.separator()) }
        menu.addItem(entry(L("Aggiungi remote…"), #selector(gitAddRemote(_:))))
    }

    /// The working trees of the repository, the one shown ticked; a
    /// choice opens it in a new tab.
    private func fillWorktrees(_ menu: NSMenu, root: URL) {
        let trees = ((try? Git.worktrees(in: root)) ?? []).filter { !$0.isBare }
        let here = root.resolvingSymlinksInPath().path
        func title(_ tree: GitWorktree) -> String {
            let name = tree.branch ?? tree.head.map { L("commit %@", String($0.prefix(7))) } ?? "?"
            return "\(name) — \((tree.path.path as NSString).abbreviatingWithTildeInPath)"
        }
        for tree in trees {
            let item = entry(
                tree.isPrunable ? title(tree) + "  " + L("(cartella sparita)") : title(tree),
                tree.isPrunable ? nil : #selector(gitOpenWorktree(_:)), tree.path.path)
            item.state = tree.path.resolvingSymlinksInPath().path == here ? .on : .off
            if tree.isLocked { item.toolTip = L("Bloccato: git non lo rimuove né lo dimentica") }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(entry(L("Nuovo worktree…"), #selector(gitNewWorktree(_:))))
        let removable = trees.filter {
            !$0.isMain && !$0.isPrunable && $0.path.resolvingSymlinksInPath().path != here
        }
        if !removable.isEmpty {
            let holder = entry(L("Rimuovi worktree"), nil)
            let submenu = NSMenu()
            for tree in removable {
                submenu.addItem(entry(title(tree) + "…", #selector(gitRemoveWorktree(_:)), tree.path.path))
            }
            holder.submenu = submenu
            menu.addItem(holder)
        }
        if trees.contains(where: \.isPrunable) {
            menu.addItem(entry(L("Dimentica i worktree spariti"), #selector(gitPruneWorktrees(_:))))
        }
    }

    // MARK: - Worktrees

    @objc func gitOpenWorktree(_ sender: Any?) {
        guard let path = value(of: sender) else { return }
        openTab(at: URL(fileURLWithPath: path, isDirectory: true))
    }

    /// Asks for a branch and a folder, makes the working tree and opens it
    /// in a new tab. A branch that does not exist is made from the commit
    /// checked out; one only on a remote is made to follow it.
    @objc func gitNewWorktree(_ sender: Any?) {
        guard let root = active.gitRoot, let status = active.gitStatus else { return }
        let from = status.branch ?? String(status.commit?.prefix(7) ?? "")
        guard let branch = Prompt.text(
            title: L("Nuovo worktree"),
            message: L("Branch da aprire nel nuovo worktree. Un nome che non esiste ancora crea un branch nuovo da %@:", from),
            defaultValue: "", okTitle: L("Avanti"))?.trimmingCharacters(in: .whitespaces), !branch.isEmpty else { return }
        let branches = (try? Git.branches(in: root)) ?? []
        let exists = branches.contains { !$0.isRemote && $0.name == branch }
        let onRemote = branches.contains { $0.isRemote && $0.name.hasSuffix("/" + branch) }
        let main = ((try? Git.worktrees(in: root)) ?? []).first?.path ?? root
        guard let folder = Prompt.text(
            title: L("Nuovo worktree"), message: L("Cartella del worktree, che non deve esistere:"),
            defaultValue: Git.suggestedWorktreePath(for: branch, beside: main).path, okTitle: L("Crea"))?
            .trimmingCharacters(in: .whitespaces), !folder.isEmpty else { return }
        let path = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath, isDirectory: true)
        change(root, { try Git.addWorktree(at: path, branch: branch, createBranch: !exists && !onRemote, in: root) },
               then: { [weak self] in self?.openTab(at: path) })
    }

    @objc func gitRemoveWorktree(_ sender: Any?) {
        guard let root = active.gitRoot, let path = value(of: sender) else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let shown = (path as NSString).abbreviatingWithTildeInPath
        guard Prompt.confirm(
            title: L("Rimuovere il worktree %@?", shown),
            message: L("La cartella viene eliminata; il branch e i suoi commit restano nel repository."),
            okTitle: L("Rimuovi"), scriptable: true) else { return }
        change(root, { try Git.removeWorktree(url, in: root) }, recover: { [weak self] error in
            guard Git.isDirtyWorktree(error) else { return false }
            if Prompt.confirm(
                title: L("%@ ha modifiche non in un commit o file nuovi", shown),
                message: L("Rimuovendolo quelle modifiche vanno perse.") + "\n\n" + L("L'operazione non può essere annullata."),
                okTitle: L("Rimuovi comunque"), destructive: true, scriptable: true) {
                DispatchQueue.main.async {
                    self?.change(root, { try Git.removeWorktree(url, force: true, in: root) })
                }
            }
            return true
        })
    }

    @objc func gitPruneWorktrees(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        change(root, { try Git.pruneWorktrees(in: root) })
    }

    /// A click on the branch in the header of a panel: the Branch menu, there.
    @objc func showBranchMenu(_ sender: Any?) {
        guard let view = sender as? NSView, let root = active.gitRoot else { return }
        let menu = NSMenu()
        fillBranches(menu, root: root)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 6), in: view)
    }

    // MARK: - Branches

    @objc func gitSwitchBranch(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        change(root, { try Git.switchBranch(name, in: root) })
    }

    @objc func gitTrackBranch(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        change(root, { try Git.trackBranch(name, in: root) })
    }

    @objc func gitNewBranch(_ sender: Any?) {
        guard let status = active.gitStatus else { return }
        newBranch(from: status.branch ?? String(status.commit?.prefix(7) ?? ""), commit: nil)
    }

    private func newBranch(from: String, commit: String?) {
        guard let root = active.gitRoot else { return }
        guard let name = Prompt.text(
            title: L("Nuovo branch"), message: L("Nome del branch da creare a partire da %@:", from),
            defaultValue: "", okTitle: L("Crea"))?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
        change(root, { try Git.createBranch(name, from: commit, in: root) })
    }

    /// Merges a branch into the one checked out. On a conflict git's words
    /// are in the output pane and the files show it.
    @objc func gitMerge(_ sender: Any?) {
        guard let status = active.gitStatus, let name = value(of: sender) else { return }
        let into = status.branch ?? String(status.commit?.prefix(7) ?? "")
        guard Prompt.confirm(
            title: L("Unire «%1$@» in «%2$@»?", name, into),
            message: L("I commit di «%1$@» entrano in «%2$@». Se le due parti hanno cambiato le stesse righe, il merge si ferma sui conflitti da risolvere.", name, into),
            okTitle: L("Unisci"), scriptable: true) else { return }
        runWithRemote(title: L("Merge in corso")) { try Git.merge(name, in: $0, cancellation: $1) }
    }

    /// The history of a branch or tag not checked out, in the other panel.
    @objc func gitHistoryOf(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        other.showHistory(GitHistoryRequest(root: root, paths: [], follow: false, ref: name))
        switchPanel(nil)
    }

    // MARK: - From a commit of a history

    @objc func gitBranchFromCommit(_ sender: Any?) {
        guard let commit = active.cursorCommit else { return NSSound.beep() }
        newBranch(from: commit.shortHash, commit: commit.hash)
    }

    @objc func gitTagCommit(_ sender: Any?) {
        guard let commit = active.cursorCommit else { return NSSound.beep() }
        newTag(on: commit.shortHash, commit: commit.hash)
    }

    @objc func gitCherryPick(_ sender: Any?) {
        replay(.cherryPick, title: { L("Applicare %1$@ a «%2$@»?", $0, $1) },
               message: L("Un nuovo commit con le stesse modifiche si aggiunge al branch in uso."), okTitle: L("Applica"))
    }

    @objc func gitRevert(_ sender: Any?) {
        replay(.revert, title: { L("Annullare %1$@ in «%2$@»?", $0, $1) },
               message: L("Un nuovo commit toglie le modifiche di quello scelto, che resta nella cronologia."), okTitle: L("Annulla il commit"))
    }

    private func replay(_ kind: GitPending, title: (String, String) -> String, message: String, okTitle: String) {
        guard let commit = active.cursorCommit, let status = active.gitStatus else { return NSSound.beep() }
        let onto = status.branch ?? String(status.commit?.prefix(7) ?? "")
        guard Prompt.confirm(
            title: title(commit.shortHash, onto), message: commit.subject + "\n\n" + message,
            okTitle: okTitle, scriptable: true) else { return }
        runWithRemote(title: kind.rawValue) { try Git.replay(kind, commit: commit.hash, in: $0, cancellation: $1) }
    }

    // MARK: - Tags

    @objc func gitNewTag(_ sender: Any?) {
        guard let commit = active.gitStatus?.commit else { return NSSound.beep() }
        newTag(on: active.gitStatus?.branch ?? String(commit.prefix(7)), commit: commit)
    }

    private func newTag(on place: String, commit: String) {
        guard let root = active.gitRoot else { return }
        guard let name = Prompt.text(
            title: L("Nuovo tag"), message: L("Nome del tag da dare a %@:", place),
            defaultValue: "", okTitle: L("Continua"))?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
        guard let message = Prompt.text(
            title: L("Nuovo tag"), message: L("Messaggio di «%@» (facoltativo):", name),
            defaultValue: "", okTitle: L("Crea")) else { return }
        change(root, { try Git.createTag(name, message: message, at: commit, in: root) })
    }

    @objc func gitPushTag(_ sender: Any?) {
        guard let name = value(of: sender) else { return }
        runWithRemote(title: L("Push in corso")) { try Git.pushTag(name, in: $0, cancellation: $1) }
    }

    @objc func gitDeleteTag(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        guard Prompt.confirm(
            title: L("Eliminare il tag «%@»?", name),
            message: L("Viene eliminato solo qui, non sui remote."), okTitle: L("Elimina"), scriptable: true)
        else { return }
        change(root, { try Git.deleteTag(name, in: root) })
    }

    @objc func gitDeleteBranch(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        guard Prompt.confirm(
            title: L("Eliminare il branch «%@»?", name),
            message: L("Viene eliminato solo qui, non sui remote."), okTitle: L("Elimina"), scriptable: true)
        else { return }
        change(root, { try Git.deleteBranch(name, in: root) }, recover: { [weak self] error in
            // Git holds on to commits that are nowhere else: ask again, plainly.
            guard Git.isUnmerged(error) else { return false }
            if Prompt.confirm(
                title: L("«%@» ha commit che non sono in nessun altro branch", name),
                message: L("Eliminandolo quei commit vanno persi.") + "\n\n" + L("L'operazione non può essere annullata."),
                okTitle: L("Elimina comunque"), destructive: true, scriptable: true) {
                // After this one has ended: one git command at a time.
                DispatchQueue.main.async {
                    self?.change(root, { try Git.deleteBranch(name, force: true, in: root) })
                }
            }
            return true
        })
    }

    // MARK: - Stash

    @objc func gitStashPush(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        guard let message = Prompt.text(
            title: L("Metti da parte le modifiche"),
            message: L("Tutte le modifiche, anche i file nuovi, vengono tolte dalla cartella e conservate: si riprendono dal menu Stash. Descrizione (facoltativa):"),
            defaultValue: "", okTitle: L("Metti da parte")) else { return }
        change(root, { try Git.stash(message: message, in: root) })
    }

    /// Puts aside the changes of the chosen files only.
    @objc func gitStashChosen(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        let paths = active.gitTargets().map(\.path)
        guard let first = paths.first else { return NSSound.beep() }
        let name = paths.count == 1 ? "«\((first as NSString).lastPathComponent)»" : L("%d elementi", paths.count)
        guard let message = Prompt.text(
            title: L("Metti da parte i file scelti"),
            message: L("Le modifiche di %@ vengono tolte dalla cartella e conservate: si riprendono dal menu Stash. Le altre restano dove sono. Descrizione (facoltativa):", name),
            defaultValue: "", okTitle: L("Metti da parte")) else { return }
        let panel = active
        change(root, { try Git.stash(paths, message: message, in: root) }, then: { panel.clearMarks() })
    }

    @objc func gitStashPop(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        change(root, { try Git.applyStash(name, keep: false, in: root) })
    }

    @objc func gitStashApply(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        change(root, { try Git.applyStash(name, keep: true, in: root) })
    }

    @objc func gitStashShow(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result { try Git.showStash(name, in: root) }
            DispatchQueue.main.async {
                switch outcome {
                case .success(let patch):
                    DiffWindowController.shared.show([DiffSection(title: name, text: patch)], title: name)
                case .failure(let error): Prompt.error(error)
                }
            }
        }
    }

    @objc func gitStashDrop(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        guard Prompt.confirm(
            title: L("Eliminare %@?", name),
            message: L("Le modifiche messe da parte vanno perse.") + "\n\n" + L("L'operazione non può essere annullata."),
            okTitle: L("Elimina"), destructive: true, scriptable: true) else { return }
        change(root, { try Git.dropStash(name, in: root) })
    }

    // MARK: - Remotes

    @objc func gitAddRemote(_ sender: Any?) {
        guard let root = active.gitRoot else { return }
        let taken = ((try? Git.remotes(in: root)) ?? []).map(\.name)
        guard let name = Prompt.text(
            title: L("Aggiungi remote"), message: L("Nome del remote:"),
            defaultValue: taken.contains("origin") ? "" : "origin", okTitle: L("Continua"))?
            .trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
        guard let url = Prompt.text(
            title: L("Aggiungi remote"), message: L("Indirizzo di «%@» (per esempio git@github.com:nome/progetto.git):", name),
            defaultValue: "", okTitle: L("Aggiungi"))?.trimmingCharacters(in: .whitespaces), !url.isEmpty else { return }
        change(root, { try Git.addRemote(name, url: url, in: root) })
    }

    @objc func gitEditRemote(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        let current = ((try? Git.remotes(in: root)) ?? []).first { $0.name == name }?.url ?? ""
        guard let url = Prompt.text(
            title: L("Cambia indirizzo"), message: L("Nuovo indirizzo di «%@»:", name),
            defaultValue: current, okTitle: L("Cambia"))?.trimmingCharacters(in: .whitespaces),
            !url.isEmpty, url != current else { return }
        change(root, { try Git.setRemoteURL(name, url: url, in: root) })
    }

    @objc func gitRemoveRemote(_ sender: Any?) {
        guard let root = active.gitRoot, let name = value(of: sender) else { return }
        guard Prompt.confirm(
            title: L("Rimuovere il remote «%@»?", name),
            message: L("Il repository smette di conoscerlo; ciò che è sul remote resta com'è."),
            okTitle: L("Rimuovi"), scriptable: true) else { return }
        change(root, { try Git.removeRemote(name, in: root) })
    }

    #if DEBUG
    /// For the scripted checks: the items of one of the lists, indented by level.
    func debugGitMenu(_ kind: GitMenuList.Kind) -> String {
        let menu = NSMenu()
        guard fill(menu, with: kind) else { return "  (not in a repository)" }
        func lines(_ menu: NSMenu, _ indent: String) -> [String] {
            menu.items.flatMap { item -> [String] in
                if item.isSeparatorItem { return [indent + "--"] }
                let mark = item.state == .on ? "✓ " : (item.action == nil && item.submenu == nil ? "(off) " : "")
                return [indent + mark + item.title] + (item.submenu.map { lines($0, indent + "    ") } ?? [])
            }
        }
        return lines(menu, "  ").joined(separator: "\n")
    }

    /// Chooses an item of one of the lists by the titles that lead to it
    /// (each may be just the start of a title).
    func debugGitChoose(_ kind: GitMenuList.Kind, path: [String]) -> Bool {
        var menu = NSMenu()
        guard fill(menu, with: kind) else { return false }
        var chosen: NSMenuItem?
        for title in path {
            guard let item = menu.items.first(where: { $0.title.hasPrefix(title) }) else { return false }
            chosen = item
            if let submenu = item.submenu { menu = submenu }
        }
        guard let chosen, let action = chosen.action else { return false }
        return NSApp.sendAction(action, to: self, from: chosen)
    }
    #endif
}
