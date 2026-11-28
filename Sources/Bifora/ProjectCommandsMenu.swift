import AppKit
import BiforaCore

/// Commands → Project Commands: the scripts of package.json, the targets
/// of a Makefile, the recipes of a justfile, `swift test`, `cargo build`…
/// of the folder of the active panel and of those above it in the
/// repository, read each time the menu opens.
final class ProjectCommandsMenu: NSObject, NSMenuDelegate {
    static let shared = ProjectCommandsMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        let controller = NSApp.windows.lazy.compactMap { $0.windowController as? MainWindowController }.first
        menu.removeAllItems()
        MainActor.assumeIsolated { controller?.fillProjectCommands(menu) }
        if menu.items.isEmpty {
            menu.addItem(NSMenuItem(title: L("Nessun file di progetto qui"), action: nil, keyEquivalent: ""))
        }
    }
}

/// A command carried by its menu item.
private final class ProjectCommandBox: NSObject {
    let command: ProjectCommand
    init(_ command: ProjectCommand) { self.command = command }
}

extension MainWindowController {
    /// The groups for the active panel: none on a server.
    func projectCommandGroups() -> [ProjectCommandGroup] {
        guard !active.isRemote else { return [] }
        let folder = active.workingDirectory
        let root = Git.executable == nil ? nil : Git.locate(folder)?.root
        return ProjectCommands.groups(for: folder, root: root)
    }

    /// One section a project file; Option shows the same items run in the
    /// terminal instead.
    func fillProjectCommands(_ menu: NSMenu) {
        let folder = active.workingDirectory.standardizedFileURL
        for group in projectCommandGroups() {
            var title = group.source + (group.tool == "make" || group.tool == "just" ? "" : " · " + group.tool)
            if group.directory.path != folder.path {
                // A folder above: its name says which.
                title += " — " + group.directory.lastPathComponent + "/"
            }
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            menu.addItem(NSMenuItem.sectionHeader(title: title))
            for command in group.commands.prefix(60) {
                let tip = command.command + (command.detail.map { "\n" + $0 } ?? "")
                let run = NSMenuItem(title: command.title, action: #selector(runProjectCommand(_:)), keyEquivalent: "")
                run.representedObject = ProjectCommandBox(command)
                run.toolTip = tip
                menu.addItem(run)
                let terminal = NSMenuItem(title: L("%@ nel Terminale", command.title),
                                          action: #selector(runProjectCommandInTerminal(_:)), keyEquivalent: "")
                terminal.representedObject = ProjectCommandBox(command)
                terminal.toolTip = tip
                terminal.isAlternate = true
                terminal.keyEquivalentModifierMask = .option
                menu.addItem(terminal)
            }
        }
    }

    @objc func runProjectCommand(_ sender: Any?) {
        guard let command = ((sender as? NSMenuItem)?.representedObject as? ProjectCommandBox)?.command else { return }
        run(command)
    }

    @objc func runProjectCommandInTerminal(_ sender: Any?) {
        guard let command = ((sender as? NSMenuItem)?.representedObject as? ProjectCommandBox)?.command else { return }
        lastProjectCommand = command
        addToHistory(command.command)
        openInTerminal(command.command, directory: command.directory)
    }

    /// Commands → Repeat Last Project Command (Ctrl+Cmd+R).
    @objc func repeatProjectCommand(_ sender: Any?) {
        guard let command = lastProjectCommand else { return NSSound.beep() }
        run(command)
    }

    /// In the console, in the folder of its project file.
    func run(_ command: ProjectCommand) {
        guard !isCommandRunning else { return NSSound.beep() }
        lastProjectCommand = command
        addToHistory(command.command)
        runInConsole(command.command, directory: command.directory, panel: active)
    }

    #if DEBUG
    /// The menu as it would open, a line an item.
    var debugProjectCommands: String {
        let menu = NSMenu()
        fillProjectCommands(menu)
        return menu.items.filter { !$0.isSeparatorItem && !$0.isAlternate }.map { item in
            item.isSectionHeader ? "[\(item.title)]" : "  \(item.title)  →  \(item.toolTip?.components(separatedBy: "\n").first ?? "")"
        }.joined(separator: "\n")
    }

    /// Runs the first command with this title.
    func debugRunProjectCommand(_ title: String) {
        guard let command = projectCommandGroups().flatMap(\.commands).first(where: { $0.title == title }) else {
            FileHandle.standardError.write(Data("Nessun comando \(title)\n".utf8))
            return
        }
        run(command)
    }
    #endif
}
