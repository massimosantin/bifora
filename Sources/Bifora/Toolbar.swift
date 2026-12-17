import AppKit
import BiforaCore

/// One button of the toolbar: a command `MainWindowController` already
/// implements for the menus and the keyboard.
struct ToolbarCommand {
    let identifier: NSToolbarItem.Identifier
    /// Short name, shown under the icon and in the customisation sheet.
    let label: String
    /// What the button does, with its keyboard shortcut.
    let toolTip: String
    /// SF Symbol name.
    let symbol: String
    let action: Selector

    init(_ identifier: String, _ label: String, _ toolTip: String, _ symbol: String, _ action: Selector) {
        self.identifier = NSToolbarItem.Identifier(identifier)
        self.label = label
        self.toolTip = toolTip
        self.symbol = symbol
        self.action = action
    }
}

/// The button bar at the top of the window. It is a standard macOS toolbar,
/// so the user can rearrange it (right click → customise) and the system
/// remembers the arrangement.
@MainActor
enum MainToolbar {
    static let identifier = "MainToolbar"

    static let commands: [ToolbarCommand] = [
        ToolbarCommand("goBack", L("Indietro"), L("Cartella precedente (⌥←)"),
                       "chevron.left", #selector(MainWindowController.goBack(_:))),
        ToolbarCommand("goForward", L("Avanti"), L("Cartella successiva (⌥→)"),
                       "chevron.right", #selector(MainWindowController.goForward(_:))),
        ToolbarCommand("goParent", L("Su"), L("Cartella superiore (⌘↑)"),
                       "arrow.up", #selector(MainWindowController.goParent(_:))),
        ToolbarCommand("goHome", L("Inizio"), L("Cartella Inizio (⇧⌘H)"),
                       "house", #selector(MainWindowController.goHome(_:))),
        ToolbarCommand("goToFolder", L("Vai a"), L("Vai alla cartella… (⇧⌘G)"),
                       "arrow.turn.down.right", #selector(MainWindowController.goToFolder(_:))),
        ToolbarCommand("refresh", L("Aggiorna"), L("Rilegge le cartelle (F2)"),
                       "arrow.clockwise", #selector(MainWindowController.refresh(_:))),

        ToolbarCommand("showBookmarks", L("Segnalibri"), L("Mostra i segnalibri (⌃D)"),
                       "star", #selector(MainWindowController.showBookmarks(_:))),
        ToolbarCommand("findFiles", L("Cerca"), L("Cerca file (⌘F)"),
                       "magnifyingglass", #selector(MainWindowController.findFiles(_:))),

        ToolbarCommand("compareDirectories", L("Confronta"), L("Seleziona nei due pannelli i file che mancano dall'altra parte o sono più recenti (⇧F2)"),
                       "square.split.2x1", #selector(MainWindowController.compareDirectories(_:))),
        ToolbarCommand("synchronizeDirectories", L("Sincronizza"), L("Confronta e sincronizza le cartelle dei due pannelli (⌥⌘S)"),
                       "arrow.left.arrow.right.circle", #selector(MainWindowController.synchronizeDirectories(_:))),

        ToolbarCommand("newPanelTab", L("Nuova scheda"), L("Nuova scheda sulla stessa cartella (⌘T)"),
                       "plus.rectangle.on.rectangle", #selector(MainWindowController.newPanelTab(_:))),
        ToolbarCommand("swapPanels", L("Scambia"), L("Scambia i due pannelli (⌘U)"),
                       "arrow.left.arrow.right", #selector(MainWindowController.swapPanels(_:))),
        ToolbarCommand("syncPanels", L("Uguaglia"), L("Apre nell'altro pannello la stessa cartella (⌘E)"),
                       "equal.circle", #selector(MainWindowController.syncPanels(_:))),
        ToolbarCommand("toggleRecentMark", L("Da adesso"), L("Evidenzia i file modificati da questo momento"),
                       "clock.badge", #selector(MainWindowController.toggleRecentMark(_:))),
        ToolbarCommand("toggleHidden", L("File nascosti"), L("Mostra o nasconde i file nascosti (⇧⌘.)"),
                       hiddenSymbol(shown: false), #selector(MainWindowController.toggleHidden(_:))),

        ToolbarCommand("viewFile", L("Visualizza"), L("Anteprima del file (F3)"),
                       "doc.text.magnifyingglass", #selector(MainWindowController.viewFile(_:))),
        ToolbarCommand("copyAsContext", L("Contesto"), L("Copia i file con il loro percorso, per una chat con un modello linguistico (⌥⇧⌘C)"),
                       "doc.on.clipboard", #selector(MainWindowController.copyAsContext(_:))),
        ToolbarCommand("searchInFiles", L("Cerca nel testo"), L("Cerca un testo nelle righe dei file (⇧⌘F)"),
                       "text.magnifyingglass", #selector(MainWindowController.searchInFiles(_:))),
        ToolbarCommand("compareFiles", L("Confronta file"), L("Confronta due file riga per riga (⇧F3)"),
                       "rectangle.split.2x1", #selector(MainWindowController.compareFiles(_:))),
        ToolbarCommand("openFolderInEditor", L("Progetto"), L("Apre la cartella nell'editor (⌥F4)"),
                       "chevron.left.forwardslash.chevron.right", #selector(MainWindowController.openFolderInEditor(_:))),
        ToolbarCommand("editFile", L("Modifica"), L("Apre il file nell'editor (F4)"),
                       "pencil", #selector(MainWindowController.editFile(_:))),
        ToolbarCommand("copyFiles", L("Copia"), L("Copia nell'altro pannello (F5)"),
                       "doc.on.doc", #selector(MainWindowController.copyFiles(_:))),
        ToolbarCommand("moveFiles", L("Sposta"), L("Sposta o rinomina (F6)"),
                       "arrowshape.turn.up.right", #selector(MainWindowController.moveFiles(_:))),
        ToolbarCommand("renameFile", L("Rinomina"), L("Rinomina il file (⇧F6)"),
                       "character.cursor.ibeam", #selector(MainWindowController.renameFile(_:))),
        ToolbarCommand("multiRename", L("Rinomina multipla"), L("Rinomina più file insieme, con un'anteprima (⌃M)"),
                       "character.textbox", #selector(MainWindowController.multiRename(_:))),
        ToolbarCommand("newFolder", L("Nuova cartella"), L("Crea una cartella (F7)"),
                       "folder.badge.plus", #selector(MainWindowController.newFolder(_:))),
        ToolbarCommand("trashFiles", L("Elimina"), L("Sposta nel Cestino (F8)"),
                       "trash", #selector(MainWindowController.trashFiles(_:))),

        ToolbarCommand("packFiles", L("Comprimi"), L("Comprime i file in un archivio (⌥F5)"),
                       "doc.zipper", #selector(MainWindowController.packFiles(_:))),
        ToolbarCommand("unpackFiles", L("Estrai"), L("Estrae l'archivio (⌥F9)"),
                       "archivebox", #selector(MainWindowController.unpackFiles(_:))),

        ToolbarCommand("markAll", L("Seleziona tutto"), L("Seleziona tutti i file (⌘A)"),
                       "checkmark.circle", #selector(MainWindowController.markAll(_:))),
        ToolbarCommand("invertMarks", L("Inverti"), L("Inverte la selezione (⌘*)"),
                       "circle.lefthalf.filled", #selector(MainWindowController.invertMarks(_:))),
        ToolbarCommand("copyPath", L("Copia percorso"), L("Copia il percorso negli appunti (⌥⌘C)"),
                       "link", #selector(MainWindowController.copyPath(_:))),
        ToolbarCommand("revealInFinder", L("Finder"), L("Mostra nel Finder (⇧⌘R)"),
                       "macwindow", #selector(MainWindowController.revealInFinder(_:))),

        ToolbarCommand("gitShowStatus", L("Stato"), L("Mostra lo stato del repository (⌃T)"),
                       "list.bullet.rectangle", #selector(MainWindowController.gitShowStatus(_:))),
        ToolbarCommand("gitShowChanges", L("Modifiche"), L("Mostra i file modificati del repository (⌃G)"),
                       "arrow.triangle.branch", #selector(MainWindowController.gitShowChanges(_:))),
        ToolbarCommand("gitHistory", L("Cronologia"), L("Mostra la cronologia nell'altro pannello (⌃L)"),
                       "clock.arrow.circlepath", #selector(MainWindowController.gitHistory(_:))),
        ToolbarCommand("gitDiff", L("Differenze"), L("Mostra le differenze dall'ultimo commit (⌥F3)"),
                       "plusminus", #selector(MainWindowController.gitDiff(_:))),
        ToolbarCommand("gitStage", L("Stage"), L("Aggiunge i file allo stage (⌃S)"),
                       "plus.circle", #selector(MainWindowController.gitStage(_:))),
        ToolbarCommand("gitUnstage", L("Togli"), L("Toglie i file dallo stage (⌃U)"),
                       "minus.circle", #selector(MainWindowController.gitUnstage(_:))),
        ToolbarCommand("gitCommit", L("Commit"), L("Crea un commit (⇧⌘K)"),
                       "checkmark.seal", #selector(MainWindowController.gitCommit(_:))),

        ToolbarCommand("gitClone", L("Clona"), L("Clona un repository in questa cartella"),
                       "square.and.arrow.down.on.square", #selector(MainWindowController.gitClone(_:))),
        ToolbarCommand("gitInit", L("Crea repository"), L("Fa di questa cartella un repository git"),
                       "plus.square.on.square", #selector(MainWindowController.gitInit(_:))),
        ToolbarCommand("gitIgnore", L("Ignora"), L("Aggiunge i file a .gitignore"),
                       "nosign", #selector(MainWindowController.gitIgnore(_:))),
        ToolbarCommand("gitFetch", L("Fetch"), L("Scarica le novità dai remote senza toccare i file"),
                       "arrow.triangle.2.circlepath", #selector(MainWindowController.gitFetch(_:))),
        ToolbarCommand("gitPull", L("Pull"), L("Scarica le novità e aggiorna il branch"),
                       "arrow.down.circle", #selector(MainWindowController.gitPull(_:))),
        ToolbarCommand("gitPush", L("Push"), L("Invia i commit del branch al remote"),
                       "arrow.up.circle", #selector(MainWindowController.gitPush(_:))),

        ToolbarCommand("launchAgent", L("Agente"), L("Avvia l'agente nel terminale, in questa cartella (⌃⌘A)"),
                       "sparkles", #selector(MainWindowController.launchAgent(_:))),
        ToolbarCommand("openTerminalHere", L("Terminale"), L("Apre il Terminale in questa cartella (⌥⌘T)"),
                       "terminal", #selector(MainWindowController.openTerminalHere(_:))),
        ToolbarCommand("toggleConsole", L("Terminale"), L("Mostra o nasconde il terminale o l'output, dove scrive la riga di comando (⌃O)"),
                       "rectangle.bottomthird.inset.filled", #selector(MainWindowController.toggleCommandPane(_:))),
    ]

    /// The buttons of a fresh installation. File operations are left to the
    /// function key bar at the bottom, which is always visible.
    static var defaultItems: [NSToolbarItem.Identifier] {
        let names = [
            "goBack", "goForward", "goParent", "goHome", "refresh", "findFiles", "-",
            "newPanelTab", "swapPanels", "syncPanels", "toggleHidden", "-",
            "viewFile", "editFile", "newFolder", "-",
            "gitShowStatus", "gitHistory", "gitDiff", "gitStage", "gitCommit", "gitPull", "gitPush", "<->",
            "openTerminalHere", "toggleConsole",
        ]
        return names.map { name -> NSToolbarItem.Identifier in
            switch name {
            case "-": return .space
            case "<->": return .flexibleSpace
            default: return NSToolbarItem.Identifier(name)
            }
        }.filter(isOffered)
    }

    static var allowedItems: [NSToolbarItem.Identifier] {
        commands.map(\.identifier).filter(isOffered) + [.space, .flexibleSpace]
    }

    private static func isGit(_ identifier: NSToolbarItem.Identifier) -> Bool {
        identifier.rawValue.hasPrefix("git")
    }

    /// The git buttons are there only when the git features are on.
    private static func isOffered(_ identifier: NSToolbarItem.Identifier) -> Bool {
        Preferences.shared.showsGit || !isGit(identifier)
    }

    /// Takes the git buttons out of the toolbar when git is turned off, and
    /// puts the usual ones back, before the flexible space, when turned on.
    static func applyGit(to toolbar: NSToolbar) {
        if !Preferences.shared.showsGit {
            for index in toolbar.items.indices.reversed() where isGit(toolbar.items[index].itemIdentifier) {
                toolbar.removeItem(at: index)
            }
        } else if !toolbar.items.contains(where: { isGit($0.itemIdentifier) }) {
            let start = toolbar.items.firstIndex { $0.itemIdentifier == .flexibleSpace } ?? toolbar.items.count
            for (offset, identifier) in defaultItems.filter(isGit).enumerated() {
                toolbar.insertItem(withItemIdentifier: identifier, at: start + offset)
            }
        }
    }

    static func hiddenSymbol(shown: Bool) -> String {
        shown ? "eye" : "eye.slash"
    }

    static func image(_ symbol: String, description: String) -> NSImage {
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description) {
            return image
        }
        #if DEBUG
        FileHandle.standardError.write(Data("Simbolo mancante: \(symbol)\n".utf8))
        #endif
        return NSImage(named: NSImage.actionTemplateName) ?? NSImage()
    }

    static func makeItem(_ identifier: NSToolbarItem.Identifier, target: AnyObject) -> NSToolbarItem? {
        guard isOffered(identifier), let command = commands.first(where: { $0.identifier == identifier }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = command.label
        item.paletteLabel = command.label
        item.toolTip = command.toolTip
        item.image = image(command.symbol, description: command.label)
        item.isBordered = true
        item.target = target
        item.action = command.action
        return item
    }

    static func make(delegate: NSToolbarDelegate) -> NSToolbar {
        let toolbar = NSToolbar(identifier: identifier)
        toolbar.delegate = delegate
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        return toolbar
    }
}
