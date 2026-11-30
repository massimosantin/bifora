import Foundation

/// One member of an archive.
public struct ArchiveEntry: Equatable, Sendable {
    /// Path inside the archive, without leading `./` or trailing `/`.
    public let path: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let size: Int64
    public let modified: Date?

    public var name: String { (path as NSString).lastPathComponent }
    var parent: String { path.contains("/") ? (path as NSString).deletingLastPathComponent : "" }
}

/// A place inside an archive: the archive file and a directory in it.
public struct ArchiveLocation: Equatable, Sendable {
    public let archive: URL
    /// Empty at the top of the archive.
    public let innerPath: String

    public init(archive: URL, innerPath: String) {
        self.archive = archive
        self.innerPath = innerPath
    }
}

public enum ArchiveError: LocalizedError, Equatable {
    case unreadable(String)
    case notFound(String)
    case failed(String)
    case cancelled
    case readOnly
    case unsupportedFormat(String)
    /// The archive is protected and the password given, if any, is not its.
    case needsPassphrase
    /// Only zip archives can be protected with a password.
    case cannotEncrypt(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let detail):
            return L("Non è possibile leggere l'archivio.") + "\n" + detail
        case .notFound(let path):
            return L("«%@» non esiste nell'archivio.", path)
        case .failed(let detail):
            return detail.isEmpty ? L("L'operazione sull'archivio non è riuscita.") : detail
        case .cancelled:
            return L("Operazione annullata.")
        case .readOnly:
            return L("Questo archivio si può solo leggere. Bifora cambia il contenuto degli archivi .zip, .tar, .tar.gz, .tar.bz2, .tar.xz e .7z, ma non rinomina né crea cartelle al loro interno, e non cambia un archivio contenuto in un altro o preso da un server. Per farlo estrailo, modificalo e comprimilo di nuovo.")
        case .unsupportedFormat(let name):
            return L("«%@»: formato non supportato. Usa .zip, .tar, .tar.gz, .tgz, .tar.bz2, .tar.xz o .7z.", name)
        case .needsPassphrase:
            return L("L'archivio è protetto da password.")
        case .cannotEncrypt(let name):
            return L("«%@»: solo gli archivi .zip si possono proteggere con una password.", name)
        }
    }
}

/// The contents of an archive, arranged as a tree.
public struct ArchiveListing: Sendable {
    public let entries: [ArchiveEntry]
    private let byParent: [String: [ArchiveEntry]]
    private let directories: Set<String>

