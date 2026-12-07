import AppKit
import BiforaCore
import Network

/// Looks for file servers on the local network, as the Finder's Network
/// view does: machines announcing SMB or AFP file sharing over Bonjour.
/// It starts only when first asked, because the first search makes macOS
/// ask the user for permission to see the local network.
@MainActor
final class NetworkBrowser {
    static let shared = NetworkBrowser()
    static let didChangeNotification = Notification.Name("Bifora.NetworkBrowserDidChange")

    /// The servers found so far, one per machine, without this Mac.
    private(set) var servers: [NetworkServer] = []
    private(set) var isRunning = false

    private var browsers: [NWBrowser] = []
    private var found: [String: [NetworkServer]] = [:]
    private lazy var localName = Host.current().localizedName

    /// What is known of the shares of a server, by its name.
    enum Shares {
        case reading
        case found([String])
        /// The server wants a login before it tells.
        case locked
    }
    static let sharesDidChangeNotification = Notification.Name("Bifora.NetworkSharesDidChange")
    private(set) var shares: [String: Shares] = [:]
    private var sharesRead: [String: Date] = [:]

    /// Asks an SMB server for its shares, without a password (the Keychain
    /// and guest access only), unless asked in the last minute.
    func readShares(of server: NetworkServer) {
        guard server.serviceType == NetworkServer.smb, let url = server.url,
              Date().timeIntervalSince(sharesRead[server.name] ?? .distantPast) > 60 else { return }
        sharesRead[server.name] = Date()
        if shares[server.name] == nil { shares[server.name] = .reading }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/smbutil")
            process.arguments = ["view", "-N", "//" + (url.host(percentEncoded: true) ?? "")]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            var text = "", ok = false
            if (try? process.run()) != nil {
                let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: watchdog)
                text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                process.waitUntilExit()
                watchdog.cancel()
                ok = process.terminationReason == .exit && process.terminationStatus == 0
            }
            let found = NetworkServer.shares(fromSmbutilView: text)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let browser = NetworkBrowser.shared
                    browser.shares[server.name] = ok ? .found(found) : .locked
                    NotificationCenter.default.post(name: Self.sharesDidChangeNotification, object: browser, userInfo: ["name": server.name])
                }
            }
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        for type in [NetworkServer.smb, NetworkServer.afp] {
            let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: NWParameters())
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                let names = results.compactMap { result -> String? in
                    if case .service(let name, _, _, _) = result.endpoint { return name }
                    return nil
                }
                DispatchQueue.main.async { self?.update(type: type, names: names) }
            }
            browser.start(queue: .main)
            browsers.append(browser)
        }
    }

    private func update(type: String, names: [String]) {
        found[type] = names.map { NetworkServer(name: $0, serviceType: type) }
        let merged = NetworkServer.merge(found.values.flatMap { $0 }, excluding: localName)
        guard merged != servers else { return }
        servers = merged
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}
