import AppKit
import BiforaCore

/// The menu of Bifora's icon in the Dock: what is going on (operations in
/// the background, the repository of the active panel), what can be
/// opened (another Bifora, a tab on either side, the folder of the Finder)
/// and where to go (recent folders, bookmarks, places, a typed path). Every
/// choice brings Bifora forward; folders open in the active panel, with
/// Option in the other one.
@MainActor
final class DockMenu: NSObject {
    static let shared = DockMenu()

    private var window: MainWindowController? {
        (NSApp.delegate as? AppDelegate)?.mainWindow
    }

    func build() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        // Ready for the next time: `docker ps` may take a moment.
        DockerContainers.shared.refresh()

        let news = happenings() + KubePortForwards.shared.menuItems()
        if !news.isEmpty {
            menu.addItem(.sectionHeader(title: L("Cosa succede")))
            news.forEach(menu.addItem)
            menu.addItem(.separator())
        }

        menu.addItem(.sectionHeader(title: L("Apri")))
        menu.addItem(item(L("Nuova finestra di Bifora"), #selector(newInstance(_:))))
        menu.addItem(item(L("Nuova scheda a sinistra"), #selector(newTab(_:)), tag: 0))
        menu.addItem(item(L("Nuova scheda a destra"), #selector(newTab(_:)), tag: 1))
        menu.addItem(item(L("Cartella del Finder in primo piano"), #selector(openFinderFolder(_:))))
        menu.addItem(.separator())

        menu.addItem(.sectionHeader(title: L("Vai a")))
        menu.addItem(submenu(L("Cartelle recenti"), recentFolders()))
        menu.addItem(submenu(L("Segnalibri"), bookmarks()))
        menu.addItem(submenu(L("Posizioni"), places()))
        menu.addItem(item(L("Vai alla cartella…"), #selector(goToFolder(_:))))
        return menu
    }

    // MARK: - Building

    private func item(_ title: String, _ action: Selector?, tag: Int = 0, url: URL? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.tag = tag
        item.representedObject = url
        item.isEnabled = action != nil
        return item
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        if items.isEmpty {
            let none = NSMenuItem(title: L("Nessuna"), action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        items.forEach(menu.addItem)
        holder.submenu = menu
        return holder
    }

    /// A folder: in the active panel, with Option in the other one.
    private func folder(_ title: String, _ url: URL) -> [NSMenuItem] {
        let here = item(title, #selector(go(_:)), url: url)
        let there = item(L("%@ nell'altro pannello", title), #selector(goOther(_:)), url: url)
        there.isAlternate = true
        there.keyEquivalentModifierMask = .option
        return [here, there]
    }

    /// The operations running in the background, and the repository of the
    /// active panel.
    private func happenings() -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        for operation in OperationsPanel.shared.operations {
            let percent = operation.fraction.map { " \(Int(($0 * 100).rounded()))%" } ?? ""
            let name = operation.name.trimmingCharacters(in: .whitespaces)
            let title = operation.title + percent + (name.isEmpty ? "" : " — " + name)
            items.append(item(title, #selector(showOperations(_:))))
        }
        if let window, let status = window.active.gitStatus {
            items.append(item(Self.describe(status), #selector(showGitStatus(_:))))
        }
        return items
    }

    /// `Git: main · 3 changes · ↑2 ↓1`, or `clean`.
    static func describe(_ status: GitStatus) -> String {
        var parts = ["Git: " + (status.branch ?? status.commit.map { String($0.prefix(7)) } ?? "—")]
        let changes = status.changeCount
        parts.append(changes == 0 ? L("nessuna modifica") : changes == 1 ? L("1 modifica") : L("%d modifiche", changes))
        var sync: [String] = []
        if status.ahead > 0 { sync.append("↑\(status.ahead)") }
        if status.behind > 0 { sync.append("↓\(status.behind)") }
        if !sync.isEmpty { parts.append(sync.joined(separator: " ")) }
        return parts.joined(separator: " · ")
    }

    private func recentFolders() -> [NSMenuItem] {
        RecentFolders.shared.entries.prefix(10).flatMap { entry -> [NSMenuItem] in
            guard let url = FolderHistory.url(of: entry) else { return [] }
            let title = url.isFileURL ? (entry as NSString).abbreviatingWithTildeInPath
                : RemoteLocation(url: url)?.displayAddress ?? (entry.removingPercentEncoding ?? entry)
            return folder(title, url)
        }
    }

    private func bookmarks() -> [NSMenuItem] {
        BookmarkStore.shared.list.items.flatMap { folder($0.title, URL(fileURLWithPath: $0.path)) }
    }

    /// Favourite folders, the disks, the SFTP servers used lately and the
    /// containers running.
    private func places() -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        let fm = FileManager.default
        let favourites: [(String, URL?)] = [
            (L("Inizio"), fm.homeDirectoryForCurrentUser),
            (L("Scrivania"), fm.urls(for: .desktopDirectory, in: .userDomainMask).first),
            (L("Documenti"), fm.urls(for: .documentDirectory, in: .userDomainMask).first),
            (L("Download"), fm.urls(for: .downloadsDirectory, in: .userDomainMask).first),
            (L("Applicazioni"), URL(fileURLWithPath: "/Applications")),
        ]
        for (title, url) in favourites {
            if let url, fm.fileExists(atPath: url.path) { items += folder(title, url) }
        }
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsBrowsableKey]
        let volumes = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        let disks = volumes.compactMap { url -> (String, URL)? in
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.volumeIsBrowsable != false else { return nil }
            return (values?.volumeLocalizedName ?? url.lastPathComponent, url)
        }
        if !disks.isEmpty {
            items.append(.separator())
            for (title, url) in disks { items += folder(title, url) }
        }
        let saved = ServerLibrary.grouped(ServerStore.shared.list).flatMap(\.servers)
        let servers = RemoteSessions.shared.recent.filter { location in !saved.contains { $0.matches(location) } }
        if !saved.isEmpty || !servers.isEmpty {
            items.append(.separator())
            for server in saved { items += folder("SFTP: " + server.title, server.location.url) }
            for server in servers { items += folder("SFTP: " + server.title, server.url) }
        }
        let containers = DockerContainers.shared.isAvailable ? DockerContainers.shared.list : []
        if !containers.isEmpty {
            items.append(.separator())
            for container in containers { items += folder("Docker: " + container.name, container.location.url) }
        }
        return items
    }

    // MARK: - Actions

    /// Bifora in front, its window shown.
    private func bringForward() -> MainWindowController? {
        NSApp.activate(ignoringOtherApps: true)
        window?.showWindow(nil)
        window?.window?.makeKeyAndOrderFront(nil)
        return window
    }

    @objc private func go(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        _ = bringForward()?.active.navigate(to: url)
    }

    @objc private func goOther(_ sender: NSMenuItem) {
        bringForward()?.openURLInOtherPanel(sender)
    }

    @objc private func newTab(_ sender: NSMenuItem) {
        bringForward()?.newTab(on: sender.tag == 0 ? .left : .right)
    }

    @objc private func newInstance(_ sender: Any?) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error {
                DispatchQueue.main.async { Prompt.error(error) }
            }
        }
    }

    @objc private func openFinderFolder(_ sender: Any?) {
        guard let window = bringForward() else { return }
        switch FinderFolder.front() {
        case .success(let url):
            window.openTab(at: url)
        case .failure(let error):
            Prompt.inform(title: L("Nessuna cartella dal Finder"), message: error.localizedDescription)
        }
    }

    @objc private func goToFolder(_ sender: Any?) {
        bringForward()?.goToFolder(sender)
    }

    @objc private func showOperations(_ sender: Any?) {
        _ = bringForward()
        OperationsPanel.shared.show()
    }

    @objc private func showGitStatus(_ sender: Any?) {
        bringForward()?.gitShowStatus(sender)
    }
}

/// The folder of the Finder window in front, asked to the Finder with Apple
/// events (macOS asks the user once to allow it); the Desktop when no
/// Finder window is open.
enum FinderFolder {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static let script = """
        tell application "Finder"
            if (count of Finder windows) is 0 then return POSIX path of (desktop as alias)
            return POSIX path of (target of front Finder window as alias)
        end tell
        """

    @MainActor
    static func front() -> Result<URL, Failure> {
        var error: NSDictionary?
        let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
        if let path = result?.stringValue, path.hasPrefix("/") {
            return .success(URL(fileURLWithPath: path, isDirectory: true))
        }
        let number = error?[NSAppleScript.errorNumber] as? Int
        // -1743: not allowed to control the Finder.
        let message = number == -1743
            ? L("Bifora non ha il permesso di chiedere al Finder la sua cartella: concedilo in Impostazioni di Sistema → Privacy e sicurezza → Automazione.")
            : L("La finestra in primo piano del Finder non mostra una cartella.")
        return .failure(Failure(errorDescription: message))
    }
}
