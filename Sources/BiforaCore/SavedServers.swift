import Foundation

/// A server kept by the user under a name: where it is, the folder to
/// open, the key to use, a group and notes. Its password, if any, is in
/// the Keychain, never here.
public struct SavedServer: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// Empty for none.
    public var group: String
    public var host: String
    /// Empty for the user of this Mac, or the one of `~/.ssh/config`.
    public var user: String
    public var port: Int?
    /// Absolute; empty for the home folder.
    public var folder: String
    /// A private key for this server, `~` allowed; empty for those ssh
    /// finds by itself.
    public var keyFile: String
    public var notes: String

    public init(id: String = UUID().uuidString, name: String = "", group: String = "", host: String = "", user: String = "",
                port: Int? = nil, folder: String = "", keyFile: String = "", notes: String = "") {
        self.id = id
        self.name = name
        self.group = group
        self.host = host
        self.user = user
        self.port = port
        self.folder = folder
        self.keyFile = keyFile
        self.notes = notes
    }

    /// A server to keep, from one reached by its address.
    public init(location: RemoteLocation, name: String = "") {
        self.init(name: name, host: location.host, user: location.user ?? "", port: location.port, folder: location.path)
    }

    // Fields missing from what an older Bifora wrote are left empty.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String { (try? values.decodeIfPresent(String.self, forKey: key)) ?? nil ?? "" }
        id = text(.id).isEmpty ? UUID().uuidString : text(.id)
        name = text(.name)
        group = text(.group)
        host = text(.host)
        user = text(.user)
        port = (try? values.decodeIfPresent(Int.self, forKey: .port)) ?? nil
        folder = text(.folder)
        keyFile = text(.keyFile)
        notes = text(.notes)
    }

    /// Where a panel goes: the server, in its folder.
    public var location: RemoteLocation {
        RemoteLocation(user: user.isEmpty ? nil : user, host: host, port: port, path: folder)
    }

    /// Its name, else its address.
    public var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? location.title : trimmed
    }

    /// `user@host:port` and the folder, as a person reads them.
    public var address: String {
        location.title + (folder.isEmpty ? "" : ":" + folder)
    }

    /// Whether it is the server of `location`, folders aside.
    public func matches(_ location: RemoteLocation) -> Bool {
        !location.isContainer && location.server == self.location.server
    }

    /// What is wrong with it, for the editor; nil when it can be kept.
    public var problem: String? {
        let host = host.trimmingCharacters(in: .whitespaces)
        if host.isEmpty { return L("Manca il server.") }
        if host.contains(" ") || host.contains("/") || host.contains("@") { return L("Il server è un nome o un indirizzo, senza spazi, «/» né «@».") }
        if user.contains(" ") || user.contains("@") || user.contains(":") { return L("L'utente non può avere spazi, «@» né «:».") }
        if let port, !(1...65535).contains(port) { return L("La porta va da 1 a 65535.") }
        if !folder.isEmpty, !folder.hasPrefix("/") { return L("La cartella iniziale comincia con «/».") }
        return nil
    }

    /// The options ssh takes for its key: none when it has none.
    public var identityOptions: [String] {
        let key = keyFile.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return [] }
        return ["-i", (key as NSString).expandingTildeInPath]
    }
}

/// The servers kept, as JSON, and how lists and menus show them.
public enum ServerLibrary {
    public static func encode(_ servers: [SavedServer]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(servers)
    }

    public static func decode(_ data: Data) -> [SavedServer] {
        (try? JSONDecoder().decode([SavedServer].self, from: data)) ?? []
    }

    /// The servers by group: those with no group first, then the groups
    /// in alphabetical order; by name within each.
    public static func grouped(_ servers: [SavedServer]) -> [(group: String, servers: [SavedServer])] {
        let byGroup = Dictionary(grouping: servers) { $0.group.trimmingCharacters(in: .whitespaces) }
        return byGroup.keys.sorted { lhs, rhs in
            if lhs.isEmpty != rhs.isEmpty { return lhs.isEmpty }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }.map { group in
            (group, byGroup[group]!.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        }
    }

    /// The names of the groups in use, in order.
    public static func groups(_ servers: [SavedServer]) -> [String] {
        grouped(servers).map(\.group).filter { !$0.isEmpty }
    }

    /// The kept server of `location`, if any.
    public static func server(for location: RemoteLocation, in servers: [SavedServer]) -> SavedServer? {
        servers.first { $0.matches(location) }
    }

    /// `name`, or `name 2`, `name 3`… when the name is taken.
    public static func uniqueName(_ name: String, among servers: [SavedServer]) -> String {
        let taken = Set(servers.map(\.title))
        guard taken.contains(name) else { return name }
        var number = 2
        while taken.contains("\(name) \(number)") { number += 1 }
        return "\(name) \(number)"
    }
}
