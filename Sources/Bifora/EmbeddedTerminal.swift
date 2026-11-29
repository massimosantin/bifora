import AppKit
import BiforaCore
import SwiftTerm

/// SwiftTerm's terminal with the keys Bifora needs: with the focus, every
/// key without Command goes to the program, even those the menus have
/// (F5, Ctrl+C…); Ctrl+O at an idle prompt goes back to the panels.
final class BiforaTerminalView: LocalProcessTerminalView {
    /// Ctrl+O at the prompt.
    var onLeave: (() -> Void)?
    /// Whether the shell waits at its prompt, with nothing running.
    var isIdle: () -> Bool = { false }

    /// Seen before the menus are: a key without Command, while the
    /// terminal has the focus, is the terminal's.
    private static let keys: Any? = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
        take(event, in: event.window) ? nil : event
    }

    /// Gives `event` to the terminal of `window` when it has the focus;
    /// true when it took it.
    static func take(_ event: NSEvent, in window: NSWindow?) -> Bool {
        guard !event.modifierFlags.contains(.command),
              let terminal = window?.firstResponder as? BiforaTerminalView else { return false }
        let flags = event.modifierFlags.intersection([.control, .option, .shift])
        if flags == .control, event.charactersIgnoringModifiers?.lowercased() == "o", terminal.isIdle() {
            terminal.onLeave?()
            return true
        }
        terminal.keyDown(with: event)
        return true
    }

    override init(frame: CGRect) {
        _ = Self.keys
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// One shell of the terminal: zsh on this Mac, or a shell on a server or
/// in a container. It starts when first needed and stays until it ends.
@MainActor
final class TerminalSession: NSObject, LocalProcessTerminalViewDelegate {
    enum Target: Hashable {
        case local
        case remote(RemoteLocation)
    }

    let target: Target
    let view = BiforaTerminalView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
    /// The folder the shell reported last (on this Mac only).
    private(set) var folder: String?
    private(set) var isRunning = false
    /// A `cd` reported by the shell.
    var onFolder: ((TerminalSession, String) -> Void)?
    /// The shell ended.
    var onEnd: ((TerminalSession) -> Void)?

    init(target: Target) {
        self.target = target
        super.init()
        view.processDelegate = self
        // Option makes [ ] { } @ # on many keyboards: it is not Meta.
        view.optionAsMetaKey = false
        view.isIdle = { [weak self] in self?.isIdle ?? false }
        applyTheme()
    }

    /// Starts the shell in `folder`, unless it runs already.
    func start(in folder: String, connection: RemoteFileSystem?) throws {
        guard !isRunning else { return }
        switch target {
        case .local:
            let zdotdir = Self.zdotdir
            try TerminalShell.install(in: zdotdir)
            let environment = TerminalShell.environment(
                base: ProcessInfo.processInfo.environment, zdotdir: zdotdir, language: TerminalShell.language())
            view.startProcess(executable: TerminalShell.shellPath, args: [], environment: environment.map { "\($0.key)=\($0.value)" },
                              execName: "-zsh", currentDirectory: folder)
            self.folder = folder
        case .remote:
            guard let connection else { return }
            let launch = connection.terminalLaunch(folder: folder, command: "")
            var environment = ProcessInfo.processInfo.environment
            for (key, value) in launch.environment { environment[key] = value }
            environment["TERM"] = "xterm-256color"
            view.startProcess(executable: launch.executable.path, args: launch.arguments,
                              environment: environment.map { "\($0.key)=\($0.value)" }, currentDirectory: NSHomeDirectory())
        }
        isRunning = true
    }

    /// Where Bifora's zsh files are.
    static var zdotdir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Bifora/terminal-zsh", isDirectory: true)
    }

    /// At its prompt, with no program in front: what the shell is in front
    /// of is its own process group. A shell elsewhere is never known idle.
    var isIdle: Bool {
        guard isRunning, target == .local, let process = view.process else { return false }
        let foreground = tcgetpgrp(process.childfd)
        return foreground > 0 && foreground == process.shellPid
    }

    /// Types `text` into the shell.
    func send(_ text: String) {
        view.send(data: ArraySlice(Array(text.utf8)))
    }

    func terminate() {
        if isRunning { view.terminate() }
    }

    func applyTheme() {
        let theme = AppTheme.shared
        view.font = theme.consoleFont()
        view.nativeBackgroundColor = theme.color(.outputBackground)
        view.nativeForegroundColor = theme.color(.outputText)
        view.caretColor = theme.color(.outputCommand)
    }

    // MARK: - LocalProcessTerminalViewDelegate

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        guard let directory, let folder = TerminalShell.folder(fromReport: directory) else { return }
        MainActor.assumeIsolated {
            self.folder = folder
            self.onFolder?(self, folder)
        }
    }

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        MainActor.assumeIsolated {
            self.isRunning = false
            self.onEnd?(self)
        }
    }
}

