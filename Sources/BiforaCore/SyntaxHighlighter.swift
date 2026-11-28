import Foundation

/// What a piece of source code is, for its colour in the viewer.
public enum SyntaxKind: String, Sendable, CaseIterable {
    case comment, string, number, keyword, preprocessor
    /// Markup: the name of a tag, an attribute or key.
    case tag, attribute
    /// A heading, a section.
    case heading
    /// The lines a patch adds and removes.
    case added, removed
}

public struct SyntaxToken: Equatable, Sendable {
    public let kind: SyntaxKind
    /// In UTF-16 units, as `NSString` and the text system count.
    public let range: NSRange

    public init(_ kind: SyntaxKind, _ location: Int, _ length: Int) {
        self.kind = kind
        self.range = NSRange(location: location, length: length)
    }
}

/// The rules for colouring one language. Kept simple on purpose: comments,
/// strings, numbers and keywords cover most of what helps the eye, and a
/// scanner of this kind is fast enough for files of megabytes.
public struct SyntaxLanguage: Sendable, Equatable {
    public enum Style: Sendable, Equatable { case code, markup, markdown, patch }

    /// How the language is called in the status line of the viewer.
    public let name: String
    var style: Style = .code
    var lineComments: [String] = []
    var blockComments: [[String]] = []
    /// Characters that open and close a string on one line.
    var quotes: [Character] = []
    /// Delimiters of strings that can span lines.
    var longStrings: [String] = []
    /// Words and what they are: keywords mostly.
    var words: [String: SyntaxKind] = [:]
    var caseInsensitiveWords = false
    /// `#` at the start of a line begins a preprocessor directive.
    var preprocessor = false
    /// A string followed by `:` is a key (JSON).
    var keyStrings = false
    /// `name:` or `name =` at the start of a line is a key (YAML, INI).
    var lineKeys = false
    /// `[name]` alone on a line is a section (INI, TOML).
    var sections = false

    public static func == (a: SyntaxLanguage, b: SyntaxLanguage) -> Bool { a.name == b.name }

    /// The language of a file, from its name; nil for one without colours.
    public static func forFile(named name: String) -> SyntaxLanguage? {
        let lower = name.lowercased()
        switch lower {
        case "makefile", "gnumakefile": return .makefile
        case "dockerfile", "containerfile": return .dockerfile
        case "gemfile", "rakefile", "podfile", "fastfile", "brewfile": return .ruby
        case ".zshrc", ".bashrc", ".bash_profile", ".zprofile", ".profile", ".zshenv", ".zlogin":
            return .shell
        case ".gitignore", ".gitattributes", ".gitmodules", ".editorconfig", ".env", ".npmrc", ".gitconfig":
            return .config
        default: break
        }
        if lower.hasPrefix(".env.") || lower.hasPrefix("dockerfile.") { return lower.hasPrefix(".env") ? .config : .dockerfile }
        let ext = (lower as NSString).pathExtension
        switch ext {
        case "swift": return .swift
        case "c", "h", "cc", "cpp", "cxx", "hpp", "hh", "hxx", "m", "mm", "ino": return .c
        case "cs": return .csharp
        case "java": return .java
        case "kt", "kts": return .kotlin
        case "js", "mjs", "cjs", "jsx", "ts", "tsx", "mts", "cts": return .javascript
        case "go": return .go
        case "rs": return .rust
        case "py", "pyw", "pyi": return .python
        case "rb", "rake", "gemspec": return .ruby
        case "php": return .php
        case "sh", "bash", "zsh", "fish", "command": return .shell
        case "sql": return .sql
        case "json", "jsonc", "json5", "geojson", "jsonl", "ndjson", "har", "webmanifest": return .json
        case "yml", "yaml": return .yaml
        case "toml", "ini", "cfg", "conf", "properties", "env", "desktop", "service": return .config
        case "xml", "html", "htm", "xhtml", "plist", "svg", "xib", "storyboard", "csproj", "fsproj", "vbproj",
             "props", "targets", "xaml", "axaml", "resx", "config", "entitlements", "xsd", "xsl", "xslt", "vue":
            return .markup
        case "css", "scss", "sass", "less": return .css
        case "md", "markdown", "mdx": return .markdown
        case "mk": return .makefile
        case "diff", "patch": return .patch
        case "log": return .log
        default: return nil
        }
    }

