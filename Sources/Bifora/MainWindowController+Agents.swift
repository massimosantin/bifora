import AppKit
import BiforaCore

/// The tools of the MCP server, run on the main window: they read the
/// panels and show files, never change them.
extension MainWindowController {
    func runAgentTool(_ name: String, _ arguments: [String: Any]) -> MCPToolResult {
        switch name {
        case "get_state": return agentState()
        case "get_selection": return agentSelection(arguments)
        case "show_path": return agentShowPath(arguments)
        case "mark_files": return agentMarkFiles(arguments)
        case "show_files": return agentShowFiles(arguments)
        case "view_file": return agentViewFile(arguments)
        case "compare_files": return agentCompareFiles(arguments)
        default: return .failure("Unknown tool: \(name)")
        }
    }

    // MARK: - Arguments

    private func agentPanel(_ arguments: [String: Any]) -> (panel: PanelViewController, side: String)? {
        let isLeft = active === leftPanel
        switch arguments["panel"] as? String ?? "active" {
        case "active": return (active, isLeft ? "left" : "right")
        case "other": return (other, isLeft ? "right" : "left")
        case "left": return (leftPanel, "left")
        case "right": return (rightPanel, "right")
        default: return nil
        }
    }

    /// An absolute path, `~` allowed; an `sftp://` address is kept as it is.
    private func agentURL(_ value: Any?) -> URL? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text.lowercased().hasPrefix(RemoteLocation.scheme + "://") { return URL(string: text) }
        let expanded = (text as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: expanded).standardizedFileURL
    }

    private func agentPaths(_ value: Any?) -> [URL]? {
        guard let list = value as? [Any], !list.isEmpty else { return nil }
        let urls = list.compactMap(agentURL)
        return urls.count == list.count ? urls : nil
    }

    /// The path as the panels show it: `/tmp`, not `/private/tmp`.
    private static func text(of url: URL) -> String {
        guard url.isFileURL else { return url.absoluteString }
        let path = url.standardizedFileURL.path
        for folder in ["/private/tmp/", "/private/var/", "/private/etc/"] where path.hasPrefix(folder) {
            return String(path.dropFirst("/private".count))
        }
        return path
    }

    /// Bifora in front, where the user sees what was shown.
    private func agentBringForward() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    // MARK: - Reading

    private func agentDescription(_ panel: PanelViewController) -> [String: Any] {
        var kind = "folder"
        var location = panel.currentURL.path
        if panel.isShowingHistory {
            kind = "git history"
        } else if panel.isShowingResults {
            kind = "list of files"
        } else if let remote = panel.remote {
            kind = "sftp"
            location = remote.url.absoluteString
        } else if let archive = panel.archive {
            kind = "archive"
            location = archive.archive.path + (archive.innerPath.isEmpty ? "" : "/" + archive.innerPath)
        }
        var description: [String: Any] = ["location": location, "kind": kind, "items": panel.items.filter { !$0.isParentEntry }.count]
        if let cursor = panel.cursorItem, !cursor.isParentEntry { description["cursor"] = Self.text(of: cursor.url) }
        let marked = panel.markedItems
        description["marked"] = marked.prefix(1000).map { Self.text(of: $0.url) }
        if marked.count > 1000 { description["markedCount"] = marked.count }
        return description
    }

    private func agentState() -> MCPToolResult {
        let state: [String: Any] = [
            "active": active === leftPanel ? "left" : "right",
            "left": agentDescription(leftPanel),
            "right": agentDescription(rightPanel),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
            return .failure("The state could not be written.")
        }
        return MCPToolResult(String(decoding: data, as: UTF8.self))
    }

    private func agentSelection(_ arguments: [String: Any]) -> MCPToolResult {
        guard let (panel, side) = agentPanel(arguments) else { return .failure("panel must be active, other, left or right.") }
        let marked = panel.markedItems
        let chosen = !marked.isEmpty ? marked : panel.cursorItem.flatMap { $0.isParentEntry ? nil : [$0] } ?? []
        guard !chosen.isEmpty else { return MCPToolResult("Nothing is selected in the \(side) panel of Bifora.") }
        return MCPToolResult(chosen.map { Self.text(of: $0.url) }.joined(separator: "\n"))
    }

    // MARK: - Showing

    private func agentShowPath(_ arguments: [String: Any]) -> MCPToolResult {
        guard let (panel, side) = agentPanel(arguments) else { return .failure("panel must be active, other, left or right.") }
        guard let url = agentURL(arguments["path"]) else { return .failure("path must be an absolute path.") }
        if !url.isFileURL {
            guard panel.navigate(to: url, presentErrors: false) else { return .failure("Not an address Bifora can open: \(url.absoluteString)") }
            agentBringForward()
            return MCPToolResult("Bifora is connecting to \(url.absoluteString) in the \(side) panel.")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .failure("Nothing at \(url.path).")
        }
        if url.lastPathComponent.hasPrefix("."), !showHidden { toggleHidden(nil) }
        let shown = isDirectory.boolValue
            ? panel.navigate(to: url, presentErrors: false)
            : panel.navigate(to: url.deletingLastPathComponent(), cursorOn: url.lastPathComponent, presentErrors: false)
        guard shown else { return .failure("Bifora could not open \(url.path).") }
        agentBringForward()
        return MCPToolResult("Shown \(url.path) in the \(side) panel of Bifora.")
    }

    private func agentMarkFiles(_ arguments: [String: Any]) -> MCPToolResult {
        guard let (panel, side) = agentPanel(arguments) else { return .failure("panel must be active, other, left or right.") }
        guard let urls = agentPaths(arguments["paths"]), urls.allSatisfy(\.isFileURL) else {
            return .failure("paths must be a list of absolute paths.")
        }
        let folder = urls[0].deletingLastPathComponent()
        guard urls.allSatisfy({ $0.deletingLastPathComponent().path == folder.path }) else {
            return .failure("The files must all be in one folder: show_files lists files of several folders.")
        }
        let missing = urls.filter { !FileManager.default.fileExists(atPath: $0.path) }
        guard missing.isEmpty else { return .failure("Not found: " + missing.map(\.path).joined(separator: ", ")) }
        if urls.contains(where: { $0.lastPathComponent.hasPrefix(".") }), !showHidden { toggleHidden(nil) }
        if panel.isShowingResults || panel.isShowingHistory || panel.archive != nil || panel.remote != nil
            || panel.currentURL.standardizedFileURL.path != folder.path {
            guard panel.navigate(to: folder, presentErrors: false) else { return .failure("Bifora could not open \(folder.path).") }
        }
        let names = Set(urls.map(\.lastPathComponent))
        panel.mark(names: names)
        _ = panel.navigate(to: folder, cursorOn: urls[0].lastPathComponent, recordHistory: false, presentErrors: false)
        panel.mark(names: names)
        agentBringForward()
        return MCPToolResult("Marked \(names.count) file(s) in \(folder.path), in the \(side) panel of Bifora.")
    }

    private func agentShowFiles(_ arguments: [String: Any]) -> MCPToolResult {
        guard let urls = agentPaths(arguments["paths"]), urls.allSatisfy(\.isFileURL) else {
            return .failure("paths must be a list of absolute paths.")
        }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isHiddenKey, .fileSizeKey, .contentModificationDateKey]
        var seen = Set<String>()
        let items: [FileItem] = urls.prefix(10_000).compactMap { url in
            guard seen.insert(url.path).inserted, let values = try? url.resourceValues(forKeys: keys) else { return nil }
            let isDirectory = values.isDirectory ?? false
            return FileItem(url: url, name: url.lastPathComponent, isDirectory: isDirectory,
                            isPackage: values.isPackage ?? false, isSymlink: values.isSymbolicLink ?? false,
                            isHidden: values.isHidden ?? false, size: isDirectory ? 0 : Int64(values.fileSize ?? 0),
                            modified: values.contentModificationDate)
        }
        guard !items.isEmpty else { return .failure("None of the paths exists.") }
        // The folder all of them are in: ".." goes back to it.
        var root = items[0].url.deletingLastPathComponent().pathComponents
        for item in items.dropFirst() {
            let parts = item.url.deletingLastPathComponent().pathComponents
            root = Array(zip(root, parts).prefix { $0 == $1 }.map(\.0))
        }
        let rootURL = URL(fileURLWithPath: NSString.path(withComponents: root.isEmpty ? ["/"] : root), isDirectory: true)
        active.showResults(items, in: rootURL)
        agentBringForward()
        active.focus()
        let missing = urls.count - items.count
        return MCPToolResult("Listed \(items.count) file(s) under \(rootURL.path) in the active panel of Bifora."
            + (missing > 0 ? " \(missing) path(s) did not exist or were repeated." : ""))
    }

    private func agentViewFile(_ arguments: [String: Any]) -> MCPToolResult {
        guard let url = agentURL(arguments["path"]), url.isFileURL else { return .failure("path must be an absolute path.") }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return .failure("No file at \(url.path).")
        }
        let line = (arguments["line"] as? Int) ?? (arguments["line"] as? Double).map { Int($0) }
        ViewerWindowController.show(url, line: line.map { max(1, $0) })
        NSApp.activate()
        return MCPToolResult("Opened \(url.path) in Bifora's viewer" + (line.map { " at line \($0)." } ?? "."))
    }

    private func agentCompareFiles(_ arguments: [String: Any]) -> MCPToolResult {
        guard let left = agentURL(arguments["left"]), let right = agentURL(arguments["right"]), left.isFileURL, right.isFileURL else {
            return .failure("left and right must be absolute paths.")
        }
        for url in [left, right] {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
                return .failure("No file at \(url.path).")
            }
        }
        CompareWindowController.show(left: left, right: right, leftPath: left.path, rightPath: right.path)
        NSApp.activate()
        return MCPToolResult("Comparing \(left.path) with \(right.path) in Bifora.")
    }
}
