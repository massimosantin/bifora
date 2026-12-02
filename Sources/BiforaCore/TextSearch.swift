import Foundation

/// What to look for in the lines of the files of a folder.
public struct TextSearchQuery: Equatable, Sendable {
    public var text: String
    public var isRegularExpression = false
    public var matchesCase = false
    /// Only where the text is a word of its own.
    public var wholeWord = false
    /// `;`-separated wildcard patterns of the files to read (`*.swift;
    /// *.cs`); empty for every file.
    public var files = ""
    /// Lines shown before and after each match.
    public var contextLines = 0
    /// Files git ignores are left out; outside a repository, hidden files
    /// and the usual folders of dependencies and builds.
    public var skipsIgnored = true

    public init(text: String) {
        self.text = text
    }
}

/// A line where the text was found.
public struct TextMatch: Equatable, Sendable {
    public let file: URL
    /// The file from the folder searched.
    public let path: String
    /// From 1.
    public let line: Int
    /// The line, cut when very long.
    public let text: String
    /// Where the text is in the line, in UTF-16 units.
    public let range: NSRange
    public let before: [String]
    public let after: [String]
}

/// Looks for a text, or a regular expression, line by line in the files of
/// a folder and its subfolders, as `grep -rn` does. Binary files and files
/// larger than `fileLimit` are not read.
public final class TextSearch: @unchecked Sendable {
    public struct Summary: Equatable, Sendable {
        public var files = 0
        public var matches = 0
        public var filesWithMatches = 0
        public var cancelled = false
        /// Stopped at `matchLimit` matches.
        public var truncated = false
        /// Why the regular expression is not one.
        public var error: String?
    }

    public static let fileLimit = 8 << 20
    public static let matchLimit = 20_000
    /// Longer lines are cut in the results.
    static let longestLine = 400

    public let root: URL
    public let gitRoot: URL?
    public let query: TextSearchQuery
    /// The matches of each file, as soon as the file has been read.
    public var onMatches: (([TextMatch]) -> Void)?

    private let lock = NSLock()
    private var cancelled = false

    public init(root: URL, gitRoot: URL?, query: TextSearchQuery) {
        self.root = root
        self.gitRoot = gitRoot
        self.query = query
    }

    public func cancel() { lock.withLock { cancelled = true } }
    private var isCancelled: Bool { lock.withLock { cancelled } }

    /// The expression that finds the text in a line.
    static func expression(for query: TextSearchQuery) throws -> NSRegularExpression {
        var pattern = query.isRegularExpression ? query.text : NSRegularExpression.escapedPattern(for: query.text)
        if query.wholeWord { pattern = "\\b(?:" + pattern + ")\\b" }
        return try NSRegularExpression(pattern: pattern, options: query.matchesCase ? [] : [.caseInsensitive])
    }

    /// Runs the search on the calling thread; long for a large tree.
    public func run() -> Summary {
        var summary = Summary()
        guard !query.text.isEmpty else { return summary }
        let expression: NSRegularExpression
        do {
            expression = try Self.expression(for: query)
        } catch {
            summary.error = error.localizedDescription
            return summary
        }
        for file in files() {
            if isCancelled {
                summary.cancelled = true
                break
            }
            guard let lines = Self.lines(of: file) else { continue }
            summary.files += 1
            var found: [TextMatch] = []
            let path = ContextExport.relativePath(of: file, from: root)
            for (index, line) in lines.enumerated() {
                let ns = line as NSString
                guard let match = expression.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
                let context = query.contextLines
                found.append(TextMatch(
                    file: file, path: path, line: index + 1, text: Self.cut(line), range: match.range,
                    before: lines[max(0, index - context)..<index].map(Self.cut),
                    after: lines[(index + 1)..<min(lines.count, index + 1 + context)].map(Self.cut)))
                if summary.matches + found.count >= Self.matchLimit { break }
            }
            guard !found.isEmpty else { continue }
            summary.matches += found.count
            summary.filesWithMatches += 1
            onMatches?(found)
            if summary.matches >= Self.matchLimit {
                summary.truncated = true
                break
            }
        }
        if isCancelled { summary.cancelled = true }
        return summary
    }

    private static func cut(_ line: String) -> String {
        line.count > longestLine ? String(line.prefix(longestLine)) + " …" : line
    }

    /// The lines of a text file; nil for one that is binary, too large or
    /// unreadable.
    static func lines(of file: URL) -> [String]? {
        if let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > fileLimit { return nil }
        guard let data = try? Data(contentsOf: file) else { return nil }
        let sample = data.prefix(TextSniffer.sampleSize)
        guard !TextSniffer.isBinary(sample) else { return nil }
        let encoding = TextSniffer.encoding(of: sample, isWholeFile: data.count <= sample.count)
        return TextLines.split(TextSniffer.decode(data, as: encoding))
    }

    /// The files to read, in the order of their paths.
    func files() -> [URL] {
        var files: [URL]
        if query.skipsIgnored, let gitRoot, let listed = try? Git.listFiles(in: root, root: gitRoot) {
            files = listed
        } else {
            files = walk()
        }
        if !query.files.trimmingCharacters(in: .whitespaces).isEmpty {
            files = files.filter { Wildcard.matches($0.lastPathComponent, pattern: query.files) }
        }
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private func walk() -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if query.skipsIgnored { options.insert(.skipsHiddenFiles) }
        let real = LinkedFolder.real(root)
        guard let walker = FileManager.default.enumerator(at: real, includingPropertiesForKeys: keys, options: options) else { return [] }
        var files: [URL] = []
        for case let url as URL in walker {
            if isCancelled { break }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                let name = url.lastPathComponent
                if name == ".git" || query.skipsIgnored && ContextExport.skippedFolders.contains(name) {
                    walker.skipDescendants()
                }
            } else if values?.isRegularFile == true {
                files.append(LinkedFolder.url(url, in: root, real: real))
            }
        }
        return files
    }
}
