import Foundation

/// What changed lately: files modified since a moment, and folders with
/// such files somewhere inside. Meant to show at a glance what a build, a
/// script or an agent has just touched.
public enum RecentChanges {
    /// The periods offered, in seconds.
    public static let periods: [TimeInterval] = [5 * 60, 15 * 60, 3600, 4 * 3600, 24 * 3600]

    /// The moment from which changes count: the one marked, else the
    /// start of the period before `now`.
    public static func threshold(period: TimeInterval, mark: Date?, now: Date = Date()) -> Date {
        mark ?? now.addingTimeInterval(-period)
    }

    public static func isRecent(_ modified: Date?, since threshold: Date) -> Bool {
        guard let modified else { return false }
        return modified >= threshold
    }

    /// Folders git keeps for itself: they change at every command and say
    /// nothing about the files.
    static let skipped: Set<String> = [".git"]

    /// Whether something in `folder`, down through its subfolders, was
    /// created, changed, renamed or removed since `threshold`. At most
    /// `limit` entries are looked at; past them the answer is no.
    public static func folderHasChanges(
        _ folder: URL, since threshold: Date, limit: Int = 20_000, shouldStop: () -> Bool = { false }
    ) -> Bool {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey, .isPackageKey]
        // The folder itself changes when something in it comes or goes.
        if let own = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           own >= threshold { return true }
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { return false }
        var seen = 0
        for case let url as URL in walker {
            seen += 1
            if seen > limit || seen % 256 == 0 && shouldStop() { return false }
            if skipped.contains(url.lastPathComponent) {
                walker.skipDescendants()
                continue
            }
            if let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               modified >= threshold { return true }
        }
        return false
    }
}
