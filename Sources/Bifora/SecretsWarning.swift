import AppKit
import BiforaCore

/// The question asked before files that probably hold secrets leave this
/// Mac (to a language model, a server, an archive) or go into git.
@MainActor
enum SecretsWarning {
    enum Choice { case cancel, proceed, exclude }

    /// The files with secrets among `urls`; none when the protection is off.
    nonisolated static func find(_ urls: [URL]) -> [SecretFile] {
        Secrets.scan(urls)
    }

    /// Asks what to do with the files found, before `action` ("copying
    /// them as context"). With `offersExclude` they can be left out.
    static func ask(_ found: [SecretFile], before action: String, offersExclude: Bool) -> Choice {
        guard !found.isEmpty, Preferences.shared.protectsSecrets else { return .proceed }
        #if DEBUG
        if let scripted = DebugScript.nextAnswer(defaultValue: "cancel") {
            FileHandle.standardError.write(Data("secrets: \(found.map { $0.url.lastPathComponent }.joined(separator: ", "))\n".utf8))
            return scripted == "exclude" ? .exclude : scripted == "proceed" ? .proceed : .cancel
        }
        #endif
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = found.count == 1
            ? L("«%@» potrebbe contenere segreti", found[0].url.lastPathComponent)
            : L("%@ file potrebbero contenere segreti", String(found.count))
        var lines = found.prefix(8).map { "\($0.url.lastPathComponent) — \($0.reason.description)" }
        if found.count > 8 { lines.append(L("… e altri %d", found.count - 8)) }
        alert.informativeText = lines.joined(separator: "\n") + "\n\n" + L("Prima di %@, controlla che possano davvero uscire da qui.", action)
        if offersExclude {
            alert.addButton(withTitle: L("Lasciali fuori"))
            alert.addButton(withTitle: L("Includili comunque"))
            alert.addButton(withTitle: L("Annulla")).keyEquivalent = "\u{1b}"
            switch alert.runModal() {
            case .alertFirstButtonReturn: return .exclude
            case .alertSecondButtonReturn: return .proceed
            default: return .cancel
            }
        }
        alert.addButton(withTitle: L("Annulla"))
        alert.addButton(withTitle: L("Continua comunque"))
        return alert.runModal() == .alertSecondButtonReturn ? .proceed : .cancel
    }
}
