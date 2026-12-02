import Foundation

/// Folders reached through a symbolic link. `FileManager` lists the folder
/// a URL names, but not when the URL itself is a link: `contentsOfDirectory`
/// fails with "Not a directory", and `enumerator` finds nothing.
public enum LinkedFolder {
    /// The folder to list for `url`: where it leads when it is a link, with
    /// every link in its path followed; `url` itself when it is not.
    public static func real(_ url: URL) -> URL {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK,
              let path = realpath(url.path, nil) else { return url }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }

    /// Whether `url` is a folder, or a link that leads to one.
    public static func isFolder(_ url: URL) -> Bool {
        var flag: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &flag) && flag.boolValue
    }

    /// What was found in the folder `real(folder)`, as seen from `folder`.
    public static func url(_ found: URL, in folder: URL, real: URL) -> URL {
        guard real != folder else { return found }
        let prefix = real.path == "/" ? "/" : real.path + "/"
        guard found.path.hasPrefix(prefix) else { return found }
        return folder.appendingPathComponent(
            String(found.path.dropFirst(prefix.count)), isDirectory: found.hasDirectoryPath)
    }
}
