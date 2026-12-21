import AppKit
import BiforaCore
import Security

/// The SFTP servers Bifora talks to: one connection each, kept open by
/// ssh for ten minutes after the last use. Passwords and passphrases are
/// asked in Bifora's own dialog, through `SSH_ASKPASS`, and can be kept in
/// the Keychain.
@MainActor
final class RemoteSessions {
    static let shared = RemoteSessions()
    private static let recentKey = "sftpServers"

    private var connections: [String: RemoteFileSystem] = [:]

    private init() {
        // A server kept with another key: its next connection uses it.
        NotificationCenter.default.addObserver(forName: ServerStore.didChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let shared = RemoteSessions.shared
                shared.connections = shared.connections.filter { $0.value.server.isContainer }
            }
        }
    }

    /// The connection to the server (or container) of `location`, made the
    /// first time.
    func connection(for location: RemoteLocation) -> RemoteFileSystem {
        let server = location.server
        let key = server.url.absoluteString
        if let known = connections[key] { return known }
        if server.isKubernetesConfig {
            let connection = KubeConfigDataConnection(location: server)
            connections[key] = connection
            return connection
        }
        if server.isKubernetes {
            let connection = KubernetesConnection(pod: server)
            connections[key] = connection
            return connection
        }
        if server.isContainer {
            let connection = DockerConnection(container: server)
            connections[key] = connection
            return connection
        }
        let connection = SFTPConnection(server: server)
        #if DEBUG
        // For the scripted checks: the key and the server of the test.
        if let options = ProcessInfo.processInfo.environment["BIFORA_SSH_OPTIONS"] {
            connection.extraOptions = options.split(separator: " ").map(String.init)
        }
        #endif
        // The key of a server kept with one.
        connection.extraOptions += ServerStore.shared.server(for: server)?.identityOptions ?? []
        connections[key] = connection
        return connection
    }

    // MARK: - Servers known

    /// The servers connected to lately, the last one first.
    var recent: [RemoteLocation] {
        (UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? [])
            .compactMap { URL(string: $0).flatMap(RemoteLocation.init(url:)) }
    }

    func remember(_ location: RemoteLocation) {
        guard !location.isContainer else { return }
        let server = location.server.url.absoluteString
        var list = UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []
        list.removeAll { $0 == server }
        list.insert(server, at: 0)
        UserDefaults.standard.set(Array(list.prefix(8)), forKey: Self.recentKey)
    }

    /// Takes a server off the list of those used lately.
    func forget(_ location: RemoteLocation) {
        let server = location.server.url.absoluteString
        var list = UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []
        list.removeAll { $0 == server }
        UserDefaults.standard.set(list, forKey: Self.recentKey)
    }

    private static let hiddenHostsKey = "sftpHiddenHosts"

    /// The hosts of `~/.ssh/config` to list: all but those taken off the list.
    var listedHosts: [String] {
        let hidden = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenHostsKey) ?? [])
        return Self.configuredHosts.filter { !hidden.contains($0) }
    }

    /// Takes a host of `~/.ssh/config` off the list; the file is not touched.
    func hide(host: String) {
        let hidden = UserDefaults.standard.stringArray(forKey: Self.hiddenHostsKey) ?? []
        UserDefaults.standard.set(hidden.filter { $0 != host } + [host], forKey: Self.hiddenHostsKey)
    }

    /// The hosts named in `~/.ssh/config`, patterns aside.
    nonisolated static var configuredHosts: [String] {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/config")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var hosts: [String] = []
        for line in text.split(separator: "\n") {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" })
            guard let first = words.first, first.lowercased() == "host" else { continue }
            for name in words.dropFirst() where !name.contains("*") && !name.contains("?") && !name.hasPrefix("!") {
                hosts.append(String(name))
            }
        }
        return hosts
    }

    // MARK: - Connecting

    /// Opens the master connection of `connection`, answering what ssh
    /// asks: the Keychain first for a password, then the user. Runs on a
    /// background thread; the dialogs on the main one.
    nonisolated static func connect(_ remote: RemoteFileSystem) throws {
        guard let connection = remote as? SFTPConnection else { return try remote.connect() }
        guard !connection.isConnected() else { return }
        let server = connection.server
        let bridge = try AskpassBridge()
        defer { bridge.finish() }
        connection.environment = bridge.environment
        let saved = Keychain.password(for: server)
        let state = AnswerState()
        bridge.start { prompt in
            let asksPassword = prompt.lowercased().contains("password")
            if asksPassword, let saved, !state.triedSaved {
                state.triedSaved = true
                return saved
            }
            let reply = DispatchQueue.main.sync {
                MainActor.assumeIsolated { RemotePrompt.ask(prompt, server: server, offersKeychain: asksPassword) }
            }
            if asksPassword, let answer = reply.answer { state.typed = reply.remember ? answer : nil }
            return reply.answer
        }
        try connection.connect()
        if let typed = state.typed { Keychain.save(typed, for: server) }
    }

    private final class AnswerState: @unchecked Sendable {
        var triedSaved = false
        var typed: String?
    }
}

