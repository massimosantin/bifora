import Foundation
import UniformTypeIdentifiers

/// What a panel can show of a file besides name, size and date: read only
/// when a column asks for it, so that the plain lists stay quick.
public struct FileDetails: Hashable, Sendable {
    /// Type and permission bits, as `st_mode`.
    public var mode: UInt16 = 0
    public var owner: UInt32 = 0
    public var group: UInt32 = 0
    /// Number of hard links.
    public var links: UInt16 = 0
    /// The `chflags` flags.
    public var flags: UInt32 = 0
    /// Bytes taken on disk, which can differ from the size (sparse or
    /// compressed files, small files in whole blocks).
    public var allocated: Int64 = 0
    public var created: Date?
    public var accessed: Date?
    /// Last change of the attributes (permissions, owner, links): `ctime`.
    public var changed: Date?
    /// When the file was put in its folder.
    public var added: Date?
    public var hasExtendedAttributes = false
    public var hasACL = false
    /// Where a symbolic link points, as written in the link.
    public var linkTarget: String?
    /// True for a link whose target does not exist.
    public var linkIsBroken = false
    /// The kind of file in words: "PDF document".
    public var kind: String?
    /// The tags of the Finder.
    public var tags: [String] = []

    public init(
        mode: UInt16 = 0, owner: UInt32 = 0, group: UInt32 = 0, links: UInt16 = 0, flags: UInt32 = 0,
        allocated: Int64 = 0, created: Date? = nil, accessed: Date? = nil, changed: Date? = nil,
        added: Date? = nil, hasExtendedAttributes: Bool = false, hasACL: Bool = false,
        linkTarget: String? = nil, linkIsBroken: Bool = false, kind: String? = nil, tags: [String] = []
    ) {
        self.mode = mode
        self.owner = owner
        self.group = group
        self.links = links
        self.flags = flags
        self.allocated = allocated
        self.created = created
        self.accessed = accessed
        self.changed = changed
        self.added = added
        self.hasExtendedAttributes = hasExtendedAttributes
        self.hasACL = hasACL
        self.linkTarget = linkTarget
        self.linkIsBroken = linkIsBroken
        self.kind = kind
        self.tags = tags
    }

