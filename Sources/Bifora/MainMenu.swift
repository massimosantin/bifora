import AppKit
import BiforaCore

/// The menu bar. Every command is sent down the responder chain (target nil)
/// and lands on `MainWindowController`, so menus, function keys and the
/// button bar all share one implementation.
@MainActor
enum MainMenu {
    /// Commands → Kubernetes, shown when turned on in Settings → Containers.
    static let kubernetesHolder: NSMenuItem = {
        let holder = NSMenuItem(title: "Kubernetes", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Kubernetes")
        menu.addItem(item(L("Log del contenitore"), #selector(MainWindowController.showPodLog(_:)), "", []))
        menu.addItem(item(L("Log del contenitore precedente"), #selector(MainWindowController.showPreviousPodLog(_:)), "", []))
        menu.addItem(item(L("ConfigMap e Secret…"), #selector(MainWindowController.openConfigData(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Render con Kustomize"), #selector(MainWindowController.renderKustomize(_:)), "", []))
        menu.addItem(item(L("Render con Helm"), #selector(MainWindowController.renderHelm(_:)), "", []))
        menu.addItem(item(L("Confronta col cluster"), #selector(MainWindowController.diffWithCluster(_:)), "", []))
        menu.addItem(item(L("Applica al cluster…"), #selector(MainWindowController.applyToCluster(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Port-forward…"), #selector(MainWindowController.startPortForward(_:)), "", []))
        let running = NSMenuItem(title: L("Port-forward attivi"), action: nil, keyEquivalent: "")
        let runningMenu = NSMenu(title: L("Port-forward attivi"))
        runningMenu.delegate = PortForwardsMenu.shared
        running.submenu = runningMenu
        menu.addItem(running)
        holder.submenu = menu
        return holder
    }()

    /// Shows or hides what Settings → Containers turns on or off.
    static func applyContainers() {
        kubernetesHolder.isHidden = !Preferences.shared.showsKubernetes
    }

    /// Shows or hides the Git menu, as chosen in Settings → For Developers → Git.
    static func applyGit() {
        NSApp.mainMenu?.items.first { $0.submenu?.title == "Git" }?.isHidden = !Preferences.shared.showsGit
    }

    /// Ctrl+O for the pane the command line writes into (the terminal or
    /// the output), Ctrl+Shift+O for the other one.
    static func applyCommandLineMode() {
        let terminalFirst = Preferences.shared.commandLineMode == .terminal
        func find(_ menu: NSMenu?, _ action: Selector) -> NSMenuItem? {
            for item in menu?.items ?? [] {
                if item.action == action { return item }
                if let found = find(item.submenu, action) { return found }
            }
            return nil
        }
        let terminal = find(NSApp.mainMenu, #selector(MainWindowController.toggleTerminal(_:)))
        let output = find(NSApp.mainMenu, #selector(MainWindowController.toggleConsole(_:)))
        terminal?.keyEquivalentModifierMask = terminalFirst ? [.control] : [.control, .shift]
        output?.keyEquivalentModifierMask = terminalFirst ? [.control, .shift] : [.control]
    }

    static func build() -> NSMenu {
        let main = NSMenu()
        for menu in [appMenu(), fileMenu(), editMenu(), markMenu(), viewMenu(), panelsMenu(), toolsMenu(), commandsMenu(), gitMenu(), goMenu(), windowMenu(), helpMenu()] {
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        return main
    }

    // MARK: - Menus

    private static func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Bifora")
        menu.addItem(item(L("Informazioni su Bifora"), #selector(AppDelegate.showAbout(_:)), "", []))
        let updates = item(L("Controlla aggiornamenti…"), #selector(Updates.checkForUpdates(_:)), "", [])
        updates.target = Updates.shared
        menu.addItem(updates)
        menu.addItem(.separator())
        menu.addItem(item(L("Impostazioni…"), #selector(AppDelegate.showSettings(_:)), ","))
        menu.addItem(.separator())
        menu.addItem(item(L("Nascondi Bifora"), #selector(NSApplication.hide(_:)), "h"))
        menu.addItem(item(L("Nascondi altre"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item(L("Mostra tutte"), #selector(NSApplication.unhideAllApplications(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Esci da Bifora"), #selector(NSApplication.terminate(_:)), "q"))
        return menu
    }

    /// What is done with the files of the active panel: open and look,
    /// copy, move and rename, delete, archives, the clipboard.
    private static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: L("File"))
        menu.addItem(item(L("Apri"), #selector(MainWindowController.openItem(_:)), arrow(NSDownArrowFunctionKey)))
        menu.addItem(item(L("Mostra contenuto pacchetto"), #selector(MainWindowController.showPackageContents(_:)), arrow(NSDownArrowFunctionKey), [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item(L("Visualizza"), #selector(MainWindowController.viewFile(_:)), fkey(3), []))
        menu.addItem(item(L("Visualizza con Bifora"), #selector(MainWindowController.viewFileInBifora(_:)), "", []))
        menu.addItem(item(L("Confronta file"), #selector(MainWindowController.compareFiles(_:)), fkey(3), [.shift]))
        menu.addItem(item(L("Modifica"), #selector(MainWindowController.editFile(_:)), fkey(4), []))
        menu.addItem(item(L("Apri la cartella nell'editor"), #selector(MainWindowController.openFolderInEditor(_:)), fkey(4), [.option]))
        menu.addItem(.separator())
        menu.addItem(item(L("Nuova cartella…"), #selector(MainWindowController.newFolder(_:)), fkey(7), []))
        menu.addItem(item(L("Nuovo file…"), #selector(MainWindowController.newFile(_:)), fkey(4), [.shift]))
        menu.addItem(item(L("Copia…"), #selector(MainWindowController.copyFiles(_:)), fkey(5), []))
        menu.addItem(item(L("Sposta/Rinomina…"), #selector(MainWindowController.moveFiles(_:)), fkey(6), []))
        menu.addItem(item(L("Rinomina…"), #selector(MainWindowController.renameFile(_:)), fkey(6), [.shift]))
        menu.addItem(item(L("Rinomina multipla…"), #selector(MainWindowController.multiRename(_:)), "m", [.control]))
        menu.addItem(.separator())
        menu.addItem(item(L("Sposta nel Cestino"), #selector(MainWindowController.trashFiles(_:)), fkey(8), []))
        let altTrash = item(L("Sposta nel Cestino"), #selector(MainWindowController.trashFiles(_:)), "\u{8}")
        altTrash.isAlternate = false
        altTrash.isHidden = true
        altTrash.allowsKeyEquivalentWhenHidden = true
        menu.addItem(altTrash)
        menu.addItem(item(L("Elimina definitivamente…"), #selector(MainWindowController.deleteFiles(_:)), fkey(8), [.shift]))
        menu.addItem(.separator())
        menu.addItem(submenu(L("Archivio"), [
            item(L("Comprimi…"), #selector(MainWindowController.packFiles(_:)), fkey(5), [.option]),
            item(L("Comprimi con password…"), #selector(MainWindowController.packFilesWithPassword(_:)), "", []),
            item(L("Estrai…"), #selector(MainWindowController.unpackFiles(_:)), fkey(9), [.option]),
        ]))
        menu.addItem(submenu(L("Copia negli appunti"), [
            item(L("Copia percorso"), #selector(MainWindowController.copyPath(_:)), "c", [.command, .option]),
            item(L("Copia come contesto"), #selector(MainWindowController.copyAsContext(_:)), "c", [.command, .option, .shift]),
        ]))
        menu.addItem(item(L("Mostra nel Finder"), #selector(MainWindowController.revealInFinder(_:)), "r", [.command, .shift]))
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: L("Composizione"))
        menu.addItem(item(L("Annulla azione"), Selector(("undo:")), "z"))
        menu.addItem(item(L("Ripristina"), Selector(("redo:")), "z", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item(L("Taglia"), #selector(NSText.cut(_:)), "x"))
        menu.addItem(item(L("Copia"), #selector(NSText.copy(_:)), "c"))
        menu.addItem(item(L("Incolla"), #selector(NSText.paste(_:)), "v"))
        menu.addItem(item(L("Seleziona tutto"), #selector(NSResponder.selectAll(_:)), "a"))
        return menu
    }

    private static func markMenu() -> NSMenu {
        let menu = NSMenu(title: L("Selezione"))
        menu.addItem(item(L("Seleziona gruppo…"), #selector(MainWindowController.markGroup(_:)), "+"))
        menu.addItem(item(L("Deseleziona gruppo…"), #selector(MainWindowController.unmarkGroup(_:)), "-"))
        menu.addItem(item(L("Inverti selezione"), #selector(MainWindowController.invertMarks(_:)), "*"))
        menu.addItem(.separator())
        menu.addItem(item(L("Seleziona tutto"), #selector(MainWindowController.markAll(_:)), "", []))
        menu.addItem(item(L("Deseleziona tutto"), #selector(MainWindowController.unmarkAll(_:)), "a", [.command, .shift]))
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let menu = NSMenu(title: L("Vista"))
        menu.addItem(item(L("Aggiorna"), #selector(MainWindowController.refresh(_:)), "r"))
        menu.addItem(item(L("Filtro rapido"), #selector(MainWindowController.toggleQuickFilter(_:)), "f", [.command, .option]))
        menu.addItem(item(L("Anteprima nell'altro pannello"), #selector(MainWindowController.toggleQuickView(_:)), "q", [.control]))
        menu.addItem(item(L("Mostra file nascosti"), #selector(MainWindowController.toggleHidden(_:)), ".", [.command, .shift]))
        menu.addItem(item(L("Evidenzia le modifiche da adesso"), #selector(MainWindowController.toggleRecentMark(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Ordina per nome"), #selector(MainWindowController.sortByName(_:)), fkey(3), [.control]))
        menu.addItem(item(L("Ordina per estensione"), #selector(MainWindowController.sortByExt(_:)), fkey(4), [.control]))
        menu.addItem(item(L("Ordina per data"), #selector(MainWindowController.sortByDate(_:)), fkey(5), [.control]))
        menu.addItem(item(L("Ordina per dimensione"), #selector(MainWindowController.sortBySize(_:)), fkey(6), [.control]))
        menu.addItem(item(L("Calcola le dimensioni delle cartelle"), #selector(MainWindowController.calculateFolderSizes(_:)), "\r", [.command, .option]))
        menu.addItem(.separator())
        // AppKit renames this one to "Nascondi…" while the toolbar is visible.
        menu.addItem(item(L("Mostra barra strumenti"), #selector(NSWindow.toggleToolbarShown(_:)), "", []))
        menu.addItem(item(L("Personalizza barra strumenti…"), #selector(NSWindow.runToolbarCustomizationPalette(_:)), "", []))
        return menu
    }

    /// The two panels and their tabs.
    private static func panelsMenu() -> NSMenu {
        let menu = NSMenu(title: L("Pannelli"))
        menu.addItem(item(L("Nuova scheda"), #selector(MainWindowController.newPanelTab(_:)), "t"))
        menu.addItem(item(L("Apri cartella in una nuova scheda"), #selector(MainWindowController.openInNewTab(_:)), "\r"))
        menu.addItem(item(L("Chiudi scheda"), #selector(MainWindowController.closePanelTab(_:)), "w"))
        menu.addItem(item(L("Chiudi le altre schede"), #selector(MainWindowController.closeOtherPanelTabs(_:)), "w", [.command, .option]))
        menu.addItem(item(L("Riapri la scheda chiusa"), #selector(MainWindowController.reopenClosedTab(_:)), "t", [.command, .shift]))
        menu.addItem(item(L("Scheda successiva"), #selector(MainWindowController.nextPanelTab(_:)), "\t", [.control]))
        menu.addItem(item(L("Scheda precedente"), #selector(MainWindowController.previousPanelTab(_:)), "\t", [.control, .shift]))
        menu.addItem(.separator())
        menu.addItem(item(L("Cambia pannello"), #selector(MainWindowController.switchPanel(_:)), "", []))
        menu.addItem(item(L("Scambia pannelli"), #selector(MainWindowController.swapPanels(_:)), "u"))
        menu.addItem(item(L("Destinazione = origine"), #selector(MainWindowController.syncPanels(_:)), "e"))
        return menu
    }

    /// Searching, comparing, disk space and the small tools on files.
    private static func toolsMenu() -> NSMenu {
        let menu = NSMenu(title: L("Strumenti"))
        menu.addItem(item(L("Cerca file…"), #selector(MainWindowController.findFiles(_:)), "f"))
        // Option+F7 opens it too.
        let altFind = item(L("Cerca file…"), #selector(MainWindowController.findFiles(_:)), fkey(7), [.option])
        altFind.isHidden = true
        altFind.allowsKeyEquivalentWhenHidden = true
        menu.addItem(altFind)
        menu.addItem(item(L("Cerca nel testo…"), #selector(MainWindowController.searchInFiles(_:)), "f", [.command, .shift]))
        menu.addItem(item(L("Cerca con Spotlight…"), #selector(MainWindowController.findWithSpotlight(_:)), "f", [.command, .option, .shift]))
        menu.addItem(.separator())
        menu.addItem(item(L("Confronta cartelle"), #selector(MainWindowController.compareDirectories(_:)), fkey(2), [.shift]))
        menu.addItem(item(L("Sincronizza cartelle…"), #selector(MainWindowController.synchronizeDirectories(_:)), "s", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item(L("Cosa occupa spazio…"), #selector(MainWindowController.showDiskUsage(_:)), "", []))
        menu.addItem(item(L("Pulisci le cartelle di build…"), #selector(MainWindowController.cleanUpBuildFolders(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Modifica attributi…"), #selector(MainWindowController.changeAttributes(_:)), "i"))
        menu.addItem(item(L("Checksum…"), #selector(MainWindowController.showChecksums(_:)), "", []))
        menu.addItem(item(L("Crea collegamento simbolico…"), #selector(MainWindowController.makeSymbolicLink(_:)), fkey(5), [.control, .shift]))
        menu.addItem(item(L("Rendi eseguibile o no"), #selector(MainWindowController.toggleExecutable(_:)), "", []))
        return menu
    }

    private static func commandsMenu() -> NSMenu {
        let menu = NSMenu(title: L("Comandi"))
        menu.addItem(item(L("Riga di comando"), #selector(MainWindowController.focusCommandLine(_:)), "l"))
        menu.addItem(item(L("Inserisci nome del file"), #selector(MainWindowController.insertNameIntoCommandLine(_:)), "\r", [.control]))
        menu.addItem(item(L("Inserisci percorso del file"), #selector(MainWindowController.insertPathIntoCommandLine(_:)), "\r", [.control, .shift]))
        menu.addItem(item(L("Inserisci cartella corrente"), #selector(MainWindowController.insertDirectoryIntoCommandLine(_:)), "p", [.control]))
        menu.addItem(.separator())
        menu.addItem(item(L("Esegui"), #selector(MainWindowController.runCommandLine(_:)), "", []))
        menu.addItem(item(L("Esegui nel Terminale"), #selector(MainWindowController.runCommandLineInTerminal(_:)), "", []))
        menu.addItem(item(L("Interrompi comando"), #selector(MainWindowController.stopCommand(_:)), "c", [.control]))
        menu.addItem(.separator())
        menu.addItem(item(L("Mostra il terminale"), #selector(MainWindowController.toggleTerminal(_:)), "o", [.control]))
        menu.addItem(item(L("Terminale o pannelli"), #selector(MainWindowController.switchTerminalFocus(_:)), "o", [.control, .command]))
        menu.addItem(item(L("Terminale a tutta finestra"), #selector(MainWindowController.toggleTerminalFullWindow(_:)), "o", [.control, .option]))
        menu.addItem(item(L("Stacca il terminale in una finestra"), #selector(MainWindowController.detachTerminal(_:)), "o", [.control, .option, .command]))
        menu.addItem(item(L("Mostra output dei comandi"), #selector(MainWindowController.toggleConsole(_:)), "o", [.control, .shift]))
        menu.addItem(item(L("Cancella output"), #selector(MainWindowController.clearConsole(_:)), "k"))
        menu.addItem(.separator())
        menu.addItem(kubernetesHolder)
        let userHolder = NSMenuItem(title: L("Comandi personali"), action: nil, keyEquivalent: "")
        let userMenu = NSMenu(title: L("Comandi personali"))
        UserCommandsMenu.shared.attach(userMenu)
        userHolder.submenu = userMenu
        menu.addItem(userHolder)
        let projectHolder = NSMenuItem(title: L("Comandi del progetto"), action: nil, keyEquivalent: "")
        let projectMenu = NSMenu(title: L("Comandi del progetto"))
        // Filled when opened, from the project files around the active panel.
        projectMenu.delegate = ProjectCommandsMenu.shared
        projectHolder.submenu = projectMenu
        menu.addItem(projectHolder)
        menu.addItem(item(L("Ripeti l'ultimo comando del progetto"), #selector(MainWindowController.repeatProjectCommand(_:)), "r", [.command, .control]))
        menu.addItem(.separator())
        menu.addItem(item(L("Apri il Terminale qui"), #selector(MainWindowController.openTerminalHere(_:)), "t", [.command, .option]))
        menu.addItem(item(L("Avvia l'agente qui"), #selector(MainWindowController.launchAgent(_:)), "a", [.command, .control]))
        menu.addItem(.separator())
        menu.addItem(item(L("Scrivi nella riga di comando dai pannelli"), #selector(MainWindowController.toggleTypeToCommandLine(_:)), "", []))
        return menu
    }

    /// In the menu bar when turned on (`applyGit`); its items are available
    /// only while the active panel is inside a repository.
    private static func gitMenu() -> NSMenu {
        let menu = NSMenu(title: "Git")
        // The two that make a repository are the only ones for a folder
        // that is not in one.
        menu.addItem(item(L("Crea repository…"), #selector(MainWindowController.gitInit(_:)), "", []))
        menu.addItem(item(L("Clona repository…"), #selector(MainWindowController.gitClone(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Aggiungi allo stage"), #selector(MainWindowController.gitStage(_:)), "s", [.control]))
        menu.addItem(item(L("Togli dallo stage"), #selector(MainWindowController.gitUnstage(_:)), "u", [.control]))
        menu.addItem(item(L("Aggiungi tutto allo stage"), #selector(MainWindowController.gitStageAll(_:)), "", []))
        menu.addItem(item(L("Scarta le modifiche…"), #selector(MainWindowController.gitDiscard(_:)), "", []))
        menu.addItem(item(L("Aggiungi a .gitignore"), #selector(MainWindowController.gitIgnore(_:)), "", []))
        menu.addItem(item(L("Smetti di tracciare…"), #selector(MainWindowController.gitUntrack(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Commit…"), #selector(MainWindowController.gitCommit(_:)), "k", [.command, .shift]))
        // Named after what stopped, while something is (`validateMenuItem`).
        menu.addItem(item(GitText.continueTitle(nil), #selector(MainWindowController.gitContinue(_:)), "", []))
        menu.addItem(item(GitText.abortTitle(nil), #selector(MainWindowController.gitAbort(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Stato"), #selector(MainWindowController.gitShowStatus(_:)), "t", [.control]))
        menu.addItem(item(L("Mostra differenze"), #selector(MainWindowController.gitDiff(_:)), fkey(3), [.option]))
        menu.addItem(item(L("Mostra file modificati"), #selector(MainWindowController.gitShowChanges(_:)), "g", [.control]))
        menu.addItem(item(L("Mostra cronologia"), #selector(MainWindowController.gitHistory(_:)), "l", [.control]))
        menu.addItem(item(L("Mostra gli autori delle righe (blame)"), #selector(MainWindowController.gitBlame(_:)), "", []))
        // What the right click on a commit offers, for the keyboard.
        menu.addItem(MenuBuilder.submenu(L("Commit sotto il cursore"), MenuBuilder.commitItems()))
        menu.addItem(item(L("Confronta con un branch o un commit…"), #selector(MainWindowController.gitCompareWithRef(_:)), "", []))
        menu.addItem(item(L("Risolvi conflitto…"), #selector(MainWindowController.gitResolveConflict(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Fetch"), #selector(MainWindowController.gitFetch(_:)), "", []))
        menu.addItem(item(L("Pull"), #selector(MainWindowController.gitPull(_:)), "", []))
        menu.addItem(item(L("Push"), #selector(MainWindowController.gitPush(_:)), "", []))
        menu.addItem(item(L("Apri sul sito del remote"), #selector(MainWindowController.gitOpenOnSite(_:)), "", []))
        menu.addItem(.separator())
        // Filled when opened, with what the repository has then.
        for (title, list) in [(L("Branch"), GitMenuList.branches), (L("Stash"), .stashes), (L("Tag"), .tags), (L("Remote"), .remotes), (L("Worktree"), .worktrees)] {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            submenu.delegate = list
            holder.submenu = submenu
            menu.addItem(holder)
        }
        return menu
    }

    private static func goMenu() -> NSMenu {
        let menu = NSMenu(title: L("Vai"))
        menu.addItem(item(L("Volumi del pannello sinistro"), #selector(MainWindowController.showLeftVolumes(_:)), fkey(1), [.option]))
        menu.addItem(item(L("Volumi del pannello destro"), #selector(MainWindowController.showRightVolumes(_:)), fkey(2), [.option]))
        menu.addItem(.separator())
        menu.addItem(item(L("Indietro"), #selector(MainWindowController.goBack(_:)), arrow(NSLeftArrowFunctionKey), [.option]))
        menu.addItem(item(L("Avanti"), #selector(MainWindowController.goForward(_:)), arrow(NSRightArrowFunctionKey), [.option]))
        menu.addItem(item(L("Cartella superiore"), #selector(MainWindowController.goParent(_:)), arrow(NSUpArrowFunctionKey)))
        menu.addItem(.separator())
        menu.addItem(item(L("Inizio"), #selector(MainWindowController.goHome(_:)), "h", [.command, .shift]))
        menu.addItem(item(L("Scrivania"), #selector(MainWindowController.goDesktop(_:)), "d", [.command, .shift]))
        menu.addItem(item(L("Documenti"), #selector(MainWindowController.goDocuments(_:)), "o", [.command, .shift]))
        menu.addItem(item(L("Download"), #selector(MainWindowController.goDownloads(_:)), "l", [.command, .option]))
        menu.addItem(item(L("Applicazioni"), #selector(MainWindowController.goApplications(_:)), "a", [.command, .option]))
        menu.addItem(item(L("Volumi"), #selector(MainWindowController.goVolumes(_:)), "c", [.command, .shift]))
        menu.addItem(item(L("Radice del disco"), #selector(MainWindowController.goRoot(_:)), "/", [.command]))
        menu.addItem(.separator())
        menu.addItem(item(L("Vai alla cartella…"), #selector(MainWindowController.goToFolder(_:)), "g", [.command, .shift]))
        menu.addItem(item(L("Vai al file…"), #selector(MainWindowController.quickOpen(_:)), "p"))
        menu.addItem(item(L("Cartelle recenti…"), #selector(MainWindowController.showRecentFolders(_:)), arrow(NSDownArrowFunctionKey), [.option]))
        menu.addItem(item(L("Connetti a un server SFTP…"), #selector(MainWindowController.connectSFTP(_:)), "k", [.command, .control]))
        menu.addItem(item(L("Apri un contenitore Docker…"), #selector(MainWindowController.openContainer(_:)), "", []))
        menu.addItem(item(L("Apri un pod Kubernetes…"), #selector(MainWindowController.openPod(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Segnalibri"), #selector(MainWindowController.showBookmarks(_:)), "d", [.control]))
        menu.addItem(item(L("Aggiungi ai segnalibri"), #selector(MainWindowController.addBookmark(_:)), "d"))
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: L("Finestra"))
        menu.addItem(item(L("Contrai"), #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item(L("Ridimensiona"), #selector(NSWindow.performZoom(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Operazioni in corso"), #selector(AppDelegate.showOperations(_:)), "o", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item(L("Porta tutto in primo piano"), #selector(NSApplication.arrangeInFront(_:)), "", []))
        NSApp.windowsMenu = menu
        return menu
    }

    /// The manual, the keys, what is new, and the project.
    private static func helpMenu() -> NSMenu {
        let menu = NSMenu(title: L("Aiuto"))
        menu.addItem(item(L("Manuale di Bifora"), #selector(AppDelegate.showManual(_:)), "?"))
        menu.addItem(item(L("Scorciatoie da tastiera"), #selector(AppDelegate.showShortcuts(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Novità di questa versione"), #selector(AppDelegate.showReleaseNotes(_:)), "", []))
        menu.addItem(item(L("Bifora su GitHub"), #selector(AppDelegate.showRepository(_:)), "", []))
        menu.addItem(item(L("Segnala un problema…"), #selector(AppDelegate.reportIssue(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item(L("Riconoscimenti"), #selector(AppDelegate.showAcknowledgements(_:)), "", []))
        NSApp.helpMenu = menu
        return menu
    }

    // MARK: - Helpers

    /// An item that opens a submenu of `items`.
    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        holder.submenu = menu
        return holder
    }

    private static func item(
        _ title: String, _ action: Selector?, _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private static func fkey(_ number: Int) -> String {
        arrow(NSF1FunctionKey + number - 1)
    }

    private static func arrow(_ code: Int) -> String {
        UnicodeScalar(code).map { String(Character($0)) } ?? ""
    }
}
