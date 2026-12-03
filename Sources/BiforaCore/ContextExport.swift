import Foundation

/// How Copy as Context writes the files.
public enum ContextFormat: String, CaseIterable, Sendable {
    /// A heading with the path, then the content in a code block.
    case markdown
    /// Each file in `<document>` tags with its `<source>`, the way
    /// Anthropic suggests giving documents to Claude.
    case xml
}

/// A file left out of the text, and why.
public struct SkippedFile: Equatable, Sendable {
    public enum Reason: Sendable {
        case binary, tooLarge, overLimit, unreadable
    }

    public let path: String
    public let reason: Reason
}

/// What Copy as Context made.
public struct ContextText: Sendable {
    public let text: String
    /// The paths written, in order.
    public let files: [String]
    public let skipped: [SkippedFile]

    /// A rough count of the tokens the text costs a language model: about
    /// four characters each.
    public var estimatedTokens: Int { (text.unicodeScalars.count + 3) / 4 }
}

/// Files as one text to paste into a chat with a language model: each with
/// its path from the project, binary files left out. Folders bring the
/// files inside them: in a git repository the ones git does not ignore;
/// elsewhere all but the hidden ones and the usual folders of dependencies
/// and builds.
public enum ContextExport {
    /// A single file larger than this is left out.
    public static let fileLimit = 256 * 1024
    /// The text stops growing past this.
    public static let totalLimit = 1024 * 1024

    /// Folders left out when walking outside a repository.
    public static let skippedFolders: Set<String> = [
        ".git", "node_modules", ".build", "DerivedData", "Pods", ".venv", "venv", "__pycache__",
        "target", "dist", "build", ".gradle", ".idea", ".swiftpm",
    ]

