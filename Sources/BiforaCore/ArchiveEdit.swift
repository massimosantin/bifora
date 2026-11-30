import Foundation

/// A long archive operation that runs off the main thread and can be
/// cancelled: `ArchiveJob` and `ArchiveEdit`.
public protocol ArchiveTask: AnyObject {
    /// Called on the thread running the task with each member processed.
    var onItem: ((String) -> Void)? { get set }
    func run() throws
    func cancel()
}

extension ArchiveJob: ArchiveTask {}

/// Changes the contents of an archive: members removed, files added.
///
/// tar cannot change an archive in place, so the whole archive is taken
/// out into a scratch folder next to it, changed there and packed again in
/// the same format (and with the same password, for a protected zip). The
/// archive is replaced only when the new one is complete: a failure or a
/// cancel leaves it as it was.
public final class ArchiveEdit: ArchiveTask, @unchecked Sendable {
    /// A file or folder on disk that goes into the archive as `member`.
    public struct Addition: Equatable, Sendable {
        public let source: URL
        /// Path inside the archive, without leading or trailing `/`.
        public let member: String

        public init(source: URL, member: String) {
            self.source = source
            self.member = member
        }
    }

    public var onItem: ((String) -> Void)?

    private let archive: URL
    private let removing: [String]
    private let adding: [Addition]
    private let passphrase: String?
    private let lock = NSLock()
    private var current: ArchiveJob?
    private var cancelled = false

    /// `passphrase` opens a protected zip, and protects the new one.
    public init(_ archive: URL, removing: [String] = [], adding: [Addition] = [], passphrase: String? = nil) {
        self.archive = archive
        self.removing = removing
        self.adding = adding
        self.passphrase = passphrase
    }

    /// Whether the archive is of a format Bifora can write again.
    public static func canEdit(_ archive: URL) -> Bool {
        Archive.canCreate(named: archive.lastPathComponent)
    }

    public func run() throws {
        guard Self.canEdit(archive) else { throw ArchiveError.readOnly }
        let fm = FileManager.default
        let folder = archive.deletingLastPathComponent()
        // On the same volume as the archive, so that nothing is copied twice.
        let work = (try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: archive, create: true))
            ?? fm.temporaryDirectory.appendingPathComponent("Bifora-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        let content = work.appendingPathComponent("content")
        try fm.createDirectory(at: content, withIntermediateDirectories: true)

        try perform(ArchiveJob.extract(archive, paths: nil, to: content, passphrase: passphrase))

        for member in removing {
            let url = content.appendingPathComponent(member)
            guard fm.fileExists(atPath: url.path) || isLink(url) else { throw ArchiveError.notFound(member) }
            try fm.removeItem(at: url)
            try checkCancelled()
        }
        for addition in adding {
            let target = content.appendingPathComponent(addition.member)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) || isLink(target) { try fm.removeItem(at: target) }
            try fm.copyItem(at: addition.source, to: target)
            onItem?(addition.member)
            try checkCancelled()
        }

        let names = try fm.contentsOfDirectory(atPath: content.path).sorted()
        // Written under a temporary name with the same extension, which
        // decides the format, and put in place only when complete.
        let partial = folder.appendingPathComponent(".\(UUID().uuidString.prefix(8))-\(archive.lastPathComponent)")
        do {
            let encrypt = passphrase != nil && Archive.canEncrypt(named: archive.lastPathComponent)
            try perform(ArchiveJob.create(partial, from: content, names: names, passphrase: encrypt ? passphrase : nil))
            try checkCancelled()
            _ = try fm.replaceItemAt(archive, withItemAt: partial)
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }
    }

    public func cancel() {
        lock.withLock {
            cancelled = true
            current?.cancel()
        }
    }

    private func perform(_ job: ArchiveJob) throws {
        job.onItem = onItem
        try lock.withLock {
            guard !cancelled else { throw ArchiveError.cancelled }
            current = job
        }
        defer { lock.withLock { current = nil } }
        try job.run()
    }

    private func checkCancelled() throws {
        if lock.withLock({ cancelled }) { throw ArchiveError.cancelled }
    }

    private func isLink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }
}
