import AppKit
import BiforaCore
import Darwin

/// Where each running Bifora listens for the `bifora` command: a socket
/// named after its process, in a folder only this user can open.
enum LaunchChannel {
    static var folder: String { "/tmp/bifora-ctl-\(getuid())" }

    static func path(for pid: pid_t) -> String { folder + "/\(pid).sock" }

    /// The preferences key where the Bifora that was active last writes
    /// its process and the moment.
    static let lastActiveKey = "lastActiveInstance"
}

/// The app's end: it listens while Bifora runs, notes when it becomes the
/// active app, and opens what the command asks.
@MainActor
final class LaunchControl {
    static let shared = LaunchControl()

    weak var window: MainWindowController?
    private var listener: MCPSocketListener?

    func start() {
        removeStaleSockets()
        let listener = MCPSocketListener(path: LaunchChannel.path(for: getpid())) { name, arguments in
            guard name == "open", let text = arguments["request"] as? String, let request = LaunchRequest.decode(text) else {
                return .failure("Bad request")
            }
            return DispatchQueue.main.sync {
                MainActor.assumeIsolated { LaunchControl.shared.open(request) }
            }
        }
        do {
            try listener.start()
            self.listener = listener
        } catch {
            NSLog("Bifora: the command line channel could not start: %@", error.localizedDescription)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(becameActive(_:)), name: NSApplication.didBecomeActiveNotification, object: nil)
        noteActive()
    }

    func stop() {
        listener?.stop()
        listener = nil
    }

    @objc private func becameActive(_ notification: Notification) { noteActive() }

    /// The command picks this Bifora when none is in front.
    private func noteActive() {
        UserDefaults.standard.set(["pid": Int(getpid()), "time": Date().timeIntervalSince1970], forKey: LaunchChannel.lastActiveKey)
    }

    /// Sockets left by a Bifora that ended without removing its own.
    private func removeStaleSockets() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: LaunchChannel.folder)) ?? []
        for name in names where name.hasSuffix(".sock") {
            guard let pid = Int32(name.dropLast(5)), pid != getpid() else { continue }
            if kill(pid, 0) != 0 && errno == ESRCH { unlink(LaunchChannel.folder + "/" + name) }
        }
    }

    /// Shows what was asked, Bifora in front.
    func open(_ request: LaunchRequest) -> MCPToolResult {
        guard let window else { return .failure("Bifora has no window open.") }
        let result = window.openFromCommandLine(request)
        window.window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        return result
    }
}

/// The program started as `bifora`: it hands the request to the Bifora in
/// front, or to the one used last, or opens Bifora with it; then it ends.
/// It never stays running beside the app.
enum LaunchCommandLine {
    /// The app this program belongs to, also when it is run through a link.
    private static var bundleURL: URL {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(getpid(), &buffer, UInt32(buffer.count))
        let executable = length > 0 ? URL(fileURLWithPath: String(cString: buffer)) : URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        // …/Bifora.app/Contents/MacOS/Bifora
        return executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The language of the app, with the translations of its bundle: run
    /// through a link, `Bundle.main` is the folder of the link, where there
    /// are neither the translations nor the preferences of Bifora.
    static func applyLanguage() {
        let bundle = Bundle(url: bundleURL) ?? .main
        let identifier = bundle.bundleIdentifier ?? "it.santin.Bifora"
        let defaults = Bundle.main.bundleIdentifier == identifier ? UserDefaults.standard : UserDefaults(suiteName: identifier)
        let preference = defaults?.string(forKey: Preferences.Key.language)
        Localization.use(Localization.resolve(preference: preference, preferredLanguages: Locale.preferredLanguages), in: bundle)
    }

    private static func write(_ text: String, error: Bool = false) {
        (error ? FileHandle.standardError : FileHandle.standardOutput).write(Data((text + "\n").utf8))
    }

    static func run() -> Int32 {
        let bundle = bundleURL
        let identifier = Bundle(url: bundle)?.bundleIdentifier ?? "it.santin.Bifora"
        switch LaunchArguments.parse(Array(CommandLine.arguments.dropFirst()), workingDirectory: FileManager.default.currentDirectoryPath) {
        case .help:
            write(LaunchArguments.usage)
            return 0
        case .version:
            let version = Bundle(url: bundle)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            write("Bifora \(version)")
            return 0
        case .failure(let message):
            write("bifora: " + message, error: true)
            write(L("Scrivi bifora --help per l'aiuto."), error: true)
            return 2
        case .request(let request):
            let missing = request.localPaths.filter { !FileManager.default.fileExists(atPath: $0) }
            guard missing.isEmpty else {
                for path in missing { write("bifora: " + L("non esiste: %@", path), error: true) }
                return 1
            }
            return deliver(request, bundle: bundle, identifier: identifier)
        }
    }

    /// The Bifora in front if it is one, else the one active last, else
    /// the one started last; nil when none listens.
    private static func chooseInstance(identifier: String) -> NSRunningApplication? {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter {
            $0.processIdentifier != getpid() && !$0.isTerminated
                && FileManager.default.fileExists(atPath: LaunchChannel.path(for: $0.processIdentifier))
        }
        if let front = NSWorkspace.shared.frontmostApplication, running.contains(where: { $0.processIdentifier == front.processIdentifier }) {
            return front
        }
        // The preferences of the app, also when run through a link.
        let defaults = Bundle.main.bundleIdentifier == identifier ? UserDefaults.standard : UserDefaults(suiteName: identifier)
        if let last = defaults?.dictionary(forKey: LaunchChannel.lastActiveKey)?["pid"] as? Int,
           let app = running.first(where: { $0.processIdentifier == pid_t(last) }) {
            return app
        }
        return running.max { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
    }

    private static func deliver(_ request: LaunchRequest, bundle: URL, identifier: String) -> Int32 {
        if let app = chooseInstance(identifier: identifier) {
            do {
                let result = try MCPSocket.call("open", arguments: ["request": request.encoded()],
                                                path: LaunchChannel.path(for: app.processIdentifier), timeout: 30)
                bringForward(app)
                if result.isError {
                    write("bifora: " + result.text, error: true)
                    return 1
                }
                return 0
            } catch {
                // It did not answer: a new Bifora is opened instead.
            }
        }
        return launch(request, bundle: bundle, alongside: !NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty)
    }

    /// Bifora in front: through LaunchServices, which macOS lets bring an
    /// app forward from the terminal.
    private static func bringForward(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else {
            app.activate()
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let done = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in done.signal() }
        _ = done.wait(timeout: .now() + 5)
    }

    /// A new Bifora, not tied to the terminal, given the request.
    private static func launch(_ request: LaunchRequest, bundle: URL, alongside: Bool) -> Int32 {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.arguments = ["--from-cli", request.encoded()]
        // Another copy of Bifora (an older one, without the channel) is
        // running: this one is opened beside it.
        configuration.createsNewApplicationInstance = alongside
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var failure: Error?
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { _, error in
            failure = error
            done.signal()
        }
        guard done.wait(timeout: .now() + 30) == .success else {
            write("bifora: " + L("Bifora non si è aperto in tempo."), error: true)
            return 1
        }
        if let failure {
            write("bifora: " + failure.localizedDescription, error: true)
            return 1
        }
        return 0
    }
}
