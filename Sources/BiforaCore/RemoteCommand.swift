import Foundation

/// A command of the command line while it runs, here or elsewhere: what
/// the window needs to stop it.
public protocol ConsoleCommand: AnyObject {
    func terminate()
}

extension ShellCommand: ConsoleCommand {}

/// How a script is run on a server or in a container: a program of this
/// Mac that hands its input to `sh` there.
public struct RemoteLaunch: Sendable {
    public let executable: URL
    public let arguments: [String]
    /// Added to the environment of the program.
    public let environment: [String: String]

    public init(executable: URL, arguments: [String], environment: [String: String] = [:]) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
    }
}

/// The script that runs a line of the command line in a folder of a
/// server, with `sh`: what comes before its start mark (what the login
/// shell prints on starting) is left out, and at the end it tells the
/// folder it ended in, so that a `cd` moves the panel.
public enum RemoteCommandScript {
    static let start = "\u{1}BIFORA-START\u{1}"
    static let folderMark = "\u{1}BIFORA-PWD:"
    static let end = "\u{1}"

    public static func make(command: String, folder: String) -> String {
        """
        printf '\\001BIFORA-START\\001'
        TERM=dumb; export TERM
        cd \(ShellScript.quote(folder.isEmpty ? "." : folder)) || exit 1
        { \(command)
        } </dev/null 2>&1
        bifora_status=$?
        printf '\\001BIFORA-PWD:%s\\001' "$PWD"
        exit $bifora_status

        """
    }

    /// Takes the output as it comes and gives back what the user should
    /// see; `finish` gives the rest and the folder the command ended in.
    public struct Filter {
        private var held = ""
        private var started = false

        public init() {}

        public mutating func take(_ text: String) -> String {
            held += text
            if !started {
                guard let range = held.range(of: RemoteCommandScript.start) else { return "" }
                started = true
                held = String(held[range.upperBound...])
            }
            // Everything up to a mark, or to what may be the start of one.
            if let mark = held.range(of: RemoteCommandScript.folderMark) {
                let shown = String(held[..<mark.lowerBound])
                held = String(held[mark.lowerBound...])
                return shown
            }
            if let control = held.lastIndex(of: "\u{1}") {
                let shown = String(held[..<control])
                held = String(held[control...])
                return shown
            }
            let shown = held
            held = ""
            return shown
        }

        /// What is left, and the folder; when the start was never seen
        /// (ssh could not connect, say), all that was written, to say why.
        public mutating func finish() -> (text: String, folder: String?) {
            guard started else {
                let text = held
                held = ""
                return (text, nil)
            }
            guard let mark = held.range(of: RemoteCommandScript.folderMark) else {
                let text = held
                held = ""
                return (text, nil)
            }
            let before = String(held[..<mark.lowerBound])
            let rest = held[mark.upperBound...]
            let folder = rest.range(of: RemoteCommandScript.end).map { String(rest[..<$0.lowerBound]) }
            let after = rest.range(of: RemoteCommandScript.end).map { String(rest[$0.upperBound...]) } ?? ""
            held = ""
            return (before + after, folder.flatMap { $0.hasPrefix("/") ? $0 : nil })
        }
    }
}

/// A line of the command line run with `sh` in a folder of a server or of
/// a container. Like `ShellCommand`, output and errors arrive together and
/// there is no terminal: what needs one goes to the Terminal (Shift+Return).
/// The folder it ended in comes back as `Result.directory`, a path there.
public final class RemoteCommand: ConsoleCommand, @unchecked Sendable {
    /// Called on a private queue with each piece of output.
    public var onOutput: ((String) -> Void)?
    /// Called once on the same queue, after the last `onOutput`.
    public var onExit: ((ShellCommand.Result) -> Void)?

    private let script: String
    private let prepare: () throws -> RemoteLaunch
    private let lock = NSLock()
    private var process: Process?
    private var terminated = false

    /// `prepare` connects, on a background thread, and says how to run.
    public init(command: String, folder: String, prepare: @escaping () throws -> RemoteLaunch) {
        script = RemoteCommandScript.make(command: command, folder: folder)
        self.prepare = prepare
    }

    public func start() {
        Thread.detachNewThread { [self] in run() }
    }

    public func terminate() {
        lock.withLock {
            terminated = true
            if let process, process.isRunning { process.terminate() }
        }
    }

    private func run() {
        var filter = RemoteCommandScript.Filter()
        let launch: RemoteLaunch
        do {
            launch = try prepare()
        } catch {
            onOutput?(error.localizedDescription + "\n")
            onExit?(ShellCommand.Result(exitCode: 255, wasTerminated: lock.withLock { terminated }, directory: nil))
            return
        }
        let process = Process()
        process.executableURL = launch.executable
        process.arguments = launch.arguments
        var environment = ProcessInfo.processInfo.environment
        for (key, value) in launch.environment { environment[key] = value }
        process.environment = environment
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        do {
            try lock.withLock {
                if terminated { throw SFTPError.cancelled }
                try process.run()
                self.process = process
            }
        } catch {
            onOutput?(error.localizedDescription + "\n")
            onExit?(ShellCommand.Result(exitCode: 255, wasTerminated: lock.withLock { terminated }, directory: nil))
            return
        }
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? input.fileHandleForWriting.write(contentsOf: Data(script.utf8))
        try? input.fileHandleForWriting.close()

        var pending = Data()
        func emit(final: Bool) {
            guard !pending.isEmpty else { return }
            var text: String?
            if !final {
                // A character cut in half waits for its other half.
                for cut in 0..<min(4, pending.count) {
                    if let decoded = String(data: pending.prefix(pending.count - cut), encoding: .utf8) {
                        text = decoded
                        pending = Data(pending.suffix(cut))
                        break
                    }
                }
            }
            if text == nil {
                text = String(decoding: pending, as: UTF8.self)
                pending = Data()
            }
            let shown = filter.take(text!)
            if !shown.isEmpty { onOutput?(shown) }
        }
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            emit(final: false)
        }
        emit(final: true)
        process.waitUntilExit()
        lock.withLock { self.process = nil }
        let (rest, folder) = filter.finish()
        if !rest.isEmpty { onOutput?(rest) }
        onExit?(ShellCommand.Result(
            exitCode: process.terminationStatus, wasTerminated: lock.withLock { terminated },
            directory: folder.map { URL(fileURLWithPath: $0, isDirectory: true) }))
    }
}
