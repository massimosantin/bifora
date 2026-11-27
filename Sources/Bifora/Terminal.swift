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
    private var terminalPopUp = NSPopUpButton()
    private let missingNote = NSTextField(wrappingLabelWithString: "")
    /// The terminals in the order of the choices; "Other application…"
    /// follows them.
    private var choices: [TerminalApp] = []

    override func loadView() {
        terminalPopUp = popUp([], action: #selector(changed(_:)))
        missingNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        missingNote.textColor = .systemOrange
        missingNote.preferredMaxLayoutWidth = 360

        addRow(L("Terminale:"), terminalPopUp)
        addRow(nil, missingNote)
        addRow(nil, note(L("Esegue i comandi di «Esegui nel Terminale» (⇧↩ nella riga di comando) e apre «Apri il Terminale qui» (⌥⌘T). Un'applicazione che Bifora non conosce riceve lo script da aprire, come quando lo si apre dal Finder.")))
        finishLayout(width: 560)
        reload()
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
