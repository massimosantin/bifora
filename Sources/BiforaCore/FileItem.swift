import Foundation

/// One row of a panel: a file, a directory, or the ".." entry.
public struct FileItem: Hashable, Sendable {
    public let url: URL
    public let name: String
    /// True for directories and for symlinks that point to a directory.
    public let isDirectory: Bool
    /// Bundles such as `.app`: directories on disk, but opened like files.
    public let isPackage: Bool
    public let isSymlink: Bool
    public let isHidden: Bool
    /// Logical size in bytes; 0 for directories.
    public let size: Int64
    public let modified: Date?
    public let isParentEntry: Bool
    /// Owner, permissions, other dates…: only when a column shows them.
    public var details: FileDetails?

    public init(
        url: URL,
        name: String,
        isDirectory: Bool,
        isPackage: Bool = false,
        isSymlink: Bool = false,
        isHidden: Bool = false,
        size: Int64 = 0,
        modified: Date? = nil,
        isParentEntry: Bool = false,
        details: FileDetails? = nil
    ) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isSymlink = isSymlink
        self.isHidden = isHidden
        self.size = size
        self.modified = modified
        self.isParentEntry = isParentEntry
        self.details = details
    }

    /// The ".." entry shown at the top of every directory except the root.
    public static func parentEntry(of directory: URL) -> FileItem {
        FileItem(
            url: directory.deletingLastPathComponent(),
            name: "..",
            isDirectory: true,
            isParentEntry: true
        )
    }

    /// Directories you enter with Enter. Packages are not navigable by default.
    public var isNavigable: Bool { isDirectory && !isPackage }

    /// Name without extension (the whole name for directories and dotfiles).
    public var baseName: String { splitName.base }

    /// Extension without the dot; empty for directories and dotfiles.
    public var ext: String { splitName.ext }

    private var splitName: (base: String, ext: String) {
        if isNavigable || isParentEntry { return (name, "") }
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, "") }
        let ext = String(name[name.index(after: dot)...])
        if ext.isEmpty { return (name, "") }
        return (String(name[..<dot]), ext)
    }
}
