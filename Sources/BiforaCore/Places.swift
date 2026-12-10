import Foundation

/// A folder kept in sync by a cloud service.
public struct CloudDrive: Equatable, Sendable {
    public let url: URL
    public let title: String

    public init(url: URL, title: String) {
        self.url = url
        self.title = title
    }
}

/// The cloud folders of this Mac. macOS keeps iCloud Drive in
/// `~/Library/Mobile Documents` and gives every other service (OneDrive,
/// Proton Drive, Google Drive, Dropbox…) a folder in `~/Library/CloudStorage`.
public enum CloudDrives {
    private static let providerNames = [
        "OneDrive": "OneDrive", "ProtonDrive": "Proton Drive", "GoogleDrive": "Google Drive",
        "Dropbox": "Dropbox", "Box": "Box", "pCloud": "pCloud", "Nextcloud": "Nextcloud",
        "MEGA": "MEGA", "SynologyDrive": "Synology Drive", "iCloudDrive": "iCloud Drive",
    ]

    /// A readable name for a folder of `~/Library/CloudStorage`, which is
    /// called `Provider-Account`: `OneDrive-Personal` → `OneDrive – Personal`.
    public static func title(forFolderNamed name: String) -> String {
        let parts = name.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let provider = provider(ofFolderNamed: name)
        guard parts.count > 1 else { return provider }
        var account = parts[1]
        if account.hasSuffix("-folder") { account.removeLast("-folder".count) }
        return account.isEmpty ? provider : "\(provider) – \(account)"
    }

    /// The service a folder of `~/Library/CloudStorage` belongs to.
    static func provider(ofFolderNamed name: String) -> String {
        let first = name.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? name
        return providerNames[first] ?? first
    }

    /// The cloud folders found under a home directory: iCloud Drive first,
    /// then the others by name. A service with one account goes by its name
    /// alone, as in the Finder; with more, each has its account. A link to
    /// one of them is left out: OneDrive puts one beside its own folder.
    public static func find(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [CloudDrive] {
        let fm = FileManager.default
        var drives: [CloudDrive] = []
        let iCloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        if isDirectory(iCloud) {
            drives.append(CloudDrive(url: iCloud, title: "iCloud Drive"))
        }
        let storage = home.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        let names = (try? fm.contentsOfDirectory(atPath: storage.path)) ?? []
        let folders = names.filter { !$0.hasPrefix(".") && isDirectory(storage.appendingPathComponent($0)) }.sorted()
        // The real folders first, so that it is a link that is left out.
        func isLink(_ name: String) -> Bool { (try? fm.destinationOfSymbolicLink(atPath: storage.path + "/" + name)) != nil }
        var seen = Set<String>()
        let kept = (folders.filter { !isLink($0) } + folders.filter(isLink)).filter {
            seen.insert(storage.appendingPathComponent($0).resolvingSymlinksInPath().path).inserted
        }
        let accounts = Dictionary(grouping: kept, by: provider(ofFolderNamed:)).mapValues(\.count)
        let others = kept
            .map { name -> CloudDrive in
                let provider = provider(ofFolderNamed: name)
                return CloudDrive(
                    url: storage.appendingPathComponent(name, isDirectory: true),
                    title: accounts[provider] == 1 ? provider : title(forFolderNamed: name))
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return drives + others
    }

    /// The name of the drive whose own folder is `url`; nil for any other
    /// folder, those inside a drive included. Other folders cost nothing.
    public static func title(ofRoot url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let path = url.standardizedFileURL.path
        let library = home.standardizedFileURL.path + "/Library"
        guard path == library + "/Mobile Documents/com~apple~CloudDocs"
            || (path as NSString).deletingLastPathComponent == library + "/CloudStorage"
        else { return nil }
        return find(home: home).first { $0.url.standardizedFileURL.path == path }?.title
    }

    /// The drive `url` is in, if any. Symbolic links are followed, so the
    /// `~/OneDrive` shortcut counts as OneDrive.
    public static func drive(containing url: URL, among drives: [CloudDrive]) -> CloudDrive? {
        let path = url.resolvingSymlinksInPath().path
        return drives
            .filter { drive in
                let root = drive.url.resolvingSymlinksInPath().path
                return path == root || path.hasPrefix(root + "/")
            }
            .max { $0.url.path.count < $1.url.path.count }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var flag: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &flag) && flag.boolValue
    }
}

/// A file server announced on the local network.
public struct NetworkServer: Hashable, Sendable {
    public static let smb = "_smb._tcp"
    public static let afp = "_afpovertcp._tcp"

