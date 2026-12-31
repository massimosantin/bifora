import AppKit
import BiforaCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindowController: MainWindowController?

    /// The window of Bifora, for the menu of the Dock.
    var mainWindow: MainWindowController? { mainWindowController }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        DockMenu.shared.build()
    }

    // Created by main.swift, outside any actor.
    nonisolated override init() {
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Git.trusts = { root, settings in Preferences.acceptsGit(settings, of: root) }
        Updates.shared.start()
        AppTheme.shared.applyMode()
        NSApp.mainMenu = MainMenu.build()
        MainMenu.applyCommandLineMode()
        MainMenu.applyContainers()
        NotificationCenter.default.addObserver(forName: Preferences.containersDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MainMenu.applyContainers() }
        }
        MainMenu.applyGit()
        NotificationCenter.default.addObserver(forName: Preferences.gitDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                MainMenu.applyGit()
                if let toolbar = self?.mainWindowController?.window?.toolbar { MainToolbar.applyGit(to: toolbar) }
            }
        }
        NotificationCenter.default.addObserver(forName: Preferences.commandLineModeDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MainMenu.applyCommandLineMode() }
        }
        let controller = MainWindowController()
        mainWindowController = controller
        controller.showWindow(nil)
        MCPService.shared.window = controller
        MCPService.shared.update()
        LaunchControl.shared.window = controller
        LaunchControl.shared.start()
        NSApp.activate(ignoringOtherApps: true)
        // Opened by the `bifora` command: what it asked.
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--from-cli"), index + 1 < arguments.count,
           let request = LaunchRequest.decode(arguments[index + 1]) {
            _ = controller.openFromCommandLine(request)
        }
        #if DEBUG
        runSnapshotIfRequested()
        #endif
    }

    #if DEBUG
    /// A context menu as text: each item, on or off as the window would
    /// enable it now, submenus indented, Option items marked.
    private func debugContextMenu(_ kind: String) -> String {
        guard let controller = mainWindowController else { return "(no window)" }
        func render(_ menu: NSMenu, indent: String = "  ") -> [String] {
            menu.items.flatMap { item -> [String] in
                if item.isSeparatorItem { return [indent + "---"] }
                var enabled = item.isEnabled
                if item.target == nil, let action = item.action, controller.responds(to: action) {
                    enabled = controller.validateMenuItem(item)
                }
                let mark = item.isAlternate ? "⌥ " : ""
                let line = indent + (enabled ? "on  " : "off ") + mark + item.title + (item.state == .on ? " ✓" : "")
                return [line] + (item.submenu.map { render($0, indent: indent + "    ") } ?? [])
            }
        }
        let panel = controller.active
        switch kind {
        case "row": return render(panel.contextMenu()).joined(separator: "\n")
        case "folder": return render(panel.folderMenu()).joined(separator: "\n")
        case "commit": return render(panel.commitMenu()).joined(separator: "\n")
        case "path": return render(panel.pathMenu()).joined(separator: "\n")
        case "branch": return render(panel.branchMenu()).joined(separator: "\n")
        case "tab": return controller.debugActiveTabMenu
        case "cmdline": return controller.debugCommandLineMenu
        case "console": return controller.debugConsoleMenu
        case "viewer": return ViewerWindowController.debugFrontmost?.debugContextMenu ?? "(no viewer)"
        case "compare": return CompareWindowController.debugFrontmost?.debugContextMenu ?? "(no comparison)"
        case "codesearch": return CodeSearchWindowController.shared.debugRowMenu(0)
        default: return "(unknown)"
        }
    }
    #endif

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Folders dropped on the icon in the Dock, or given to `open -a
    /// Bifora`: each in a new tab of the active panel; a file in its
    /// folder, with the cursor on it.
    func application(_ application: NSApplication, open urls: [URL]) {
        let targets = urls.filter(\.isFileURL).map { LaunchRequest.Target(side: .active, path: $0.standardizedFileURL.path) }
        guard let controller = mainWindowController, !targets.isEmpty else { return }
        _ = controller.openFromCommandLine(LaunchRequest(targets: targets))
    }

    /// Operations still running are stopped first, after asking: each one
    /// then removes what it leaves half done (a partial archive, the
    /// staging folder of an extraction) before the app goes.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let sync = SyncWindowController.shared
        guard let controller = mainWindowController, controller.hasOperations || sync.isBusy else { return .terminateNow }
        guard Prompt.confirm(
            title: L("Ci sono operazioni in corso"),
            message: L("Uscendo vengono interrotte; quello che hanno già fatto resta."),
            okTitle: L("Interrompi ed esci"), scriptable: true) else { return .terminateCancel }
        // The operations of the window and the synchronization, if any.
        var waiting = 2
        let stopped = {
            waiting -= 1
            if waiting == 0 { NSApp.reply(toApplicationShouldTerminate: true) }
        }
        controller.cancelAllOperations(then: stopped)
        sync.stop(then: stopped)
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        // A command still running would otherwise outlive the app.
        mainWindowController?.stopCommand(nil)
        KubePortForwards.shared.stopAll()
        stopBackgroundUserCommands()
        KubeLogs.stopAll()
        MCPService.shared.stop()
        LaunchControl.shared.stop()
        mainWindowController?.cleanUp()
        mainWindowController?.saveState()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    @objc func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.show()
    }

    /// Bifora → About Bifora: the standard panel, with the address of the
    /// repository underneath as a link.
    @objc func showAbout(_ sender: Any?) {
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let credits = NSAttributedString(string: "github.com/massimosantin/bifora", attributes: [
            .link: URL(string: "https://github.com/massimosantin/bifora")!,
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .paragraphStyle: centred,
        ])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    /// Window → Operations in Progress: the panel of those in the background.
    @objc func showOperations(_ sender: Any?) {
        OperationsPanel.shared.show()
    }

    /// Quits and starts the app again: how a new language takes effect.
    func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }

    #if DEBUG
    /// Debug aid for checking the UI without screen recording:
    /// `BIFORA_SNAPSHOT=/path/out.png` renders the window to a PNG and quits.
    /// `BIFORA_ACTIONS=markAll:,sortBySize:` first sends those commands
    /// down the responder chain, one every half second, exactly as the menus
    /// do. `BIFORA_ANSWERS=a|b` answers the text prompts they open
    /// (see `DebugScript`). Three more kinds of step drive the keyboard:
    /// `type:some text` presses those characters, `key:36:control+shift`
    /// presses a key by code (a fourth field gives its character, as in
    /// `key:35:control:p`), `toolbar:goBack` presses a toolbar button,
    /// `drop:copy::/a/file|/a/other` drops files on the active list
    /// (`drop:move:Folder:/a/file` on one of its rows), `locations:` prints
    /// the locations dropdown and `location:Title` picks one of its items,
    /// `settingsTab:language` opens a section of the settings window (which
    /// is then saved next to the snapshot as `…-settings.png`),
    /// `format:dateStyle=iso` changes a format, `search:*.txt|text` runs a
    /// search in the Find files window (saved as `…-search.png`; two more
    /// fields set the size and date filters, see `debugSearch`),
    /// `searchGo:0` shows one of its results in the panel and `searchFeed:`
    /// all of them, `bookmarks:` prints the bookmarks menu and
    /// `bookmark:Title` picks one of its items, `git:` prints the git state
    /// of the active panel and `gitStatus=off` turns it off as the settings
    /// do, `rows:` prints header, rows and status line of the active panel
    /// and `cursor:name` puts its cursor on a row,
    /// `archiveCopy:/copy.zip|origin|name` enters a copy of an archive as
    /// one taken from a server is entered,
    /// `menu:Git` prints the items of a menu and which are available,
    /// `mark:a.txt|src` marks those rows, `gitDiffText:` prints what the
    /// differences window shows (the window is also saved as `…-diff.png`),
    /// `gitBlameText:` the same for the authors of the lines (`…-blame.png`)
    /// and `gitBlameClick:3` clicks the commit of a line there,
    /// `gitCommitDialog:` saves the commit dialog as `…-commit.png`,
    /// `gitMenu:branches` (or `stashes`, `tags`, `remotes`) prints a list of the
    /// Git menu and `gitMenu:branches|name` chooses one of its items,
    /// `quit:` quits as the menu does (asking, if operations are running,
    /// for an answer from `BIFORA_ANSWERS`),
    /// `operations:` prints the operations running in the background (the
    /// panel is saved as `…-operations.png`), `debugSendToBackground:`
    /// presses the background button of the progress sheet (a sheet on
    /// the window is saved as `…-sheet.png`),
    /// `showAbout:` opens the About panel (saved as `…-about.png`),
    /// `viewFileInBifora:` and `compareFiles:` open the viewer and the
    /// comparison of files (saved as `…-viewer.png` and `…-compare.png`),
    /// `viewerMode:1` changes the mode of the viewer, `viewerFollow:`
    /// follows its file, `viewerFind:` searches it, `viewerLine:30` selects a
    /// line, `viewerLink:notes.md#part` follows a link of a Markdown document
    /// and `viewerEdit:` opens the editor there as F4 does, `viewer:` and
    /// `compare:` print their status lines, `builtInViewer=on` sets what
    /// F3 opens, `footer:` prints the status line of the active panel,
    /// `pasteboard:` the text copied, `editor=<bundle id>` the editor of F4,
    /// `quickOpen:` opens Go to File, `quickType:text` types in it,
    /// `quickText:` prints what it finds, `quickGo:` chooses the first,
    /// `showChecksums:` opens the checksums of the files, `checksums:` prints
    /// them, `checksumCompare:<value>` compares them,
    /// `userCommands:` prints the menu of the user's commands, `userCommand:2`
    /// runs the second,
    /// `projectCommands:` prints the menu of project commands, `projectRun:test`
    /// runs one by its title,
    /// `showDiskUsage:` opens What Takes Space, `diskUsage:` prints it,
    /// `diskUsageOpen:name` goes into a folder (`..` up), `diskUsageTrash:name`
    /// trashes an entry; `cleanUpBuildFolders:` opens the cleanup, `cleanup:`
    /// prints it, `cleanupUntick:a|b` unticks projects, `cleanupTrash:` trashes,
    /// `searchInFiles:` opens Search in Files, `codeSearch:…` fills and runs it,
    /// `codeSearchText:` prints it, `codeSearchOpen:3` and `codeSearchView:3`
    /// open a row in the editor and in the viewer,
    /// `multiRename:` opens the multi-rename sheet, `renameSet:…` fills it,
    /// `renamePlan:` prints it, `renameGo:` and `renameUndo:` press its buttons,
    /// `contextFormat=xml` sets the format
    /// of Copy as Context, `recent=on` (off, mark, or a period in seconds) the
    /// highlighting of recent changes,
    /// `console:` prints the output pane, `gitStatusText:` prints the
    /// status window (also saved as `…-status.png`), `gitStatusFill:`
    /// presses its button and `gitStatusGo:path` goes to one of its files,
    /// `syncText:` prints the synchronization window (also saved as
    /// `…-sync.png`), `syncAction:path=copyToLeft` changes the action of a
    /// row, `syncDirection:leftToRight+delete` and `syncOption:content=on`
    /// set its choices, `syncStart:` presses Synchronize and `syncGo:path`
    /// shows a row in the panels,
    /// `fkeyMenu:6` prints the right-click menu of the F6 button and
    /// `fkeyChoose:6|Rinomina…` runs one of its items, `fkeyFlags:shift`
    /// holds modifier keys down (`fkeyFlags:` lets them go) and prints the
    /// labels of the F-key bar, `fkeyPress:6` clicks one of its buttons,
    /// `wait:2` pauses. The commit message comes from `BIFORA_ANSWERS`.
    private func runSnapshotIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["BIFORA_SNAPSHOT"] else { return }
        let actions = (environment["BIFORA_ACTIONS"] ?? "")
            .split(separator: ",").map(String.init)
        // Complains on stderr about toolbar symbols this system lacks.
        for command in MainToolbar.commands {
            _ = MainToolbar.image(command.symbol, description: command.label)
        }
        waitUntilActive(attempts: 20) { [weak self] in
            self?.runScripted(actions[...], snapshotPath: path)
        }
    }

    /// Menu shortcuts and responder-chain actions only work in the active
    /// app, and activation can be refused while the user is busy elsewhere.
    private func waitUntilActive(attempts: Int, then start: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if NSApp.isActive && self?.mainWindowController?.window?.isKeyWindow == true {
                start()
            } else if attempts > 0 {
                NSApp.activate(ignoringOtherApps: true)
                self?.mainWindowController?.window?.makeKeyAndOrderFront(nil)
                self?.waitUntilActive(attempts: attempts - 1, then: start)
            } else {
                FileHandle.standardError.write(Data("App non attiva: risultato non attendibile\n".utf8))
                start()
            }
        }
    }

    private func runScripted(_ actions: ArraySlice<String>, snapshotPath: String) {
        if let action = actions.first {
            var pause = 0.5
            if action.hasPrefix("type:") {
                for character in action.dropFirst(5) {
                    pressKey(code: character == " " ? Key.space : 0, characters: String(character))
                }
                pause = 0.2
            } else if action.hasPrefix("key:") {
                let fields = action.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
                let code = UInt16(fields[1]) ?? 0
                var flags: NSEvent.ModifierFlags = []
                for name in (fields.count > 2 ? fields[2] : "").split(separator: "+") {
                    switch name {
                    case "control": flags.insert(.control)
                    case "shift": flags.insert(.shift)
                    case "option": flags.insert(.option)
                    case "command": flags.insert(.command)
                    case "function": flags.insert(.function)
                    default: break
                    }
                }
                let known: [UInt16: String] = [
                    Key.returnKey: "\r", Key.escape: "\u{1B}", Key.backspace: "\u{7F}", Key.tab: "\t",
                    Key.space: " ", Key.up: "\u{F700}", Key.down: "\u{F701}",
                    Key.left: "\u{F702}", Key.right: "\u{F703}",
                ]
                pressKey(code: code, characters: fields.count > 3 ? fields[3] : known[code] ?? "", flags: flags)
                pause = 0.2
            } else if action.hasPrefix("toolbar:") {
                // Presses a toolbar button, if it is there and enabled.
                let toolbar = mainWindowController?.window?.toolbar
                toolbar?.validateVisibleItems()
                let wanted = String(action.dropFirst(8))
                if let item = toolbar?.items.first(where: { $0.itemIdentifier.rawValue == wanted }), item.isEnabled {
                    NSApp.sendAction(item.action!, to: item.target, from: item)
                } else {
                    FileHandle.standardError.write(Data("Pulsante assente o disattivato: \(wanted)\n".utf8))
                }
            } else if action.hasPrefix("drop:") {
                // drop:<copy|move>:<row name or empty>:<path>|<path>…
                let fields = action.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
                let urls = fields[3].split(separator: "|").map { URL(fileURLWithPath: String($0)) }
                let accepted = mainWindowController?.debugDrop(
                    urls, onItemNamed: fields[2].isEmpty ? nil : fields[2], move: fields[1] == "move") ?? false
                FileHandle.standardError.write(Data("drop \(accepted ? "accettato" : "rifiutato")\n".utf8))
            } else if action.hasPrefix("longPress:") {
                // The mouse button held on a row until its name can be edited.
                let name = String(action.dropFirst(10))
                if mainWindowController?.debugLongPress(onItemNamed: name) != true {
                    FileHandle.standardError.write(Data("Elemento assente: \(name)\n".utf8))
                }
            } else if action == "renameField:" {
                let text = mainWindowController?.debugRenameField.map { "«\($0)»" } ?? "nessuno"
                FileHandle.standardError.write(Data("campo di rinomina: \(text)\n".utf8))
            } else if action == "tabs:" {
                // Prints the tabs of both panes as their bars show them.
                FileHandle.standardError.write(Data("\(mainWindowController?.debugTabLabels ?? "")\n".utf8))
            } else if action == "bookmarkSettings:" {
                FileHandle.standardError.write(
                    Data("\(SettingsWindowController.shared.debugBookmarks?.debugText ?? "(sezione non aperta)")\n".utf8))
            } else if action.hasPrefix("bookmarkSettingsRename:") {
                // bookmarkSettingsRename:1 selects that row and presses Rename.
                SettingsWindowController.shared.debugBookmarks?.debugRename(row: Int(action.dropFirst(23)) ?? 0)
            } else if action == "bookmarkSettingsTabTitles:" {
                SettingsWindowController.shared.debugBookmarks?.debugToggleTabTitles()
            } else if action == "bookmarks:" {
                // Prints the bookmarks menu of the active pane.
                FileHandle.standardError.write(Data("\(mainWindowController?.debugBookmarks() ?? "")\n".utf8))
            } else if action.hasPrefix("bookmark:") {
                let title = String(action.dropFirst(9))
                if mainWindowController?.debugChooseBookmark(titled: title) != true {
                    FileHandle.standardError.write(Data("Segnalibro assente: \(title)\n".utf8))
                }
            } else if action == "locations:" {
                // Prints the locations dropdown of the active pane.
                let listing = mainWindowController?.debugLocations() ?? ""
                FileHandle.standardError.write(Data("\(listing)\n".utf8))
            } else if action.hasPrefix("location:") {
                let title = String(action.dropFirst(9))
                if mainWindowController?.debugChooseLocation(titled: title) != true {
                    FileHandle.standardError.write(Data("Posizione assente: \(title)\n".utf8))
                }
            } else if action == "git:" {
                // Prints the git state of the active panel.
                FileHandle.standardError.write(Data("\(mainWindowController?.debugGit() ?? "")\n".utf8))
            } else if action.hasPrefix("gitMenu:") {
                // gitMenu:branches prints that list of the Git menu;
                // gitMenu:stashes|Riprendi chooses an item by the titles
                // (or their beginnings) that lead to it.
                let fields = action.dropFirst(8).split(separator: "|").map(String.init)
                let kinds: [String: GitMenuList.Kind] = ["branches": .branches, "stashes": .stashes, "tags": .tags, "remotes": .remotes, "worktrees": .worktrees]
                if let name = fields.first, let kind = kinds[name], let controller = mainWindowController {
                    if fields.count == 1 {
                        FileHandle.standardError.write(Data("\(name):\n\(controller.debugGitMenu(kind))\n".utf8))
                    } else if !controller.debugGitChoose(kind, path: Array(fields.dropFirst())) {
                        FileHandle.standardError.write(Data("Voce assente: \(action)\n".utf8))
                    }
                }
            } else if action == "gitStatusText:" {
                // Prints what the status window shows.
                FileHandle.standardError.write(Data("status:\n\(GitStatusWindowController.shared.debugText)\n".utf8))
            } else if action == "gitStatusFill:" {
                GitStatusWindowController.shared.fillPanel(nil)
            } else if action.hasPrefix("gitStatusGo:") {
                // gitStatusGo:src/ shows in a panel the first file of the
                // status whose path starts so.
                if !GitStatusWindowController.shared.debugReveal(pathStartingWith: String(action.dropFirst(12))) {
                    FileHandle.standardError.write(Data("File assente: \(action)\n".utf8))
                }
            } else if action == "quit:" {
                // Quits as the menu does. Not from this block: while a block
                // of the main queue runs, the wait for the operations to stop
                // could never see them end.
                NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
            } else if action == "operations:" {
                // Prints the operations running in the background.
                FileHandle.standardError.write(Data("operazioni:\n\(OperationsPanel.shared.debugText)\n".utf8))
            } else if action == "userCommands:" {
                FileHandle.standardError.write(Data("userCommands:\n\(UserCommandsMenu.shared.debugText)\n".utf8))
            } else if action.hasPrefix("userCommand:") {
                mainWindowController?.runUserCommand(at: (Int(action.dropFirst(12)) ?? 1) - 1)
            } else if action.hasPrefix("attributesSet:") {
                AttributesSheetController.debugCurrent?.debugSet(action.dropFirst(14).split(separator: "|").map(String.init))
            } else if action == "attributesText:" {
                FileHandle.standardError.write(Data("attributes: \(AttributesSheetController.debugCurrent?.debugText ?? "(no sheet)")\n".utf8))
            } else if action == "attributesApply:" {
                AttributesSheetController.debugCurrent?.debugApply()
            } else if action.hasPrefix("tabDrop:") {
                let fields = action.dropFirst(8).split(separator: ":").map(String.init)
                FileHandle.standardError.write(Data("\(mainWindowController?.debugDropTab(fields) ?? "")\n".utf8))
            } else if action.hasPrefix("passwordDialog:") {
                // passwordDialog:confirm saves the password alert, as it would
                // show, next to the snapshot as …-password.png.
                let made = Prompt.passwordAlert(title: L("Archivio protetto"), message: L("«%@» è protetto da una password. Scrivila per estrarre i file.", "locked.zip"),
                                                confirming: action.hasSuffix("confirm"))
                made.alert.layout()
                if let view = made.alert.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: (snapshotPath as NSString).deletingPathExtension + "-password.png"))
                }
                FileHandle.standardError.write(Data("password field: \(made.first.frame) in \(made.alert.accessoryView?.frame ?? .zero), editable \(made.first.isEditable)\n".utf8))
            } else if action.hasPrefix("appearancePage:") {
                // appearancePage:text, :duplicate, :color=text=#112233, :rule, :show=2
                let page = SettingsWindowController.shared.debugAppearance
                let command = String(action.dropFirst(15))
                if command == "duplicate" { page?.debugDuplicate() }
                if command.hasPrefix("show="), let index = Int(command.dropFirst(5)) { page?.show(page: index) }
                if command == "rule" { page?.debugAddRule() }
                if command.hasPrefix("color=") { page?.debugSetColor(String(command.dropFirst(6))) }
                FileHandle.standardError.write(Data("appearance: \(page?.debugText ?? "(not loaded)")\n".utf8))
            } else if action.hasPrefix("theme:") {
                // theme:classic, mode:dark, font:panel=Menlo:13 (or console, viewer; no family for the system's).
                AppTheme.shared.select(String(action.dropFirst(6)))
            } else if action.hasPrefix("mode:") {
                AppTheme.shared.mode = AppTheme.Mode(rawValue: String(action.dropFirst(5))) ?? .system
            } else if action.hasPrefix("headerStyle=") {
                AppTheme.shared.headerStyle = AppTheme.HeaderStyle(rawValue: String(action.dropFirst(12))) ?? .soft
            } else if action.hasPrefix("font:") {
                let parts = action.dropFirst(5).split(separator: "=", maxSplits: 1).map(String.init)
                let spec = (parts.count > 1 ? parts[1] : "").split(separator: ":", omittingEmptySubsequences: false).map(String.init)
                let family = spec.first.flatMap { $0.isEmpty ? nil : $0 }
                let size = spec.count > 1 ? Double(spec[1]).map { CGFloat($0) } : nil
                let theme = AppTheme.shared
                switch parts.first {
                case "panel":
                    theme.panelFontFamily = family
                    if let size { theme.panelFontSize = size }
                case "console":
                    theme.consoleFontFamily = family
                    if let size { theme.consoleFontSize = size }
                default:
                    theme.viewerFontFamily = family
                }
            } else if action == "dockMenu:" {
                // Prints the menu of the Dock icon, submenus indented.
                func lines(_ menu: NSMenu, _ indent: String) -> [String] {
                    menu.items.flatMap { item -> [String] in
                        if item.isSeparatorItem { return [indent + "---"] }
                        if item.isAlternate { return [] }
                        let mark = item.isSectionHeader ? "[" + item.title + "]" : (item.isEnabled ? "" : "(off) ") + item.title
                        return [indent + mark] + (item.submenu.map { lines($0, indent + "    ") } ?? [])
                    }
                }
                let menu = applicationDockMenu(NSApp) ?? NSMenu()
                FileHandle.standardError.write(Data("dockMenu:\n\(lines(menu, "  ").joined(separator: "\n"))\n".utf8))
            } else if action.hasPrefix("dockChoose:") {
                // dockChoose:Places>Downloads chooses that item of the Dock
                // menu (with ">" into submenus; a trailing "+option" for
                // the alternate).
                var path = String(action.dropFirst(11))
                let alternate = path.hasSuffix("+option")
                if alternate { path = String(path.dropLast(7)) }
                var menu: NSMenu? = applicationDockMenu(NSApp)
                var chosen: NSMenuItem?
                for (index, title) in path.split(separator: ">").map(String.init).enumerated() {
                    let found = menu?.items.firstIndex { $0.title == title && !$0.isAlternate }
                    guard let found, let item = menu?.items[found] else { chosen = nil; break }
                    chosen = item
                    if alternate, index == path.split(separator: ">").count - 1,
                       let next = menu?.items.dropFirst(found + 1).first, next.isAlternate { chosen = next }
                    menu = item.submenu
                }
                if let chosen, let action = chosen.action {
                    NSApp.sendAction(action, to: chosen.target, from: chosen)
                } else {
                    FileHandle.standardError.write(Data("Voce del Dock assente: \(path)\n".utf8))
                }
            } else if action == "updateInBackground:" {
                // Looks for an update as the automatic check does.
                FileHandle.standardError.write(Data("updater: \(Updates.shared.isAvailable ? "on" : "off")\n".utf8))
                Updates.shared.updater?.checkForUpdatesInBackground()
            } else if action.hasPrefix("mergeChoose:") {
                MergeWindowController.debugFrontmost?.debugChoose(Int(action.dropFirst(12)) ?? 0)
            } else if action == "mergeText:" {
                FileHandle.standardError.write(Data("merge: \(MergeWindowController.debugFrontmost?.debugText ?? "(none)")\n".utf8))
            } else if action == "mergeSave:" {
                MergeWindowController.debugFrontmost?.debugSave()
            } else if action == "quickView:" {
                FileHandle.standardError.write(Data("quickView: \(mainWindowController?.quickViewPane == nil ? "off" : mainWindowController?.quickView.debugText ?? "")\n".utf8))
            } else if action.hasPrefix("quickViewFormat:") {
                // quickViewFormat:0 shows the text of the quick view, 1 laid out.
                mainWindowController?.quickView.debugPressFormat(Int(action.dropFirst(16)) ?? 0)
            } else if action.hasPrefix("quickFilter:") {
                // quickFilter:text filters the active panel; quickFilter: closes it.
                let text = String(action.dropFirst(12))
                if text.isEmpty { mainWindowController?.active.closeQuickFilter(refilter: true) } else {
                    mainWindowController?.active.toggleQuickFilter()
                    mainWindowController?.active.filterField.stringValue = text
                    mainWindowController?.active.setQuickFilter(text)
                }
            } else if action.hasPrefix("ctxMenu:") {
                // ctxMenu:row|folder|commit|path|branch|tab|cmdline|console|viewer|compare|codesearch
                FileHandle.standardError.write(Data("ctxMenu \(action.dropFirst(8)):\n\(debugContextMenu(String(action.dropFirst(8))))\n".utf8))
            } else if action == "shortcuts:" {
                ShortcutsWindowController.shared.show()
                FileHandle.standardError.write(Data("shortcuts:\n\(ShortcutsWindowController.shared.debugText)\n".utf8))
            } else if action == "projectCommands:" {
                FileHandle.standardError.write(Data("projectCommands:\n\(mainWindowController?.debugProjectCommands ?? "")\n".utf8))
            } else if action.hasPrefix("projectRun:") {
                mainWindowController?.debugRunProjectCommand(String(action.dropFirst(11)))
            } else if action == "console:" {
                // Prints the output pane.
                FileHandle.standardError.write(Data("console:\n\(mainWindowController?.debugConsole ?? "")\n".utf8))
            } else if action.hasPrefix("cursor:") {
                // cursor:name puts the cursor on that row of the active panel
                // (in a history, on the commit whose short name it is).
                let name = String(action.dropFirst(7))
                if mainWindowController?.debugSetCursor(onRowNamed: name) != true {
                    FileHandle.standardError.write(Data("Riga assente: \(name)\n".utf8))
                }
            } else if action.hasPrefix("archiveCopy:") {
                // archiveCopy:/copy.zip|origin|name enters a copy of an
                // archive as one taken from a server is entered.
                let fields = action.dropFirst(12).components(separatedBy: "|")
                if fields.count == 3, let origin = URL(string: fields[1]) {
                    mainWindowController?.debugEnterArchiveCopy(URL(fileURLWithPath: fields[0]), from: origin, name: fields[2])
                }
            } else if action == "cloud:" {
                // Prints the cloud mark of each row of the active panel.
                FileHandle.standardError.write(Data("\(mainWindowController?.debugCloudRows() ?? "")\n".utf8))
            } else if action.hasPrefix("cloud=") {
                // cloud=on / off: the setting. cloud=name:online, cloud=name:local
                // give that state to the files of that name.
                let fields = action.dropFirst(6).split(separator: ":").map(String.init)
                if fields.count == 2 {
                    PanelViewController.debugCloud[fields[0]] = fields[1] == "online" ? .onlineOnly : .local
                } else {
                    Preferences.shared.showsCloudState = fields.first == "on"
                }
            } else if action == "rows:" {
                // Prints header, rows and status line of the active panel.
                FileHandle.standardError.write(Data("\(mainWindowController?.debugRows() ?? "")\n".utf8))
            } else if action.hasPrefix("menu:") {
                // menu:Git prints the items of that menu and whether each
                // is available now.
                let title = String(action.dropFirst(5))
                if let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == title }) {
                    menu.update()
                    let lines = menu.items.filter { !$0.isSeparatorItem && !$0.isHidden }
                        .map { "  \($0.isEnabled ? "on " : "off") \($0.title)" }
                    FileHandle.standardError.write(Data("menu \(title):\n\(lines.joined(separator: "\n"))\n".utf8))
                } else {
                    FileHandle.standardError.write(Data("Menu assente: \(title)\n".utf8))
                }
            } else if action.hasPrefix("mark:") {
                // mark:a.txt|src marks exactly those rows of the active panel.
                mainWindowController?.debugMark(action.dropFirst(5).split(separator: "|").map(String.init))
            } else if action == "gitCommitDialog:" {
                // Saves the commit dialog, as it would open, as …-commit.png.
                mainWindowController?.debugCommitDialog(
                    to: (snapshotPath as NSString).deletingPathExtension + "-commit.png")
            } else if action == "gitDiffText:" {
                // Prints what the differences window shows.
                FileHandle.standardError.write(Data("diff:\n\(DiffWindowController.shared.text)\n".utf8))
            } else if action == "gitBlameText:" {
                FileHandle.standardError.write(Data("blame:\n\(DiffWindowController.blame.text)\n".utf8))
            } else if action.hasPrefix("gitBlameClick:") {
                DiffWindowController.blame.debugClick(line: Int(action.dropFirst(14)) ?? 0)
            } else if action.hasPrefix("gitStatus=") {
                // gitStatus=on / gitStatus=off: the Git page of For Developers.
                Preferences.shared.showsGit = action.hasSuffix("=on")
            } else if action.hasPrefix("builtInViewer=") {
                // builtInViewer=on / off: what F3 opens, as in the settings.
                Preferences.shared.usesBuiltInViewer = action.hasSuffix("=on")
            } else if action.hasPrefix("recent=") {
                // recent=on / off / mark / 300: highlighting of recent changes,
                // from now on, or for a period in seconds.
                let value = String(action.dropFirst(7))
                switch value {
                case "on", "off": Preferences.shared.highlightsRecentChanges = value == "on"
                case "mark": mainWindowController?.toggleRecentMark(nil)
                default:
                    Preferences.shared.recentChangesPeriod = TimeInterval(value) ?? 900
                    Preferences.shared.recentChangesMark = nil
                }
            } else if action.hasPrefix("viewerMode:") {
                // viewerMode:1 shows the last viewer opened in hexadecimal
                // (0 text, 2 laid out).
                ViewerWindowController.debugFrontmost?.debugSetMode(Int(action.dropFirst(11)) ?? 0)
            } else if action == "viewerFollow:" {
                ViewerWindowController.debugFrontmost?.debugFollow()
            } else if action.hasPrefix("quickType:") {
                QuickOpenController.shared.debugKeepOpen()
                QuickOpenController.shared.debugType(String(action.dropFirst(10)))
            } else if action == "quickText:" {
                FileHandle.standardError.write(Data("quick open:\n\(QuickOpenController.shared.debugText)\n".utf8))
            } else if action.hasPrefix("quickGo:") {
                // quickGo: as Return, quickGo:option as Option+Return.
                QuickOpenController.shared.debugChoose(modifiers: action.hasSuffix("option") ? .option : [])
            } else if action == "checksums:" {
                FileHandle.standardError.write(Data("checksums:\n\(ChecksumWindowController.debugFrontmost?.debugText ?? "(none)")\n".utf8))
            } else if action == "diskUsage:" {
                FileHandle.standardError.write(Data("diskUsage:\n\(DiskUsageWindowController.debugFrontmost?.debugText ?? "(none)")\n".utf8))
            } else if action.hasPrefix("diskUsageOpen:") {
                DiskUsageWindowController.debugFrontmost?.debugOpen(String(action.dropFirst(14)))
            } else if action.hasPrefix("diskUsageTrash:") {
                DiskUsageWindowController.debugFrontmost?.debugTrash(String(action.dropFirst(15)))
            } else if action == "cleanup:" {
                FileHandle.standardError.write(Data("cleanup:\n\(CleanupWindowController.debugFrontmost?.debugText ?? "(none)")\n".utf8))
            } else if action.hasPrefix("cleanupUntick:") {
                CleanupWindowController.debugFrontmost?.debugUntick(action.dropFirst(14).split(separator: "|").map(String.init))
            } else if action == "cleanupTrash:" {
                CleanupWindowController.debugFrontmost?.debugTrash()
            } else if action.hasPrefix("checksumCompare:") {
                ChecksumWindowController.debugFrontmost?.debugCompare(String(action.dropFirst(16)))
            } else if action.hasPrefix("codeSearch:") {
                // codeSearch:text|files|regex|case|word|context|ignored
                CodeSearchWindowController.shared.debugSearch(
                    action.dropFirst(11).split(separator: "|", omittingEmptySubsequences: false).map(String.init))
            } else if action == "codeSearchText:" {
                FileHandle.standardError.write(Data("code search:\n\(CodeSearchWindowController.shared.debugText)\n".utf8))
            } else if action.hasPrefix("codeSearchOpen:") || action.hasPrefix("codeSearchView:") {
                CodeSearchWindowController.shared.debugOpen(
                    row: Int(action.split(separator: ":").last ?? "") ?? 0, viewing: action.hasPrefix("codeSearchView:"))
            } else if action.hasPrefix("renameSet:") {
                // renameSet:mask|ext|search|replace|regex|case|start|step|digits
                MultiRenameController.debugCurrent?.debugSet(
                    action.dropFirst(10).split(separator: "|", omittingEmptySubsequences: false).map(String.init))
            } else if action == "renamePlan:" {
                FileHandle.standardError.write(Data("rename:\n\(MultiRenameController.debugCurrent?.debugText ?? "(no sheet)")\n".utf8))
            } else if action == "renameGo:" {
                MultiRenameController.debugCurrent?.debugRename()
            } else if action == "renameUndo:" {
                MultiRenameController.debugCurrent?.debugUndo()
            } else if action == "viewerEdit:" {
                ViewerWindowController.debugFrontmost?.debugEdit()
            } else if action.hasPrefix("viewerLink:") {
                ViewerWindowController.debugFrontmost?.debugFollowLink(String(action.dropFirst(11)))
            } else if action.hasPrefix("viewerLine:") {
                ViewerWindowController.debugFrontmost?.debugSelectLine(Int(action.dropFirst(11)) ?? 1)
            } else if action == "viewerFind:" {
                ViewerWindowController.debugFrontmost?.debugFind()
            } else if action == "servers:" {
                // Opens the Server window, as Ctrl+Cmd+K does.
                ServersWindowController.shared.show { [weak self] location, other in
                    guard let controller = self?.mainWindowController else { return }
                    (other ? controller.other : controller.active).navigate(to: location.url)
                }
            } else if action == "serverRows:" {
                FileHandle.standardError.write(Data("servers:\n\(ServersWindowController.shared.debugRows)\n".utf8))
            } else if action.hasPrefix("serverSelect:") {
                ServersWindowController.shared.debugSelect(String(action.dropFirst(13)))
            } else if action.hasPrefix("serverType:") {
                ServersWindowController.shared.debugType(String(action.dropFirst(11)))
            } else if action.hasPrefix("serverPress:") {
                // new, edit, duplicate, delete, connect, other, cancel
                ServersWindowController.shared.debugPress(String(action.dropFirst(12)))
            } else if action.hasPrefix("serverSet:") {
                // serverSet:field=value in the editor of a server.
                let pair = action.dropFirst(10).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                ServersWindowController.shared.debugEditor?.debugSet(pair[0], pair.count > 1 ? pair[1] : "")
            } else if action == "serverSave:" {
                let editor = ServersWindowController.shared.debugEditor
                editor?.debugSave()
                if let problem = editor?.debugProblem {
                    FileHandle.standardError.write(Data("problema: \(problem)\n".utf8))
                }
            } else if action == "terminalWindows:" {
                FileHandle.standardError.write(Data("finestra del terminale: \(TerminalWindowController.debugFrontmost?.debugTitle ?? "nessuna")\n".utf8))
            } else if action == "terminalText:" {
                // What the terminal shows, and who has the keyboard.
                let controller = mainWindowController
                FileHandle.standardError.write(Data((
                    "terminale (focus: \(controller?.debugTerminalHasFocus == true ? "terminale" : "pannelli")):\n"
                    + (controller?.debugTerminalText ?? "") + "\n").utf8))
            } else if action == "footer:" {
                // Prints the status line of the active panel and its tooltip.
                FileHandle.standardError.write(Data("footer: \(mainWindowController?.debugFooter ?? "")\n".utf8))
            } else if action == "pasteboard:" {
                // Prints the text on the pasteboard.
                FileHandle.standardError.write(Data("pasteboard:\n\(NSPasteboard.general.string(forType: .string) ?? "")\n".utf8))
            } else if action.hasPrefix("editor=") {
                // editor=com.microsoft.VSCode (empty for the system's editor).
                let identifier = String(action.dropFirst(7))
                Preferences.shared.editorIdentifier = identifier.isEmpty ? nil : identifier
            } else if action.hasPrefix("secrets=") {
                Preferences.shared.protectsSecrets = action.hasSuffix("=on")
            } else if action.hasPrefix("contextFormat=") {
                Preferences.shared.contextFormat = ContextFormat(rawValue: String(action.dropFirst(14))) ?? .markdown
            } else if action == "viewer:" {
                // Prints the status line of the last viewer opened.
                FileHandle.standardError.write(Data("viewer: \(ViewerWindowController.debugFrontmost?.debugStatus ?? "(nessuno)")\n".utf8))
            } else if action == "compare:" {
                // Prints the status line of the last comparison opened.
                FileHandle.standardError.write(Data("compare: \(CompareWindowController.debugFrontmost?.debugStatus ?? "(nessuno)")\n".utf8))
            } else if action.hasPrefix("developerPage:") {
                // developerPage:1 shows that page of For Developers.
                SettingsWindowController.shared.showDeveloperPage(Int(action.dropFirst(14)) ?? 0)
            } else if action.hasPrefix("settingsTab:") {
                SettingsWindowController.shared.show()
                SettingsWindowController.shared.select(String(action.dropFirst(12)))
            } else if action.hasPrefix("format:") {
                // format:dateStyle=iso, numberStyle=…, sizeStyle=…, customDatePattern=…
                let pair = action.dropFirst(7).split(separator: "=", maxSplits: 1).map(String.init)
                var formats = Preferences.shared.formats
                switch pair.first {
                case "dateStyle": formats.dateStyle = DateStyle(rawValue: pair[1]) ?? formats.dateStyle
                case "numberStyle": formats.numberStyle = NumberStyle(rawValue: pair[1]) ?? formats.numberStyle
                case "sizeStyle": formats.sizeStyle = SizeStyle(rawValue: pair[1]) ?? formats.sizeStyle
                case "customDatePattern": formats.customDatePattern = pair[1]
                default: break
                }
                Preferences.shared.formats = formats
            } else if action.hasPrefix("search:") {
                // search:<name>|<text> fills the Find files window and starts.
                let fields = action.dropFirst(7).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                SearchWindowController.shared.debugSearch(
                    name: fields[0], text: fields.count > 1 ? fields[1] : "",
                    size: fields.count > 2 ? fields[2] : "", date: fields.count > 3 ? Int(fields[3]) ?? 0 : 0,
                    engine: fields.count > 4 ? Int(fields[4]) ?? 0 : 0)
            } else if action == "searchResults:" {
                FileHandle.standardError.write(Data("search: \(SearchWindowController.shared.debugStatus)\n\(SearchWindowController.shared.debugResults)\n".utf8))
            } else if action == "searchFeed:" {
                SearchWindowController.shared.feedToPanel(nil)
            } else if action.hasPrefix("searchGo:") {
                SearchWindowController.shared.debugReveal(row: Int(action.dropFirst(9)) ?? 0)
            } else if action == "syncText:" {
                // Prints what the synchronization window shows.
                FileHandle.standardError.write(Data("\(SyncWindowController.shared.debugText)\n".utf8))
            } else if action.hasPrefix("syncAction:") {
                // syncAction:docs/a.txt=copyToLeft (or none, deleteLeft, proposed…).
                let pair = action.dropFirst(11).split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count != 2 || !SyncWindowController.shared.debugSetAction(path: pair[0], action: pair[1]) {
                    FileHandle.standardError.write(Data("Riga assente: \(action)\n".utf8))
                }
            } else if action.hasPrefix("syncDirection:") {
                // syncDirection:leftToRight+delete
                SyncWindowController.shared.debugSetDirection(String(action.dropFirst(14)))
            } else if action.hasPrefix("syncOption:") {
                // syncOption:content=on, syncOption:pattern=*.txt, syncOption:equal=on…
                let pair = action.dropFirst(11).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                SyncWindowController.shared.debugSetOption(pair[0], pair.count > 1 ? pair[1] : "")
            } else if action == "syncStart:" {
                // Presses Synchronize; the question is answered from BIFORA_ANSWERS.
                SyncWindowController.shared.debugStart()
            } else if action.hasPrefix("syncGo:") {
                if !SyncWindowController.shared.debugReveal(path: String(action.dropFirst(7))) {
                    FileHandle.standardError.write(Data("Riga assente: \(action)\n".utf8))
                }
            } else if action.hasPrefix("fkeyMenu:") {
                // fkeyMenu:6 prints the right-click menu of the F6 button
                // and whether each item is available now.
                if let menu = mainWindowController?.functionKeyBar.menu(forKey: Int(action.dropFirst(9)) ?? 0) {
                    menu.update()
                    let lines = menu.items.map { item -> String in
                        item.isSeparatorItem ? "-" : "\(item.isEnabled ? "+" : "-") \(item.title)  [\(Self.describe(item.keyEquivalentModifierMask))F\((item.keyEquivalent.unicodeScalars.first.map { Int($0.value) } ?? NSF1FunctionKey) - NSF1FunctionKey + 1)]"
                    }
                    FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
                }
            } else if action.hasPrefix("fkeyChoose:") {
                // fkeyChoose:6|Rinomina… runs that item of the F6 menu as a click would.
                let fields = action.dropFirst(11).split(separator: "|", maxSplits: 1).map(String.init)
                let menu = mainWindowController?.functionKeyBar.menu(forKey: Int(fields[0]) ?? 0)
                menu?.update()
                if let menu, fields.count == 2, let index = menu.items.firstIndex(where: { $0.title == fields[1] }),
                   menu.items[index].isEnabled {
                    menu.performActionForItem(at: index)
                } else {
                    FileHandle.standardError.write(Data("Voce assente o disattivata: \(action)\n".utf8))
                }
            } else if action.hasPrefix("fkeyFlags:") {
                // fkeyFlags:shift+option holds those keys down (fkeyFlags: lets
                // them go) and prints the labels of the F-key bar.
                var flags: NSEvent.ModifierFlags = []
                for name in action.dropFirst(10).split(separator: "+") {
                    switch name {
                    case "control": flags.insert(.control)
                    case "shift": flags.insert(.shift)
                    case "option": flags.insert(.option)
                    case "command": flags.insert(.command)
                    default: break
                    }
                }
                if let window = mainWindowController?.window,
                   let event = NSEvent.keyEvent(
                    with: .flagsChanged, location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56) {
                    NSApp.postEvent(event, atStart: false)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    let labels = self?.mainWindowController?.functionKeyBar.debugLabels ?? []
                    let key = self?.mainWindowController?.window?.isKeyWindow == true ? "" : " (finestra non attiva)"
                    FileHandle.standardError.write(Data("\(labels.joined(separator: " | "))\(key)\n".utf8))
                }
            } else if action.hasPrefix("fkeyPress:") {
                // fkeyPress:6 clicks the F6 button with the labels as they are.
                if mainWindowController?.functionKeyBar.debugPress(key: Int(action.dropFirst(10)) ?? 0) != true {
                    FileHandle.standardError.write(Data("Pulsante disattivato: \(action)\n".utf8))
                }
            } else if action.hasPrefix("wait:") {
                pause = Double(action.dropFirst(5)) ?? 1
            } else {
                // Down the responder chain as a menu would; when the app could
                // not become active there is no chain, so straight to the
                // window controller or to the delegate.
                let selector = Selector(action)
                let fallback: NSObject? = [mainWindowController, self].first { $0?.responds(to: selector) == true } ?? nil
                let sent = NSApp.sendAction(selector, to: nil, from: nil)
                    || (fallback.map { NSApp.sendAction(selector, to: $0, from: nil) } ?? false)
                if !sent {
                    FileHandle.standardError.write(Data("Nessun destinatario per \(action)\n".utf8))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + pause) { [weak self] in
                self?.runScripted(actions.dropFirst(), snapshotPath: snapshotPath)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            // The frame view, so that title bar and toolbar are in the picture.
            guard let content = self?.mainWindowController?.window?.contentView,
                  let view = Optional(content.superview ?? content),
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                exit(1)
            }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let png = bitmap.representation(using: .png, properties: [:])
            try? png?.write(to: URL(fileURLWithPath: snapshotPath))
            // The Find files window too, when it is open, with its status line.
            if let search = SearchWindowController.shared.window, search.isVisible,
               let frame = search.contentView?.superview,
               let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + "-search.png"
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                FileHandle.standardError.write(Data("ricerca: \(SearchWindowController.shared.debugStatus)\n".utf8))
            }
            // The synchronization window too, when it is open.
            if let sync = SyncWindowController.shared.window, sync.isVisible,
               let frame = sync.contentView?.superview,
               let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + "-sync.png"
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            // The git status window too, when it is open.
            if let status = GitStatusWindowController.shared.window, status.isVisible,
               let frame = status.contentView?.superview,
               let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + "-status.png"
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            // The windows of the differences and of the authors too, when open.
            for (controller, suffix) in [(DiffWindowController.shared, "-diff.png"), (.blame, "-blame.png")] {
                guard let diff = controller.window, diff.isVisible, let frame = diff.contentView?.superview,
                      let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { continue }
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + suffix
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            // The sheet on the main window too, such as the progress of an operation.
            if let sheet = self?.mainWindowController?.window?.attachedSheet,
               let frame = sheet.contentView?.superview,
               let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + "-sheet.png"
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            // The operations panel too, when it is open.
            if let operations = OperationsPanel.shared.window, operations.isVisible,
               let frame = operations.contentView?.superview,
               let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + "-operations.png"
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            // The About panel too, when it is open: AppKit's own panel, the
            // only one without a title.
            if let about = NSApp.windows.first(where: { $0.isVisible && $0 is NSPanel && $0.title.isEmpty }),
               let frame = about.contentView?.superview,
               let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + "-about.png"
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            // The last viewer and the last comparison of files opened, and
            // Search in Files.
            for (window, suffix) in [
                (ViewerWindowController.debugFrontmost?.window, "-viewer.png"),
                (CompareWindowController.debugFrontmost?.window, "-compare.png"),
                (CodeSearchWindowController.shared.window, "-codesearch.png"),
                (ChecksumWindowController.debugFrontmost?.window, "-checksum.png"),
                (DiskUsageWindowController.debugFrontmost?.window, "-space.png"),
                (MergeWindowController.debugFrontmost?.window, "-merge.png"),
                (AttributesSheetController.debugCurrent?.window, "-attributes.png"),
                (ShortcutsWindowController.shared.window, "-shortcuts.png"),
                (CleanupWindowController.debugFrontmost?.window, "-cleanup.png"),
                (QuickOpenController.shared.window, "-quick.png"),
                (ServersWindowController.shared.window, "-servers.png"),
                (TerminalWindowController.debugFrontmost?.window, "-terminal.png"),
                (ServersWindowController.shared.editorWindow, "-server.png"),
            ] {
                guard let window, window.isVisible, let frame = window.contentView?.superview,
                      let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { continue }
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + suffix
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            // The settings window too, when it is open.
            if let settings = SettingsWindowController.shared.window, settings.isVisible,
               let frame = settings.contentView?.superview,
               let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: image)
                let path = (snapshotPath as NSString).deletingPathExtension + "-settings.png"
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
    }

    /// Sends a key press the way AppKit does: shortcuts of the window, then
    /// of the menu bar, then the view with the keyboard focus.
    private static func describe(_ flags: NSEvent.ModifierFlags) -> String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
    }

    private func pressKey(code: UInt16, characters: String, flags: NSEvent.ModifierFlags = []) {
        // To the window in front, as a real key goes.
        guard let window = NSApp.keyWindow ?? mainWindowController?.window,
              let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code) else { return }
        // Plain characters are not offered to the menu bar: it would match
        // them against the Globe shortcuts macOS adds to the Edit menu
        // (Dictation, Emoji), which real typing never triggers.
        // The terminal, when it has the focus, as the event monitor does.
        if BiforaTerminalView.take(event, in: window) { return }
        let printable = characters.unicodeScalars.allSatisfy {
            $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value)
        }
        if !printable || !flags.isDisjoint(with: [.command, .control, .function]) {
            if window.performKeyEquivalent(with: event) { return }
            if NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return }
        }
        window.sendEvent(event)
    }
    #endif
}
