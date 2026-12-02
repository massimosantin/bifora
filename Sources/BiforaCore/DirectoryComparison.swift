import Foundation

/// What a file or folder is on one side of a comparison.
public struct ComparedItem: Equatable, Sendable {
    public enum Kind: Sendable { case file, directory, symlink, other }

    public let url: URL
    public let name: String
    public let kind: Kind
    /// Bytes of a file; for a symbolic link, the length of its target.
    public let size: Int64
    public let modified: Date?

    public init(url: URL, name: String, kind: Kind, size: Int64 = 0, modified: Date? = nil) {
        self.url = url
        self.name = name
        self.kind = kind
        self.size = size
        self.modified = modified
    }
}

/// How the two sides of a row compare.
public enum ComparisonState: String, Sendable, CaseIterable {
    case leftOnly, rightOnly
    /// Same size and date (or same content, when compared by content).
    case equal
    case leftNewer, rightNewer
    /// Not the same, with no date to tell which is newer.
    case different
    /// A file on one side, a folder on the other.
    case kindMismatch
    /// A folder whose content could not be read on one of the sides.
    case unreadable
}

/// What synchronizing does with a row.
public enum SyncAction: String, Sendable, CaseIterable {
    case none, copyToRight, copyToLeft, deleteLeft, deleteRight
}

/// Which way the files go when synchronizing.
public enum SyncDirection: String, Sendable, CaseIterable {
    case both, leftToRight, rightToLeft
}

/// One row of a comparison: a path found on the left, on the right or on
/// both sides.
public struct ComparisonEntry: Equatable, Sendable {
    /// Relative to the two folders compared, components joined by "/".
    public let path: String
    public let left: ComparedItem?
    public let right: ComparedItem?
    public let state: ComparisonState

    public init(path: String, left: ComparedItem?, right: ComparedItem?, state: ComparisonState) {
        self.path = path
        self.left = left
        self.right = right
        self.state = state
    }

    public var name: String { (path as NSString).lastPathComponent }

    /// True when the row is a folder on every side where it exists.
    public var isDirectory: Bool {
        [left, right].compactMap { $0 }.allSatisfy { $0.kind == .directory }
    }

    /// The action a synchronization in `direction` starts from. With
    /// `deleteExtra`, a one-way synchronization makes the destination a
    /// copy of the source: what the source lacks is deleted and what
    /// differs is overwritten, newer or not.
    public func proposedAction(_ direction: SyncDirection, deleteExtra: Bool = false) -> SyncAction {
        switch direction {
        case .both:
            switch state {
            case .leftOnly, .leftNewer: return .copyToRight
            case .rightOnly, .rightNewer: return .copyToLeft
            case .equal, .different, .kindMismatch, .unreadable: return .none
            }
        case .leftToRight:
            switch state {
            case .leftOnly, .leftNewer, .different: return .copyToRight
            case .rightOnly: return deleteExtra ? .deleteRight : .none
            case .rightNewer, .kindMismatch: return deleteExtra ? .copyToRight : .none
            case .equal, .unreadable: return .none
            }
        case .rightToLeft:
            switch state {
            case .rightOnly, .rightNewer, .different: return .copyToLeft
            case .leftOnly: return deleteExtra ? .deleteLeft : .none
            case .leftNewer, .kindMismatch: return deleteExtra ? .copyToLeft : .none
            case .equal, .unreadable: return .none
            }
        }
    }

    /// Whether `action` can be chosen for this row: a copy needs its
    /// source, a deletion something to delete. Nothing is done to a folder
    /// that could not be read, since what it holds is unknown.
    public func allows(_ action: SyncAction) -> Bool {
        if state == .unreadable { return action == .none }
        switch action {
        case .none: return true
        case .copyToRight, .deleteLeft: return left != nil
        case .copyToLeft, .deleteRight: return right != nil
        }
    }
}

