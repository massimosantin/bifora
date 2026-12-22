import Foundation

/// The bytes on disk under every folder of a tree, read once: what the
/// window of what takes space shows, a level at a time.
public struct DiskUsageTree: Sendable {
    public let root: URL
    /// Bytes on disk under each folder, by path, the root included.
    public private(set) var sizes: [String: Int64]
    /// How many folders were read.
    public let folders: Int

    public init(root: URL, sizes: [String: Int64], folders: Int) {
        self.root = root
        self.sizes = sizes
        self.folders = folders
    }

    public var total: Int64 { sizes[root.path] ?? 0 }

    /// After `url` has gone (to the Trash): its bytes come off every folder
    /// that held it, and the folders under it are forgotten.
    public mutating func remove(_ url: URL, size: Int64) {
        let path = url.path
        for key in sizes.keys where key == path || key.hasPrefix(path + "/") { sizes[key] = nil }
        var folder = (path as NSString).deletingLastPathComponent
        while folder.count >= root.path.count {
            if let value = sizes[folder] { sizes[folder] = max(0, value - size) }
            if folder == root.path || folder == "/" { break }
            folder = (folder as NSString).deletingLastPathComponent
        }
    }
}

/// A file or folder with what it takes on disk.
public struct SpaceEntry: Equatable, Sendable {
    public let url: URL
    public let isDirectory: Bool
    public let size: Int64

    public init(url: URL, isDirectory: Bool, size: Int64) {
        self.url = url
        self.isDirectory = isDirectory
        self.size = size
    }

    public var name: String { url.lastPathComponent }
}

/// What files take on disk: the blocks they use, not their length, so that
/// a folder of many small files counts for what it really costs. Links are
/// not followed and other volumes are not entered.
public enum DiskUsage {
    static func onDisk(_ st: stat) -> Int64 { Int64(st.st_blocks) * 512 }

