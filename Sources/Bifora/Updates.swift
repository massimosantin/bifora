import AppKit
import BiforaCore
import Sparkle

/// Automatic updates, with Sparkle: the list of versions (`appcast.xml` of
/// the repository) is read now and then; a new version, signed with the
/// key of Bifora, is downloaded, checked and installed on request.
@MainActor
final class Updates: NSObject {
    static let shared = Updates()

    private var controller: SPUStandardUpdaterController?

    /// Only a real copy of the app, with the address of the list and the
    /// key in its Info.plist, updates itself: not a build run from the
    /// terminal, nor a scripted check.
    var isAvailable: Bool { controller != nil }

    var updater: SPUUpdater? { controller?.updater }

    func start() {
        let info = Bundle.main.infoDictionary ?? [:]
        let environment = ProcessInfo.processInfo.environment
        var scripted = environment["BIFORA_SNAPSHOT"] != nil
        #if DEBUG
        // The scripted check of an update asks for the updater.
        if environment["BIFORA_TEST_UPDATES"] != nil { scripted = false }
        #endif
        guard Bundle.main.bundleURL.pathExtension == "app", info["SUFeedURL"] != nil, info["SUPublicEDKey"] != nil,
              !scripted else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    /// Bifora → Check for Updates.
    @objc func checkForUpdates(_ sender: Any?) {
        controller?.checkForUpdates(sender)
    }

    var canCheck: Bool { updater?.canCheckForUpdates == true }
}

extension Updates: SPUUpdaterDelegate {
    #if DEBUG
    // What the scripted check of an update reports.
    private nonisolated func log(_ text: String) {
        FileHandle.standardError.write(Data("sparkle: \(text)\n".utf8))
    }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        log("found \(item.displayVersionString) (\(item.versionString))")
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        log("no update: \(error.localizedDescription)")
    }

    nonisolated func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        log("downloaded \(item.displayVersionString)")
    }

    nonisolated func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) {
        log("extracted \(item.displayVersionString)")
    }

    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock: @escaping () -> Void) -> Bool {
        log("will install \(item.displayVersionString) on quit")
        return false
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        log("aborted: \(error.localizedDescription) \((error as NSError).userInfo)")
    }

    nonisolated func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        log("cycle finished: \(error?.localizedDescription ?? "ok")")
    }
    #endif
}

extension Updates: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action == #selector(checkForUpdates(_:)) ? canCheck : true
    }
}

/// Settings → Updates.
final class UpdatesSettingsViewController: SettingsSectionViewController {
    private let automaticBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let installBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let checkButton = NSButton(title: "", target: nil, action: nil)
    private let lastLabel = NSTextField(labelWithString: "")

    override func loadView() {
        automaticBox.title = L("Controlla automaticamente se c'è una nuova versione")
        installBox.title = L("Scarica e installa da solo gli aggiornamenti")
        for box in [automaticBox, installBox] {
            box.target = self
            box.action = #selector(changed(_:))
        }
        checkButton.title = L("Controlla ora")
        checkButton.bezelStyle = .rounded
        checkButton.target = Updates.shared
        checkButton.action = #selector(Updates.checkForUpdates(_:))
        lastLabel.textColor = .secondaryLabelColor

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        addRow(L("Versione:"), NSTextField(labelWithString: version))
        addRow(nil, automaticBox)
        addRow(nil, installBox)
        addRow(nil, checkButton)
        addRow(nil, lastLabel)
        addRow(nil, note(L("Bifora legge l'elenco delle versioni dal suo repository su GitHub; ogni versione è firmata, e una che non porta la firma di Bifora non viene installata.")))
        finishLayout(width: 560)
        reload()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        reload()
    }

    private func reload() {
        let updater = Updates.shared.updater
        automaticBox.state = updater?.automaticallyChecksForUpdates == true ? .on : .off
        installBox.state = updater?.automaticallyDownloadsUpdates == true ? .on : .off
        automaticBox.isEnabled = updater != nil
        installBox.isEnabled = updater?.automaticallyChecksForUpdates == true && updater?.allowsAutomaticUpdates == true
        checkButton.isEnabled = Updates.shared.canCheck
        if updater == nil {
            lastLabel.stringValue = L("Questa copia di Bifora non si aggiorna da sola: è stata compilata senza l'indirizzo dell'elenco delle versioni.")
        } else if let date = updater?.lastUpdateCheckDate {
            lastLabel.stringValue = L("Ultimo controllo: %@", date.formatted(date: .abbreviated, time: .shortened))
        } else {
            lastLabel.stringValue = L("Nessun controllo ancora.")
        }
    }

    @objc private func changed(_ sender: Any?) {
        guard let updater = Updates.shared.updater else { return }
        updater.automaticallyChecksForUpdates = automaticBox.state == .on
        updater.automaticallyDownloadsUpdates = installBox.state == .on && automaticBox.state == .on
        reload()
    }
}
