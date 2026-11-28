import Foundation

/// The columns of a file list. Every column sorts by what it shows.
extension SortKey {
    /// The title of the column, in its header and in the menus.
    public var title: String {
        switch self {
        case .name: return L("Nome")
        case .ext: return L("Est.")
        case .size: return L("Dimensione")
        case .date: return L("Modificato")
        case .created: return L("Creato")
        case .changed: return L("Attributi cambiati")
        case .accessed: return L("Ultimo accesso")
        case .added: return L("Aggiunto")
        case .kind: return L("Tipo")
        case .permissions: return L("Permessi")
        case .owner: return L("Proprietario")
        case .group: return L("Gruppo")
        case .linkTarget: return L("Destinazione link")
        case .tags: return L("Etichette")
        case .allocated: return L("Su disco")
        case .flags: return L("Flag")
        case .links: return L("Link fisici")
        }
    }

    /// What the column shows, for the tooltip of its header.
    public var help: String {
        switch self {
        case .name: return L("Nome del file")
        case .ext: return L("Estensione del nome")
        case .size: return L("Dimensione del file; Spazio la calcola per le cartelle")
        case .date: return L("Data dell'ultima modifica del contenuto")
        case .created: return L("Data di creazione")
        case .changed: return L("Ultima modifica di permessi, proprietario o link (ctime)")
        case .accessed: return L("Data dell'ultima lettura")
        case .added: return L("Data in cui il file è stato messo nella cartella")
        case .kind: return L("Tipo di documento, come lo descrive macOS")
        case .permissions: return L("Permessi di lettura, scrittura ed esecuzione; @ attributi estesi, + ACL")
        case .owner: return L("Utente proprietario")
        case .group: return L("Gruppo proprietario")
        case .linkTarget: return L("Dove punta il link simbolico")
        case .tags: return L("Etichette del Finder")
        case .allocated: return L("Spazio occupato sul disco")
        case .flags: return L("Flag del file system (chflags)")
        case .links: return L("Numero di link fisici")
        }
    }

    public var defaultWidth: Double {
        switch self {
        case .name: return 280
        case .ext: return 56
        case .size, .allocated: return 86
        case .date, .created, .changed, .accessed, .added: return 126
        case .kind: return 150
        case .permissions: return 96
        case .owner, .group: return 80
        case .linkTarget: return 220
        case .tags: return 110
        case .flags: return 90
        case .links: return 50
        }
    }

    public var minimumWidth: Double {
        switch self {
        case .name: return 120
        case .ext, .links: return 36
        default: return 60
        }
    }

    /// Numbers line up on the right.
    public var isRightAligned: Bool {
        self == .size || self == .allocated || self == .links
    }

    /// Whether the column needs the `FileDetails` of the rows.
    public var needsDetails: Bool {
        switch self {
        case .name, .ext, .size, .date: return false
        default: return true
        }
    }

    /// The columns grouped as the menus list them.
    public static let groups: [[SortKey]] = [
        [.name, .ext, .size, .allocated],
        [.date, .created, .changed, .accessed, .added],
        [.kind, .tags, .linkTarget],
        [.permissions, .owner, .group, .flags, .links],
    ]
}

/// Which columns a panel shows after the name, in which order and how wide.
/// The name is always there and always first.
public struct ColumnLayout: Equatable, Sendable {
    public struct Column: Equatable, Sendable {
        public var key: SortKey
        public var width: Double

        public init(key: SortKey, width: Double? = nil) {
            self.key = key
            self.width = width ?? key.defaultWidth
        }
    }

    public private(set) var columns: [Column]

    public init(_ columns: [Column]) {
        var seen = Set<SortKey>([.name])
        self.columns = columns.filter { seen.insert($0.key).inserted }
    }

    public init(keys: [SortKey]) {
        self.init(keys.map { Column(key: $0) })
    }

    /// Extension, size and date of modification.
    public static let standard = ColumnLayout(keys: [.ext, .size, .date])

    public var keys: [SortKey] { columns.map(\.key) }

    public func contains(_ key: SortKey) -> Bool {
        key == .name || columns.contains { $0.key == key }
    }

    public func width(of key: SortKey) -> Double? {
        columns.first { $0.key == key }?.width
    }

    /// The columns whose rows need `FileDetails`.
    public var detailColumns: Set<SortKey> {
        Set(keys.filter(\.needsDetails))
    }

    /// Shows a hidden column, at the end, or hides a shown one. The name
    /// cannot be hidden.
    public mutating func toggle(_ key: SortKey) {
        guard key != .name else { return }
        if let index = columns.firstIndex(where: { $0.key == key }) {
            columns.remove(at: index)
        } else {
            columns.append(Column(key: key))
        }
    }

    public mutating func setWidth(_ width: Double, of key: SortKey) {
        guard let index = columns.firstIndex(where: { $0.key == key }) else { return }
        columns[index].width = max(key.minimumWidth, width.rounded())
    }

    /// Puts the shown columns in the order of `keys`; those not named
    /// keep their place after them.
    public mutating func reorder(_ keys: [SortKey]) {
        let byKey = Dictionary(columns.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var ordered = keys.compactMap { byKey[$0] }
        var seen = Set(ordered.map(\.key))
        ordered += columns.filter { seen.insert($0.key).inserted }
        columns = ordered
    }

    /// Moves the shown column at `from` to `to` (indexes among the shown columns).
    public mutating func move(from: Int, to: Int) {
        guard columns.indices.contains(from) else { return }
        let column = columns.remove(at: from)
        columns.insert(column, at: max(0, min(to, columns.count)))
    }

    /// For the defaults: "date:126" per column.
    public var encoded: [String] {
        columns.map { "\($0.key.rawValue):\(Int($0.width))" }
    }

    /// Unknown columns are skipped; nothing saved means the standard layout.
    public init(encoded: [String]?) {
        guard let encoded else {
            self = .standard
            return
        }
        self.init(encoded.compactMap { entry -> Column? in
            let parts = entry.split(separator: ":", maxSplits: 1)
            guard let key = parts.first.flatMap({ SortKey(rawValue: String($0)) }) else { return nil }
            let width = parts.count > 1 ? Double(parts[1]).map { max(key.minimumWidth, $0) } : nil
            return Column(key: key, width: width)
        })
    }
}