    private static func keywords(_ text: String, _ kind: SyntaxKind = .keyword) -> [String: SyntaxKind] {
        Dictionary(text.split(separator: " ").map { (String($0), kind) }, uniquingKeysWith: { a, _ in a })
    }

    private static let cKeywords = "auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while bool true false NULL nullptr class namespace template typename public private protected virtual override final new delete this throw try catch using operator friend explicit mutable constexpr noexcept static_cast dynamic_cast reinterpret_cast const_cast nil YES NO self super id instancetype @interface @implementation @end @property @protocol @class @selector"

    public static let swift = SyntaxLanguage(
        name: "Swift", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\""], longStrings: ["\"\"\""],
        words: keywords("associatedtype class deinit enum extension fileprivate func import init inout internal let open operator private precedencegroup protocol public rethrows static struct subscript typealias var break case catch continue default defer do else fallthrough for guard if in repeat return throw switch where while as false is nil self Self super throws true try await async actor some any convenience dynamic final indirect lazy mutating nonmutating optional override required unowned weak willSet didSet get set nonisolated isolated consuming borrowing package macro"),
        preprocessor: true)
    public static let c = SyntaxLanguage(
        name: "C", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\"", "'"],
        words: keywords(cKeywords), preprocessor: true)
    public static let csharp = SyntaxLanguage(
        name: "C#", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\"", "'"], longStrings: ["\"\"\""],
        words: keywords("abstract as base bool break byte case catch char checked class const continue decimal default delegate do double else enum event explicit extern false finally fixed float for foreach goto if implicit in int interface internal is lock long namespace new null object operator out override params private protected public readonly ref return sbyte sealed short sizeof stackalloc static string struct switch this throw true try typeof uint ulong unchecked unsafe ushort using virtual void volatile while var async await get set init record required yield dynamic nameof when where partial global value"),
        preprocessor: true)
    public static let java = SyntaxLanguage(
        name: "Java", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\"", "'"], longStrings: ["\"\"\""],
        words: keywords("abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while true false null var record sealed permits yield"))
    public static let kotlin = SyntaxLanguage(
        name: "Kotlin", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\"", "'"], longStrings: ["\"\"\""],
        words: keywords("as break class continue do else false for fun if in interface is null object package return super this throw true try typealias typeof val var when while by catch constructor delegate dynamic field file finally get import init param property receiver set setparam where actual abstract annotation companion const crossinline data enum expect external final infix inline inner internal lateinit noinline open operator out override private protected public reified sealed suspend tailrec vararg"))
    public static let javascript = SyntaxLanguage(
        name: "JavaScript", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\"", "'"], longStrings: ["`"],
        words: keywords("break case catch class const continue debugger default delete do else export extends false finally for function if import in instanceof let new null return super switch this throw true try typeof undefined var void while with yield async await of static get set from as interface type enum implements private protected public readonly declare namespace abstract keyof never unknown any number string boolean"))
    public static let go = SyntaxLanguage(
        name: "Go", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\"", "'"], longStrings: ["`"],
        words: keywords("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var true false nil iota any error string int bool byte rune"))
    public static let rust = SyntaxLanguage(
        name: "Rust", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\""],
        words: keywords("as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while Some None Ok Err"))
    public static let python = SyntaxLanguage(
        name: "Python", lineComments: ["#"], quotes: ["\"", "'"], longStrings: ["\"\"\"", "'''"],
        words: keywords("False None True and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case self"))
    public static let ruby = SyntaxLanguage(
        name: "Ruby", lineComments: ["#"], quotes: ["\"", "'"],
        words: keywords("BEGIN END alias and begin break case class def defined? do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield require attr_accessor attr_reader private protected public"))
    public static let php = SyntaxLanguage(
        name: "PHP", lineComments: ["//", "#"], blockComments: [["/*", "*/"]], quotes: ["\"", "'"],
        words: keywords("abstract and array as break callable case catch class clone const continue declare default do echo else elseif empty enddeclare endfor endforeach endif endswitch endwhile extends final finally fn for foreach function global goto if implements include instanceof interface isset list match namespace new or print private protected public require return static switch throw trait try unset use var while yield true false null"))
    public static let shell = SyntaxLanguage(
        name: "Shell", lineComments: ["#"], quotes: ["\"", "'"],
        words: keywords("if then else elif fi case esac for while until do done in function select time return break continue export local readonly declare typeset unset source alias set shift exit eval exec trap"))
    public static let sql = SyntaxLanguage(
        name: "SQL", lineComments: ["--"], blockComments: [["/*", "*/"]], quotes: ["'", "\""],
        words: keywords("select from where insert into values update set delete create table view index drop alter add column primary key foreign references not null unique default and or in is like between join inner left right outer full cross on as order by group having limit offset union all distinct case when then else end exists begin commit rollback transaction integer int text varchar char boolean date timestamp real float double numeric with returning if"),
        caseInsensitiveWords: true)
    public static let json = SyntaxLanguage(
        name: "JSON", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\""],
        words: keywords("true false null"), keyStrings: true)
    public static let yaml = SyntaxLanguage(
        name: "YAML", lineComments: ["#"], quotes: ["\"", "'"],
        words: keywords("true false null yes no on off ~"), lineKeys: true)
    public static let config = SyntaxLanguage(
        name: "Config", lineComments: ["#", ";"], quotes: ["\"", "'"],
        words: keywords("true false"), lineKeys: true, sections: true)
    public static let markup = SyntaxLanguage(name: "XML", style: .markup)
    public static let css = SyntaxLanguage(
        name: "CSS", lineComments: ["//"], blockComments: [["/*", "*/"]], quotes: ["\"", "'"],
        words: keywords("important inherit initial unset none auto"))
    public static let markdown = SyntaxLanguage(name: "Markdown", style: .markdown)
    public static let makefile = SyntaxLanguage(
        name: "Makefile", lineComments: ["#"], quotes: ["\"", "'"],
        words: keywords("ifeq ifneq ifdef ifndef else endif include define endef export override .PHONY"))
    public static let dockerfile = SyntaxLanguage(
        name: "Dockerfile", lineComments: ["#"], quotes: ["\"", "'"],
        words: keywords("from run cmd label maintainer expose env add copy entrypoint volume user workdir arg onbuild stopsignal healthcheck shell as"),
        caseInsensitiveWords: true)
    public static let patch = SyntaxLanguage(name: "Diff", style: .patch)
    public static let log = SyntaxLanguage(
        name: "Log", quotes: ["\""],
        words: keywords("ERROR FATAL CRITICAL error fatal critical Error Fatal Exception exception failed Failed FAILED", .removed)
            .merging(keywords("WARN WARNING warn warning Warning"), uniquingKeysWith: { a, _ in a })
            .merging(keywords("INFO DEBUG TRACE NOTICE info debug trace notice Info Debug", .preprocessor), uniquingKeysWith: { a, _ in a }))
}