    public let name: String
    /// The Bonjour service it was found as: `_smb._tcp` or `_afpovertcp._tcp`.
    public let serviceType: String

    public init(name: String, serviceType: String) {
        self.name = name
        self.serviceType = serviceType
    }

    /// The address that connects to it by its Bonjour name, as the Finder
    /// does: `smb://Name._smb._tcp.local`.
    public var url: URL? {
        // Names often have spaces ("Mac di Anna"): they are percent-encoded
        // by hand, because URLComponents refuses them in a host.
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        guard let host = name.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let scheme = serviceType == Self.afp ? "afp" : "smb"
        return URL(string: "\(scheme)://\(host).\(serviceType).local")
    }

    /// The address of one of its shares: `smb://NAS._smb._tcp.local/Foto%202024`.
    public func url(ofShare share: String) -> URL? {
        url?.appendingPathComponent(share)
    }

    /// The disk shares in what `smbutil view` writes; the hidden ones
    /// (`C$`, `IPC$`) and printers are left out.
    public static func shares(fromSmbutilView output: String) -> [String] {
        output.split(separator: "\n").compactMap { line -> String? in
            // Names may have spaces: the type is the last word but the comment.
            guard let match = line.firstMatch(of: #/^(.+?)\s+Disk(\s|$)/#) else { return nil }
            let name = String(match.1).trimmingCharacters(in: .whitespaces)
            return name.hasSuffix("$") ? nil : name
        }
    }

    /// One entry per server, by name: a machine offering both protocols is
    /// listed once, as SMB. The Mac itself is left out.
    public static func merge(_ found: [NetworkServer], excluding localName: String?) -> [NetworkServer] {
        var byName: [String: NetworkServer] = [:]
        for server in found where server.name != localName {
            if byName[server.name] == nil || server.serviceType == smb { byName[server.name] = server }
        }
        return byName.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The address typed in "Connect to server": a full URL, or just
    /// `server/share`, which is taken as SMB. A WebDAV folder is an `http` or
    /// `https` address, also written `webdav://` or `davs://`; that of a
    /// SharePoint library may be the one copied from the browser.
    public static func url(fromTyped text: String) -> URL? {
        var trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        // Windows style: \\server\share
        if trimmed.hasPrefix("\\\\") {
            trimmed = String(trimmed.dropFirst(2)).replacingOccurrences(of: "\\", with: "/")
        }
        if !trimmed.contains("://") { trimmed = "smb://" + trimmed }
        // An address pasted from a browser is already encoded: only one
        // typed by hand, with spaces, needs it.
        let encoded = URL(string: trimmed, encodingInvalidCharacters: false) != nil
            ? trimmed : trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? trimmed
        guard var parts = URLComponents(string: encoded), let scheme = parts.scheme?.lowercased(),
              parts.host?.isEmpty == false else { return nil }
        switch scheme {
        case "webdav", "dav": parts.scheme = "http"
        case "webdavs", "davs": parts.scheme = "https"
        case "smb", "afp", "nfs", "ftp", "ftps", "http", "https", "cifs", "vnc": break
        default: return nil
        }
        return parts.url.map(sharePointFolder)
    }

    /// The folder a SharePoint page shows, as the address WebDAV wants. The
    /// browser is on `…/Library/Forms/AllItems.aspx`, with the folder open,
    /// if not the first, in `id` (`RootFolder` on older servers).
    static func sharePointFolder(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(parts.scheme), parts.path.lowercased().hasSuffix(".aspx"),
              let forms = parts.path.range(of: "/Forms/", options: [.backwards, .caseInsensitive]) else { return url }
        let open = parts.queryItems?.first { ["id", "rootfolder"].contains($0.name.lowercased()) }?.value
        parts.path = open.flatMap { $0.hasPrefix("/") ? $0 : nil } ?? String(parts.path[..<forms.lowerBound])
        parts.query = nil
        parts.fragment = nil
        return parts.url ?? url
    }

    /// Whether a mount that failed was of SharePoint Online, which wants a
    /// Microsoft 365 login that the WebDAV of macOS cannot give.
    public static func isSharePointOnline(_ url: URL) -> Bool {
        url.host()?.lowercased().hasSuffix(".sharepoint.com") == true
    }
}
