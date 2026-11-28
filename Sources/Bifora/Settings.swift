import AppKit
import BiforaCore

/// One section of the settings window.
struct SettingsSection {
    let identifier: String
    let title: String
    /// SF Symbol shown in the toolbar of the window.
    let symbol: String
    let makeViewController: @MainActor () -> NSViewController
}

/// The settings window: one tab per section, as in the standard macOS
/// settings windows.
@MainActor
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    /// Every section of the window. A new one only needs to be added here:
    /// they are shown in the alphabetical order of their titles, in the
    /// language of the interface.
    static var sections: [SettingsSection] {
        [
            SettingsSection(identifier: "columns", title: L("Colonne"), symbol: "tablecells") {
                ColumnsSettingsViewController()
            },
            SettingsSection(identifier: "formats", title: L("Formati"), symbol: "textformat.123") {
                FormatsSettingsViewController()
            },
            SettingsSection(identifier: "git", title: "Git", symbol: "arrow.triangle.branch") {
                GitSettingsViewController()
            },
            SettingsSection(identifier: "language", title: L("Lingua"), symbol: "globe") {
                LanguageSettingsViewController()
            },
            SettingsSection(identifier: "bookmarks", title: L("Segnalibri"), symbol: "star") {
                BookmarksSettingsViewController()
            },
            SettingsSection(identifier: "terminal", title: L("Terminale"), symbol: "terminal") {
                TerminalSettingsViewController()
            },
            SettingsSection(identifier: "developers", title: L("Per sviluppatori"), symbol: "chevron.left.forwardslash.chevron.right") {
                DeveloperSettingsViewController()
            },
        ].sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private let tabs = NSTabViewController()

    private init() {
        tabs.tabStyle = .toolbar
        for section in Self.sections {
            let controller = section.makeViewController()
            // The window takes the title of the section on show.
            controller.title = section.title
            let item = NSTabViewItem(viewController: controller)
            item.identifier = section.identifier
            item.label = section.title
            item.image = NSImage(systemSymbolName: section.symbol, accessibilityDescription: section.title)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.title = L("Impostazioni")
        super.init(window: window)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Shows the section with the given identifier.
    func select(_ identifier: String) {
        if let index = tabs.tabViewItems.firstIndex(where: { $0.identifier as? String == identifier }) {
            tabs.selectedTabViewItemIndex = index
        }
    }

    /// Shows the columns of one side.
    func showColumns(of side: PanelSide) {
        show()
        select("columns")
        let item = tabs.tabViewItems.first { $0.identifier as? String == "columns" }
        (item?.viewController as? ColumnsSettingsViewController)?.side = side
    }
}

/// Common layout of a section: rows of "label: control".
@MainActor
class SettingsSectionViewController: NSViewController {
    private var rows: [[NSView]] = []
    private var grid: NSGridView?

    func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        return label
    }

    func note(_ text: String) -> NSTextField {
        let note = NSTextField(wrappingLabelWithString: text)
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 360
        return note
    }

    func popUp(_ titles: [String], action: Selector) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.addItems(withTitles: titles)
        button.target = self
        button.action = action
        return button
    }

    func addRow(_ title: String?, _ control: NSView) {
        rows.append([title.map { label($0) } ?? NSGridCell.emptyContentView, control])
    }

    /// Call at the end of `loadView`, after adding the rows.
    func finishLayout(width: CGFloat) {
        let grid = NSGridView(views: rows)
        self.grid = grid
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 10
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.rowAlignment = .firstBaseline
        let root = NSView()
        root.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            grid.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),
            grid.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            grid.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -24),
            root.widthAnchor.constraint(equalToConstant: width),
        ])
        view = root
        // The window is as tall as the section needs, no more.
        root.layoutSubtreeIfNeeded()
        preferredContentSize = root.fittingSize
    }

    /// Puts the row of a tall control (a list) at the top of its label.
    func placeAtTop(_ control: NSView) {
        guard let row = grid?.cell(for: control)?.row else { return }
        row.rowAlignment = .none
        row.yPlacement = .top
    }

    /// Shows or hides the row of `control`, and the window follows.
    func setRow(of control: NSView, hidden: Bool) {
        guard let row = grid?.cell(for: control)?.row, row.isHidden != hidden else { return }
        row.isHidden = hidden
        view.layoutSubtreeIfNeeded()
        preferredContentSize = view.fittingSize
    }
}