/// Talks with the `SSH_ASKPASS` helper through two named pipes: the helper
/// writes what ssh asks into one and reads the answer from the other.
final class AskpassBridge: @unchecked Sendable {
    private static let cancelToken = "__BIFORA_CANCEL__"
    private static let doneToken = "__BIFORA_DONE__"
    private let directory: URL
    private var prompt: URL { directory.appendingPathComponent("prompt") }
    private var answer: URL { directory.appendingPathComponent("answer") }
    private let finished = DispatchSemaphore(value: 0)
    private var started = false

    /// The helper ssh runs: the same for every connection.
    private static let helper: URL = {
        let url = SFTPConnection.controlDirectory.appendingPathComponent("askpass.sh")
        let script = """
        #!/bin/sh
        dir="$BIFORA_ASKPASS_DIR"
        printf '%s' "$1" > "$dir/prompt" || exit 1
        answer=$(cat "$dir/answer")
        [ "$answer" = "\(cancelToken)" ] && exit 1
        printf '%s\\n' "$answer"

        """
        try? script.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }()

    init() throws {
        // askpass.sh is written there and run by ssh: only in a folder of this user's alone.
        try SFTPConnection.prepareControlDirectory()
        directory = SFTPConnection.controlDirectory.appendingPathComponent("askpass-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for pipe in [prompt, answer] where mkfifo(pipe.path, 0o600) != 0 {
            throw SFTPError.failed(String(cString: strerror(errno)))
        }
    }

    var environment: [String: String] {
        ["SSH_ASKPASS": Self.helper.path, "SSH_ASKPASS_REQUIRE": "force", "DISPLAY": ":0",
         "BIFORA_ASKPASS_DIR": directory.path]
    }

    /// Answers each question of ssh with `reply` (nil cancels), on a thread
    /// of its own, until `finish`.
    func start(_ reply: @escaping @Sendable (String) -> String?) {
        started = true
        let promptPath = prompt.path, answerPath = answer.path
        Thread.detachNewThread { [finished] in
            while true {
                guard let handle = FileHandle(forReadingAtPath: promptPath) else { break }
                let text = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
                try? handle.close()
                if text == Self.doneToken { break }
                let answer = reply(text) ?? Self.cancelToken
                guard let out = FileHandle(forWritingAtPath: answerPath) else { break }
                try? out.write(contentsOf: Data(answer.utf8))
                try? out.close()
            }
            finished.signal()
        }
    }

    /// Stops the thread of `start` and removes the pipes.
    func finish() {
        if started {
            // The thread waits for a question: this one tells it to end.
            if let handle = FileHandle(forWritingAtPath: prompt.path) {
                try? handle.write(contentsOf: Data(Self.doneToken.utf8))
                try? handle.close()
            }
            _ = finished.wait(timeout: .now() + 5)
        }
        try? FileManager.default.removeItem(at: directory)
    }
}