/// The pane under the panels with the terminal: the shell of the place
/// the active panel is in, this Mac or a server, each kept while it runs.
@MainActor
final class TerminalPane: NSView {
    var onClose: (() -> Void)?
    /// Ctrl+O at an idle prompt.
    var onLeave: (() -> Void)?
    /// A `cd` in the shell of this Mac.
    var onFolder: ((String) -> Void)?

    private let title = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private let holder = NSView()
    private var sessions: [TerminalSession.Target: TerminalSession] = [:]
    private(set) var current: TerminalSession?

    init() {
        super.init(frame: .zero)
        title.translatesAutoresizingMaskIntoConstraints = false
        title.font = .boldSystemFont(ofSize: 11)
        title.lineBreakMode = .byTruncatingMiddle
        title.textColor = .secondaryLabelColor
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Nascondi il terminale"))
        closeButton.isBordered = false
        closeButton.refusesFirstResponder = true
        closeButton.target = self
        closeButton.action = #selector(closeClicked(_:))
        closeButton.toolTip = L("Nasconde il terminale (⌃O)")
        holder.translatesAutoresizingMaskIntoConstraints = false
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        for view in [separator, title, closeButton, holder] { addSubview(view) }
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            title.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -8),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 3),
            closeButton.widthAnchor.constraint(equalToConstant: 14),
            closeButton.heightAnchor.constraint(equalToConstant: 14),
            holder.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 3),
            holder.leadingAnchor.constraint(equalTo: leadingAnchor),
            holder.trailingAnchor.constraint(equalTo: trailingAnchor),
            holder.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged(_:)), name: AppTheme.didChange, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func themeChanged(_ notification: Notification) {
        sessions.values.forEach { $0.applyTheme() }
    }

    @objc private func closeClicked(_ sender: Any?) { onClose?() }

    /// The session of `target`, shown, started in `folder` if it is not
    /// running.
    @discardableResult
    func show(_ target: TerminalSession.Target, folder: String, connection: RemoteFileSystem?) throws -> TerminalSession {
        let session = sessions[target] ?? makeSession(target)
        if current !== session {
            current?.view.removeFromSuperview()
            session.view.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(session.view)
            NSLayoutConstraint.activate([
                session.view.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 4),
                session.view.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
                session.view.topAnchor.constraint(equalTo: holder.topAnchor),
                session.view.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            ])
            current = session
        }
        try session.start(in: folder, connection: connection)
        updateTitle()
        return session
    }

    private func makeSession(_ target: TerminalSession.Target) -> TerminalSession {
        let session = TerminalSession(target: target)
        session.view.onLeave = { [weak self] in self?.onLeave?() }
        session.onFolder = { [weak self] session, folder in
            guard let self, session === self.current, session.target == .local else { return }
            self.updateTitle()
            self.onFolder?(folder)
        }
        session.onEnd = { [weak self] session in
            guard let self else { return }
            // The next use starts a new shell.
            self.sessions[session.target] = nil
            if session === self.current {
                session.view.feed(text: "\r\n[" + L("Shell terminata: Invio nella riga di comando ne apre un'altra") + "]\r\n")
                self.updateTitle()
            }
        }
        sessions[target] = session
        return session
    }

    private func updateTitle() {
        guard let current else {
            title.stringValue = ""
            return
        }
        switch current.target {
        case .local:
            let folder = (current.folder.map { ($0 as NSString).abbreviatingWithTildeInPath }) ?? ""
            title.stringValue = "zsh — " + folder
        case .remote(let location):
            title.stringValue = (location.isContainer ? "docker exec " : "ssh ") + (location.isContainer ? location.host : location.title)
        }
    }

    /// Whether the shell shown waits at its prompt.
    var isIdle: Bool { current?.isIdle ?? false }

    /// Whether the shell of `target` has started and still runs.
    func isRunning(_ target: TerminalSession.Target) -> Bool {
        sessions[target]?.isRunning ?? false
    }

    /// Gives the keyboard to the terminal.
    func focus() {
        guard let current else { return }
        window?.makeFirstResponder(current.view)
    }

    var hasFocus: Bool {
        guard let current, let responder = window?.firstResponder as? NSView else { return false }
        return responder === current.view || responder.isDescendant(of: current.view)
    }

    /// Ends every shell: the window is closing.
    func terminateAll() {
        sessions.values.forEach { $0.terminate() }
    }

    #if DEBUG
    /// What the terminal shows, through a selection of all of it.
    var debugText: String {
        guard let view = current?.view else { return "" }
        view.selectAll()
        let text = view.getSelection() ?? ""
        view.selectNone()
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
            .joined(separator: "\n").trimmingCharacters(in: .newlines)
    }
    #endif
}