    /// Directories that the archive mentions only through the files in
    /// them are added, so that every entry has a parent.
    public init(entries listed: [ArchiveEntry]) {
        var byPath: [String: ArchiveEntry] = [:]
        var order: [String] = []
        func insert(_ entry: ArchiveEntry) {
            if byPath[entry.path] == nil { order.append(entry.path) }
            byPath[entry.path] = entry
        }
        for entry in listed {
            insert(entry)
            var parent = entry.parent
            while !parent.isEmpty, byPath[parent] == nil {
                insert(ArchiveEntry(path: parent, isDirectory: true, isSymlink: false, size: 0, modified: nil))
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
        entries = order.compactMap { byPath[$0] }
        byParent = Dictionary(grouping: entries, by: \.parent)
        directories = Set(entries.filter(\.isDirectory).map(\.path))
    }

    public func containsDirectory(_ path: String) -> Bool {
        path.isEmpty || directories.contains(path)
    }

    /// The entries directly inside a directory ("" for the top).
    public func children(of directory: String) -> [ArchiveEntry] {
        byParent[directory] ?? []
    }

    /// Total size of the files below a directory.
    public func treeSize(of directory: String) -> Int64 {
        let prefix = directory.isEmpty ? "" : directory + "/"
        return entries.reduce(0) { $1.path.hasPrefix(prefix) ? $0 + $1.size : $0 }
    }
}

/// Reading archives through the system `tar` (libarchive), which
/// understands zip, tar with any compression, 7z and more.
public enum Archive {
    static let toolPath = "/usr/bin/tar"

    /// Extensions entered like directories with Return.
    static let browsableSuffixes = [
        ".zip", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz", ".tbz2", ".tar.xz", ".txz",
        ".tar.zst", ".7z", ".rar", ".jar", ".cpio",
    ]
    /// Extensions `ArchiveJob.create` can write.
    static let writableSuffixes = [".zip", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz", ".tar.xz", ".txz", ".7z"]

    public static func isArchiveName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return browsableSuffixes.contains { lower.hasSuffix($0) && lower.count > $0.count }
    }

    public static func canCreate(named name: String) -> Bool {
        let lower = name.lowercased()
        return writableSuffixes.contains { lower.hasSuffix($0) && lower.count > $0.count }
    }

    /// Whether an archive of this name can be protected with a password:
    /// zip only (tar would write a 7z without encryption and say nothing).
    public static func canEncrypt(named name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".zip") && lower.count > 4
    }

    /// What tar is given when no password is known: never the password of
    /// an archive, so that a protected one fails at once instead of tar
    /// asking for one on a terminal there is not.
    static let noPassphrase = "\u{1}bifora-no-passphrase\u{1}"

    /// Whether what tar wrote says the password is missing or wrong.
    static func complainsOfPassphrase(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("incorrect passphrase") || lower.contains("passphrase required")
            || lower.contains("enter passphrase") || lower.contains("decryption is unsupported")
    }

    /// The name without the archive extension: `a.tar.gz` → `a`.
    public static func baseName(of name: String) -> String {
        let lower = name.lowercased()
        let suffix = browsableSuffixes.filter { lower.hasSuffix($0) }.max { $0.count < $1.count }
        return suffix.map { String(name.dropLast($0.count)) } ?? (name as NSString).deletingPathExtension
    }

    /// Tells whether `url` points at or into a file, which can then only be
    /// an archive: `/a/b.zip/docs` → (`/a/b.zip`, `docs`). Nil for real
    /// directories and for paths that do not exist at all.
    public static func locate(_ url: URL) -> ArchiveLocation? {
        var probe = url.standardizedFileURL
        var inner: [String] = []
        while probe.path != "/" {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: probe.path, isDirectory: &isDirectory) {
                return isDirectory.boolValue
                    ? nil
                    : ArchiveLocation(
                        archive: URL(fileURLWithPath: probe.path, isDirectory: false),
                        innerPath: inner.reversed().joined(separator: "/"))
            }
            inner.append(probe.lastPathComponent)
            probe = probe.deletingLastPathComponent()
        }
        return nil
    }

    // MARK: - Listing

    private struct CacheKey: Hashable {
        let path: String
        let modified: Date?
        let size: Int
    }

    private static let cacheLock = NSLock()
    private static var cache: [CacheKey: ArchiveListing] = [:]

    /// The contents of an archive. Listings are remembered until the file
    /// changes, so walking around inside an archive reads it only once.
    public static func list(_ archive: URL) throws -> ArchiveListing {
        // Asked to the file system each time: URL keeps its own stale copy.
        let attributes = try? FileManager.default.attributesOfItem(atPath: archive.path)
        let key = CacheKey(
            path: archive.path, modified: attributes?[.modificationDate] as? Date,
            size: (attributes?[.size] as? NSNumber)?.intValue ?? -1)
        if let cached = cacheLock.withLock({ cache[key] }) { return cached }

        let result = try runTool(["-t", "-v", "-f", archive.path])
        guard result.status == 0 else {
            throw ArchiveError.unreadable(firstMessage(in: result.errors))
        }
        let listing = ArchiveListing(entries: parse(String(decoding: result.output, as: UTF8.self)))
        cacheLock.withLock {
            if cache.count >= 8 { cache.removeAll() }
            cache[key] = listing
        }
        return listing
    }

    /// The rows of a panel showing a directory of an archive. The URL of
    /// each item is the archive's URL followed by the path inside it.
    public static func items(at location: ArchiveLocation, showHidden: Bool) throws -> [FileItem] {
        let listing = try list(location.archive)
        guard listing.containsDirectory(location.innerPath) else {
            throw ArchiveError.notFound(location.innerPath)
        }
        return listing.children(of: location.innerPath).compactMap { entry in
            let name = entry.name
            let hidden = name.hasPrefix(".")
            guard showHidden || !hidden else { return nil }
            return FileItem(
                url: location.archive.appendingPathComponent(entry.path),
                name: name,
                isDirectory: entry.isDirectory,
                isSymlink: entry.isSymlink,
                isHidden: hidden,
                size: entry.size,
                modified: entry.modified)
        }
    }