/// The questions ssh asks, in Bifora's own dialogs.
@MainActor
enum RemotePrompt {
    static func ask(_ prompt: String, server: RemoteLocation, offersKeychain: Bool) -> (answer: String?, remember: Bool) {
        #if DEBUG
        if let scripted = DebugScript.nextAnswer(defaultValue: "yes") {
            return (scripted == "@cancel" ? nil : scripted, false)
        }
        #endif
        let alert = NSAlert()
        if prompt.contains("(yes/no") {
            // A server seen for the first time: its key is shown to be checked.
            alert.messageText = L("Server mai visto: %@", server.title)
            alert.informativeText = prompt.replacingOccurrences(of: "(yes/no/[fingerprint])?", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + L("Connettersi e ricordare la sua chiave?")
            alert.addButton(withTitle: L("Connetti"))
            alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
            return (alert.runModal() == .alertFirstButtonReturn ? "yes" : nil, false)
        }
        alert.messageText = offersKeychain ? L("Password per %@", server.title) : L("Connessione a %@", server.title)
        alert.informativeText = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        let remember = NSButton(checkboxWithTitle: L("Ricorda nel Portachiavi"), target: nil, action: nil)
        // In a stack a field has no width of its own: it is given one.
        field.widthAnchor.constraint(equalToConstant: 300).isActive = true
        let accessory = NSStackView(views: offersKeychain ? [field, remember] : [field])
        accessory.orientation = .vertical
        accessory.alignment = .leading
        accessory.frame = NSRect(x: 0, y: 0, width: 300, height: offersKeychain ? 52 : 24)
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: L("Connetti"))
        alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return (nil, false) }
        return (field.stringValue, remember.state == .on)
    }
}

/// The passwords of SFTP servers in the Keychain of the user.
enum Keychain {
    private static func query(for server: RemoteLocation) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: server.host,
            kSecAttrAccount as String: server.user ?? NSUserName(),
            kSecAttrProtocol as String: kSecAttrProtocolSSH,
        ]
        if let port = server.port { query[kSecAttrPort as String] = port }
        return query
    }

    static func password(for server: RemoteLocation) -> String? {
        var query = query(for: server)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Whether a password is kept, without reading it (which could make
    /// macOS ask for permission).
    static func hasPassword(for server: RemoteLocation) -> Bool {
        var query = query(for: server)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
    }

    static func delete(for server: RemoteLocation) {
        SecItemDelete(query(for: server) as CFDictionary)
    }

    static func save(_ password: String, for server: RemoteLocation) {
        let query = query(for: server)
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrLabel as String] = "Bifora SFTP: \(server.title)"
        SecItemAdd(item as CFDictionary, nil)
    }
}

/// The running containers, for the list of locations: read again in the
/// background each time it opens, since `docker ps` may take a while.
@MainActor
final class DockerContainers {
    static let shared = DockerContainers()
    static let didChangeNotification = Notification.Name("Bifora.DockerContainersDidChange")

    private(set) var list: [DockerContainer] = []
    private(set) var isReading = false
    /// Whether `docker ps` has answered once.
    private(set) var hasRead = false
    /// Why the last reading failed (Docker not started, say).
    private(set) var problem: String?

    /// Docker or Podman installed, and shown (Settings → Containers).
    var isAvailable: Bool { Preferences.shared.showsDocker && DockerTool.executable != nil }

    func refresh(then done: (() -> Void)? = nil) {
        guard isAvailable, !isReading else { return }
        isReading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DockerConnection.containers() }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let shared = DockerContainers.shared
                    shared.isReading = false
                    shared.hasRead = true
                    switch result {
                    case .success(let list):
                        shared.list = list
                        shared.problem = nil
                    case .failure(let error):
                        shared.list = []
                        shared.problem = error.localizedDescription
                    }
                    NotificationCenter.default.post(name: Self.didChangeNotification, object: shared)
                    done?()
                }
            }
        }
    }
}
