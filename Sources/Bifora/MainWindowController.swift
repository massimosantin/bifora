import AppKit
import BiforaCore
import Quartz
import UniformTypeIdentifiers

/// The main window. It takes Ctrl+Return and Ctrl+Shift+Return before the
/// menu bar does: for the menu the two are the same shortcut (Shift does not
/// count with Return), so it could never tell "insert name" from "insert path".
final class MainWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.type == .keyDown, event.keyCode == Key.returnKey || event.keyCode == Key.keypadEnter,
           modifiers == .control || modifiers == [.control, .shift],
           let controller = windowController as? MainWindowController {
            if modifiers.contains(.shift) {
                controller.insertPathIntoCommandLine(self)
            } else {
                controller.insertNameIntoCommandLine(self)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Owns the window with the two panels and implements every command.
final class MainWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation,
    NSToolbarDelegate, NSToolbarItemValidation,
    PaneDelegate, CommandLineDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate
{
    private enum Defaults {
        static let leftTabs = "leftTabs"
        static let rightTabs = "rightTabs"
        static let leftSelectedTab = "leftSelectedTab"
        static let rightSelectedTab = "rightSelectedTab"
        static let showHidden = "showHidden"
        static let activeIsRight = "activeIsRight"
        static let splitConfigured = "splitConfigured"
        static let commandHistory = "commandHistory"
        static let typeToCommandLine = "typeToCommandLine"
        // Written by versions without tabs; read once to carry the folders over.
        static let legacyLeftPath = "leftPath"
        static let legacyRightPath = "rightPath"
        static let legacyLeftSort = "leftSort"
        static let legacyRightSort = "rightSort"
    }

    private let leftPane: PaneController
    private let rightPane: PaneController
    private var activePane: PaneController
    var otherPane: PaneController { activePane === leftPane ? rightPane : leftPane }
    /// The panels of the selected tabs: every command acts on these.
    var active: PanelViewController { activePane.current }
    var leftPanel: PanelViewController { leftPane.current }
    var rightPanel: PanelViewController { rightPane.current }
    /// True while a git command started from the menus is running.
    var gitBusy = false
    var other: PanelViewController { otherPane.current }
    private let splitView = NSSplitView()
    private(set) var showHidden: Bool
    var operationRunning = false
    /// The sheet of the operation holding the window: a delayed "show" must
    /// not bring up the sheet of an operation that has already ended.
    private var progressSheet: ProgressSheet?
    /// Every operation running, in the window or in the background.
    private var operations: [OperationProgress] = []
    /// Waits for the last operation to end, when quitting.
    private var whenOperationsEnd: (() -> Void)?
    /// Files taken out of archives to be opened or previewed, and archives
    /// copied from a server to be entered; removed at quit.
    let archiveCache = FileManager.default.temporaryDirectory
        .appendingPathComponent("Bifora-archivi-\(ProcessInfo.processInfo.processIdentifier)")
    private var previewExtractions = Set<String>()

    private let commandLine = CommandLineView()
    private let console = ConsoleView()
    private let terminalPane = TerminalPane()
    /// The pane under the panels: the terminal, or the output of the
    /// project and user commands.
    private let bottomArea = NSView()
    private enum BottomContent { case terminal, output }
    private var bottomContent: BottomContent = .terminal
    private var bottomBelowPanels: NSLayoutConstraint?
    private var bottomFullWindow: [NSLayoutConstraint] = []
    /// The panels hidden, the terminal over the whole window.
    private(set) var terminalFullWindow = false
    /// The folder last typed into the shell with a cd, until it reports it.
    private var terminalFolderSent: String?
    /// Follows a line sent to the terminal until the shell is back at its prompt.
    private var terminalWatch: Timer?
    let functionKeyBar = FunctionKeyBar()
    private var consoleHidden: NSLayoutConstraint?
    private var consoleShown: NSLayoutConstraint?
    private var runningCommand: ConsoleCommand?
    /// The command shown last in the output pane, for its Repeat.
    private var lastConsoleRun: (command: String, directory: URL)?
    #if DEBUG
    var debugConsoleMenu: String { console.debugMenu }
    var debugCommandLineMenu: String { commandLine.debugMenu }
    var debugTerminalText: String { terminalPane.debugText }
    var debugTerminalHasFocus: Bool { terminalPane.hasFocus }
    #endif
    /// The side covered by the quick view, if it is on.
    var quickViewPane: PaneController?
    /// Go → Open a Kubernetes Pod, while its sheet is open.
    var podChooser: PodChooser?
    lazy var quickView = QuickViewView(frame: .zero)
    /// The project command run last, for Repeat (Ctrl+Cmd+R).
    var lastProjectCommand: ProjectCommand?
    var isCommandRunning: Bool { runningCommand != nil }
    /// What is typed in a file list goes to the command line. When off,
    /// typing jumps to the file with that name.
    private var typeToCommandLine: Bool

    init() {
        let defaults = UserDefaults.standard
        let hidden = defaults.bool(forKey: Defaults.showHidden)
        showHidden = hidden
        typeToCommandLine = defaults.object(forKey: Defaults.typeToCommandLine) as? Bool ?? true
        commandLine.history = CommandHistory(entries: defaults.stringArray(forKey: Defaults.commandHistory) ?? [])

        func makePane(side: PanelSide, tabsKey: String, selectedKey: String, legacyPath: String, legacySort: String) -> PaneController {
            var tabs = TabState.decode(defaults.array(forKey: tabsKey))
            if tabs.isEmpty {
                let url = defaults.string(forKey: legacyPath).map { URL(fileURLWithPath: $0) }
                    ?? FileManager.default.homeDirectoryForCurrentUser
                tabs = [TabState(url: url, sort: FileSortOrder(encoded: defaults.string(forKey: legacySort)))]
            }
            return PaneController(
                side: side, tabs: tabs, selectedIndex: defaults.integer(forKey: selectedKey), showHidden: hidden)
        }
        leftPane = makePane(
            side: .left, tabsKey: Defaults.leftTabs, selectedKey: Defaults.leftSelectedTab,
            legacyPath: Defaults.legacyLeftPath, legacySort: Defaults.legacyLeftSort)
        rightPane = makePane(
            side: .right, tabsKey: Defaults.rightTabs, selectedKey: Defaults.rightSelectedTab,
            legacyPath: Defaults.legacyRightPath, legacySort: Defaults.legacyRightSort)
        activePane = defaults.bool(forKey: Defaults.activeIsRight) ? rightPane : leftPane

        let window = MainWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = "Bifora"
        window.minSize = NSSize(width: 640, height: 320)
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self
        // The path is already in the panel headers: without the title the
        // buttons start at the left edge.
        window.titleVisibility = .hidden
        window.toolbarStyle = .unifiedCompact
        window.toolbar = MainToolbar.make(delegate: self)

        leftPane.delegate = self
        rightPane.delegate = self
        buildContent(in: window)

        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.setFrameAutosaveName("MainWindow")
        window.layoutIfNeeded()
        if !defaults.bool(forKey: Defaults.splitConfigured) {
            splitView.setPosition(splitView.bounds.width / 2, ofDividerAt: 0)
            defaults.set(true, forKey: Defaults.splitConfigured)
        }
        splitView.autosaveName = "MainSplit"

        NotificationCenter.default.addObserver(
            self, selector: #selector(formatsChanged(_:)), name: Preferences.formatsDidChange, object: nil)

        NotificationCenter.default.addObserver(forName: Preferences.commandLineModeDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateCommandLine() }
        }

        stateReady = true
        activate(activePane)
        window.makeFirstResponder(active.table)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func buildContent(in window: NSWindow) {
        let content = NSView(frame: window.contentLayoutRect)
        window.contentView = content

        splitView.translatesAutoresizingMaskIntoConstraints = false
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.addArrangedSubview(leftPane.view)
        splitView.addArrangedSubview(rightPane.view)

        let bar = functionKeyBar
        bar.translatesAutoresizingMaskIntoConstraints = false

        bottomArea.translatesAutoresizingMaskIntoConstraints = false
        bottomArea.isHidden = true
        for view in [console, terminalPane] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            bottomArea.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: bottomArea.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: bottomArea.trailingAnchor),
                view.topAnchor.constraint(equalTo: bottomArea.topAnchor),
                view.bottomAnchor.constraint(equalTo: bottomArea.bottomAnchor),
            ])
        }
        terminalPane.isHidden = true
        terminalPane.onClose = { [weak self] in self?.setTerminalVisible(false) }
        terminalPane.onZoom = { [weak self] in self?.toggleTerminalFullWindow(nil) }
        terminalPane.onDetach = { [weak self] in self?.detachTerminal(nil) }
        terminalPane.onLeave = { [weak self] in self?.setTerminalVisible(false) }
        terminalPane.onFolder = { [weak self] folder in self?.terminalChangedFolder(folder) }
        console.onStop = { [weak self] in self?.stopCommand(nil) }
        console.onClose = { [weak self] in self?.setConsoleVisible(false) }
        console.onRepeat = { [weak self] in
            guard let self, let last = self.lastConsoleRun else { return }
            self.runInConsole(last.command, directory: last.directory, panel: self.active)
        }
        commandLine.translatesAutoresizingMaskIntoConstraints = false
        commandLine.delegate = self

        content.addSubview(splitView)
        content.addSubview(bottomArea)
        content.addSubview(commandLine)
        content.addSubview(bar)
        let hidden = bottomArea.heightAnchor.constraint(equalToConstant: 0)
        consoleHidden = hidden
        consoleShown = bottomArea.heightAnchor.constraint(equalTo: content.heightAnchor, multiplier: 0.36)
        let below = bottomArea.topAnchor.constraint(equalTo: splitView.bottomAnchor)
        bottomBelowPanels = below
        let collapsed = splitView.heightAnchor.constraint(equalToConstant: 0)
        collapsed.priority = .defaultLow
        bottomFullWindow = [bottomArea.topAnchor.constraint(equalTo: content.topAnchor), collapsed]
        NSLayoutConstraint.activate([
            splitView.topAnchor.constraint(equalTo: content.topAnchor),
            splitView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            below,
            bottomArea.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bottomArea.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            hidden,
            commandLine.topAnchor.constraint(equalTo: bottomArea.bottomAnchor),
            commandLine.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            commandLine.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            bar.topAnchor.constraint(equalTo: commandLine.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    // MARK: - State

    /// False while the window is being built, so that the half-restored
    /// panes do not overwrite the saved state.
    private var stateReady = false

    /// Remembers every open tab of both panes with its directory and sort
    /// order, which tab is selected and which pane is active.
    func saveState() {
        guard stateReady else { return }
        let defaults = UserDefaults.standard
        defaults.set(leftPane.encodedTabs, forKey: Defaults.leftTabs)
        defaults.set(rightPane.encodedTabs, forKey: Defaults.rightTabs)
        defaults.set(leftPane.selectedIndex, forKey: Defaults.leftSelectedTab)
        defaults.set(rightPane.selectedIndex, forKey: Defaults.rightSelectedTab)
        defaults.set(showHidden, forKey: Defaults.showHidden)
        defaults.set(activePane === rightPane, forKey: Defaults.activeIsRight)
    }

    func windowWillClose(_ notification: Notification) {
        saveState()
        terminalPane.terminateAll()
    }

    // MARK: - PaneDelegate

    private func activate(_ pane: PaneController) {
        // Going to the side of the quick view puts its files back.
        if pane === quickViewPane { closeQuickView() }
        activePane = pane
        leftPane.isActive = pane === leftPane
        rightPane.isActive = pane === rightPane
        updateTitle()
        reloadPreview()
    }

    /// A new tab on one side, on the folder that side shows, made active.
    func newTab(on side: PanelSide) {
        let pane = side == .left ? leftPane : rightPane
        pane.newTab(at: pane.current.remote?.url ?? pane.current.currentURL)
        activate(pane)
    }

    func paneDidBecomeActive(_ pane: PaneController) {
        activate(pane)
    }

    func pane(_ pane: PaneController, sendTabAt url: URL, closingIndex: Int?) {
        let target = pane === leftPane ? rightPane : leftPane
        target.newTab(at: url)
        if let closingIndex { pane.closeTab(closingIndex) }
        activate(target)
    }

    /// A tab dragged onto the other pane's tab bar: opened there where it
    /// was dropped, and closed where it was unless copied (the last tab of
    /// a pane is always copied: a pane is never left without one).
    func pane(_ pane: PaneController, receivedTabFrom bar: TabBarView, index: Int, at position: Int, copy: Bool) {
        guard let source = [leftPane, rightPane].first(where: { $0.owns(bar) }), source !== pane,
              let state = source.tabState(index) else { return }
        pane.insertTab(at: state.url, sort: state.sort, position: position)
        if !copy, source.canCloseTab { source.closeTab(index) }
        activate(pane)
    }

    #if DEBUG
    /// `tabDrop:left:2:0` drops the third tab of the left bar before the
    /// first of the same bar; `tabDrop:left:0:1:right:copy` onto the right
    /// bar, copied. Then prints the tabs of both panes.
    func debugDropTab(_ fields: [String]) -> String {
        func pane(_ name: String) -> PaneController { name == "right" ? rightPane : leftPane }
        guard fields.count >= 3, let index = Int(fields[1]), let position = Int(fields[2]) else { return "tabDrop: ?" }
        let source = pane(fields[0])
        let target = fields.count > 3 ? pane(fields[3]) : source
        target.debugTabBar.drop(from: source.debugTabBar, index: index, at: position, copy: fields.last == "copy")
        return "tabs: L[\(leftPane.debugTabs)]  R[\(rightPane.debugTabs)]"
    }

    /// The tabs of both panes as their bars show them, title and tooltip.
    var debugTabLabels: String {
        "schede: L[\(leftPane.debugTabLabels)]  R[\(rightPane.debugTabLabels)]"
    }
    #endif

    /// Panels → Reopen Closed Tab (Shift+Cmd+T).
    @objc func reopenClosedTab(_ sender: Any?) {
        activePane.reopenClosedTab()
    }

    #if DEBUG
    var debugActiveTabMenu: String { activePane.debugTabMenu }
    #endif

    func paneCursorDidChange(_ pane: PaneController) {
        guard pane === activePane else { return }
        updateTitle()
        reloadPreview()
        updateQuickView()
    }

    func paneWantsSwitch(_ pane: PaneController) {
        switchPanel(nil)
    }

    func paneStateDidChange(_ pane: PaneController) {
        // Saved at every change, so the tabs survive even a crash or a kill.
        saveState()
    }

    private func updateTitle() {
        let path = (active.currentURL.path as NSString).abbreviatingWithTildeInPath
        window?.title = "Bifora — \(path)"
        updateCommandLine()
        terminalFollowsActivePanel()
    }

    /// Whether the place of the active panel runs commands: this Mac, or a
    /// server, container or pod that takes them.
    private var activePlaceTakesCommands: Bool {
        active.remote.map { RemoteSessions.shared.connection(for: $0).acceptsCommands != false } ?? true
    }

    /// Where the command line runs: this Mac, or the server or container
    /// of the active panel, if it takes commands.
    private func updateCommandLine() {
        guard let remote = active.remote else {
            commandLine.directory = (active.workingDirectory.path as NSString).abbreviatingWithTildeInPath
            commandLine.setAvailable(true, placeholder: L("Comando zsh"))
            return
        }
        commandLine.directory = Self.describe(remote)
        if remote.isKubernetesConfig {
            commandLine.setAvailable(false, placeholder: L("Qui non si eseguono comandi"))
            return
        }
        let accepts = RemoteSessions.shared.connection(for: remote).acceptsCommands != false
        let output = Preferences.shared.commandLineMode == .output
        commandLine.setAvailable(accepts, placeholder: !accepts ? L("Questo server offre solo SFTP: niente comandi")
            : remote.isContainer ? (output ? L("Comando sh nel contenitore") : L("Comando nel contenitore"))
            : (output ? L("Comando sh sul server") : L("Comando sul server")))
    }

    /// A folder of a server as the command line and the output show it.
    static func describe(_ location: RemoteLocation) -> String {
        (location.isContainer && !location.isKubernetes ? location.host : location.title) + ":" + (location.path.isEmpty ? "~" : location.path)
    }

    // MARK: - Menu and toolbar validation

    /// Whether a command makes sense right now. Shared by the menus and
    /// the toolbar, so a button is dimmed exactly when its menu item is.
    private func canPerform(_ action: Selector?) -> Bool {
        // A folder on a server: only what can be done there over SFTP.
        if let action, active.isRemote, Self.localOnly.contains(action) { return false }
        if let action, other.isRemote, Self.needsLocalOther.contains(action) { return false }
        switch action {
        case #selector(goBack(_:)): return active.canGoBack
        case #selector(goForward(_:)): return active.canGoForward
        case #selector(goParent(_:)): return active.currentURL.path != "/"
        case #selector(unmarkAll(_:)): return active.hasMarks
        case #selector(closePanelTab(_:)), #selector(closeOtherPanelTabs(_:)),
             #selector(nextPanelTab(_:)), #selector(previousPanelTab(_:)):
            return activePane.canCloseTab
        case #selector(runCommandLine(_:)), #selector(runCommandLineInTerminal(_:)):
            // A line to run, and a place that runs it (not a server with
            // only SFTP, nor ConfigMaps and Secrets).
            return !commandLine.isEmpty && commandLine.isAvailable && activePlaceTakesCommands
        case #selector(startPortForward(_:)): return activePod != nil
        case #selector(renderKustomize(_:)), #selector(renderHelm(_:)), #selector(diffWithCluster(_:)), #selector(applyToCluster(_:)):
            return !active.isRemote && !active.isShowingHistory
        case #selector(stopCommand(_:)): return runningCommand != nil
        case #selector(openTerminalHere(_:)): return activePlaceTakesCommands
        case #selector(reopenClosedTab(_:)): return !activePane.closedTabs.isEmpty
        case #selector(repeatProjectCommand(_:)): return lastProjectCommand != nil && runningCommand == nil
        case #selector(runProjectCommand(_:)): return runningCommand == nil
        case #selector(clearConsole(_:)): return !console.isEmpty
        case #selector(gitStage(_:)), #selector(gitUnstage(_:)), #selector(gitStageAll(_:)),
             #selector(gitDiscard(_:)), #selector(gitContinue(_:)), #selector(gitAbort(_:)),
             #selector(gitUntrack(_:)), #selector(gitBranchFromCommit(_:)), #selector(gitTagCommit(_:)),
             #selector(gitCherryPick(_:)), #selector(gitRevert(_:)), #selector(gitStashChosen(_:)),
             #selector(gitBlame(_:)), #selector(gitOpenOnSite(_:)),
             #selector(gitCommit(_:)), #selector(gitDiff(_:)), #selector(gitShowChanges(_:)),
             #selector(gitHistory(_:)), #selector(gitFetch(_:)), #selector(gitPull(_:)),
             #selector(gitPush(_:)), #selector(gitStashPush(_:)), #selector(gitIgnore(_:)),
             #selector(gitShowStatus(_:)), #selector(gitCompareWithRef(_:)):
            return canPerformGit(action)
        case #selector(gitResolveConflict(_:)):
            return !gitBusy && conflictedTarget() != nil
        case #selector(compareDirectories(_:)):
            return !leftPane.current.isShowingHistory && !rightPane.current.isShowingHistory
        case #selector(gitInit(_:)), #selector(gitClone(_:)):
            return canMakeRepository(action)
        // The rows of a history are commits: nothing to do to them as files.
        case #selector(copyFiles(_:)), #selector(viewFile(_:)), #selector(viewFileInBifora(_:)), #selector(openFolderInEditor(_:)),
             #selector(compareFiles(_:)), #selector(unpackFiles(_:)),
             #selector(revealInFinder(_:)), #selector(copyPath(_:)), #selector(copy(_:)),
             #selector(markAll(_:)), #selector(markGroup(_:)), #selector(unmarkGroup(_:)),
             #selector(invertMarks(_:)), #selector(openInNewTab(_:)):
            return !active.isShowingHistory
        // Files can be moved out of an archive, deleted in it and pasted
        // into it when Bifora can write it again.
        case #selector(moveFiles(_:)), #selector(trashFiles(_:)), #selector(deleteFiles(_:)), #selector(paste(_:)):
            guard !active.isShowingHistory, action != #selector(paste(_:)) || !active.isShowingResults else { return false }
            return active.archive.map { (try? checkEditable($0.archive)) != nil } ?? true
        // Other changes inside archives are not possible.
        case #selector(renameFile(_:)), #selector(newFolder(_:)), #selector(copyAsContext(_:)),
             #selector(multiRename(_:)), #selector(showChecksums(_:)), #selector(makeSymbolicLink(_:)),
             #selector(toggleExecutable(_:)),
             #selector(editFile(_:)), #selector(newFile(_:)), #selector(changeAttributes(_:)),
             #selector(packFiles(_:)), #selector(packFilesWithPassword(_:)):
            return active.archive == nil && !active.isShowingHistory
        default: return true
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        func check(_ on: Bool) { menuItem.state = on ? .on : .off }
        switch menuItem.action {
        case #selector(toggleHidden(_:)): check(showHidden)
        case #selector(sortByName(_:)): check(active.sortOrder.key == .name)
        case #selector(sortByExt(_:)): check(active.sortOrder.key == .ext)
        case #selector(sortByDate(_:)): check(active.sortOrder.key == .date)
        case #selector(sortBySize(_:)): check(active.sortOrder.key == .size)
        case #selector(toggleTypeToCommandLine(_:)): check(typeToCommandLine)
        case #selector(toggleQuickView(_:)): check(quickViewPane != nil)
        case #selector(toggleConsole(_:)): check(bottomVisible && bottomContent == .output)
        case #selector(toggleTerminal(_:)): check(bottomVisible && bottomContent == .terminal)
        case #selector(toggleTerminalFullWindow(_:)): check(terminalFullWindow)
        case #selector(gitContinue(_:)): menuItem.title = GitText.continueTitle(active.gitStatus?.pending)
        case #selector(gitAbort(_:)): menuItem.title = GitText.abortTitle(active.gitStatus?.pending)
        case #selector(toggleRecentMark(_:)):
            // The item says from when changes are highlighted, once a moment is marked.
            let mark = Preferences.shared.highlightsRecentChanges ? Preferences.shared.recentChangesMark : nil
            check(mark != nil)
            menuItem.title = mark.map {
                L("Modifiche evidenziate dalle %@", DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short))
            } ?? L("Evidenzia le modifiche da adesso")
        default: break
        }
        // On a file the command opens it as an archive; on a package it
        // shows what it holds.
        if menuItem.action == #selector(showPackageContents(_:)) {
            menuItem.title = active.cursorItem.map { $0.isDirectory || $0.isParentEntry } ?? true
                ? L("Mostra contenuto pacchetto") : L("Apri come archivio")
        }
        // What is turned off in Settings → Containers is not in the menus.
        if menuItem.action == #selector(openContainer(_:)) { menuItem.isHidden = !Preferences.shared.showsDocker }
        if menuItem.action == #selector(openPod(_:)) { menuItem.isHidden = !Preferences.shared.showsKubernetes }
        return canPerform(menuItem.action)
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        if item.action == #selector(toggleHidden(_:)) {
            // The icon tells whether hidden files are on show.
            item.image = MainToolbar.image(MainToolbar.hiddenSymbol(shown: showHidden), description: item.label)
        }
        return canPerform(item.action)
    }

    // MARK: - Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        MainToolbar.defaultItems
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        MainToolbar.allowedItems
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        MainToolbar.makeItem(itemIdentifier, target: self)
    }

    // MARK: - Panels

    @objc func switchPanel(_ sender: Any?) {
        other.focus()
    }

    @objc func swapPanels(_ sender: Any?) {
        let leftURL = leftPane.current.currentURL
        let rightURL = rightPane.current.currentURL
        leftPane.current.navigate(to: rightURL)
        rightPane.current.navigate(to: leftURL)
    }

    @objc func syncPanels(_ sender: Any?) {
        other.navigate(to: active.currentURL)
    }

    @objc func refresh(_ sender: Any?) {
        leftPane.refreshAll()
        rightPane.refreshAll()
    }

    /// Dates and sizes are written anew in every list.
    @objc private func formatsChanged(_ notification: Notification) {
        leftPane.refreshAll()
        rightPane.refreshAll()
    }

    @objc func toggleHidden(_ sender: Any?) {
        showHidden.toggle()
        leftPane.showHidden = showHidden
        rightPane.showHidden = showHidden
        saveState()
    }

    // MARK: - Tabs and volumes

    /// Cmd+T: a new tab on the same directory.
    @objc func newPanelTab(_ sender: Any?) {
        activePane.newTab(at: active.currentURL)
    }

    /// View → Highlight Changes from Now: changes count from this moment,
    /// in every panel, until chosen again. It turns the highlighting on.
    @objc func toggleRecentMark(_ sender: Any?) {
        let preferences = Preferences.shared
        if preferences.highlightsRecentChanges, preferences.recentChangesMark != nil {
            preferences.recentChangesMark = nil
        } else {
            preferences.recentChangesMark = Date()
            preferences.highlightsRecentChanges = true
        }
    }

    /// File → Multi-Rename (Ctrl+M): the marked files, or all those of the
    /// list, renamed together after a preview.
    @objc func multiRename(_ sender: Any?) {
        let panel = active
        guard panel.archive == nil, !panel.isShowingHistory, let window else {
            NSSound.beep()
            return
        }
        let marked = panel.markedItems
        let items = (marked.isEmpty ? panel.items : marked).filter { !$0.isParentEntry }
        guard !items.isEmpty else {
            NSSound.beep()
            return
        }
        MultiRenameController.show(items.map { RenameEntry(url: $0.url, modified: $0.modified) }, on: window) { [weak self] in
            self?.refresh(nil)
        }
    }

    /// Tools → Checksums: of the marked files, or of the one under the
    /// cursor; on a file of checksums, the files it lists are checked.
    @objc func showChecksums(_ sender: Any?) {
        let panel = active
        let marked = panel.markedItems.filter { !$0.isDirectory }
        let files = !marked.isEmpty ? marked
            : panel.cursorItem.flatMap { $0.isDirectory || $0.isParentEntry ? nil : [$0] } ?? []
        guard panel.archive == nil, !panel.isShowingHistory, !files.isEmpty else {
            NSSound.beep()
            return
        }
        if files.count == 1, ChecksumFile.isChecksumFile(named: files[0].name),
           let text = try? String(contentsOf: files[0].url, encoding: .utf8), !ChecksumFile.parse(text).isEmpty {
            ChecksumWindowController.show(verifying: files[0].url)
        } else {
            ChecksumWindowController.show(computing: files.map(\.url))
        }
    }

    /// View → Calculate Folder Sizes (Option+Cmd+Return): every folder of
    /// the active panel.
    @objc func calculateFolderSizes(_ sender: Any?) {
        active.computeAllSizes()
    }

    /// Tools → What Takes Space: the folder of the active panel, read
    /// once, shown largest first.
    @objc func showDiskUsage(_ sender: Any?) {
        guard !active.isRemote else { return NSSound.beep() }
        DiskUsageWindowController.show(active.workingDirectory) { [weak self] url in self?.reveal(url) }
    }

    /// Tools → Clean Up Build Folders: `node_modules`, `.build`,
    /// `target`, `bin` and `obj`… under the folder of the active panel.
    @objc func cleanUpBuildFolders(_ sender: Any?) {
        guard !active.isRemote else { return NSSound.beep() }
        CleanupWindowController.show(active.workingDirectory) { [weak self] url in self?.reveal(url) }
    }

    /// Tools → Make Symbolic Link (Ctrl+Shift+F5): a link to the file or
    /// folder under the cursor, in the folder of the other panel.
    @objc func makeSymbolicLink(_ sender: Any?) {
        let panel = active, opposite = other
        guard panel.archive == nil, !panel.isShowingHistory, opposite.archive == nil, !opposite.isShowingHistory,
              !opposite.isShowingResults, let item = panel.cursorItem, !item.isParentEntry else {
            NSSound.beep()
            return
        }
        let proposed = opposite.currentURL.appendingPathComponent(item.url.lastPathComponent).path
        guard let typed = Prompt.text(
            title: L("Crea collegamento simbolico"),
            message: L("Collegamento a %@, da creare in:", (item.url.path as NSString).abbreviatingWithTildeInPath),
            defaultValue: proposed, okTitle: L("Crea"))?.trimmingCharacters(in: .whitespaces), !typed.isEmpty else { return }
        let link = URL(fileURLWithPath: (typed as NSString).expandingTildeInPath)
        do {
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: item.url)
        } catch {
            Prompt.error(error)
        }
        refresh(nil)
    }

    /// Tools → Make Executable or Not: the executable bits of the marked
    /// files, or of the one under the cursor, added where they can read, or
    /// taken away when all of them already are executable.
    @objc func toggleExecutable(_ sender: Any?) {
        let panel = active
        let marked = panel.markedItems.filter { !$0.isDirectory }
        let files = !marked.isEmpty ? marked
            : panel.cursorItem.flatMap { $0.isDirectory || $0.isParentEntry ? nil : [$0] } ?? []
        guard panel.archive == nil, !panel.isShowingHistory, !files.isEmpty else {
            NSSound.beep()
            return
        }
        do {
            let executable = try FileUtilities.toggleExecutable(files.map(\.url))
            refresh(nil)
            panel.showNotice(executable
                ? L("Resi eseguibili: %@", String(files.count)) : L("Non più eseguibili: %@", String(files.count)))
        } catch {
            Prompt.error(error)
        }
    }

    /// Opens `url` in a new tab of the active panel.
    func openTab(at url: URL) {
        activePane.newTab(at: url)
    }

    /// What `bifora` on the command line asks: each folder in a new tab of
    /// its side (or in the tab shown), a file in its folder with the cursor
    /// on it; the side of the last one becomes active. Then the viewer or
    /// the comparison, if asked.
    func openFromCommandLine(_ request: LaunchRequest) -> MCPToolResult {
        var shown: [String] = []
        for target in request.targets {
            let pane = target.side == .left ? leftPane : target.side == .right ? rightPane : activePane
            var folder: URL
            var name: String?
            if RemoteLocation.isAddress(target.path) {
                guard let url = URL(string: target.path) else { continue }
                folder = url
            } else {
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory) else {
                    return .failure("Nothing at \(target.path)")
                }
                folder = URL(fileURLWithPath: target.path, isDirectory: isDirectory.boolValue)
                if !isDirectory.boolValue {
                    name = folder.lastPathComponent
                    folder = folder.deletingLastPathComponent()
                }
                if name?.hasPrefix(".") == true || folder.lastPathComponent.hasPrefix("."), !showHidden { toggleHidden(nil) }
            }
            if request.sameTab {
                _ = pane.current.navigate(to: folder, cursorOn: name, presentErrors: false)
            } else {
                pane.newTab(at: folder)
                if let name { _ = pane.current.navigate(to: folder, cursorOn: name, recordHistory: false, presentErrors: false) }
            }
            activate(pane)
            shown.append(target.path)
        }
        if let view = request.view {
            ViewerWindowController.show(URL(fileURLWithPath: view), line: request.viewLine)
        }
        if let compare = request.compare, compare.count == 2 {
            CompareWindowController.show(left: URL(fileURLWithPath: compare[0]), right: URL(fileURLWithPath: compare[1]),
                                         leftPath: compare[0], rightPath: compare[1])
        }
        if request.view == nil && request.compare == nil { active.focus() }
        return MCPToolResult(shown.joined(separator: "\n"))
    }

    @objc func openInNewTab(_ sender: Any?) {
        guard let item = active.cursorItem, item.isDirectory else {
            NSSound.beep()
            return
        }
        activePane.newTab(at: item.url)
    }

    @objc func closePanelTab(_ sender: Any?) {
        activePane.closeTab(activePane.selectedIndex)
    }

    @objc func closeOtherPanelTabs(_ sender: Any?) {
        activePane.closeOtherTabs()
    }

    @objc func nextPanelTab(_ sender: Any?) {
        activePane.selectNextTab(offset: 1)
    }

    @objc func previousPanelTab(_ sender: Any?) {
        activePane.selectNextTab(offset: -1)
    }

    @objc func showLeftVolumes(_ sender: Any?) {
        leftPane.showVolumeMenu()
    }

    @objc func showRightVolumes(_ sender: Any?) {
        rightPane.showVolumeMenu()
    }

    // MARK: - Command line

    /// Keys pressed in a file list that belong to the command line: the list
    /// keeps the focus and the line fills up.
    func pane(_ pane: PaneController, interceptKey event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case Key.returnKey, Key.keypadEnter:
            if modifiers == .control {
                insertNameIntoCommandLine(nil)
            } else if modifiers == [.control, .shift] {
                insertPathIntoCommandLine(nil)
            } else if !commandLine.isEmpty, modifiers.isEmpty || modifiers == .shift {
                runCommandLine(inTerminal: modifiers == .shift)
            } else {
                return false
            }
            return true
        case Key.escape where modifiers.isEmpty:
            if !commandLine.isEmpty {
                commandLine.clear()
            } else if bottomVisible {
                hideBottom()
            } else {
                return false
            }
            return true
        case Key.backspace where modifiers.isEmpty && !commandLine.isEmpty:
            commandLine.deleteLastCharacter()
            return true
        case Key.left, Key.right:
            guard modifiers.isEmpty, !commandLine.isEmpty else { return false }
            commandLine.focus()
            return true
        case Key.space where commandLine.isEmpty,
             Key.keypadPlus, Key.keypadMinus, Key.keypadMultiply:
            return false  // marking keys of the file list
        default:
            break
        }
        // Anything printable. Option stays allowed: on many keyboards it is
        // how [ ] { } ~ and @ are typed.
        guard typeToCommandLine, commandLine.isAvailable, modifiers.isDisjoint(with: [.command, .control]),
              let typed = event.characters, !typed.isEmpty,
              typed.unicodeScalars.allSatisfy({ scalar in
                  scalar.value >= 0x20 && scalar.value != 0x7F && !(0xF700...0xF8FF).contains(scalar.value)
              }) else { return false }
        commandLine.insert(typed)
        return true
    }

    func commandLineDidSubmit(_ commandLine: CommandLineView, inTerminal: Bool) {
        runCommandLine(inTerminal: inTerminal)
    }

    func commandLineWantsPanel(_ commandLine: CommandLineView) {
        active.focus()
    }

    func commandLine(_ commandLine: CommandLineView, wantsInsertionOfFullPath fullPath: Bool) {
        if fullPath { insertPathIntoCommandLine(nil) } else { insertNameIntoCommandLine(nil) }
    }

    @objc func focusCommandLine(_ sender: Any?) {
        commandLine.focus()
    }

    /// Ctrl+Return: the name of the file under the cursor, quoted if needed.
    @objc func insertNameIntoCommandLine(_ sender: Any?) {
        guard let item = active.cursorItem else {
            NSSound.beep()
            return
        }
        commandLine.insert(ShellQuote.quote(item.name) + " ")
    }

    /// Ctrl+Shift+Return: the same, with its full path.
    @objc func insertPathIntoCommandLine(_ sender: Any?) {
        guard let item = active.cursorItem else {
            NSSound.beep()
            return
        }
        commandLine.insert(ShellQuote.quote(item.url.path) + " ")
    }

    /// Ctrl+P: the directory of the active panel.
    @objc func insertDirectoryIntoCommandLine(_ sender: Any?) {
        var path = active.remote.map { $0.path.isEmpty ? "~" : $0.path } ?? active.workingDirectory.path
        if !path.hasSuffix("/") { path += "/" }
        commandLine.insert(ShellQuote.quote(path))
    }

    @objc func runCommandLine(_ sender: Any?) { runCommandLine(inTerminal: false) }
    @objc func runCommandLineInTerminal(_ sender: Any?) { runCommandLine(inTerminal: true) }

    @objc func openTerminalHere(_ sender: Any?) {
        // On a server or in a container: a shell there, in the folder.
        if let remote = active.remote {
            let connection = RemoteSessions.shared.connection(for: remote)
            openInTerminal(connection.terminalCommand(folder: remote.path, command: ""),
                           directory: FileManager.default.homeDirectoryForCurrentUser)
            return
        }
        openInTerminal("", directory: active.workingDirectory)
    }

    /// Commands → Launch Agent Here (Ctrl+Cmd+A): the coding agent chosen in
    /// the settings (`claude` unless changed) in the chosen terminal, in the
    /// folder of the active panel or at the top of its repository.
    @objc func launchAgent(_ sender: Any?) {
        let folder = active.workingDirectory
        let root = Git.executable == nil ? nil : Git.locate(folder)?.root
        let directory = Preferences.shared.agentFolder.resolve(folder, repositoryRoot: root)
        openInTerminal(Preferences.shared.agentCommand, directory: directory)
    }

    @objc func stopCommand(_ sender: Any?) {
        runningCommand?.terminate()
    }

    /// Commands → Show Command Output (Ctrl+Shift+O): what the project
    /// and user commands printed.
    @objc func toggleConsole(_ sender: Any?) {
        if bottomVisible && bottomContent == .output { hideBottom() } else { showBottom(.output) }
    }

    @objc func clearConsole(_ sender: Any?) {
        console.clear()
        if runningCommand == nil { setConsoleVisible(false) }
    }

    @objc func toggleTypeToCommandLine(_ sender: Any?) {
        typeToCommandLine.toggle()
        UserDefaults.standard.set(typeToCommandLine, forKey: Defaults.typeToCommandLine)
    }

    private func setConsoleVisible(_ visible: Bool) {
        if visible { showBottom(.output) } else if bottomContent == .output { hideBottom() }
    }

    private var bottomVisible: Bool { !bottomArea.isHidden }

    /// The pane under the panels, with the terminal or the output.
    private func showBottom(_ content: BottomContent) {
        bottomContent = content
        console.isHidden = content != .output
        terminalPane.isHidden = content != .terminal
        guard bottomArea.isHidden else { return }
        bottomArea.isHidden = false
        consoleHidden?.isActive = false
        if !terminalFullWindow { consoleShown?.isActive = true }
    }

    private func hideBottom() {
        if terminalFullWindow { setTerminalFullWindow(false) }
        if terminalPane.hasFocus { active.focus() }
        bottomArea.isHidden = true
        consoleShown?.isActive = false
        consoleHidden?.isActive = true
    }

    // MARK: - Terminal

    /// Where the shell of the active panel runs: on its server or in its
    /// container when that takes commands, else on this Mac.
    private func terminalPlace(for panel: PanelViewController)
        -> (target: TerminalSession.Target, folder: String, connection: RemoteFileSystem?) {
        if let remote = panel.remote {
            let connection = RemoteSessions.shared.connection(for: remote)
            if connection.acceptsCommands != false { return (.remote(remote.server), remote.path, connection) }
        }
        return (.local, panel.workingDirectory.path, nil)
    }

    /// The terminal of the active panel, shown (and started if needed).
    @discardableResult
    private func showTerminal() -> TerminalSession? {
        let place = terminalPlace(for: active)
        do {
            let session = try terminalPane.show(place.target, folder: place.folder, connection: place.connection)
            showBottom(.terminal)
            return session
        } catch {
            Prompt.error(error)
            return nil
        }
    }

    private func setTerminalVisible(_ visible: Bool) {
        if visible {
            if showTerminal() != nil { syncTerminalFolder() }
        } else if bottomContent == .terminal {
            hideBottom()
        }
    }

    /// Commands → Show Terminal (Ctrl+O): the shell under the panels, with
    /// the keyboard; again (or Ctrl+O at its prompt), back to the panels.
    @objc func toggleTerminal(_ sender: Any?) {
        if bottomVisible && bottomContent == .terminal {
            setTerminalVisible(false)
        } else {
            setTerminalVisible(true)
            terminalPane.focus()
        }
    }

    /// Commands → Terminal or Panels (Ctrl+Cmd+O): the keyboard to the
    /// terminal, or back to the panels; it works whatever runs there.
    @objc func switchTerminalFocus(_ sender: Any?) {
        if terminalPane.hasFocus {
            active.focus()
        } else {
            setTerminalVisible(true)
            terminalPane.focus()
        }
    }

    /// Commands → Terminal in the Whole Window (Ctrl+Option+O), also the
    /// zoom button of the terminal.
    @objc func toggleTerminalFullWindow(_ sender: Any?) {
        setTerminalFullWindow(!terminalFullWindow)
    }

    /// Commands → Detach Terminal: the shell shown goes on in a window of
    /// its own, and another one starts under the panels.
    @objc func detachTerminal(_ sender: Any?) {
        if !(bottomVisible && bottomContent == .terminal) { setTerminalVisible(true) }
        let size = terminalPane.current?.view.frame.size ?? NSSize(width: 800, height: 400)
        guard let session = terminalPane.detach() else { return }
        terminalWatch?.invalidate()
        terminalWatch = nil
        TerminalWindowController.show(session, size: size)
        showTerminal()
    }

    private func setTerminalFullWindow(_ full: Bool) {
        guard full != terminalFullWindow else { return }
        if full {
            guard showTerminal() != nil else { return }
            terminalFullWindow = true
            consoleShown?.isActive = false
            bottomBelowPanels?.isActive = false
            NSLayoutConstraint.activate(bottomFullWindow)
            splitView.isHidden = true
            terminalPane.setZoomed(true)
            terminalPane.focus()
        } else {
            terminalFullWindow = false
            NSLayoutConstraint.deactivate(bottomFullWindow)
            bottomBelowPanels?.isActive = true
            splitView.isHidden = false
            terminalPane.setZoomed(false)
            if bottomVisible { consoleShown?.isActive = true }
            active.focus()
        }
    }

    /// A line of the command line, typed into the shell of the active
    /// panel. False when a program is running there: the line stays.
    private func sendToTerminal(_ command: String) -> Bool {
        let place = terminalPlace(for: active)
        let wasRunning = terminalPane.isRunning(place.target)
        guard let session = showTerminal() else { return false }
        if wasRunning, session.target == .local {
            guard session.isIdle else {
                NSSound.beep()
                terminalPane.focus()
                return false
            }
            syncTerminalFolder()
        }
        if !wasRunning, session.target == .local {
            // A shell just started reads the line once it is at its
            // prompt: typed earlier, the terminal would show it twice.
            whenIdle(session, within: 5) { [weak self] in
                session.send(command + "\r")
                self?.watchTerminal(session)
            }
            return true
        }
        session.send(command + "\r")
        watchTerminal(session)
        return true
    }

    /// Runs `then` once the shell waits at its prompt, or after `seconds`.
    private func whenIdle(_ session: TerminalSession, within seconds: TimeInterval, then: @escaping () -> Void) {
        let deadline = Date().addingTimeInterval(seconds)
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
            MainActor.assumeIsolated {
                guard session.isIdle || Date() > deadline || !session.isRunning else { return }
                timer.invalidate()
                if session.isRunning { then() }
            }
        }
    }

    /// After a line is sent: a program still running after half a second
    /// gets the keyboard (vi, top, a question); when the shell is back at
    /// its prompt the panels are read again, and get the keyboard back if
    /// the program had it. A shell on a server cannot be followed: it gets
    /// the keyboard at once.
    private func watchTerminal(_ session: TerminalSession) {
        terminalWatch?.invalidate()
        guard session.target == .local else {
            terminalPane.focus()
            return
        }
        var ticks = 0
        var tookKeyboard = false
        terminalWatch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, session.isRunning else {
                    timer.invalidate()
                    return
                }
                ticks += 1
                guard ticks >= 2 else { return }
                if session.isIdle {
                    timer.invalidate()
                    self.terminalWatch = nil
                    self.leftPane.refreshAll()
                    self.rightPane.refreshAll()
                    if tookKeyboard, self.terminalPane.hasFocus { self.active.focus() }
                } else if !tookKeyboard {
                    tookKeyboard = true
                    if !self.terminalPane.hasFocus { self.terminalPane.focus() }
                }
            }
        }
    }

    /// The panel moved: the shell follows it, if it waits at its prompt.
    private func syncTerminalFolder() {
        guard bottomVisible, bottomContent == .terminal, let session = terminalPane.current,
              session.target == .local, session.isRunning, active.remote == nil, session.isIdle else { return }
        let folder = active.workingDirectory.resolvingSymlinksInPath().path
        guard let shellFolder = session.folder,
              URL(fileURLWithPath: shellFolder).resolvingSymlinksInPath().path != folder,
              terminalFolderSent != folder else { return }
        terminalFolderSent = folder
        session.send(TerminalShell.changeDirectory(to: folder))
    }

    /// The shell went somewhere else: the active panel follows it.
    private func terminalChangedFolder(_ folder: String) {
        terminalFolderSent = nil
        guard active.remote == nil else { return }
        let target = URL(fileURLWithPath: folder, isDirectory: true)
        guard target.resolvingSymlinksInPath().path != active.workingDirectory.resolvingSymlinksInPath().path else { return }
        active.navigate(to: target, presentErrors: false)
    }

    /// The terminal shows the shell of the active panel, when it is open.
    private func terminalFollowsActivePanel() {
        guard bottomVisible, bottomContent == .terminal else { return }
        let place = terminalPlace(for: active)
        if terminalPane.current?.target != place.target {
            _ = try? terminalPane.show(place.target, folder: place.folder, connection: place.connection)
        } else {
            syncTerminalFolder()
        }
    }

    /// Hands the command line to zsh, in the directory of the active panel.
    /// The output goes to the console; when the shell ends, the panel
    /// follows it to the directory it was left in, so `cd` works.
    private func runCommandLine(inTerminal: Bool) {
        let command = commandLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, commandLine.isAvailable else { return }
        let panel = active
        // Shift+Return: a window of the terminal application, on the
        // server (ssh) or in the container when the panel is there.
        if inTerminal {
            if let remote = panel.remote {
                let connection = RemoteSessions.shared.connection(for: remote)
                guard openInTerminal(connection.terminalCommand(folder: remote.path, command: command),
                                     directory: FileManager.default.homeDirectoryForCurrentUser) else { return }
            } else {
                // Inside an archive there is no directory to run in: its folder is used.
                guard openInTerminal(command, directory: panel.workingDirectory) else { return }
            }
            remember(command)
            return
        }
        // Each line on its own, its output in the output pane.
        if Preferences.shared.commandLineMode == .output {
            guard runningCommand == nil else {
                NSSound.beep()
                return
            }
            remember(command)
            runInConsole(command, directory: panel.remote?.url ?? panel.workingDirectory, panel: panel)
            return
        }
        guard sendToTerminal(command) else { return }
        remember(command)
    }

    /// The toolbar's button: the pane the command line writes into.
    @objc func toggleCommandPane(_ sender: Any?) {
        if Preferences.shared.commandLineMode == .terminal { toggleTerminal(sender) } else { toggleConsole(sender) }
    }

    /// Runs a line in zsh in `directory`, the output in the console; when it
    /// ends, `panel` follows a `cd` and both panels are read again.
    func runInConsole(_ command: String, directory: URL, panel: PanelViewController) {
        guard runningCommand == nil else {
            NSSound.beep()
            return
        }
        lastConsoleRun = (command, directory)
        if let location = RemoteLocation(url: directory) {
            runRemotely(command, in: location, panel: panel)
            return
        }
        let shell = ShellCommand(command, directory: directory)
        shell.onOutput = { [weak self] text in
            // Synchronous on purpose: a command that floods the output is
            // slowed down to what the window can show.
            DispatchQueue.main.sync {
                guard let self else { return }
                self.console.append(TerminalText.plain(text))
                self.setConsoleVisible(true)
            }
        }
        shell.onExit = { [weak self] result in
            DispatchQueue.main.async {
                self?.commandFinished(shell, result: result, panel: panel, startedIn: directory)
            }
        }
        console.begin(command: command, directory: (directory.path as NSString).abbreviatingWithTildeInPath)
        do {
            try shell.start()
        } catch {
            console.fail(error.localizedDescription)
            setConsoleVisible(true)
            return
        }
        runningCommand = shell
        // A quiet command that takes a while shows the console too, so that
        // it can be seen running and interrupted.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            if self?.runningCommand === shell { self?.setConsoleVisible(true) }
        }
    }

    private func remember(_ command: String) {
        addToHistory(command)
        commandLine.clear()
    }

    /// Up arrow in the command line brings it back.
    func addToHistory(_ command: String) {
        commandLine.history.add(command)
        UserDefaults.standard.set(commandLine.history.entries, forKey: Defaults.commandHistory)
    }

    /// A line run with sh in a folder of a server or container, through
    /// the connection of the panel, its output in the output pane.
    private func runRemotely(_ command: String, in location: RemoteLocation, panel: PanelViewController) {
        let connection = RemoteSessions.shared.connection(for: location)
        let remote = RemoteCommand(command: command, folder: location.path) {
            try RemoteSessions.connect(connection)
            guard let launch = connection.scriptLaunch() else {
                throw SFTPError.failed(L("Questo server offre solo SFTP: niente comandi"))
            }
            return launch
        }
        remote.onOutput = { [weak self] text in
            DispatchQueue.main.sync {
                guard let self else { return }
                self.console.append(TerminalText.plain(text))
                self.setConsoleVisible(true)
            }
        }
        remote.onExit = { [weak self] result in
            DispatchQueue.main.async {
                self?.commandFinished(remote, result: result, panel: panel, startedIn: location.url)
            }
        }
        console.begin(command: command, directory: Self.describe(location))
        runningCommand = remote
        remote.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            if self?.runningCommand === remote { self?.setConsoleVisible(true) }
        }
    }

    private func commandFinished(
        _ shell: ConsoleCommand, result: ShellCommand.Result, panel: PanelViewController, startedIn directory: URL
    ) {
        if runningCommand === shell { runningCommand = nil }
        console.finish(exitCode: result.exitCode, interrupted: result.wasTerminated)
        if result.exitCode != 0 { setConsoleVisible(true) }
        if let location = RemoteLocation(url: directory) {
            // Both panels read again first: on a server that is a new
            // listing, which would cancel the move below.
            leftPane.refreshAll()
            rightPane.refreshAll()
            // A cd on the server moves the panel there, if it is still on it.
            if let final = result.directory?.path, final != location.path, panel.remote?.server == location.server {
                var target = location
                target.path = final
                panel.navigate(to: target.url, presentErrors: false)
            }
            return
        }
        if let final = result.directory, final.standardizedFileURL.path != directory.path {
            panel.navigate(to: final, presentErrors: false)
        }
        leftPane.refreshAll()
        rightPane.refreshAll()
    }

    /// Shift+Return: runs the command in a window of the terminal chosen in
    /// the settings (Terminal unless changed), for programs
    /// that need a real terminal (editors, ssh, anything asking questions).
    /// With an empty command it just opens a shell in the directory.
    @discardableResult
    func openInTerminal(_ command: String, directory: URL) -> Bool {
        let script = FileManager.default.temporaryDirectory
            .appendingPathComponent("Bifora-\(UUID().uuidString).command")
        do {
            try TerminalScript.make(command: command, directory: directory)
                .write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        } catch {
            Prompt.error(error)
            return false
        }
        guard TerminalLauncher.run(script: script) else {
            try? FileManager.default.removeItem(at: script)
            NSSound.beep()
            return false
        }
        return true
    }

    @objc func sortByName(_ sender: Any?) { active.setSort(.name) }
    @objc func sortByExt(_ sender: Any?) { active.setSort(.ext) }
    @objc func sortByDate(_ sender: Any?) { active.setSort(.date) }
    @objc func sortBySize(_ sender: Any?) { active.setSort(.size) }

    // MARK: - Navigation

    @objc func openItem(_ sender: Any?) { active.openCursorItem() }
    @objc func showPackageContents(_ sender: Any?) { active.openCursorItem(enterPackages: true) }
    @objc func goParent(_ sender: Any?) { active.goParent() }
    @objc func goBack(_ sender: Any?) { active.goBack() }
    @objc func goForward(_ sender: Any?) { active.goForward() }

    @objc func goHome(_ sender: Any?) { active.navigate(to: FileManager.default.homeDirectoryForCurrentUser) }
    @objc func goDesktop(_ sender: Any?) { go(.desktopDirectory) }
    @objc func goDocuments(_ sender: Any?) { go(.documentDirectory) }
    @objc func goDownloads(_ sender: Any?) { go(.downloadsDirectory) }
    @objc func goApplications(_ sender: Any?) { active.navigate(to: URL(fileURLWithPath: "/Applications")) }
    @objc func goVolumes(_ sender: Any?) { active.navigate(to: URL(fileURLWithPath: "/Volumes")) }
    @objc func goRoot(_ sender: Any?) { active.navigate(to: URL(fileURLWithPath: "/")) }

    private func go(_ directory: FileManager.SearchPathDirectory) {
        if let url = FileManager.default.urls(for: directory, in: .userDomainMask).first {
            active.navigate(to: url)
        }
    }

    @objc func goToFolder(_ sender: Any?) {
        guard let typed = Prompt.text(
            title: L("Vai alla cartella"), message: L("Percorso da aprire nel pannello attivo:"),
            defaultValue: active.currentURL.path, okTitle: L("Vai"))?
            .trimmingCharacters(in: .whitespaces), !typed.isEmpty else { return }
        let expanded = (typed as NSString).expandingTildeInPath
        let url = expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : active.currentURL.appendingPathComponent(expanded)

        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue {
            // A file: open its folder and put the cursor on it.
            active.navigate(to: url.deletingLastPathComponent(), cursorOn: url.lastPathComponent)
        } else {
            active.navigate(to: url)
        }
    }

    // MARK: - Bookmarks

    /// Ctrl+D: the bookmarks menu of the active panel.
    @objc func showBookmarks(_ sender: Any?) {
        activePane.showBookmarksMenu()
    }

    func showRecentFoldersMenu() {
        activePane.showRecentFoldersMenu()
    }

    /// Cmd+D: adds the directory of the active panel to the bookmarks.
    @objc func addBookmark(_ sender: Any?) {
        if !activePane.bookmarkCurrentDirectory() { NSSound.beep() }
    }

    // MARK: - Search

    /// Cmd+F or Alt+F7: the "Find files" window,
    /// starting from the directory of the active panel.
    @objc func findFiles(_ sender: Any?) {
        let search = SearchWindowController.shared
        search.onReveal = { [weak self] url in self?.reveal(url) }
        search.onFeed = { [weak self] items, root in self?.showResults(items, in: root) }
        search.show(directory: active.workingDirectory, includeHidden: showHidden)
    }

    /// Tools → Find with Spotlight (Option+Shift+Cmd+F): Find Files, set to
    /// search Spotlight's index on the whole Mac.
    @objc func findWithSpotlight(_ sender: Any?) {
        let search = SearchWindowController.shared
        search.onReveal = { [weak self] url in self?.reveal(url) }
        search.onFeed = { [weak self] items, root in self?.showResults(items, in: root) }
        search.show(directory: active.workingDirectory, includeHidden: showHidden, spotlight: true)
    }

    /// Go → Go to File (Cmd+P): any file of the repository the active
    /// panel is in, or of its folder outside one, found by a few letters.
    @objc func quickOpen(_ sender: Any?) {
        guard let window else { return }
        let folder = active.workingDirectory
        let root = Git.executable == nil ? folder : Git.locate(folder)?.root ?? folder
        let quick = QuickOpenController.shared
        quick.onReveal = { [weak self] url in self?.reveal(url) }
        quick.show(root: root, over: window)
    }

    /// Tools → Search in Files (Shift+Cmd+F): lines with a text or a
    /// regular expression, in the folder of the active panel.
    @objc func searchInFiles(_ sender: Any?) {
        let search = CodeSearchWindowController.shared
        search.onReveal = { [weak self] url in self?.reveal(url) }
        search.show(directory: active.workingDirectory)
    }

    /// Shows a file in the active panel: its folder, the cursor on it.
    func reveal(_ url: URL) {
        if url.lastPathComponent.hasPrefix("."), !showHidden { toggleHidden(nil) }
        guard active.navigate(to: url.deletingLastPathComponent(), cursorOn: url.lastPathComponent) else { return }
        window?.makeKeyAndOrderFront(nil)
        active.focus()
    }

    /// The files found become the list of the active panel, where they can
    /// be marked, copied, moved, deleted.
    private func showResults(_ items: [FileItem], in root: URL) {
        active.showResults(items, in: root)
        window?.makeKeyAndOrderFront(nil)
        active.focus()
    }

    // MARK: - Comparing folders

    /// Shift+F2: marks in each panel what the other one lacks and the newer
    /// of two files with the same name, ready to be copied across with F5.
    @objc func compareDirectories(_ sender: Any?) {
        let left = leftPane.current
        let right = rightPane.current
        guard !left.isShowingHistory, !right.isShowingHistory else {
            NSSound.beep()
            return
        }
        let caseSensitive = NameMatching.isCaseSensitive(left.currentURL) && NameMatching.isCaseSensitive(right.currentURL)
        let marks = PanelComparison.marks(left: left.items, right: right.items, caseSensitive: caseSensitive)
        left.mark(names: marks.left)
        right.mark(names: marks.right)
        if marks.isEmpty {
            Prompt.inform(
                title: L("Nessuna differenza"),
                message: L("I due pannelli hanno gli stessi file, con le stesse date e dimensioni."))
        }
    }

    /// Option+Cmd+S: the window that compares the folders of the two
    /// panels, subfolders included, and makes them alike.
    @objc func synchronizeDirectories(_ sender: Any?) {
        let sync = SyncWindowController.shared
        sync.onReveal = { [weak self] left, right in self?.reveal(left: left, right: right) }
        sync.onChange = { [weak self] in self?.refresh(nil) }
        sync.show(
            left: leftPane.current.workingDirectory, right: rightPane.current.workingDirectory,
            includeHidden: showHidden)
    }

    /// Shows a file in each panel: its folder, the cursor on it. Where it
    /// is missing, the nearest folder above that exists.
    private func reveal(left: URL, right: URL) {
        func show(_ url: URL, in panel: PanelViewController) {
            let fm = FileManager.default
            var folder = url.deletingLastPathComponent()
            while !fm.fileExists(atPath: folder.path), folder.path != "/" { folder = folder.deletingLastPathComponent() }
            let name = fm.fileExists(atPath: url.path) ? url.lastPathComponent : nil
            if name?.hasPrefix(".") == true, !showHidden { toggleHidden(nil) }
            panel.navigate(to: folder, cursorOn: name)
        }
        show(left, in: leftPane.current)
        show(right, in: rightPane.current)
        window?.makeKeyAndOrderFront(nil)
        active.focus()
    }

    // MARK: - Marks

    @objc func markAll(_ sender: Any?) { active.markAll() }
    @objc func unmarkAll(_ sender: Any?) { active.clearMarks() }
    @objc func invertMarks(_ sender: Any?) { active.invertMarks() }
    @objc func markGroup(_ sender: Any?) { askPattern(select: true) }
    @objc func unmarkGroup(_ sender: Any?) { askPattern(select: false) }

    private func askPattern(select: Bool) {
        guard let pattern = Prompt.text(
            title: select ? L("Seleziona gruppo") : L("Deseleziona gruppo"),
            message: L("Modello dei nomi (per esempio *.jpg; *.png):"),
            defaultValue: "*.*", okTitle: select ? L("Seleziona") : L("Deseleziona")) else { return }
        active.mark(matching: pattern, select: select)
    }

    // MARK: - View and edit

    /// F3: Quick Look, or Bifora's viewer for text when it is chosen in
    /// the settings.
    @objc func viewFile(_ sender: Any?) {
        if active.isRemote {
            remoteView()
            return
        }
        if Preferences.shared.usesBuiltInViewer, let item = active.cursorItem, !item.isParentEntry, !item.isDirectory,
           !Self.readsBetterInQuickLook(item.name) {
            if QLPreviewPanel.sharedPreviewPanelExists(), let preview = QLPreviewPanel.shared(), preview.isVisible {
                preview.orderOut(nil)
            }
            viewFileInBifora(sender)
            return
        }
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    /// Pictures, documents and media read better in Quick Look than in a
    /// viewer of text and bytes.
    static func readsBetterInQuickLook(_ name: String) -> Bool {
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else { return false }
        var types: [UTType] = [.image, .pdf, .audiovisualContent, .presentation, .spreadsheet, .rtf, .rtfd, .font, .epub]
        types += ["org.openxmlformats.wordprocessingml.document", "com.microsoft.word.doc", "com.apple.iwork.pages.sffpages"]
            .compactMap { UTType($0) }
        return types.contains { type.conforms(to: $0) }
    }

    /// File → View in Bifora: the viewer, whatever the file.
    @objc func viewFileInBifora(_ sender: Any?) {
        if active.isRemote {
            remoteView(inBifora: true)
            return
        }
        let panel = active
        guard !panel.isShowingHistory, let item = panel.cursorItem, !item.isParentEntry, !item.isDirectory else {
            NSSound.beep()
            return
        }
        withLocalFile(item, in: panel) { url in
            ViewerWindowController.show(url, displayPath: item.url.path)
        }
    }

    /// File → Compare Files (Shift+F3): the two files marked in the active
    /// panel; or the file under the cursor and, in the other panel, the
    /// file of the same name, or else the one under its cursor.
    @objc func compareFiles(_ sender: Any?) {
        if compareWithRef() { return }
        guard let (first, second) = filesToCompare() else {
            Prompt.inform(
                title: L("Quali file confronto?"),
                message: L("Segna due file nel pannello attivo, oppure metti il cursore su un file in ciascun pannello."))
            return
        }
        withLocalFile(first.item, in: first.panel) { [weak self] a in
            self?.withLocalFile(second.item, in: second.panel) { b in
                CompareWindowController.show(left: a, right: b, leftPath: first.item.url.path, rightPath: second.item.url.path)
            }
        }
    }

    private func filesToCompare() -> ((item: FileItem, panel: PanelViewController), (item: FileItem, panel: PanelViewController))? {
        let panel = active
        guard !panel.isShowingHistory else { return nil }
        let marked = panel.markedItems.filter { !$0.isDirectory }
        if marked.count == 2 { return ((marked[0], panel), (marked[1], panel)) }
        guard let item = panel.cursorItem, !item.isParentEntry, !item.isDirectory else { return nil }
        let opposite = other
        guard !opposite.isShowingHistory else { return nil }
        let sameName = opposite.items.first { $0.name == item.name && !$0.isDirectory && !$0.isParentEntry }
        let facing = opposite.cursorItem.flatMap { $0.isDirectory || $0.isParentEntry ? nil : $0 }
        guard let match = sameName ?? facing else { return nil }
        // What is in the left panel goes on the left.
        return activePane === leftPane ? ((item, panel), (match, opposite)) : ((match, opposite), (item, panel))
    }

    /// The file as a file on disk: itself, or, for a file in an archive, a
    /// copy taken out the first time it is needed.
    private func withLocalFile(_ item: FileItem, in panel: PanelViewController, _ body: @escaping (URL) -> Void) {
        guard let location = panel.archive else {
            body(item.url)
            return
        }
        let copy = cachedCopy(of: item, in: location)
        if FileManager.default.fileExists(atPath: copy.url.path) {
            body(copy.url)
            return
        }
        try? FileManager.default.createDirectory(at: copy.root, withIntermediateDirectories: true)
        runExtraction(of: location.archive, title: L("Estrazione in corso"), marks: nil, make: {
            ArchiveJob.extract(location.archive, paths: [copy.member], to: copy.root, passphrase: $0)
        }, discard: {
            try? FileManager.default.removeItem(at: copy.url)
        }) { error, _ in
            if let error {
                if error as? ArchiveError != .cancelled { Prompt.error(error) }
            } else {
                body(copy.url)
            }
        }
    }

    /// F4: the marked files, or the one under the cursor, in the editor
    /// chosen in the settings (the editor of plain text of the system
    /// unless one is chosen).
    @objc func editFile(_ sender: Any?) {
        let panel = active
        if panel.remote != nil {
            remoteEdit()
            return
        }
        let marked = panel.markedItems.filter { !$0.isDirectory }
        let files = !marked.isEmpty ? marked.map(\.url)
            : panel.cursorItem.flatMap { $0.isParentEntry || $0.isDirectory ? nil : [$0.url] } ?? []
        guard panel.archive == nil, !panel.isShowingHistory, !files.isEmpty else {
            NSSound.beep()
            return
        }
        EditorLauncher.open(files)
    }

    /// Option+F4: a folder as a project in the chosen editor: the one under
    /// the cursor, else the repository the panel is in, else the folder shown.
    @objc func openFolderInEditor(_ sender: Any?) {
        let panel = active
        var folder = panel.workingDirectory
        if panel.archive == nil, !panel.isShowingResults, let item = panel.cursorItem, item.isDirectory, !item.isParentEntry {
            folder = item.url
        } else if let root = Git.executable == nil ? nil : Git.locate(folder)?.root {
            folder = root
        }
        guard EditorLauncher.openFolder(folder) else {
            Prompt.inform(
                title: L("Nessun editor scelto"),
                message: L("Scegli l'editor in Impostazioni → Per sviluppatori: l'editor di testo del sistema non apre le cartelle."))
            return
        }
    }

    @objc func revealInFinder(_ sender: Any?) {
        if let location = active.archive {
            NSWorkspace.shared.activateFileViewerSelecting([location.archive])
            return
        }
        let urls = active.targets()
        NSWorkspace.shared.activateFileViewerSelecting(urls.isEmpty ? [active.currentURL] : urls)
    }

    @objc func copyPath(_ sender: Any?) {
        let urls = active.targets()
        let paths = (urls.isEmpty ? [active.currentURL] : urls).map(\.path)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    /// File → Copy as Context: the marked files, or the one under the
    /// cursor, folders with the files inside, as one text to paste into a
    /// chat with a language model. The status line says what went in.
    @objc func copyAsContext(_ sender: Any?) {
        let panel = active
        let urls = panel.targets()
        guard panel.archive == nil, !panel.isShowingHistory, !urls.isEmpty else {
            NSSound.beep()
            return
        }
        let gitRoot = Git.executable == nil ? nil : Git.locate(panel.workingDirectory)?.root
        let base = gitRoot ?? panel.currentURL
        let format = Preferences.shared.contextFormat
        panel.showNotice(L("Preparazione del contesto…"))
        let protects = Preferences.shared.protectsSecrets
        DispatchQueue.global(qos: .userInitiated).async {
            var files = ContextExport.collect(urls, base: base, gitRoot: gitRoot)
            if protects {
                // Secrets are not handed to a language model without a word.
                let found = files.compactMap { file in Secrets.check(file.url).map { SecretFile(url: file.url, reason: $0) } }
                if !found.isEmpty {
                    let choice = DispatchQueue.main.sync {
                        MainActor.assumeIsolated {
                            SecretsWarning.ask(found, before: L("copiarli come contesto"), offersExclude: true)
                        }
                    }
                    switch choice {
                    case .cancel:
                        DispatchQueue.main.async { panel.showNotice(L("Copia come contesto annullata.")) }
                        return
                    case .exclude:
                        let left = Set(found.map(\.url))
                        files.removeAll { left.contains($0.url) }
                    case .proceed:
                        break
                    }
                }
            }
            let result = ContextExport.make(files, format: format)
            DispatchQueue.main.async {
                let formatter = Preferences.shared.formatter
                func number(_ value: Int) -> String { formatter.decimalNumber(Double(value), maxDecimals: 0) }
                let skipped = result.skipped.map { file -> String in
                    let reason: String
                    switch file.reason {
                    case .binary: reason = L("binario")
                    case .tooLarge: reason = L("più di %@", Format.bytes(Int64(ContextExport.fileLimit)))
                    case .overLimit: reason = L("oltre il limite di %@", Format.bytes(Int64(ContextExport.totalLimit)))
                    case .unreadable: reason = L("illeggibile")
                    }
                    return "\(file.path) — \(reason)"
                }
                guard !result.files.isEmpty else {
                    NSSound.beep()
                    panel.showNotice(L("Nessun file di testo da copiare."), details: skipped.joined(separator: "\n"))
                    return
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result.text, forType: .string)
                var text = L("File copiati come contesto: %@, circa %@ token", number(result.files.count), number(result.estimatedTokens))
                if !skipped.isEmpty { text += "  ·  " + L("Esclusi: %@", number(skipped.count)) }
                panel.showNotice(text, details: skipped.isEmpty ? nil : skipped.joined(separator: "\n"))
            }
        }
    }

    // MARK: - Quick Look

    private var previewURL: URL? {
        guard let item = active.cursorItem, !item.isParentEntry else { return nil }
        guard let location = active.archive else { return item.url }
        // A file in an archive is previewed from a copy taken out on the
        // side; until that is ready there is nothing to show.
        guard !item.isDirectory else { return nil }
        let copy = cachedCopy(of: item, in: location)
        if FileManager.default.fileExists(atPath: copy.url.path) { return copy.url }
        guard previewExtractions.insert(copy.url.path).inserted else { return nil }
        let archive = location.archive
        let known = ArchivePasswords.shared[archive]
        let job = ArchiveJob.extract(archive, paths: [copy.member], to: copy.root, passphrase: known)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            try? FileManager.default.createDirectory(at: copy.root, withIntermediateDirectories: true)
            var protected = false
            do { try job.run() } catch {
                try? FileManager.default.removeItem(at: copy.url)
                protected = error as? ArchiveError == .needsPassphrase
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.previewExtractions.remove(copy.url.path)
                // A protected archive: its password is asked once; when it
                // is refused, the preview stays empty until asked again.
                if protected, !ArchivePasswords.shared.declined(archive) {
                    if let typed = Prompt.password(
                        title: L("Archivio protetto"),
                        message: known == nil ? L("«%@» è protetto da una password. Scrivila per estrarre i file.", archive.lastPathComponent)
                            : L("La password di «%@» non è quella giusta. Riprova.", archive.lastPathComponent)) {
                        ArchivePasswords.shared[archive] = typed
                    } else {
                        ArchivePasswords.shared.decline(archive)
                    }
                }
                self.reloadPreview()
            }
        }
        return nil
    }

    private func reloadPreview() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
              panel.isVisible else { return }
        panel.reloadData()
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewURL == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        previewURL as NSURL?
    }

    /// Lets the cursor keys keep moving through the file list while the
    /// preview is open.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        let navigation: Set<UInt16> = [Key.up, Key.down, Key.home, Key.end, Key.pageUp, Key.pageDown]
        guard navigation.contains(event.keyCode) else { return false }
        active.table.keyDown(with: event)
        return true
    }

    // MARK: - File operations

    @objc func copyFiles(_ sender: Any?) { askAndTransfer(move: false) }
    @objc func moveFiles(_ sender: Any?) { askAndTransfer(move: true) }

    private func askAndTransfer(move: Bool) {
        if active.isRemote || other.isRemote {
            remoteTransfer(move: move)
            return
        }
        let panel = active
        let sources = panel.targets()
        guard !sources.isEmpty else {
            NSSound.beep()
            return
        }
        if panel.isShowingHistory {
            NSSound.beep()
            return
        }
        // Moving out of an archive takes the files out of it as well.
        if move, let location = panel.archive {
            do { try checkEditable(location.archive) } catch {
                Prompt.error(error)
                return
            }
        }
        // Copying out of an archive is extracting.
        let verb = move ? L("Sposta") : panel.archive == nil ? L("Copia") : L("Estrai")
        guard let (typed, background) = Prompt.textOrBackground(
            title: move ? L("Sposta/Rinomina") : verb,
            message: L("%1$@ %2$@ in:", verb, describe(sources)),
            defaultValue: transferDestination, okTitle: verb) else { return }
        do {
            let pairs = try TransferPlan.resolve(sources: sources, typed: typed, relativeTo: panel.workingDirectory)
            if let location = panel.archive {
                try checkWritable(pairs.map(\.destination))
                extract(pairs, from: location, panel: panel, background: background, removing: move)
            } else if let archive = try archiveReceiving(pairs) {
                transfer(pairs, into: archive, move: move, background: background, marks: panel)
            } else {
                try checkWritable(pairs.map(\.destination))
                run(move ? .move(pairs) : .copy(pairs), title: move ? L("Spostamento in corso") : L("Copia in corso"),
                    destination: pairs.first?.destination.deletingLastPathComponent(),
                    background: background, marks: panel)
            }
        } catch {
            Prompt.error(error)
        }
    }

    /// Where copy and move propose to put the files: the folder the other
    /// panel shows, inside an archive too when that archive can be changed.
    private var transferDestination: String {
        guard let location = other.archive, (try? checkEditable(location.archive)) != nil else { return defaultDestination }
        return other.currentURL.path + "/"
    }

    /// The directory of the other panel, as proposed by copy, move, extract.
    private var defaultDestination: String {
        var destination = other.workingDirectory.path
        if !destination.hasSuffix("/") { destination += "/" }
        return destination
    }

    /// True, after saying why, when `panel` shows an archive: its contents
    /// cannot be renamed or get new folders. (Files can be copied into an
    /// archive, moved out of it and deleted: see `ArchiveEdit`.)
    private func refusesChange(in panel: PanelViewController) -> Bool {
        // The rows of a history are commits, not files.
        if panel.isShowingHistory {
            NSSound.beep()
            return true
        }
        guard panel.archive != nil else { return false }
        Prompt.error(ArchiveError.readOnly)
        return true
    }

    /// Throws when one of the files would be written inside an archive.
    private func checkWritable(_ destinations: [URL]) throws {
        if destinations.contains(where: { Archive.locate($0.deletingLastPathComponent()) != nil }) {
            throw ArchiveError.readOnly
        }
    }

    /// Throws unless Bifora can change what `archive` holds: a format it
    /// can write, and not the copy of an archive found in another archive
    /// (changing that copy would change nothing).
    private func checkEditable(_ archive: URL) throws {
        let cache = archiveCache.resolvingSymlinksInPath().path + "/"
        guard ArchiveEdit.canEdit(archive), !archive.resolvingSymlinksInPath().path.hasPrefix(cache) else {
            throw ArchiveError.readOnly
        }
    }

    /// The archive the files of `pairs` would go into; nil when they go
    /// to folders on disk. Throws when they would go into an archive that
    /// cannot be changed, or into several places of which one is an archive.
    private func archiveReceiving(_ pairs: [TransferPair]) throws -> URL? {
        let archives = pairs.map { Archive.locate($0.destination.deletingLastPathComponent())?.archive }
        guard let first = archives.first, let archive = first else {
            if archives.contains(where: { $0 != nil }) { throw ArchiveError.readOnly }
            return nil
        }
        guard archives.allSatisfy({ $0 == archive }) else { throw ArchiveError.readOnly }
        try checkEditable(archive)
        return archive
    }

    /// Copies (or moves) files from disk into an archive, asking first
    /// before members with the same names are replaced.
    private func transfer(
        _ pairs: [TransferPair], into archive: URL, move: Bool, background: Bool, marks: PanelViewController?
    ) {
        do {
            let listing = try Archive.list(archive)
            let present = Set(listing.entries.map(\.path))
            let additions = pairs.map { pair -> ArchiveEdit.Addition in
                var member = Archive.locate(pair.destination)?.innerPath ?? pair.destination.lastPathComponent
                // A folder of the archive typed without the final "/".
                if pairs.count == 1, !member.isEmpty, listing.containsDirectory(member) {
                    member += "/" + pair.source.lastPathComponent
                }
                return ArchiveEdit.Addition(source: pair.source, member: member)
            }
            let replaced = additions.map(\.member).filter(present.contains)
            if !replaced.isEmpty {
                let names = replaced.map { ($0 as NSString).lastPathComponent }
                guard Prompt.confirm(
                    title: replaced.count == 1 ? L("«%@» è già nell'archivio", names[0])
                        : L("%d elementi sono già nell'archivio", replaced.count),
                    message: names.prefix(10).joined(separator: "\n")
                        + "\n\n" + L("Quelli nuovi prendono il posto di quelli nell'archivio."),
                    okTitle: L("Sostituisci"), scriptable: true) else { return }
            }
            let sources = pairs.map(\.source)
            if Preferences.shared.protectsSecrets,
               SecretsWarning.ask(SecretsWarning.find(sources), before: L("metterli in un archivio"), offersExclude: false) == .cancel {
                return
            }
            editArchive(
                archive, title: move ? L("Spostamento in corso") : L("Copia in corso"), adding: additions,
                background: background, marks: marks
            ) { [weak self] succeeded, inBackground in
                guard succeeded, move, let self else { return }
                // Only now that they are in the archive.
                self.run(.remove(sources, toTrash: false), title: L("Spostamento in corso"),
                         background: inBackground, marks: nil)
            }
        } catch {
            Prompt.error(error)
        }
    }

    /// Runs an `ArchiveEdit`, asking for the password of a protected
    /// archive when it is not known yet.
    private func editArchive(
        _ archive: URL, title: String, removing: [String] = [], adding: [ArchiveEdit.Addition] = [],
        background: Bool, marks: PanelViewController?,
        completion: @escaping (_ succeeded: Bool, _ inBackground: Bool) -> Void = { _, _ in }
    ) {
        runExtraction(of: archive, title: title, background: background, marks: marks, make: {
            ArchiveEdit(archive, removing: removing, adding: adding, passphrase: $0)
        }, discard: {}) { error, inBackground in
            if let error, error as? ArchiveError != .cancelled { Prompt.error(error) }
            completion(error == nil, inBackground)
        }
    }

    @objc func renameFile(_ sender: Any?) {
        guard let item = active.cursorItem else {
            NSSound.beep()
            return
        }
        rename(item, in: active, to: nil)
    }

    /// Renames an item of a panel to the name typed in place, or, with
    /// none, to one asked for.
    func rename(_ item: FileItem, in panel: PanelViewController, to typed: String?) {
        if panel.isRemote {
            remoteRename(item, in: panel, to: typed)
            return
        }
        guard !panel.isShowingHistory, !item.isParentEntry else {
            NSSound.beep()
            return
        }
        if refusesChange(in: panel) { return }
        // In a result list the name shown includes the folder: the name
        // of the file itself is the last part of its path.
        let oldName = item.url.lastPathComponent
        guard let newName = (typed ?? Prompt.text(
            title: L("Rinomina"), message: L("Nuovo nome per «%@»:", oldName),
            defaultValue: oldName, okTitle: L("Rinomina"), selectBaseName: !item.isNavigable))?
            .trimmingCharacters(in: .whitespaces),
            !newName.isEmpty, newName != oldName else { return }
        guard !newName.contains("/") else {
            Prompt.error(CocoaError(.fileWriteInvalidFileName))
            return
        }
        let destination = item.url.deletingLastPathComponent().appendingPathComponent(newName)
        guard !TransferPlan.mergesFolders(item.url, into: destination) else {
            Prompt.inform(title: L("«%@» esiste già", newName), message: L("Scegli un altro nome."))
            return
        }
        run(.move([TransferPair(source: item.url, destination: destination)]), title: L("Rinomina in corso"), marks: panel) { _, _ in
            guard FileManager.default.fileExists(atPath: destination.path) else { return }
            panel.refresh(cursorOn: panel.noteRenamed(from: item.url, to: destination))
        }
    }

    @objc func newFolder(_ sender: Any?) {
        if active.isRemote {
            remoteNewFolder()
            return
        }
        if refusesChange(in: active) { return }
        guard let typed = Prompt.text(
            title: L("Nuova cartella"), message: L("Nome della cartella da creare in %@:", active.currentURL.lastPathComponent),
            defaultValue: "", okTitle: L("Crea"))?
            .trimmingCharacters(in: .whitespaces), !typed.isEmpty else { return }
        let expanded = (typed as NSString).expandingTildeInPath
        let absolute = expanded.hasPrefix("/")
        let url = absolute ? URL(fileURLWithPath: expanded) : active.currentURL.appendingPathComponent(expanded)
        do {
            try checkWritable([url])
            guard !FileManager.default.fileExists(atPath: url.path) else {
                Prompt.inform(title: L("«%@» esiste già", typed), message: L("Scegli un altro nome."))
                return
            }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let firstComponent = expanded.split(separator: "/").first.map(String.init)
            active.refresh(cursorOn: absolute ? nil : firstComponent)
            other.refresh()
        } catch {
            Prompt.error(error)
        }
    }

    @objc func trashFiles(_ sender: Any?) { askAndRemove(toTrash: true) }
    @objc func deleteFiles(_ sender: Any?) { askAndRemove(toTrash: false) }

    private func askAndRemove(toTrash: Bool) {
        if active.isRemote {
            remoteDelete()
            return
        }
        let urls = active.targets()
        guard !urls.isEmpty else {
            NSSound.beep()
            return
        }
        if let location = active.archive {
            removeFromArchive(urls, location: location)
            return
        }
        if refusesChange(in: active) { return }
        let confirmed = toTrash
            ? Prompt.confirm(
                title: L("Spostare nel Cestino %@?", describe(urls)),
                message: listing(urls), okTitle: L("Sposta nel Cestino"))
            : Prompt.confirm(
                title: L("Eliminare definitivamente %@?", describe(urls)),
                message: listing(urls) + "\n\n" + L("L'operazione non può essere annullata."),
                okTitle: L("Elimina"), destructive: true)
        guard confirmed else { return }
        run(.remove(urls, toTrash: toTrash), title: toTrash ? L("Spostamento nel Cestino") : L("Eliminazione in corso"),
            marks: active)
    }

    /// Deletes members of an archive: there is no Trash inside an archive,
    /// so they are gone for good, and the dialog says so.
    private func removeFromArchive(_ urls: [URL], location: ArchiveLocation) {
        do { try checkEditable(location.archive) } catch {
            Prompt.error(error)
            return
        }
        guard Prompt.confirm(
            title: L("Eliminare definitivamente %@ dall'archivio?", describe(urls)),
            message: listing(urls) + "\n\n" + L("Negli archivi non c'è il Cestino: l'operazione non può essere annullata."),
            okTitle: L("Elimina"), destructive: true, scriptable: true) else { return }
        editArchive(location.archive, title: L("Eliminazione in corso"),
                    removing: urls.map { member(of: $0, in: location.archive) }, background: false, marks: active)
    }

    /// Cmd+C: puts the targeted files on the clipboard, as the Finder does.
    @objc func copy(_ sender: Any?) {
        let urls = active.targets()
        guard !urls.isEmpty, active.archive == nil else {
            NSSound.beep()
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls as [NSURL])
    }

    /// Cmd+V: copies the files on the clipboard into the active panel.
    @objc func paste(_ sender: Any?) {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
              !urls.isEmpty else {
            NSSound.beep()
            return
        }
        if active.isShowingHistory {
            NSSound.beep()
            return
        }
        do {
            let pairs = try TransferPlan.resolve(
                sources: urls, typed: active.currentURL.path + "/", relativeTo: active.currentURL)
            if let archive = try archiveReceiving(pairs) {
                transfer(pairs, into: archive, move: false, background: false, marks: active)
                return
            }
            run(.copy(pairs), title: L("Copia in corso"), destination: active.currentURL, marks: active)
        } catch {
            Prompt.error(error)
        }
    }

    // MARK: - Drag and drop

    func pane(_ pane: PaneController, receivedDrop urls: [URL], into directory: URL, move: Bool) {
        // Files already in that directory have nowhere to go.
        let sources = urls.filter {
            $0.deletingLastPathComponent().standardizedFileURL.path != directory.standardizedFileURL.path
        }
        guard !sources.isEmpty else { return }
        do {
            let pairs = try TransferPlan.resolve(sources: sources, typed: directory.path + "/", relativeTo: directory)
            if let archive = try archiveReceiving(pairs) {
                transfer(pairs, into: archive, move: move, background: false, marks: active)
                return
            }
            try checkWritable(pairs.map(\.destination))
            run(move ? .move(pairs) : .copy(pairs), title: move ? L("Spostamento in corso") : L("Copia in corso"),
                destination: directory, marks: active)
        } catch {
            Prompt.error(error)
        }
    }

    // MARK: - Archives

    /// Alt+F5: packs the targeted files into a new archive, proposed in the
    /// other panel. The extension typed chooses the format.
    @objc func packFiles(_ sender: Any?) {
        pack(withPassword: false)
    }

    /// File → Archive → Pack with Password: a zip whose files are encrypted
    /// with AES-256.
    @objc func packFilesWithPassword(_ sender: Any?) {
        pack(withPassword: true)
    }

    /// The name an archive of one item starts from: a file without its
    /// extension, a folder whole ("Nuwa.Lindale.App" has no extension).
    static func archiveBaseName(of url: URL) -> String {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return url.lastPathComponent
        }
        return url.deletingPathExtension().lastPathComponent
    }

    private func pack(withPassword: Bool) {
        let panel = active
        let sources = panel.targets()
        guard !sources.isEmpty else {
            NSSound.beep()
            return
        }
        if refusesChange(in: panel) { return }
        if Preferences.shared.protectsSecrets,
           SecretsWarning.ask(SecretsWarning.find(sources), before: L("metterli in un archivio"), offersExclude: false) == .cancel {
            return
        }
        let folderName = panel.currentURL.path == "/" ? L("Archivio") : panel.currentURL.lastPathComponent
        let defaultName = (sources.count == 1 ? Self.archiveBaseName(of: sources[0]) : folderName) + ".zip"
        guard let (answer, background) = Prompt.textOrBackground(
            title: withPassword ? L("Comprimi con password") : L("Comprimi"),
            message: withPassword ? L("Comprimi %@ in un archivio .zip protetto da password:", describe(sources))
                : L("Comprimi %@ nell'archivio (.zip, .tar.gz, .7z…):", describe(sources)),
            defaultValue: defaultDestination + defaultName, okTitle: L("Comprimi")) else { return }
        let typed = answer.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }

        let expanded = (typed as NSString).expandingTildeInPath
        var target = (expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : panel.currentURL.appendingPathComponent(expanded)).standardizedFileURL
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory)
        if typed.hasSuffix("/") || (exists && isDirectory.boolValue) {
            target.appendPathComponent(defaultName)
        }
        do {
            guard Archive.canCreate(named: target.lastPathComponent) else {
                throw ArchiveError.unsupportedFormat(target.lastPathComponent)
            }
            var passphrase: String?
            if withPassword {
                guard Archive.canEncrypt(named: target.lastPathComponent) else {
                    throw ArchiveError.cannotEncrypt(target.lastPathComponent)
                }
                guard let typed = Prompt.password(
                    title: L("Password dell'archivio"),
                    message: L("I file di «%@» sono cifrati con AES-256: senza questa password non si possono aprire, e Bifora non la conserva.", target.lastPathComponent),
                    confirming: true) else { return }
                passphrase = typed
            }
            try checkWritable([target])
            if FileManager.default.fileExists(atPath: target.path) {
                guard Prompt.confirm(
                    title: L("«%@» esiste già", target.lastPathComponent),
                    message: L("Il nuovo archivio prende il posto di quello esistente."),
                    okTitle: L("Sostituisci")) else { return }
            }
            let folder = target.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Written under a temporary name (with the same extension, which
            // decides the format) and put in place only when complete.
            let partial = folder.appendingPathComponent(
                ".\(UUID().uuidString.prefix(8))-\(target.lastPathComponent)")
            // Paths from the directory shown: plain names in a directory,
            // names with their folders in a result list.
            let base = panel.currentURL.path == "/" ? "/" : panel.currentURL.path + "/"
            let names = sources.map { source -> String in
                let path = source.standardizedFileURL.path
                return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : source.lastPathComponent
            }
            let job = try ArchiveJob.create(partial, from: panel.currentURL, names: names, passphrase: passphrase)
            run(job, title: L("Compressione in corso"), destination: target, background: background, marks: panel) { [weak self] error, _ in
                guard let self else { return }
                do {
                    if let error { throw error }
                    if FileManager.default.fileExists(atPath: target.path) {
                        try FileManager.default.removeItem(at: target)
                    }
                    try FileManager.default.moveItem(at: partial, to: target)
                } catch {
                    try? FileManager.default.removeItem(at: partial)
                    if error as? ArchiveError != .cancelled { Prompt.error(error) }
                }
                self.leftPane.refreshAll()
                self.rightPane.refreshAll()
                for shown in [self.leftPane.current, self.rightPane.current]
                where shown !== panel && shown.currentURL.path == folder.path {
                    shown.refresh(cursorOn: target.lastPathComponent)
                }
            }
        } catch {
            Prompt.error(error)
        }
    }

    /// Alt+F9: unpacks the targeted archives into a directory, proposed in
    /// the other panel. Inside an archive it extracts the targeted files.
    @objc func unpackFiles(_ sender: Any?) {
        let panel = active
        if panel.archive != nil {
            askAndTransfer(move: false)
            return
        }
        let archives = panel.targets()
        guard !archives.isEmpty, !archives.contains(where: \.hasDirectoryPath),
              archives.allSatisfy({ Archive.locate($0)?.innerPath == "" }) else {
            NSSound.beep()
            return
        }
        guard let (answer, background) = Prompt.textOrBackground(
            title: L("Estrai"), message: L("%1$@ %2$@ in:", L("Estrai"), describe(archives)),
            defaultValue: defaultDestination, okTitle: L("Estrai")) else { return }
        let typed = answer.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }
        let expanded = (typed as NSString).expandingTildeInPath
        let directory = (expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : panel.currentURL.appendingPathComponent(expanded)).standardizedFileURL
        do {
            try checkWritable([directory.appendingPathComponent("x")])
            unpack(archives[...], into: directory, marks: panel, background: background)
        } catch {
            Prompt.error(error)
        }
    }

    /// Unpacks the archives one after the other, stopping at the first
    /// failure or cancellation. Once one has gone to the background the
    /// next ones start there.
    private func unpack(
        _ archives: ArraySlice<URL>, into directory: URL, marks: PanelViewController?, background: Bool
    ) {
        guard let archive = archives.first else { return }
        // The marks are cleared by the first, or the user's new ones would go.
        extract(nil, from: archive, into: directory, background: background, marks: marks) { [weak self] succeeded, inBackground, _ in
            if succeeded {
                self?.unpack(archives.dropFirst(), into: directory, marks: nil, background: inBackground)
            }
        }
    }

    /// Extracts the files of an archive panel to the destinations of `pairs`.
    /// With `removing` (a move) those that reached their place are then
    /// deleted from the archive; those skipped stay in it.
    private func extract(
        _ pairs: [TransferPair], from location: ArchiveLocation, panel: PanelViewController, background: Bool,
        removing: Bool = false
    ) {
        let members = pairs.map { (member(of: $0.source, in: location.archive), $0.destination) }
        guard let first = pairs.first else { return }
        extract(
            members, from: location.archive, into: first.destination.deletingLastPathComponent(),
            background: background, marks: panel) { [weak self] succeeded, inBackground, moved in
            guard removing, !moved.isEmpty, let self else { return }
            self.editArchive(location.archive, title: L("Spostamento in corso"), removing: moved,
                             background: inBackground, marks: nil)
        }
    }

    /// The path inside the archive of an item of an archive panel.
    private func member(of url: URL, in archive: URL) -> String {
        String(url.standardizedFileURL.path.dropFirst(archive.path.count + 1))
    }

    /// Takes files out of an archive in two steps: tar extracts them into a
    /// staging directory next to the destination, then they are moved into
    /// place as any other files, with the usual questions when something
    /// is already there. `members` nil means the whole archive, into `directory`.
    private func extract(
        _ members: [(member: String, destination: URL)]?, from archive: URL, into directory: URL,
        background: Bool, marks: PanelViewController?,
        completion: @escaping (_ succeeded: Bool, _ inBackground: Bool, _ moved: [String]) -> Void
    ) {
        guard background || !operationRunning else {
            NSSound.beep()
            return
        }
        let fm = FileManager.default
        var existing = directory
        while existing.path != "/", !fm.fileExists(atPath: existing.path) {
            existing = existing.deletingLastPathComponent()
        }
        // On the same volume as the destination, so that the final move is a rename.
        let staging = (try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: existing, create: true))
            ?? fm.temporaryDirectory.appendingPathComponent("Bifora-\(UUID().uuidString)")
        try? fm.createDirectory(at: staging, withIntermediateDirectories: true)

        runExtraction(of: archive, title: L("Estrazione in corso"), destination: directory, background: background, marks: marks, make: {
            ArchiveJob.extract(archive, paths: members?.map(\.member), to: staging, passphrase: $0)
        }, discard: {
            // The staging directory is ours alone: emptied whole.
            try? fm.removeItem(at: staging)
            try? fm.createDirectory(at: staging, withIntermediateDirectories: true)
        }) { [weak self] error, inBackground in
            guard let self else { return }
            if let error {
                try? fm.removeItem(at: staging)
                if error as? ArchiveError != .cancelled { Prompt.error(error) }
                completion(false, inBackground, [])
                return
            }
            let pairs: [TransferPair]
            if let members {
                pairs = members.map {
                    TransferPair(source: staging.appendingPathComponent($0.member), destination: $0.destination)
                }
            } else {
                let extracted = (try? fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)) ?? []
                pairs = extracted.map {
                    TransferPair(source: $0, destination: directory.appendingPathComponent($0.lastPathComponent))
                }
            }
            guard !pairs.isEmpty else {
                try? fm.removeItem(at: staging)
                completion(true, inBackground, [])
                return
            }
            // The second step goes on where the first one ended.
            self.run(
                .move(pairs), title: L("Estrazione in corso"), destination: directory, background: inBackground, marks: nil
            ) { summary, inBackground in
                // A member is in its place when nothing of it is left behind:
                // one skipped, or that failed, is still in the staging folder.
                let moved = members?.map(\.member).filter {
                    !fm.fileExists(atPath: staging.appendingPathComponent($0).path)
                } ?? []
                try? fm.removeItem(at: staging)
                completion(!summary.cancelled, inBackground, moved)
            }
        }
    }

    /// Where the copy of an archived file kept for opening and previewing
    /// goes. Each archive (and each version of it) has its own directory.
    private func cachedCopy(of item: FileItem, in location: ArchiveLocation) -> (url: URL, root: URL, member: String) {
        let modified = (try? FileManager.default.attributesOfItem(atPath: location.archive.path))?[.modificationDate] as? Date
        let version = "\(location.archive.path)|\(modified?.timeIntervalSince1970 ?? 0)"
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in version.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        let root = archiveCache.appendingPathComponent(String(hash, radix: 36))
        let member = self.member(of: item.url, in: location.archive)
        return (root.appendingPathComponent(member), root, member)
    }

    /// Return on a file inside an archive: a copy is taken out and opened.
    /// An archive in the archive is entered instead.
    func pane(_ pane: PaneController, openArchived item: FileItem, in panel: PanelViewController) {
        guard let location = panel.archive, !item.isDirectory else { return }
        let copy = cachedCopy(of: item, in: location)
        func open() {
            if Archive.isArchiveName(item.name) {
                panel.navigate(to: copy.url)
            } else {
                NSWorkspace.shared.open(copy.url)
            }
        }
        if FileManager.default.fileExists(atPath: copy.url.path) {
            open()
            return
        }
        try? FileManager.default.createDirectory(at: copy.root, withIntermediateDirectories: true)
        runExtraction(of: location.archive, title: L("Estrazione in corso"), marks: nil, make: {
            ArchiveJob.extract(location.archive, paths: [copy.member], to: copy.root, passphrase: $0)
        }, discard: {
            try? FileManager.default.removeItem(at: copy.url)
        }) { error, _ in
            if let error {
                if error as? ArchiveError != .cancelled { Prompt.error(error) }
            } else {
                open()
            }
        }
    }

    #if DEBUG
    func debugLocations() -> String { activePane.debugLocations() }
    func debugBookmarks() -> String { activePane.debugBookmarks() }
    func debugLongPress(onItemNamed name: String) -> Bool { active.debugLongPress(onItemNamed: name) }
    var debugRenameField: String? { active.debugRenameField }
    func debugChooseBookmark(titled title: String) -> Bool { activePane.debugChooseBookmark(titled: title) }
    func debugChooseLocation(titled title: String) -> Bool { activePane.debugChooseLocation(titled: title) }
    func debugGit() -> String { active.debugGit() }
    func debugRows() -> String { active.debugRows() }
    func debugCloudRows() -> String { active.debugCloudRows() }
    var debugFooter: String { active.debugFooter }
    func debugEnterArchiveCopy(_ copy: URL, from origin: URL, name: String) {
        active.enterArchiveCopy(copy, from: origin, name: name)
    }
    func debugSetCursor(onRowNamed name: String) -> Bool {
        guard let row = active.items.firstIndex(where: { $0.name == name || $0.name.hasPrefix(name + " ") }) else { return false }
        active.setCursor(row)
        return true
    }
    func debugCommitDialog(to path: String) {
        if let root = active.gitRoot, let status = active.gitStatus {
            CommitDialog.debugSnapshot(status: status, last: status.canAmend ? try? Git.lastCommit(in: root) : nil, to: path)
        }
    }
    func debugMark(_ names: [String]) {
        active.clearMarks()
        for name in names {
            if let row = active.items.firstIndex(where: { $0.name == name }) { active.toggleMark(at: row, advance: 0) }
        }
    }

    /// For the scripted checks: drops files on the active panel, on the row
    /// with the given name or on the list itself.
    func debugDrop(_ urls: [URL], onItemNamed name: String?, move: Bool) -> Bool {
        let row = name.flatMap { wanted in active.items.firstIndex { $0.name == wanted } }
        if name != nil, row == nil { return false }
        return active.performDrop(of: urls, onRow: row, move: move)
    }
    #endif

    /// Removes what was taken out of archives for opening and previewing.
    func cleanUp() {
        try? FileManager.default.removeItem(at: archiveCache)
    }

    private func describe(_ urls: [URL]) -> String {
        urls.count == 1 ? "«\(urls[0].lastPathComponent)»" : L("%d elementi", urls.count)
    }

    private func listing(_ urls: [URL]) -> String {
        var lines = urls.prefix(8).map(\.lastPathComponent)
        if urls.count > 8 { lines.append(L("… e altri %d", urls.count - 8)) }
        return lines.joined(separator: "\n")
    }

    /// Runs `operation` off the main thread. In the window, a progress sheet
    /// appears only if it takes more than a moment, and can send it to the
    /// background; `background` starts it there. Both panels are refreshed
    /// at the end. `marks` is the panel whose marked files it acts on: the
    /// marks are cleared when it succeeds, or as soon as it goes to the
    /// background. `completion` also learns whether it ended there.
    private func run(
        _ operation: FileOperation, title: String, destination: URL? = nil, background: Bool = false,
        marks: PanelViewController?,
        completion: ((FileOperation.Summary, _ inBackground: Bool) -> Void)? = nil
    ) {
        guard background || !operationRunning else {
            NSSound.beep()
            return
        }
        let progress = beginOperation(
            title: title, destination: destination, inBackground: background, canGoToBackground: true, marks: marks
        ) {
            operation.cancel()
        }

        operation.onProgress = { update in
            DispatchQueue.main.async { progress.update(update) }
        }
        operation.onConflict = { source, destination in
            DispatchQueue.main.sync { Prompt.conflict(source: source, destination: destination) }
        }
        operation.onError = { url, error in
            DispatchQueue.main.sync { Prompt.operationError(url: url, error: error) }
        }
        operation.onTrashFailed = { url, error in
            DispatchQueue.main.sync { Prompt.trashFailed(url: url, error: error) }
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let summary = operation.run()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let inBackground = progress.isInBackground
                self.endOperation(progress)
                if !summary.cancelled, !inBackground { marks?.clearMarks() }
                // First whoever started it: a rename has to tell a result
                // list the new name before the list looks for its files.
                completion?(summary, inBackground)
                self.leftPane.refreshAll()
                self.rightPane.refreshAll()
            }
        }
    }

    /// Runs an archive job or edit as `run` does a file operation. `completion`
    /// gets the error that stopped it, if any.
    private func run(
        _ job: any ArchiveTask, title: String, destination: URL? = nil, background: Bool = false,
        marks: PanelViewController?,
        completion: @escaping (Error?, _ inBackground: Bool) -> Void
    ) {
        guard background || !operationRunning else {
            NSSound.beep()
            return
        }
        let progress = beginOperation(
            title: title, destination: destination, inBackground: background, canGoToBackground: true, marks: marks
        ) {
            job.cancel()
        }
        // Archives can hold many thousands of small files: the name shown
        // is refreshed a few times a second, not once per file.
        var lastUpdate = Date.distantPast
        job.onItem = { name in
            guard Date().timeIntervalSince(lastUpdate) > 0.1 else { return }
            lastUpdate = Date()
            DispatchQueue.main.async { progress.update(name: name) }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var failure: Error?
            do { try job.run() } catch { failure = error }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let inBackground = progress.isInBackground
                self.endOperation(progress)
                if failure == nil, !inBackground { marks?.clearMarks() }
                completion(failure, inBackground)
                self.leftPane.refreshAll()
                self.rightPane.refreshAll()
            }
        }
    }

    /// Runs an extraction; when the archive is protected and its password is
    /// not known (or not right), asks for it and tries again. The password
    /// is remembered for that archive until Bifora quits.
    /// `discard` takes away what tar left: with a wrong password it still
    /// writes every file, full of zeros.
    private func runExtraction(
        of archive: URL, title: String, destination: URL? = nil, background: Bool = false, marks: PanelViewController?,
        make: @escaping (String?) -> any ArchiveTask, discard: @escaping () -> Void,
        completion: @escaping (Error?, _ inBackground: Bool) -> Void
    ) {
        let known = ArchivePasswords.shared[archive]
        run(make(known), title: title, destination: destination, background: background, marks: marks) { [weak self] error, inBackground in
            if error != nil { discard() }
            guard let self, error as? ArchiveError == .needsPassphrase else { return completion(error, inBackground) }
            let name = archive.lastPathComponent
            guard let typed = Prompt.password(
                title: L("Archivio protetto"),
                message: known == nil ? L("«%@» è protetto da una password. Scrivila per estrarre i file.", name)
                    : L("La password di «%@» non è quella giusta. Riprova.", name)) else {
                return completion(ArchiveError.cancelled, inBackground)
            }
            ArchivePasswords.shared[archive] = typed
            self.runExtraction(of: archive, title: title, destination: destination, background: inBackground,
                               marks: marks, make: make, discard: discard, completion: completion)
        }
    }

    /// True while a file operation, or a git command with its progress
    /// sheet, holds the window. Those in the background do not count.
    var isOperationRunning: Bool { operationRunning }

    /// Writes what a git command said to the output pane, as for a command
    /// typed in the command line; the pane opens by itself if it failed.
    func showInConsole(_ report: GitReport, directory: URL) {
        console.begin(command: report.command, directory: (directory.path as NSString).abbreviatingWithTildeInPath)
        if !report.output.isEmpty { console.append(report.output + "\n") }
        console.finish(exitCode: report.succeeded ? 0 : 1, interrupted: false)
        if !report.succeeded { setConsoleVisible(true) }
    }

    #if DEBUG
    var debugConsole: String { console.transcript }
    #endif

    /// Starts following an operation: with a sheet on the window (after a
    /// moment, so that quick ones show nothing), or in the operations panel
    /// with `inBackground`. Only one at a time can hold the window; any
    /// number can run in the background. `canGoToBackground` puts the
    /// button for it on the sheet.
    func beginOperation(
        title: String, destination: URL? = nil, inBackground: Bool = false, canGoToBackground: Bool = false,
        marks: PanelViewController? = nil, onCancel: @escaping () -> Void
    ) -> OperationProgress {
        let progress = OperationProgress(
            title: title, destination: destination.map { $0.path == "/" ? "/" : $0.lastPathComponent },
            onCancel: onCancel)
        progress.marks = marks
        operations.append(progress)
        if inBackground {
            OperationsPanel.shared.add(progress)
            return progress
        }
        operationRunning = true
        let sheet = ProgressSheet(
            progress: progress,
            onBackground: canGoToBackground ? { [weak self] in self?.sendToBackground(progress) } : nil)
        progressSheet = sheet
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.progressSheet === sheet, let window = self.window else { return }
            sheet.show(on: window)
        }
        return progress
    }

    func endOperation(_ progress: OperationProgress) {
        operations.removeAll { $0 === progress }
        if let sheet = progressSheet, sheet.progress === progress {
            operationRunning = false
            progressSheet = nil
            sheet.close()
        }
        OperationsPanel.shared.remove(progress)
        if operations.isEmpty, let done = whenOperationsEnd {
            whenOperationsEnd = nil
            done()
        }
    }

    /// The button of the sheet: the operation goes on in the operations
    /// panel and the window is free again.
    private func sendToBackground(_ progress: OperationProgress) {
        guard let sheet = progressSheet, sheet.progress === progress, !progress.isCancelling else { return }
        operationRunning = false
        progressSheet = nil
        sheet.close()
        OperationsPanel.shared.add(progress)
    }

    /// True while any operation runs, in the window or in the background.
    var hasOperations: Bool { !operations.isEmpty }

    /// Stops every operation and calls `done` once all have ended, after
    /// cleaning up what they leave half done.
    func cancelAllOperations(then done: @escaping () -> Void) {
        guard hasOperations else {
            done()
            return
        }
        whenOperationsEnd = done
        operations.forEach { $0.cancel() }
    }

    #if DEBUG
    /// For the scripted checks: presses the background button of the sheet.
    @objc func debugSendToBackground(_ sender: Any?) {
        guard let sheet = progressSheet else {
            FileHandle.standardError.write(Data("Nessuna operazione nella finestra\n".utf8))
            return
        }
        sheet.backgroundClicked(nil)
    }
    #endif
}