/// The choices that shape a comparison.
public struct ComparisonOptions: Equatable, Sendable {
    /// Goes into the folders found on both sides.
    public var includeSubfolders = true
    /// Files of the same size are read and compared byte by byte: equal
    /// content means equal files, whatever their dates.
    public var byContent = false
    /// Only size (and content) count, never the date.
    public var ignoreDates = false
    /// Dates exactly one hour apart count as equal, as happens after a
    /// change of daylight saving time on volumes that store local time.
    public var ignoreHourShift = false
    public var includeHidden = false
    /// Names of the files to compare, as `*.txt; *.md`; empty for all.
    /// Folders are always compared.
    public var pattern = ""
    /// Dates closer than this are equal: some volumes keep them to the
    /// second, FAT to two seconds.
    public var dateTolerance: TimeInterval = 2

    public init() {}
}

/// Compares two folders, and the folders inside them, by name. Create it,
/// then call `run()` on a background thread; `cancel()` may be called from
/// any thread meanwhile.
public final class DirectoryComparison: @unchecked Sendable {
    public let left: URL
    public let right: URL
    public let options: ComparisonOptions
    /// Called on the thread of `run()` with each folder it reads, relative
    /// to the two compared.
    public var onFolder: ((String) -> Void)?

    private let lock = NSLock()
    private var cancelled = false
    private var caseSensitive = true
    private var entries: [ComparisonEntry] = []

    public init(left: URL, right: URL, options: ComparisonOptions) {
        self.left = left.standardizedFileURL
        self.right = right.standardizedFileURL
        self.options = options
    }

    public var isCancelled: Bool { lock.withLock { cancelled } }

    public func cancel() {
        lock.withLock { cancelled = true }
    }

    /// The rows in the order of a tree: in every folder the subfolders
    /// first, then the files, each by name; a folder found on one side only
    /// is followed by what it holds. Folders found on both sides have no
    /// row of their own: only what differs inside them does.
    public func run() throws -> [ComparisonEntry] {
        // A name matches whatever its capitals when either volume ignores them.
        caseSensitive = NameMatching.isCaseSensitive(left) && NameMatching.isCaseSensitive(right)
        entries = []
        let leftItems = try read(left)
        let rightItems = try read(right)
        try walk("", leftItems, rightItems)
        return entries
    }

    // MARK: - Walking

    private func walk(_ path: String, _ leftItems: [ComparedItem]?, _ rightItems: [ComparedItem]?) throws {
        try checkCancelled()
        onFolder?(path)
        for (l, r) in pairs(leftItems ?? [], rightItems ?? []) {
            try checkCancelled()
            let name = (l ?? r)?.name ?? ""
            let childPath = path.isEmpty ? name : path + "/" + name
            let leftIsFolder = l?.kind == .directory
            let rightIsFolder = r?.kind == .directory

            if let l, let r, !(leftIsFolder && rightIsFolder) {
                entries.append(ComparisonEntry(path: childPath, left: l, right: r, state: compare(l, r)))
                continue
            }
            if l == nil || r == nil {
                let item = (l ?? r)!
                guard item.kind == .directory else {
                    entries.append(ComparisonEntry(path: childPath, left: l, right: r, state: l != nil ? .leftOnly : .rightOnly))
                    continue
                }
                // A folder on one side only, then all it holds.
                let index = entries.count
                entries.append(ComparisonEntry(path: childPath, left: l, right: r, state: l != nil ? .leftOnly : .rightOnly))
                guard options.includeSubfolders else { continue }
                guard let content = try? read(item.url) else {
                    entries[index] = ComparisonEntry(path: childPath, left: l, right: r, state: .unreadable)
                    continue
                }
                try walk(childPath, l != nil ? content : nil, r != nil ? content : nil)
                continue
            }
            // A folder on both sides.
            guard options.includeSubfolders, let l, let r else { continue }
            let leftContent = try? read(l.url)
            let rightContent = try? read(r.url)
            guard let leftContent, let rightContent else {
                entries.append(ComparisonEntry(path: childPath, left: l, right: r, state: .unreadable))
                continue
            }
            try walk(childPath, leftContent, rightContent)
        }
    }

