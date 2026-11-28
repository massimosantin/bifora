import AppKit
import BiforaCore

/// What the window does when a panel shows a folder of an SFTP server:
/// copy and move between the server and this Mac (or two servers), view,
/// open, rename, new folder, delete.
extension MainWindowController {
    /// Commands that need files on this Mac in the active panel.
    static let localOnly: Set<Selector> = [
        #selector(editFile(_:)), #selector(packFiles(_:)), #selector(unpackFiles(_:)), #selector(copyAsContext(_:)),
        #selector(showChecksums(_:)), #selector(multiRename(_:)), #selector(compareFiles(_:)),
        #selector(makeSymbolicLink(_:)), #selector(toggleExecutable(_:)), #selector(revealInFinder(_:)),
        #selector(showPackageContents(_:)), #selector(openFolderInEditor(_:)), #selector(openTerminalHere(_:)),
        #selector(launchAgent(_:)), #selector(findFiles(_:)), #selector(searchInFiles(_:)), #selector(quickOpen(_:)),
        #selector(compareDirectories(_:)), #selector(synchronizeDirectories(_:)), #selector(addBookmark(_:)),
        #selector(paste(_:)), #selector(copy(_:)), #selector(gitStage(_:)), #selector(gitUnstage(_:)),
        #selector(gitStageAll(_:)), #selector(gitCommit(_:)), #selector(gitDiff(_:)), #selector(gitShowChanges(_:)),
        #selector(gitHistory(_:)), #selector(gitFetch(_:)), #selector(gitPull(_:)), #selector(gitPush(_:)),
        #selector(gitStashPush(_:)), #selector(gitIgnore(_:)), #selector(gitShowStatus(_:)), #selector(gitInit(_:)),
        #selector(gitClone(_:)),
    ]

    /// Commands that need files on this Mac in the other panel too.
    static let needsLocalOther: Set<Selector> = [
        #selector(makeSymbolicLink(_:)), #selector(compareFiles(_:)), #selector(compareDirectories(_:)),
        #selector(synchronizeDirectories(_:)),
    ]

    /// Go → Connect to SFTP Server (Ctrl+Cmd+K): a server and a folder,
    /// opened in the active panel.
    @objc func connectSFTP(_ sender: Any?) {
        let last = RemoteSessions.shared.recent.first.map { $0.title + ":" + $0.path } ?? ""
        guard let typed = Prompt.text(
            title: L("Connetti a un server SFTP"),
            message: L("Indirizzo, per esempio utente@server:/cartella o sftp://utente@server:2222/cartella. Valgono anche gli host di ~/.ssh/config."),
            defaultValue: last, okTitle: L("Connetti")) else { return }
        guard let location = RemoteLocation.parse(typed) else {
            Prompt.inform(title: L("Indirizzo non valido"), message: L("Scrivi utente@server, utente@server:/cartella o sftp://utente@server/cartella."))
            return
        }
        active.navigate(to: location.url)
    }

    // MARK: - Running

    /// Stops the connections a remote job is using.
    final class RemoteControl: @unchecked Sendable {
        private let lock = NSLock()
        private var connections: [SFTPConnection] = []

        /// A connection of its own to the server of `location`, ready to use.
        func connection(for location: RemoteLocation, like shared: SFTPConnection) throws -> SFTPConnection {
            let connection = SFTPConnection(server: location)
            connection.extraOptions = shared.extraOptions
            lock.withLock { connections.append(connection) }
            try RemoteSessions.connect(connection)
            return connection
        }

        func cancel() {
            lock.withLock { connections }.forEach { $0.cancel() }
        }
    }

