import Foundation

/// What a search looks for.
public struct SearchCriteria: Equatable, Sendable {
    /// Where the search starts.
    public var directory: URL
    /// One or more `;`-separated names or wildcard patterns. A name without
    /// wildcards is looked for anywhere in the file name. Empty: every file.
    public var name: String
    public var includeSubfolders: Bool
    public var includeHidden: Bool
    /// Look inside packages such as apps, which are folders on disk.
    public var searchPackages: Bool
    /// Text the file must contain. Empty: any content.
    public var text: String
    public var caseSensitive: Bool
    /// Size limits in bytes, both included. With either set, only files
    /// match: a folder has no size of its own.
    public var minimumSize: Int64?
    public var maximumSize: Int64?
    /// Limits on the modification date, both included.
    public var modifiedFrom: Date?
    public var modifiedTo: Date?

    public init(
        directory: URL, name: String = "", includeSubfolders: Bool = true, includeHidden: Bool = false,
        searchPackages: Bool = false, text: String = "", caseSensitive: Bool = false,
        minimumSize: Int64? = nil, maximumSize: Int64? = nil, modifiedFrom: Date? = nil, modifiedTo: Date? = nil
    ) {
        self.minimumSize = minimumSize
        self.maximumSize = maximumSize
        self.modifiedFrom = modifiedFrom
        self.modifiedTo = modifiedTo
        self.directory = directory
        self.name = name
        self.includeSubfolders = includeSubfolders
        self.includeHidden = includeHidden
        self.searchPackages = searchPackages
        self.text = text
        self.caseSensitive = caseSensitive
    }
}

/// One search through a directory tree. `run()` blocks, so call it off the
/// main thread; `cancel()` may come from any thread.
public final class FileSearch: @unchecked Sendable {
    public struct Summary: Equatable, Sendable {
        public var found = 0
        public var cancelled = false
        /// The search stopped at `maximumResults`.
        public var truncated = false

        public init(found: Int = 0, cancelled: Bool = false, truncated: Bool = false) {
            self.found = found
            self.cancelled = cancelled
            self.truncated = truncated
        }
    }

    /// A search matching more than this stops: the list would be of no use.
    public static let maximumResults = 20_000

    /// Called on the searching thread with the matches found since the last call.
    public var onMatches: (([FileItem]) -> Void)?
    /// Called on the searching thread, a few times a second, with the
    /// directory being searched.
    public var onDirectory: ((URL) -> Void)?

    private let criteria: SearchCriteria
    private let lock = NSLock()
    private var cancelled = false

    public init(_ criteria: SearchCriteria) {
        self.criteria = criteria
    }

    public func cancel() {
        lock.withLock { cancelled = true }
    }

    private var isCancelled: Bool { lock.withLock { cancelled } }

