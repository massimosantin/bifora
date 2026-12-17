import AppKit
import BiforaCore

/// A section of the settings in pages chosen at the top; the page shown
/// last comes back, and the window takes the height of each.
class PagedSettingsViewController: NSViewController {
    let pages: [(title: String, controller: SettingsSectionViewController)]
    private let key: String
    private let selector = NSSegmentedControl()
    private let holder = NSView()
    private var shown: SettingsSectionViewController?

    init(key: String, pages: [(String, SettingsSectionViewController)]) {
        self.key = key
        self.pages = pages.map { (title: $0.0, controller: $0.1) }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var selectedPage: Int { selector.selectedSegment }

    override func loadView() {
        selector.segmentCount = pages.count
        for (index, page) in pages.enumerated() {
            selector.setLabel(page.title, forSegment: index)
        }
        selector.trackingMode = .selectOne
        selector.segmentStyle = .automatic
        selector.target = self
        selector.action = #selector(pageChosen(_:))
        selector.translatesAutoresizingMaskIntoConstraints = false
        holder.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(selector)
        root.addSubview(holder)
        NSLayoutConstraint.activate([
            selector.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            selector.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            holder.topAnchor.constraint(equalTo: selector.bottomAnchor, constant: 4),
            holder.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            holder.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            holder.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
        pages.forEach { addChild($0.controller) }
        show(page: min(max(0, UserDefaults.standard.integer(forKey: key)), pages.count - 1))
    }

    @objc private func pageChosen(_ sender: Any?) {
        show(page: selector.selectedSegment)
    }

    /// Shows a page, from 0, and the window takes its height.
    func show(page index: Int) {
        guard pages.indices.contains(index) else { return }
        selector.selectedSegment = index
        UserDefaults.standard.set(index, forKey: key)
        shown?.view.removeFromSuperview()
        let page = pages[index].controller
        let content = page.view
        content.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: holder.topAnchor),
            content.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
        ])
        shown = page
        let size = page.preferredContentSize
        preferredContentSize = NSSize(width: size.width, height: size.height + 18 + selector.intrinsicContentSize.height + 4)
    }
}

