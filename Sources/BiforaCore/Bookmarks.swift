import Foundation

/// A directory to jump to, with the name it goes by in the menu.
public struct Bookmark: Equatable, Sendable {
    public var title: String
    public var path: String

    public init(title: String, path: String) {
        self.title = title
        self.path = path
    }

    /// A bookmark named after the directory itself.
    public init(url: URL) {
        let standard = url.standardizedFileURL
        self.init(title: standard.path == "/" ? "/" : standard.lastPathComponent, path: standard.path)
    }

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
}

/// The bookmarks: an ordered list of directories shared by both panels.
public struct BookmarkList: Equatable, Sendable {
    public private(set) var items: [Bookmark]

    public init(_ items: [Bookmark] = []) {
        self.items = items
    }

    // MARK: - Storage

    /// Reads the list as kept in the preferences; entries without a path
    /// are dropped.
    public init(encoded: [[String: String]]?) {
        items = (encoded ?? []).compactMap { entry in
            guard let path = entry["path"], !path.isEmpty else { return nil }
            let title = entry["title"].flatMap { $0.isEmpty ? nil : $0 }
            return Bookmark(title: title ?? Bookmark(url: URL(fileURLWithPath: path)).title, path: path)
        }
    }

    public var encoded: [[String: String]] {
        items.map { ["title": $0.title, "path": $0.path] }
    }

    // MARK: - Editing

    /// The position of the bookmark for a directory, if it has one.
    public func index(of url: URL) -> Int? {
        let path = url.standardizedFileURL.path
        return items.firstIndex { URL(fileURLWithPath: $0.path).standardizedFileURL.path == path }
    }

    /// Adds a directory at the end. Returns false when it is already there.
    @discardableResult
    public mutating func add(_ url: URL, title: String? = nil) -> Bool {
        guard index(of: url) == nil else { return false }
        var bookmark = Bookmark(url: url)
        if let title = title?.trimmingCharacters(in: .whitespaces), !title.isEmpty { bookmark.title = title }
        items.append(bookmark)
        return true
    }

    public mutating func remove(at index: Int) {
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
    }

    /// Moves a bookmark one place up (`offset` -1) or down (+1). Returns
    /// its new position, or nil when it cannot move that way.
    @discardableResult
    public mutating func move(at index: Int, by offset: Int) -> Int? {
        let target = index + offset
        guard items.indices.contains(index), items.indices.contains(target) else { return nil }
        items.swapAt(index, target)
        return target
    }

    /// Changes the name; an empty one goes back to the name of the directory.
    public mutating func rename(at index: Int, to title: String) {
        guard items.indices.contains(index) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        items[index].title = trimmed.isEmpty ? Bookmark(url: items[index].url).title : trimmed
    }

    /// Changes the directory, `~` allowed. An empty or relative path is ignored.
    public mutating func setPath(at index: Int, to path: String) {
        guard items.indices.contains(index) else { return }
        let expanded = (path.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return }
        items[index].path = URL(fileURLWithPath: expanded).standardizedFileURL.path
    }
}

/// The folders visited lately, by both panels and every tab: the latest
/// first, each once, up to `limit`. Local folders by path, others (a
/// server) by their address.
public struct FolderHistory: Equatable, Sendable {
    public private(set) var entries: [String]
    public let limit: Int

    public init(entries: [String] = [], limit: Int = 40) {
        self.limit = limit
        self.entries = Array(entries.prefix(limit))
    }

    /// Notes a visit: the folder moves to the top.
    public mutating func add(_ url: URL) {
        let entry = Self.entry(for: url)
        entries.removeAll { $0 == entry }
        entries.insert(entry, at: 0)
        if entries.count > limit { entries.removeLast(entries.count - limit) }
    }

    public mutating func clear() { entries.removeAll() }

    public static func entry(for url: URL) -> String {
        url.isFileURL ? url.standardizedFileURL.path : url.absoluteString
    }

    /// The URL an entry stands for.
    public static func url(of entry: String) -> URL? {
        entry.hasPrefix("/") ? URL(fileURLWithPath: entry, isDirectory: true) : URL(string: entry)
    }
}
