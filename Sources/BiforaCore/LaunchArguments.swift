import Foundation

/// What `bifora` on the command line asks of Bifora: folders to show in
/// new tabs (or the current ones), a file to view, two files to compare.
public struct LaunchRequest: Codable, Equatable, Sendable {
    public enum Side: String, Codable, Sendable { case left, right, active }

    /// A folder (or a file: its folder, with the cursor on it) for a side.
    public struct Target: Codable, Equatable, Sendable {
        public let side: Side
        /// Absolute, or an `sftp://`, `docker://` or `k8s://` address.
        public let path: String

        public init(side: Side, path: String) {
            self.side = side
            self.path = path
        }
    }

    public var targets: [Target] = []
    /// The tab shown changes folder instead of a new tab opening.
    public var sameTab = false
    public var view: String?
    public var viewLine: Int?
    public var compare: [String]?

    public init(targets: [Target] = [], sameTab: Bool = false, view: String? = nil, viewLine: Int? = nil, compare: [String]? = nil) {
        self.targets = targets
        self.sameTab = sameTab
        self.view = view
        self.viewLine = viewLine
        self.compare = compare
    }

    /// Nothing asked but to bring Bifora forward.
    public var isEmpty: Bool { targets.isEmpty && view == nil && compare == nil }

    /// The local paths it names, to check that they exist.
    public var localPaths: [String] {
        (targets.map(\.path) + (view.map { [$0] } ?? []) + (compare ?? [])).filter { $0.hasPrefix("/") }
    }

    public func encoded() -> String {
        String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self)
    }

    public static func decode(_ text: String) -> LaunchRequest? {
        try? JSONDecoder().decode(LaunchRequest.self, from: Data(text.utf8))
    }
}

/// What the arguments of `bifora` mean.
public enum LaunchCommand: Equatable, Sendable {
    case request(LaunchRequest)
    case help
    case version
    case failure(String)
}

/// The arguments `bifora` takes on the command line.
public enum LaunchArguments {
    /// The arguments that make the program a command and not the app: the
    /// GUI started by Finder or by LaunchServices gets none of these first.
    static let options: Set<String> = [
        "-l", "--left", "-r", "--right", "-s", "--same-tab", "--view", "--compare", "-h", "--help", "-v", "--version", "--",
    ]

    /// Whether the program was started as the `bifora` command (by that
    /// name, or with one of its options or a path first) rather than as
    /// the app.
    public static func isCommandLine(_ arguments: [String]) -> Bool {
        guard let program = arguments.first else { return false }
        if (program as NSString).lastPathComponent == "bifora" { return true }
        guard arguments.count > 1 else { return false }
        let first = arguments[1]
        if first == "--from-cli" || first == "--mcp" { return false }
        if options.contains(first) || first.hasPrefix("--") { return true }
        // A short option, even one that does not exist: the command says so.
        if first.count == 2, first.hasPrefix("-") { return true }
        // A path, not the `-Key value` pairs AppKit and Xcode pass.
        return !first.hasPrefix("-")
    }

    /// The meaning of the arguments (the program name left out), relative
    /// paths taken from `workingDirectory`.
    public static func parse(_ arguments: [String], workingDirectory: String) -> LaunchCommand {
        var request = LaunchRequest()
        var index = 0
        var onlyPaths = false
        func resolve(_ path: String) -> String {
            if RemoteLocation.isAddress(path) { return path }
            var expanded = (path as NSString).expandingTildeInPath
            if !expanded.hasPrefix("/") { expanded = (workingDirectory as NSString).appendingPathComponent(expanded) }
            let standard = (expanded as NSString).standardizingPath
            return standard.isEmpty ? "/" : standard
        }
        /// The value after an option, when the next argument is one.
        func value() -> String? {
            guard index + 1 < arguments.count else { return nil }
            let next = arguments[index + 1]
            guard onlyPaths || !next.hasPrefix("-") || next == "-" else { return nil }
            index += 1
            return next
        }
        while index < arguments.count {
            let argument = arguments[index]
            if onlyPaths || !argument.hasPrefix("-") || argument == "-" {
                request.targets.append(.init(side: .active, path: resolve(argument)))
                index += 1
                continue
            }
            switch argument {
            case "--":
                onlyPaths = true
            case "-h", "--help":
                return .help
            case "-v", "--version":
                return .version
            case "-l", "--left", "-r", "--right":
                let side: LaunchRequest.Side = argument.contains("l") ? .left : .right
                request.targets.append(.init(side: side, path: resolve(value() ?? ".")))
            case "-s", "--same-tab":
                request.sameTab = true
            case "--view":
                guard let file = value() else { return .failure(L("--view vuole un file")) }
                // file:30 is the line 30 of the file.
                if let colon = file.lastIndex(of: ":"), let line = Int(file[file.index(after: colon)...]), line > 0 {
                    request.view = resolve(String(file[..<colon]))
                    request.viewLine = line
                } else {
                    request.view = resolve(file)
                }
            case "--compare":
                guard let first = value(), let second = value() else { return .failure(L("--compare vuole due file")) }
                request.compare = [resolve(first), resolve(second)]
            default:
                if argument.hasPrefix("--left=") || argument.hasPrefix("--right=") {
                    let side: LaunchRequest.Side = argument.hasPrefix("--left=") ? .left : .right
                    let path = String(argument.drop { $0 != "=" }.dropFirst())
                    request.targets.append(.init(side: side, path: resolve(path.isEmpty ? "." : path)))
                } else {
                    return .failure(L("Opzione sconosciuta: %@", argument))
                }
            }
            index += 1
        }
        return .request(request)
    }

    /// What `bifora --help` prints.
    public static var usage: String {
        let options: [(String, String)] = [
            (L("percorso"), L("apre il percorso in una nuova scheda del pannello attivo")),
            ("-l, --left [" + L("percorso") + "]", L("apre il percorso, o la cartella corrente, a sinistra")),
            ("-r, --right [" + L("percorso") + "]", L("apre il percorso, o la cartella corrente, a destra")),
            ("-s, --same-tab", L("cambia la scheda mostrata invece di aprirne una nuova")),
            ("--view " + L("file") + "[:" + L("riga") + "]", L("apre il file nel visualizzatore, alla riga")),
            ("--compare " + L("file") + " " + L("file"), L("confronta due file")),
            ("-v, --version", L("la versione")),
            ("-h, --help", L("questo aiuto")),
        ]
        let width = options.map(\.0.count).max() ?? 0
        var lines = [L("Uso: bifora [opzioni] [percorso…]"), ""]
        lines += options.map { "  " + $0.0.padding(toLength: width + 2, withPad: " ", startingAt: 0) + $0.1 }
        lines += ["", L("Un file si apre nella sua cartella, con il cursore sopra; valgono anche gli indirizzi sftp://, docker:// e k8s://."),
                  L("Il comando usa il Bifora in primo piano, o l'ultimo usato, e lo apre se non è in esecuzione.")]
        return lines.joined(separator: "\n")
    }
}
