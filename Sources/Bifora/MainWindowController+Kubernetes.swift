import AppKit
import BiforaCore

/// The port-forwards started from Bifora, each a `kubectl port-forward`
/// running until stopped or until Bifora quits.
@MainActor
final class KubePortForwards: NSObject {
    static let shared = KubePortForwards()
    static let didChange = Notification.Name("Bifora.PortForwardsDidChange")

    struct Forward {
        let id = UUID()
        let location: RemoteLocation
        let local: Int
        let remote: Int
        let process: Process
        var title: String { "localhost:\(local) → \(location.title):\(remote)" }
    }

    private(set) var list: [Forward] = []

    /// Starts one; what kubectl says when it fails to is returned.
    func start(_ location: RemoteLocation, local: Int, remote: Int, then done: @escaping (String?) -> Void) {
        guard let kube = location.kube else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let tool = KubeTool.executable else {
                DispatchQueue.main.async { done(L("Non trovo kubectl su questo Mac.")) }
                return
            }
            let process = Process()
            process.executableURL = tool
            process.arguments = KubeCommands.portForward(kube, pod: location.host, local: local, remote: remote)
            process.environment = KubeTool.environment
            let output = Pipe()
            process.standardOutput = output
            process.standardError = output
            process.standardInput = FileHandle.nullDevice
            do { try process.run() } catch {
                DispatchQueue.main.async { done(error.localizedDescription) }
                return
            }
            // It says "Forwarding from…" once listening, or fails at once.
            var said = Data()
            let deadline = Date().addingTimeInterval(10)
            while process.isRunning, Date() < deadline, !String(decoding: said, as: UTF8.self).contains("Forwarding from") {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                said.append(chunk)
            }
            let text = String(decoding: said, as: UTF8.self)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard process.isRunning else {
                        done(SFTPConnection.reason(text).isEmpty ? L("kubectl port-forward si è fermato.") : SFTPConnection.reason(text))
                        return
                    }
                    let forward = Forward(location: location.server, local: local, remote: remote, process: process)
                    self.list.append(forward)
                    // Keep reading, or a full pipe would stop it.
                    output.fileHandleForReading.readabilityHandler = { handle in _ = handle.availableData }
                    process.terminationHandler = { [id = forward.id] _ in
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated { self.forget(id) }
                        }
                    }
                    NotificationCenter.default.post(name: Self.didChange, object: self)
                    done(nil)
                }
            }
        }
    }

    func stop(_ id: UUID) {
        list.first { $0.id == id }?.process.terminate()
        forget(id)
    }

    func stopAll() {
        list.forEach { $0.process.terminate() }
        list.removeAll()
    }

    private func forget(_ id: UUID) {
        guard list.contains(where: { $0.id == id }) else { return }
        list.removeAll { $0.id == id }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// One item each, stopping it: for the Dock menu and the Kubernetes menu.
    func menuItems() -> [NSMenuItem] {
        list.map { forward in
            let item = NSMenuItem(title: L("Ferma il port-forward %@", forward.title), action: #selector(stopFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = forward.id
            return item
        }
    }

    @objc private func stopFromMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { stop(id) }
    }
}

/// The `kubectl logs -f` running for viewers, stopped when Bifora quits.
@MainActor
enum KubeLogs {
    private static var running: [Process] = []

    static func add(_ process: Process) { running.append(process) }

    static func stop(_ process: Process) {
        if process.isRunning { process.terminate() }
        running.removeAll { $0 === process }
    }

    static func stopAll() {
        running.forEach { if $0.isRunning { $0.terminate() } }
        running.removeAll()
    }
}

/// The menu of the port-forwards running, filled each time it opens.
@MainActor
final class PortForwardsMenu: NSObject, NSMenuDelegate {
    static let shared = PortForwardsMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let items = KubePortForwards.shared.menuItems()
        if items.isEmpty {
            let none = NSMenuItem(title: L("Nessun port-forward attivo"), action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        } else {
            items.forEach(menu.addItem)
        }
    }
}