    /// Runs remote work in the progress sheet; `work` gets a function that
    /// names the item in progress.
    func runRemote(
        title: String, marks: PanelViewController?,
        work: @escaping @Sendable (RemoteControl, @escaping @Sendable (String) -> Void) throws -> Void,
        completion: @escaping (Error?) -> Void
    ) {
        guard !operationRunning else {
            NSSound.beep()
            return
        }
        let control = RemoteControl()
        let progress = beginOperation(title: title, marks: marks) { control.cancel() }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var failure: Error?
            do {
                try work(control) { name in
                    DispatchQueue.main.async { progress.update(name: name) }
                }
            } catch {
                failure = error
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.endOperation(progress)
                if failure == nil { marks?.clearMarks() }
                completion(failure)
                if let failure, failure as? SFTPError != .cancelled { Prompt.error(failure) }
            }
        }
    }

    private func sharedConnection(_ location: RemoteLocation) -> SFTPConnection {
        RemoteSessions.shared.connection(for: location)
    }

    /// The rows a command acts on: the marked ones, else the one under the cursor.
    private func remoteTargets(_ panel: PanelViewController) -> [FileItem] {
        let marked = panel.markedItems
        return (marked.isEmpty ? panel.cursorItem.map { [$0] } ?? [] : marked).filter { !$0.isParentEntry }
    }

    private func path(of item: FileItem) -> String {
        RemoteLocation(url: item.url)?.path ?? item.url.path
    }

    // MARK: - Copy and move

    func remoteTransfer(move: Bool) {
        let source = active, target = other
        let items = remoteTargets(source)
        guard !items.isEmpty, source.archive == nil, !source.isShowingHistory,
              target.archive == nil, !target.isShowingHistory, !target.isShowingResults else {
            NSSound.beep()
            return
        }
        let destination = target.remote.map { $0.title + ":" + $0.path } ?? (target.currentURL.path as NSString).abbreviatingWithTildeInPath
        let existing = Set(target.items.map(\.name))
        let clashes = items.map(\.name).filter(existing.contains)
        var message = L("In %@.", destination)
        if !clashes.isEmpty {
            message += "\n\n" + L("Ci sono già e vengono sostituiti: %@.", clashes.prefix(8).joined(separator: ", "))
        }
        if source.remote == nil, Preferences.shared.protectsSecrets,
           SecretsWarning.ask(SecretsWarning.find(items.map(\.url)), before: L("mandarli sul server"), offersExclude: false) == .cancel {
            return
        }
        guard Prompt.confirm(
            title: move ? L("Spostare %@?", describeItems(items)) : L("Copiare %@?", describeItems(items)),
            message: message, okTitle: move ? L("Sposta") : L("Copia"), scriptable: true) else { return }

        let from = source.remote, to = target.remote
        let fromShared = from.map(sharedConnection), toShared = to.map(sharedConnection)
        let localSources = items.map(\.url)
        let remoteSources = items.map { (path(of: $0), $0.isDirectory) }
        let localDestination = target.currentURL
        runRemote(title: move ? L("Spostamento in corso") : L("Copia in corso"), marks: source) { control, onItem in
            switch (from, to) {
            case (let from?, nil):
                let connection = try control.connection(for: from, like: fromShared!)
                try connection.download(remoteSources.map(\.0), to: localDestination, onItem: onItem)
                if move { try connection.remove(remoteSources.map { (path: $0.0, isDirectory: $0.1) }) }
            case (nil, let to?):
                let connection = try control.connection(for: to, like: toShared!)
                try connection.upload(localSources, to: to.path, onItem: onItem)
                if move {
                    for url in localSources { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
                }
            case (let from?, let to?):
                let reader = try control.connection(for: from, like: fromShared!)
                if move, from.server == to.server {
                    // On the same server a move is a rename.
                    try reader.run(remoteSources.map { source in
                        onItem((source.0 as NSString).lastPathComponent)
                        return SFTPCommand.rename(source.0, to.child((source.0 as NSString).lastPathComponent).path)
                    })
                    return
                }
                // Between servers, through a folder of this Mac.
                let staging = FileManager.default.temporaryDirectory.appendingPathComponent("Bifora-sftp-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: staging) }
                try reader.download(remoteSources.map(\.0), to: staging, onItem: onItem)
                let writer = try control.connection(for: to, like: toShared!)
                let staged = remoteSources.map { staging.appendingPathComponent(($0.0 as NSString).lastPathComponent) }
                try writer.upload(staged, to: to.path, onItem: onItem)
                if move { try reader.remove(remoteSources.map { (path: $0.0, isDirectory: $0.1) }) }
            case (nil, nil):
                break
            }
        } completion: { _ in
            source.refresh()
            target.refresh()
        }
    }

    private func describeItems(_ items: [FileItem]) -> String {
        items.count == 1 ? "«\(items[0].name)»" : L("%d elementi", items.count)
    }

    // MARK: - Files on the server

    /// Where a remote file is copied to be viewed or opened.
    private func cacheURL(for item: FileItem) -> URL? {
        guard let location = RemoteLocation(url: item.url) else { return nil }
        let folder = location.title.replacingOccurrences(of: "/", with: "-")
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("Bifora-remote", isDirectory: true)
            .appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent(String(location.path.drop { $0 == "/" }))
    }

    /// Copies the file under the cursor to this Mac, then hands it on.
    private func fetchRemoteFile(_ then: @escaping (FileItem, URL) -> Void) {
        let panel = active
        guard let location = panel.remote, let item = panel.cursorItem, !item.isParentEntry, !item.isDirectory,
              let local = cacheURL(for: item) else {
            NSSound.beep()
            return
        }
        let shared = sharedConnection(location)
        let remotePath = path(of: item)
        runRemote(title: L("Lettura dal server"), marks: nil) { control, onItem in
            try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: local)
            let connection = try control.connection(for: location, like: shared)
            try connection.download([remotePath], to: local.deletingLastPathComponent(), onItem: onItem)
        } completion: { error in
            if error == nil { then(item, local) }
        }
    }

    /// Return on a file of a server: a copy is opened as a document.
    @objc func openRemoteFile(_ sender: Any?) {
        fetchRemoteFile { _, local in NSWorkspace.shared.open(local) }
    }

    /// F3 on a server: Bifora's viewer for text, the application of the
    /// file for pictures, documents and media.
    func remoteView(inBifora: Bool = false) {
        fetchRemoteFile { item, local in
            if inBifora || !Self.readsBetterInQuickLook(item.name) {
                ViewerWindowController.show(local, displayPath: item.url.absoluteString.removingPercentEncoding ?? item.url.absoluteString)
            } else {
                NSWorkspace.shared.open(local)
            }
        }
    }

    func remoteNewFolder() {
        guard let location = active.remote,
              let name = Prompt.text(title: L("Nuova cartella"), message: L("Nome della cartella:"),
                                     defaultValue: L("Nuova cartella"), okTitle: L("Crea"))?
                .trimmingCharacters(in: .whitespaces), !name.isEmpty, !name.contains("/") else { return }
        let shared = sharedConnection(location)
        let panel = active
        runRemote(title: L("Nuova cartella"), marks: nil) { control, _ in
            try control.connection(for: location, like: shared).run([SFTPCommand.makeDirectory(location.child(name).path)])
        } completion: { error in
            if error == nil { panel.refresh(cursorOn: name) }
        }
    }

    func remoteRename() {
        let panel = active
        guard let location = panel.remote, let item = panel.cursorItem, !item.isParentEntry,
              let name = Prompt.text(title: L("Rinomina"), message: L("Nuovo nome:"), defaultValue: item.name,
                                     okTitle: L("Rinomina"), selectBaseName: true)?
                .trimmingCharacters(in: .whitespaces), !name.isEmpty, !name.contains("/"), name != item.name else { return }
        let shared = sharedConnection(location)
        let from = path(of: item)
        runRemote(title: L("Rinomina"), marks: nil) { control, _ in
            try control.connection(for: location, like: shared).run([SFTPCommand.rename(from, location.child(name).path)])
        } completion: { error in
            if error == nil { panel.refresh(cursorOn: name) }
        }
    }

    func remoteDelete() {
        let panel = active
        let items = remoteTargets(panel)
        guard let location = panel.remote, !items.isEmpty else {
            NSSound.beep()
            return
        }
        guard Prompt.confirm(
            title: L("Eliminare definitivamente %@ dal server?", describeItems(items)),
            message: L("Su un server non c'è il Cestino.") + "\n\n" + L("L'operazione non può essere annullata."),
            okTitle: L("Elimina"), destructive: true, scriptable: true) else { return }
        let shared = sharedConnection(location)
        let targets = items.map { (path: path(of: $0), isDirectory: $0.isDirectory) }
        runRemote(title: L("Eliminazione in corso"), marks: panel) { control, onItem in
            try control.connection(for: location, like: shared).remove(targets, onItem: onItem)
        } completion: { _ in
            panel.refresh()
        }
    }
}
