import Foundation

/// What a theme gives a colour to.
public enum ThemeRole: String, CaseIterable, Codable, Sendable {
    // The file lists.
    case panelBackground, text, folder, dimmed, marked, secret, brokenLink
    case cursor, cursorInactive, recent
    // The bar above each list.
    case headerActive, headerInactive, headerText
    // The Locations dropdown and the star, apart from the tabs.
    case locations, bookmarks
    // The Git column.
    case gitStaged, gitUnstaged, gitConflict
    // The command line and its output.
    case commandBackground, commandText, outputBackground, outputText, outputCommand
    // The viewer, the comparison of files and the other source windows.
    case viewerBackground, viewerText
    case syntaxComment, syntaxString, syntaxNumber, syntaxKeyword, syntaxPreprocessor
    case syntaxTag, syntaxAttribute, syntaxHeading, syntaxAdded, syntaxRemoved

    /// The groups the settings show them in.
    public enum Group: String, CaseIterable, Sendable { case panels, header, git, commandLine, viewer, syntax }

    public var group: Group {
        switch self {
        case .panelBackground, .text, .folder, .dimmed, .marked, .secret, .brokenLink, .cursor, .cursorInactive, .recent:
            return .panels
        case .headerActive, .headerInactive, .headerText, .locations, .bookmarks: return .header
        case .gitStaged, .gitUnstaged, .gitConflict: return .git
        case .commandBackground, .commandText, .outputBackground, .outputText, .outputCommand: return .commandLine
        case .viewerBackground, .viewerText: return .viewer
        default: return .syntax
        }
    }

    /// The role of a kind of syntax.
    public init(_ kind: SyntaxKind) {
        switch kind {
        case .comment: self = .syntaxComment
        case .string: self = .syntaxString
        case .number: self = .syntaxNumber
        case .keyword: self = .syntaxKeyword
        case .preprocessor: self = .syntaxPreprocessor
        case .tag: self = .syntaxTag
        case .attribute: self = .syntaxAttribute
        case .heading: self = .syntaxHeading
        case .added: self = .syntaxAdded
        case .removed: self = .syntaxRemoved
        }
    }
}

/// A colour for the light appearance and one for the dark, as `#RRGGBB` or
/// `#RRGGBBAA`; one left nil is the colour macOS uses there.
public struct ThemeColor: Codable, Equatable, Sendable {
    public var light: String?
    public var dark: String?

    public init(light: String?, dark: String?) {
        self.light = light
        self.dark = dark
    }

    /// The same in both appearances.
    public init(_ both: String) {
        self.init(light: both, dark: both)
    }

    public func value(dark isDark: Bool) -> String? { isDark ? dark : light }

    /// Red, green, blue and alpha of `#RGB`, `#RRGGBB` or `#RRGGBBAA`, 0...1.
    public static func components(_ hex: String) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6 || text.count == 8, let value = UInt64(text, radix: 16) else { return nil }
        let full = text.count == 6 ? value << 8 | 0xFF : value
        func part(_ shift: UInt64) -> Double { Double((full >> shift) & 0xFF) / 255 }
        return (part(24), part(16), part(8), part(0))
    }

    /// `#RRGGBB`, or `#RRGGBBAA` when not opaque.
    public static func hex(red: Double, green: Double, blue: Double, alpha: Double = 1) -> String {
        func byte(_ value: Double) -> String { String(format: "%02X", Int((min(max(value, 0), 1) * 255).rounded())) }
        return "#" + byte(red) + byte(green) + byte(blue) + (alpha < 0.999 ? byte(alpha) : "")
    }
}

/// Names that match `patterns` (as for Select Group, `*.zip;*.7z`) are
/// written in `color`.
public struct FileColorRule: Codable, Equatable, Sendable {
    public var patterns: String
    public var color: ThemeColor

    public init(patterns: String, color: ThemeColor) {
        self.patterns = patterns
        self.color = color
    }
}

