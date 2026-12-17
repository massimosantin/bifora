import AppKit
import BiforaCore

/// Building context menus: items without keys, sent along the responder
/// chain, so the window controller enables them as it does in the menu bar.
@MainActor
enum MenuBuilder {
    static func item(_ title: String, _ action: Selector, tag: Int = 0, represented: Any? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.tag = tag
        item.representedObject = represented
        return item
    }

    static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        holder.submenu = menu
        return holder
    }

    /// What can be made from a commit of a history.
    static func commitItems() -> [NSMenuItem] {
        [
            item(L("Nuovo branch da qui…"), #selector(MainWindowController.gitBranchFromCommit(_:))),
            item(L("Nuovo tag qui…"), #selector(MainWindowController.gitTagCommit(_:))),
            item(L("Applica al branch in uso (cherry-pick)…"), #selector(MainWindowController.gitCherryPick(_:))),
            item(L("Annulla con un nuovo commit (revert)…"), #selector(MainWindowController.gitRevert(_:))),
        ]
    }

    /// Items and separators (nil) in order, with no separator at either end
    /// nor two in a row.
    static func menu(_ entries: [NSMenuItem?]) -> NSMenu {
        let menu = NSMenu()
        for entry in entries {
            if let entry {
                menu.addItem(entry)
            } else if let last = menu.items.last, !last.isSeparatorItem {
                menu.addItem(.separator())
            }
        }
        if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
        return menu
    }
}

// MARK: - The file list

extension PanelViewController {
    /// The right click on a row: what can be done with it, or with the
    /// marked files, as the item is (folder, file, archive) and as the panel
    /// is (in a repository, on a server).
    func contextMenu() -> NSMenu {
        typealias M = MenuBuilder
        let item = cursorItem
        let isFolder = item?.isDirectory == true
        let isArchive = item.map { !$0.isDirectory && Archive.isArchiveName($0.name) } ?? false
        var entries: [NSMenuItem?] = [
            M.item(L("Apri"), #selector(MainWindowController.openItem(_:))),
        ]
        if isFolder {
            entries.append(M.item(L("Apri in una nuova scheda"), #selector(MainWindowController.openInNewTab(_:))))
        }
        entries.append(M.item(L("Apri nell'altro pannello"), #selector(MainWindowController.openInOtherPanel(_:))))
        if !isFolder, remote == nil, archive == nil, let url = item?.url {
            entries.append(openWithMenu(for: url))
        }
        entries += [
            M.item(L("Visualizza"), #selector(MainWindowController.viewFile(_:))),
            M.item(L("Anteprima nell'altro pannello"), #selector(MainWindowController.toggleQuickView(_:))),
            M.item(L("Modifica"), #selector(MainWindowController.editFile(_:))),
            M.item(L("Confronta file"), #selector(MainWindowController.compareFiles(_:))),
            nil,
            M.item(L("Copia…"), #selector(MainWindowController.copyFiles(_:))),
            M.item(L("Sposta/Rinomina…"), #selector(MainWindowController.moveFiles(_:))),
            M.item(L("Rinomina…"), #selector(MainWindowController.renameFile(_:))),
            M.item(L("Rinomina multipla…"), #selector(MainWindowController.multiRename(_:))),
            M.item(L("Sposta nel Cestino"), #selector(MainWindowController.trashFiles(_:))),
            nil,
            isArchive ? M.item(L("Estrai…"), #selector(MainWindowController.unpackFiles(_:))) : nil,
            M.item(L("Comprimi…"), #selector(MainWindowController.packFiles(_:))),
            M.item(L("Comprimi con password…"), #selector(MainWindowController.packFilesWithPassword(_:))),
            nil,
        ]
        if gitLocation != nil, archive == nil, remote == nil {
            entries.append(M.submenu("Git", [
                M.item(L("Aggiungi allo stage"), #selector(MainWindowController.gitStage(_:))),
                M.item(L("Togli dallo stage"), #selector(MainWindowController.gitUnstage(_:))),
                M.item(L("Scarta le modifiche…"), #selector(MainWindowController.gitDiscard(_:))),
                M.item(L("Metti da parte i file scelti…"), #selector(MainWindowController.gitStashChosen(_:))),
                M.item(L("Mostra differenze"), #selector(MainWindowController.gitDiff(_:))),
                M.item(L("Mostra cronologia"), #selector(MainWindowController.gitHistory(_:))),
                M.item(L("Mostra gli autori delle righe (blame)"), #selector(MainWindowController.gitBlame(_:))),
                M.item(L("Apri sul sito del remote"), #selector(MainWindowController.gitOpenOnSite(_:))),
                M.item(L("Aggiungi a .gitignore"), #selector(MainWindowController.gitIgnore(_:))),
                M.item(L("Smetti di tracciare…"), #selector(MainWindowController.gitUntrack(_:))),
                M.item(L("Risolvi conflitto…"), #selector(MainWindowController.gitResolveConflict(_:))),
            ]))
        }
        let commands = Preferences.shared.userCommands
        if !commands.isEmpty, remote == nil {
            entries.append(M.submenu(L("Comandi personali"), commands.enumerated().map { index, command in
                M.item(command.name.isEmpty ? command.command : command.name, #selector(MainWindowController.runUserCommand(_:)), tag: index)
            }))
        }
        entries += [
            nil,
            M.item(L("Mostra nel Finder"), #selector(MainWindowController.revealInFinder(_:))),
            M.item(L("Copia percorso"), #selector(MainWindowController.copyPath(_:))),
            M.item(L("Copia come contesto"), #selector(MainWindowController.copyAsContext(_:))),
            M.item(L("Modifica attributi…"), #selector(MainWindowController.changeAttributes(_:))),
            isFolder ? M.item(L("Calcola la dimensione"), #selector(MainWindowController.computeFolderSize(_:))) : nil,
            isFolder ? nil : M.item(L("Checksum…"), #selector(MainWindowController.showChecksums(_:))),
        ]
        return M.menu(entries)
    }

    /// Apri con: the applications that open the file, its usual one first.
    private func openWithMenu(for url: URL) -> NSMenuItem {
        typealias M = MenuBuilder
        let usual = NSWorkspace.shared.urlForApplication(toOpen: url)
        var apps = NSWorkspace.shared.urlsForApplications(toOpen: url)
        apps.removeAll { $0 == usual }
        apps.sort { FileManager.default.displayName(atPath: $0.path).localizedStandardCompare(FileManager.default.displayName(atPath: $1.path)) == .orderedAscending }
        func entry(_ app: URL, usual: Bool) -> NSMenuItem {
            var title = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            if usual { title = L("%@ (predefinita)", title) }
            let item = M.item(title, #selector(MainWindowController.openWithApplication(_:)), represented: app)
            let icon = NSWorkspace.shared.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            return item
        }
        var items: [NSMenuItem] = []
        if let usual { items.append(entry(usual, usual: true)) }
        if !items.isEmpty && !apps.isEmpty { items.append(.separator()) }
        items += apps.prefix(20).map { entry($0, usual: false) }
        items.append(.separator())
        items.append(M.item(L("Altra applicazione…"), #selector(MainWindowController.openWithOtherApplication(_:))))
        return M.submenu(L("Apri con"), items)
    }

    /// The right click below the rows, or on "..": the folder itself.
    func folderMenu() -> NSMenu {
        typealias M = MenuBuilder
        let sort = M.submenu(L("Ordina"), [
            M.item(L("Per nome"), #selector(MainWindowController.sortByName(_:))),
            M.item(L("Per estensione"), #selector(MainWindowController.sortByExt(_:))),
            M.item(L("Per data"), #selector(MainWindowController.sortByDate(_:))),
            M.item(L("Per dimensione"), #selector(MainWindowController.sortBySize(_:))),
        ])
        return M.menu([
            M.item(L("Nuova cartella…"), #selector(MainWindowController.newFolder(_:))),
            M.item(L("Nuovo file…"), #selector(MainWindowController.newFile(_:))),
            M.item(L("Incolla"), #selector(MainWindowController.paste(_:))),
            nil,
            M.item(L("Aggiorna"), #selector(MainWindowController.refresh(_:))),
            sort,
            M.item(L("Mostra file nascosti"), #selector(MainWindowController.toggleHidden(_:))),
            nil,
            M.item(L("Apri il Terminale qui"), #selector(MainWindowController.openTerminalHere(_:))),
            M.item(L("Avvia l'agente qui"), #selector(MainWindowController.launchAgent(_:))),
            nil,
            M.item(L("Calcola le dimensioni delle cartelle"), #selector(MainWindowController.calculateFolderSizes(_:))),
            M.item(L("Cosa occupa spazio…"), #selector(MainWindowController.showDiskUsage(_:))),
            nil,
            M.item(L("Copia il percorso della cartella"), #selector(MainWindowController.copyFolderPath(_:))),
            M.item(L("Mostra la cartella nel Finder"), #selector(MainWindowController.revealFolder(_:))),
            M.item(L("Aggiungi ai segnalibri"), #selector(MainWindowController.addBookmark(_:))),
        ])
    }

    /// The right click on a commit of a history.
    func commitMenu() -> NSMenu {
        typealias M = MenuBuilder
        return M.menu([
            M.item(L("Apri il commit"), #selector(MainWindowController.openItem(_:))),
            M.item(L("Mostra differenze"), #selector(MainWindowController.gitDiff(_:))),
            M.item(L("Apri sul sito del remote"), #selector(MainWindowController.gitOpenOnSite(_:))),
            nil,
        ] + M.commitItems() + [
            nil,
            M.item(L("Copia l'hash"), #selector(MainWindowController.copyCommitHash(_:))),
            M.item(L("Copia il messaggio"), #selector(MainWindowController.copyCommitMessage(_:))),
        ])
    }
}

// MARK: - The header of a panel

extension PanelViewController {
    /// The folders the one shown is in, up to the disk (or to the root of
    /// the server), to go to one; with Option held, in the other panel.
    /// Then what can be done with the folder shown.
    func pathMenu() -> NSMenu {
        typealias M = MenuBuilder
        var places: [(title: String, url: URL, local: Bool)] = []
        if let remote {
            var location: RemoteLocation? = remote
            while let here = location {
                places.append((here.path == "/" ? here.title + ":/" : here.name, here.url, false))
                location = here.parent
            }
        } else {
            var url = currentURL.standardizedFileURL
            while true {
                let title = url.path == "/" ? FileManager.default.displayName(atPath: "/") : url.lastPathComponent
                places.append((title, url, true))
                if url.path == "/" { break }
                url = url.deletingLastPathComponent()
            }
        }
        let menu = NSMenu()
        for (index, place) in places.enumerated() {
            let item = NSMenuItem(title: place.title, action: #selector(goToAncestor(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = place.url
            item.state = index == 0 ? .on : .off
            let exists = place.local && FileManager.default.fileExists(atPath: place.url.path)
            let icon = exists ? NSWorkspace.shared.icon(forFile: place.url.path)
                : NSImage(systemSymbolName: place.local ? "folder" : "externaldrive.connected.to.line.below", accessibilityDescription: nil) ?? NSImage()
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
            let other = M.item(L("%@ nell'altro pannello", place.title), #selector(MainWindowController.openURLInOtherPanel(_:)), represented: place.url)
            other.image = icon
            other.isAlternate = true
            other.keyEquivalentModifierMask = .option
            menu.addItem(other)
        }
        menu.addItem(.separator())
        let recent = NSMenuItem(title: L("Cartelle recenti"), action: nil, keyEquivalent: "")
        recent.submenu = RecentFolders.shared.menu(current: remote?.url ?? currentURL)
        menu.addItem(recent)
        menu.addItem(.separator())
        for item in [
            M.item(L("Copia il percorso della cartella"), #selector(MainWindowController.copyFolderPath(_:))),
            M.item(L("Apri nell'altro pannello"), #selector(MainWindowController.openURLInOtherPanel(_:)), represented: remote?.url ?? currentURL),
            M.item(L("Apri il Terminale qui"), #selector(MainWindowController.openTerminalHere(_:))),
            M.item(L("Mostra la cartella nel Finder"), #selector(MainWindowController.revealFolder(_:))),
            M.item(L("Aggiungi ai segnalibri"), #selector(MainWindowController.addBookmark(_:))),
        ] { menu.addItem(item) }
        return menu
    }

    @objc func goToAncestor(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        let below = currentURL.standardizedFileURL.path.dropFirst(url.path == "/" ? 1 : url.path.count + 1)
        _ = navigate(to: url, cursorOn: below.split(separator: "/").first.map(String.init))
    }

    /// The right click on the branch: the commands of the repository.
    func branchMenu() -> NSMenu {
        typealias M = MenuBuilder
        let branches = NSMenuItem(title: L("Branch"), action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: L("Branch"))
        submenu.delegate = GitMenuList.branches
        branches.submenu = submenu
        return M.menu([
            M.item(L("Stato"), #selector(MainWindowController.gitShowStatus(_:))),
            M.item(L("Mostra file modificati"), #selector(MainWindowController.gitShowChanges(_:))),
            M.item(L("Commit…"), #selector(MainWindowController.gitCommit(_:))),
            nil,
            M.item(L("Fetch"), #selector(MainWindowController.gitFetch(_:))),
            M.item(L("Pull"), #selector(MainWindowController.gitPull(_:))),
            M.item(L("Push"), #selector(MainWindowController.gitPush(_:))),
            nil,
            branches,
        ])
    }
}

// MARK: - What the new items do

extension MainWindowController {
    /// The folder under the cursor in the other panel; a file, its folder
    /// with the cursor on it.
    @objc func openInOtherPanel(_ sender: Any?) {
        guard let item = active.cursorItem, !item.isParentEntry, !active.isShowingHistory else { return NSSound.beep() }
        if item.isDirectory {
            _ = other.navigate(to: item.url)
        } else {
            _ = other.navigate(to: item.url.deletingLastPathComponent(), cursorOn: item.url.lastPathComponent)
        }
    }

    /// Open With → an application: the marked files, or the one under the cursor.
    @objc func openWithApplication(_ sender: Any?) {
        guard let app = (sender as? NSMenuItem)?.representedObject as? URL else { return }
        let files = active.targets()
        guard !files.isEmpty else { return NSSound.beep() }
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Task { @MainActor in Prompt.error(error) } }
        }
    }

    @objc func openWithOtherApplication(_ sender: Any?) {
        let files = active.targets()
        guard !files.isEmpty, let window else { return NSSound.beep() }
        let panel = NSOpenPanel()
        panel.prompt = L("Apri")
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let app = panel.url else { return }
            NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error { Task { @MainActor in Prompt.error(error) } }
            }
        }
    }

    /// File → New File (Shift+F4): an empty file in the folder of the
    /// active panel, the cursor on it, open in the editor.
    @objc func newFile(_ sender: Any?) {
        let panel = active
        guard !panel.isRemote, panel.archive == nil, !panel.isShowingHistory, !panel.isShowingResults else { return NSSound.beep() }
        guard let typed = Prompt.text(
            title: L("Nuovo file"), message: L("Nome del file da creare in %@:", panel.currentURL.lastPathComponent),
            defaultValue: L("senza titolo.txt"), okTitle: L("Crea"), selectBaseName: true)?
            .trimmingCharacters(in: .whitespaces), !typed.isEmpty, !typed.contains("/") else { return }
        let url = panel.currentURL.appendingPathComponent(typed)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            Prompt.inform(title: L("«%@» esiste già", typed), message: L("Scegli un altro nome."))
            return
        }
        guard FileManager.default.createFile(atPath: url.path, contents: Data()) else {
            Prompt.inform(title: L("Impossibile creare «%@»", typed), message: panel.currentURL.path)
            return
        }
        panel.refresh(cursorOn: typed)
        other.refresh()
        #if DEBUG
        if ProcessInfo.processInfo.environment["BIFORA_SNAPSHOT"] != nil { return }
        #endif
        EditorLauncher.open([url])
    }

    /// A folder (the item's) in the other panel.
    @objc func openURLInOtherPanel(_ sender: Any?) {
        guard let url = (sender as? NSMenuItem)?.representedObject as? URL else { return }
        _ = other.navigate(to: url)
    }

    @objc func copyFolderPath(_ sender: Any?) {
        let shown = active.isRemote ? active.currentURL.absoluteString : active.workingDirectory.path
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(shown, forType: .string)
    }

    @objc func revealFolder(_ sender: Any?) {
        NSWorkspace.shared.activateFileViewerSelecting([active.workingDirectory])
    }

    /// View → Quick Filter (Option+Cmd+F).
    @objc func toggleQuickFilter(_ sender: Any?) {
        guard !active.isShowingHistory else { return NSSound.beep() }
        active.toggleQuickFilter()
    }

    @objc func computeFolderSize(_ sender: Any?) {
        active.computeCursorSize()
    }

    @objc func copyCommitHash(_ sender: Any?) {
        guard let commit = active.cursorCommit else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(commit.hash, forType: .string)
    }

    @objc func copyCommitMessage(_ sender: Any?) {
        guard let commit = active.cursorCommit else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(commit.subject, forType: .string)
    }
}
