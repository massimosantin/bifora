import AppKit
import BiforaCore

/// Starts the terminal chosen in the settings on a script of
/// `TerminalScript`.
@MainActor
enum TerminalLauncher {
    /// The application of a terminal, if it is installed.
    static func url(of terminal: TerminalApp) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminal.bundleIdentifier)
    }

    /// The terminal chosen in the settings, as Bifora knows it. An
    /// application that is not one of the known terminals is named as
    /// Finder names it.
    static var chosen: TerminalApp {
        terminal(withIdentifier: Preferences.shared.terminalIdentifier)
    }

    static func terminal(withIdentifier identifier: String) -> TerminalApp {
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
            .map { FileManager.default.displayName(atPath: $0.path) }
            .map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 }
        return TerminalApp.with(bundleIdentifier: identifier, name: name ?? identifier)
    }

    /// The known terminals installed on this Mac, Terminal first.
    static var installed: [TerminalApp] {
        TerminalApp.known.filter { url(of: $0) != nil }
    }

    /// Runs `script` in the chosen terminal; in Terminal when that one is
    /// no longer installed. False when nothing could be started.
    @discardableResult
    static func run(script: URL) -> Bool {
        var terminal = chosen
        var application = url(of: terminal)
        if application == nil {
            terminal = TerminalApp.with(bundleIdentifier: TerminalApp.defaultIdentifier, name: "Terminal")
            application = url(of: terminal)
        }
        guard let application else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        if let arguments = terminal.arguments(script: script) {
            configuration.arguments = arguments
            configuration.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: application, configuration: configuration) { _, error in
                if let error { Task { @MainActor in Prompt.error(error) } }
            }
        } else {
            NSWorkspace.shared.open([script], withApplicationAt: application, configuration: configuration) { _, error in
                if let error { Task { @MainActor in Prompt.error(error) } }
            }
        }
        return true
    }
}

/// Which terminal runs the commands sent to the terminal.
final class TerminalSettingsViewController: SettingsSectionViewController {
    private var modePopUp = NSPopUpButton()
    private var terminalPopUp = NSPopUpButton()
    private let missingNote = NSTextField(wrappingLabelWithString: "")
    /// The terminals in the order of the choices; "Other application…"
    /// follows them.
    private var choices: [TerminalApp] = []

    override func loadView() {
        modePopUp = popUp([L("Nel terminale integrato"), L("Nell'output dei comandi")], action: #selector(modeChanged(_:)))
        modePopUp.selectItem(at: Preferences.shared.commandLineMode == .terminal ? 0 : 1)
        addRow(L("Riga di comando:"), modePopUp)
        addRow(nil, note(L("Il terminale integrato è una shell vera sotto i pannelli, sempre aperta: vi, top e le domande funzionano, e un cd sposta il pannello. L'output dei comandi esegue ogni riga per conto suo e ne mostra l'output con il codice di uscita. Ctrl+O mostra quello scelto, Ctrl+Maiusc+O l'altro.")))
        terminalPopUp = popUp([], action: #selector(changed(_:)))
        missingNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        missingNote.textColor = .systemOrange
        missingNote.preferredMaxLayoutWidth = 360

        addRow(L("Terminale esterno:"), terminalPopUp)
        addRow(nil, missingNote)
        addRow(nil, note(L("Esegue i comandi di «Esegui nel Terminale» (⇧↩ nella riga di comando) e apre «Apri il Terminale qui» (⌥⌘T). Un'applicazione che Bifora non conosce riceve lo script da aprire, come quando lo si apre dal Finder.")))

        installButton.title = L("Installa il comando bifora…")
        installButton.bezelStyle = .rounded
        installButton.target = self
        installButton.action = #selector(installCommand(_:))
        installButton.toolTip = L("Crea in una cartella del PATH il collegamento bifora a questa app. Poi, da un terminale, bifora -l apre la cartella corrente in una nuova scheda a sinistra, bifora -r a destra, bifora --help dice il resto.")
        commandNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        commandNote.textColor = .secondaryLabelColor
        commandNote.preferredMaxLayoutWidth = 360
        addRow(L("Comando bifora:"), installButton)
        addRow(nil, commandNote)
        finishLayout(width: 560)
        reload()
        reloadCommand()
    }

    @objc private func modeChanged(_ sender: Any?) {
        Preferences.shared.commandLineMode = modePopUp.indexOfSelectedItem == 0 ? .terminal : .output
    }

    // MARK: - The bifora command

    private let installButton = NSButton()
    private let commandNote = NSTextField(wrappingLabelWithString: "")

    private static var executable: String { Bundle.main.executableURL?.path ?? CommandLine.arguments[0] }

    /// The PATH of the user's login shell: the app, opened from Finder, has
    /// only the system's.
    nonisolated static func loginShellPath() -> String {
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-l", "-i", "-c", "printf '\\n__BIFORA_PATH__%s\\n' \"$PATH\""]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        var path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        guard (try? process.run()) != nil else { return path }
        let deadline = Date().addingTimeInterval(8)
        while process.isRunning && Date() < deadline { usleep(50_000) }
        if process.isRunning { process.terminate() }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if let line = text.components(separatedBy: "\n").last(where: { $0.hasPrefix("__BIFORA_PATH__") }) {
            path = String(line.dropFirst("__BIFORA_PATH__".count))
        }
        return path
    }

    /// Says whether `bifora` is there and where it leads.
    private func reloadCommand() {
        let executable = Self.executable
        commandNote.stringValue = L("Lettura del PATH…")
        DispatchQueue.global(qos: .userInitiated).async {
            let path = Self.loginShellPath()
            let found = CommandLineTool.installed(path: path)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let found {
                    let shown = (found.link as NSString).abbreviatingWithTildeInPath
                    if found.target == nil {
                        self.commandNote.stringValue = L("%@ non è un collegamento a Bifora: non viene toccato.", shown)
                    } else if found.target == executable
                        || found.target.map({ URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }) == URL(fileURLWithPath: executable).resolvingSymlinksInPath().path {
                        self.commandNote.stringValue = L("Installato in %@. Prova bifora --help nel terminale.", shown)
                    } else {
                        self.commandNote.stringValue = L("%@ porta a un'altra copia di Bifora: %@", shown,
                                                         (found.target.map { ($0 as NSString).abbreviatingWithTildeInPath }) ?? "")
                    }
                    self.installButton.title = L("Reinstalla il comando bifora…")
                } else {
                    self.commandNote.stringValue = L("Con il comando, bifora -l apre la cartella del terminale in una nuova scheda a sinistra.")
                    self.installButton.title = L("Installa il comando bifora…")
                }
                #if DEBUG
                FileHandle.standardError.write(Data("bifora: \(self.commandNote.stringValue)\n".utf8))
                #endif
            }
        }
    }

