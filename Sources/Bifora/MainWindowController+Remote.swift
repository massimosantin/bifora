import AppKit
import BiforaCore

/// What the window does when a panel shows a folder of an SFTP server:
/// copy and move between the server and this Mac (or two servers), view,
/// open, rename, new folder, delete.
extension MainWindowController {
    /// Commands that need files on this Mac in the active panel.
    static let localOnly: Set<Selector> = [
        #selector(packFiles(_:)), #selector(packFilesWithPassword(_:)), #selector(unpackFiles(_:)), #selector(copyAsContext(_:)),
        #selector(showChecksums(_:)), #selector(multiRename(_:)), #selector(compareFiles(_:)),
        #selector(makeSymbolicLink(_:)), #selector(toggleExecutable(_:)), #selector(revealInFinder(_:)),
        #selector(openFolderInEditor(_:)),
        #selector(launchAgent(_:)), #selector(findFiles(_:)), #selector(searchInFiles(_:)), #selector(quickOpen(_:)),
        #selector(compareDirectories(_:)), #selector(synchronizeDirectories(_:)), #selector(addBookmark(_:)),
        #selector(paste(_:)), #selector(copy(_:)), #selector(gitStage(_:)), #selector(gitUnstage(_:)),
        #selector(gitStageAll(_:)), #selector(gitDiscard(_:)), #selector(gitContinue(_:)), #selector(gitAbort(_:)),
        #selector(gitUntrack(_:)), #selector(gitBranchFromCommit(_:)), #selector(gitTagCommit(_:)),
        #selector(gitCherryPick(_:)), #selector(gitRevert(_:)), #selector(gitStashChosen(_:)),
        #selector(gitBlame(_:)), #selector(gitOpenOnSite(_:)),
        #selector(gitCommit(_:)), #selector(gitDiff(_:)), #selector(gitShowChanges(_:)),
        #selector(gitHistory(_:)), #selector(gitCompareWithRef(_:)), #selector(gitResolveConflict(_:)), #selector(gitFetch(_:)), #selector(gitPull(_:)), #selector(gitPush(_:)),
        #selector(gitStashPush(_:)), #selector(gitIgnore(_:)), #selector(gitShowStatus(_:)), #selector(gitInit(_:)),
        #selector(gitClone(_:)), #selector(calculateFolderSizes(_:)), #selector(showDiskUsage(_:)),
        #selector(cleanUpBuildFolders(_:)), #selector(runProjectCommand(_:)),
        #selector(runUserCommand(_:)), #selector(newFile(_:)), #selector(openWithApplication(_:)),
        #selector(openWithOtherApplication(_:)), #selector(revealFolder(_:)), #selector(computeFolderSize(_:)),
        #selector(changeAttributes(_:)),
    ]

    /// Commands that need files on this Mac in the other panel too.
    static let needsLocalOther: Set<Selector> = [
        #selector(makeSymbolicLink(_:)), #selector(compareFiles(_:)), #selector(compareDirectories(_:)),
        #selector(synchronizeDirectories(_:)),
    ]

    /// Go → Connect to SFTP Server (Ctrl+Cmd+K): a server and a folder,
    /// opened in the active panel.
    @objc func connectSFTP(_ sender: Any?) {
        #if DEBUG
        // The scripted checks of before: an address from BIFORA_ANSWERS.
        if let typed = DebugScript.nextAnswer(defaultValue: ""), !typed.isEmpty {
            if let location = RemoteLocation.parse(typed) { active.navigate(to: location.url) }
            return
        }
        #endif
        ServersWindowController.shared.show { [weak self] location, other in
            guard let self else { return }
            (other ? self.other : self.active).navigate(to: location.url)
        }
    }

    /// Go → Open a Kubernetes Pod: a context, a pod, a container and a
    /// folder, in a sheet; the answer of a scripted check is an address.
    @objc func openPod(_ sender: Any?) {
        #if DEBUG
        if let typed = DebugScript.nextAnswer(defaultValue: ""), !typed.isEmpty {
            if let url = URL(string: typed), let location = RemoteLocation(url: url) { active.navigate(to: location.url) }
            return
        }
        #endif
        guard let window else { return }
        let panel = active
        let cluster = KubernetesCluster.shared
        let present = { [weak self] in
            let chooser = PodChooser { location in panel.navigate(to: location.url) }
            self?.podChooser = chooser
            chooser.begin(on: window)
        }
        if cluster.hasRead { present() } else { cluster.refresh(then: present) }
    }

