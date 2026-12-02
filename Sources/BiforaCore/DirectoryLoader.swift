import Foundation

/// A column of a file list, and what the list is sorted by. `date` is
/// the date of modification; the raw values are saved in the defaults.
public enum SortKey: String, Sendable, CaseIterable {
    case name, ext, size, date
    case created, changed, accessed, added
    case kind, permissions, owner, group
    case linkTarget = "link", tags, allocated, flags, links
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
    /// With `details`, each row also carries the `FileDetails` those columns need.
    public static func load(
        _ directory: URL, showHidden: Bool, details: Set<SortKey> = []
    ) throws -> [FileItem] {
        let fm = FileManager.default
        // A link to a folder is listed as the folder, its rows under the link.
        let real = LinkedFolder.real(directory)
        let urls = try fm.contentsOfDirectory(
            at: real, includingPropertiesForKeys: keys, options: [])

        var result: [FileItem] = []
        result.reserveCapacity(urls.count)
        for found in urls {
            let name = found.lastPathComponent
            let values = try? found.resourceValues(forKeys: keySet)
            let url = LinkedFolder.url(found, in: directory, real: real)
            let hidden = values?.isHidden ?? name.hasPrefix(".")
            if hidden && !showHidden { continue }

            let isSymlink = values?.isSymbolicLink ?? false
            var isDirectory = values?.isDirectory ?? false
            var isPackage = values?.isPackage ?? false
            if isSymlink {
                // Resource values describe the link itself: follow it to know
                // whether Enter should navigate into it, or launch it.
                isDirectory = LinkedFolder.isFolder(url)
                isPackage = isDirectory
                    && (try? LinkedFolder.real(url).resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
            }
            result.append(FileItem(
                url: url,
                name: name,
                isDirectory: isDirectory,
                isPackage: PackageCheck.isPackage(url, systemSays: isPackage),
                isSymlink: isSymlink,
                isHidden: hidden,
                size: isDirectory ? 0 : Int64(values?.fileSize ?? 0),
                modified: values?.contentModificationDate,
                details: details.isEmpty ? nil : FileDetails.read(url, for: details)
            ))
        }
        return result
    }

    /// Directories first, then files, each group ordered by `order`.
    /// When sorting by extension or size, directories stay sorted by name;
    /// by size, those in `folderSizes` (by name) go by theirs, ahead of
    /// those not measured.
    public static func sort(_ items: [FileItem], by order: FileSortOrder, folderSizes: [String: Int64] = [:]) -> [FileItem] {
        items.sorted { precedes($0, $1, order, folderSizes) }
    }

    private static func precedes(_ a: FileItem, _ b: FileItem, _ order: FileSortOrder, _ folderSizes: [String: Int64]) -> Bool {
        if a.isNavigable != b.isNavigable { return a.isNavigable }

        let byName = a.name.localizedStandardCompare(b.name)
        var primary: ComparisonResult = .orderedSame
        switch order.key {
        case .name:
            primary = byName
        case .ext:
            if !a.isNavigable { primary = a.ext.localizedStandardCompare(b.ext) }
        case .size:
            if !a.isNavigable {
                primary = compare(a.size, b.size)
            } else if !folderSizes.isEmpty {
                primary = compare(folderSizes[a.name] ?? -1, folderSizes[b.name] ?? -1)
            }
        case .date:
            primary = compare(a.modified ?? .distantPast, b.modified ?? .distantPast)
        case .allocated:
            if !a.isNavigable { primary = compare(a.details?.allocated ?? 0, b.details?.allocated ?? 0) }
        default:
            primary = compareDetails(a.details, b.details, order.key)
        }
        if primary != .orderedSame {
            return primary == (order.ascending ? .orderedAscending : .orderedDescending)
        }
        return byName == .orderedAscending
    }

    private static func compareDetails(_ a: FileDetails?, _ b: FileDetails?, _ key: SortKey) -> ComparisonResult {
        // Rows without details (an archive, an unreadable file) come first.
        guard let a, let b else { return compare(a == nil ? 0 : 1, b == nil ? 0 : 1) }
        func text(_ x: String, _ y: String) -> ComparisonResult { x.localizedStandardCompare(y) }
        switch key {
        case .created: return compare(a.created ?? .distantPast, b.created ?? .distantPast)
        case .changed: return compare(a.changed ?? .distantPast, b.changed ?? .distantPast)
        case .accessed: return compare(a.accessed ?? .distantPast, b.accessed ?? .distantPast)
        case .added: return compare(a.added ?? .distantPast, b.added ?? .distantPast)
        case .kind: return text(a.kind ?? "", b.kind ?? "")
        case .permissions: return compare(a.mode & 0o7777, b.mode & 0o7777)
        case .owner: return text(AccountNames.user(a.owner), AccountNames.user(b.owner))
        case .group: return text(AccountNames.group(a.group), AccountNames.group(b.group))
        case .linkTarget: return text(a.linkTarget ?? "", b.linkTarget ?? "")
        case .tags: return text(a.tags.joined(separator: ","), b.tags.joined(separator: ","))
        case .flags: return compare(a.flags, b.flags)
        case .links: return compare(a.links, b.links)
        case .name, .ext, .size, .date, .allocated: return .orderedSame
        }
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

/// The quick filter of a panel: what is typed is looked for anywhere in
/// the names, whatever the capitals; with `*`, `?` or `;` it is a pattern,
/// as for Select Group.
public enum QuickFilter {
    public static func matches(_ name: String, filter: String) -> Bool {
        let text = filter.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return true }
        if text.contains(where: { "*?;".contains($0) }) { return Wildcard.matches(name, pattern: text) }
        return name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