/// What is there for whoever writes software, in four pages chosen at
/// the top: the viewer, the editor and the agent, the files, git. Each feature
/// that changes how Bifora behaves is turned on here.
final class DeveloperSettingsViewController: PagedSettingsViewController {
    init() {
        super.init(key: "developerSettingsPage", pages: [
            (L("Visualizzatore"), DeveloperViewerSettings()),
            (L("Editor e agente"), DeveloperToolsSettings()),
            (L("File"), DeveloperFilesSettings()),
            ("Git", GitSettingsViewController()),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

// MARK: - Viewer

/// F3, and how text looks in the viewer and in the comparison of files.
final class DeveloperViewerSettings: SettingsSectionViewController {
    private let viewerBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let coloursBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let numbersBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let wrapBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    override func loadView() {
        for (box, title) in [
            (viewerBox, L("F3 apre i file nel visualizzatore di Bifora")),
            (coloursBox, L("Colori della sintassi")),
            (numbersBox, L("Numeri di riga")),
            (wrapBox, L("Manda a capo le righe lunghe")),
        ] {
            box.title = title
            box.target = self
            box.action = #selector(changed(_:))
        }
        viewerBox.toolTip = L("Al posto di Quick Look: il testo con i colori della sintassi e i numeri di riga, la vista esadecimale, JSON e property list impaginati, i file che crescono seguiti come con tail -f. Immagini, PDF, audio e video restano in Quick Look. Il visualizzatore si apre anche dal menu File, con Visualizza con Bifora.")
        let textHelp = L("Valgono nel visualizzatore e, tranne l'andare a capo, anche nel confronto dei file (File → Confronta file, ⇧F3). Con ⌘+ e ⌘− si cambia la dimensione del testo.")
        [coloursBox, numbersBox, wrapBox].forEach { $0.toolTip = textHelp }
        addRow(L("Visualizzatore:"), viewerBox)
        addRow(nil, note(L("Immagini, PDF, audio e video restano in Quick Look.")))
        addRow(L("Testo:"), coloursBox)
        addRow(nil, numbersBox)
        addRow(nil, wrapBox)
        addRow(nil, note(L("Anche nel confronto dei file; ⌘+ e ⌘− cambiano la dimensione.")))
        finishLayout(width: 560)
        reload()
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged(_:)), name: Preferences.viewerDidChange, object: nil)
    }

    private func reload() {
        let preferences = Preferences.shared
        viewerBox.state = preferences.usesBuiltInViewer ? .on : .off
        coloursBox.state = preferences.viewerColours ? .on : .off
        numbersBox.state = preferences.viewerLineNumbers ? .on : .off
        wrapBox.state = preferences.viewerWraps ? .on : .off
    }

    @objc private func preferencesChanged(_ notification: Notification) {
        reload()
    }

    @objc private func changed(_ sender: Any?) {
        let preferences = Preferences.shared
        preferences.usesBuiltInViewer = viewerBox.state == .on
        if preferences.viewerColours != (coloursBox.state == .on) { preferences.viewerColours = coloursBox.state == .on }
        if preferences.viewerLineNumbers != (numbersBox.state == .on) { preferences.viewerLineNumbers = numbersBox.state == .on }
        if preferences.viewerWraps != (wrapBox.state == .on) { preferences.viewerWraps = wrapBox.state == .on }
    }
}

// MARK: - Editor and agent

/// The editor of F4 and Option+F4, and the agent of Ctrl+Cmd+A.
final class DeveloperToolsSettings: SettingsSectionViewController, NSTextFieldDelegate {
    private var editorPopUp = NSPopUpButton()
    private var agentPopUp = NSPopUpButton()
    private let agentField = NSTextField()
    private var agentFolderPopUp = NSPopUpButton()
    private let mcpBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    /// The editors in the order of the choices, nil for the one of the
    /// system; "Other application…" follows them.
    private var editors: [Editor?] = []

    override func loadView() {
        editorPopUp = popUp([], action: #selector(editorChanged(_:)))
        editorPopUp.toolTip = L("F4 apre nell'editor i file segnati, o quello sotto il cursore; ⌥F4 apre come progetto la cartella sotto il cursore, o il repository in cui si è. Nel visualizzatore e nel confronto F4 apre il file alla riga in cui si è, negli editor che lo permettono (Visual Studio Code, Cursor, Zed, Xcode, TextMate, Sublime Text, BBEdit, gli IDE JetBrains).")
        addRow(L("Editor:"), editorPopUp)
        addRow(nil, note(L("F4 apre i file, ⌥F4 la cartella come progetto; dal visualizzatore, alla riga giusta.")))

        agentPopUp = popUp(AgentPreset.known.map { "\($0.name) (\($0.command))" } + [L("Altro comando")],
                           action: #selector(agentChosen(_:)))
        agentField.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        agentField.target = self
        agentField.delegate = self
        agentField.action = #selector(agentTyped(_:))
        agentField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        agentFolderPopUp = popUp([L("La cartella del pannello"), L("La radice del repository")], action: #selector(agentFolderChosen(_:)))
        let agentHelp = L("Comandi → Avvia l'agente qui (⌃⌘A) esegue il comando nel terminale scelto nella sezione Terminale, con la configurazione della tua shell, come se lo scrivessi tu: l'agente deve essere installato. Nel comando si possono aggiungere opzioni, per esempio claude --continue.")
        [agentPopUp, agentField, agentFolderPopUp].forEach { $0.toolTip = agentHelp }
        addRow(L("Agente:"), agentPopUp)
        addRow(L("Comando:"), agentField)
        addRow(L("Parte da:"), agentFolderPopUp)
        addRow(nil, note(L("⌃⌘A lo avvia nel terminale scelto nella sezione Terminale.")))

        mcpBox.title = L("Gli agenti possono leggere i pannelli e mostrarti i file (MCP)")
        mcpBox.target = self
        mcpBox.action = #selector(mcpChanged(_:))
        mcpBox.toolTip = L("Bifora fa da server MCP: un agente come Claude Code chiede quali file hai selezionato e in quali cartelle sei, e ti mostra una cartella, i file che ha cambiato, un file alla riga giusta o il confronto di due file. Non può modificare, spostare né cancellare file. L'agente avvia Bifora con --mcp; parla solo con questo utente del Mac.")
        let claudeButton = NSButton(title: L("Copia il comando per Claude Code"), target: self, action: #selector(copyClaudeCommand(_:)))
        claudeButton.toolTip = MCPService.claudeCommand
        let jsonButton = NSButton(title: L("Copia la voce JSON"), target: self, action: #selector(copyJSONEntry(_:)))
        jsonButton.toolTip = L("Per gli altri agenti (Claude Desktop, Cursor, Codex…), nella sezione mcpServers della loro configurazione:") + "\n" + MCPService.jsonEntry
        for button in [claudeButton, jsonButton] {
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        }
        addRow(L("Agenti:"), mcpBox)
        addRow(nil, NSStackView(views: [claudeButton, jsonButton]))
        addRow(nil, note(L("Solo lettura dei pannelli e file mostrati; nessun file cambiato.")))
        finishLayout(width: 560)
        reloadEditors()
        reloadAgent()
        mcpBox.state = Preferences.shared.acceptsAgents ? .on : .off
    }

    @objc private func mcpChanged(_ sender: Any?) {
        Preferences.shared.acceptsAgents = mcpBox.state == .on
    }

    @objc private func copyClaudeCommand(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(MCPService.claudeCommand, forType: .string)
    }

    @objc private func copyJSONEntry(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(MCPService.jsonEntry, forType: .string)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        // Editors may have been installed or removed in the meantime.
        reloadEditors()
    }

    private func reloadEditors() {
        let current = EditorLauncher.chosen
        editors = [nil] + EditorLauncher.installed
        if let current, !editors.contains(where: { $0?.bundleIdentifier == current.bundleIdentifier }) {
            editors.append(current)
        }
        editorPopUp.removeAllItems()
        for editor in editors {
            let application = editor.flatMap(EditorLauncher.url(of:)) ?? EditorLauncher.systemTextEditor
            let name = editor?.name ?? L("Editor di testo del sistema (%@)",
                FileManager.default.displayName(atPath: application.path).replacingOccurrences(of: ".app", with: ""))
            editorPopUp.addItem(withTitle: name)
            let icon = NSWorkspace.shared.icon(forFile: application.path)
            icon.size = NSSize(width: 16, height: 16)
            editorPopUp.lastItem?.image = icon
        }
        editorPopUp.menu?.addItem(.separator())
        editorPopUp.addItem(withTitle: L("Altra applicazione…"))
        editorPopUp.selectItem(at: editors.firstIndex { $0?.bundleIdentifier == current?.bundleIdentifier } ?? 0)
    }

    @objc private func editorChanged(_ sender: Any?) {
        let index = editorPopUp.indexOfSelectedItem
        guard editors.indices.contains(index) else {
            chooseOtherEditor()
            return
        }
        Preferences.shared.editorIdentifier = editors[index]?.bundleIdentifier
        reloadEditors()
    }

    private func chooseOtherEditor() {
        let panel = NSOpenPanel()
        panel.title = L("Scegli l'editor")
        panel.prompt = L("Scegli")
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                if response == .OK, let url = panel.url {
                    if let identifier = Bundle(url: url)?.bundleIdentifier {
                        Preferences.shared.editorIdentifier = identifier
                    } else {
                        NSSound.beep()
                    }
                }
                self?.reloadEditors()
            }
        }
    }

    private func reloadAgent() {
        let command = Preferences.shared.agentCommand
        if agentField.currentEditor() == nil { agentField.stringValue = command }
        if let preset = AgentPreset.preset(for: command), let index = AgentPreset.known.firstIndex(of: preset) {
            agentPopUp.selectItem(at: index)
        } else {
            agentPopUp.selectItem(at: AgentPreset.known.count)
        }
        agentFolderPopUp.selectItem(at: Preferences.shared.agentFolder == .repository ? 1 : 0)
    }

    @objc private func agentChosen(_ sender: Any?) {
        let index = agentPopUp.indexOfSelectedItem
        if AgentPreset.known.indices.contains(index) {
            Preferences.shared.agentCommand = AgentPreset.known[index].command
            reloadAgent()
        } else {
            view.window?.makeFirstResponder(agentField)
        }
    }

    @objc private func agentTyped(_ sender: Any?) {
        Preferences.shared.agentCommand = agentField.stringValue
        reloadAgent()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if (notification.object as? NSTextField) === agentField { agentTyped(nil) }
    }

    @objc private func agentFolderChosen(_ sender: Any?) {
        Preferences.shared.agentFolder = agentFolderPopUp.indexOfSelectedItem == 1 ? .repository : .panel
    }
}

// MARK: - Files

/// Secrets, recent changes and Copy as Context.
final class DeveloperFilesSettings: SettingsSectionViewController {
    private let secretsBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let recentBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private var periodPopUp = NSPopUpButton()
    private var contextPopUp = NSPopUpButton()
    private let accessState = NSTextField(labelWithString: "")

    /// Whether macOS lets Bifora read every folder without asking: told by
    /// a file that only full disk access opens. Trying never asks anything.
    private static var hasFullDiskAccess: Bool {
        FileHandle(forReadingAtPath: NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db") != nil
    }

    private static func periodTitle(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<3600: return L("Ultimi %d minuti", Int(seconds / 60))
        case 3600: return L("Ultima ora")
        case ..<(24 * 3600): return L("Ultime %d ore", Int(seconds / 3600))
        default: return L("Ultime 24 ore")
        }
    }

    override func loadView() {
        secretsBox.title = L("Segnala i file con segreti e avvisa prima che escano da qui")
        secretsBox.target = self
        secretsBox.action = #selector(secretsChanged(_:))
        secretsBox.toolTip = L("I file come .env, le chiavi private, i certificati e le credenziali hanno il nome in viola. Prima di copiarli come contesto, mandarli su un server SFTP, metterli in un archivio o aggiungerli allo stage di git, Bifora chiede conferma; nei file piccoli riconosce anche chiavi e token di AWS, GitHub, OpenAI, Anthropic, Slack, Google e Stripe.")
        addRow(L("Segreti:"), secretsBox)
        addRow(nil, note(L("Nome in viola e una domanda prima che escano dal Mac o entrino in git.")))

        recentBox.title = L("Evidenzia i file modificati da poco")
        recentBox.target = self
        recentBox.action = #selector(recentChanged(_:))
        periodPopUp = popUp(RecentChanges.periods.map(Self.periodTitle), action: #selector(recentChanged(_:)))
        let recentHelp = L("Le righe dei file modificati nel periodo, e delle cartelle che ne contengono, hanno lo sfondo giallo; la riga di stato dice quanti sono. Con Vista → Evidenzia le modifiche da adesso contano solo quelle fatte da quel momento: comodo prima di lasciar lavorare un agente o di avviare una build.")
        [recentBox, periodPopUp].forEach { $0.toolTip = recentHelp }
        addRow(L("Modifiche:"), recentBox)
        addRow(L("Periodo:"), periodPopUp)
        addRow(nil, note(L("Sfondo giallo; Vista → Evidenzia le modifiche da adesso conta da quel momento.")))

        contextPopUp = popUp([L("Markdown"), L("XML, con i tag <document>")], action: #selector(contextChanged(_:)))
        contextPopUp.toolTip = L("File → Copia come contesto (⌥⇧⌘C) mette negli appunti i file segnati con il loro percorso, pronti da incollare in una chat con un modello linguistico. Le cartelle portano i file che contengono: in un repository quelli che git non ignora, altrove tutti tranne i nascosti e le cartelle delle dipendenze e delle build. Restano fuori i file binari e quelli oltre 256 KB; il testo si ferma a 1 MB.")
        addRow(L("Copia come contesto:"), contextPopUp)
        addRow(nil, note(L("⌥⇧⌘C: i file segnati con il loro percorso, per una chat con un modello linguistico.")))

        let accessButton = NSButton(title: L("Apri Impostazioni di Sistema…"), target: self, action: #selector(openFullDiskAccess(_:)))
        accessButton.bezelStyle = .rounded
        accessButton.toolTip = L("Apre Privacy e sicurezza → Accesso completo al disco: accendi Bifora nell'elenco (se non c'è, aggiungilo con +), poi chiudi e riapri Bifora. Da quel momento macOS non chiede più il permesso per Scrivania, Documenti, Download, dischi esterni e volumi di rete uno alla volta.")
        let accessRow = NSStackView(views: [accessState, accessButton])
        accessRow.spacing = 8
        addRow(L("Accesso ai file:"), accessRow)
        addRow(nil, note(L("Con l'accesso completo al disco macOS chiede il permesso una volta sola, non cartella per cartella.")))
        finishLayout(width: 560)
        reload()
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged(_:)), name: Preferences.recentChangesDidChange, object: nil)
        // Back from System Settings, the answer may have changed.
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged(_:)), name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func openFullDiskAccess(_ sender: Any?) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func reload() {
        let preferences = Preferences.shared
        secretsBox.state = preferences.protectsSecrets ? .on : .off
        recentBox.state = preferences.highlightsRecentChanges ? .on : .off
        periodPopUp.selectItem(at: RecentChanges.periods.firstIndex(of: preferences.recentChangesPeriod) ?? 1)
        periodPopUp.isEnabled = preferences.highlightsRecentChanges
        contextPopUp.selectItem(at: preferences.contextFormat == .xml ? 1 : 0)
        accessState.stringValue = Self.hasFullDiskAccess ? L("Completo") : L("Chiesto cartella per cartella")
    }

    @objc private func preferencesChanged(_ notification: Notification) {
        reload()
    }

    @objc private func secretsChanged(_ sender: Any?) {
        Preferences.shared.protectsSecrets = secretsBox.state == .on
    }

    @objc private func contextChanged(_ sender: Any?) {
        Preferences.shared.contextFormat = contextPopUp.indexOfSelectedItem == 1 ? .xml : .markdown
    }

    @objc private func recentChanged(_ sender: Any?) {
        let preferences = Preferences.shared
        let period = RecentChanges.periods[max(0, periodPopUp.indexOfSelectedItem)]
        if preferences.recentChangesPeriod != period {
            preferences.recentChangesPeriod = period
            // A period chosen replaces the moment marked.
            preferences.recentChangesMark = nil
        }
        if preferences.highlightsRecentChanges != (recentBox.state == .on) {
            preferences.highlightsRecentChanges = recentBox.state == .on
        }
    }
}