/// The colours of Bifora: those of its parts, and those of names by kind.
public struct Theme: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var colors: [String: ThemeColor]
    public var files: [FileColorRule]

    public init(id: String, name: String, colors: [ThemeRole: ThemeColor] = [:], files: [FileColorRule] = []) {
        self.id = id
        self.name = name
        self.colors = Dictionary(uniqueKeysWithValues: colors.map { ($0.key.rawValue, $0.value) })
        self.files = files
    }

    public var isBuiltIn: Bool { Self.builtIn.contains { $0.id == id } }

    public func color(_ role: ThemeRole) -> ThemeColor? { colors[role.rawValue] }

    public mutating func setColor(_ color: ThemeColor?, for role: ThemeRole) {
        colors[role.rawValue] = color.flatMap { $0.light == nil && $0.dark == nil ? nil : $0 }
    }

    /// The colour of a name, by the first rule it matches; folders never.
    public func fileColor(forName name: String, isDirectory: Bool) -> ThemeColor? {
        guard !isDirectory else { return nil }
        return files.first { Wildcard.matches(name, pattern: $0.patterns) }?.color
    }

    // MARK: - Ready-made

    public static let systemID = "system"

    public static var builtIn: [Theme] { [system, classic, solarized, contrast] }

    public static func builtIn(id: String) -> Theme? { builtIn.first { $0.id == id } }

    /// The colours of macOS, as Bifora had them before themes.
    public static var system: Theme { Theme(id: systemID, name: L("Sistema")) }

    private static let archives = "*.zip;*.tar;*.gz;*.tgz;*.bz2;*.xz;*.7z;*.rar;*.dmg;*.pkg"
    private static let pictures = "*.png;*.jpg;*.jpeg;*.gif;*.heic;*.tif;*.tiff;*.webp;*.svg;*.pdf"
    private static let scripts = "*.sh;*.command;*.zsh;*.bash;*.py;*.rb;*.pl;Makefile;Dockerfile"

    /// Blue background and cyan names, as on the commanders of DOS; the
    /// same in light and dark.
    public static var classic: Theme {
        Theme(id: "classic", name: L("Classico blu"), colors: [
            .panelBackground: ThemeColor("#000080"), .text: ThemeColor("#55FFFF"), .folder: ThemeColor("#FFFFFF"),
            .dimmed: ThemeColor("#00AAAA"), .marked: ThemeColor("#FFFF55"), .secret: ThemeColor("#FF55FF"),
            .brokenLink: ThemeColor("#FF5555"),
            .cursor: ThemeColor("#00AAAAB3"), .cursorInactive: ThemeColor("#00AAAA4D"), .recent: ThemeColor("#AAAA0040"),
            .headerActive: ThemeColor("#00AAAA"), .headerInactive: ThemeColor("#000060"), .headerText: ThemeColor("#000000"),
            .locations: ThemeColor("#00AAAA"), .bookmarks: ThemeColor("#AAAA00"),
            .gitStaged: ThemeColor("#55FF55"), .gitUnstaged: ThemeColor("#FFFF55"), .gitConflict: ThemeColor("#FF5555"),
            .commandBackground: ThemeColor("#000000"), .commandText: ThemeColor("#AAAAAA"),
            .outputBackground: ThemeColor("#000000"), .outputText: ThemeColor("#AAAAAA"), .outputCommand: ThemeColor("#FFFF55"),
            .viewerBackground: ThemeColor("#000080"), .viewerText: ThemeColor("#FFFFFF"),
            .syntaxComment: ThemeColor("#AAAAAA"), .syntaxString: ThemeColor("#FFFF55"), .syntaxNumber: ThemeColor("#FF55FF"),
            .syntaxKeyword: ThemeColor("#55FFFF"), .syntaxPreprocessor: ThemeColor("#FF5555"), .syntaxTag: ThemeColor("#55FFFF"),
            .syntaxAttribute: ThemeColor("#55FF55"), .syntaxHeading: ThemeColor("#FFFF55"),
            .syntaxAdded: ThemeColor("#55FF55"), .syntaxRemoved: ThemeColor("#FF5555"),
        ], files: [
            FileColorRule(patterns: archives, color: ThemeColor("#FF55FF")),
            FileColorRule(patterns: scripts, color: ThemeColor("#55FF55")),
            FileColorRule(patterns: pictures, color: ThemeColor("#FFFF55")),
        ])
    }

    /// The palette of Ethan Schoonover, light and dark.
    public static var solarized: Theme {
        func both(_ light: String, _ dark: String) -> ThemeColor { ThemeColor(light: light, dark: dark) }
        let blue = "#268BD2", red = "#DC322F", green = "#859900", yellow = "#B58900", violet = "#6C71C4",
            magenta = "#D33682", cyan = "#2AA198", orange = "#CB4B16"
        return Theme(id: "solarized", name: "Solarized", colors: [
            .panelBackground: both("#FDF6E3", "#002B36"), .text: both("#586E75", "#93A1A1"), .folder: ThemeColor(blue),
            .dimmed: both("#93A1A1", "#586E75"), .marked: ThemeColor(red), .secret: ThemeColor(violet),
            .brokenLink: ThemeColor(orange),
            .cursor: both("#268BD247", "#268BD259"), .cursorInactive: both("#93A1A133", "#586E7540"), .recent: ThemeColor("#B5890033"),
            .headerActive: ThemeColor(blue), .headerInactive: both("#EEE8D5", "#073642"), .headerText: both("#FDF6E3", "#FDF6E3"),
            .locations: ThemeColor(violet), .bookmarks: ThemeColor(yellow),
            .gitStaged: ThemeColor(green), .gitUnstaged: ThemeColor(yellow), .gitConflict: ThemeColor(red),
            .commandBackground: both("#EEE8D5", "#073642"), .commandText: both("#586E75", "#93A1A1"),
            .outputBackground: both("#FDF6E3", "#002B36"), .outputText: both("#657B83", "#839496"), .outputCommand: ThemeColor(blue),
            .viewerBackground: both("#FDF6E3", "#002B36"), .viewerText: both("#657B83", "#839496"),
            .syntaxComment: both("#93A1A1", "#586E75"), .syntaxString: ThemeColor(cyan), .syntaxNumber: ThemeColor(magenta),
            .syntaxKeyword: ThemeColor(green), .syntaxPreprocessor: ThemeColor(orange), .syntaxTag: ThemeColor(blue),
            .syntaxAttribute: ThemeColor(yellow), .syntaxHeading: ThemeColor(violet),
            .syntaxAdded: ThemeColor(green), .syntaxRemoved: ThemeColor(red),
        ], files: [
            FileColorRule(patterns: archives, color: ThemeColor(magenta)),
            FileColorRule(patterns: scripts, color: ThemeColor(green)),
            FileColorRule(patterns: pictures, color: ThemeColor(yellow)),
        ])
    }

    /// Black on white, or white on black, and strong colours.
    public static var contrast: Theme {
        func both(_ light: String, _ dark: String) -> ThemeColor { ThemeColor(light: light, dark: dark) }
        return Theme(id: "contrast", name: L("Alto contrasto"), colors: [
            .panelBackground: both("#FFFFFF", "#000000"), .text: both("#000000", "#FFFFFF"), .folder: both("#0000CC", "#66CCFF"),
            .dimmed: both("#555555", "#AAAAAA"), .marked: both("#CC0000", "#FF5555"), .secret: both("#8800AA", "#FF77FF"),
            .brokenLink: both("#CC5500", "#FFAA00"),
            .cursor: both("#0000FF40", "#FFFF0059"), .cursorInactive: both("#00000026", "#FFFFFF33"), .recent: both("#FFCC0059", "#AA880066"),
            .headerActive: both("#0000CC", "#FFFF00"), .headerInactive: both("#DDDDDD", "#333333"), .headerText: both("#FFFFFF", "#000000"),
            .locations: both("#8800AA", "#FF77FF"), .bookmarks: both("#AA5500", "#FFAA00"),
            .gitStaged: both("#007700", "#55FF55"), .gitUnstaged: both("#AA5500", "#FFAA00"), .gitConflict: both("#CC0000", "#FF5555"),
            .commandBackground: both("#FFFFFF", "#000000"), .commandText: both("#000000", "#FFFFFF"),
            .outputBackground: both("#FFFFFF", "#000000"), .outputText: both("#000000", "#FFFFFF"), .outputCommand: both("#0000CC", "#FFFF00"),
            .viewerBackground: both("#FFFFFF", "#000000"), .viewerText: both("#000000", "#FFFFFF"),
            .syntaxComment: both("#007700", "#55FF55"), .syntaxString: both("#AA0000", "#FF7777"), .syntaxNumber: both("#0000CC", "#77AAFF"),
            .syntaxKeyword: both("#880088", "#FF77FF"), .syntaxPreprocessor: both("#AA5500", "#FFAA00"), .syntaxTag: both("#0000CC", "#77AAFF"),
            .syntaxAttribute: both("#006666", "#55FFFF"), .syntaxHeading: both("#880088", "#FF77FF"),
            .syntaxAdded: both("#007700", "#55FF55"), .syntaxRemoved: both("#AA0000", "#FF7777"),
        ])
    }
}

