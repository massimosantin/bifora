import Foundation

public struct TransferPair: Equatable, Sendable {
    public let source: URL
    public let destination: URL

    public init(source: URL, destination: URL) {
        self.source = source
        self.destination = destination
    }
}

public enum FileOperationError: LocalizedError, Equatable {
    case emptyDestination
    case sameFile(String)
    case intoItself(String)
    case specialFile(String)

    public var errorDescription: String? {
        switch self {
        case .emptyDestination:
            return L("Nessuna destinazione specificata.")
        case .sameFile(let name):
            return L("«%@»: origine e destinazione coincidono.", name)
        case .intoItself(let name):
            return L("Non è possibile copiare o spostare la cartella «%@» dentro se stessa.", name)
        case .specialFile(let name):
            return L("«%@» è un file speciale (socket o dispositivo) e non può essere copiato.", name)
        }
    }
}

public enum TransferPlan {
    /// Turns what the user typed in the copy/move dialog into concrete
    /// source → destination pairs.
    ///
    /// The typed path is a directory to copy *into* when it ends with `/`,
    /// already exists as a directory, or there is more than one source.
    /// Otherwise (single source) it is the new full name of the item.
    /// Relative paths are resolved against `base`; `~` is expanded.
    public static func resolve(sources: [URL], typed: String, relativeTo base: URL) throws -> [TransferPair] {
        let trimmed = typed.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !sources.isEmpty else { throw FileOperationError.emptyDestination }

        let expanded = (trimmed as NSString).expandingTildeInPath
        let target = (expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : base.appendingPathComponent(expanded)).standardizedFileURL

        var isDir: ObjCBool = false
        let existingDirectory = FileManager.default.fileExists(atPath: target.path, isDirectory: &isDir) && isDir.boolValue
        let intoDirectory = trimmed.hasSuffix("/") || existingDirectory || sources.count > 1

        return try sources.map { source in
            let destination = intoDirectory
                ? target.appendingPathComponent(source.lastPathComponent)
                : target
            let from = source.standardizedFileURL.path
            let to = destination.standardizedFileURL.path
            if from == to { throw FileOperationError.sameFile(source.lastPathComponent) }
            if to.hasPrefix(from + "/") || lies(destination, inside: source) {
                throw FileOperationError.intoItself(source.lastPathComponent)
            }
            return TransferPair(source: source, destination: destination)
        }
    }

    /// True when moving `source` to `destination` would pour one folder
    /// into another. The same folder, its name in other capitals, is not.
    public static func mergesFolders(_ source: URL, into destination: URL) -> Bool {
        var from = stat(), to = stat()
        guard lstat(source.path, &from) == 0, lstat(destination.path, &to) == 0 else { return false }
        return from.st_mode & S_IFMT == S_IFDIR && to.st_mode & S_IFMT == S_IFDIR
            && !(from.st_dev == to.st_dev && from.st_ino == to.st_ino)
    }

    /// True when one of the folders above `destination` is the folder
    /// `source` itself, even if reached by another spelling: through a
    /// symbolic link, or with other capitals on a case-insensitive volume.
    static func lies(_ destination: URL, inside source: URL) -> Bool {
        var info = stat()
        guard lstat(source.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return false }
        var folder = destination.standardizedFileURL.path as NSString
        while true {
            folder = folder.deletingLastPathComponent as NSString
            var above = stat()
            if stat(folder as String, &above) == 0 && above.st_dev == info.st_dev && above.st_ino == info.st_ino {
                return true
            }
            if folder.length <= 1 { return false }
        }
    }
}
