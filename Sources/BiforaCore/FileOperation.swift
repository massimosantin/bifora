import Foundation

/// A copy, move, trash or delete job. Create it, set the callbacks, then call
/// `run()` on a background thread. Callbacks are invoked on that same thread:
/// `onConflict` and `onError` block the job until they return.
public final class FileOperation: @unchecked Sendable {
    public enum Kind: Sendable { case copy, move, trash, delete }
    public enum ConflictChoice: Sendable { case overwrite, overwriteAll, skip, skipAll, cancel }
    public enum ErrorChoice: Sendable { case skip, skipAll, cancel }
    /// What to do with an item that cannot go to the Trash, as on a network
    /// volume without one: delete it for good, or leave it where it is.
    public enum TrashChoice: Sendable { case delete, deleteAll, skip, cancel }

    public struct Progress: Sendable {
        /// 0...1, or nil while the amount of work is unknown.
        public let fraction: Double?
        public let currentName: String

        public init(fraction: Double?, currentName: String) {
            self.fraction = fraction
            self.currentName = currentName
        }
    }

    public struct Failure: Sendable {
        public let url: URL
        public let message: String
    }

    public struct Summary: Sendable {
        public var failures: [Failure] = []
        public var cancelled = false
    }

    public let kind: Kind
    public var onProgress: ((Progress) -> Void)?
    public var onConflict: ((_ source: URL, _ destination: URL) -> ConflictChoice)?
    public var onError: ((_ url: URL, _ error: Error) -> ErrorChoice)?
    /// Asked when moving an item to the Trash fails. Without it the failure
    /// is handled as any other error, and nothing is deleted.
    public var onTrashFailed: ((_ url: URL, _ error: Error) -> TrashChoice)?

    /// Lets the tests move as across volumes: copy, then remove.
    var forcesCopy = false

    /// Replaceable by the tests, which have no volume without a Trash.
    var moveToTrash: (URL) throws -> Void = { url in
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    private let pairs: [TransferPair]
    private let items: [URL]
    private let fm = FileManager.default

    private let lock = NSLock()
    private var cancelledFlag = false

    // Touched only by the thread executing `run()`.
    private var summary = Summary()
    private var totalBytes: Int64 = 0
    private var doneBytes: Int64 = 0
    private var totalItems: Int64 = 0
    private var doneItems: Int64 = 0
    private var fileBaseBytes: Int64 = 0
    private var itemFraction: Double?
    private var currentName = ""
    private var lastReport = Date.distantPast
    private var stickyConflict: Resolved?
    private var skipAllErrors = false
    private var deleteAllUntrashable = false
    /// The error reported by copyfile while writing data, which it would
    /// otherwise retry for ever (a full disk, a share gone away).
    private var copyErrno: Int32 = 0

    private enum Resolved { case overwrite, skip }
    private enum NodeKind { case directory, symlink, file, fifo, special }
    private struct Node {
        let kind: NodeKind
        let device: dev_t
        let inode: ino_t
        let size: Int64
        let mode: mode_t
    }

    /// What each file or folder weighs in the progress besides its bytes,
    /// so that thousands of small files do not leave the bar standing still.
    private static let itemWeight: Int64 = 32 * 1024

    private init(kind: Kind, pairs: [TransferPair], items: [URL]) {
        self.kind = kind
        self.pairs = pairs
        self.items = items
    }

    public static func copy(_ pairs: [TransferPair]) -> FileOperation {
        FileOperation(kind: .copy, pairs: pairs, items: [])
    }

    public static func move(_ pairs: [TransferPair]) -> FileOperation {
        FileOperation(kind: .move, pairs: pairs, items: [])
    }

    public static func remove(_ urls: [URL], toTrash: Bool) -> FileOperation {
        FileOperation(kind: toTrash ? .trash : .delete, pairs: [], items: urls)
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelledFlag
    }

    /// Thread-safe: may be called while `run()` is executing.
    public func cancel() {
        lock.lock()
        cancelledFlag = true
        lock.unlock()
    }

    public func run() -> Summary {
        do {
            switch kind {
            case .copy, .move: try runTransfer()
            case .trash, .delete: try runRemove()
            }
        } catch {
            summary.cancelled = true
        }
        return summary
    }

    // MARK: - Remove

    private func runRemove() throws {
        for (index, url) in items.enumerated() {
            try checkCancelled()
            currentName = url.lastPathComponent
            itemFraction = Double(index) / Double(items.count)
            report(force: true)
            try guarded(url) {
                if kind == .delete {
                    try fm.removeItem(at: url)
                    return
                }
                do {
                    try moveToTrash(url)
                } catch {
                    if isCancelled { throw CancellationError() }
                    // Still there and the user agrees: deleted for good.
                    guard onTrashFailed != nil, node(url) != nil else { throw error }
                    if try deletesWithoutTrash(url, error) { try fm.removeItem(at: url) }
                }
            }
        }
    }

    private func deletesWithoutTrash(_ url: URL, _ error: Error) throws -> Bool {
        if deleteAllUntrashable { return true }
        switch onTrashFailed?(url, error) ?? .skip {
        case .delete:
            return true
        case .deleteAll:
            deleteAllUntrashable = true
            return true
        case .skip:
            return false
        case .cancel:
            cancel()
            throw CancellationError()
        }
    }

    // MARK: - Copy / move

    private func runTransfer() throws {
        report(force: true)
        for pair in pairs {
            let stats = Self.treeStats(pair.source) { [self] in isCancelled }
            totalBytes += stats.bytes
            totalItems += stats.items
        }
        for pair in pairs {
            try checkCancelled()
            try guarded(pair.source) {
                try fm.createDirectory(
                    at: pair.destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try transfer(pair.source, to: pair.destination)
            }
        }
        report(force: true)  // the last one may have been dropped by the throttle
    }

    private func transfer(_ src: URL, to dst: URL) throws {
        try checkCancelled()
        guard let source = node(src) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: src.path])
        }
        currentName = src.lastPathComponent
        report()

