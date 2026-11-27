import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        let controller = MainWindowController()
        mainWindowController = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        #if DEBUG
        runSnapshotIfRequested()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        mainWindowController?.saveState()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    #if DEBUG
    /// Debug aid for checking the UI without screen recording:
    /// `BIFORA_SNAPSHOT=/path/out.png` renders the window to a PNG and quits.
    /// `BIFORA_ACTIONS=markAll:,sortBySize:` first sends those commands
    /// down the responder chain, one every half second, exactly as the menus
    /// do. `BIFORA_ANSWERS=a|b` answers the text prompts they open
    /// (see `DebugScript`).
    private func runSnapshotIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["BIFORA_SNAPSHOT"] else { return }
        let actions = (environment["BIFORA_ACTIONS"] ?? "")
            .split(separator: ",").map(String.init)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.runScripted(actions[...], snapshotPath: path)
        }
    }

    private func runScripted(_ actions: ArraySlice<String>, snapshotPath: String) {
        if let action = actions.first {
            if !NSApp.sendAction(Selector(action), to: nil, from: nil) {
                FileHandle.standardError.write(Data("Nessun destinatario per \(action)\n".utf8))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.runScripted(actions.dropFirst(), snapshotPath: snapshotPath)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let view = self?.mainWindowController?.window?.contentView,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                exit(1)
            }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let png = bitmap.representation(using: .png, properties: [:])
            try? png?.write(to: URL(fileURLWithPath: snapshotPath))
            exit(0)
        }
    }
    #endif
}