    @objc private func installCommand(_ sender: Any?) {
        installButton.isEnabled = false
        DispatchQueue.global(qos: .userInitiated).async {
            let path = Self.loginShellPath()
            let candidates = CommandLineTool.candidates(path: path, home: NSHomeDirectory()) { FileManager.default.isWritableFile(atPath: $0) }
            DispatchQueue.main.async { [weak self] in
                self?.installButton.isEnabled = true
                self?.install(into: candidates)
            }
        }
    }

    private func install(into candidates: [String]) {
        let executable = Self.executable
        guard !candidates.isEmpty else {
            let command = "sudo ln -sf " + ShellQuote.quote(executable) + " /usr/local/bin/bifora"
            let alert = NSAlert()
            alert.messageText = L("Nessuna cartella del PATH in cui scrivere")
            alert.informativeText = L("Esegui nel Terminale, con la tua password:") + "\n\n" + command
            alert.addButton(withTitle: L("Copia il comando"))
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Installare il comando bifora?")
        alert.informativeText = L("Viene creato un collegamento a questa copia di Bifora nella cartella scelta, che è nel tuo PATH.")
        let folders = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 26), pullsDown: false)
        folders.addItems(withTitles: candidates.map { ($0 as NSString).abbreviatingWithTildeInPath })
        alert.accessoryView = folders
        alert.addButton(withTitle: L("Installa"))
        alert.addButton(withTitle: L("Annulla"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try CommandLineTool.install(executable: executable, in: candidates[max(0, folders.indexOfSelectedItem)])
        } catch {
            Prompt.error(error)
        }
        reloadCommand()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        // Terminals may have been installed or removed in the meantime.
        reload()
    }

    private func reload() {
        let current = TerminalLauncher.chosen
        choices = TerminalLauncher.installed
        if !choices.contains(where: { $0.bundleIdentifier == current.bundleIdentifier }) {
            choices.append(current)
        }
        terminalPopUp.removeAllItems()
        for terminal in choices {
            terminalPopUp.addItem(withTitle: terminal.name)
            let item = terminalPopUp.lastItem
            if let url = TerminalLauncher.url(of: terminal) {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                item?.image = icon
            }
        }
        terminalPopUp.menu?.addItem(.separator())
        terminalPopUp.addItem(withTitle: L("Altra applicazione…"))
        terminalPopUp.selectItem(at: choices.firstIndex { $0.bundleIdentifier == current.bundleIdentifier } ?? 0)

        let missing = TerminalLauncher.url(of: current) == nil
        missingNote.stringValue = missing ? L("%@ non è installato su questo Mac: si usa Terminale.", current.name) : ""
        setRow(of: missingNote, hidden: !missing)
    }

    @objc private func changed(_ sender: Any?) {
        let index = terminalPopUp.indexOfSelectedItem
        if choices.indices.contains(index) {
            Preferences.shared.terminalIdentifier = choices[index].bundleIdentifier
            reload()
        } else {
            chooseOtherApplication()
        }
    }

    private func chooseOtherApplication() {
        let panel = NSOpenPanel()
        panel.title = L("Scegli il terminale")
        panel.prompt = L("Scegli")
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                if response == .OK, let url = panel.url {
                    if let identifier = Bundle(url: url)?.bundleIdentifier {
                        Preferences.shared.terminalIdentifier = identifier
                    } else {
                        NSSound.beep()
                    }
                }
                self?.reload()
            }
        }
    }
}