    /// The details of the file at `url` (of the link itself for a link)
    /// that `columns` need; nil when the file cannot be read.
    public static func read(_ url: URL, for columns: Set<SortKey>) -> FileDetails? {
        let path = url.path
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        var details = FileDetails(
            mode: info.st_mode, owner: info.st_uid, group: info.st_gid, links: info.st_nlink,
            flags: info.st_flags, allocated: Int64(info.st_blocks) * 512,
            created: date(info.st_birthtimespec), accessed: date(info.st_atimespec),
            changed: date(info.st_ctimespec))

        if columns.contains(.permissions) {
            details.hasExtendedAttributes = listxattr(path, nil, 0, XATTR_NOFOLLOW) > 0
            if let acl = acl_get_link_np(path, ACL_TYPE_EXTENDED) {
                details.hasACL = true
                acl_free(UnsafeMutableRawPointer(acl))
            }
        }
        if details.isSymlink, columns.contains(.linkTarget) {
            details.linkTarget = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
            var target = stat()
            details.linkIsBroken = stat(path, &target) != 0
        }

        var keys = Set<URLResourceKey>()
        if columns.contains(.kind) { keys.insert(.localizedTypeDescriptionKey) }
        if columns.contains(.added) { keys.insert(.addedToDirectoryDateKey) }
        if columns.contains(.tags) { keys.insert(.tagNamesKey) }
        if !keys.isEmpty {
            // URL keeps what it read once: ask a fresh one.
            let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: keys)
            details.kind = values?.localizedTypeDescription
            if columns.contains(.kind), PackageCheck.isFolderNamedLikeBundle(url) {
                details.kind = UTType.folder.localizedDescription
            }
            details.added = values?.addedToDirectoryDate
            details.tags = values?.tagNames ?? []
        }
        return details
    }

    private static func date(_ time: timespec) -> Date? {
        guard time.tv_sec != 0 || time.tv_nsec != 0 else { return nil }
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000)
    }

    public var isSymlink: Bool { mode & S_IFMT == S_IFLNK }

    /// The permissions as `ls -l` writes them: `drwxr-xr-x@`, with `@` for
    /// extended attributes and `+` for an access control list.
    public var symbolicPermissions: String {
        let type: Character
        switch mode & S_IFMT {
        case S_IFDIR: type = "d"
        case S_IFLNK: type = "l"
        case S_IFIFO: type = "p"
        case S_IFSOCK: type = "s"
        case S_IFCHR: type = "c"
        case S_IFBLK: type = "b"
        default: type = "-"
        }
        var text = String(type)
        let special: [(set: UInt16, on: Character, off: Character)] = [
            (S_ISUID, "s", "S"), (S_ISGID, "s", "S"), (S_ISVTX, "t", "T"),
        ]
        for (index, shift) in [6, 3, 0].enumerated() {
            let bits = (mode >> UInt16(shift)) & 0o7
            text.append(bits & 0o4 != 0 ? "r" : "-")
            text.append(bits & 0o2 != 0 ? "w" : "-")
            let execute = bits & 0o1 != 0
            if mode & special[index].set != 0 {
                text.append(execute ? special[index].on : special[index].off)
            } else {
                text.append(execute ? "x" : "-")
            }
        }
        if hasExtendedAttributes {
            text.append("@")
        } else if hasACL {
            text.append("+")
        }
        return text
    }

    /// The permissions as a number: `755`, or `4755` with the special bits.
    public var octalPermissions: String {
        let digits = String(mode & 0o7777, radix: 8)
        return String(repeating: "0", count: max(0, 3 - digits.count)) + digits
    }

    /// The flags as `ls -lO` names them, separated by commas; empty if none.
    public var flagNames: String {
        let names: [(UInt32, String)] = [
            (UInt32(UF_NODUMP), "nodump"), (UInt32(UF_IMMUTABLE), "uchg"), (UInt32(UF_APPEND), "uappnd"),
            (UInt32(UF_OPAQUE), "opaque"), (UInt32(UF_COMPRESSED), "compressed"),
            (UInt32(UF_HIDDEN), "hidden"), (UInt32(SF_ARCHIVED), "arch"), (UInt32(SF_IMMUTABLE), "schg"),
            (UInt32(SF_APPEND), "sappnd"), (UInt32(SF_RESTRICTED), "restricted"),
            (UInt32(SF_NOUNLINK), "sunlnk"), (UInt32(SF_DATALESS), "dataless"),
        ]
        return names.filter { flags & $0.0 != 0 }.map(\.1).joined(separator: ",")
    }
}

/// How the Permissions column writes them.
public enum PermissionsStyle: String, CaseIterable, Sendable {
    case symbolic  // rwxr-xr-x
    case octal     // 755
}

/// How the Owner and Group columns write them.
public enum OwnerStyle: String, CaseIterable, Sendable {
    case name
    case number
}

/// The names of users and groups, asked to the system once each.
public enum AccountNames {
    private static let lock = NSLock()
    private static var users: [UInt32: String] = [:]
    private static var groups: [UInt32: String] = [:]

    /// The name of user `uid`, or the number when the system has none.
    public static func user(_ uid: UInt32) -> String {
        if let known = lock.withLock({ users[uid] }) { return known }
        var entry = passwd()
        var found: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 4096)
        let name = buffer.withUnsafeMutableBufferPointer { storage -> String? in
            guard getpwuid_r(uid, &entry, storage.baseAddress, storage.count, &found) == 0,
                  found != nil, let raw = entry.pw_name else { return nil }
            return String(cString: raw)
        } ?? String(uid)
        lock.withLock { users[uid] = name }
        return name
    }

    /// The name of group `gid`, or the number when the system has none.
    public static func group(_ gid: UInt32) -> String {
        if let known = lock.withLock({ groups[gid] }) { return known }
        var entry = Darwin.group()
        var found: UnsafeMutablePointer<Darwin.group>?
        var buffer = [CChar](repeating: 0, count: 4096)
        let name = buffer.withUnsafeMutableBufferPointer { storage -> String? in
            guard getgrgid_r(gid, &entry, storage.baseAddress, storage.count, &found) == 0,
                  found != nil, let raw = entry.gr_name else { return nil }
            return String(cString: raw)
        } ?? String(gid)
        lock.withLock { groups[gid] = name }
        return name
    }
}