/// Commands → Kubernetes: logs, ConfigMaps and Secrets, manifests and
/// port-forwards.
extension MainWindowController {
    /// The pod of the active panel, if it is on one.
    var activePod: RemoteLocation? {
        guard let remote = active.remote, remote.scheme == RemoteLocation.kubernetesScheme else { return nil }
        return remote
    }

    // MARK: - Logs

    @objc func showPodLog(_ sender: Any?) { showLog(previous: false) }
    @objc func showPreviousPodLog(_ sender: Any?) { showLog(previous: true) }

    /// The log of the container of the active panel in the viewer, written
    /// to a file as kubectl gives it and followed; closing the viewer stops
    /// kubectl. The previous container's log is read whole.
    private func showLog(previous: Bool) {
        guard let pod = activePod ?? chooseContainer(previous: previous), let kube = pod.kube else { return }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Bifora/k8s-logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = [kube.namespace, pod.host, kube.container].filter { !$0.isEmpty }.joined(separator: "_") + (previous ? "-previous" : "") + ".log"
        let file = folder.appendingPathComponent(name)
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let shown = pod.displayAddress.replacingOccurrences(of: ":" + (pod.path.isEmpty ? "~" : pod.path), with: "")
            + (previous ? L(" (log precedente)") : " (log)")
        DispatchQueue.global(qos: .userInitiated).async {
            guard let tool = KubeTool.executable, let handle = FileHandle(forWritingAtPath: file.path) else { return }
            let process = Process()
            process.executableURL = tool
            process.arguments = KubeCommands.logs(kube, pod: pod.host, previous: previous)
            process.environment = KubeTool.environment
            process.standardOutput = handle
            process.standardError = handle
            process.standardInput = FileHandle.nullDevice
            do { try process.run() } catch { return }
            if previous { process.waitUntilExit() }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if process.isRunning { KubeLogs.add(process) }
                    ViewerWindowController.show(file, displayPath: shown, follow: !previous) {
                        KubeLogs.stop(process)
                        try? handle.close()
                    }
                }
            }
        }
    }

    /// Any container of any pod of the current context, running or not
    /// (a pod that keeps crashing is the one whose log is wanted).
    private func chooseContainer(previous: Bool) -> RemoteLocation? {
        let cluster = KubernetesCluster.shared
        let context = cluster.currentContext ?? ""
        let choices = cluster.pods.flatMap { pod in
            (pod.containers.isEmpty ? [""] : pod.containers).map { (pod, $0) }
        }
        #if DEBUG
        // namespace/pod/container
        if let typed = DebugScript.nextAnswer(defaultValue: ""), !typed.isEmpty {
            let parts = typed.split(separator: "/").map(String.init)
            guard parts.count >= 2 else { return nil }
            return KubePod(namespace: parts[0], name: parts[1], phase: "", containers: [])
                .location(context: context, container: parts.count > 2 ? parts[2] : "")
        }
        #endif
        guard !choices.isEmpty else {
            Prompt.inform(title: L("Nessun pod"), message: cluster.problem ?? L("Nel contesto %@ non ci sono pod.", context))
            return nil
        }
        let alert = NSAlert()
        alert.messageText = previous ? L("Log del contenitore precedente") : L("Log del contenitore")
        alert.informativeText = L("Il contenitore, nel contesto %@:", context)
        let popUp = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 340, height: 26), pullsDown: false)
        popUp.addItems(withTitles: choices.map { pod, container in
            pod.namespace + "/" + pod.name + (container.isEmpty ? "" : " › " + container) + (pod.isRunning ? "" : " (" + pod.phase + ")")
        })
        alert.accessoryView = popUp
        alert.addButton(withTitle: L("Apri"))
        alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn, choices.indices.contains(popUp.indexOfSelectedItem) else { return nil }
        let (pod, container) = choices[popUp.indexOfSelectedItem]
        return pod.location(context: context, container: container)
    }

    // MARK: - ConfigMaps and Secrets

    /// The ConfigMaps and Secrets of the namespace of the active pod, or of
    /// one chosen, in the active panel.
    @objc func openConfigData(_ sender: Any?) {
        let cluster = KubernetesCluster.shared
        if let kube = activePod?.kube {
            active.navigate(to: RemoteLocation.kubernetesConfig(context: kube.context, namespace: kube.namespace).url)
            return
        }
        let namespaces = Array(Set(cluster.pods.map(\.namespace) + ["default"])).sorted()
        #if DEBUG
        if let typed = DebugScript.nextAnswer(defaultValue: "default"), !typed.isEmpty {
            active.navigate(to: RemoteLocation.kubernetesConfig(context: cluster.currentContext ?? "", namespace: typed).url)
            return
        }
        #endif
        let alert = NSAlert()
        alert.messageText = L("ConfigMap e Secret")
        alert.informativeText = L("Il namespace, nel contesto %@:", cluster.currentContext ?? "?")
        let popUp = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
        popUp.addItems(withTitles: namespaces)
        alert.accessoryView = popUp
        alert.addButton(withTitle: L("Apri"))
        alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn, let namespace = popUp.titleOfSelectedItem else { return }
        active.navigate(to: RemoteLocation.kubernetesConfig(context: cluster.currentContext ?? "", namespace: namespace).url)
    }

    // MARK: - Manifests

    /// The files marked in the active panel (or the one under the cursor),
    /// as kubectl takes them: a folder with a kustomization, or YAML files.
    private func manifestSources() -> (paths: [String], folder: URL)? {
        guard !active.isRemote else { return nil }
        let marked = active.markedItems
        let items = !marked.isEmpty ? marked : active.cursorItem.flatMap { $0.isParentEntry ? nil : [$0] } ?? []
        var paths = items.map(\.url.path)
        // On "..": the folder shown, when it is a kustomization.
        if paths.isEmpty || active.cursorItem?.isParentEntry == true {
            guard KubeCommands.isKustomization(active.workingDirectory.path) else { return nil }
            paths = [active.workingDirectory.path]
        }
        return (paths, active.workingDirectory)
    }

    /// Runs `arguments` of `tool` off the main thread, its output into a
    /// file of the viewer named `name`; what it wrote on failing, in an
    /// alert, unless `accepting` takes the status.
    private func showOutput(of tool: URL?, _ arguments: [String], name: String, title: String,
                            accepting: @escaping @Sendable (Int32) -> Bool = { $0 == 0 },
                            empty: String? = nil) {
        guard let tool else { return }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Bifora/k8s", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = tool
            process.arguments = arguments
            process.environment = KubeTool.environment
            let output = Pipe(), errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            process.standardInput = FileHandle.nullDevice
            var text = Data(), problems = Data()
            do {
                try process.run()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    problems = errors.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                text = output.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()
            } catch {
                problems = Data(error.localizedDescription.utf8)
            }
            let ok = process.terminationReason == .exit && accepting(process.terminationStatus)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard ok else {
                        Prompt.inform(title: title, message: SFTPConnection.reason(String(decoding: problems, as: UTF8.self)))
                        return
                    }
                    if text.isEmpty, let empty {
                        Prompt.inform(title: title, message: empty)
                        return
                    }
                    try? text.write(to: file)
                    ViewerWindowController.show(file, displayPath: title)
                }
            }
        }
    }

    /// Commands → Kubernetes → Render with Kustomize: the manifests of the
    /// kustomization, as kubectl builds them, in the viewer.
    @objc func renderKustomize(_ sender: Any?) {
        guard let sources = manifestSources(), let folder = sources.paths.first, KubeCommands.isKustomization(folder) else {
            NSSound.beep()
            return
        }
        let name = (folder as NSString).lastPathComponent
        DispatchQueue.global(qos: .userInitiated).async {
            let tool = KubeTool.executable
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.showOutput(of: tool, KubeCommands.kustomize(folder), name: name + "-kustomize.yaml", title: L("%@ — Kustomize", name))
                }
            }
        }
    }

    /// Commands → Kubernetes → Render with Helm: `helm template` of the chart.
    @objc func renderHelm(_ sender: Any?) {
        guard let sources = manifestSources(), let chart = sources.paths.first, KubeCommands.isChart(chart) else {
            NSSound.beep()
            return
        }
        let name = (chart as NSString).lastPathComponent
        guard HelmTool.executable != nil else {
            Prompt.inform(title: L("helm non trovato"), message: L("Il render di un chart usa helm: si installa con Homebrew (brew install helm)."))
            return
        }
        showOutput(of: HelmTool.executable, KubeCommands.helmTemplate(chart), name: name + "-helm.yaml", title: L("%@ — Helm", name))
    }

    /// Commands → Kubernetes → Compare with the Cluster: `kubectl diff` of
    /// the manifests against the current context, in the viewer.
    @objc func diffWithCluster(_ sender: Any?) {
        guard let sources = manifestSources() else {
            NSSound.beep()
            return
        }
        let context = KubernetesCluster.shared.currentContext ?? ""
        let arguments = KubeCommands.diff(context: context, sources: KubeCommands.sources(sources.paths, isKustomization: KubeCommands.isKustomization))
        let name = ((sources.paths.first ?? "manifest") as NSString).lastPathComponent
        DispatchQueue.global(qos: .userInitiated).async {
            let tool = KubeTool.executable
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // kubectl diff ends with 1 when there are differences.
                    self.showOutput(of: tool, arguments, name: name + ".diff", title: L("%@ rispetto a %@", name, context),
                                    accepting: { $0 <= 1 }, empty: L("Nessuna differenza con il cluster %@.", context))
                }
            }
        }
    }

    /// Commands → Kubernetes → Apply to the Cluster: after a question that
    /// names the context (and asks again in production), `kubectl apply` in
    /// the output pane, with its exit code.
    @objc func applyToCluster(_ sender: Any?) {
        guard let sources = manifestSources(), let tool = KubeTool.executable else {
            NSSound.beep()
            return
        }
        let context = KubernetesCluster.shared.currentContext ?? ""
        let names = sources.paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
        guard Prompt.confirm(title: L("Applicare %@ al cluster?", names),
                             message: L("Nel contesto %@. Prima di applicare, Confronta col cluster mostra cosa cambierebbe.", context),
                             okTitle: L("Applica"), scriptable: true) else { return }
        if KubeListing.matches(context, patterns: Preferences.shared.productionContexts) {
            guard Prompt.confirm(title: L("«%@» è un contesto di produzione", context),
                                 message: L("Stai per %@ in %@. Continuare?", L("applicare %@", names), context),
                                 okTitle: L("Continua"), scriptable: true) else { return }
        }
        let arguments = KubeCommands.apply(context: context, sources: KubeCommands.sources(sources.paths, isKustomization: KubeCommands.isKustomization))
        let command = ([tool.path] + arguments).map(ShellQuote.quote).joined(separator: " ")
        runInConsole(command, directory: sources.folder, panel: active)
    }

    // MARK: - Port-forwards

    /// Commands → Kubernetes → Port-forward: a port of this Mac to one of
    /// the pod of the active panel, until stopped (Dock menu, or the
    /// Kubernetes menu).
    @objc func startPortForward(_ sender: Any?) {
        guard let pod = activePod else {
            NSSound.beep()
            return
        }
        guard let typed = Prompt.text(title: L("Port-forward"),
                                      message: L("Porta di questo Mac e porta del pod, per esempio 8080:80:"),
                                      defaultValue: "8080:80", okTitle: L("Avvia")) else { return }
        guard let ports = KubeCommands.ports(typed) else {
            Prompt.inform(title: L("Porte non valide"), message: L("Scrivi due porte da 1 a 65535, come 8080:80, o una sola."))
            return
        }
        KubePortForwards.shared.start(pod, local: ports.local, remote: ports.remote) { problem in
            if let problem { Prompt.inform(title: L("Port-forward non avviato"), message: problem) }
        }
    }
}