    /// Go → Open a Docker Container: one of those running, and a folder
    /// in it (its working folder when none is given).
    @objc func openContainer(_ sender: Any?) {
        let containers = DockerContainers.shared
        guard containers.isAvailable else {
            Prompt.inform(title: L("Docker non trovato"),
                          message: L("Bifora usa il comando docker, o podman, installato da Docker Desktop, OrbStack, Rancher Desktop, Podman o Homebrew."))
            return
        }
        let panel = active
        containers.refresh { [weak self] in
            guard self != nil else { return }
            guard !containers.list.isEmpty else {
                Prompt.inform(title: L("Nessun contenitore in esecuzione"),
                              message: containers.problem ?? L("Avvia un contenitore, poi riprova."))
                return
            }
            #if DEBUG
            if let scripted = DebugScript.nextAnswer(defaultValue: "") {
                if let location = RemoteLocation.parse(scripted.contains("://") ? scripted : "docker://" + scripted) {
                    panel.navigate(to: location.url)
                }
                return
            }
            #endif
            let alert = NSAlert()
            alert.messageText = L("Apri un contenitore")
            alert.informativeText = L("I file del contenitore si sfogliano, si copiano e si modificano come quelli di un server SFTP.")
            let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 26), pullsDown: false)
            for container in containers.list {
                popup.addItem(withTitle: container.name)
                popup.lastItem?.toolTip = container.image + " — " + container.status
            }
            let folder = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
            folder.placeholderString = L("Cartella (vuoto: quella di lavoro)")
            // In a stack a field has no width of its own: it is given one.
            popup.widthAnchor.constraint(equalToConstant: 320).isActive = true
            folder.widthAnchor.constraint(equalToConstant: 320).isActive = true
            let stack = NSStackView(views: [popup, folder])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.frame = NSRect(x: 0, y: 0, width: 320, height: 58)
            alert.accessoryView = stack
            alert.addButton(withTitle: L("Apri"))
            alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn, let name = popup.titleOfSelectedItem else { return }
            let path = folder.stringValue.trimmingCharacters(in: .whitespaces)
            var location = RemoteLocation(scheme: RemoteLocation.dockerScheme, host: name)
            if path.hasPrefix("/") { location.path = path }
            panel.navigate(to: location.url)
        }
    }

    // MARK: - Running

    /// Stops the connections a remote job is using.
    final class RemoteControl: @unchecked Sendable {
        private let lock = NSLock()
        private var connections: [RemoteFileSystem] = []

        /// A connection of its own to the server of `location`, ready to use.
        func connection(for location: RemoteLocation, like shared: RemoteFileSystem) throws -> RemoteFileSystem {
            let connection = shared.sibling()
            lock.withLock { connections.append(connection) }
            try RemoteSessions.connect(connection)
            return connection
        }

        func cancel() {
            lock.withLock { connections }.forEach { $0.cancel() }
        }
    }

    /// What remote work tells its progress sheet.
    struct RemoteReport: Sendable {
        let progress: @Sendable (FileOperation.Progress) -> Void

        /// The item in hand, when the amount of work is not known.
        func name(_ name: String) { progress(FileOperation.Progress(fraction: nil, currentName: name)) }

        /// The item in hand and how far the whole job has got.
        func step(_ name: String, _ fraction: Double) { progress(FileOperation.Progress(fraction: fraction, currentName: name)) }
    }

    /// Runs remote work in the progress sheet.
    func runRemote(
        title: String, marks: PanelViewController?,
        work: @escaping @Sendable (RemoteControl, RemoteReport) throws -> Void,
        completion: @escaping (Error?) -> Void
    ) {
        guard !operationRunning else {
            NSSound.beep()
            return
        }
        let control = RemoteControl()
        let progress = beginOperation(title: title, marks: marks) { control.cancel() }
        let report = RemoteReport { update in
            DispatchQueue.main.async { progress.update(update) }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var failure: Error?
            do {
                try work(control, report)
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

    private func sharedConnection(_ location: RemoteLocation) -> RemoteFileSystem {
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

    /// Places a copy could not fill, gathered while it runs.
    private final class Blocked: @unchecked Sendable {
        private let lock = NSLock()
        private var places: [String] = []
        func add(_ more: [String]) { lock.withLock { places += more } }
        var all: [String] { lock.withLock { places } }
    }

    /// What was answered "for all" in the conflicts of one copy.
    private final class ConflictMemory: @unchecked Sendable {
        var always: Bool?
    }

    /// Asks, from the thread of the copy, whether a file that is there
    /// already is replaced; `place` names its folder. Throws to cancel.
    private nonisolated static func decide(
        _ step: TransferStep, _ found: FileFacts, memory: ConflictMemory, place: @escaping @Sendable (String) -> String
    ) throws -> Bool {
        if let always = memory.always { return always }
        let folder = place((step.target as NSString).deletingLastPathComponent)
        let choice = DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                Prompt.conflict(name: step.name, folder: folder, existing: Prompt.describe(found), incoming: Prompt.describe(step.facts))
            }
        }
        switch choice {
        case .overwrite: return true
        case .skip: return false
        case .overwriteAll:
            memory.always = true
            return true
        case .skipAll:
            memory.always = false
            return false
        case .cancel: throw SFTPError.cancelled
        }
    }

    /// The steps that copy items of a server, folders with all they hold.
    private nonisolated static func downloadPlan(
        _ items: [RemoteTreeEntry], connection: RemoteFileSystem, into folder: URL, report: RemoteReport
    ) throws -> [TransferStep] {
        var trees: [String: [RemoteTreeEntry]] = [:]
        for item in items where item.isDirectory {
            report.name(item.relative)
            trees[item.path] = try connection.tree(item.path)
        }
        return SFTPTransfer.downloadSteps(items, trees: trees, into: folder)
    }

    /// After a move from this Mac: an item all copied goes to the Trash
    /// whole; of one with files left behind, only the files that were copied.
    private nonisolated static func trashSources(_ urls: [URL], into folder: String, plan: [TransferStep], copied: [TransferStep]) throws {
        let done = Set(copied.map(\.target))
        for url in urls {
            let top = folder.hasSuffix("/") ? folder + url.lastPathComponent : folder + "/" + url.lastPathComponent
            let inside = plan.filter { $0.target == top || $0.target.hasPrefix(top + "/") }
            if inside.allSatisfy({ done.contains($0.target) }) {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                continue
            }
            // A link goes or stays, whole: the files it leads to are elsewhere.
            if LinkedFolder.real(url) != url { continue }
            for step in inside where step.copiesFile && done.contains(step.target) {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: step.source), resultingItemURL: nil)
            }
            // The folders emptied by that go too, deepest first.
            let folders = inside.filter { !$0.copiesFile && done.contains($0.target) }.map(\.source)
                .sorted { $0.split(separator: "/").count > $1.split(separator: "/").count }
            for folder in folders where (try? FileManager.default.contentsOfDirectory(atPath: folder))?.isEmpty == true {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: folder), resultingItemURL: nil)
            }
        }
    }

    /// F5 and F6 with a server on one side or both: the plan is made file
    /// by file, each file already there is asked about before anything is
    /// copied, and the progress follows the files.
    func remoteTransfer(move: Bool) {
        let source = active, target = other
        let items = remoteTargets(source)
        guard !items.isEmpty, source.archive == nil, !source.isShowingHistory,
              target.archive == nil, !target.isShowingHistory, !target.isShowingResults else {
            NSSound.beep()
            return
        }
        let destination = target.remote.map { $0.title + ":" + $0.path } ?? (target.currentURL.path as NSString).abbreviatingWithTildeInPath
        if source.remote == nil, Preferences.shared.protectsSecrets,
           SecretsWarning.ask(SecretsWarning.find(items.map(\.url)), before: L("mandarli sul server"), offersExclude: false) == .cancel {
            return
        }
        guard Prompt.confirm(
            title: move ? L("Spostare %@?", describeItems(items)) : L("Copiare %@?", describeItems(items)),
            message: L("In %@.", destination), okTitle: move ? L("Sposta") : L("Copia"), scriptable: true) else { return }
        // Into a pod of production, or out of one with a move.
        guard ProductionGuard.confirm(move ? L("spostare %@", describeItems(items)) : L("copiare %@", describeItems(items)),
                                      in: target.remote) else { return }
        if move, !ProductionGuard.confirm(L("togliere %@ da lì", describeItems(items)), in: source.remote) { return }

        let from = source.remote, to = target.remote
        let fromShared = from.map(sharedConnection), toShared = to.map(sharedConnection)
        let picked = items.map {
            RemoteTreeEntry(path: path(of: $0), relative: $0.name, isDirectory: $0.isDirectory, size: $0.size, modified: $0.modified)
        }
        let localSources = items.map(\.url)
        let localDestination = target.currentURL
        let blocked = Blocked()
        let memory = ConflictMemory()
        let place: @Sendable (String) -> String = { folder in
            to.map { $0.title + ":" + folder } ?? (folder as NSString).abbreviatingWithTildeInPath
        }
        let decide: (TransferStep, FileFacts) throws -> Bool = { try Self.decide($0, $1, memory: memory, place: place) }
        runRemote(title: move ? L("Spostamento in corso") : L("Copia in corso"), marks: source) { control, report in
            let decide = decide
            switch (from, to) {
            case (let from?, nil):
                let connection = try control.connection(for: from, like: fromShared!)
                let plan = try Self.downloadPlan(picked, connection: connection, into: localDestination, report: report)
                let resolved = try SFTPTransfer.resolve(plan, existing: FileFacts.local, decide: decide)
                blocked.add(resolved.blocked)
                try connection.perform(resolved.steps) { step, fraction in report.step(step.name, fraction) }
                if move { try connection.removeSources(of: resolved.steps) }
            case (nil, let to?):
                let connection = try control.connection(for: to, like: toShared!)
                let plan = SFTPTransfer.uploadSteps(localSources, into: to.path)
                let found = try connection.existing(in: to.path, names: Set(localSources.map(\.lastPathComponent)))
                let resolved = try SFTPTransfer.resolve(plan, existing: { found[$0] }, decide: decide)
                blocked.add(resolved.blocked)
                try connection.perform(resolved.steps) { step, fraction in report.step(step.name, fraction) }
                if move { try Self.trashSources(localSources, into: to.path, plan: plan, copied: resolved.steps) }
            case (let from?, let to?):
                let reader = try control.connection(for: from, like: fromShared!)
                var rest = picked
                if move, from.server == to.server {
                    // On the same server a move is a rename, unless the
                    // name is taken: then it is copied, file by file.
                    let taken = Set(try reader.list(to.path).map(\.name))
                    let free = picked.filter { !taken.contains($0.relative) }
                    if !free.isEmpty {
                        report.name(free[0].relative)
                        try reader.rename(free.map { ($0.path, to.child($0.relative).path) })
                    }
                    rest = picked.filter { taken.contains($0.relative) }
                    if rest.isEmpty { return }
                }
                // Between servers, through a folder of this Mac.
                let staging = FileManager.default.temporaryDirectory.appendingPathComponent("Bifora-sftp-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: staging) }
                let downloads = try Self.downloadPlan(rest, connection: reader, into: staging, report: report)
                let uploads = SFTPTransfer.uploadSteps(mirroring: downloads, from: staging, into: to.path)
                let writer = try control.connection(for: to, like: toShared!)
                let found = try writer.existing(in: to.path, names: Set(rest.map(\.relative)))
                let resolved = try SFTPTransfer.resolve(uploads, existing: { found[$0] }, decide: decide)
                blocked.add(resolved.blocked)
                let wanted = Set(resolved.steps.map(\.source))
                let needed = downloads.filter { wanted.contains($0.target) }
                try reader.perform(needed) { step, fraction in report.step(step.name, fraction / 2) }
                try writer.perform(resolved.steps) { step, fraction in report.step(step.name, 0.5 + fraction / 2) }
                if move { try reader.removeSources(of: needed) }
            case (nil, nil):
                break
            }
        } completion: { error in
            source.refresh()
            target.refresh()
            let places = blocked.all.map { ($0 as NSString).lastPathComponent }
            if error == nil, !places.isEmpty {
                Prompt.inform(
                    title: L("Alcuni elementi non sono stati copiati"),
                    message: L("Al loro posto c'è una cartella dove andrebbe un file, o un file dove andrebbe una cartella: %@.",
                               places.prefix(8).joined(separator: ", ")))
            }
        }
    }

    private func describeItems(_ items: [FileItem]) -> String {
        items.count == 1 ? "«\(items[0].name)»" : L("%d elementi", items.count)
    }

    // MARK: - Files on the server

    /// Where a remote file is copied to be viewed or opened.
    private func cacheURL(for item: FileItem) -> URL? {
        guard let location = RemoteLocation(url: item.url) else { return nil }
        let folder = location.scheme + "-" + location.title.replacingOccurrences(of: "/", with: "-")
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("Bifora-remote", isDirectory: true)
            .appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent(String(location.path.drop { $0 == "/" }))
    }

    /// Copies the file under the cursor to this Mac (to `place` if given,
    /// else to the cache of the server's files), then hands it on.
    private func fetchRemoteFile(to place: ((FileItem) -> URL?)? = nil, _ then: @escaping (FileItem, URL) -> Void) {
        let panel = active
        guard let location = panel.remote, let item = panel.cursorItem, !item.isParentEntry, !item.isDirectory,
              let local = place.map({ $0(item) }) ?? cacheURL(for: item) else {
            NSSound.beep()
            return
        }
        let shared = sharedConnection(location)
        let remotePath = path(of: item)
        runRemote(title: L("Lettura dal server"), marks: nil) { control, report in
            try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: local)
            let connection = try control.connection(for: location, like: shared)
            try connection.download([remotePath], to: local.deletingLastPathComponent(), onItem: report.name)
        } completion: { error in
            if error == nil { then(item, local) }
        }
    }

    /// Return on a file of a server: a copy is opened as a document.
    @objc func openRemoteFile(_ sender: Any?) {
        fetchRemoteFile { _, local in NSWorkspace.shared.open(local) }
    }

    /// Return on an archive of a server: a copy is taken to this Mac and
    /// entered. ".." at its top goes back to the server's folder, and the
    /// copy is removed once the panel leaves it (see `enterArchiveCopy`).
    /// The copy can only be read: changing it would not change the server.
    @objc func enterRemoteArchive(_ sender: Any?) {
        let panel = active
        let origin = panel.currentURL
        let place = { [archiveCache] (item: FileItem) -> URL? in
            RemoteLocation(url: item.url).map {
                archiveCache.appendingPathComponent("server-\(UUID().uuidString.prefix(8))", isDirectory: true)
                    .appendingPathComponent($0.name)
            }
        }
        fetchRemoteFile(to: place) { item, local in
            panel.enterArchiveCopy(local, from: origin, name: item.name)
        }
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

    /// F4 on a server: the files are copied to this Mac and opened in the
    /// chosen editor; each save goes back to the server.
    func remoteEdit() {
        let panel = active
        let marked = panel.markedItems.filter { !$0.isDirectory }
        let items = !marked.isEmpty ? marked : panel.cursorItem.flatMap { $0.isParentEntry || $0.isDirectory ? nil : [$0] } ?? []
        guard let location = panel.remote, !items.isEmpty else {
            NSSound.beep()
            return
        }
        // Each save goes back there: asked once, before editing.
        guard ProductionGuard.confirm(L("modificare %@, e rimandarlo a ogni salvataggio", describeItems(items)), in: location) else { return }
        let shared = sharedConnection(location)
        let files = items.compactMap { item in
            RemoteLocation(url: item.url).map { (location: $0, local: RemoteEdits.cacheURL(for: $0)) }
        }
        let fresh = files.filter { RemoteEdits.shared.needsDownload($0.local) }
        let steps = fresh.map { TransferStep(kind: .download, source: $0.location.path, target: $0.local.path) }
        runRemote(title: L("Lettura dal server"), marks: nil) { control, report in
            guard !steps.isEmpty else { return }
            for step in steps {
                try FileManager.default.createDirectory(
                    atPath: (step.target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            }
            let connection = try control.connection(for: location, like: shared)
            try connection.perform(steps) { step, fraction in report.step(step.name, fraction) }
        } completion: { error in
            guard error == nil else { return }
            for file in files {
                RemoteEdits.shared.watch(file.local, location: file.location, connection: shared, panel: panel)
            }
            #if DEBUG
            // Scripted runs open no editor.
            if ProcessInfo.processInfo.environment["BIFORA_SNAPSHOT"] != nil {
                FileHandle.standardError.write(Data("editor: \(files.map(\.local.path).joined(separator: ", "))\n".utf8))
                return
            }
            #endif
            EditorLauncher.open(files.map(\.local))
            panel.showNotice(files.count == 1
                ? L("Ogni salvataggio di «%@» torna sul server", files[0].local.lastPathComponent)
                : L("Ogni salvataggio di questi %d file torna sul server", files.count))
        }
    }

    func remoteNewFolder() {
        guard let location = active.remote, ProductionGuard.confirm(L("creare una cartella"), in: location),
              let name = Prompt.text(title: L("Nuova cartella"), message: L("Nome della cartella:"),
                                     defaultValue: L("Nuova cartella"), okTitle: L("Crea"))?
                .trimmingCharacters(in: .whitespaces), !name.isEmpty, !name.contains("/") else { return }
        let shared = sharedConnection(location)
        let panel = active
        runRemote(title: L("Nuova cartella"), marks: nil) { control, _ in
            try control.connection(for: location, like: shared).makeDirectory(location.child(name).path)
        } completion: { error in
            if error == nil { panel.refresh(cursorOn: name) }
        }
    }

    /// Renames an item on a remote location to the name typed in place, or,
    /// with none, to one asked for.
    func remoteRename(_ item: FileItem, in panel: PanelViewController, to typed: String?) {
        guard let location = panel.remote, !item.isParentEntry,
              typed?.trimmingCharacters(in: .whitespaces) != item.name,
              ProductionGuard.confirm(L("rinominare «%@»", item.name), in: location),
              let name = (typed ?? Prompt.text(title: L("Rinomina"), message: L("Nuovo nome:"), defaultValue: item.name,
                                               okTitle: L("Rinomina"), selectBaseName: true))?
                .trimmingCharacters(in: .whitespaces), !name.isEmpty, !name.contains("/"), name != item.name else { return }
        let shared = sharedConnection(location)
        let from = path(of: item)
        runRemote(title: L("Rinomina"), marks: nil) { control, _ in
            try control.connection(for: location, like: shared).rename([(from, location.child(name).path)])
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
        guard ProductionGuard.confirm(L("eliminare %@", describeItems(items)), in: location) else { return }
        guard Prompt.confirm(
            title: location.isContainer ? L("Eliminare definitivamente %@ dal contenitore?", describeItems(items))
                : L("Eliminare definitivamente %@ dal server?", describeItems(items)),
            message: (location.isContainer ? L("In un contenitore non c'è il Cestino.") : L("Su un server non c'è il Cestino."))
                + "\n\n" + L("L'operazione non può essere annullata."),
            okTitle: L("Elimina"), destructive: true, scriptable: true) else { return }
        let shared = sharedConnection(location)
        let targets = items.map { (path: path(of: $0), isDirectory: $0.isDirectory) }
        runRemote(title: L("Eliminazione in corso"), marks: panel) { control, report in
            try control.connection(for: location, like: shared).remove(targets, onItem: report.name)
        } completion: { _ in
            panel.refresh()
        }
    }
}

/// The passwords of protected archives typed while Bifora runs, by path;
/// never written anywhere.
@MainActor
final class ArchivePasswords {
    static let shared = ArchivePasswords()
    private var byPath: [String: String] = [:]

    /// Archives whose password was not given when the preview asked.
    private var declinedPaths: Set<String> = []

    subscript(archive: URL) -> String? {
        get { byPath[archive.standardizedFileURL.path] }
        set {
            byPath[archive.standardizedFileURL.path] = newValue
            declinedPaths.remove(archive.standardizedFileURL.path)
        }
    }

    func declined(_ archive: URL) -> Bool { declinedPaths.contains(archive.standardizedFileURL.path) }

    func decline(_ archive: URL) { declinedPaths.insert(archive.standardizedFileURL.path) }
}
