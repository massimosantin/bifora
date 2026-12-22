import AppKit
import BiforaCore
import NetFS

@MainActor
protocol PaneDelegate: AnyObject {
    func paneDidBecomeActive(_ pane: PaneController)
    func paneCursorDidChange(_ pane: PaneController)
    func paneWantsSwitch(_ pane: PaneController)
    /// Tabs were opened, closed, selected, or one of them changed directory.
    func paneStateDidChange(_ pane: PaneController)
    /// A key pressed in the file list, offered to the command line first.
    func pane(_ pane: PaneController, interceptKey event: NSEvent) -> Bool
    func pane(_ pane: PaneController, openArchived item: FileItem, in panel: PanelViewController)
    func pane(_ pane: PaneController, receivedDrop urls: [URL], into directory: URL, move: Bool)
    /// A tab opened in the other pane, and closed here when it is moved.
    func pane(_ pane: PaneController, sendTabAt url: URL, closingIndex: Int?)
    /// A tab of another tab bar dropped on this pane's, before `position`.
    func pane(_ pane: PaneController, receivedTabFrom bar: TabBarView, index: Int, at position: Int, copy: Bool)
}

extension FileSortOrder {
    init(encoded: String?) {
        guard let parts = encoded?.split(separator: ":"), parts.count == 2,
              let key = SortKey(rawValue: String(parts[0])) else {
            self.init()
            return
        }
        self.init(key: key, ascending: parts[1] == "asc")
    }

    var encoded: String { "\(key.rawValue):\(ascending ? "asc" : "desc")" }
}

/// What is remembered about a tab between launches.
struct TabState {
    var url: URL
    var sort = FileSortOrder()

    /// A folder of a server keeps its whole `sftp://` address.
    var encoded: [String: String] { ["path": url.isFileURL ? url.path : url.absoluteString, "sort": sort.encoded] }

    static func decode(_ raw: Any?) -> [TabState] {
        guard let list = raw as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let path = entry["path"] as? String, !path.isEmpty else { return nil }
            let remote = RemoteLocation.isAddress(path) ? URL(string: path) : nil
            return TabState(
                url: remote ?? URL(fileURLWithPath: path),
                sort: FileSortOrder(encoded: entry["sort"] as? String))
        }
    }
}

/// One side of the window: volume dropdown, tab strip and the file panel of
/// the selected tab. Every tab is a `PanelViewController` that keeps its own
/// directory, cursor, marks, sort order and history; a tab reads its
/// directory only the first time it is shown.
final class PaneController: NSViewController, PanelDelegate {
    weak var delegate: PaneDelegate?

    private(set) var tabs: [PanelViewController] = []
    private(set) var selectedIndex: Int
    var current: PanelViewController { tabs[selectedIndex] }

    var showHidden: Bool {
        didSet { tabs.forEach { $0.showHidden = showHidden } }
    }

    var isActive = false {
        didSet {
            current.isActive = isActive
            colorPathBarParts()
        }
    }

    private let volumePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let bookmarksButton = NSButton()
    /// What the dropdown and the star are drawn on, so that they do not
    /// look like tabs.
    private let volumeBox = NSBox()
    private let bookmarksBox = NSBox()
    /// The background of the dropdown and the star, when they have one of
    /// their own, and the line that divides them from the tabs.
    private let zoneBox = NSBox()
    private let zoneLine = NSBox()
    private var zoneLineX: NSLayoutConstraint?
    private var zoneLineHeight: NSLayoutConstraint?
    /// Where the tabs start, from the end of the dropdown.
    private var tabBarStart: NSLayoutConstraint?
    /// The star next to the dropdown, or at the end of the path bar.
    private var starInBar: [NSLayoutConstraint] = []
    private var starInPath: [NSLayoutConstraint] = []
    private let tabBar = TabBarView()
    private let container = NSView()
    /// What covers the panels of this side (the quick view), if anything.
    var coveringView: NSView? {
        didSet { hideStarIfCovered() }
    }
    var coverContainer: NSView { container }
    /// Last directory shown on each volume or cloud drive (by its path), so
    /// that picking one returns to where you were on it.
    private var lastDirectoryByRoot: [String: URL] = [:]
    private var cloudDrives: [CloudDrive] = []
    /// Set when a server was asked to connect: the volume that mounts next
    /// is shown in this pane.
    private var connectionStarted: Date?

    /// Which side of the window the pane is on: its tabs show the columns of that side.
    let side: PanelSide