/// Finds comments, strings, numbers and keywords in a text.
public enum SyntaxHighlighter {
    public static func tokens(in text: String, language: SyntaxLanguage) -> [SyntaxToken] {
        let units = Array(text.utf16)
        switch language.style {
        case .code:
            var scanner = CodeScanner(units: units, language: language)
            return scanner.run()
        case .markup: return markupTokens(units)
        case .markdown: return markdownTokens(units)
        case .patch: return patchTokens(units)
        }
    }

    // MARK: - Lines

    /// Calls `body` with the start and end (before the newline) of each line.
    private static func forEachLine(_ units: [UInt16], _ body: (Int, Int) -> Void) {
        var start = 0
        for index in 0...units.count where index == units.count || units[index] == 10 {
            var end = index
            if end > start, units[end - 1] == 13 { end -= 1 }
            if index < units.count || start < units.count { body(start, end) }
            start = index + 1
        }
    }

    private static func startsWith(_ units: [UInt16], _ at: Int, _ prefix: [UInt16]) -> Bool {
        guard at + prefix.count <= units.count else { return false }
        for offset in 0..<prefix.count where units[at + offset] != prefix[offset] { return false }
        return true
    }

    private static func firstNonSpace(_ units: [UInt16], from start: Int, to end: Int) -> Int {
        var index = start
        while index < end, units[index] == 32 || units[index] == 9 { index += 1 }
        return index
    }

