import AppKit
import BiforaCore

/// The cluster of the current context, for the menus: its pods, read again
/// in the background each time the list of locations opens.
@MainActor
final class KubernetesCluster {
    static let shared = KubernetesCluster()
    static let didChange = Notification.Name("Bifora.KubernetesDidChange")

    private(set) var contexts: [String] = []
    private(set) var currentContext: String?
    private(set) var pods: [KubePod] = []
    private(set) var isReading = false
    /// Whether the cluster has answered once.
    private(set) var hasRead = false
    /// Why the last reading failed (no config, the cluster down…).
    private(set) var problem: String?
    /// Whether kubectl is there; nil until looked for, off the main thread.
    private(set) var hasTool: Bool?

    /// On in Settings → Containers.
    var isEnabled: Bool { Preferences.shared.showsKubernetes }

    func refresh(then done: (() -> Void)? = nil) {
        guard isEnabled, !isReading else { return }
        isReading = true
        DispatchQueue.global(qos: .userInitiated).async {
            // Finding kubectl reads the login shell: never on the main thread.
            let tool = KubeTool.executable
            let contexts = Result { try KubernetesConnection.contexts(tool: tool) }
            let current = (try? contexts.get())?.current
            let pods = tool == nil ? .success([]) : Result { try KubernetesConnection.pods(context: current ?? "", tool: tool) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let shared = KubernetesCluster.shared
                    shared.isReading = false
                    shared.hasRead = true
                    shared.hasTool = tool != nil
                    shared.contexts = (try? contexts.get())?.all ?? []
                    shared.currentContext = current
                    switch pods {
                    case .success(let list):
                        shared.pods = list
                        shared.problem = nil
                    case .failure(let error):
                        shared.pods = []
                        shared.problem = error.localizedDescription
                    }
                    if tool == nil { shared.problem = L("Non trovo kubectl su questo Mac.") }
                    NotificationCenter.default.post(name: Self.didChange, object: shared)
                    done?()
                }
            }
        }
    }
}

/// Writing into a pod of a production context (Settings → Containers)
/// asks first; its panel's header is red.
@MainActor
enum ProductionGuard {
    static func isProduction(_ location: RemoteLocation?) -> Bool {
        guard let kube = location?.kube else { return false }
        let context = kube.context.isEmpty ? (KubernetesCluster.shared.currentContext ?? "") : kube.context
        return KubeListing.matches(context, patterns: Preferences.shared.productionContexts)
    }

    /// True when `location` is not in production, or the user agrees to
    /// `action` there.
    static func confirm(_ action: String, in location: RemoteLocation?) -> Bool {
        guard isProduction(location), let location, let kube = location.kube else { return true }
        let context = kube.context.isEmpty ? (KubernetesCluster.shared.currentContext ?? "?") : kube.context
        #if DEBUG
        FileHandle.standardError.write(Data("produzione: \(context) — \(action)\n".utf8))
        #endif
        return Prompt.confirm(
            title: L("«%@» è un contesto di produzione", context),
            message: L("Stai per %@ in %@. Continuare?", action, location.title),
            okTitle: L("Continua"), scriptable: true)
    }
}

/// Settings → Containers: which containers the menus show, and where
/// writing asks first.
final class ContainersSettingsViewController: SettingsSectionViewController, NSTextFieldDelegate {
    private let dockerBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let kubernetesBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let productionField = NSTextField()
    private let kubectlNote = NSTextField(wrappingLabelWithString: "")

    override func loadView() {
        dockerBox.title = L("Contenitori Docker e Podman")
        dockerBox.state = Preferences.shared.showsDocker ? .on : .off
        kubernetesBox.title = L("Pod di Kubernetes")
        kubernetesBox.state = Preferences.shared.showsKubernetes ? .on : .off
        for box in [dockerBox, kubernetesBox] {
            box.target = self
            box.action = #selector(changed(_:))
        }
        productionField.stringValue = Preferences.shared.productionContexts
        productionField.placeholderString = "*prod*; live-*"
        productionField.delegate = self
        productionField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        kubectlNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        kubectlNote.textColor = .secondaryLabelColor
        kubectlNote.preferredMaxLayoutWidth = 360

        addRow(L("Mostra:"), dockerBox)
        addRow(nil, note(L("Nel menu dei luoghi e in Vai: i contenitori in esecuzione, con docker o podman.")))
        addRow(nil, kubernetesBox)
        addRow(nil, note(L("Nel menu dei luoghi e in Vai: i pod del contesto attuale di kubectl, i cui file si aprono in un pannello come quelli di un server. Usa kubectl e ~/.kube/config come nel Terminale.")))
        addRow(nil, kubectlNote)
        addRow(L("Contesti di produzione:"), productionField)
        addRow(nil, note(L("Nomi di contesti, con * e ?, separati da punto e virgola. Su un pod di questi contesti la barra del pannello è rossa e ogni scrittura (copia, spostamento, nuova cartella, rinomina, eliminazione, F4) chiede conferma.")))
        finishLayout(width: 560)
        findKubectl()
    }