    /// The files of `items`, folders opened, each once, in path order.
    /// Paths are from `base`. Files chosen one by one are kept even when git
    /// ignores them or they are hidden: they were asked for.
    public static func collect(_ items: [URL], base: URL, gitRoot: URL?) -> [(url: URL, path: String)] {
        var seen = Set<String>()
        var files: [(url: URL, path: String)] = []
        func add(_ url: URL) {
            let url = url.standardizedFileURL
            guard seen.insert(url.path).inserted else { return }
            files.append((url, relativePath(of: url, from: base)))
        }
        for item in items {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: item.path, isDirectory: &isDirectory) else { continue }
            guard isDirectory.boolValue else {
                add(item)
                continue
            }
            if let gitRoot, let listed = try? Git.listFiles(in: item, root: gitRoot) {
                listed.forEach(add)
            } else {
                walk(item).forEach(add)
            }
        }
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func walk(_ folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(
            at: LinkedFolder.real(folder), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var files: [URL] = []
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if skippedFolders.contains(url.lastPathComponent) { walker.skipDescendants() }
            } else if values?.isRegularFile == true {
                files.append(url)
            }
        }
        return files
    }

    /// `url` from `base`; its whole path when it is not inside.
    public static func relativePath(of url: URL, from base: URL) -> String {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let root = base.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : url.path
    }

    /// The text of the files, as many as fit in the limits.
    public static func make(
        _ files: [(url: URL, path: String)], format: ContextFormat,
        fileLimit: Int = fileLimit, totalLimit: Int = totalLimit
    ) -> ContextText {
        var parts: [String] = []
        var written: [String] = []
        var skipped: [SkippedFile] = []
        var total = 0
        for file in files {
            // A large file is not read just to be left out.
            if let size = (try? file.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > fileLimit {
                skipped.append(SkippedFile(path: file.path, reason: .tooLarge))
                continue
            }
            guard let data = try? Data(contentsOf: file.url) else {
                skipped.append(SkippedFile(path: file.path, reason: .unreadable))
                continue
            }
            if data.count > fileLimit {
                skipped.append(SkippedFile(path: file.path, reason: .tooLarge))
                continue
            }
            if TextSniffer.isBinary(data.prefix(TextSniffer.sampleSize)) {
                skipped.append(SkippedFile(path: file.path, reason: .binary))
                continue
            }
            let content = TextSniffer.decode(data, as: TextSniffer.encoding(of: data))
            let part = format == .xml ? xmlPart(file.path, content) : markdownPart(file.path, content)
            if total + part.utf8.count > totalLimit {
                skipped.append(SkippedFile(path: file.path, reason: .overLimit))
                continue
            }
            total += part.utf8.count
            parts.append(part)
            written.append(file.path)
        }
        let body = parts.joined(separator: "\n")
        let text = format == .xml && !parts.isEmpty ? "<documents>\n" + body + "</documents>\n" : body
        return ContextText(text: text, files: written, skipped: skipped)
    }

    private static func markdownPart(_ path: String, _ content: String) -> String {
        let fence = self.fence(for: content)
        let ending = content.hasSuffix("\n") || content.isEmpty ? "" : "\n"
        return "## \(path)\n\n\(fence)\(language(of: path))\n\(content)\(ending)\(fence)\n"
    }

    private static func xmlPart(_ path: String, _ content: String) -> String {
        let ending = content.hasSuffix("\n") || content.isEmpty ? "" : "\n"
        return "<document>\n<source>\(path)</source>\n<document_content>\n\(content)\(ending)</document_content>\n</document>\n"
    }

    /// Three backticks, or one more than the longest run of them in the
    /// content, so that the content cannot close the block.
    static func fence(for content: String) -> String {
        var longest = 0, run = 0
        for character in content {
            run = character == "`" ? run + 1 : 0
            longest = max(longest, run)
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }

    /// The name of the language after the opening fence, for the colours
    /// of whoever shows the Markdown.
    static func language(of path: String) -> String {
        let name = (path as NSString).lastPathComponent.lowercased()
        if name == "makefile" { return "makefile" }
        if name == "dockerfile" { return "dockerfile" }
        let ext = (name as NSString).pathExtension
        let names: [String: String] = [
            "h": "c", "m": "objectivec", "mm": "objectivec", "hpp": "cpp", "cc": "cpp", "cxx": "cpp",
            "cs": "csharp", "kt": "kotlin", "kts": "kotlin", "js": "javascript", "mjs": "javascript",
            "cjs": "javascript", "jsx": "jsx", "ts": "typescript", "tsx": "tsx", "py": "python", "rb": "ruby",
            "rs": "rust", "sh": "bash", "zsh": "bash", "bash": "bash", "yml": "yaml", "md": "markdown",
            "htm": "html", "plist": "xml", "xib": "xml", "storyboard": "xml", "csproj": "xml", "axaml": "xml",
            "xaml": "xml", "txt": "",
        ]
        if let known = names[ext] { return known }
        return ext.allSatisfy { $0.isLetter || $0.isNumber } ? ext : ""
    }
}

extension Git {
    /// The files git sees in `folder` (inside the working tree of `root`):
    /// committed or new, not those it ignores. Paths are full. Throws for a
    /// folder that a link leads to out of the working tree.
    public static func listFiles(in folder: URL, root: URL) throws -> [URL] {
        // Through a link, the folder may be elsewhere than its path says.
        let real = folder.standardizedFileURL.resolvingSymlinksInPath()
        let top = root.standardizedFileURL.resolvingSymlinksInPath()
        let isTop = real.path == top.path
        guard isTop || real.path.hasPrefix(top.path == "/" ? "/" : top.path + "/") else {
            throw GitError.failed("\(folder.path) is outside \(root.path)")
        }
        let pathspec = isTop ? "." : ContextExport.relativePath(of: real, from: top)
        let result = try run(
            ["--literal-pathspecs", "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", pathspec],
            in: root)
        guard result.status == 0 else { throw GitError.failed(result.errors) }
        let base = root.standardizedFileURL
        return String(decoding: result.output, as: UTF8.self).split(separator: "\0").compactMap { path in
            let url = base.appendingPathComponent(String(path))
            // A file deleted but not yet committed is still in the index.
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }
}
