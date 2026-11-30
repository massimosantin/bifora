import Foundation

/// Quoting of file names typed into the command line.
public enum ShellQuote {
    /// `text` as a single zsh word: unchanged when it has nothing the shell
    /// would interpret, otherwise wrapped in single quotes.
    public static func quote(_ text: String) -> String {
        if !text.isEmpty, text.unicodeScalars.allSatisfy(isSafe) { return text }
        return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static let safePunctuation = Set("_@%+:,./-".unicodeScalars)

    private static func isSafe(_ scalar: Unicode.Scalar) -> Bool {
        safePunctuation.contains(scalar)
            || scalar.properties.isAlphabetic
            || scalar.properties.numericType != nil
    }
}

/// Turns what a program wrote for a terminal into plain text.
public enum TerminalText {
    /// Removes escape sequences (colours, cursor movement, window titles) and
    /// control characters; carriage returns become line breaks.
    public static func plain(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var scalars = text.unicodeScalars.makeIterator()
        var previousWasReturn = false
        while let scalar = scalars.next() {
            let wasReturn = previousWasReturn
            previousWasReturn = false
            switch scalar {
            case "\u{1B}":
                skipEscape(&scalars)
            case "\r":
                result.append("\n")
                previousWasReturn = true
            case "\n":
                if !wasReturn { result.append("\n") }
            case "\t":
                result.append(scalar)
            default:
                if scalar.value >= 0x20, scalar.value != 0x7F { result.append(scalar) }
            }
        }
        return String(result)
    }

    private static func skipEscape(_ scalars: inout String.UnicodeScalarView.Iterator) {
        guard let kind = scalars.next() else { return }
        switch kind {
        case "[":
            // CSI: parameters, then one final byte in @...~
            while let next = scalars.next() {
                if (0x40...0x7E).contains(next.value) { return }
            }
        case "]", "P", "X", "^", "_":
            // OSC and friends: up to BEL or ESC \
            while let next = scalars.next() {
                if next == "\u{07}" { return }
                if next == "\u{1B}" {
                    _ = scalars.next()
                    return
                }
            }
        case "(", ")", "*", "+", "#", "%":
            _ = scalars.next()
        default:
            return
        }
    }
}

/// One command line run by zsh in a directory.
///
/// The command is handed to a real `zsh`, so pipes, globbing, variables and
/// (with the user's configuration loaded) aliases and functions work as in
/// the Terminal. What makes it fit a file manager is the result: when the
/// shell exits it reports the directory it ended in, so `cd` — in any form,
/// `cd .. && make`, `pushd`, a zoxide jump — can move the panel.
///
/// There is no terminal behind it: standard input is empty and output and
/// errors arrive together through `onOutput`.
public final class ShellCommand: @unchecked Sendable {
    public struct Result: Equatable, Sendable {
        /// Exit status; 128 + signal number when a signal ended the shell.
        public let exitCode: Int32
        /// True when `terminate()` was called before the shell ended.
        public let wasTerminated: Bool
        /// Where the shell was when it exited; nil if it could not tell
        /// (killed, or the command replaced the shell with `exec`).
        public let directory: URL?
    }

    public static let shellPath = "/bin/zsh"
    static let directoryFileVariable = "BIFORA_PWD_FILE"

    /// Called on a private queue with each piece of decoded output.
    public var onOutput: ((String) -> Void)?
    /// Called once on the same queue, after the last `onOutput`.
    public var onExit: ((Result) -> Void)?

    private let command: String
    private let directory: URL
    private let loadsUserConfiguration: Bool
    private let queue = DispatchQueue(label: "Bifora.ShellCommand")
    private let directoryFile: URL

    // Guarded by `lock`: the shell while it can still be signalled.
    private let lock = NSLock()
    private var livePID: pid_t = 0
    private var terminated = false

    // Touched only on `queue` once started.
    private var readFD: Int32 = -1
    private var readSource: DispatchSourceRead?
    private var pending = Data()
    private var reachedEnd = false
    private var exitStatus: Int32?
    private var finished = false

    /// - Parameter loadsUserConfiguration: run zsh as a login, interactive
    ///   shell so that `.zprofile` and `.zshrc` (PATH, aliases, functions)
    ///   apply. False gives a bare `zsh -f`.
    public init(_ command: String, directory: URL, loadsUserConfiguration: Bool = true) {
        self.command = command
        self.directory = directory
        self.loadsUserConfiguration = loadsUserConfiguration
        directoryFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("bifora-pwd-\(UUID().uuidString)")
    }

    /// The script given to `zsh -c`: the command, preceded on the same line
    /// (so that error messages keep saying line 1) by a trap that writes the
    /// final directory where the app can read it.
    static func script(for command: String) -> String {
        "trap 'print -rn -- \"$PWD\" >| \"$\(directoryFileVariable)\"' EXIT; " + command
    }

    public func start() throws {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let (readEnd, writeEnd) = (fds[0], fds[1])
        _ = fcntl(readEnd, F_SETFL, O_NONBLOCK)

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, writeEnd, 1)
        posix_spawn_file_actions_adddup2(&actions, writeEnd, 2)
        posix_spawn_file_actions_addchdir_np(&actions, directory.path)