/// The themes made by the user, kept as JSON, and their files.
public enum ThemeLibrary {
    public static func encode(_ themes: [Theme]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(themes)
    }

    public static func decode(_ data: Data) -> [Theme] {
        (try? JSONDecoder().decode([Theme].self, from: data)) ?? []
    }

    /// A theme read from a file: one theme, or the first of a list. Roles
    /// Bifora does not know and colours it cannot read are left out; it
    /// gets a new id, so it never replaces a theme already there.
    public static func importTheme(_ data: Data, newID: String) -> Theme? {
        let decoder = JSONDecoder()
        guard var theme = (try? decoder.decode(Theme.self, from: data)) ?? (try? decoder.decode([Theme].self, from: data))?.first
        else { return nil }
        let known = Set(ThemeRole.allCases.map(\.rawValue))
        func valid(_ hex: String?) -> String? { hex.flatMap { ThemeColor.components($0) == nil ? nil : $0 } }
        theme.colors = theme.colors.compactMapValues { color in
            let clean = ThemeColor(light: valid(color.light), dark: valid(color.dark))
            return clean.light == nil && clean.dark == nil ? nil : clean
        }.filter { known.contains($0.key) }
        theme.files = theme.files.filter { !$0.patterns.trimmingCharacters(in: .whitespaces).isEmpty }
        theme.id = newID
        let name = theme.name.trimmingCharacters(in: .whitespaces)
        theme.name = name.isEmpty ? L("Tema importato") : name
        return theme
    }

    /// `name`, or `name 2`, `name 3`… when it is taken.
    public static func uniqueName(_ name: String, among themes: [Theme]) -> String {
        let taken = Set(themes.map(\.name))
        guard taken.contains(name) else { return name }
        var number = 2
        while taken.contains("\(name) \(number)") { number += 1 }
        return "\(name) \(number)"
    }
}