/// Dates, numbers and file sizes. These do not follow the language: an
/// English interface can show dates the Italian way, and the other way round.
final class FormatsSettingsViewController: SettingsSectionViewController, NSTextFieldDelegate {
    private var datePopUp = NSPopUpButton()
    private var numberPopUp = NSPopUpButton()
    private var sizePopUp = NSPopUpButton()
    private let patternField = NSTextField()
    private let example = NSTextField(labelWithString: "")

    /// Shown in the choices and in the example: a day above 12, so that
    /// day and month cannot be mistaken, and an afternoon hour.
    private let sampleDate: Date = {
        var components = DateComponents(year: Calendar.current.component(.year, from: Date()), month: 12, day: 31)
        components.hour = 23
        components.minute = 59
        return Calendar.current.date(from: components) ?? Date()
    }()
    private let sampleSize: Int64 = 1_234_567

    override func loadView() {
        datePopUp = popUp([], action: #selector(changed(_:)))
        numberPopUp = popUp([], action: #selector(changed(_:)))
        sizePopUp = popUp([], action: #selector(changed(_:)))
        patternField.delegate = self
        patternField.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        patternField.placeholderString = DateStyle.dayMonthYear.pattern
        patternField.widthAnchor.constraint(equalToConstant: 220).isActive = true

        addRow(L("Date:"), datePopUp)
        addRow(L("Modello:"), patternField)
        addRow(nil, note(L("Nel modello: d giorno, M mese, y anno, H ora (h con AM/PM, a), m minuti, s secondi.")))
        addRow(L("Numeri:"), numberPopUp)
        addRow(L("Dimensioni dei file:"), sizePopUp)
        addRow(L("Esempio:"), example)
        finishLayout(width: 560)
        reload()
        NotificationCenter.default.addObserver(
            self, selector: #selector(formatsChanged(_:)), name: Preferences.formatsDidChange, object: nil)
    }

    @objc private func formatsChanged(_ notification: Notification) {
        reload()
    }

    /// Rebuilds the choices, whose examples depend on the other choices,
    /// and shows the current settings.
    private func reload() {
        let settings = Preferences.shared.formats

        func dateExample(_ style: DateStyle) -> String {
            var sample = settings
            sample.dateStyle = style
            return FileFormatter(sample, locale: Preferences.shared.formatter.locale).date(sampleDate)
        }
        datePopUp.removeAllItems()
        for style in DateStyle.allCases {
            switch style {
            case .system: datePopUp.addItem(withTitle: L("Del sistema (%@)", dateExample(style)))
            case .custom: datePopUp.addItem(withTitle: L("Personalizzato"))
            default: datePopUp.addItem(withTitle: dateExample(style))
            }
        }
        datePopUp.selectItem(at: DateStyle.allCases.firstIndex(of: settings.dateStyle) ?? 0)
        patternField.isEnabled = settings.dateStyle == .custom
        if patternField.currentEditor() == nil { patternField.stringValue = settings.customDatePattern }

        func numberExample(_ style: NumberStyle) -> String {
            var sample = settings
            sample.numberStyle = style
            return FileFormatter(sample, locale: Preferences.shared.formatter.locale).decimalNumber(1234.56, maxDecimals: 2)
        }
        numberPopUp.removeAllItems()
        for style in NumberStyle.allCases {
            numberPopUp.addItem(withTitle: style == .system ? L("Del sistema (%@)", numberExample(style)) : numberExample(style))
        }
        numberPopUp.selectItem(at: NumberStyle.allCases.firstIndex(of: settings.numberStyle) ?? 0)

        func sizeExample(_ style: SizeStyle) -> String {
            var sample = settings
            sample.sizeStyle = style
            return FileFormatter(sample, locale: Preferences.shared.formatter.locale).columnSize(sampleSize)
        }
        sizePopUp.removeAllItems()
        sizePopUp.addItem(withTitle: L("Abbreviate (%@)", sizeExample(.abbreviated)))
        sizePopUp.addItem(withTitle: L("In byte (%@)", sizeExample(.bytes)))
        sizePopUp.selectItem(at: SizeStyle.allCases.firstIndex(of: settings.sizeStyle) ?? 0)

        let formatter = Preferences.shared.formatter
        example.stringValue = "\(formatter.date(sampleDate))   ·   \(formatter.size(sampleSize))"
    }

    @objc private func changed(_ sender: Any?) {
        var settings = Preferences.shared.formats
        settings.dateStyle = DateStyle.allCases[max(0, datePopUp.indexOfSelectedItem)]
        settings.numberStyle = NumberStyle.allCases[max(0, numberPopUp.indexOfSelectedItem)]
        settings.sizeStyle = SizeStyle.allCases[max(0, sizePopUp.indexOfSelectedItem)]
        settings.customDatePattern = patternField.stringValue
        Preferences.shared.formats = settings
        reload()
        if settings.dateStyle == .custom, sender as? NSPopUpButton === datePopUp {
            view.window?.makeFirstResponder(patternField)
        }
    }

    /// The pattern applies while it is typed.
    func controlTextDidChange(_ notification: Notification) {
        changed(patternField)
    }
}

/// What the panels show inside a git repository.
final class GitSettingsViewController: SettingsSectionViewController {
    private let statusBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    override func loadView() {
        statusBox.title = L("Mostra lo stato di git nei pannelli")
        statusBox.target = self
        statusBox.action = #selector(changed(_:))
        statusBox.state = Preferences.shared.showsGitStatus ? .on : .off

        addRow(nil, statusBox)
        addRow(nil, note(L("Nelle cartelle di un repository: il branch accanto al percorso, una colonna con lo stato di ogni file e i file ignorati attenuati.")))
        if Git.executable == nil {
            statusBox.isEnabled = false
            addRow(nil, note(L("Su questo Mac git non è installato: lo installano Xcode e i Command Line Tools di Apple.")))
        }
        finishLayout(width: 560)
    }

    @objc private func changed(_ sender: Any?) {
        Preferences.shared.showsGitStatus = statusBox.state == .on
    }
}

/// The language of the interface.
final class LanguageSettingsViewController: SettingsSectionViewController {
    private var languagePopUp = NSPopUpButton()
    private let restartButton = NSButton(title: "", target: nil, action: nil)

    /// Preference values, in the order of the choices. Languages are named
    /// in the language itself, so they are not translated.
    private let choices: [(value: String, title: String)] = [
        (Localization.system, L("Lingua del sistema")),
        ("en", "English"),
        ("it", "Italiano"),
    ]

    override func loadView() {
        languagePopUp = popUp(choices.map(\.title), action: #selector(changed(_:)))
        restartButton.title = L("Riavvia ora")
        restartButton.bezelStyle = .rounded
        restartButton.target = self
        restartButton.action = #selector(restart(_:))

        addRow(L("Lingua:"), languagePopUp)
        addRow(nil, note(L("La nuova lingua viene usata dal prossimo avvio di Bifora.")))
        addRow(nil, restartButton)
        finishLayout(width: 560)
        reload()
    }

    private func reload() {
        let current = Preferences.shared.language
        languagePopUp.selectItem(at: choices.firstIndex { $0.value == current } ?? 0)
        // Nothing to restart for until another language has been chosen.
        restartButton.isEnabled = Preferences.shared.languageAfterRestart != Localization.language
    }

    @objc private func changed(_ sender: Any?) {
        Preferences.shared.language = choices[max(0, languagePopUp.indexOfSelectedItem)].value
        reload()
    }

    @objc private func restart(_ sender: Any?) {
        (NSApp.delegate as? AppDelegate)?.relaunch()
    }
}

/// What is there for whoever writes software. Each feature that changes
/// how Bifora behaves is turned on here.
final class DeveloperSettingsViewController: SettingsSectionViewController, NSTextFieldDelegate {
    private let viewerBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let coloursBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let numbersBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let wrapBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let recentBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let secretsBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private var periodPopUp = NSPopUpButton()
    private var contextPopUp = NSPopUpButton()
    private var editorPopUp = NSPopUpButton()
    private var agentPopUp = NSPopUpButton()
    private let agentField = NSTextField()
    private var agentFolderPopUp = NSPopUpButton()
    /// The editors in the order of the choices, nil for the one of the
    /// system; "Other application…" follows them.
    private var editors: [Editor?] = []

    private static func periodTitle(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<3600: return L("Ultimi %d minuti", Int(seconds / 60))
        case 3600: return L("Ultima ora")
        case ..<(24 * 3600): return L("Ultime %d ore", Int(seconds / 3600))
        default: return L("Ultime 24 ore")
        }
    }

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
        addRow(L("Visualizzatore:"), viewerBox)
        addRow(nil, note(L("Al posto di Quick Look: il testo con i colori della sintassi e i numeri di riga, la vista esadecimale, JSON e property list impaginati, i file che crescono seguiti come con tail -f. Immagini, PDF, audio e video restano in Quick Look. Il visualizzatore si apre anche dal menu File, con Visualizza con Bifora.")))
        addRow(L("Testo:"), coloursBox)
        addRow(nil, numbersBox)
        addRow(nil, wrapBox)
        addRow(nil, note(L("Valgono nel visualizzatore e, tranne l'andare a capo, anche nel confronto dei file (File → Confronta file, ⇧F3). Con ⌘+ e ⌘− si cambia la dimensione del testo.")))
        editorPopUp = popUp([], action: #selector(editorChanged(_:)))
        addRow(L("Editor:"), editorPopUp)
        addRow(nil, note(L("F4 apre nell'editor i file segnati, o quello sotto il cursore; ⌥F4 apre come progetto la cartella sotto il cursore, o il repository in cui si è. Nel visualizzatore e nel confronto F4 apre il file alla riga in cui si è, negli editor che lo permettono (Visual Studio Code, Cursor, Zed, Xcode, TextMate, Sublime Text, BBEdit, gli IDE JetBrains).")))
        agentPopUp = popUp(AgentPreset.known.map { "\($0.name) (\($0.command))" } + [L("Altro comando")],
                           action: #selector(agentChosen(_:)))
        agentField.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        agentField.target = self
        agentField.delegate = self
        agentField.action = #selector(agentTyped(_:))
        agentField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        agentFolderPopUp = popUp([L("La cartella del pannello"), L("La radice del repository")], action: #selector(agentFolderChosen(_:)))
        addRow(L("Agente:"), agentPopUp)
        addRow(L("Comando:"), agentField)
        addRow(L("Parte da:"), agentFolderPopUp)
        addRow(nil, note(L("Comandi → Avvia l'agente qui (⌃⌘A) esegue il comando nel terminale scelto nella sezione Terminale, con la configurazione della tua shell, come se lo scrivessi tu: l'agente deve essere installato. Nel comando si possono aggiungere opzioni, per esempio claude --continue.")))
        secretsBox.title = L("Segnala i file con segreti e avvisa prima che escano da qui")
        secretsBox.target = self
        secretsBox.action = #selector(secretsChanged(_:))
        addRow(L("Segreti:"), secretsBox)
        addRow(nil, note(L("I file come .env, le chiavi private, i certificati e le credenziali hanno il nome in viola. Prima di copiarli come contesto, mandarli su un server SFTP, metterli in un archivio o aggiungerli allo stage di git, Bifora chiede conferma; nei file piccoli riconosce anche chiavi e token di AWS, GitHub, OpenAI, Anthropic, Slack, Google e Stripe.")))
        recentBox.title = L("Evidenzia i file modificati da poco")
        recentBox.target = self
        recentBox.action = #selector(recentChanged(_:))
        periodPopUp = popUp(RecentChanges.periods.map(Self.periodTitle), action: #selector(recentChanged(_:)))
        addRow(L("Modifiche:"), recentBox)
        addRow(L("Periodo:"), periodPopUp)
        addRow(nil, note(L("Le righe dei file modificati nel periodo, e delle cartelle che ne contengono, hanno lo sfondo giallo; la riga di stato dice quanti sono. Con Vista → Evidenzia le modifiche da adesso contano solo quelle fatte da quel momento: comodo prima di lasciar lavorare un agente o di avviare una build.")))
        contextPopUp = popUp([L("Markdown"), L("XML, con i tag <document>")], action: #selector(contextChanged(_:)))
        addRow(L("Copia come contesto:"), contextPopUp)
        addRow(nil, note(L("File → Copia come contesto (⌥⇧⌘C) mette negli appunti i file segnati con il loro percorso, pronti da incollare in una chat con un modello linguistico. Le cartelle portano i file che contengono: in un repository quelli che git non ignora, altrove tutti tranne i nascosti e le cartelle delle dipendenze e delle build. Restano fuori i file binari e quelli oltre 256 KB; il testo si ferma a 1 MB.")))
        finishLayout(width: 560)
        reload()
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged(_:)), name: Preferences.viewerDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged(_:)), name: Preferences.recentChangesDidChange, object: nil)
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

    private func reload() {
        let preferences = Preferences.shared
        viewerBox.state = preferences.usesBuiltInViewer ? .on : .off
        coloursBox.state = preferences.viewerColours ? .on : .off
        numbersBox.state = preferences.viewerLineNumbers ? .on : .off
        wrapBox.state = preferences.viewerWraps ? .on : .off
        recentBox.state = preferences.highlightsRecentChanges ? .on : .off
        periodPopUp.selectItem(at: RecentChanges.periods.firstIndex(of: preferences.recentChangesPeriod) ?? 1)
        periodPopUp.isEnabled = preferences.highlightsRecentChanges
        contextPopUp.selectItem(at: preferences.contextFormat == .xml ? 1 : 0)
        secretsBox.state = preferences.protectsSecrets ? .on : .off
        reloadEditors()
        reloadAgent()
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