        // Its own process group, so that everything the command starts can
        // be interrupted together; no inherited descriptors or signal state.
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var noSignals = sigset_t()
        var allSignals = sigset_t()
        sigemptyset(&noSignals)
        sigfillset(&allSignals)
        posix_spawnattr_setsigmask(&attributes, &noSignals)
        posix_spawnattr_setsigdefault(&attributes, &allSignals)
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(&attributes, Int16(
            POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_CLOEXEC_DEFAULT))

        var environment = ProcessInfo.processInfo.environment
        environment["PWD"] = directory.path
        environment["TERM"] = "dumb"
        environment[Self.directoryFileVariable] = directoryFile.path
        environment.removeValue(forKey: "OLDPWD")

        let flags = loadsUserConfiguration ? ["-l", "-i"] : ["-f"]
        let arguments = ["zsh"] + flags + ["-c", Self.script(for: command)]
        var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        var envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }

        var child: pid_t = 0
        let status = posix_spawn(&child, Self.shellPath, &actions, &attributes, &argv, &envp)
        close(writeEnd)
        guard status == 0 else {
            close(readEnd)
            throw POSIXError(POSIXErrorCode(rawValue: status) ?? .EIO)
        }

        let source = DispatchSource.makeReadSource(fileDescriptor: readEnd, queue: queue)
        lock.withLock { livePID = child }
        queue.sync {
            readFD = readEnd
            readSource = source
        }
        source.setEventHandler { [self] in
            if drain() { endOfOutput() }
        }
        source.setCancelHandler { close(readEnd) }
        source.resume()

        Thread.detachNewThread { [self] in
            var status: Int32 = 0
            while waitpid(child, &status, 0) < 0, errno == EINTR {}
            // Once reaped, the pid may be given to another process.
            lock.withLock { livePID = 0 }
            queue.async { self.shellExited(status) }
        }
    }

    /// Stops the command and everything it started: at once as Ctrl+C
    /// would, then with increasing insistence. Safe from any thread.
    public func terminate() {
        signalGroup(SIGINT, markTerminated: true)
        queue.asyncAfter(deadline: .now() + 1) { self.signalGroup(SIGHUP) }
        queue.asyncAfter(deadline: .now() + 3) { self.signalGroup(SIGKILL) }
    }

    /// Ends the command and everything it started at once, as closing a
    /// terminal does: for when Bifora quits and there is no time to insist.
    public func hangUp() {
        signalGroup(SIGHUP, markTerminated: true)
        signalGroup(SIGTERM)
    }

    private func signalGroup(_ signal: Int32, markTerminated: Bool = false) {
        lock.withLock {
            guard livePID > 0 else { return }
            if markTerminated { terminated = true }
            kill(-livePID, signal)
        }
    }

    // MARK: - On the queue

    /// Reads what is available. Returns true at end of file.
    private func drain() -> Bool {
        guard readFD >= 0, !reachedEnd else { return reachedEnd }
        var buffer = [UInt8](repeating: 0, count: 65536)
        // A bounded number of reads per round keeps a flood of output from
        // growing without limit before it is delivered.
        for _ in 0..<16 {
            let count = read(readFD, &buffer, buffer.count)
            if count > 0 {
                pending.append(buffer, count: count)
            } else if count == 0 {
                emit(final: true)
                return true
            } else if errno != EINTR {
                break
            }
        }
        emit(final: false)
        return false
    }

    /// Delivers the pending bytes as text, holding back a multi-byte
    /// character cut in half by the read boundary.
    private func emit(final: Bool) {
        guard !pending.isEmpty else { return }
        if !final {
            for cut in 0..<min(4, pending.count) {
                if let text = String(data: pending.prefix(pending.count - cut), encoding: .utf8) {
                    pending = Data(pending.suffix(cut))
                    onOutput?(text)
                    return
                }
            }
        }
        let text = String(decoding: pending, as: UTF8.self)
        pending = Data()
        onOutput?(text)
    }

    private func endOfOutput() {
        reachedEnd = true
        if exitStatus != nil { finish() }
    }

    private func shellExited(_ status: Int32) {
        exitStatus = status
        if reachedEnd {
            finish()
        } else {
            // A background job may keep the pipe open for ever: collect what
            // is already there and stop listening.
            queue.asyncAfter(deadline: .now() + 0.25) { [self] in
                guard !finished else { return }
                if !drain() { emit(final: true) }
                finish()
            }
        }
    }

    private func finish() {
        guard !finished, let status = exitStatus else { return }
        finished = true
        readSource?.cancel()
        readSource = nil
        readFD = -1

        var finalDirectory: URL?
        if let data = try? Data(contentsOf: directoryFile),
           let path = String(data: data, encoding: .utf8), path.hasPrefix("/") {
            finalDirectory = URL(fileURLWithPath: path, isDirectory: true)
        }
        try? FileManager.default.removeItem(at: directoryFile)

        let signal = status & 0x7F
        let exitCode = signal == 0 ? (status >> 8) & 0xFF : 128 + signal
        let wasTerminated = lock.withLock { terminated }
        onExit?(Result(exitCode: exitCode, wasTerminated: wasTerminated, directory: finalDirectory))
        onOutput = nil
        onExit = nil
    }
}

