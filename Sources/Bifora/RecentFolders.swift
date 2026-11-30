import AppKit
import BiforaCore

/// The folders visited lately, kept between launches: Go → Recent Folders
/// (Option+Down) and the menu of the path above a panel.
@MainActor
final class RecentFolders: NSObject {
    static let shared = RecentFolders()
    private static let key = "recentFolders"

    private var history = FolderHistory(entries: UserDefaults.standard.stringArray(forKey: RecentFolders.key) ?? [])

    var entries: [String] { history.entries }

    func add(_ url: URL) {
        let before = history
        history.add(url)
        if history != before { UserDefaults.standard.set(history.entries, forKey: Self.key) }
    }

    /// The folders, the one shown ticked; a choice goes there in the
    /// active panel, with Option in the other one.
    func menu(current: URL?) -> NSMenu {
        let menu = NSMenu()
        let here = current.map(FolderHistory.entry(for:))
        for entry in history.entries {
            guard let url = FolderHistory.url(of: entry) else { continue }
            let title = url.isFileURL ? (entry as NSString).abbreviatingWithTildeInPath
                : RemoteLocation(url: url)?.displayAddress ?? (entry.removingPercentEncoding ?? entry)
            let item = NSMenuItem(title: title, action: #selector(MainWindowController.openRecentFolder(_:)), keyEquivalent: "")
            item.representedObject = url
            item.state = entry == here ? .on : .off
            let exists = url.isFileURL && FileManager.default.fileExists(atPath: url.path)
            let icon = exists ? NSWorkspace.shared.icon(forFile: url.path)
                : NSImage(systemSymbolName: url.isFileURL ? "folder" : "externaldrive.connected.to.line.below", accessibilityDescription: nil) ?? NSImage()
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
            let other = NSMenuItem(title: L("%@ nell'altro pannello", title), action: #selector(MainWindowController.openURLInOtherPanel(_:)), keyEquivalent: "")
            other.representedObject = url
            other.image = icon
            other.isAlternate = true
            other.keyEquivalentModifierMask = .option
            menu.addItem(other)
        }
        if history.entries.isEmpty {
            menu.addItem(NSMenuItem(title: L("Nessuna cartella recente"), action: nil, keyEquivalent: ""))
        } else {
            menu.addItem(.separator())
            let clear = NSMenuItem(title: L("Svuota l'elenco"), action: #selector(clearList(_:)), keyEquivalent: "")
            clear.target = self
            menu.addItem(clear)
        }
        return menu
    }

    @objc private func clearList(_ sender: Any?) {
        history.clear()
        UserDefaults.standard.removeObject(forKey: Self.key)
    }
}

extension MainWindowController {
    /// Go → Recent Folders (Option+Down).
    @objc func showRecentFolders(_ sender: Any?) {
        showRecentFoldersMenu()
    }

    @objc func openRecentFolder(_ sender: Any?) {
        guard let url = (sender as? NSMenuItem)?.representedObject as? URL else { return }
        _ = active.navigate(to: url)
    }
}