    // MARK: - Patches

    private static func patchTokens(_ units: [UInt16]) -> [SyntaxToken] {
        var tokens: [SyntaxToken] = []
        forEachLine(units) { start, end in
            guard end > start else { return }
            let first = units[start]
            let kind: SyntaxKind?
            if startsWith(units, start, Array("+++".utf16)) || startsWith(units, start, Array("---".utf16))
                || startsWith(units, start, Array("diff ".utf16)) || startsWith(units, start, Array("index ".utf16)) {
                kind = .heading
            } else if startsWith(units, start, Array("@@".utf16)) {
                kind = .preprocessor
            } else if first == 43 { // +
                kind = .added
            } else if first == 45 { // -
                kind = .removed
            } else {
                kind = nil
            }
            if let kind { tokens.append(SyntaxToken(kind, start, end - start)) }
        }
        return tokens
    }

    // MARK: - Markdown

    private static func markdownTokens(_ units: [UInt16]) -> [SyntaxToken] {
        var tokens: [SyntaxToken] = []
        var fence: Int?
        let backtick: UInt16 = 96
        forEachLine(units) { start, end in
            let first = firstNonSpace(units, from: start, to: end)
            let isFence = startsWith(units, first, [backtick, backtick, backtick])
                || startsWith(units, first, Array("~~~".utf16))
            if let open = fence {
                if isFence {
                    tokens.append(SyntaxToken(.string, open, end - open))
                    fence = nil
                }
                return
            }
            if isFence {
                fence = start
                return
            }
            if first < end, units[first] == 35 { // #
                tokens.append(SyntaxToken(.heading, start, end - start))
                return
            }
            if first < end, units[first] == 62 { // > quote
                tokens.append(SyntaxToken(.comment, start, end - start))
                return
            }
            // Inline code.
            var index = start
            while index < end {
                if units[index] == backtick {
                    var close = index + 1
                    while close < end, units[close] != backtick { close += 1 }
                    if close < end {
                        tokens.append(SyntaxToken(.string, index, close - index + 1))
                        index = close + 1
                        continue
                    }
                }
                index += 1
            }
        }
        if let open = fence { tokens.append(SyntaxToken(.string, open, units.count - open)) }
        return tokens
    }

    // MARK: - Markup

    private static func isNameUnit(_ unit: UInt16) -> Bool {
        switch unit {
        case 48...57, 65...90, 97...122, 95, 45, 46, 58: return true // 0-9 A-Z a-z _ - . :
        default: return unit > 127
        }
    }