    /// The items of the two sides that go together, in the order of the rows.
    private func pairs(_ leftItems: [ComparedItem], _ rightItems: [ComparedItem]) -> [(ComparedItem?, ComparedItem?)] {
        var byKey: [String: Int] = [:]
        var result: [(ComparedItem?, ComparedItem?)] = []
        for item in leftItems {
            let key = NameMatching.key(item.name, caseSensitive: caseSensitive)
            if byKey[key] == nil { byKey[key] = result.count }
            result.append((item, nil))
        }
        for item in rightItems {
            let key = NameMatching.key(item.name, caseSensitive: caseSensitive)
            if let index = byKey.removeValue(forKey: key) {
                result[index].1 = item
            } else {
                result.append((nil, item))
            }
        }
        return result.sorted { a, b in
            let aFolder = Self.isFolderRow(a)
            let bFolder = Self.isFolderRow(b)
            if aFolder != bFolder { return aFolder }
            let aName = (a.0 ?? a.1)?.name ?? ""
            let bName = (b.0 ?? b.1)?.name ?? ""
            return aName.localizedStandardCompare(bName) == .orderedAscending
        }
    }

    private static func isFolderRow(_ pair: (ComparedItem?, ComparedItem?)) -> Bool {
        [pair.0, pair.1].compactMap { $0 }.allSatisfy { $0.kind == .directory }
    }

    // MARK: - Comparing

    private enum Order { case same, leftNewer, rightNewer }

    private func compare(_ l: ComparedItem, _ r: ComparedItem) -> ComparisonState {
        if l.kind != r.kind { return l.kind == .directory || r.kind == .directory ? .kindMismatch : .different }
        let order = options.ignoreDates ? .same : dateOrder(l.modified, r.modified)
        if l.kind == .symlink {
            let same = (try? FileManager.default.destinationOfSymbolicLink(atPath: l.url.path))
                == (try? FileManager.default.destinationOfSymbolicLink(atPath: r.url.path))
            if same { return .equal }
            return state(for: order)
        }
        if options.byContent, l.kind == .file {
            if l.size == r.size, Self.sameContent(l.url, r.url, shouldStop: { [self] in isCancelled }) {
                return .equal
            }
            return state(for: order)
        }
        if order == .same { return l.size == r.size ? .equal : .different }
        return state(for: order)
    }

    private func state(for order: Order) -> ComparisonState {
        switch order {
        case .same: return .different
        case .leftNewer: return .leftNewer
        case .rightNewer: return .rightNewer
        }
    }

    private func dateOrder(_ l: Date?, _ r: Date?) -> Order {
        guard let l, let r else { return .same }
        let difference = l.timeIntervalSince(r)
        let tolerance = options.dateTolerance
        if abs(difference) <= tolerance { return .same }
        if options.ignoreHourShift, abs(abs(difference) - 3600) <= tolerance { return .same }
        return difference > 0 ? .leftNewer : .rightNewer
    }

    /// True when the two files hold the same bytes.
    static func sameContent(_ a: URL, _ b: URL, shouldStop: () -> Bool) -> Bool {
        guard let first = try? FileHandle(forReadingFrom: a),
              let second = try? FileHandle(forReadingFrom: b) else { return false }
        defer {
            try? first.close()
            try? second.close()
        }
        let chunk = 1 << 20
        while true {
            if shouldStop() { return false }
            guard let x = try? first.read(upToCount: chunk) ?? Data(),
                  let y = try? second.read(upToCount: chunk) ?? Data() else { return false }
            if x != y { return false }
            if x.isEmpty { return true }
        }
    }

