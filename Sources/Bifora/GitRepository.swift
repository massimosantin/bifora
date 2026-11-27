import AppKit
import BiforaCore

/// The submenus of the Git menu that list what a repository has: they are
/// filled when opened, by the window whose active panel is in it.
@MainActor
final class GitMenuList: NSObject, NSMenuDelegate {
    enum Kind {
        case branches, stashes, remotes
    }

    static let branches = GitMenuList(.branches)
    static let stashes = GitMenuList(.stashes)
    static let remotes = GitMenuList(.remotes)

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

/// Fetch, pull and push, and what the Branch, Stash and Remote submenus do.
extension MainWindowController {
    // MARK: - Talking to the remotes

    /// Runs a git command that may take long, with a sheet to stop it.
    /// What git said goes to the output pane.
    private func runWithRemote(title: String, _ work: @escaping (URL, GitCancellation) throws -> GitReport) {
        guard !gitBusy, !isOperationRunning, let root = active.gitRoot else {
            NSSound.beep()
            return
        }
        gitBusy = true
        let cancellation = GitCancellation()
        let sheet = beginOperation(title: title) { cancellation.cancel() }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Result { try work(root, cancellation) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.gitBusy = false
                self.endOperation(sheet)
                switch outcome {
                case .success(let report): self.showInConsole(report, directory: root)
                case .failure(GitError.cancelled): break
                case .failure(let error): Prompt.error(error)
                }
                // A pull changes the files; all of them move the branch.
                self.refresh(nil)
            }
        }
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

    /// Runs a quick git command in the background, then reads everything
    /// again. `recover` gets the error first and returns true if it has
    /// dealt with it; otherwise the error is shown.
    private func change(
        _ root: URL, _ work: @escaping () throws -> Void, recover: ((Error) -> Bool)? = nil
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
                if case .failure(let error) = outcome, recover?(error) != true { Prompt.error(error) }
                self.refresh(nil)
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
        case .remotes: fillRemotes(menu, root: root)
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
        guard let root = active.gitRoot, let status = active.gitStatus else { return }
        let from = status.branch ?? String(status.commit?.prefix(7) ?? "")
        guard let name = Prompt.text(
            title: L("Nuovo branch"), message: L("Nome del branch da creare a partire da %@:", from),
            defaultValue: "", okTitle: L("Crea"))?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
        change(root, { try Git.createBranch(name, in: root) })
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
