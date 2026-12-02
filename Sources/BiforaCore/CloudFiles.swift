import Foundation

/// Where the content of a file of a cloud folder is.
public enum CloudState: Equatable, Sendable {
    /// Only in the cloud: opening it downloads it. Of a folder, its list.
    case onlineOnly
    /// Downloaded on this Mac.
    case local
}

/// What macOS tells of the files kept by a cloud service (File Provider).
public enum CloudFiles {
    /// The state of a file from its `st_mode` and `st_flags`; nil when there
    /// is nothing to say of it. A folder on this Mac says nothing of what
    /// is inside it, which may be only in the cloud.
    public static func state(mode: UInt16, flags: UInt32, inCloudFolder: Bool) -> CloudState? {
        if flags & UInt32(SF_DATALESS) != 0 { return .onlineOnly }
        return inCloudFolder && mode & UInt16(S_IFMT) == UInt16(S_IFREG) ? .local : nil
    }

    /// The state of a file on disk. Asks for its attributes only, which
    /// never downloads it.
    public static func state(of url: URL, inCloudFolder: Bool) -> CloudState? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return state(mode: info.st_mode, flags: info.st_flags, inCloudFolder: inCloudFolder)
    }

    /// Whether the files of a folder are kept by a cloud service: inside
    /// iCloud Drive or a drive of `~/Library/CloudStorage`, or the Desktop
    /// and Documents folders when iCloud keeps them. Links are followed.
    public static func isCloudFolder(
        _ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        let library = home.resolvingSymlinksInPath().path + "/Library/"
        // In them, not they: these two hold the folders of the services.
        for root in ["Mobile Documents/", "CloudStorage/"] where path.hasPrefix(library + root) { return true }
        return (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem ?? false
    }
}