        if let existing = node(dst) {
            if existing.device == source.device && existing.inode == source.inode {
                // Same object on disk. The only legitimate case is changing the
                // letter case of a name on a case-insensitive volume.
                if kind == .move && src.path != dst.path {
                    guard rename(src.path, dst.path) == 0 else { throw posixError(src) }
                    account(Self.treeStats(dst))
                    return
                }
                throw FileOperationError.sameFile(src.lastPathComponent)
            }
            if source.kind == .directory && existing.kind == .directory {
                try transferChildren(of: src, into: dst)
                if kind == .move { rmdir(src.path) }  // stays if something was skipped
                account(items: 1)
                return
            }
            switch try resolveConflict(src, dst) {
            case .skip:
                account(Self.treeStats(src))
                return
            case .overwrite: try fm.removeItem(at: dst)
            }
        }

        if kind == .move, !forcesCopy, sameVolume(source, as: dst.deletingLastPathComponent()) {
            let stats = source.kind == .directory ? Self.treeStats(src) : (source.kind == .file ? source.size : 0, 1)
            try fm.moveItem(at: src, to: dst)
            account(stats)
            return
        }

        switch source.kind {
        case .directory:
            // Taken now: moving the contents out changes the folder's dates.
            var before = stat()
            let dated = lstat(src.path, &before) == 0
            try fm.createDirectory(at: dst, withIntermediateDirectories: false)
            try transferChildren(of: src, into: dst)
            // Dates and attributes last, so the copies above do not alter them.
            copyfile(src.path, dst.path, nil, Self.metadataFlags)
            if dated { Self.setTimes(of: dst, from: before) }
            if kind == .move { rmdir(src.path) }
        case .symlink:
            let target = try fm.destinationOfSymbolicLink(atPath: src.path)
            try fm.createSymbolicLink(atPath: dst.path, withDestinationPath: target)
            if kind == .move { try fm.removeItem(at: src) }
        case .file:
            try copyFile(src, to: dst, size: source.size)
            if kind == .move { try fm.removeItem(at: src) }
        case .fifo:
            // Reading a named pipe would wait for a writer: it is made anew.
            // copyfile would open it too, to set the metadata: done by hand.
            guard mkfifo(dst.path, 0o600) == 0 else { throw posixError(dst) }
            chmod(dst.path, source.mode & 0o7777)
            var st = stat()
            if lstat(src.path, &st) == 0 { Self.setTimes(of: dst, from: st) }
            if kind == .move { try fm.removeItem(at: src) }
        case .special:
            throw FileOperationError.specialFile(src.lastPathComponent)
        }
        account(items: 1)
    }

    private static func setTimes(of url: URL, from info: stat) {
        let times = [info.st_atimespec, info.st_mtimespec]
        utimensat(AT_FDCWD, url.path, times, AT_SYMLINK_NOFOLLOW)
    }

    private func account(_ stats: (bytes: Int64, items: Int64)) {
        doneBytes += stats.bytes
        account(items: stats.items)
    }

    private func account(items: Int64) {
        doneItems += items
        report()
    }

    private func transferChildren(of src: URL, into dst: URL) throws {
        let children = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil, options: [])
        for child in children {
            try checkCancelled()
            try guarded(child) {
                try transfer(child, to: dst.appendingPathComponent(child.lastPathComponent))
            }
        }
    }

    private static let metadataFlags = copyfile_flags_t(COPYFILE_ACL | COPYFILE_STAT | COPYFILE_XATTR)
    private static let fileFlags = copyfile_flags_t(
        COPYFILE_ACL | COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_DATA | COPYFILE_CLONE)

    /// Copies one regular file, cloning it when the volume supports it and
    /// reporting byte-level progress otherwise.
    private func copyFile(_ src: URL, to dst: URL, size: Int64) throws {
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }

        let callback: copyfile_callback_t = { what, stage, state, _, _, context in
            guard let context else { return COPYFILE_CONTINUE }
            let operation = Unmanaged<FileOperation>.fromOpaque(context).takeUnretainedValue()
            if operation.isCancelled { return COPYFILE_QUIT }
            if stage == COPYFILE_ERR {
                // Going on would mean trying the same write again, for ever.
                guard what == COPYFILE_COPY_DATA else { return COPYFILE_SKIP }  // an extended attribute
                operation.copyErrno = errno
                return COPYFILE_QUIT
            }
            if what == COPYFILE_COPY_DATA && stage == COPYFILE_PROGRESS {
                var copied: off_t = 0
                copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
                operation.doneBytes = operation.fileBaseBytes + Int64(copied)
                operation.report()
            }
            return COPYFILE_CONTINUE
        }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB),
                           unsafeBitCast(callback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX),
                           Unmanaged.passUnretained(self).toOpaque())

        fileBaseBytes = doneBytes
        copyErrno = 0
        if copyfile(src.path, dst.path, state, Self.fileFlags) != 0 {
            let error = posixError(src, code: copyErrno != 0 ? copyErrno : errno)
            // The file did not exist before: what is there is a truncated copy.
            try? fm.removeItem(at: dst)
            doneBytes = fileBaseBytes
            if isCancelled { throw CancellationError() }
            throw error
        }
        doneBytes = fileBaseBytes + size
        report()
    }

    // MARK: - Helpers

    private func node(_ url: URL) -> Node? {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return nil }
        let kind: NodeKind
        switch st.st_mode & S_IFMT {
        case S_IFDIR: kind = .directory
        case S_IFLNK: kind = .symlink
        case S_IFREG: kind = .file
        case S_IFIFO: kind = .fifo
        default: kind = .special  // sockets and devices
        }
        return Node(kind: kind, device: st.st_dev, inode: st.st_ino, size: Int64(st.st_size), mode: st.st_mode)
    }

    private func sameVolume(_ source: Node, as directory: URL) -> Bool {
        var st = stat()
        return stat(directory.path, &st) == 0 && st.st_dev == source.device
    }

    private func posixError(_ url: URL, code: Int32 = errno) -> Error {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: url.path])
    }

    private func checkCancelled() throws {
        if isCancelled { throw CancellationError() }
    }

    private func resolveConflict(_ src: URL, _ dst: URL) throws -> Resolved {
        if let stickyConflict { return stickyConflict }
        switch onConflict?(src, dst) ?? .skip {
        case .overwrite:
            return .overwrite
        case .overwriteAll:
            stickyConflict = .overwrite
            return .overwrite
        case .skip:
            return .skip
        case .skipAll:
            stickyConflict = .skip
            return .skip
        case .cancel:
            cancel()
            throw CancellationError()
        }
    }

    /// Runs `body`; a failure is recorded and, unless the user cancels, the
    /// job continues with the next item.
    private func guarded(_ url: URL, _ body: () throws -> Void) throws {
        do {
            try body()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if isCancelled { throw CancellationError() }
            summary.failures.append(Failure(url: url, message: error.localizedDescription))
            if skipAllErrors { return }
            switch onError?(url, error) ?? .skip {
            case .skip:
                return
            case .skipAll:
                skipAllErrors = true
            case .cancel:
                cancel()
                throw CancellationError()
            }
        }
    }

    private func report(force: Bool = false) {
        guard let onProgress else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastReport) >= 0.05 else { return }
        lastReport = now
        let fraction: Double?
        let total = totalBytes + totalItems * Self.itemWeight
        if let itemFraction {
            fraction = itemFraction
        } else if total > 0 {
            fraction = min(1, Double(doneBytes + doneItems * Self.itemWeight) / Double(total))
        } else {
            fraction = nil
        }
        onProgress(Progress(fraction: fraction, currentName: currentName))
    }

    /// Total size in bytes of the regular files under `url` (symlinks are not followed).
    public static func treeSize(_ url: URL, shouldStop: () -> Bool = { false }) -> Int64 {
        treeStats(url, shouldStop: shouldStop).bytes
    }

    /// The bytes of the regular files under `url`, and how many items there
    /// are in all, `url` included.
    static func treeStats(_ url: URL, shouldStop: () -> Bool = { false }) -> (bytes: Int64, items: Int64) {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return (0, 0) }
        let type = st.st_mode & S_IFMT
        if type != S_IFDIR { return (type == S_IFREG ? Int64(st.st_size) : 0, 1) }

        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: []) else { return (0, 1) }
        var bytes: Int64 = 0
        var items: Int64 = 1
        for case let file as URL in enumerator {
            if shouldStop() { break }
            items += 1
            if let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true {
                bytes += Int64(values.fileSize ?? 0)
            }
        }
        return (bytes, items)
    }
}
