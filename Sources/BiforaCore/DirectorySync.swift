import Foundation

/// What synchronizing two folders does, worked out from the rows of their
/// comparison and the action chosen for each.
public struct SyncPlan: Equatable, Sendable {
    /// Folders to make first, each before the ones inside it.
    public var directories: [URL] = []
    /// Files and whole folders to copy, in either direction; what is
    /// already at a destination is replaced.
    public var copies: [TransferPair] = []
    /// What to delete, last.
    public var removals: [URL] = []

    /// Files (not folders) going each way and their bytes, and those to
    /// delete on each side: for the summary shown before starting.
    public var filesToRight = 0
    public var bytesToRight: Int64 = 0
    public var filesToLeft = 0
    public var bytesToLeft: Int64 = 0
    public var deletionsLeft = 0
    public var deletionsRight = 0

    public init() {}

    public var isEmpty: Bool { directories.isEmpty && copies.isEmpty && removals.isEmpty }

    /// `entries` in the order `DirectoryComparison` gives them, `actions`
    /// one per entry. A folder that is copied or deleted along with all it
    /// holds becomes a single step; when only part of it is, the folder is
    /// made at the destination (or left where it is) and the chosen items
    /// are handled one by one.
    public init(entries: [ComparisonEntry], actions: [SyncAction], left: URL, right: URL) {
        precondition(entries.count == actions.count)
        let leftRoot = left.standardizedFileURL
        let rightRoot = right.standardizedFileURL

        for (entry, action) in zip(entries, actions) where !entry.isDirectory && entry.allows(action) {
            switch action {
            case .copyToRight:
                filesToRight += 1
                bytesToRight += entry.left?.size ?? 0
            case .copyToLeft:
                filesToLeft += 1
                bytesToLeft += entry.right?.size ?? 0
            case .deleteLeft: deletionsLeft += 1
            case .deleteRight: deletionsRight += 1
            case .none: break
            }
        }

        var index = 0
        while index < entries.count {
            let entry = entries[index]
            let action = entry.allows(actions[index]) ? actions[index] : .none
            let end = Self.subtreeEnd(of: index, in: entries)
            if entry.isDirectory, end > index + 1 {
                let whole = actions[(index + 1)..<end].allSatisfy { $0 == action }
                if action != .none, whole {
                    add(entry, action, leftRoot, rightRoot)
                    index = end
                    continue
                }
                // Part of the folder: it is made where it is copied to, so
                // that it is there even if none of its files are chosen.
                switch action {
                case .copyToRight where entry.right == nil: directories.append(rightRoot.appendingPathComponent(entry.path))
                case .copyToLeft where entry.left == nil: directories.append(leftRoot.appendingPathComponent(entry.path))
                default: break
                }
                index += 1
                continue
            }
            if action != .none { add(entry, action, leftRoot, rightRoot) }
            index += 1
        }
    }

    private mutating func add(_ entry: ComparisonEntry, _ action: SyncAction, _ leftRoot: URL, _ rightRoot: URL) {
        switch action {
        case .copyToRight:
            guard let source = entry.left?.url else { return }
            copies.append(TransferPair(
                source: source, destination: entry.right?.url ?? rightRoot.appendingPathComponent(entry.path)))
        case .copyToLeft:
            guard let source = entry.right?.url else { return }
            copies.append(TransferPair(
                source: source, destination: entry.left?.url ?? leftRoot.appendingPathComponent(entry.path)))
        case .deleteLeft:
            if let url = entry.left?.url { removals.append(url) }
        case .deleteRight:
            if let url = entry.right?.url { removals.append(url) }
        case .none:
            break
        }
    }

    /// The index after the last row inside the folder at `index`.
    public static func subtreeEnd(of index: Int, in entries: [ComparisonEntry]) -> Int {
        let prefix = entries[index].path + "/"
        var end = index + 1
        while end < entries.count, entries[end].path.hasPrefix(prefix) { end += 1 }
        return end
    }
}

/// Carries out a `SyncPlan`: makes the folders, copies (replacing what is
/// there without asking: the choice was made row by row), then deletes.
/// Call `run()` on a background thread; the callbacks come on that thread.
public final class SyncOperation: @unchecked Sendable {
    public var onProgress: ((FileOperation.Progress) -> Void)?
    public var onError: ((_ url: URL, _ error: Error) -> FileOperation.ErrorChoice)?
    public var onTrashFailed: ((_ url: URL, _ error: Error) -> FileOperation.TrashChoice)?

    public let plan: SyncPlan
    private let toTrash: Bool
    private let lock = NSLock()
    private var cancelled = false
    private var running: FileOperation?

    /// With `toTrash` what is deleted goes to the Trash.
    public init(_ plan: SyncPlan, toTrash: Bool = true) {
        self.plan = plan
        self.toTrash = toTrash
    }

    public var isCancelled: Bool { lock.withLock { cancelled } }

    /// Thread-safe: stops the step under way and the ones after it.
    public func cancel() {
        let current = lock.withLock { () -> FileOperation? in
            cancelled = true
            return running
        }
        current?.cancel()
    }

    public func run() -> FileOperation.Summary {
        var summary = FileOperation.Summary()
        let fm = FileManager.default
        for directory in plan.directories {
            if isCancelled {
                summary.cancelled = true
                return summary
            }
            do {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                summary.failures.append(FileOperation.Failure(url: directory, message: error.localizedDescription))
            }
        }

        var steps: [FileOperation] = []
        if !plan.copies.isEmpty { steps.append(.copy(plan.copies)) }
        if !plan.removals.isEmpty { steps.append(.remove(plan.removals, toTrash: toTrash)) }
        for (number, step) in steps.enumerated() {
            let count = Double(steps.count)
            step.onProgress = { [weak self] progress in
                let fraction = progress.fraction.map { (Double(number) + $0) / count }
                self?.onProgress?(FileOperation.Progress(fraction: fraction, currentName: progress.currentName))
            }
            step.onConflict = { _, _ in .overwriteAll }
            step.onError = onError
            step.onTrashFailed = onTrashFailed
            let stopped = lock.withLock { () -> Bool in
                running = step
                return cancelled
            }
            if stopped {
                summary.cancelled = true
                break
            }
            let result = step.run()
            lock.withLock { running = nil }
            summary.failures += result.failures
            if result.cancelled {
                summary.cancelled = true
                break
            }
        }
        return summary
    }
}
