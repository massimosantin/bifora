import Foundation

/// What Change Attributes does to files: dates, permission bits, owner,
/// group and Finder tags; whatever is left nil, or a bit left unchanged,
/// stays as each file has it.
public struct AttributeChange: Equatable, Sendable {
    public var modified: Date?
    public var created: Date?
    /// The bits to set and the bits to clear (of 0o7777); the others stay.
    public var setBits: Int = 0
    public var clearBits: Int = 0
    public var addTags: [String] = []
    public var removeTags: [String] = []
    /// The user and the group the files are given, by number.
    public var owner: UInt32?
    public var group: UInt32?
    /// Folders pass the change to everything inside them.
    public var recursive = false

    public init(modified: Date? = nil, created: Date? = nil, setBits: Int = 0, clearBits: Int = 0,
                addTags: [String] = [], removeTags: [String] = [], owner: UInt32? = nil, group: UInt32? = nil,
                recursive: Bool = false) {
        self.modified = modified
        self.created = created
        self.setBits = setBits
        self.clearBits = clearBits
        self.addTags = addTags
        self.removeTags = removeTags
        self.owner = owner
        self.group = group
        self.recursive = recursive
    }

    public var isEmpty: Bool {
        modified == nil && created == nil && setBits == 0 && clearBits == 0 && addTags.isEmpty && removeTags.isEmpty
            && !changesOwnership
    }

    public var changesOwnership: Bool { owner != nil || group != nil }

    /// The same change without the owner and the group.
    public var withoutOwnership: AttributeChange {
        var copy = self
        copy.owner = nil
        copy.group = nil
        return copy
    }

    /// The permission bits of a file once changed.
    public func mode(from old: Int) -> Int {
        (old & ~clearBits | setBits) & 0o7777
    }

    /// The tags of a file once changed, in their order, the new ones last.
    public func tags(from old: [String]) -> [String] {
        let kept = old.filter { !removeTags.contains($0) }
        return kept + addTags.filter { !kept.contains($0) }
    }
}

/// What the files have in common, to fill the form: a value they share,
/// or nil when they differ.
public struct SharedAttributes: Equatable, Sendable {
    public var modified: Date?
    public var created: Date?
    /// For each of the 12 bits: true when every file has it, false when
    /// none has it, nil when they differ.
    public var bits: [Int: Bool]
    /// The tags every file has, and those only some have.
    public var commonTags: [String]
    public var someTags: [String]
    /// The user and the group of every file, when they all have the same.
    public var owner: UInt32?
    public var group: UInt32?
}

/// A user or a group of this Mac.
public struct Account: Equatable, Sendable {
    public let id: UInt32
    public let name: String
    /// The full name of a user; empty for a group.
    public let fullName: String

    public init(id: UInt32, name: String, fullName: String = "") {
        self.id = id
        self.name = name
        self.fullName = fullName
    }

    /// The people of this Mac and root, without the accounts macOS keeps
    /// for its services (`_www`, `daemon`…); `keep` stays whatever it is.
    public static func users(keeping keep: Set<UInt32> = []) -> [Account] {
        var found: [Account] = []
        setpwent()
        while let entry = getpwent() {
            let uid = entry.pointee.pw_uid
            let name = String(cString: entry.pointee.pw_name)
            guard keep.contains(uid) || uid == 0 || (uid >= 500 && uid < 65534 && !name.hasPrefix("_")) else { continue }
            guard !found.contains(where: { $0.id == uid }) else { continue }
            found.append(Account(id: uid, name: name, fullName: String(cString: entry.pointee.pw_gecos)))
        }
        endpwent()
        return found.sorted { ($0.id == 0 ? 1 : 0, $0.name) < ($1.id == 0 ? 1 : 0, $1.name) }
    }

    /// The groups, without those macOS keeps for its services (`_` names);
    /// `keep` stays whatever it is.
    public static func groups(keeping keep: Set<UInt32> = []) -> [Account] {
        var found: [Account] = []
        setgrent()
        while let entry = getgrent() {
            let gid = entry.pointee.gr_gid
            let name = String(cString: entry.pointee.gr_name)
            guard keep.contains(gid) || !name.hasPrefix("_") else { continue }
            guard !found.contains(where: { $0.id == gid }) else { continue }
            found.append(Account(id: gid, name: name))
        }
        endgrent()
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func userName(_ uid: UInt32) -> String? {
        getpwuid(uid).map { String(cString: $0.pointee.pw_name) }
    }

    public static func groupName(_ gid: UInt32) -> String? {
        getgrgid(gid).map { String(cString: $0.pointee.gr_name) }
    }
}

public enum FileAttributes {
    public static let permissionBits = [0o400, 0o200, 0o100, 0o040, 0o020, 0o010, 0o004, 0o002, 0o001]