    /// Every folder under `root` with its bytes; `onFolder` is told how many
    /// folders have been read so far, every so often.
    public static func scan(_ root: URL, shouldStop: () -> Bool = { false }, onFolder: (Int) -> Void = { _ in }) -> DiskUsageTree {
        let root = root.standardizedFileURL
        var sizes: [String: Int64] = [:]
        var count = 0
        var st = stat()
        // The folder a link leads to, which may be on another disk.
        guard stat(root.path, &st) == 0 else { return DiskUsageTree(root: root, sizes: [:], folders: 0) }
        let device = st.st_dev
        func walk(_ path: String, own: Int64) -> Int64 {
            var total = own
            count += 1
            if count % 500 == 0 { onFolder(count) }
            for name in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] {
                if shouldStop() { break }
                let child = path == "/" ? "/" + name : path + "/" + name
                var info = stat()
                guard lstat(child, &info) == 0 else { continue }
                if info.st_mode & S_IFMT == S_IFDIR {
                    total += info.st_dev == device ? walk(child, own: onDisk(info)) : 0
                } else {
                    total += onDisk(info)
                }
            }
            sizes[path] = total
            return total
        }
        _ = walk(root.path, own: onDisk(st))
        onFolder(count)
        return DiskUsageTree(root: root, sizes: sizes, folders: count)
    }

    /// The bytes on disk under one file or folder.
    public static func size(of url: URL, shouldStop: () -> Bool = { false }) -> Int64 {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return 0 }
        guard st.st_mode & S_IFMT == S_IFDIR else { return onDisk(st) }
        return scan(url, shouldStop: shouldStop).total
    }

    /// What `folder` holds, largest first, its folders measured by `tree`.
    public static func entries(of folder: URL, in tree: DiskUsageTree) -> [SpaceEntry] {
        let base = folder.standardizedFileURL.path
        var result: [SpaceEntry] = []
        for name in (try? FileManager.default.contentsOfDirectory(atPath: base)) ?? [] {
            let path = base == "/" ? "/" + name : base + "/" + name
            var info = stat()
            guard lstat(path, &info) == 0 else { continue }
            let isDirectory = info.st_mode & S_IFMT == S_IFDIR
            let size = isDirectory ? tree.sizes[path] ?? onDisk(info) : onDisk(info)
            result.append(SpaceEntry(url: URL(fileURLWithPath: path, isDirectory: isDirectory), isDirectory: isDirectory, size: size))
        }
        return result.sorted { $0.size != $1.size ? $0.size > $1.size : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// A folder that a build tool or a package manager makes again by itself:
/// `node_modules`, `.build`, `target`, `bin` and `obj`, DerivedData…
public struct BuildFolder: Equatable, Sendable {
    public let url: URL
    /// What makes it, as "Node.js" or "Cargo".
    public let tool: String

    public init(url: URL, tool: String) {
        self.url = url
        self.tool = tool
    }

    /// The folder of the project it belongs to.
    public var project: URL { url.deletingLastPathComponent() }
}

public enum BuildFolders {
    /// The tool that makes a folder called `name`, judged by the files next
    /// to it (`siblings`) and, for some, by one inside it; nil for a folder
    /// that is not one of them, or not next to the file of its project.
    public static func tool(forFolder name: String, siblings: Set<String>, contains: (String) -> Bool) -> String? {
        func has(_ names: String...) -> Bool { names.contains(where: siblings.contains) }
        func hasExtension(_ extensions: String...) -> Bool {
            siblings.contains { extensions.contains(($0 as NSString).pathExtension.lowercased()) }
        }
        switch name {
        case "node_modules": return has("package.json") ? "Node.js" : nil
        case ".next": return has("package.json") ? "Next.js" : nil
        case ".nuxt": return has("package.json") ? "Nuxt" : nil
        case ".parcel-cache", ".turbo": return has("package.json") ? "Node.js" : nil
        case ".build": return has("Package.swift") ? "Swift Package Manager" : nil
        case "DerivedData": return hasExtension("xcodeproj", "xcworkspace") ? "Xcode" : nil
        case "Pods": return has("Podfile") ? "CocoaPods" : nil
        case "target":
            if has("Cargo.toml") { return "Cargo" }
            return has("pom.xml") ? "Maven" : nil
        case "bin", "obj": return hasExtension("csproj", "fsproj", "vbproj") ? ".NET" : nil
        case "build":
            if has("build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts") { return "Gradle" }
            return has("pubspec.yaml") ? "Flutter" : nil
        case ".gradle": return has("build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts") ? "Gradle" : nil
        case ".dart_tool": return has("pubspec.yaml") ? "Dart" : nil
        case "__pycache__": return hasExtension("py") ? "Python" : nil
        case ".venv", "venv": return contains("pyvenv.cfg") ? "Python" : nil
        default: return nil
        }
    }

    /// The build folders under `root` (`root` itself included when it is
    /// one), without looking inside them, nor inside `.git`; other volumes
    /// and links are not entered. `onFolder` names each folder looked into.
    public static func find(in root: URL, shouldStop: () -> Bool = { false }, onFolder: (URL) -> Void = { _ in }) -> [BuildFolder] {
        let root = root.standardizedFileURL
        var found: [BuildFolder] = []
        var st = stat()
        guard lstat(root.path, &st) == 0 else { return [] }
        let device = st.st_dev
        func isFolder(_ path: String) -> Bool {
            var info = stat()
            return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR && info.st_dev == device
        }
        func look(_ path: String, siblings: Set<String>) {
            let name = (path as NSString).lastPathComponent
            if let tool = tool(forFolder: name, siblings: siblings, contains: {
                FileManager.default.fileExists(atPath: path + "/" + $0)
            }) {
                found.append(BuildFolder(url: URL(fileURLWithPath: path, isDirectory: true), tool: tool))
                return
            }
            // Inside these there is nothing of the project's own.
            if name == ".git" || name == "node_modules" || name == ".Trash" { return }
            onFolder(URL(fileURLWithPath: path, isDirectory: true))
            let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
            let inside = Set(names)
            for child in names.sorted() {
                if shouldStop() { return }
                let childPath = path == "/" ? "/" + child : path + "/" + child
                if isFolder(childPath) { look(childPath, siblings: inside) }
            }
        }
        let parent = root.deletingLastPathComponent().path
        look(root.path, siblings: Set((try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? []))
        return found
    }

    /// The folders of Xcode's DerivedData, one a project.
    public static func xcodeDerivedData(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [BuildFolder] {
        let folder = home.appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.sorted().compactMap { name in
            let url = folder.appendingPathComponent(name, isDirectory: true)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
            return BuildFolder(url: url, tool: "Xcode")
        }
    }

    /// The name of the project of a folder of DerivedData: what comes
    /// before the hash Xcode adds (`Bifora-abcdefgh…` is Bifora).
    public static func derivedDataProject(_ name: String) -> String {
        guard let dash = name.lastIndex(of: "-"), name.distance(from: dash, to: name.endIndex) > 20 else { return name }
        return String(name[..<dash])
    }

    /// True when git keeps files inside `folder`: then it is not only made
    /// by a tool, and it is left alone. So is one of a repository that is
    /// not trusted, where git cannot be asked.
    public static func holdsTrackedFiles(_ folder: URL) -> Bool {
        guard Git.executable != nil, let root = Git.locate(folder.deletingLastPathComponent())?.root else { return false }
        let relative = ContextExport.relativePath(of: folder, from: root)
        do {
            let result = try Git.run(["--literal-pathspecs", "ls-files", "--cached", "-z", "--", relative], in: root)
            return result.status == 0 && !result.output.isEmpty
        } catch GitError.untrusted {
            return true
        } catch {
            return false
        }
    }
}
