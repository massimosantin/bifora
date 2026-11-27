import AppKit

/// The menu bar. Every command is sent down the responder chain (target nil)
/// and lands on `MainWindowController`, so menus, function keys and the
/// button bar all share one implementation.
@MainActor
enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()
        for menu in [appMenu(), fileMenu(), editMenu(), markMenu(), viewMenu(), tabsMenu(), commandsMenu(), goMenu(), windowMenu()] {
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        return main
    }

    // MARK: - Menus

    private static func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Bifora")
        menu.addItem(item("Informazioni su Bifora", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item("Nascondi Bifora", #selector(NSApplication.hide(_:)), "h"))
        menu.addItem(item("Nascondi altre", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item("Mostra tutte", #selector(NSApplication.unhideAllApplications(_:)), "", []))
        menu.addItem(.separator())
        menu.addItem(item("Esci da Bifora", #selector(NSApplication.terminate(_:)), "q"))
        return menu
    }

    private static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(item("Apri", #selector(MainWindowController.openItem(_:)), arrow(NSDownArrowFunctionKey)))
        menu.addItem(item("Mostra contenuto pacchetto", #selector(MainWindowController.showPackageContents(_:)), arrow(NSDownArrowFunctionKey), [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Visualizza", #selector(MainWindowController.viewFile(_:)), fkey(3), []))
        menu.addItem(item("Modifica", #selector(MainWindowController.editFile(_:)), fkey(4), []))
        menu.addItem(item("Copia…", #selector(MainWindowController.copyFiles(_:)), fkey(5), []))
        menu.addItem(item("Sposta/Rinomina…", #selector(MainWindowController.moveFiles(_:)), fkey(6), []))
        menu.addItem(item("Rinomina…", #selector(MainWindowController.renameFile(_:)), fkey(6), [.shift]))
        menu.addItem(item("Nuova cartella…", #selector(MainWindowController.newFolder(_:)), fkey(7), []))
        menu.addItem(.separator())
        menu.addItem(item("Comprimi…", #selector(MainWindowController.packFiles(_:)), fkey(5), [.option]))
        menu.addItem(item("Estrai…", #selector(MainWindowController.unpackFiles(_:)), fkey(9), [.option]))
        menu.addItem(.separator())
        menu.addItem(item("Sposta nel Cestino", #selector(MainWindowController.trashFiles(_:)), fkey(8), []))
        let altTrash = item("Sposta nel Cestino", #selector(MainWindowController.trashFiles(_:)), "\u{8}")
        altTrash.isAlternate = false
        altTrash.isHidden = true
        altTrash.allowsKeyEquivalentWhenHidden = true
        menu.addItem(altTrash)
        menu.addItem(item("Elimina definitivamente…", #selector(MainWindowController.deleteFiles(_:)), fkey(8), [.shift]))
        menu.addItem(.separator())
        menu.addItem(item("Mostra nel Finder", #selector(MainWindowController.revealInFinder(_:)), "r", [.command, .shift]))
        menu.addItem(item("Copia percorso", #selector(MainWindowController.copyPath(_:)), "c", [.command, .option]))
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Composizione")
        menu.addItem(item("Annulla", Selector(("undo:")), "z"))
        menu.addItem(item("Ripristina", Selector(("redo:")), "z", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Taglia", #selector(NSText.cut(_:)), "x"))
        menu.addItem(item("Copia", #selector(NSText.copy(_:)), "c"))
        menu.addItem(item("Incolla", #selector(NSText.paste(_:)), "v"))
        menu.addItem(item("Seleziona tutto", #selector(NSResponder.selectAll(_:)), "a"))
        return menu
    }

    private static func markMenu() -> NSMenu {
        let menu = NSMenu(title: "Selezione")
        menu.addItem(item("Seleziona gruppo…", #selector(MainWindowController.markGroup(_:)), "+"))
        menu.addItem(item("Deseleziona gruppo…", #selector(MainWindowController.unmarkGroup(_:)), "-"))
        menu.addItem(item("Inverti selezione", #selector(MainWindowController.invertMarks(_:)), "*"))
        menu.addItem(.separator())
        menu.addItem(item("Seleziona tutto", #selector(MainWindowController.markAll(_:)), "", []))
        menu.addItem(item("Deseleziona tutto", #selector(MainWindowController.unmarkAll(_:)), "a", [.command, .shift]))
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "Vista")
        menu.addItem(item("Aggiorna", #selector(MainWindowController.refresh(_:)), "r"))
        menu.addItem(item("Mostra file nascosti", #selector(MainWindowController.toggleHidden(_:)), ".", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Ordina per nome", #selector(MainWindowController.sortByName(_:)), fkey(3), [.control]))
        menu.addItem(item("Ordina per estensione", #selector(MainWindowController.sortByExt(_:)), fkey(4), [.control]))
        menu.addItem(item("Ordina per data", #selector(MainWindowController.sortByDate(_:)), fkey(5), [.control]))
        menu.addItem(item("Ordina per dimensione", #selector(MainWindowController.sortBySize(_:)), fkey(6), [.control]))
        menu.addItem(.separator())
        menu.addItem(item("Scambia pannelli", #selector(MainWindowController.swapPanels(_:)), "u"))
        menu.addItem(item("Destinazione = origine", #selector(MainWindowController.syncPanels(_:)), "e"))
        menu.addItem(item("Cambia pannello", #selector(MainWindowController.switchPanel(_:)), "", []))
        menu.addItem(.separator())
        // AppKit renames this one to "Nascondi…" while the toolbar is visible.
        menu.addItem(item("Mostra barra strumenti", #selector(NSWindow.toggleToolbarShown(_:)), "", []))
        menu.addItem(item("Personalizza barra strumenti…", #selector(NSWindow.runToolbarCustomizationPalette(_:)), "", []))
        return menu
    }

    private static func tabsMenu() -> NSMenu {
        let menu = NSMenu(title: "Schede")
        menu.addItem(item("Nuova scheda", #selector(MainWindowController.newPanelTab(_:)), "t"))
        menu.addItem(item("Apri cartella in una nuova scheda", #selector(MainWindowController.openInNewTab(_:)), "\r"))
        menu.addItem(.separator())
        menu.addItem(item("Chiudi scheda", #selector(MainWindowController.closePanelTab(_:)), "w"))
        menu.addItem(item("Chiudi le altre schede", #selector(MainWindowController.closeOtherPanelTabs(_:)), "w", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item("Scheda successiva", #selector(MainWindowController.nextPanelTab(_:)), "\t", [.control]))
        menu.addItem(item("Scheda precedente", #selector(MainWindowController.previousPanelTab(_:)), "\t", [.control, .shift]))
        return menu
    }

    private static func commandsMenu() -> NSMenu {
        let menu = NSMenu(title: "Comandi")
        menu.addItem(item("Riga di comando", #selector(MainWindowController.focusCommandLine(_:)), "l"))
        menu.addItem(item("Inserisci nome del file", #selector(MainWindowController.insertNameIntoCommandLine(_:)), "\r", [.control]))
        menu.addItem(item("Inserisci percorso del file", #selector(MainWindowController.insertPathIntoCommandLine(_:)), "\r", [.control, .shift]))
        menu.addItem(item("Inserisci cartella corrente", #selector(MainWindowController.insertDirectoryIntoCommandLine(_:)), "p", [.control]))
        menu.addItem(.separator())
        menu.addItem(item("Esegui", #selector(MainWindowController.runCommandLine(_:)), "", []))
        menu.addItem(item("Esegui nel Terminale", #selector(MainWindowController.runCommandLineInTerminal(_:)), "", []))
        menu.addItem(item("Interrompi comando", #selector(MainWindowController.stopCommand(_:)), "c", [.control]))
        menu.addItem(.separator())
        menu.addItem(item("Mostra output dei comandi", #selector(MainWindowController.toggleConsole(_:)), "o", [.control]))
        menu.addItem(item("Cancella output", #selector(MainWindowController.clearConsole(_:)), "k"))
        menu.addItem(.separator())
        menu.addItem(item("Apri il Terminale qui", #selector(MainWindowController.openTerminalHere(_:)), "t", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item("Scrivi nella riga di comando dai pannelli", #selector(MainWindowController.toggleTypeToCommandLine(_:)), "", []))
        return menu
    }

    private static func goMenu() -> NSMenu {
        let menu = NSMenu(title: "Vai")
        menu.addItem(item("Volumi del pannello sinistro", #selector(MainWindowController.showLeftVolumes(_:)), fkey(1), [.option]))
        menu.addItem(item("Volumi del pannello destro", #selector(MainWindowController.showRightVolumes(_:)), fkey(2), [.option]))
        menu.addItem(.separator())
        menu.addItem(item("Indietro", #selector(MainWindowController.goBack(_:)), arrow(NSLeftArrowFunctionKey), [.option]))
        menu.addItem(item("Avanti", #selector(MainWindowController.goForward(_:)), arrow(NSRightArrowFunctionKey), [.option]))
        menu.addItem(item("Cartella superiore", #selector(MainWindowController.goParent(_:)), arrow(NSUpArrowFunctionKey)))
        menu.addItem(.separator())
        menu.addItem(item("Inizio", #selector(MainWindowController.goHome(_:)), "h", [.command, .shift]))
        menu.addItem(item("Scrivania", #selector(MainWindowController.goDesktop(_:)), "d", [.command, .shift]))
        menu.addItem(item("Documenti", #selector(MainWindowController.goDocuments(_:)), "o", [.command, .shift]))
        menu.addItem(item("Download", #selector(MainWindowController.goDownloads(_:)), "l", [.command, .option]))
        menu.addItem(item("Applicazioni", #selector(MainWindowController.goApplications(_:)), "a", [.command, .option]))
        menu.addItem(item("Volumi", #selector(MainWindowController.goVolumes(_:)), "c", [.command, .shift]))
        menu.addItem(item("Radice del disco", #selector(MainWindowController.goRoot(_:)), "/", [.command]))
        menu.addItem(.separator())
        menu.addItem(item("Vai alla cartella…", #selector(MainWindowController.goToFolder(_:)), "g", [.command, .shift]))
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Finestra")
        menu.addItem(item("Contrai", #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item("Ridimensiona", #selector(NSWindow.performZoom(_:)), "", []))
        NSApp.windowsMenu = menu
        return menu
    }

    // MARK: - Helpers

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
