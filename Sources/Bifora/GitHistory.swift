import AppKit
import BiforaCore

/// Which history a panel shows: of a whole repository, or of some of its
/// files and folders; of what is checked out, or of another branch or tag.
struct GitHistoryRequest: Equatable {
    let root: URL
    /// Paths from the root; empty for the whole repository.
    let paths: [String]
    /// Go on through the renames of the file (a single file only).
    let follow: Bool
    /// The branch or tag; nil for what is checked out.
    var ref: String?

    /// What the history is of, for the header of the panel.
    var subject: String { (ref.map { [$0] } ?? paths).joined(separator: ", ") }
}

/// The files of past commits, kept as tar archives so that a panel can
/// walk through a commit as through any other archive.
///
/// They live in the caches folder of the app, so a tab left inside a
/// commit opens again at the next launch, and are thrown away after a week.
enum GitSnapshots {
    static let directory: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "Bifora", isDirectory: true)
            .appendingPathComponent("commits", isDirectory: true)
    }()

    private static let lifetime: TimeInterval = 7 * 24 * 3600

    /// Removes, once per launch, the archives nobody has made for a week.
    private static let pruned: Void = {
        let fm = FileManager.default
        let old = Date().addingTimeInterval(-lifetime)
        let files = (try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < old { try? fm.removeItem(at: file) }
        }
    }()

    /// Where the archive of a commit is, or will be: named after the
    /// repository and the commit, which is what the panel shows as path.
    static func archive(for commit: GitCommit, of root: URL) -> URL {
        // A slash or a colon in the name of the folder would not make a file name.
        let repository = root.lastPathComponent
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return directory.appendingPathComponent("\(repository) @ \(commit.hash.prefix(10)).tar")
    }

    /// The address of a commit listed in a history: a path that is never
    /// created, so that no file command can do anything with the row.
    static func placeholder(for commit: GitCommit) -> URL {
        directory.appendingPathComponent(commit.hash + ".commit")
    }

    /// Makes the archive of a commit, unless it is already there: a
    /// commit never changes.
    @discardableResult
    static func make(_ commit: GitCommit, of root: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = pruned
        let archive = archive(for: commit, of: root)
        if !fm.fileExists(atPath: archive.path) {
            try Git.export(commit.hash, to: archive, in: root)
        }
        return archive
    }
}
