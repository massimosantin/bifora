import AppKit
import BiforaCore
import UniformTypeIdentifiers

/// Opens files and folders in the editor chosen in the settings (For
/// Developers), at a line when the editor can be told one.
@MainActor
enum EditorLauncher {
    static func url(of editor: Editor) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: editor.bundleIdentifier)
    }

    /// The editor chosen in the settings; nil for the editor of plain text
    /// of the system.
    static var chosen: Editor? {
        guard let identifier = Preferences.shared.editorIdentifier else { return nil }
        return editor(withIdentifier: identifier)
    }

    static func editor(withIdentifier identifier: String) -> Editor {
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
            .map { FileManager.default.displayName(atPath: $0.path) }
            .map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 }
        return Editor.with(bundleIdentifier: identifier, name: name ?? identifier)
    }

    /// The known editors installed on this Mac.
    static var installed: [Editor] {
        Editor.known.filter { url(of: $0) != nil }
    }

    /// The application that opens plain text: TextEdit unless changed in
    /// the Finder.
    static var systemTextEditor: URL {
        NSWorkspace.shared.urlForApplication(toOpen: UTType.plainText)
            ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
    }

    /// Opens the files in the chosen editor; a single one at `line` when
    /// given and the editor takes it.
    static func open(_ files: [URL], line: Int? = nil) {
        guard !files.isEmpty else { return }
        guard let editor = chosen, let application = url(of: editor) else {
            open(files, with: systemTextEditor)
            return
        }
        guard files.count == 1, let file = files.first else {
            open(files, with: application)
            return
        }
        switch editor.launch(file, line: line, application: application, executable: Bundle(url: application)?.executableURL) {
        case .url(let address):
            NSWorkspace.shared.open([address], withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if error != nil { Task { @MainActor in open(files, with: application) } }
            }
        case .run(let program, let arguments):
            let process = Process()
            process.executableURL = program
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                open(files, with: application)
            }
        case .open(let urls):
            open(urls, with: application)
        }
    }

    /// Opens a folder as a project in the chosen editor. False when no
    /// editor is chosen: the editor of plain text of the system does not
    /// open folders.
    @discardableResult
    static func openFolder(_ folder: URL) -> Bool {
        guard let editor = chosen, let application = url(of: editor) else { return false }
        open([folder], with: application)
        return true
    }

    private static func open(_ urls: [URL], with application: URL) {
        NSWorkspace.shared.open(urls, withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Task { @MainActor in Prompt.error(error) } }
        }
    }
}
