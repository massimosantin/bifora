import Foundation

/// An editor Bifora knows how to open a file in, at a given line.
public struct Editor: Equatable, Sendable {
    /// How a file is opened at a line.
    public enum LineSupport: Equatable, Sendable {
        /// Only the file: the editor is told nothing about lines.
        case none
        /// A URL such as `vscode://file/<path>:<line>`, with this scheme.
        case fileURL(scheme: String)
        /// TextMate's `txmt://open?url=…&line=…`.
        case textMate
        /// BBEdit's `x-bbedit://open?url=…&line=…`.
        case bbedit
        /// A command line tool inside the bundle, given `<path>:<line>`.
        case toolWithColon(String)
        /// The main executable of the bundle, given `--line <line> <path>`
        /// (the JetBrains IDEs).
        case lineFlag
        /// Xcode's `xed --line <line> <path>`.
        case xed
    }

    public let bundleIdentifier: String
    public let name: String
    public let lines: LineSupport

    public init(bundleIdentifier: String, name: String, lines: LineSupport) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.lines = lines
    }

    public static let known: [Editor] = [
        Editor(bundleIdentifier: "com.microsoft.VSCode", name: "Visual Studio Code", lines: .fileURL(scheme: "vscode")),
        Editor(bundleIdentifier: "com.microsoft.VSCodeInsiders", name: "Visual Studio Code - Insiders",
               lines: .fileURL(scheme: "vscode-insiders")),
        Editor(bundleIdentifier: "com.vscodium", name: "VSCodium", lines: .fileURL(scheme: "vscodium")),
        Editor(bundleIdentifier: "com.todesktop.230313mzl4w4u92", name: "Cursor", lines: .fileURL(scheme: "cursor")),
        Editor(bundleIdentifier: "com.exafunction.windsurf", name: "Windsurf", lines: .fileURL(scheme: "windsurf")),
        Editor(bundleIdentifier: "dev.zed.Zed", name: "Zed", lines: .toolWithColon("Contents/MacOS/cli")),
        Editor(bundleIdentifier: "com.sublimetext.4", name: "Sublime Text", lines: .toolWithColon("Contents/SharedSupport/bin/subl")),
        Editor(bundleIdentifier: "com.sublimetext.3", name: "Sublime Text 3", lines: .toolWithColon("Contents/SharedSupport/bin/subl")),
        Editor(bundleIdentifier: "com.apple.dt.Xcode", name: "Xcode", lines: .xed),
        Editor(bundleIdentifier: "com.macromates.TextMate", name: "TextMate", lines: .textMate),
        Editor(bundleIdentifier: "com.barebones.bbedit", name: "BBEdit", lines: .bbedit),
        Editor(bundleIdentifier: "com.panic.Nova", name: "Nova", lines: .none),
        Editor(bundleIdentifier: "com.coteditor.CotEditor", name: "CotEditor", lines: .none),
        Editor(bundleIdentifier: "com.jetbrains.rider", name: "Rider", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.intellij", name: "IntelliJ IDEA", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.intellij.ce", name: "IntelliJ IDEA CE", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.pycharm", name: "PyCharm", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.pycharm.ce", name: "PyCharm CE", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.WebStorm", name: "WebStorm", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.goland", name: "GoLand", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.CLion", name: "CLion", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.rubymine", name: "RubyMine", lines: .lineFlag),
        Editor(bundleIdentifier: "com.jetbrains.PhpStorm", name: "PhpStorm", lines: .lineFlag),
        Editor(bundleIdentifier: "com.google.android.studio", name: "Android Studio", lines: .lineFlag),
        Editor(bundleIdentifier: "com.apple.TextEdit", name: "TextEdit", lines: .none),
    ]

    /// The known editor with this bundle identifier, or one that is told
    /// nothing about lines.
    public static func with(bundleIdentifier: String, name: String) -> Editor {
        known.first { $0.bundleIdentifier == bundleIdentifier }
            ?? Editor(bundleIdentifier: bundleIdentifier, name: name, lines: .none)
    }
}

/// What to do to open a file in an editor.
public enum EditorLaunch: Equatable, Sendable {
    /// Open this URL (the editor answers to its scheme).
    case url(URL)
    /// Run this program with these arguments.
    case run(URL, [String])
    /// Open the files with the application, the way the Finder does.
    case open([URL])
}

extension Editor {
    /// How to open `file` at `line` (from 1) with this editor, installed at
    /// `application`. Without a line, or for an editor that does not take
    /// one, the file is just opened.
    public func launch(_ file: URL, line: Int?, application: URL, executable: URL? = nil) -> EditorLaunch {
        guard let line, line > 0 else { return .open([file]) }
        let path = file.standardizedFileURL.path
        switch lines {
        case .none:
            return .open([file])
        case .fileURL(let scheme):
            var components = URLComponents()
            components.scheme = scheme
            components.host = "file"
            components.path = "\(path):\(line)"
            return components.url.map(EditorLaunch.url) ?? .open([file])
        case .textMate, .bbedit:
            var components = URLComponents()
            components.scheme = lines == .textMate ? "txmt" : "x-bbedit"
            components.host = "open"
            components.queryItems = [
                URLQueryItem(name: "url", value: URL(fileURLWithPath: path).absoluteString),
                URLQueryItem(name: "line", value: String(line)),
            ]
            return components.url.map(EditorLaunch.url) ?? .open([file])
        case .toolWithColon(let tool):
            let program = application.appendingPathComponent(tool)
            guard FileManager.default.isExecutableFile(atPath: program.path) else { return .open([file]) }
            return .run(program, ["\(path):\(line)"])
        case .lineFlag:
            guard let executable else { return .open([file]) }
            return .run(executable, ["--line", String(line), path])
        case .xed:
            let xed = URL(fileURLWithPath: "/usr/bin/xed")
            return .run(xed, ["--line", String(line), path])
        }
    }
}
