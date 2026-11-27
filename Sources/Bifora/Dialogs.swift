import AppKit
import BiforaCore

#if DEBUG
/// Scripted answers for the text prompts, used with the snapshot debug aid:
/// `BIFORA_ANSWERS=first|second`. `@default` accepts the proposed value.
@MainActor
enum DebugScript {
    private static var answers: [String] = ProcessInfo.processInfo.environment["BIFORA_ANSWERS"]
        .map { $0.components(separatedBy: "|") } ?? []

    static func nextAnswer(defaultValue: String) -> String? {
        guard !answers.isEmpty else { return nil }
        let answer = answers.removeFirst()
        return answer == "@default" ? defaultValue : answer
    }
}
#endif

/// Modal questions asked to the user.
@MainActor
enum Prompt {
    /// Asks for a line of text. Returns nil when cancelled.
    /// With `selectBaseName` only the part before the extension starts selected.
    static func text(
        title: String, message: String, defaultValue: String, okTitle: String,
        selectBaseName: Bool = false
    ) -> String? {
        #if DEBUG
        if let scripted = DebugScript.nextAnswer(defaultValue: defaultValue) { return scripted }
        #endif
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: okTitle)
        alert.addButton(withTitle: L("Annulla"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 440, height: 24))
        field.stringValue = defaultValue
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        if selectBaseName {
            let name = defaultValue as NSString
            let dot = name.range(of: ".", options: .backwards)
            if dot.location != NSNotFound && dot.location > 0 {
                // The field editor exists only once the alert is on screen.
                DispatchQueue.main.async {
                    field.currentEditor()?.selectedRange = NSRange(location: 0, length: dot.location)
                }
            }
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    /// `scriptable` lets the scripted checks answer it ("yes" confirms):
    /// never for the questions about deleting files.
    static func confirm(
        title: String, message: String, okTitle: String, destructive: Bool = false, scriptable: Bool = false
    ) -> Bool {
        #if DEBUG
        if scriptable, let scripted = DebugScript.nextAnswer(defaultValue: "yes") { return scripted == "yes" }
        #endif
        let alert = NSAlert()
        alert.alertStyle = destructive ? .critical : .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: okTitle).hasDestructiveAction = destructive
        alert.addButton(withTitle: L("Annulla"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Tells the user something that needs no answer.
    static func inform(title: String, message: String) {
        #if DEBUG
        // A scripted run has nobody to press OK.
        if ProcessInfo.processInfo.environment["BIFORA_SNAPSHOT"] != nil {
            FileHandle.standardError.write(Data("avviso: \(title) — \(message)\n".utf8))
            return
        }
        #endif
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    static func error(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Operazione non riuscita")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    static func conflict(source: URL, destination: URL) -> FileOperation.ConflictChoice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("«%@» esiste già", destination.lastPathComponent)
        alert.informativeText = L(
            "In %@\n\nEsistente: %@\nNuovo: %@",
            (destination.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath,
            describe(destination), describe(source))
        let choices: [(String, FileOperation.ConflictChoice)] = [
            (L("Sovrascrivi"), .overwrite),
            (L("Sovrascrivi tutti"), .overwriteAll),
            (L("Salta"), .skip),
            (L("Salta tutti"), .skipAll),
            (L("Annulla"), .cancel),
        ]
        choices.forEach { alert.addButton(withTitle: $0.0) }
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return choices.indices.contains(index) ? choices[index].1 : .cancel
    }

    static func operationError(url: URL, error: Error) -> FileOperation.ErrorChoice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Errore su «%@»", url.lastPathComponent)
        alert.informativeText = error.localizedDescription
        let choices: [(String, FileOperation.ErrorChoice)] = [
            (L("Salta"), .skip),
            (L("Salta tutti"), .skipAll),
            (L("Annulla"), .cancel),
        ]
        choices.forEach { alert.addButton(withTitle: $0.0) }
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return choices.indices.contains(index) ? choices[index].1 : .cancel
    }

    private static func describe(_ url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey])
        var parts: [String] = []
        if values?.isDirectory == true {
            parts.append(L("cartella"))
        } else if let size = values?.fileSize {
            parts.append(Format.bytes(Int64(size)))
        }
        if let date = values?.contentModificationDate {
            parts.append(Format.date(date))
        }
        return parts.joined(separator: ", ")
    }
}

/// The sheet shown while a long file operation is running.
@MainActor
final class ProgressSheet: NSObject {
    private let panel: NSPanel
    private let nameLabel = NSTextField(labelWithString: " ")
    private let bar = NSProgressIndicator()
    private let onCancel: () -> Void
    private weak var parent: NSWindow?

    init(title: String, onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 124),
            styleMask: [.titled], backing: .buffered, defer: true)
        super.init()

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.textColor = .secondaryLabelColor
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bar.style = .bar
        bar.minValue = 0
        bar.maxValue = 1
        bar.isIndeterminate = true
        bar.startAnimation(nil)
        let cancel = NSButton(title: L("Annulla"), target: self, action: #selector(cancelClicked(_:)))
        cancel.keyEquivalent = "\u{1b}"

        let stack = NSStackView(views: [titleLabel, nameLabel, bar, cancel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.widthAnchor.constraint(equalToConstant: 460),
            bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            nameLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -40),
            cancel.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -20),
        ])
        panel.contentView = content
    }

    func show(on window: NSWindow) {
        parent = window
        window.beginSheet(panel)
    }

    func update(_ progress: FileOperation.Progress) {
        if !progress.currentName.isEmpty { nameLabel.stringValue = progress.currentName }
        if let fraction = progress.fraction {
            bar.isIndeterminate = false
            bar.doubleValue = fraction
        }
    }

    /// For work whose amount is not known: just the item in hand.
    func update(name: String) {
        nameLabel.stringValue = name
    }

    func close() {
        if let parent, panel.sheetParent === parent {
            parent.endSheet(panel)
        }
    }

    @objc private func cancelClicked(_ sender: Any?) {
        nameLabel.stringValue = L("Annullamento in corso…")
        onCancel()
    }
}
