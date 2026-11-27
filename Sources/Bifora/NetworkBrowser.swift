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
