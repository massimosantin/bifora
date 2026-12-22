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

/// The field of a prompt that keeps its answers: the list of those of
/// before, and under it the button that takes the one shown off the list.
@MainActor
final class HistoryField: NSObject, NSComboBoxDelegate {
    let combo = NSComboBox(frame: NSRect(x: 0, y: 28, width: 440, height: 26))
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 54))
    let button = NSButton(title: L("Togli dall'elenco"), target: nil, action: nil)
    private let forget: (String) -> Void

    init(history: [String], forget: @escaping (String) -> Void) {
        self.forget = forget
        super.init()
        combo.addItems(withObjectValues: history)
        combo.completes = true
        combo.delegate = self
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.target = self
        button.action = #selector(remove(_:))
        button.sizeToFit()
        button.setFrameOrigin(.zero)
        view.addSubview(combo)
        view.addSubview(button)
    }

    /// The button works when what the field shows is in the list.
    func update(showing text: String? = nil) {
        button.isEnabled = combo.indexOfItem(withObjectValue: text ?? combo.stringValue) != NSNotFound
    }

    func controlTextDidChange(_ notification: Notification) { update() }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        // The field still shows what it did before the choice.
        update(showing: combo.objectValueOfSelectedItem as? String)
    }

    @objc func remove(_ sender: Any?) {
        let text = combo.stringValue
        forget(text)
        combo.removeItem(withObjectValue: text)
        combo.stringValue = ""
        update()
        combo.window?.makeFirstResponder(combo)
    }
}

/// Modal questions asked to the user.
@MainActor
enum Prompt {
    /// Asks for a line of text. Returns nil when cancelled.
    /// With `selectBaseName` only the part before the extension starts selected.
    /// With a `history` the field lists the answers of before and completes
    /// what is typed; a button takes the one shown off the list, with `forget`.
    static func text(
        title: String, message: String, defaultValue: String, okTitle: String,
        selectBaseName: Bool = false, history: [String]? = nil, forget: @escaping (String) -> Void = { _ in }
    ) -> String? {
        ask(title: title, message: message, defaultValue: defaultValue, okTitle: okTitle,
            selectBaseName: selectBaseName, offersBackground: false, history: history, forget: forget)?.text
    }

    /// As `text`, with one more button that starts the work in the
    /// background (Option+Return), so that the window stays usable meanwhile.
    static func textOrBackground(
        title: String, message: String, defaultValue: String, okTitle: String
    ) -> (text: String, background: Bool)? {
        ask(title: title, message: message, defaultValue: defaultValue, okTitle: okTitle,
            selectBaseName: false, offersBackground: true)
    }

