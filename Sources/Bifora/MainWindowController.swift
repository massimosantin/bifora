import AppKit
import BiforaCore
import Quartz
import UniformTypeIdentifiers

/// Owns the window with the two panels and implements every command.
final class MainWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation,
    PanelDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate
{
    private enum Defaults {
        static let leftPath = "leftPath"
        static let rightPath = "rightPath"
        static let leftSort = "leftSort"
        static let rightSort = "rightSort"
        static let showHidden = "showHidden"
        static let activeIsRight = "activeIsRight"
        static let splitConfigured = "splitConfigured"
    }

    private let left: PanelViewController
    private let right: PanelViewController
    private var active: PanelViewController
    private var other: PanelViewController { active === left ? right : left }
    private let splitView = NSSplitView()
    private var showHidden: Bool
    private var operationRunning = false

    init() {
        let defaults = UserDefaults.standard
        let home = FileManager.default.homeDirectoryForCurrentUser
        showHidden = defaults.bool(forKey: Defaults.showHidden)

        func makePanel(pathKey: String, sortKey: String) -> PanelViewController {
            let url = defaults.string(forKey: pathKey).map { URL(fileURLWithPath: $0) } ?? home
            return PanelViewController(
                startURL: url,
                sortOrder: Self.decodeSort(defaults.string(forKey: sortKey)),
                showHidden: defaults.bool(forKey: Defaults.showHidden))
        }
        left = makePanel(pathKey: Defaults.leftPath, sortKey: Defaults.leftSort)
        right = makePanel(pathKey: Defaults.rightPath, sortKey: Defaults.rightSort)
        active = defaults.bool(forKey: Defaults.activeIsRight) ? right : left

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = "Bifora"
        window.minSize = NSSize(width: 640, height: 320)
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self

        left.delegate = self
        right.delegate = self
        buildContent(in: window)

        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.setFrameAutosaveName("MainWindow")
        window.layoutIfNeeded()
        if !defaults.bool(forKey: Defaults.splitConfigured) {
            splitView.setPosition(splitView.bounds.width / 2, ofDividerAt: 0)
            defaults.set(true, forKey: Defaults.splitConfigured)
        }
        splitView.autosaveName = "MainSplit"

        activate(active)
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
        splitView.addArrangedSubview(left.view)
        splitView.addArrangedSubview(right.view)

        let bar = FunctionKeyBar()
        bar.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(splitView)
        content.addSubview(bar)
        NSLayoutConstraint.activate([
            splitView.topAnchor.constraint(equalTo: content.topAnchor),
            splitView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            bar.topAnchor.constraint(equalTo: splitView.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    // MARK: - State

    private static func decodeSort(_ raw: String?) -> FileSortOrder {
        guard let parts = raw?.split(separator: ":"), parts.count == 2,
              let key = SortKey(rawValue: String(parts[0])) else { return FileSortOrder() }
        return FileSortOrder(key: key, ascending: parts[1] == "asc")
    }

    private static func encodeSort(_ order: FileSortOrder) -> String {
        "\(order.key.rawValue):\(order.ascending ? "asc" : "desc")"
    }

    func saveState() {
        let defaults = UserDefaults.standard
        defaults.set(left.currentURL.path, forKey: Defaults.leftPath)
        defaults.set(right.currentURL.path, forKey: Defaults.rightPath)
        defaults.set(Self.encodeSort(left.sortOrder), forKey: Defaults.leftSort)
        defaults.set(Self.encodeSort(right.sortOrder), forKey: Defaults.rightSort)
        defaults.set(showHidden, forKey: Defaults.showHidden)
        defaults.set(active === right, forKey: Defaults.activeIsRight)
    }

    func windowWillClose(_ notification: Notification) {
        saveState()
    }

    // MARK: - PanelDelegate

    private func activate(_ panel: PanelViewController) {
        active = panel
        left.isActive = panel === left
        right.isActive = panel === right
        updateTitle()
        reloadPreview()
    }

    func panelDidBecomeActive(_ panel: PanelViewController) {
        activate(panel)
    }

    func panelCursorDidChange(_ panel: PanelViewController) {
        guard panel === active else { return }
        updateTitle()
        reloadPreview()
    }

    func panelWantsSwitch(_ panel: PanelViewController) {
        switchPanel(nil)
    }

    private func updateTitle() {
        let path = (active.currentURL.path as NSString).abbreviatingWithTildeInPath
        window?.title = "Bifora — \(path)"
    }

    // MARK: - Menu validation

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        func check(_ on: Bool) { menuItem.state = on ? .on : .off }
        switch menuItem.action {
        case #selector(toggleHidden(_:)): check(showHidden)
        case #selector(sortByName(_:)): check(active.sortOrder.key == .name)
        case #selector(sortByExt(_:)): check(active.sortOrder.key == .ext)
        case #selector(sortByDate(_:)): check(active.sortOrder.key == .date)
        case #selector(sortBySize(_:)): check(active.sortOrder.key == .size)
        case #selector(goBack(_:)): return active.canGoBack
        case #selector(goForward(_:)): return active.canGoForward
        case #selector(unmarkAll(_:)): return active.hasMarks
        default: break
        }
        return true
    }

    // MARK: - Panels

    @objc func switchPanel(_ sender: Any?) {
        other.focus()
    }

    @objc func swapPanels(_ sender: Any?) {
        let leftURL = left.currentURL
        let rightURL = right.currentURL
        left.navigate(to: rightURL)
        right.navigate(to: leftURL)
    }

    @objc func syncPanels(_ sender: Any?) {
        other.navigate(to: active.currentURL)
    }

    @objc func refresh(_ sender: Any?) {
        left.refresh()
        right.refresh()
    }

    @objc func toggleHidden(_ sender: Any?) {
        showHidden.toggle()
        left.showHidden = showHidden
        right.showHidden = showHidden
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
            title: "Vai alla cartella", message: "Percorso da aprire nel pannello attivo:",
            defaultValue: active.currentURL.path, okTitle: "Vai")?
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

    // MARK: - Marks

    @objc func markAll(_ sender: Any?) { active.markAll() }
    @objc func unmarkAll(_ sender: Any?) { active.clearMarks() }
    @objc func invertMarks(_ sender: Any?) { active.invertMarks() }
    @objc func markGroup(_ sender: Any?) { askPattern(select: true) }
    @objc func unmarkGroup(_ sender: Any?) { askPattern(select: false) }

    private func askPattern(select: Bool) {
        guard let pattern = Prompt.text(
            title: select ? "Seleziona gruppo" : "Deseleziona gruppo",
            message: "Modello dei nomi (per esempio *.jpg; *.png):",
            defaultValue: "*.*", okTitle: select ? "Seleziona" : "Deseleziona") else { return }
        active.mark(matching: pattern, select: select)
    }

    // MARK: - View and edit

    @objc func viewFile(_ sender: Any?) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    @objc func editFile(_ sender: Any?) {
        guard let item = active.cursorItem, !item.isParentEntry, !item.isDirectory else {
            NSSound.beep()
            return
        }
        let editor = NSWorkspace.shared.urlForApplication(toOpen: UTType.plainText)
            ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([item.url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc func revealInFinder(_ sender: Any?) {
        let urls = active.targets()
        NSWorkspace.shared.activateFileViewerSelecting(urls.isEmpty ? [active.currentURL] : urls)
    }

    @objc func copyPath(_ sender: Any?) {
        let urls = active.targets()
        let paths = (urls.isEmpty ? [active.currentURL] : urls).map(\.path)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    // MARK: - Quick Look

    private var previewURL: URL? {
        guard let item = active.cursorItem, !item.isParentEntry else { return nil }
        return item.url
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
        let sources = active.targets()
        guard !sources.isEmpty else {
            NSSound.beep()
            return
        }
        var destination = other.currentURL.path
        if !destination.hasSuffix("/") { destination += "/" }
        let verb = move ? "Sposta" : "Copia"
        guard let typed = Prompt.text(
            title: move ? "Sposta/Rinomina" : "Copia",
            message: "\(verb) \(describe(sources)) in:",
            defaultValue: destination, okTitle: verb) else { return }
        do {
            let pairs = try TransferPlan.resolve(sources: sources, typed: typed, relativeTo: active.currentURL)
            run(move ? .move(pairs) : .copy(pairs), title: move ? "Spostamento in corso" : "Copia in corso")
        } catch {
            Prompt.error(error)
        }
    }

    @objc func renameFile(_ sender: Any?) {
        guard let item = active.cursorItem, !item.isParentEntry else {
            NSSound.beep()
            return
        }
        guard let newName = Prompt.text(
            title: "Rinomina", message: "Nuovo nome per «\(item.name)»:",
            defaultValue: item.name, okTitle: "Rinomina", selectBaseName: !item.isNavigable)?
            .trimmingCharacters(in: .whitespaces),
            !newName.isEmpty, newName != item.name else { return }
        guard !newName.contains("/") else {
            Prompt.error(CocoaError(.fileWriteInvalidFileName))
            return
        }
        let panel = active
        let destination = panel.currentURL.appendingPathComponent(newName)
        run(.move([TransferPair(source: item.url, destination: destination)]), title: "Rinomina in corso") {
            panel.refresh(cursorOn: newName)
        }
    }

    @objc func newFolder(_ sender: Any?) {
        guard let typed = Prompt.text(
            title: "Nuova cartella", message: "Nome della cartella da creare in \(active.currentURL.lastPathComponent):",
            defaultValue: "", okTitle: "Crea")?
            .trimmingCharacters(in: .whitespaces), !typed.isEmpty else { return }
        let expanded = (typed as NSString).expandingTildeInPath
        let absolute = expanded.hasPrefix("/")
        let url = absolute ? URL(fileURLWithPath: expanded) : active.currentURL.appendingPathComponent(expanded)
        do {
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
        let urls = active.targets()
        guard !urls.isEmpty else {
            NSSound.beep()
            return
        }
        let confirmed = toTrash
            ? Prompt.confirm(
                title: "Spostare nel Cestino \(describe(urls))?",
                message: listing(urls), okTitle: "Sposta nel Cestino")
            : Prompt.confirm(
                title: "Eliminare definitivamente \(describe(urls))?",
                message: listing(urls) + "\n\nL'operazione non può essere annullata.",
                okTitle: "Elimina", destructive: true)
        guard confirmed else { return }
        run(.remove(urls, toTrash: toTrash), title: toTrash ? "Spostamento nel Cestino" : "Eliminazione in corso")
    }

    /// Cmd+C: puts the targeted files on the clipboard, as the Finder does.
    @objc func copy(_ sender: Any?) {
        let urls = active.targets()
        guard !urls.isEmpty else { return }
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
        do {
            let pairs = try TransferPlan.resolve(
                sources: urls, typed: active.currentURL.path + "/", relativeTo: active.currentURL)
            run(.copy(pairs), title: "Copia in corso")
        } catch {
            Prompt.error(error)
        }
    }

    private func describe(_ urls: [URL]) -> String {
        urls.count == 1 ? "«\(urls[0].lastPathComponent)»" : "\(urls.count) elementi"
    }

    private func listing(_ urls: [URL]) -> String {
        var lines = urls.prefix(8).map(\.lastPathComponent)
        if urls.count > 8 { lines.append("… e altri \(urls.count - 8)") }
        return lines.joined(separator: "\n")
    }

    /// Runs `operation` in the background. A progress sheet appears only if
    /// it takes more than a moment; both panels are refreshed at the end.
    private func run(_ operation: FileOperation, title: String, completion: (() -> Void)? = nil) {
        guard let window, !operationRunning else {
            NSSound.beep()
            return
        }
        operationRunning = true
        let sourcePanel = active
        let sheet = ProgressSheet(title: title) { operation.cancel() }

        operation.onProgress = { progress in
            DispatchQueue.main.async { sheet.update(progress) }
        }
        operation.onConflict = { source, destination in
            DispatchQueue.main.sync { Prompt.conflict(source: source, destination: destination) }
        }
        operation.onError = { url, error in
            DispatchQueue.main.sync { Prompt.operationError(url: url, error: error) }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            if self?.operationRunning == true { sheet.show(on: window) }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let summary = operation.run()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.operationRunning = false
                sheet.close()
                if !summary.cancelled { sourcePanel.clearMarks() }
                self.left.refresh()
                self.right.refresh()
                completion?()
            }
        }
    }
}