    /// What was typed in the name field as a wildcard pattern: a part
    /// without `*` or `?` matches anywhere in the name (`rel` → `*rel*`).
    public static func pattern(fromTyped typed: String) -> String {
        let parts = typed.split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { $0.contains("*") || $0.contains("?") ? $0 : "*\($0)*" }
        return parts.isEmpty ? "*" : parts.joined(separator: ";")
    }

    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey, .isPackageKey,
        .fileSizeKey, .contentModificationDateKey,
    ]

    public func run() -> Summary {
        var summary = Summary()
        var options: FileManager.DirectoryEnumerationOptions = []
        if !criteria.includeHidden { options.insert(.skipsHiddenFiles) }
        // Packages are skipped by hand: the system takes for one any folder
        // named like a bundle.
        if !criteria.includeSubfolders { options.insert(.skipsSubdirectoryDescendants) }
        // A directory that cannot be read is skipped, not the end of the search.
        let real = LinkedFolder.real(criteria.directory)
        guard let enumerator = FileManager.default.enumerator(
            at: real, includingPropertiesForKeys: Self.keys, options: options,
            errorHandler: { _, _ in true }) else { return summary }

        let pattern = Self.pattern(fromTyped: criteria.name)
        let matchesEveryName = pattern == "*"
        let keySet = Set(Self.keys)
        var batch: [FileItem] = []
        var lastDelivery = Date()
        var lastDirectory = Date.distantPast

        func deliver() {
            if !batch.isEmpty { onMatches?(batch) }
            batch.removeAll(keepingCapacity: true)
            lastDelivery = Date()
        }

        for case let found as URL in enumerator {
            if isCancelled {
                summary.cancelled = true
                break
            }
            let values = try? found.resourceValues(forKeys: keySet)
            let url = LinkedFolder.url(found, in: criteria.directory, real: real)
            let isDirectory = values?.isDirectory ?? false
            let isPackage = isDirectory && PackageCheck.isPackage(url, systemSays: values?.isPackage ?? false)
            if isPackage && !criteria.searchPackages { enumerator.skipDescendants() }
            if isDirectory, Date().timeIntervalSince(lastDirectory) > 0.15 {
                lastDirectory = Date()
                onDirectory?(url)
            }
            let name = url.lastPathComponent
            guard matchesEveryName || Wildcard.matches(name, pattern: pattern) else { continue }
            let isSymlink = values?.isSymbolicLink ?? false
            let size = Int64(values?.fileSize ?? 0)
            if criteria.minimumSize != nil || criteria.maximumSize != nil {
                guard !isDirectory, size >= criteria.minimumSize ?? 0,
                      size <= criteria.maximumSize ?? .max else { continue }
            }
            if criteria.modifiedFrom != nil || criteria.modifiedTo != nil {
                guard let modified = values?.contentModificationDate,
                      modified >= criteria.modifiedFrom ?? .distantPast,
                      modified <= criteria.modifiedTo ?? .distantFuture else { continue }
            }
            if !criteria.text.isEmpty {
                // Only the content of real files can match a text.
                guard !isDirectory, !isSymlink,
                      Self.file(url, contains: criteria.text, caseSensitive: criteria.caseSensitive,
                                shouldStop: { self.isCancelled }) else { continue }
            }
            batch.append(FileItem(
                url: url, name: name, isDirectory: isDirectory || isSymlink && LinkedFolder.isFolder(url),
                isPackage: isPackage, isSymlink: isSymlink,
                isHidden: values?.isHidden ?? name.hasPrefix("."),
                size: isDirectory ? 0 : size,
                modified: values?.contentModificationDate))
            summary.found += 1
            if summary.found >= Self.maximumResults {
                summary.truncated = true
                break
            }
            if batch.count >= 200 || Date().timeIntervalSince(lastDelivery) > 0.2 { deliver() }
        }
        deliver()
        if isCancelled { summary.cancelled = true }
        return summary
    }

    /// Whether a file contains a text. The file is read in pieces, so its
    /// size does not matter; text is taken as UTF-8, or UTF-16 when the file
    /// says so with its first bytes.
    static func file(
        _ url: URL, contains text: String, caseSensitive: Bool, shouldStop: () -> Bool = { false }
    ) -> Bool {
        guard !text.isEmpty, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        let chunkSize = 1 << 20

        guard var chunk = try? handle.read(upToCount: chunkSize), !chunk.isEmpty else { return false }
        let utf16: String.Encoding? = chunk.starts(with: [0xFF, 0xFE]) ? .utf16LittleEndian
            : chunk.starts(with: [0xFE, 0xFF]) ? .utf16BigEndian : nil
        // Kept from one piece to the next, so that a match across the cut
        // is not missed: enough bytes for the text in any encoding.
        let overlap = text.utf8.count * 4 + 8
        let needle = Data(text.utf8)
        var carried = Data()

        while true {
            if shouldStop() { return false }
            var piece = carried + chunk
            if let utf16 {
                if piece.count % 2 == 1 { piece.removeLast() }
                if String(data: piece, encoding: utf16)?.range(of: text, options: options) != nil { return true }
            } else if caseSensitive {
                if piece.range(of: needle) != nil { return true }
            } else if String(decoding: piece, as: UTF8.self).range(of: text, options: options) != nil {
                return true
            }
            // An even number of bytes, to stay aligned on UTF-16 units.
            carried = Data(chunk.suffix(overlap & ~1))
            guard let next = try? handle.read(upToCount: chunkSize), !next.isEmpty else { return false }
            chunk = next
        }
    }
}
