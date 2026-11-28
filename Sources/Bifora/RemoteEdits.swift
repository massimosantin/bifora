import AppKit
import BiforaCore

/// Files of servers being edited on this Mac (F4): each save of the copy
/// goes back to the server it came from, as long as Bifora is open.
@MainActor
final class RemoteEdits {
    static let shared = RemoteEdits()

    private struct Watched {
        /// The server and the path of the file there.
        let location: RemoteLocation
        /// Made like a new connection for each upload.
        let connection: RemoteFileSystem
        weak var panel: PanelViewController?
        /// The date of the copy when it last matched the server.
        var synced: Date?
        var uploading = false
    }

    private var watched: [URL: Watched] = [:]
    private var timer: Timer?

    /// Where the copy of a file of a server is edited.
    static func cacheURL(for location: RemoteLocation) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("Bifora-edit", isDirectory: true)
            .appendingPathComponent(location.scheme + "-" + location.title.replacingOccurrences(of: "/", with: "-"), isDirectory: true)
            .appendingPathComponent(String(location.path.drop { $0 == "/" }))
    }

    private static func date(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// False when the copy has changes not on the server yet: it is opened
    /// as it is, not read again.
    func needsDownload(_ local: URL) -> Bool {
        guard let entry = watched[local], FileManager.default.fileExists(atPath: local.path) else { return true }
        return !entry.uploading && Self.date(local) == entry.synced
    }

    /// Starts following the saves of `local`, a copy of `location`.
    func watch(_ local: URL, location: RemoteLocation, connection: RemoteFileSystem, panel: PanelViewController?) {
        var entry = watched[local] ?? Watched(location: location, connection: connection, panel: panel)
        entry.panel = panel
        if !entry.uploading, needsDownload(local) || watched[local] == nil { entry.synced = Self.date(local) }
        watched[local] = entry
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { RemoteEdits.shared.check() }
        }
    }

    /// The copies saved since they matched the server, once the editor has
    /// left them alone for a second, go up again.
    private func check() {
        for (local, entry) in watched where !entry.uploading {
            guard let date = Self.date(local), date != entry.synced, Date().timeIntervalSince(date) >= 1 else { continue }
            upload(local, entry: entry, date: date)
        }
    }

    private func upload(_ local: URL, entry: Watched, date: Date) {
        watched[local]?.uploading = true
        let connection = entry.connection.sibling()
        let step = TransferStep(kind: .upload, source: local.path, target: entry.location.path)
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: Error?
            do {
                try RemoteSessions.connect(connection)
                try connection.perform([step]) { _, _ in }
            } catch {
                failure = error
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // A failed upload is not tried again until the next save.
                    RemoteEdits.shared.watched[local]?.uploading = false
                    RemoteEdits.shared.watched[local]?.synced = date
                    let panel = RemoteEdits.shared.watched[local]?.panel
                    if let failure {
                        Prompt.error(failure)
                        return
                    }
                    panel?.showNotice(L("«%@» salvato su %@", local.lastPathComponent, entry.location.title))
                    if panel?.remote.map({ $0.server == entry.location.server && $0.path == entry.location.parent?.path }) == true {
                        panel?.refresh(cursorOn: local.lastPathComponent)
                    }
                    #if DEBUG
                    FileHandle.standardError.write(Data("caricato: \(entry.location.path)\n".utf8))
                    #endif
                }
            }
        }
    }
}