    private static func markupTokens(_ units: [UInt16]) -> [SyntaxToken] {
        var tokens: [SyntaxToken] = []
        let count = units.count
        var index = 0
        let commentOpen = Array("<!--".utf16), commentClose = Array("-->".utf16)
        let cdataOpen = Array("<![CDATA[".utf16), cdataClose = Array("]]>".utf16)
        func find(_ needle: [UInt16], from: Int) -> Int? {
            var at = from
            while at + needle.count <= count {
                if startsWith(units, at, needle) { return at }
                at += 1
            }
            return nil
        }
        while index < count {
            guard units[index] == 60 else { // <
                index += 1
                continue
            }
            if startsWith(units, index, commentOpen) {
                let end = find(commentClose, from: index + 4).map { $0 + 3 } ?? count
                tokens.append(SyntaxToken(.comment, index, end - index))
                index = end
                continue
            }
            if startsWith(units, index, cdataOpen) {
                let end = find(cdataClose, from: index + 9).map { $0 + 3 } ?? count
                tokens.append(SyntaxToken(.string, index, end - index))
                index = end
                continue
            }
            // The name of the tag, with its < and / or ? or !.
            var cursor = index + 1
            while cursor < count, units[cursor] == 47 || units[cursor] == 63 || units[cursor] == 33 { cursor += 1 }
            let nameStart = cursor
            while cursor < count, isNameUnit(units[cursor]) { cursor += 1 }
            guard cursor > nameStart else {
                index += 1
                continue
            }
            tokens.append(SyntaxToken(.tag, index, cursor - index))
            // Attributes and their values, up to the closing >.
            while cursor < count, units[cursor] != 62 {
                let unit = units[cursor]
                if unit == 34 || unit == 39 { // " '
                    var close = cursor + 1
                    while close < count, units[close] != unit { close += 1 }
                    let end = min(count, close + 1)
                    tokens.append(SyntaxToken(.string, cursor, end - cursor))
                    cursor = end
                } else if isNameUnit(unit) {
                    let start = cursor
                    while cursor < count, isNameUnit(units[cursor]) { cursor += 1 }
                    tokens.append(SyntaxToken(.attribute, start, cursor - start))
                } else if unit == 60 { // a < before any >: the tag was not closed
                    break
                } else {
                    cursor += 1
                }
            }
            if cursor < count, units[cursor] == 62 {
                let slash = cursor > 0 && (units[cursor - 1] == 47 || units[cursor - 1] == 63) ? 1 : 0
                tokens.append(SyntaxToken(.tag, cursor - slash, 1 + slash))
                cursor += 1
            }
            index = cursor
        }
        return tokens
    }
}

/// The scanner of programming languages and the like.
private struct CodeScanner {
    let units: [UInt16]
    let language: SyntaxLanguage
    private let lineComments: [[UInt16]]
    private let blockComments: [([UInt16], [UInt16])]
    private let quotes: Set<UInt16>
    private let longStrings: [[UInt16]]
    private var tokens: [SyntaxToken] = []

    init(units: [UInt16], language: SyntaxLanguage) {
        self.units = units
        self.language = language
        lineComments = language.lineComments.map { Array($0.utf16) }
        blockComments = language.blockComments.map { (Array($0[0].utf16), Array($0[1].utf16)) }
        quotes = Set(language.quotes.compactMap { $0.utf16.first })
        longStrings = language.longStrings.map { Array($0.utf16) }
    }

    private func at(_ index: Int, _ prefix: [UInt16]) -> Bool {
        guard index + prefix.count <= units.count else { return false }
        for offset in 0..<prefix.count where units[index + offset] != prefix[offset] { return false }
        return true
    }

    private static func isIdentifierStart(_ unit: UInt16) -> Bool {
        switch unit {
        case 65...90, 97...122, 95, 64: return true // A-Z a-z _ @
        default: return unit > 127
        }
    }

    private static func isIdentifier(_ unit: UInt16) -> Bool {
        switch unit {
        case 48...57, 65...90, 97...122, 95: return true
        default: return unit > 127
        }
    }

    private static func isDigit(_ unit: UInt16) -> Bool { unit >= 48 && unit <= 57 }

    private func endOfLine(from index: Int) -> Int {
        var end = index
        while end < units.count, units[end] != 10 { end += 1 }
        if end > index, units[end - 1] == 13 { end -= 1 }
        return end
    }

    /// Whether `index` is at the start of its line, spaces aside.
    private func startsLine(_ index: Int) -> Bool {
        var back = index - 1
        while back >= 0, units[back] == 32 || units[back] == 9 { back -= 1 }
        return back < 0 || units[back] == 10
    }

