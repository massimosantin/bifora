import Foundation

public enum SortKey: String, Sendable, CaseIterable {
    case name, ext, size, date
}

public struct FileSortOrder: Equatable, Sendable {
    public var key: SortKey
    public var ascending: Bool

    public init(key: SortKey = .name, ascending: Bool = true) {
        self.key = key
        self.ascending = ascending
    }
}

public enum DirectoryLoader {
    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey, .isPackageKey,
        .fileSizeKey, .contentModificationDateKey,
    ]
    private static let keySet = Set(keys)

    /// Reads the content of `directory` (unsorted, without the ".." entry).
    public static func load(_ directory: URL, showHidden: Bool) throws -> [FileItem] {
        let fm = FileManager.default
        let urls = try fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [])

        var result: [FileItem] = []
        result.reserveCapacity(urls.count)
        for url in urls {
            let name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: keySet)
            let hidden = values?.isHidden ?? name.hasPrefix(".")
            if hidden && !showHidden { continue }

            let isSymlink = values?.isSymbolicLink ?? false
            var isDirectory = values?.isDirectory ?? false
            if isSymlink {
                // Resource values describe the link itself: follow it to know
                // whether Enter should navigate into it.
                var flag: ObjCBool = false
                isDirectory = fm.fileExists(atPath: url.path, isDirectory: &flag) && flag.boolValue
            }
            result.append(FileItem(
                url: url,
                name: name,
                isDirectory: isDirectory,
                isPackage: values?.isPackage ?? false,
                isSymlink: isSymlink,
                isHidden: hidden,
                size: isDirectory ? 0 : Int64(values?.fileSize ?? 0),
                modified: values?.contentModificationDate
            ))
        }
        return result
    }

    /// Directories first, then files, each group ordered by `order`.
    /// When sorting by extension or size, directories stay sorted by name.
    public static func sort(_ items: [FileItem], by order: FileSortOrder) -> [FileItem] {
        items.sorted { precedes($0, $1, order) }
    }

    private static func precedes(_ a: FileItem, _ b: FileItem, _ order: FileSortOrder) -> Bool {
        if a.isNavigable != b.isNavigable { return a.isNavigable }

        let byName = a.name.localizedStandardCompare(b.name)
        var primary: ComparisonResult = .orderedSame
        switch order.key {
        case .name:
            primary = byName
        case .ext:
            if !a.isNavigable { primary = a.ext.localizedStandardCompare(b.ext) }
        case .size:
            if !a.isNavigable { primary = compare(a.size, b.size) }
        case .date:
            primary = compare(a.modified ?? .distantPast, b.modified ?? .distantPast)
        }
        if primary != .orderedSame {
            return primary == (order.ascending ? .orderedAscending : .orderedDescending)
        }
        return byName == .orderedAscending
    }

    private static func compare<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
    }
}

public enum Wildcard {
    /// Matches `name` against one or more `;`-separated shell patterns
    /// (case-insensitive). `*.*` matches everything, with or without an extension.
    public static func matches(_ name: String, pattern: String) -> Bool {
        let patterns = pattern
            .split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return patterns.contains { p in
            fnmatch(p == "*.*" ? "*" : p, name, FNM_CASEFOLD) == 0
        }
    }
}
