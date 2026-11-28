import Foundation

public enum CommandLineToolError: Error, LocalizedError, Equatable {
    /// A file that is not a link is already there under the name.
    case occupied(String)

    public var errorDescription: String? {
        switch self {
        case .occupied(let path): return L("C'è già un file che non è un collegamento: %@", path)
        }
    }
}

/// The `bifora` command: a symbolic link, in a folder of the PATH, to the
/// program inside the app.
public enum CommandLineTool {
    public static let name = "bifora"

    /// The folders of `path` (a PATH) where the link can go, the usual ones
    /// first: those in the home folder, then Homebrew's, then /usr/local/bin.
    public static func candidates(path: String, home: String, isWritable: (String) -> Bool) -> [String] {
        let entries = path.split(separator: ":").map { (String($0) as NSString).standardizingPath }.filter { !$0.isEmpty }
        let preferred = [home + "/.local/bin", home + "/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        var result = preferred.filter { entries.contains($0) && isWritable($0) }
        for entry in entries where entry.hasPrefix(home + "/") && !result.contains(entry) && isWritable(entry) {
            result.append(entry)
        }
        return result
    }

    /// The first `bifora` of `path`, and where it leads when it is a link.
    public static func installed(path: String) -> (link: String, target: String?)? {
        for entry in path.split(separator: ":") {
            let link = (String(entry) as NSString).appendingPathComponent(name)
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: link) else { continue }
            if attributes[.type] as? FileAttributeType == .typeSymbolicLink {
                let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link)
                let absolute = destination.map { $0.hasPrefix("/") ? $0 : ((link as NSString).deletingLastPathComponent as NSString).appendingPathComponent($0) }
                return (link, absolute.map { ($0 as NSString).standardizingPath })
            }
            return (link, nil)
        }
        return nil
    }

    /// Makes `folder/bifora` lead to `executable`, in place of a link that
    /// was there; a real file there is left alone. Returns the link.
    @discardableResult
    public static func install(executable: String, in folder: String) throws -> String {
        let link = (folder as NSString).appendingPathComponent(name)
        if let attributes = try? FileManager.default.attributesOfItem(atPath: link) {
            guard attributes[.type] as? FileAttributeType == .typeSymbolicLink else { throw CommandLineToolError.occupied(link) }
            try FileManager.default.removeItem(atPath: link)
        }
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: executable)
        return link
    }
}
