import AppKit
import BiforaCore

/// Git → Compare with Branch or Commit: the active panel lists the files
/// of its folder that differ from a branch, a tag or a commit; the other
/// panel shows that folder as it was there, so that Compare Folders, F3
/// and F5 work across; Shift+F3 compares a file with its version there.
extension MainWindowController {
    private static let lastRefKey = "lastComparedRef"

    @objc func gitCompareWithRef(_ sender: Any?) {
        let panel = active
        guard let root = panel.gitRoot, panel.archive == nil, !panel.isShowingHistory else { return NSSound.beep() }
        let folder = panel.gitDirectoryPath
        guard let typed = Prompt.text(
            title: L("Confronta con un branch o un commit"),
            message: L("Un branch, un tag o un commit (per esempio main, v1.0, HEAD~3): i file della cartella sono confrontati con com'erano lì."),
            defaultValue: UserDefaults.standard.string(forKey: Self.lastRefKey) ?? "HEAD~1", okTitle: L("Confronta"))?
            .trimmingCharacters(in: .whitespaces), !typed.isEmpty else { return }
        UserDefaults.standard.set(typed, forKey: Self.lastRefKey)
        let opposite = other
        runGit({ () -> (changes: [(change: GitChange, path: String)], snapshot: URL) in
            let commit = try Git.commit(named: typed, in: root)
            let changes = try Git.changes(since: typed, under: folder, in: root)
            return (changes, try GitSnapshots.make(commit, of: root))
        }, completion: { [weak self] result in
            guard let self else { return }
            let fm = FileManager.default
            let items: [FileItem] = result.changes.compactMap { entry in
                let url = root.appendingPathComponent(entry.path)
                guard let attributes = try? fm.attributesOfItem(atPath: url.path) else { return nil }
                let isDirectory = attributes[.type] as? FileAttributeType == .typeDirectory
                return FileItem(url: url, name: url.lastPathComponent, isDirectory: isDirectory,
                                isHidden: url.lastPathComponent.hasPrefix("."),
                                size: isDirectory ? 0 : (attributes[.size] as? NSNumber)?.int64Value ?? 0,
                                modified: attributes[.modificationDate] as? Date)
            }
            panel.showComparison(items, in: root, ref: typed)
            _ = opposite.navigate(to: folder.isEmpty ? result.snapshot : result.snapshot.appendingPathComponent(folder), presentErrors: false)
            let removed = result.changes.filter { $0.change == .deleted }.count
            let added = result.changes.filter { $0.change == .added }.count
            panel.showNotice(L("Rispetto a %1$@: %2$d file diversi, di cui %3$d nuovi; %4$d tolti (sono nell'altro pannello)",
                               typed, result.changes.count - removed, added, removed))
            panel.focus()
        })
    }

    /// Shift+F3 in such a list: the file as it was in the branch or commit,
    /// beside the file as it is.
    func compareWithRef() -> Bool {
        let panel = active
        guard let comparison = panel.comparison, panel.markedItems.count < 2,
              let item = panel.cursorItem, !item.isParentEntry, !item.isDirectory else { return false }
        let path = ContextExport.relativePath(of: item.url, from: comparison.root)
        let data: Data?
        do {
            data = try Git.contents(of: path, at: comparison.ref, in: comparison.root)
        } catch {
            Prompt.error(error)
            return true
        }
        guard let data else {
            Prompt.inform(title: L("«%@» è nuovo", item.name), message: L("In %@ questo file non c'era.", comparison.ref))
            return true
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Bifora-compare-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let old = folder.appendingPathComponent(item.name)
            try data.write(to: old)
            CompareWindowController.show(left: old, right: item.url, leftPath: comparison.ref + ":" + path, rightPath: item.url.path)
        } catch {
            Prompt.error(error)
        }
        return true
    }
}