    init(side: PanelSide, tabs states: [TabState], selectedIndex: Int, showHidden: Bool) {
        precondition(!states.isEmpty, "A pane needs at least one tab")
        self.side = side
        self.showHidden = showHidden
        self.selectedIndex = max(0, min(selectedIndex, states.count - 1))
        super.init(nibName: nil, bundle: nil)
        tabs = states.map(makeTab)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var encodedTabs: [[String: String]] {
        tabs.map { TabState(url: $0.currentURL, sort: $0.sortOrder).encoded }
    }

    // MARK: - View setup

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 640))
        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false

        volumePopup.translatesAutoresizingMaskIntoConstraints = false
        volumePopup.controlSize = .small
        volumePopup.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        volumePopup.refusesFirstResponder = true
        volumePopup.autoenablesItems = false
        volumePopup.target = self
        volumePopup.action = #selector(volumeChosen(_:))
        volumePopup.toolTip = L("Volumi, cloud, preferiti e rete")
        (volumePopup.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingTail

        bookmarksButton.translatesAutoresizingMaskIntoConstraints = false
        bookmarksButton.image = NSImage(systemSymbolName: "star", accessibilityDescription: L("Segnalibri"))
        bookmarksButton.isBordered = false
        bookmarksButton.refusesFirstResponder = true
        bookmarksButton.target = self
        bookmarksButton.action = #selector(bookmarksClicked(_:))
        bookmarksButton.toolTip = L("Segnalibri (⌃D)")

        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.onSelect = { [weak self] index in self?.selectTab(index) }
        tabBar.onClose = { [weak self] index in self?.closeTab(index) }
        tabBar.onNew = { [weak self] in self?.duplicateTab(nil) }
        tabBar.menuProvider = { [weak self] index in self?.tabMenu(for: index) }
        tabBar.onDrop = { [weak self] source, index, position, copy in
            guard let self else { return }
            if source === self.tabBar {
                self.moveTab(from: index, before: position)
            } else {
                self.delegate?.pane(self, receivedTabFrom: source, index: index, at: position, copy: copy)
            }
        }

        container.translatesAutoresizingMaskIntoConstraints = false

        for box in [zoneBox, zoneLine] {
            box.translatesAutoresizingMaskIntoConstraints = false
            box.boxType = .custom
            box.borderWidth = 0
            bar.addSubview(box)
        }
        zoneBox.fillColor = NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor.black.withAlphaComponent(dark ? 0.35 : 0.08)
        }
        zoneLine.fillColor = .separatorColor
        for box in [volumeBox, bookmarksBox] {
            box.translatesAutoresizingMaskIntoConstraints = false
            box.boxType = .custom
            box.cornerRadius = 5
            box.borderWidth = 0.5
            bar.addSubview(box)
        }
        bar.addSubview(volumePopup)
        bar.addSubview(tabBar)
        root.addSubview(bar)
        root.addSubview(container)
        // Above both, for it can be in either.
        root.addSubview(bookmarksButton)
        starInBar = [
            bookmarksButton.leadingAnchor.constraint(equalTo: volumePopup.trailingAnchor, constant: 4),
            bookmarksButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        ]
        starInPath = [
            bookmarksButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -6),
            bookmarksButton.centerYAnchor.constraint(equalTo: container.topAnchor, constant: 12),
        ]
        let tabBarStart = tabBar.leadingAnchor.constraint(equalTo: volumePopup.trailingAnchor)
        let zoneLineX = zoneLine.leadingAnchor.constraint(equalTo: volumePopup.trailingAnchor)
        let zoneLineHeight = zoneLine.heightAnchor.constraint(equalToConstant: 30)
        self.tabBarStart = tabBarStart
        self.zoneLineX = zoneLineX
        self.zoneLineHeight = zoneLineHeight
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 30),

            volumePopup.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 6),
            volumePopup.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            volumePopup.widthAnchor.constraint(equalToConstant: 150),

            bookmarksButton.widthAnchor.constraint(equalToConstant: 22),
            bookmarksButton.heightAnchor.constraint(equalToConstant: 22),

            volumeBox.leadingAnchor.constraint(equalTo: volumePopup.leadingAnchor),
            volumeBox.trailingAnchor.constraint(equalTo: volumePopup.trailingAnchor),
            volumeBox.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            volumeBox.heightAnchor.constraint(equalToConstant: 22),
            bookmarksBox.leadingAnchor.constraint(equalTo: bookmarksButton.leadingAnchor),
            bookmarksBox.trailingAnchor.constraint(equalTo: bookmarksButton.trailingAnchor),
            bookmarksBox.topAnchor.constraint(equalTo: bookmarksButton.topAnchor),
            bookmarksBox.bottomAnchor.constraint(equalTo: bookmarksButton.bottomAnchor),

            zoneBox.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            zoneBox.trailingAnchor.constraint(equalTo: zoneLine.leadingAnchor),
            zoneBox.topAnchor.constraint(equalTo: bar.topAnchor),
            zoneBox.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            zoneLineX,
            zoneLineHeight,
            zoneLine.widthAnchor.constraint(equalToConstant: 1),
            zoneLine.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            tabBarStart,
            tabBar.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -4),
            tabBar.topAnchor.constraint(equalTo: bar.topAnchor),
            tabBar.bottomAnchor.constraint(equalTo: bar.bottomAnchor),

            container.topAnchor.constraint(equalTo: bar.bottomAnchor),
            container.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root

        install(current)
        reloadTabBar()
        rebuildVolumes()
        applyTheme()
        NotificationCenter.default.addObserver(
            self, selector: #selector(applyTheme), name: AppTheme.didChange, object: nil)

        // Keep the list fresh: when it is about to open, when disks come and
        // go, and when servers appear on the network.
        NotificationCenter.default.addObserver(
            self, selector: #selector(locationsWillShow(_:)),
            name: NSPopUpButton.willPopUpNotification, object: volumePopup)
        NotificationCenter.default.addObserver(
            self, selector: #selector(volumesChanged(_:)),
            name: NetworkBrowser.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(volumesChanged(_:)),
            name: DockerContainers.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(sharesChanged(_:)),
            name: NetworkBrowser.sharesDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(volumesChanged(_:)), name: KubernetesCluster.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(volumesChanged(_:)), name: Preferences.containersDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(bookmarksChanged), name: BookmarkStore.didChangeNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self, selector: #selector(volumeMounted(_:)), name: NSWorkspace.didMountNotification, object: nil)
        for name in [NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            workspace.addObserver(self, selector: #selector(volumesChanged(_:)), name: name, object: nil)
        }
    }

    private func install(_ panel: PanelViewController) {
        let panelView = panel.view
        panelView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(panelView)
        NSLayoutConstraint.activate([
            panelView.topAnchor.constraint(equalTo: container.topAnchor),
            panelView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            panelView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            panelView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
    }

    // MARK: - Tabs

    private func makeTab(_ state: TabState) -> PanelViewController {
        let panel = PanelViewController(
            startURL: state.url, sortOrder: state.sort, showHidden: showHidden, side: side)
        panel.delegate = self
        addChild(panel)
        return panel
    }

    func selectTab(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        if index != selectedIndex {
            let previous = current
            previous.isActive = false
            if previous.isViewLoaded { previous.view.removeFromSuperview() }
            selectedIndex = index
            install(current)
            reloadTabBar()
            updateVolumeSelection()
            delegate?.paneStateDidChange(self)
        }
        current.isActive = isActive
        current.focus()
        delegate?.paneCursorDidChange(self)
    }

    func selectNextTab(offset: Int) {
        guard tabs.count > 1 else { return }
        selectTab((selectedIndex + offset + tabs.count) % tabs.count)
    }

    /// Opens a new tab right after the current one and switches to it.
    func newTab(at url: URL) {
        let panel = makeTab(TabState(url: url, sort: current.sortOrder))
        tabs.insert(panel, at: selectedIndex + 1)
        selectTab(selectedIndex + 1)
    }

    var canCloseTab: Bool { tabs.count > 1 }

    /// Whether `bar` is the tab bar of this pane.
    func owns(_ bar: TabBarView) -> Bool { bar === tabBar }

    /// A tab dragged along its bar: the one at `index` goes before the one
    /// that was at `position` (`tabs.count`: last). The tab shown stays shown.
    func moveTab(from index: Int, before position: Int) {
        guard tabs.indices.contains(index), (0...tabs.count).contains(position) else { return }
        let destination = position > index ? position - 1 : position
        guard destination != index else { return }
        let shown = current
        tabs.insert(tabs.remove(at: index), at: destination)
        selectedIndex = tabs.firstIndex { $0 === shown } ?? 0
        reloadTabBar()
        delegate?.paneStateDidChange(self)
    }

    /// A tab brought from the other pane, at `position`, and shown.
    func insertTab(at url: URL, sort: FileSortOrder, position: Int) {
        let panel = makeTab(TabState(url: url, sort: sort))
        let index = max(0, min(position, tabs.count))
        tabs.insert(panel, at: index)
        if index <= selectedIndex { selectedIndex += 1 }
        selectTab(index)
        reloadTabBar()
        delegate?.paneStateDidChange(self)
    }

    /// The folder and the sort order of a tab.
    func tabState(_ index: Int) -> (url: URL, sort: FileSortOrder)? {
        guard let url = shownURL(index) else { return nil }
        return (url, tabs[index].sortOrder)
    }

    /// The folders of the tabs closed lately, the last one last.
    private(set) var closedTabs: [URL] = []

    private func remember(_ panel: PanelViewController) {
        closedTabs.append(panel.currentURL)
        if closedTabs.count > 20 { closedTabs.removeFirst() }
    }

    /// Panels → Reopen Closed Tab (Shift+Cmd+T).
    func reopenClosedTab() {
        guard let url = closedTabs.popLast() else { return NSSound.beep() }
        newTab(at: url)
    }

    func closeTab(_ index: Int) {
        guard canCloseTab, tabs.indices.contains(index) else {
            NSSound.beep()
            return
        }
        let closing = tabs[index]
        remember(closing)
        let wasCurrent = index == selectedIndex
        if closing.isViewLoaded { closing.view.removeFromSuperview() }
        closing.removeFromParent()
        tabs.remove(at: index)

        if index < selectedIndex {
            selectedIndex -= 1
        } else if wasCurrent {
            selectedIndex = min(index, tabs.count - 1)
            install(current)
            current.isActive = isActive
            current.focus()
            updateVolumeSelection()
            delegate?.paneCursorDidChange(self)
        }
        reloadTabBar()
        delegate?.paneStateDidChange(self)
    }

    func closeOtherTabs(keeping index: Int? = nil) {
        let keep = tabs[index ?? selectedIndex]
        for panel in tabs where panel !== keep {
            remember(panel)
            if panel.isViewLoaded { panel.view.removeFromSuperview() }
            panel.removeFromParent()
        }
        let wasCurrent = keep === current
        tabs = [keep]
        selectedIndex = 0
        if !wasCurrent { install(keep) }
        keep.isActive = isActive
        keep.focus()
        reloadTabBar()
        updateVolumeSelection()
        delegate?.paneStateDidChange(self)
        delegate?.paneCursorDidChange(self)
    }

    func refreshAll() {
        tabs.forEach { $0.refresh() }
    }

    private func reloadTabBar() {
        tabBar.reload(
            tabs: tabs.map { ($0.tabTitle, ($0.currentURL.path as NSString).abbreviatingWithTildeInPath) },
            selected: selectedIndex)
        colorPathBarParts()
    }

    private func tabMenu(for index: Int) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, enabled: Bool = true) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.tag = index
            item.isEnabled = enabled
            menu.addItem(item)
        }
        add(L("Duplica scheda"), #selector(duplicateTab(_:)))
        add(L("Apri nell'altro pannello"), #selector(openTabInOtherPane(_:)))
        add(L("Sposta nell'altro pannello"), #selector(moveTabToOtherPane(_:)), enabled: canCloseTab)
        add(L("Copia percorso"), #selector(copyTabPath(_:)))
        menu.addItem(.separator())
        add(L("Chiudi scheda"), #selector(closeTabFromMenu(_:)), enabled: canCloseTab)
        add(L("Chiudi le altre schede"), #selector(closeOthersFromMenu(_:)), enabled: canCloseTab)
        add(L("Chiudi le schede a destra"), #selector(closeTabsToTheRight(_:)), enabled: index < tabs.count - 1)
        menu.addItem(.separator())
        add(L("Riapri la scheda chiusa"), #selector(reopenFromMenu(_:)), enabled: !closedTabs.isEmpty)
        return menu
    }

    /// What a tab shows, as the panels write it: the address on a server.
    private func shownURL(_ index: Int) -> URL? {
        guard tabs.indices.contains(index) else { return nil }
        let panel = tabs[index]
        return panel.remote?.url ?? panel.currentURL
    }

    @objc private func openTabInOtherPane(_ sender: NSMenuItem) {
        guard let url = shownURL(sender.tag) else { return }
        delegate?.pane(self, sendTabAt: url, closingIndex: nil)
    }

    @objc private func moveTabToOtherPane(_ sender: NSMenuItem) {
        guard let url = shownURL(sender.tag) else { return }
        delegate?.pane(self, sendTabAt: url, closingIndex: sender.tag)
    }

    @objc private func copyTabPath(_ sender: NSMenuItem) {
        guard let url = shownURL(sender.tag) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.isFileURL ? url.path : url.absoluteString, forType: .string)
    }

    @objc private func closeTabsToTheRight(_ sender: NSMenuItem) {
        for index in stride(from: tabs.count - 1, to: sender.tag, by: -1) { closeTab(index) }
    }

    @objc private func reopenFromMenu(_ sender: NSMenuItem) {
        reopenClosedTab()
    }

    #if DEBUG
    var debugTabBar: TabBarView { tabBar }

    /// The tabs as the bar shows them: title and tooltip.
    var debugTabLabels: String {
        tabBar.debugLabels.joined(separator: " | ")
    }

    var debugTabs: String {
        tabs.enumerated().map { "\($0.offset == selectedIndex ? ">" : " ")\($0.element.tabTitle)" }.joined(separator: " | ")
    }

    var debugTabMenu: String {
        tabMenu(for: selectedIndex).items.filter { !$0.isSeparatorItem }
            .map { "  \($0.isEnabled ? "on " : "off") \($0.title)" }.joined(separator: "\n")
    }
    #endif

    @objc private func duplicateTab(_ sender: Any?) {
        let index = (sender as? NSMenuItem)?.tag ?? selectedIndex
        guard tabs.indices.contains(index) else { return }
        let url = tabs[index].currentURL
        selectTab(index)
        newTab(at: url)
    }

    @objc private func closeTabFromMenu(_ sender: NSMenuItem) {
        closeTab(sender.tag)
    }

    @objc private func closeOthersFromMenu(_ sender: NSMenuItem) {
        closeOtherTabs(keeping: sender.tag)
    }

    // MARK: - Locations dropdown

    /// What an item of the dropdown stands for.
    private enum Location {
        /// A volume or a cloud drive: the dropdown shows the one the panel is in.
        case root(URL)
        /// A favourite folder: just a place to go.
        case place(URL)
        case server(NetworkServer)
        case connectToServer
        /// A server reached with SFTP: one used lately, or named in ~/.ssh/config.
        case sftp(RemoteLocation)
        case connectSFTP
        /// A running container of Docker or Podman.
        case container(RemoteLocation)
        case connectContainer
        /// A container of a running pod of Kubernetes.
        case pod(RemoteLocation)
        case connectPod
    }

    private final class LocationBox: NSObject {
        let location: Location
        init(_ location: Location) { self.location = location }
    }

    func showVolumeMenu() {
        volumePopup.performClick(nil)
    }

    @objc private func locationsWillShow(_ notification: Notification) {
        // The search for servers starts the first time the list is opened.
        NetworkBrowser.shared.start()
        DockerContainers.shared.refresh()
        KubernetesCluster.shared.refresh()
        rebuildVolumes()
    }

    @objc private func volumesChanged(_ notification: Notification) {
        rebuildVolumes()
    }

    @objc private func volumeMounted(_ notification: Notification) {
        rebuildVolumes()
        // The server this pane asked to connect to has arrived.
        guard let started = connectionStarted, Date().timeIntervalSince(started) < 300,
              let volume = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
        connectionStarted = nil
        current.navigate(to: volume, presentErrors: false)
    }

    private static let volumeKeys: [URLResourceKey] = [
        .volumeLocalizedNameKey, .volumeNameKey, .volumeIsBrowsableKey,
        .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
    ]

    /// Fills the dropdown the way the Finder's sidebar is laid out: disks,
    /// cloud drives, favourite folders, the network.
    private func rebuildVolumes() {
        guard let menu = volumePopup.menu else { return }
        menu.removeAllItems()

        func add(_ title: String, _ location: Location, icon: NSImage?, detail: String? = nil, toolTip: String? = nil) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = LocationBox(location)
            if let icon {
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
            item.toolTip = toolTip
            if let detail, #available(macOS 14.4, *) { item.subtitle = detail }
            menu.addItem(item)
        }
        func symbol(_ name: String) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)
        }

        menu.addItem(.sectionHeader(title: L("Volumi")))
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Self.volumeKeys, options: [.skipHiddenVolumes]) ?? []
        for url in volumes {
            let values = try? url.resourceValues(forKeys: Set(Self.volumeKeys))
            if values?.volumeIsBrowsable == false { continue }
            let name = values?.volumeLocalizedName ?? values?.volumeName ?? url.lastPathComponent
            var free = values?.volumeAvailableCapacityForImportantUsage ?? 0
            if free <= 0 { free = Int64(values?.volumeAvailableCapacity ?? 0) }
            let detail = free > 0 ? L("%@ liberi", Format.roundedBytes(free)) : nil
            add(name, .root(url), icon: NSWorkspace.shared.icon(forFile: url.path), detail: detail,
                toolTip: detail.map { "\(url.path) — \($0)" } ?? url.path)
        }

        cloudDrives = CloudDrives.find()
        if !cloudDrives.isEmpty {
            menu.addItem(.sectionHeader(title: "Cloud"))
            for drive in cloudDrives {
                add(drive.title, .root(drive.url), icon: NSWorkspace.shared.icon(forFile: drive.url.path),
                    toolTip: (drive.url.path as NSString).abbreviatingWithTildeInPath)
            }
        }

        menu.addItem(.sectionHeader(title: L("Preferiti")))
        let fm = FileManager.default
        var favourites: [(String, URL?)] = [(L("Inizio"), fm.homeDirectoryForCurrentUser)]
        favourites.append((L("Scrivania"), fm.urls(for: .desktopDirectory, in: .userDomainMask).first))
        favourites.append((L("Documenti"), fm.urls(for: .documentDirectory, in: .userDomainMask).first))
        favourites.append((L("Download"), fm.urls(for: .downloadsDirectory, in: .userDomainMask).first))
        favourites.append((L("Applicazioni"), URL(fileURLWithPath: "/Applications")))
        for (title, url) in favourites {
            guard let url, fm.fileExists(atPath: url.path) else { continue }
            add(title, .place(url), icon: NSWorkspace.shared.icon(forFile: url.path),
                toolTip: (url.path as NSString).abbreviatingWithTildeInPath)
        }

        menu.addItem(.sectionHeader(title: L("Rete")))
        let browser = NetworkBrowser.shared
        for server in browser.servers {
            add(server.name, .server(server), icon: symbol("server.rack"),
                toolTip: server.url?.absoluteString)
            // An SMB server opens on its shares, read when first pointed at.
            if server.serviceType == NetworkServer.smb, let item = menu.items.last {
                item.submenu = NSMenu(title: server.name)
                item.submenu?.delegate = self
                fillShares(item.submenu!, of: server)
            }
        }
        if browser.servers.isEmpty {
            let note = NSMenuItem(
                title: browser.isRunning ? L("Nessun server trovato") : L("Ricerca dei server…"), action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }
        add(L("Connetti al server…"), .connectToServer, icon: symbol("network"))

        menu.addItem(.sectionHeader(title: "SFTP"))
        // The servers kept, by name (with their group), then the others.
        let saved = ServerStore.shared.list
        for (group, kept) in ServerLibrary.grouped(saved) {
            for server in kept {
                add(server.title, .sftp(server.location), icon: symbol("externaldrive.connected.to.line.below"),
                    detail: group.isEmpty ? nil : group, toolTip: server.address + (server.notes.isEmpty ? "" : "\n" + server.notes))
            }
        }
        var servers = RemoteSessions.shared.recent.filter { location in !saved.contains { $0.matches(location) } }
        for host in RemoteSessions.shared.listedHosts where !servers.contains(where: { $0.host == host && $0.user == nil })
            && !saved.contains(where: { $0.host == host && $0.user.isEmpty }) {
            servers.append(RemoteLocation(host: host))
        }
        for server in servers {
            add(server.title, .sftp(server), icon: symbol("externaldrive.connected.to.line.below"),
                toolTip: server.path.isEmpty ? server.title : server.title + ":" + server.path)
        }
        add(L("Connetti a un server SFTP…"), .connectSFTP, icon: symbol("lock.shield"))

        // Containers only where docker or podman is there.
        let containers = DockerContainers.shared
        if containers.isAvailable {
            if !containers.hasRead { containers.refresh() }
            menu.addItem(.sectionHeader(title: L("Contenitori")))
            for container in containers.list {
                add(container.name, .container(container.location), icon: symbol("shippingbox"),
                    detail: container.image, toolTip: container.image + " — " + container.status)
            }
            if containers.list.isEmpty {
                let note = NSMenuItem(title: containers.isReading ? L("Ricerca dei contenitori…")
                                      : containers.problem.map { _ in L("Docker non risponde") } ?? L("Nessun contenitore in esecuzione"),
                                      action: nil, keyEquivalent: "")
                note.isEnabled = false
                note.toolTip = containers.problem
                menu.addItem(note)
            }
            add(L("Apri un contenitore…"), .connectContainer, icon: symbol("shippingbox.circle"))
        }

        // The pods of the current context, when turned on in Settings.
        let cluster = KubernetesCluster.shared
        if cluster.isEnabled {
            if !cluster.hasRead { cluster.refresh() }
            menu.addItem(.sectionHeader(title: "Kubernetes" + (cluster.currentContext.map { " — " + $0 } ?? "")))
            let running = cluster.pods.filter(\.isRunning)
            for pod in running.prefix(40) {
                // A pod with more containers: one item each.
                let containers = pod.containers.count > 1 ? pod.containers : [""]
                for container in containers {
                    let location = pod.location(context: cluster.currentContext ?? "", container: container)
                    add(pod.namespace + "/" + pod.name + (container.isEmpty ? "" : " › " + container), .pod(location),
                        icon: symbol("cube"), toolTip: pod.containers.joined(separator: ", "))
                }
            }
            if running.isEmpty {
                let note = NSMenuItem(title: cluster.isReading ? L("Lettura del cluster…")
                                      : cluster.problem.map { _ in L("Il cluster non risponde") } ?? L("Nessun pod in esecuzione"),
                                      action: nil, keyEquivalent: "")
                note.isEnabled = false
                note.toolTip = cluster.problem
                menu.addItem(note)
            }
            add(L("Apri un pod…"), .connectPod, icon: symbol("cube.transparent"))
        }

        updateVolumeSelection()
    }

    /// The shares of a server as known so far, then "Connect…", which
    /// leaves the login and the choice to the system.
    private func fillShares(_ menu: NSMenu, of server: NetworkServer) {
        menu.removeAllItems()
        func note(_ title: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        switch NetworkBrowser.shared.shares[server.name] {
        case .found(let shares)?:
            for share in shares {
                let item = NSMenuItem(title: share, action: #selector(shareChosen(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = server.url(ofShare: share)
                item.image = NSImage(systemSymbolName: "externaldrive.connected.to.line.below", accessibilityDescription: nil)
                menu.addItem(item)
            }
            if shares.isEmpty { note(L("Nessuna condivisione")) }
        case .locked?: note(L("Serve l'accesso per vedere le condivisioni"))
        case .reading?, nil: note(L("Lettura delle condivisioni…"))
        }
        menu.addItem(.separator())
        let connect = NSMenuItem(title: L("Connetti…"), action: #selector(shareChosen(_:)), keyEquivalent: "")
        connect.target = self
        connect.representedObject = server.url
        menu.addItem(connect)
    }

    @objc private func sharesChanged(_ notification: Notification) {
        guard let name = notification.userInfo?["name"] as? String,
              let item = volumePopup.menu?.items.first(where: {
                  if case .server(let server)? = ($0.representedObject as? LocationBox)?.location { return server.name == name }
                  return false
              }),
              case .server(let server)? = (item.representedObject as? LocationBox)?.location,
              let submenu = item.submenu else { return }
        fillShares(submenu, of: server)
    }

    @objc private func shareChosen(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { connect(to: url) }
        updateVolumeSelection()
        current.focus()
    }

    private static func volumePath(of url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.volumeURLKey]))?.volume?.standardizedFileURL.path
    }

    /// The volume or cloud drive a directory belongs to. A cloud drive
    /// wins over the disk its folder happens to be on.
    private func rootPath(of url: URL) -> String? {
        CloudDrives.drive(containing: url, among: cloudDrives)?.url.standardizedFileURL.path
            ?? Self.volumePath(of: url)
    }

    private func updateVolumeSelection() {
        // On a server: that server.
        if let remote = current.remote {
            let match = volumePopup.itemArray.first { item in
                switch (item.representedObject as? LocationBox)?.location {
                case .sftp(let server)?, .container(let server)?, .pod(let server)?: return server.server == remote.server
                default: return false
                }
            }
            volumePopup.select(match)
            updateBookmarksButton()
            return
        }
        // Inside an archive, the volume the archive is on.
        let currentRoot = rootPath(of: current.workingDirectory)
        let match = volumePopup.itemArray.first { item in
            guard case .root(let url)? = (item.representedObject as? LocationBox)?.location else { return false }
            return url.standardizedFileURL.path == currentRoot
        }
        volumePopup.select(match)
        updateBookmarksButton()
    }

    /// The dropdown, the star and the tabs in the style chosen, with the
    /// colours of the theme.
    @objc private func applyTheme() {
        let theme = AppTheme.shared
        let style = theme.headerStyle
        let colored = style == .soft || style == .full
        volumePopup.isBordered = !colored
        for (box, control, role) in [(volumeBox, volumePopup, ThemeRole.locations), (bookmarksBox, bookmarksButton, .bookmarks)] {
            box.isHidden = !colored
            box.fillColor = style == .full ? theme.color(role) : theme.color(role).withAlphaComponent(0.25)
            box.borderColor = theme.color(role).withAlphaComponent(0.5)
            control.contentTintColor = !colored ? nil
                : style == .full ? theme.contrastingColor(on: role) : theme.textColor(on: role)
        }
        zoneBox.isHidden = style != .zone
        zoneLine.isHidden = style != .zone && style != .pathStar
        zoneLineX?.constant = style == .zone ? 32 : 10
        zoneLineHeight?.constant = style == .zone ? 30 : 18
        switch style {
        case .plain: tabBarStart?.constant = 30
        case .soft, .full: tabBarStart?.constant = 38
        case .zone, .attached: tabBarStart?.constant = 40
        case .pathStar: tabBarStart?.constant = 20
        }
        NSLayoutConstraint.deactivate(style == .pathStar ? starInBar : starInPath)
        NSLayoutConstraint.activate(style == .pathStar ? starInPath : starInBar)
        hideStarIfCovered()
        colorPathBarParts()
    }

    /// What has the colours of the path bar: the tabs joined to it, and the
    /// star when it is there.
    private func colorPathBarParts() {
        guard isViewLoaded else { return }
        let theme = AppTheme.shared
        let text = theme.color(isActive ? .headerText : .dimmed)
        tabBar.attachedColors = theme.headerStyle == .attached ? (current.headerColor, text) : nil
        if theme.headerStyle == .pathStar { bookmarksButton.contentTintColor = text }
    }

    /// The quick view covers the path bar, and with it the star there.
    private func hideStarIfCovered() {
        bookmarksButton.isHidden = coveringView != nil && AppTheme.shared.headerStyle == .pathStar
    }

    /// A full star when the directory shown is one of the bookmarks.
    /// A bookmark was added, removed or renamed: the star and the tab
    /// titles may change.
    @objc private func bookmarksChanged() {
        updateBookmarksButton()
        reloadTabBar()
    }

    @objc private func updateBookmarksButton() {
        let bookmarked = !current.isRemote && BookmarkStore.shared.list.index(of: current.workingDirectory) != nil
        bookmarksButton.image = NSImage(
            systemSymbolName: bookmarked ? "star.fill" : "star", accessibilityDescription: L("Segnalibri"))
    }

    @objc private func volumeChosen(_ sender: NSPopUpButton) {
        guard let location = (sender.selectedItem?.representedObject as? LocationBox)?.location else {
            updateVolumeSelection()
            return
        }
        choose(location)
    }

    private func choose(_ location: Location) {
        switch location {
        case .root(let url):
            let root = url.standardizedFileURL
            var target = root
            // Coming from elsewhere: go back to the last directory seen there.
            if rootPath(of: current.workingDirectory) != root.path,
               let last = lastDirectoryByRoot[root.path],
               (try? last.checkResourceIsReachable()) == true {
                target = last
            }
            current.navigate(to: target)
        case .place(let url):
            current.navigate(to: url)
        case .server(let server):
            if let url = server.url { connect(to: url) }
        case .connectToServer:
            askServerAddress()
        case .sftp(let location):
            current.navigate(to: location.url)
        case .connectSFTP:
            NSApp.sendAction(#selector(MainWindowController.connectSFTP(_:)), to: nil, from: self)
        case .container(let location):
            current.navigate(to: location.url)
        case .connectContainer:
            NSApp.sendAction(#selector(MainWindowController.openContainer(_:)), to: nil, from: self)
        case .pod(let location):
            current.navigate(to: location.url)
        case .connectPod:
            NSApp.sendAction(#selector(MainWindowController.openPod(_:)), to: nil, from: self)
        }
        // The dropdown shows where the panel is, not the item just picked.
        updateVolumeSelection()
        current.focus()
    }

    private func askServerAddress() {
        let defaults = UserDefaults.standard
        // The addresses typed before, the last one first; when there was no
        // list, the one address that was kept.
        let key = "serverAddresses"
        func history() -> [String] {
            defaults.stringArray(forKey: key) ?? [defaults.string(forKey: "lastServerAddress")].compactMap { $0 }
        }
        guard let typed = Prompt.text(
            title: L("Connetti al server"),
            message: L("Indirizzo del server, per esempio smb://server/condivisione, oppure https://server/cartella per WebDAV e SharePoint:"),
            defaultValue: history().first ?? "smb://", okTitle: L("Connetti"), history: history(),
            forget: { address in defaults.set(history().filter { $0 != address }, forKey: key) }
        )?.trimmingCharacters(in: .whitespaces) else { return }
        if RemoteLocation.isAddress(typed), let location = RemoteLocation.parse(typed) {
            current.navigate(to: location.url)
            return
        }
        guard let url = NetworkServer.url(fromTyped: typed) else {
            NSSound.beep()
            return
        }
        defaults.set(Array(([typed] + history().filter { $0 != typed }).prefix(10)), forKey: key)
        connect(to: url)
    }

    /// Hands the address to the system, which asks for the password and the
    /// share and mounts it; `volumeMounted` then shows it here.
    private func connect(to url: URL) {
        // An http address is a WebDAV folder here, a SharePoint library
        // included: NSWorkspace would open it in the browser.
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            connectionStarted = Date()
            NSWorkspace.shared.open(url)
            return
        }
        // macOS asks for the login and keeps it in the Keychain.
        let status = NetFSMountURLAsync(url as CFURL, nil, nil, nil, nil, nil, nil, .main) { [weak self] status, _, mountpoints in
            let volume = (mountpoints as? [String])?.first
            MainActor.assumeIsolated { self?.webDAVMounted(url, status: status, volume: volume) }
        }
        if status != 0 { webDAVMounted(url, status: status, volume: nil) }
    }

    private func webDAVMounted(_ url: URL, status: Int32, volume: String?) {
        // Already mounted (EEXIST) is as good as mounted now.
        if let volume, status == 0 || status == EEXIST {
            current.navigate(to: URL(fileURLWithPath: volume, isDirectory: true), presentErrors: false)
            return
        }
        guard status != 0, status != ECANCELED, status != Int32(userCanceledErr) else { return }
        var reason = NSError(domain: status > 0 ? NSPOSIXErrorDomain : NSOSStatusErrorDomain, code: Int(status)).localizedDescription
        if NetworkServer.isSharePointOnline(url) {
            reason += "\n\n" + L("SharePoint Online vuole l'accesso di Microsoft 365, che il WebDAV di macOS non sa fare: sincronizza la raccolta con OneDrive e la trovi tra le unità cloud.")
        }
        Prompt.error(NSError(domain: NSCocoaErrorDomain, code: 0, userInfo: [NSLocalizedDescriptionKey: reason]))
    }

    #if DEBUG
    /// For the scripted checks: the dropdown as text, one item per line.
    func debugLocations() -> String {
        NetworkBrowser.shared.start()
        rebuildVolumes()
        return volumePopup.itemArray.map { item in
            let selected = item === volumePopup.selectedItem ? " ◀" : ""
            var line = (item.isSectionHeader ? "[\(item.title)]" : "  \(item.title)") + selected
            // A server: what its submenu shows, as if pointed at.
            if let submenu = item.submenu {
                menuWillOpen(submenu)
                line += submenu.items.map { "\n      " + ($0.isSeparatorItem ? "—" : $0.title) }.joined()
            }
            return line
        }.joined(separator: "\n")
    }

    /// Picks the item with the given title, as a click would.
    func debugChooseLocation(titled title: String) -> Bool {
        guard let item = volumePopup.itemArray.first(where: { $0.title == title && !$0.isSectionHeader }),
              let box = item.representedObject as? LocationBox else { return false }
        if case .server = box.location { return false }  // would open a login window
        choose(box.location)
        return true
    }
    #endif

    // MARK: - Bookmarks

    private final class BookmarkBox: NSObject {
        let bookmark: Bookmark
        init(_ bookmark: Bookmark) { self.bookmark = bookmark }
    }

    @objc private func bookmarksClicked(_ sender: Any?) {
        showBookmarksMenu()
    }

    /// Ctrl+D: the bookmarks, under the star.
    /// Go → Recent Folders (Option+Down): the list, under the header of
    /// this panel.
    func showRecentFoldersMenu() {
        let menu = RecentFolders.shared.menu(current: current.remote?.url ?? current.currentURL)
        menu.popUp(positioning: menu.items.first, at: NSPoint(x: 8, y: bookmarksButton.bounds.height + 4), in: bookmarksButton)
    }

    func showBookmarksMenu() {
        let menu = bookmarksMenu()
        // The first bookmark starts highlighted, ready for the arrow keys.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bookmarksButton.bounds.height + 4), in: bookmarksButton)
    }

    /// The bookmarks, then what can be done with the directory shown: add
    /// it, or remove it when it is already one of them.
    private func bookmarksMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let list = BookmarkStore.shared.list
        let here = current.workingDirectory
        let currentIndex = list.index(of: here)

        for (index, bookmark) in list.items.enumerated() {
            let item = NSMenuItem(title: bookmark.title, action: #selector(bookmarkChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = BookmarkBox(bookmark)
            item.toolTip = (bookmark.path as NSString).abbreviatingWithTildeInPath
            item.state = index == currentIndex ? .on : .off
            let icon = NSWorkspace.shared.icon(forFile: bookmark.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
            // With Option held, each bookmark offers to be renamed.
            let rename = NSMenuItem(
                title: L("Rinomina «%@»…", bookmark.title), action: #selector(renameBookmark(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = BookmarkBox(bookmark)
            rename.toolTip = item.toolTip
            rename.image = icon
            rename.keyEquivalentModifierMask = .option
            rename.isAlternate = true
            menu.addItem(rename)
        }
        if list.items.isEmpty {
            let empty = NSMenuItem(title: L("Nessun segnalibro"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        menu.addItem(.separator())

        let name = here.path == "/" ? "/" : here.lastPathComponent
        let toggle = currentIndex == nil
            ? NSMenuItem(title: L("Aggiungi «%@»", name), action: #selector(addCurrentToBookmarks(_:)), keyEquivalent: "")
            : NSMenuItem(title: L("Rimuovi «%@»", name), action: #selector(removeCurrentFromBookmarks(_:)), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        if let currentIndex {
            let bookmark = list.items[currentIndex]
            let rename = NSMenuItem(
                title: L("Rinomina «%@»…", bookmark.title), action: #selector(renameBookmark(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = BookmarkBox(bookmark)
            menu.addItem(rename)
        }
        let manage = NSMenuItem(title: L("Gestisci segnalibri…"), action: #selector(manageBookmarks(_:)), keyEquivalent: "")
        manage.target = self
        menu.addItem(manage)
        return menu
    }

    @objc private func bookmarkChosen(_ sender: NSMenuItem) {
        guard let bookmark = (sender.representedObject as? BookmarkBox)?.bookmark else { return }
        go(to: bookmark)
    }

    private func go(to bookmark: Bookmark) {
        current.navigate(to: bookmark.url)
        current.focus()
    }

    /// Cmd+D: bookmarks the directory shown. False when it already is one.
    @discardableResult
    func bookmarkCurrentDirectory() -> Bool {
        var added = false
        BookmarkStore.shared.update { added = $0.add(current.workingDirectory) }
        return added
    }

    @objc private func addCurrentToBookmarks(_ sender: Any?) {
        bookmarkCurrentDirectory()
    }

    @objc private func removeCurrentFromBookmarks(_ sender: Any?) {
        let here = current.workingDirectory
        BookmarkStore.shared.update { list in
            if let index = list.index(of: here) { list.remove(at: index) }
        }
    }

    /// Asks for the new name of a bookmark; an empty one gives it back the
    /// name of its folder.
    @objc private func renameBookmark(_ sender: NSMenuItem) {
        guard let bookmark = (sender.representedObject as? BookmarkBox)?.bookmark else { return }
        guard let title = Prompt.text(
            title: L("Rinomina segnalibro"),
            message: L("Il nome con cui %@ compare tra i segnalibri. Lasciato vuoto, torna il nome della cartella.",
                       (bookmark.path as NSString).abbreviatingWithTildeInPath),
            defaultValue: bookmark.title, okTitle: L("Rinomina"))
        else { return }
        // Found again by its folder: the list may have changed meanwhile.
        BookmarkStore.shared.update { list in
            if let index = list.index(of: bookmark.url) { list.rename(at: index, to: title) }
        }
    }

    @objc private func manageBookmarks(_ sender: Any?) {
        SettingsWindowController.shared.show()
        SettingsWindowController.shared.select("bookmarks")
    }

    #if DEBUG
    /// For the scripted checks: the bookmarks menu as text.
    func debugBookmarks() -> String {
        bookmarksMenu().items.map { item in
            item.isSeparatorItem ? "---" : (item.isAlternate ? "⌥ " : item.state == .on ? "✓ " : "  ") + item.title
        }.joined(separator: "\n")
    }

    func debugChooseBookmark(titled title: String) -> Bool {
        guard let item = bookmarksMenu().items.first(where: { $0.title == title }), let action = item.action else {
            return false
        }
        return NSApp.sendAction(action, to: item.target, from: item)
    }
    #endif

    // MARK: - PanelDelegate

    func panelDidBecomeActive(_ panel: PanelViewController) {
        guard panel === current else { return }
        delegate?.paneDidBecomeActive(self)
    }

    func panelCursorDidChange(_ panel: PanelViewController) {
        guard panel === current else { return }
        delegate?.paneCursorDidChange(self)
    }

    func panelWantsSwitch(_ panel: PanelViewController) {
        delegate?.paneWantsSwitch(self)
    }

    func panel(_ panel: PanelViewController, interceptKey event: NSEvent) -> Bool {
        delegate?.pane(self, interceptKey: event) ?? false
    }

    func panel(_ panel: PanelViewController, openArchived item: FileItem) {
        delegate?.pane(self, openArchived: item, in: panel)
    }

    func panel(_ panel: PanelViewController, receivedDrop urls: [URL], into directory: URL, move: Bool) {
        delegate?.pane(self, receivedDrop: urls, into: directory, move: move)
    }

    func panelDidNavigate(_ panel: PanelViewController) {
        if !panel.isShowingResults, !panel.isShowingHistory {
            RecentFolders.shared.add(panel.remote?.url ?? panel.currentURL)
        }
        if let root = rootPath(of: panel.workingDirectory) {
            lastDirectoryByRoot[root] = panel.currentURL
        }
        guard isViewLoaded else { return }
        reloadTabBar()
        if panel === current { updateVolumeSelection() }
        delegate?.paneStateDidChange(self)
    }
}

extension NSPasteboard.PasteboardType {
    /// A tab of Bifora being dragged: its index, as text.
    static let biforaTab = NSPasteboard.PasteboardType("it.santin.bifora.tab")
}

/// The strip of tabs of a pane, with a "+" button at the end. A tab is
/// dragged along it to reorder the tabs, or onto the other pane's to move
/// it there (with Option, to copy it).
final class TabBarView: NSView, NSDraggingSource {
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onNew: (() -> Void)?
    var menuProvider: ((Int) -> NSMenu?)?
    /// A tab dropped here: the bar it comes from, its index there, the
    /// index it goes before, and whether it is copied.
    var onDrop: ((TabBarView, Int, Int, Bool) -> Void)?

    /// The colours of the selected tab, background and text, when the tabs
    /// are joined to the path bar below; nil when they stand alone.
    var attachedColors: (fill: NSColor, text: NSColor)? {
        didSet {
            // The one that goes first, so that they never contradict.
            let (on, off) = attachedColors == nil ? (stackCenter, stackBottom) : (stackBottom, stackCenter)
            off?.isActive = false
            on?.isActive = true
            stackHeight?.constant = attachedColors == nil ? 22 : 25
            stack.arrangedSubviews.forEach { ($0 as? TabItemView)?.refresh() }
        }
    }

    private let stack = NSStackView()
    private var stackCenter: NSLayoutConstraint?
    private var stackBottom: NSLayoutConstraint?
    private var stackHeight: NSLayoutConstraint?
    private let addButton: NSButton
    /// Where a dragged tab would go.
    private let marker = NSBox()

    /// The tab being dragged, while a drag runs.
    private static var dragged: (bar: TabBarView, index: Int)?

    init() {
        let plus = NSImage(systemSymbolName: "plus", accessibilityDescription: L("Nuova scheda")) ?? NSImage()
        addButton = NSButton(image: plus, target: nil, action: nil)
        super.init(frame: .zero)

        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 2
        stack.alignment = .bottom
        stack.translatesAutoresizingMaskIntoConstraints = false

        addButton.translatesAutoresizingMaskIntoConstraints = false
        addButton.isBordered = false
        addButton.refusesFirstResponder = true
        addButton.toolTip = L("Nuova scheda (⌘T)")
        addButton.target = self
        addButton.action = #selector(addClicked(_:))
        addButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        addButton.contentTintColor = .secondaryLabelColor

        marker.boxType = .custom
        marker.borderWidth = 0
        marker.fillColor = .controlAccentColor
        marker.isHidden = true

        addSubview(stack)
        addSubview(addButton)
        addSubview(marker)
        registerForDraggedTypes([.biforaTab])
        let stackCenter = stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        let stackHeight = stack.heightAnchor.constraint(equalToConstant: 22)
        self.stackCenter = stackCenter
        self.stackHeight = stackHeight
        stackBottom = stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackCenter,
            stackHeight,
            addButton.leadingAnchor.constraint(equalTo: stack.trailingAnchor, constant: 4),
            addButton.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            addButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            addButton.widthAnchor.constraint(equalToConstant: 22),
            addButton.heightAnchor.constraint(equalToConstant: 22),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func reload(tabs: [(title: String, tooltip: String)], selected: Int) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, tab) in tabs.enumerated() {
            let item = TabItemView(
                index: index, title: tab.title, tooltip: tab.tooltip,
                selected: index == selected, closable: tabs.count > 1, bar: self)
            stack.addArrangedSubview(item)
        }
    }

    @objc private func addClicked(_ sender: Any?) {
        onNew?()
    }

    #if DEBUG
    var debugLabels: [String] {
        stack.arrangedSubviews.compactMap { item in
            guard let label = item.subviews.compactMap({ $0 as? NSTextField }).first else { return nil }
            return "\(label.stringValue) (\(item.toolTip ?? ""))"
        }
    }
    #endif

    // MARK: - Dragging a tab

    /// A press on a tab: it is selected at once; if the mouse then moves,
    /// the tab is dragged.
    fileprivate func press(_ index: Int, with event: NSEvent) {
        onSelect?(index)
        guard let window else { return }
        let start = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { return }
            let point = next.locationInWindow
            if hypot(point.x - start.x, point.y - start.y) >= 4 {
                beginDrag(index, with: next)
                return
            }
        }
    }

    private func beginDrag(_ index: Int, with event: NSEvent) {
        guard stack.arrangedSubviews.indices.contains(index) else { return }
        let tab = stack.arrangedSubviews[index]
        let item = NSPasteboardItem()
        item.setString(String(index), forType: .biforaTab)
        let dragging = NSDraggingItem(pasteboardWriter: item)
        let frame = convert(tab.bounds, from: tab)
        var picture = NSImage(size: tab.bounds.size)
        if let rep = tab.bitmapImageRepForCachingDisplay(in: tab.bounds) {
            tab.cacheDisplay(in: tab.bounds, to: rep)
            picture = NSImage(size: tab.bounds.size)
            picture.addRepresentation(rep)
        }
        dragging.setDraggingFrame(frame, contents: picture)
        Self.dragged = (self, index)
        beginDraggingSession(with: [dragging], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        Self.dragged = nil
    }

    /// The index a tab dropped at `point` goes before.
    func insertionIndex(at point: NSPoint) -> Int {
        let tabs = stack.arrangedSubviews
        for (index, tab) in tabs.enumerated() where point.x < convert(tab.bounds, from: tab).midX {
            return index
        }
        return tabs.count
    }

    private func operation(for info: NSDraggingInfo) -> NSDragOperation {
        guard let dragged = Self.dragged else { return [] }
        // To the other pane: moved, or copied with Option.
        if dragged.bar !== self, NSEvent.modifierFlags.contains(.option) { return .copy }
        return .move
    }

    private func showMarker(at position: Int) {
        let tabs = stack.arrangedSubviews
        let x: CGFloat
        if tabs.isEmpty {
            x = 0
        } else if position < tabs.count {
            x = convert(tabs[position].bounds, from: tabs[position]).minX - 1.5
        } else {
            x = convert(tabs[tabs.count - 1].bounds, from: tabs[tabs.count - 1]).maxX + 0.5
        }
        marker.frame = NSRect(x: max(0, x), y: (bounds.height - 20) / 2, width: 2, height: 20)
        marker.isHidden = false
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = operation(for: sender)
        if operation.isEmpty {
            marker.isHidden = true
        } else {
            showMarker(at: insertionIndex(at: convert(sender.draggingLocation, from: nil)))
        }
        return operation
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        marker.isHidden = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        marker.isHidden = true
        guard let dragged = Self.dragged else { return false }
        let position = insertionIndex(at: convert(sender.draggingLocation, from: nil))
        drop(from: dragged.bar, index: dragged.index, at: position, copy: operation(for: sender) == .copy)
        return true
    }

    func drop(from bar: TabBarView, index: Int, at position: Int, copy: Bool) {
        onDrop?(bar, index, position, copy)
    }
}

private final class TabItemView: NSView {
    private static let preferredWidth: CGFloat = 170

    private let index: Int
    private let isSelected: Bool
    private weak var bar: TabBarView?
    private var closeButton: NSButton?
    private let label: NSTextField
    private var height: NSLayoutConstraint?

    init(index: Int, title: String, tooltip: String, selected: Bool, closable: Bool, bar: TabBarView) {
        self.index = index
        self.isSelected = selected
        self.bar = bar
        label = ElasticLabel(labelWithString: title)
        super.init(frame: .zero)
        clipsToBounds = true
        toolTip = tooltip

        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 11.5, weight: selected ? .semibold : .regular)
        label.lineBreakMode = .byTruncatingTail
        label.alignment = .center
        addSubview(label)

        // Tabs are as wide as `preferredWidth` when there is room and shrink
        // together when there is not; the priority is below the split view's
        // (250) so that many tabs do not move the divider.
        let preferred = widthAnchor.constraint(equalToConstant: Self.preferredWidth)
        preferred.priority = NSLayoutConstraint.Priority(40)
        let height = heightAnchor.constraint(equalToConstant: 22)
        self.height = height
        var constraints = [
            preferred,
            height,
            widthAnchor.constraint(lessThanOrEqualToConstant: Self.preferredWidth),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ]
        if closable {
            let image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Chiudi scheda")) ?? NSImage()
            let button = NSButton(image: image, target: self, action: #selector(closeClicked(_:)))
            button.translatesAutoresizingMaskIntoConstraints = false
            button.isBordered = false
            button.refusesFirstResponder = true
            button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8, weight: .bold)
            button.toolTip = L("Chiudi scheda (⌘W)")
            addSubview(button)
            closeButton = button
            constraints += [
                button.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 2),
                button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
                button.centerYAnchor.constraint(equalTo: centerYAnchor),
                button.widthAnchor.constraint(equalToConstant: 14),
                button.heightAnchor.constraint(equalToConstant: 14),
            ]
        } else {
            constraints.append(label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8))
        }
        NSLayoutConstraint.activate(constraints)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shape and colours, for a tab that stands alone or is joined to the
    /// path bar.
    func refresh() {
        let attached = bar?.attachedColors
        height?.constant = attached == nil || !isSelected ? 22 : 25
        label.textColor = isSelected ? attached?.text ?? .labelColor : .secondaryLabelColor
        closeButton?.contentTintColor = isSelected ? attached?.text ?? .secondaryLabelColor : .secondaryLabelColor
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        var shape = bounds
        let color: NSColor = if let attached = bar?.attachedColors {
            isSelected ? attached.fill : .labelColor.withAlphaComponent(0.05)
        } else {
            isSelected ? .quaternaryLabelColor : .clear
        }
        // Joined to the path bar, the lower corners fall outside and are cut.
        if bar?.attachedColors != nil {
            shape.origin.y -= 5
            shape.size.height += 5
        }
        color.setFill()
        NSBezierPath(roundedRect: shape, xRadius: 5, yRadius: 5).fill()
    }

    /// The whole tab is one click target, except for its close button.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if let closeButton, hit === closeButton || hit.isDescendant(of: closeButton) { return hit }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        bar?.press(index, with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        bar?.onClose?(index)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        bar?.menuProvider?(index)
    }

    @objc private func closeClicked(_ sender: Any?) {
        bar?.onClose?(index)
    }
}

extension PaneController: NSMenuDelegate {
    /// A server of the network is pointed at: read its shares.
    func menuWillOpen(_ menu: NSMenu) {
        guard let server = NetworkBrowser.shared.servers.first(where: { $0.name == menu.title }) else { return }
        NetworkBrowser.shared.readShares(of: server)
    }
}
