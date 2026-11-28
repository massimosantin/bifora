import Foundation

/// What Change Attributes does to files: dates, permission bits and
/// Finder tags; whatever is left nil, or a bit left unchanged, stays as
/// each file has it.
public struct AttributeChange: Equatable, Sendable {
    public var modified: Date?
    public var created: Date?
    /// The bits to set and the bits to clear (of 0o7777); the others stay.
    public var setBits: Int = 0
    public var clearBits: Int = 0
    public var addTags: [String] = []
    public var removeTags: [String] = []
    /// Folders pass the change to everything inside them.
    public var recursive = false

    public init(modified: Date? = nil, created: Date? = nil, setBits: Int = 0, clearBits: Int = 0,
                addTags: [String] = [], removeTags: [String] = [], recursive: Bool = false) {
        self.modified = modified
        self.created = created
        self.setBits = setBits
        self.clearBits = clearBits
        self.addTags = addTags
        self.removeTags = removeTags
        self.recursive = recursive
    }

    public var isEmpty: Bool {
        modified == nil && created == nil && setBits == 0 && clearBits == 0 && addTags.isEmpty && removeTags.isEmpty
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
}

public enum FileAttributes {
    public static let permissionBits = [0o400, 0o200, 0o100, 0o040, 0o020, 0o010, 0o004, 0o002, 0o001]

    public static func shared(_ urls: [URL]) -> SharedAttributes {
        let fm = FileManager.default
        var modified: [Date?] = [], created: [Date?] = [], modes: [Int] = [], tags: [[String]] = []
        for url in urls {
            let attributes = (try? fm.attributesOfItem(atPath: url.path)) ?? [:]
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
                                commonTags: common, someTags: all.filter { !common.contains($0) })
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