    // MARK: - Reading

    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .isHiddenKey,
        .fileSizeKey, .contentModificationDateKey,
    ]

    /// The content of a folder that the options let in.
    private func read(_ directory: URL) throws -> [ComparedItem] {
        let real = LinkedFolder.real(directory)
        let urls = try FileManager.default.contentsOfDirectory(
            at: real, includingPropertiesForKeys: Self.keys, options: [])
        let wanted = Set(Self.keys)
        let pattern = options.pattern.trimmingCharacters(in: .whitespaces)
        return urls.compactMap { found in
            let name = found.lastPathComponent
            let values = try? found.resourceValues(forKeys: wanted)
            let url = LinkedFolder.url(found, in: directory, real: real)
            let hidden = values?.isHidden ?? name.hasPrefix(".")
            if hidden, !options.includeHidden { return nil }
            // The values describe a link itself, never what it points to.
            let kind: ComparedItem.Kind
            if values?.isSymbolicLink == true {
                kind = .symlink
            } else if values?.isDirectory == true {
                kind = .directory
            } else if values?.isRegularFile == true {
                kind = .file
            } else {
                kind = .other
            }
            if kind != .directory, !pattern.isEmpty, !Wildcard.matches(name, pattern: pattern) { return nil }
            var size = Int64(values?.fileSize ?? 0)
            if kind == .symlink {
                var info = stat()
                if lstat(url.path, &info) == 0 { size = Int64(info.st_size) }
            }
            return ComparedItem(
                url: url, name: name, kind: kind, size: kind == .directory ? 0 : size,
                modified: values?.contentModificationDate)
        }
    }

    private func checkCancelled() throws {
        if isCancelled { throw CancellationError() }
    }
}

/// How names are matched between two folders.
public enum NameMatching {
    /// The form of `name` that a matching name shares: Unicode in its
    /// composed form (volumes store accents either way), and without
    /// capitals when they do not count.
    public static func key(_ name: String, caseSensitive: Bool) -> String {
        let composed = name.precomposedStringWithCanonicalMapping
        return caseSensitive ? composed : composed.folding(options: [.caseInsensitive], locale: nil)
    }

    /// Whether the volume of `url` tells names apart by their capitals.
    /// A path that does not exist (yet) is judged by the folder above it.
    public static func isCaseSensitive(_ url: URL) -> Bool {
        var current = url.standardizedFileURL
        while true {
            if let values = try? current.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]),
               let sensitive = values.volumeSupportsCaseSensitiveNames {
                return sensitive
            }
            if current.path == "/" { return false }
            current = current.deletingLastPathComponent()
        }
    }
}

/// The two panels compared by name: what each one should mark.
public enum PanelComparison {
    public struct Marks: Equatable, Sendable {
        public var left: Set<String> = []
        public var right: Set<String> = []
        public var isEmpty: Bool { left.isEmpty && right.isEmpty }
    }

    /// The names to mark in each list: what the other list lacks, and the
    /// newer of two files with the same name. Two files of the same date
    /// but different size are both marked, as are a file and a folder with
    /// the same name. Folders on both sides are not looked into.
    public static func marks(
        left: [FileItem], right: [FileItem], caseSensitive: Bool, dateTolerance: TimeInterval = 2
    ) -> Marks {
        func rows(_ items: [FileItem]) -> [String: FileItem] {
            var result: [String: FileItem] = [:]
            for item in items where !item.isParentEntry {
                let key = NameMatching.key(item.name, caseSensitive: caseSensitive)
                if result[key] == nil { result[key] = item }
            }
            return result
        }
        let leftRows = rows(left)
        let rightRows = rows(right)
        var marks = Marks()
        for (key, l) in leftRows {
            guard let r = rightRows[key] else {
                marks.left.insert(l.name)
                continue
            }
            if l.isDirectory != r.isDirectory {
                marks.left.insert(l.name)
                marks.right.insert(r.name)
                continue
            }
            if l.isDirectory { continue }
            let difference = (l.modified ?? .distantPast).timeIntervalSince(r.modified ?? .distantPast)
            if difference > dateTolerance {
                marks.left.insert(l.name)
            } else if difference < -dateTolerance {
                marks.right.insert(r.name)
            } else if l.size != r.size {
                marks.left.insert(l.name)
                marks.right.insert(r.name)
            }
        }
        for (key, r) in rightRows where leftRows[key] == nil {
            marks.right.insert(r.name)
        }
        return marks
    }
}