    private static let months = [
        "Jan": 1, "Feb": 2, "Mar": 3, "Apr": 4, "May": 5, "Jun": 6,
        "Jul": 7, "Aug": 8, "Sep": 9, "Oct": 10, "Nov": 11, "Dec": 12,
    ]

    /// Parses the output of `tar -tv` (English month names).
    static func parse(_ output: String, now: Date = Date(), calendar: Calendar = .current) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        output.enumerateLines { line, _ in
            guard let kind = line.first, kind != " " else { return }
            let whole = NSRange(line.startIndex..., in: line)
            guard let match = strictPattern.firstMatch(in: line, range: whole) else { return }
            func group(_ index: Int) -> String? {
                Range(match.range(at: index), in: line).map { String(line[$0]) }
            }
            guard var name = group(7), let month = group(2).flatMap({ months[$0] }),
                  let day = group(3).flatMap({ Int($0) }) else { return }

            var components = DateComponents(month: month, day: day)
            if let year = group(6).flatMap({ Int($0) }) {
                components.year = year
            } else {
                // Recent entries show the time instead of the year.
                components.hour = group(4).flatMap { Int($0) }
                components.minute = group(5).flatMap { Int($0) }
                components.year = calendar.component(.year, from: now)
                if let date = calendar.date(from: components), date > now.addingTimeInterval(86_400) {
                    components.year = calendar.component(.year, from: now) - 1
                }
            }

            if kind == "l", let arrow = name.range(of: " -> ") {
                name = String(name[..<arrow.lowerBound])
            }
            let isDirectory = kind == "d" || name.hasSuffix("/")
            guard let path = normalise(name) else { return }
            entries.append(ArchiveEntry(
                path: path, isDirectory: isDirectory, isSymlink: kind == "l",
                size: isDirectory ? 0 : (group(1).flatMap { Int64($0) } ?? 0),
                modified: calendar.date(from: components)))
        }
        return entries
    }

    // size, month, day, then either "HH:MM" or the year, one space and the
    // name. Anchoring on the date keeps odd owner and group names out of the way.
    private static let strictPattern = try! NSRegularExpression(
        pattern: #" (\d+) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) +(\d{1,2}) +(?:(\d{1,2}):(\d{2})|(\d{4})) (.+)$"#)

    /// A member path as stored → the path used here; nil for members that
    /// would escape the archive (`..`) or name nothing.
    static func normalise(_ raw: String) -> String? {
        let parts = raw.split(separator: "/", omittingEmptySubsequences: true).filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.joined(separator: "/")
    }

    // MARK: - Running tar

    struct ToolResult {
        let status: Int32
        let output: Data
        let errors: String
    }

    static var toolEnvironment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        // English dates and UTF-8 names in listings; no AppleDouble files.
        environment["LC_ALL"] = "en_US.UTF-8"
        environment["COPYFILE_DISABLE"] = "1"
        return environment
    }

    static func runTool(_ arguments: [String]) throws -> ToolResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: toolPath)
        process.arguments = arguments
        process.environment = toolEnvironment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()

        // Both pipes are drained at once, or a chatty one would block tar.
        var errorData = Data()
        let reader = DispatchGroup()
        reader.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errorData = errors.fileHandleForReading.readDataToEndOfFile()
            reader.leave()
        }
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        reader.wait()
        process.waitUntilExit()
        return ToolResult(
            status: process.terminationStatus, output: outputData,
            errors: String(decoding: errorData, as: UTF8.self))
    }

    static func firstMessage(in errors: String) -> String {
        let lines = errors.split(separator: "\n").map { line -> String in
            line.hasPrefix("tar: ") ? String(line.dropFirst(5)) : String(line)
        }
        return lines.first { !$0.hasPrefix("Error exit delayed") } ?? ""
    }
}

/// A long archive operation: extracting members or creating an archive.
/// `run()` blocks, so call it off the main thread; `cancel()` may come from
/// any thread.
public final class ArchiveJob: @unchecked Sendable {
    /// Called on the thread running the job with each member processed.
    public var onItem: ((String) -> Void)?