/// The commands typed so far, with the cursor used to walk back through them.
public struct CommandHistory: Equatable, Sendable {
    public private(set) var entries: [String]
    private let limit: Int
    /// Index into `entries` while browsing; nil when on the line being typed.
    private var position: Int?
    private var draft = ""

    public init(entries: [String] = [], limit: Int = 200) {
        self.limit = max(1, limit)
        self.entries = Array(entries.suffix(self.limit))
    }

    /// Records a command as the most recent one. A repeated command moves to
    /// the end instead of appearing twice.
    public mutating func add(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        resetBrowsing()
        guard !trimmed.isEmpty else { return }
        entries.removeAll { $0 == trimmed }
        entries.append(trimmed)
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
    }

    /// The command before the one shown, or nil at the oldest. `current` is
    /// what is on the line now: it is kept so that `next()` can return to it.
    public mutating func previous(current: String) -> String? {
        guard !entries.isEmpty else { return nil }
        guard let index = position else {
            draft = current
            position = entries.count - 1
            return entries.last
        }
        guard index > 0 else { return nil }
        position = index - 1
        return entries[index - 1]
    }

    /// The command after the one shown; past the newest, the line that was
    /// being typed. Nil when not browsing.
    public mutating func next() -> String? {
        guard let index = position else { return nil }
        if index + 1 < entries.count {
            position = index + 1
            return entries[index + 1]
        }
        position = nil
        return draft
    }

    public mutating func resetBrowsing() {
        position = nil
        draft = ""
    }
}

/// The script behind "run in Terminal": a `.command` file that Terminal
/// opens in a new window.
public enum TerminalScript {
    /// Runs `command` in `directory` with the user's interactive
    /// configuration, then leaves a shell open there so the output stays on
    /// screen. The script removes itself as soon as it starts.
    public static func make(command: String, directory: URL) -> String {
        """
        #!/bin/zsh -il
        rm -f -- "$0"
        builtin cd -- \(ShellQuote.quote(directory.path)) || exit 1
        \(command)
        exec /bin/zsh -il

        """
    }
}

/// A terminal application that runs the script of `TerminalScript`, chosen
/// in the settings.
public struct TerminalApp: Equatable, Sendable {
    /// How the application is given the script.
    public enum Launch: Equatable, Sendable {
        /// Opened as a document, the way Finder opens a `.command` file:
        /// Terminal and iTerm2 run it in a new window.
        case openScript
        /// Started as a new instance with these arguments, where
        /// `TerminalApp.scriptPlaceholder` stands for the path of the script.
        case arguments([String])
    }

    public static let scriptPlaceholder = "{script}"
    /// The Terminal of macOS: always there, and the choice until another one
    /// is made.
    public static let defaultIdentifier = "com.apple.Terminal"

    public let bundleIdentifier: String
    public let name: String
    public let launch: Launch

    public init(bundleIdentifier: String, name: String, launch: Launch = .openScript) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.launch = launch
    }

    /// The terminals Bifora knows how to start, in the order they are
    /// offered. Any other application can still be chosen: it gets the
    /// script to open.
    public static let known: [TerminalApp] = [
        TerminalApp(bundleIdentifier: defaultIdentifier, name: "Terminal"),
        TerminalApp(bundleIdentifier: "com.googlecode.iterm2", name: "iTerm2"),
        TerminalApp(bundleIdentifier: "com.mitchellh.ghostty", name: "Ghostty",
                    launch: .arguments(["-e", scriptPlaceholder])),
        TerminalApp(bundleIdentifier: "net.kovidgoyal.kitty", name: "kitty",
                    launch: .arguments([scriptPlaceholder])),
        TerminalApp(bundleIdentifier: "com.github.wez.wezterm", name: "WezTerm",
                    launch: .arguments(["start", "--", scriptPlaceholder])),
        TerminalApp(bundleIdentifier: "org.alacritty", name: "Alacritty",
                    launch: .arguments(["-e", scriptPlaceholder])),
    ]

    /// The known terminal with this identifier, or an application that is
    /// given the script to open.
    public static func with(bundleIdentifier: String, name: String) -> TerminalApp {
        known.first { $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame }
            ?? TerminalApp(bundleIdentifier: bundleIdentifier, name: name)
    }

    public var isKnown: Bool { Self.known.contains { $0.bundleIdentifier == bundleIdentifier } }

    /// The arguments that start the application on `script`; nil when the
    /// script is opened as a document instead.
    public func arguments(script: URL) -> [String]? {
        guard case .arguments(let arguments) = launch else { return nil }
        return arguments.map { $0 == Self.scriptPlaceholder ? script.path : $0 }
    }
}