    private static func ask(
        title: String, message: String, defaultValue: String, okTitle: String,
        selectBaseName: Bool, offersBackground: Bool,
        history: [String]? = nil, forget: @escaping (String) -> Void = { _ in }
    ) -> (text: String, background: Bool)? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: okTitle)
        if offersBackground {
            let background = alert.addButton(withTitle: L("In secondo piano"))
            background.keyEquivalent = "\r"
            background.keyEquivalentModifierMask = .option
            background.toolTip = L("Esegue l'operazione in secondo piano, senza bloccare la finestra (⌥↩)")
        }
        alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"

        let listed = history.map { HistoryField(history: $0, forget: forget) }
        let field = listed?.combo ?? NSTextField(frame: NSRect(x: 0, y: 0, width: 440, height: 24))
        field.stringValue = defaultValue
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        listed?.update()
        alert.accessoryView = listed?.view ?? field
        alert.window.initialFirstResponder = field

        #if DEBUG
        if var scripted = DebugScript.nextAnswer(defaultValue: defaultValue) {
            if let listed {
                // The prompt with its list is saved beside the snapshot, as
                // "…-prompt.png"; "@forget:" in front of an answer presses
                // the button that takes it off the list, and asks again.
                alert.layout()
                if let path = ProcessInfo.processInfo.environment["BIFORA_SNAPSHOT"], let view = alert.window.contentView,
                   let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    try? bitmap.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: (path as NSString).deletingPathExtension + "-prompt.png"))
                }
                FileHandle.standardError.write(Data("elenco: \(listed.combo.objectValues)\n".utf8))
                if scripted.hasPrefix("@forget:") {
                    listed.combo.stringValue = String(scripted.dropFirst(8))
                    listed.remove(nil)
                    return ask(title: title, message: message, defaultValue: listed.combo.stringValue, okTitle: okTitle,
                               selectBaseName: selectBaseName, offersBackground: offersBackground,
                               history: listed.combo.objectValues as? [String], forget: forget)
                }
            }
            // "@bg:" in front of a scripted answer presses the background button.
            let background = offersBackground && scripted.hasPrefix("@bg:")
            if background {
                scripted.removeFirst(4)
                if scripted == "@default" { scripted = defaultValue }
            }
            return (scripted, background)
        }
        #endif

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
        // The list is the target of its button: it lives as long as the alert.
        switch withExtendedLifetime(listed, { alert.runModal() }) {
        case .alertFirstButtonReturn: return (field.stringValue, false)
        case .alertSecondButtonReturn where offersBackground: return (field.stringValue, true)
        default: return nil
        }
    }

    /// A password, in a field that hides it; `confirming` asks for it twice,
    /// for a new one. Nil when cancelled or left empty.
    static func password(title: String, message: String, confirming: Bool = false) -> String? {
        #if DEBUG
        if let scripted = DebugScript.nextAnswer(defaultValue: "") { return scripted == "@cancel" || scripted.isEmpty ? nil : scripted }
        #endif
        var note = message
        while true {
            let (alert, first, second) = passwordAlert(title: title, message: note, confirming: confirming)
            // In front, with the keyboard, whatever else is open.
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn, !first.stringValue.isEmpty else { return nil }
            if !confirming || first.stringValue == second?.stringValue { return first.stringValue }
            note = L("Le due password non sono uguali: scrivila di nuovo.")
        }
    }

    /// The alert of `password`: the fields placed by hand in a view of
    /// their size, as an alert's accessory view wants them.
    static func passwordAlert(title: String, message: String, confirming: Bool)
        -> (alert: NSAlert, first: NSSecureTextField, second: NSSecureTextField?) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L("OK"))
        alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
        let width: CGFloat = 300, height: CGFloat = 24, gap: CGFloat = 8
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: width, height: confirming ? height * 2 + gap : height))
        let first = NSSecureTextField(frame: NSRect(x: 0, y: confirming ? height + gap : 0, width: width, height: height))
        first.placeholderString = L("Password")
        holder.addSubview(first)
        var second: NSSecureTextField?
        if confirming {
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: width, height: height))
            field.placeholderString = L("Ripeti la password")
            holder.addSubview(field)
            first.nextKeyView = field
            field.nextKeyView = first
            second = field
        }
        alert.accessoryView = holder
        alert.window.initialFirstResponder = first
        return (alert, first, second)
    }

    /// `scriptable` lets the scripted checks answer it ("yes" confirms):
    /// never for the questions about deleting files. A `cautious` question
    /// opens on its own, maybe while the user types: no key confirms it.
    static func confirm(
        title: String, message: String, okTitle: String, destructive: Bool = false, cautious: Bool = false,
        scriptable: Bool = false
    ) -> Bool {
        #if DEBUG
        if scriptable, let scripted = DebugScript.nextAnswer(defaultValue: "yes") { return scripted == "yes" }
        #endif
        let alert = NSAlert()
        alert.alertStyle = destructive ? .critical : .warning
        alert.messageText = title
        alert.informativeText = message
        if cautious {
            // First, so that it has the focus too.
            alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: okTitle)
            return alert.runModal() == .alertSecondButtonReturn
        }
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
        #if DEBUG
        // A scripted run has nobody to press OK: the message is printed.
        if ProcessInfo.processInfo.environment["BIFORA_SNAPSHOT"] != nil {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            return
        }
        #endif
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Operazione non riuscita")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    static func conflict(source: URL, destination: URL) -> FileOperation.ConflictChoice {
        conflict(name: destination.lastPathComponent,
                 folder: (destination.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath,
                 existing: describe(destination), incoming: describe(source))
    }

    /// A file being copied is where another one is already: anywhere,
    /// a server included, described by the caller.
    static func conflict(name: String, folder: String, existing: String, incoming: String) -> FileOperation.ConflictChoice {
        #if DEBUG
        // Scripted: overwrite, overwriteAll, skip, skipAll or cancel.
        if let scripted = DebugScript.nextAnswer(defaultValue: "skip") {
            FileHandle.standardError.write(Data("conflitto: \(name) → \(scripted)\n".utf8))
            let choices: [String: FileOperation.ConflictChoice] = [
                "overwrite": .overwrite, "overwriteAll": .overwriteAll, "skip": .skip, "skipAll": .skipAll,
            ]
            return choices[scripted] ?? .cancel
        }
        #endif
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("«%@» esiste già", name)
        alert.informativeText = L("In %@\n\nEsistente: %@\nNuovo: %@", folder, existing, incoming)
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

    /// Moving to the Trash failed, usually because the volume has none (a
    /// network share): deleting for good needs an explicit yes.
    static func trashFailed(url: URL, error: Error) -> FileOperation.TrashChoice {
        #if DEBUG
        // Scripted runs never delete for good: they leave the file there.
        if ProcessInfo.processInfo.environment["BIFORA_SNAPSHOT"] != nil {
            FileHandle.standardError.write(Data("cestino: \(url.lastPathComponent) — \(error.localizedDescription)\n".utf8))
            return .skip
        }
        #endif
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L("Impossibile spostare «%@» nel Cestino", url.lastPathComponent)
        // The generic failures only repeat the title: the reason is shown
        // when there is one, as missing permissions.
        let generic = (error as NSError).domain == NSCocoaErrorDomain
            && [CocoaError.fileWriteUnknown.rawValue, CocoaError.featureUnsupported.rawValue].contains((error as NSError).code)
        alert.informativeText = (generic ? "" : error.localizedDescription + "\n\n") + L(
            "Su questo volume il Cestino potrebbe non esistere, come capita con i volumi di rete. Eliminarlo definitivamente? L'operazione non può essere annullata.")
        let choices: [(String, FileOperation.TrashChoice)] = [
            (L("Elimina"), .delete),
            (L("Elimina tutti"), .deleteAll),
            (L("Salta"), .skip),
            (L("Annulla"), .cancel),
        ]
        for (title, choice) in choices {
            let button = alert.addButton(withTitle: title)
            if choice == .delete || choice == .deleteAll { button.hasDestructiveAction = true }
        }
        // Return must not delete: the default is to leave the file there.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[2].keyEquivalent = "\r"
        alert.buttons[3].keyEquivalent = "\u{1b}"
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return choices.indices.contains(index) ? choices[index].1 : .cancel
    }

    /// Size and date, for the two sides of a conflict.
    static func describe(_ facts: FileFacts) -> String {
        var parts: [String] = [facts.isDirectory ? L("cartella") : Format.bytes(facts.size)]
        if let date = facts.modified { parts.append(Format.date(date)) }
        return parts.joined(separator: ", ")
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