    private let arguments: [String]
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    private init(arguments: [String]) {
        self.arguments = arguments
    }

    /// Extracts the given members (directories with everything below them),
    /// or the whole archive when `paths` is nil, keeping their paths.
    /// A protected zip needs `passphrase`; without it, or with a wrong
    /// one, the job fails with `ArchiveError.needsPassphrase`.
    public static func extract(_ archive: URL, paths: [String]?, to directory: URL, passphrase: String? = nil) -> ArchiveJob {
        var arguments = ["-x", "-v", "--passphrase", passphrase ?? Archive.noPassphrase, "-f", archive.path, "-C", directory.path]
        if let paths {
            arguments.append("--")
            arguments += paths.map(pattern(for:))
        }
        return ArchiveJob(arguments: arguments)
    }

    /// Creates `archive` with the items `names` of the directory `base`;
    /// with no names, an empty archive.
    /// The format follows the extension (see `Archive.canCreate`).
    /// With `passphrase` (a zip only, see `Archive.canEncrypt`) the files
    /// are encrypted with AES-256.
    public static func create(_ archive: URL, from base: URL, names: [String], passphrase: String? = nil) throws -> ArchiveJob {
        // A leading "-" would read as an option and "@" as "include this
        // archive": "./" makes them plain names.
        let members = names.map { $0.hasPrefix("-") || $0.hasPrefix("@") ? "./" + $0 : $0 }
        var encryption: [String] = []
        if let passphrase {
            // The name of the archive being written may be a temporary one:
            // the format is what counts.
            guard Archive.canEncrypt(named: archive.lastPathComponent) else {
                throw ArchiveError.cannotEncrypt(archive.lastPathComponent)
            }
            encryption = ["--options", "zip:encryption=aes256", "--passphrase", passphrase]
        }
        return ArchiveJob(arguments: [
            "-c", "-a", "-v", "-f", archive.path, "--no-mac-metadata", "--exclude", ".DS_Store",
        ] + encryption + ["-C", base.path] + (members.isEmpty ? ["-T", "/dev/null"] : ["--"] + members))
    }

    /// tar takes member names as glob patterns: the special characters of a
    /// real name are escaped.
    static func pattern(for path: String) -> String {
        var pattern = ""
        for character in path {
            if "*?[]\\".contains(character) { pattern.append("\\") }
            pattern.append(character)
        }
        return pattern
    }

    public func run() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Archive.toolPath)
        process.arguments = arguments
        process.environment = Archive.toolEnvironment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardError = pipe

        try lock.withLock {
            guard !cancelled else { throw ArchiveError.cancelled }
            try process.run()
            self.process = process
        }

        // With -v tar names each member on stderr ("x name", "a name");
        // anything else there is a complaint.
        var complaints: [String] = []
        var pending = Data()
        let handle = pipe.fileHandleForReading
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = String(decoding: pending[pending.startIndex..<newline], as: UTF8.self)
                pending = Data(pending[pending.index(after: newline)...])
                if Archive.complainsOfPassphrase(line) {
                    // "x name: Incorrect passphrase", on the line of the member.
                    complaints.append(line)
                } else if line.hasPrefix("x ") || line.hasPrefix("a ") {
                    onItem?(String(line.dropFirst(2)))
                } else if !line.isEmpty {
                    complaints.append(line)
                }
            }
            // tar asking for a password has no one to answer: stopped at once.
            if String(decoding: pending.prefix(200), as: UTF8.self).lowercased().contains("enter passphrase") {
                complaints.append("Enter passphrase")
                process.terminate()
                break
            }
        }
        process.waitUntilExit()
        lock.withLock { self.process = nil }

        if lock.withLock({ cancelled }) { throw ArchiveError.cancelled }
        let told = complaints.joined(separator: "\n")
        if Archive.complainsOfPassphrase(told) { throw ArchiveError.needsPassphrase }
        guard process.terminationStatus == 0 else {
            throw ArchiveError.failed(Archive.firstMessage(in: told))
        }
    }

    public func cancel() {
        lock.withLock {
            cancelled = true
            process?.terminate()
        }
    }
}