    public static func shared(_ urls: [URL]) -> SharedAttributes {
        let fm = FileManager.default
        var modified: [Date?] = [], created: [Date?] = [], modes: [Int] = [], tags: [[String]] = []
        var owners: [UInt32?] = [], groups: [UInt32?] = []
        for url in urls {
            let attributes = (try? fm.attributesOfItem(atPath: url.path)) ?? [:]
            owners.append((attributes[.ownerAccountID] as? NSNumber)?.uint32Value)
            groups.append((attributes[.groupOwnerAccountID] as? NSNumber)?.uint32Value)
            modified.append(attributes[.modificationDate] as? Date)
            created.append(attributes[.creationDate] as? Date)
            modes.append((attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0)
            tags.append((try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? [])
        }
        func same<T: Equatable>(_ values: [T?]) -> T? {
            guard let first = values.first, values.allSatisfy({ $0 == first }) else { return nil }
            return first
        }
        var bits: [Int: Bool] = [:]
        for bit in permissionBits + [0o4000, 0o2000, 0o1000] {
            let set = modes.filter { $0 & bit != 0 }.count
            bits[bit] = set == modes.count ? true : set == 0 ? false : nil
        }
        let all = tags.reduce(into: [String]()) { result, list in for tag in list where !result.contains(tag) { result.append(tag) } }
        let common = all.filter { tag in tags.allSatisfy { $0.contains(tag) } }
        return SharedAttributes(modified: same(modified), created: same(created), bits: bits,
                                commonTags: common, someTags: all.filter { !common.contains($0) },
                                owner: same(owners) ?? nil, group: same(groups) ?? nil)
    }

    /// The Finder tags of a file (URLResourceValues sets them only from
    /// macOS 26 on).
    public static func setTags(_ tags: [String], of url: URL) throws {
        try (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
    }

    /// Changes every file (and, recursively, what folders hold); returns
    /// how many items were changed. Stops at the first that cannot be.
    @discardableResult
    public static func apply(_ change: AttributeChange, to urls: [URL]) throws -> Int {
        let fm = FileManager.default
        var count = 0
        func one(_ url: URL) throws {
            // The owner first: changing it may take the set-id bits away.
            var ownership: [FileAttributeKey: Any] = [:]
            if let owner = change.owner { ownership[.ownerAccountID] = NSNumber(value: owner) }
            if let group = change.group { ownership[.groupOwnerAccountID] = NSNumber(value: group) }
            if !ownership.isEmpty { try fm.setAttributes(ownership, ofItemAtPath: url.path) }
            var attributes: [FileAttributeKey: Any] = [:]
            if let modified = change.modified { attributes[.modificationDate] = modified }
            if let created = change.created { attributes[.creationDate] = created }
            if change.setBits != 0 || change.clearBits != 0 {
                let old = ((try fm.attributesOfItem(atPath: url.path))[.posixPermissions] as? NSNumber)?.intValue ?? 0
                attributes[.posixPermissions] = NSNumber(value: change.mode(from: old))
            }
            if !attributes.isEmpty { try fm.setAttributes(attributes, ofItemAtPath: url.path) }
            if !change.addTags.isEmpty || !change.removeTags.isEmpty {
                let old = (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
                try setTags(change.tags(from: old), of: url)
            }
            count += 1
        }
        for url in urls {
            var isDirectory: ObjCBool = false
            let exists = fm.fileExists(atPath: url.path, isDirectory: &isDirectory)
            // Inside first, so that a folder losing its x bit is changed last.
            if exists, isDirectory.boolValue, change.recursive,
               let walker = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: []) {
                var inner: [URL] = []
                for case let file as URL in walker { inner.append(file) }
                for file in inner.reversed() { try one(file) }
            }
            try one(url)
        }
        return count
    }
}

extension FileAttributes {
    /// Whether an error of `apply` means that only an administrator may do
    /// it: giving a file to someone else, or to a group one is not in.
    public static func needsAdministrator(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileWriteNoPermissionError { return true }
        let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        return [nsError, underlying].contains { $0?.domain == NSPOSIXErrorDomain && $0?.code == Int(EPERM) }
    }

    /// The arguments of `/usr/sbin/chown` that give `urls` the owner and the
    /// group of `change` (into folders when it is recursive; links are
    /// changed themselves, not followed).
    public static func chownArguments(_ change: AttributeChange, urls: [URL]) -> [String]? {
        guard change.changesOwnership, !urls.isEmpty else { return nil }
        let who = (change.owner.map { String($0) } ?? "") + (change.group.map { ":" + String($0) } ?? "")
        return (change.recursive ? ["-R", "-P"] : ["-h"]) + [who, "--"] + urls.map(\.path)
    }
}
