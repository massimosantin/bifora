import Foundation

/// The zsh of the terminal under the panels: the user's own, with their
/// files read as always, plus one thing: at each prompt it tells the
/// terminal the folder it is in (OSC 7), so the panel can follow a `cd`.
///
/// It works through `ZDOTDIR`: zsh starts on a folder of Bifora's whose
/// files each read the user's file of the same name, from where the user
/// keeps them, and the last one puts `ZDOTDIR` back as it was.
public enum TerminalShell {
    public static let shellPath = "/bin/zsh"
    /// Where the user's files are, `ZDOTDIR` of their environment or home.
    static let userFolderVariable = "BIFORA_USER_ZDOTDIR"

    /// The files of Bifora's `ZDOTDIR`, by name.
    public static var startupFiles: [String: String] {
        var files: [String: String] = [:]
        for name in [".zshenv", ".zprofile", ".zshrc", ".zlogin"] {
            var text = """
            # Written by Bifora for the terminal under its panels: reads your
            # \(name), then goes on as zsh would.
            bifora_zdotdir=$ZDOTDIR
            ZDOTDIR=${\(userFolderVariable):-$HOME}
            [[ -r $ZDOTDIR/\(name) ]] && builtin source $ZDOTDIR/\(name)
            \(userFolderVariable)=$ZDOTDIR
            ZDOTDIR=$bifora_zdotdir

            """
            if name == ".zshrc" { text += folderReport }
            if name == ".zlogin" {
                // The last file: ZDOTDIR as the user has it, for the shells
                // started from this one.
                text += """
                ZDOTDIR=$\(userFolderVariable)
                [[ $ZDOTDIR == $HOME ]] && unset ZDOTDIR
                unset \(userFolderVariable) bifora_zdotdir

                """
            }
            files[name] = text
        }
        return files
    }

    /// At each prompt, OSC 7 with the folder as a `file://` URL.
    static let folderReport = """
    bifora_report_folder() {
      emulate -L zsh
      local LC_ALL=C p=$PWD out= c i
      for (( i = 1; i <= ${#p}; i++ )); do
        c=${p[i]}
        case $c in
          [-/._~A-Za-z0-9]) out+=$c ;;
          *) out+=$(builtin printf '%%%02X' "'$c") ;;
        esac
      done
      builtin printf '\\e]7;file://%s%s\\a' "${HOST}" "$out"
    }
    autoload -Uz add-zsh-hook
    add-zsh-hook precmd bifora_report_folder

    """

    /// Writes the files into `folder` (made if needed), when they differ.
    public static func install(in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in startupFiles {
            let url = folder.appendingPathComponent(name)
            if (try? String(contentsOf: url, encoding: .utf8)) != text {
                try text.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    /// The environment of the shell: this one's, as a terminal sets it,
    /// with Bifora's `ZDOTDIR` in front of the user's.
    public static func environment(base: [String: String], zdotdir: URL, language: String) -> [String: String] {
        var environment = base
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        environment["TERM_PROGRAM"] = "Bifora"
        if environment["LANG"]?.isEmpty ?? true { environment["LANG"] = language }
        if let own = base["ZDOTDIR"], !own.isEmpty { environment[userFolderVariable] = own }
        environment["ZDOTDIR"] = zdotdir.path
        return environment
    }

    /// `it_IT.UTF-8` for the language of this Mac, `en_US.UTF-8` failing it.
    public static func language(for locale: Locale = .current) -> String {
        guard let code = locale.language.languageCode?.identifier, let region = locale.region?.identifier else { return "en_US.UTF-8" }
        let name = "\(code)_\(region).UTF-8"
        // English in Italy is `en_IT`, which macOS lacks: zsh would fall back
        // to C and count each byte of a prompt's icon as a column.
        guard let found = newlocale(LC_CTYPE_MASK, name, nil) else { return "en_US.UTF-8" }
        freelocale(found)
        return name
    }

    /// The folder of an OSC 7 URL, `file://host/a%20b`; a bare path too.
    public static func folder(fromReport report: String) -> String? {
        if report.hasPrefix("/") { return report }
        guard let url = URL(string: report), url.scheme == "file" else { return nil }
        let path = url.path
        return path.hasPrefix("/") ? path : nil
    }

    /// What is typed into the shell to go to `folder`: a space first, so
    /// that it stays out of the history where zsh is told to, and the line
    /// cleared before it.
    public static func changeDirectory(to folder: String) -> String {
        "\u{15} builtin cd -- " + ShellQuote.quote(folder) + "\r"
    }
}