    /// Where kubectl is, looked for off the main thread.
    private func findKubectl() {
        kubectlNote.stringValue = L("Ricerca di kubectl…")
        DispatchQueue.global(qos: .userInitiated).async {
            let tool = KubeTool.executable
            DispatchQueue.main.async { [weak self] in
                self?.kubectlNote.stringValue = tool.map { L("kubectl: %@", ($0.path as NSString).abbreviatingWithTildeInPath) }
                    ?? L("Su questo Mac kubectl non c'è: si installa con Homebrew (brew install kubectl) o con Docker Desktop.")
            }
        }
    }

    @objc private func changed(_ sender: Any?) {
        Preferences.shared.showsDocker = dockerBox.state == .on
        Preferences.shared.showsKubernetes = kubernetesBox.state == .on
        if Preferences.shared.showsKubernetes { KubernetesCluster.shared.refresh() }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        Preferences.shared.productionContexts = productionField.stringValue
    }

    #if DEBUG
    func debugSet(docker: Bool? = nil, kubernetes: Bool? = nil, production: String? = nil) {
        if let docker { dockerBox.state = docker ? .on : .off }
        if let kubernetes { kubernetesBox.state = kubernetes ? .on : .off }
        changed(nil)
        if let production {
            productionField.stringValue = production
            Preferences.shared.productionContexts = production
        }
    }
    #endif
}

/// Go → Open a Kubernetes Pod: a context, a pod of it, a container and a
/// folder, in a sheet.
@MainActor
final class PodChooser: NSObject {
    let window: NSPanel
    private let contextPopUp = NSPopUpButton()
    private let podPopUp = NSPopUpButton()
    private let containerPopUp = NSPopUpButton()
    private let folderField = NSTextField()
    private let status = NSTextField(labelWithString: "")
    private let openButton = NSButton(title: L("Apri"), target: nil, action: nil)
    private var pods: [KubePod] = []
    private var reading = 0
    private let onOpen: (RemoteLocation) -> Void

    init(onOpen: @escaping (RemoteLocation) -> Void) {
        self.onOpen = onOpen
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 220), styleMask: [.titled], backing: .buffered, defer: true)
        super.init()
        window.title = L("Apri un pod Kubernetes")
        let cluster = KubernetesCluster.shared
        contextPopUp.addItems(withTitles: cluster.contexts)
        if let current = cluster.currentContext { contextPopUp.selectItem(withTitle: current) }
        for (popUp, action) in [(contextPopUp, #selector(contextChosen(_:))), (podPopUp, #selector(podChosen(_:)))] {
            popUp.target = self
            popUp.action = action
        }
        folderField.placeholderString = L("la cartella di lavoro del contenitore")
        for view in [contextPopUp, podPopUp, containerPopUp, folderField] as [NSView] {
            view.widthAnchor.constraint(equalToConstant: 320).isActive = true
        }
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
        let grid = NSGridView(views: [
            [label(L("Contesto:")), contextPopUp],
            [label(L("Pod:")), podPopUp],
            [label(L("Contenitore:")), containerPopUp],
            [label(L("Cartella:")), folderField],
            [NSGridCell.emptyContentView, status],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        let cancel = NSButton(title: L("Annulla"), target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        openButton.target = self
        openButton.action = #selector(open(_:))
        openButton.keyEquivalent = "\r"
        for button in [cancel, openButton] { button.bezelStyle = .rounded }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, cancel, openButton])
        let stack = NSStackView(views: [grid, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        window.contentView = root
        window.setContentSize(root.fittingSize)
        if cluster.currentContext == (contextPopUp.titleOfSelectedItem ?? "") {
            show(cluster.pods)
        } else {
            readPods()
        }
    }

    func begin(on parent: NSWindow) { parent.beginSheet(window) }

    private var context: String { contextPopUp.titleOfSelectedItem ?? "" }

    @objc private func contextChosen(_ sender: Any?) { readPods() }

    private func readPods() {
        reading += 1
        let token = reading
        let context = self.context
        status.stringValue = L("Lettura dei pod…")
        openButton.isEnabled = false
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try KubernetesConnection.pods(context: context) }
            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.reading else { return }
                switch result {
                case .success(let pods): self.show(pods)
                case .failure(let error):
                    self.show([])
                    self.status.stringValue = error.localizedDescription
                }
            }
        }
    }

    private func show(_ list: [KubePod]) {
        pods = list.filter(\.isRunning)
        podPopUp.removeAllItems()
        podPopUp.addItems(withTitles: pods.map { $0.namespace + "/" + $0.name })
        status.stringValue = pods.isEmpty ? L("Nessun pod in esecuzione") : L("Pod in esecuzione: %d", pods.count)
        podChosen(nil)
    }

    @objc private func podChosen(_ sender: Any?) {
        containerPopUp.removeAllItems()
        let index = podPopUp.indexOfSelectedItem
        if pods.indices.contains(index) { containerPopUp.addItems(withTitles: pods[index].containers) }
        openButton.isEnabled = pods.indices.contains(index)
    }

    @objc private func open(_ sender: Any?) {
        let index = podPopUp.indexOfSelectedItem
        guard pods.indices.contains(index) else { return }
        var location = pods[index].location(context: context, container: containerPopUp.titleOfSelectedItem ?? "")
        let folder = folderField.stringValue.trimmingCharacters(in: .whitespaces)
        if folder.hasPrefix("/") { location.path = folder }
        window.sheetParent?.endSheet(window)
        onOpen(location)
    }

    @objc private func cancel(_ sender: Any?) {
        window.sheetParent?.endSheet(window)
    }
}