    private mutating func add(_ kind: SyntaxKind, _ start: Int, _ end: Int) {
        if end > start { tokens.append(SyntaxToken(kind, start, end - start)) }
    }

    mutating func run() -> [SyntaxToken] {
        var index = 0
        let count = units.count
        scanning: while index < count {
            let unit = units[index]
            if unit == 10 || unit == 32 || unit == 9 || unit == 13 {
                index += 1
                continue
            }
            if language.preprocessor, unit == 35, startsLine(index) { // #
                let end = endOfLine(from: index)
                add(.preprocessor, index, end)
                index = end
                continue
            }
            if language.sections, unit == 91, startsLine(index) { // [
                let end = endOfLine(from: index)
                add(.heading, index, end)
                index = end
                continue
            }
            for (open, close) in blockComments where at(index, open) {
                var end = index + open.count
                while end < count, !at(end, close) { end += 1 }
                end = min(count, end + close.count)
                add(.comment, index, end)
                index = end
                continue scanning
            }
            for prefix in lineComments where at(index, prefix) {
                // `#` begins a comment only after a space: `$#` and `${#x}`
                // in a shell are not comments.
                if prefix == [35], index > 0, units[index - 1] != 32, units[index - 1] != 9, units[index - 1] != 10 {
                    continue
                }
                let end = endOfLine(from: index)
                add(.comment, index, end)
                index = end
                continue scanning
            }
            for delimiter in longStrings where at(index, delimiter) {
                var end = index + delimiter.count
                while end < count, !at(end, delimiter) {
                    end += units[end] == 92 ? 2 : 1 // backslash
                }
                end = min(count, end + delimiter.count)
                add(.string, index, end)
                index = end
                continue scanning
            }
            if quotes.contains(unit) {
                var end = index + 1
                while end < count, units[end] != unit, units[end] != 10 {
                    end += units[end] == 92 ? 2 : 1
                }
                end = min(count, end < count && units[end] == unit ? end + 1 : end)
                var kind = SyntaxKind.string
                if language.keyStrings {
                    var next = end
                    while next < count, units[next] == 32 || units[next] == 9 { next += 1 }
                    if next < count, units[next] == 58 { kind = .attribute } // :
                }
                add(kind, index, end)
                index = end
                continue
            }
            let previous = index > 0 ? units[index - 1] : 32
            if Self.isDigit(unit) || unit == 46 && index + 1 < count && Self.isDigit(units[index + 1]),
               !Self.isIdentifier(previous) {
                var end = index + 1
                var seenDot = unit == 46
                while end < count {
                    let next = units[end]
                    if Self.isIdentifier(next) {
                        // An exponent may have a sign: 1e-5.
                        if (next == 101 || next == 69), end + 1 < count, units[end + 1] == 43 || units[end + 1] == 45 {
                            end += 2
                            continue
                        }
                        end += 1
                    } else if next == 46, !seenDot, end + 1 < count, Self.isDigit(units[end + 1]) {
                        seenDot = true
                        end += 1
                    } else {
                        break
                    }
                }
                add(.number, index, end)
                index = end
                continue
            }
            if Self.isIdentifierStart(unit) {
                var end = index + 1
                while end < count, Self.isIdentifier(units[end]) || units[end] == 45 && language.lineKeys { end += 1 }
                if language.lineKeys, startsLine(index) {
                    var next = end
                    while next < count, units[next] == 32 || units[next] == 9 { next += 1 }
                    if next < count, units[next] == 58 || units[next] == 61 { // : =
                        add(.attribute, index, end)
                        index = end
                        continue
                    }
                }
                var word = String(utf16CodeUnits: Array(units[index..<end]), count: end - index)
                if language.caseInsensitiveWords { word = word.lowercased() }
                if let kind = language.words[word] { add(kind, index, end) }
                index = end
                continue
            }
            index += 1
        }
        return tokens
    }
}
