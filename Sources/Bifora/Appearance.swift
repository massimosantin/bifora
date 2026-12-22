import AppKit
import BiforaCore

/// The look of Bifora: the theme of colours in use, the themes of the user,
/// light or dark, and the fonts. Views ask it for their colours, which
/// follow light and dark by themselves, and listen to `didChange`.
@MainActor
final class AppTheme {
    static let shared = AppTheme()
    static let didChange = Notification.Name("Bifora.ThemeDidChange")

    enum Mode: String, CaseIterable {
        case system, light, dark
    }

    /// How the Locations dropdown and the bookmark star are told from the tabs.
    enum HeaderStyle: String, CaseIterable {
        /// The controls of macOS, next to the tabs.
        case plain
        /// On a light wash of their colours, or on the colours themselves.
        case soft, full
        /// On a background of their own.
        case zone
        /// Plain, with the tabs joined to the path bar below.
        case attached
        /// The star in the path bar, a line between the dropdown and the tabs.
        case pathStar
    }

    private enum Key {
        static let theme = "theme"
        static let customThemes = "customThemes"
        static let mode = "appearance"
        static let headerStyle = "headerStyle"
        static let panelFont = "panelFont"
        static let panelFontSize = "panelFontSize"
        static let consoleFont = "consoleFont"
        static let consoleFontSize = "consoleFontSize"
        static let viewerFont = "viewerFont"
    }

    private let defaults = UserDefaults.standard
    private var cache: [ThemeRole: NSColor] = [:]
    private var fileCache: [String: NSColor] = [:]

    private(set) var customThemes: [Theme]
    private(set) var current: Theme

    private init() {
        customThemes = defaults.data(forKey: Key.customThemes).map(ThemeLibrary.decode) ?? []
        let id = defaults.string(forKey: Key.theme) ?? Theme.systemID
        current = Theme.builtIn(id: id) ?? customThemes.first { $0.id == id } ?? Theme.system
    }

    var allThemes: [Theme] { Theme.builtIn + customThemes }

    // MARK: - Choosing and keeping themes

    func select(_ id: String) {
        guard let theme = allThemes.first(where: { $0.id == id }) else { return }
        current = theme
        defaults.set(id, forKey: Key.theme)
        changed()
    }

    /// Keeps a theme of the user, new or changed; the one in use follows.
    func save(_ theme: Theme) {
        guard !theme.isBuiltIn else { return }
        if let index = customThemes.firstIndex(where: { $0.id == theme.id }) {
            customThemes[index] = theme
        } else {
            customThemes.append(theme)
        }
        storeCustom()
        if current.id == theme.id { current = theme }
        changed()
    }

    func delete(_ id: String) {
        customThemes.removeAll { $0.id == id }
        storeCustom()
        if current.id == id { select(Theme.systemID) } else { changed() }
    }

    /// A copy of `theme` the user can change, with a free name.
    func duplicate(_ theme: Theme, name: String? = nil) -> Theme {
        var copy = theme
        copy.id = UUID().uuidString
        copy.name = ThemeLibrary.uniqueName(name ?? L("%@ (copia)", theme.name), among: allThemes)
        save(copy)
        return copy
    }

    private func storeCustom() {
        if let data = try? ThemeLibrary.encode(customThemes) { defaults.set(data, forKey: Key.customThemes) }
    }

    private func changed() {
        cache = [:]
        fileCache = [:]
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: - Light and dark

    var mode: Mode {
        get { defaults.string(forKey: Key.mode).flatMap(Mode.init(rawValue:)) ?? .system }
        set {
            defaults.set(newValue.rawValue, forKey: Key.mode)
            applyMode()
            changed()
        }
    }

    /// Bifora light, dark, or as the system is.
    func applyMode() {
        switch mode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: - Colours

    var headerStyle: HeaderStyle {
        get { defaults.string(forKey: Key.headerStyle).flatMap(HeaderStyle.init(rawValue:)) ?? .soft }
        set {
            defaults.set(newValue.rawValue, forKey: Key.headerStyle)
            changed()
        }
    }

    static func color(_ hex: String) -> NSColor? {
        ThemeColor.components(hex).map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha) }
    }

    /// A colour that is the theme's in light and in dark, `fallback`
    /// wherever the theme leaves it to macOS.
    static func dynamic(_ color: ThemeColor?, fallback: NSColor) -> NSColor {
        guard let color, color.light != nil || color.dark != nil else { return fallback }
        return NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return color.value(dark: dark).flatMap(Self.color) ?? fallback
        }
    }

    /// The colour of a part of Bifora in the theme in use.
    func color(_ role: ThemeRole) -> NSColor {
        if let known = cache[role] { return known }
        let made = Self.dynamic(current.color(role), fallback: Self.fallback(role))
        cache[role] = made
        return made
    }

    /// The colour of a part, nearer to that of the text: to write on a
    /// light wash of the same colour.
    func textColor(on role: ThemeRole) -> NSColor {
        let tint = color(role)
        return NSColor(name: nil) { appearance in
            var made = NSColor.labelColor
            appearance.performAsCurrentDrawingAppearance {
                guard let text = NSColor.labelColor.usingColorSpace(.sRGB)?.withAlphaComponent(1) else { return }
                made = tint.usingColorSpace(.sRGB)?.withAlphaComponent(1).blended(withFraction: 0.55, of: text) ?? made
            }
            return made
        }
    }

    /// Black or white, whichever reads better on the colour of a part.
    func contrastingColor(on role: ThemeRole) -> NSColor {
        let fill = color(role)
        return NSColor(name: nil) { appearance in
            var luminance = 0.0
            appearance.performAsCurrentDrawingAppearance {
                guard let rgb = fill.usingColorSpace(.sRGB) else { return }
                luminance = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
            }
            return luminance > 0.55 ? NSColor.black.withAlphaComponent(0.8) : .white
        }
    }

    /// The colour of a name by its kind, when the theme has one for it.
    func fileColor(forName name: String, isDirectory: Bool) -> NSColor? {
        guard let rule = current.fileColor(forName: name, isDirectory: isDirectory) else { return nil }
        let key = (rule.light ?? "") + "|" + (rule.dark ?? "")
        if let known = fileCache[key] { return known }
        let made = Self.dynamic(rule, fallback: .labelColor)
        fileCache[key] = made
        return made
    }

    /// What Bifora had before themes, and the System theme keeps.
    static func fallback(_ role: ThemeRole) -> NSColor {
        switch role {
        case .panelBackground: return .controlBackgroundColor
        case .text, .folder: return .labelColor
        case .dimmed: return .secondaryLabelColor
        case .marked: return .systemRed
        case .secret: return .systemPurple
        case .brokenLink: return .systemOrange
        case .cursor: return NSColor.controlAccentColor.withAlphaComponent(0.28)
        case .cursorInactive: return NSColor.secondaryLabelColor.withAlphaComponent(0.14)
        case .recent: return NSColor.systemYellow.withAlphaComponent(0.24)
        case .headerActive: return .controlAccentColor
        case .headerInactive: return .unemphasizedSelectedContentBackgroundColor
        case .headerText: return .alternateSelectedControlTextColor
        case .locations: return .systemIndigo
        case .bookmarks: return .systemYellow
        case .gitStaged: return .systemGreen
        case .gitUnstaged: return .systemOrange
        case .gitConflict: return .systemRed
        case .commandBackground: return .clear
        case .commandText: return .labelColor
        case .outputBackground, .viewerBackground: return .textBackgroundColor
        case .outputText, .viewerText: return .textColor
        case .outputCommand: return .controlAccentColor
        case .syntaxComment: return .systemGreen
        case .syntaxString: return .systemRed
        case .syntaxNumber: return .systemBlue
        case .syntaxKeyword: return .systemPink
        case .syntaxPreprocessor: return .systemOrange
        case .syntaxTag: return .systemBlue
        case .syntaxAttribute: return .systemTeal
        case .syntaxHeading: return .systemPurple
        case .syntaxAdded: return .systemGreen
        case .syntaxRemoved: return .systemRed
        }
    }

    // MARK: - Fonts

    static let fontSizes: ClosedRange<CGFloat> = 9...24
    static let defaultFontSize: CGFloat = 12

    /// The family of the file lists; nil for the system font.
    var panelFontFamily: String? {
        get { defaults.string(forKey: Key.panelFont) }
        set { setFont(newValue, Key.panelFont) }
    }

    var panelFontSize: CGFloat {
        get { size(Key.panelFontSize) }
        set { setSize(newValue, Key.panelFontSize) }
    }

    /// The family of the command line and its output; nil for the system's
    /// fixed width font.
    var consoleFontFamily: String? {
        get { defaults.string(forKey: Key.consoleFont) }
        set { setFont(newValue, Key.consoleFont) }
    }

    var consoleFontSize: CGFloat {
        get { size(Key.consoleFontSize) }
        set { setSize(newValue, Key.consoleFontSize) }
    }

    /// The family of the viewer and of the other source windows; its size
    /// is a setting of the viewer.
    var viewerFontFamily: String? {
        get { defaults.string(forKey: Key.viewerFont) }
        set { setFont(newValue, Key.viewerFont) }
    }

    private func size(_ key: String) -> CGFloat {
        let value = defaults.double(forKey: key)
        return value > 0 ? min(max(CGFloat(value), Self.fontSizes.lowerBound), Self.fontSizes.upperBound) : Self.defaultFontSize
    }

    private func setSize(_ value: CGFloat, _ key: String) {
        defaults.set(Double(min(max(value, Self.fontSizes.lowerBound), Self.fontSizes.upperBound)), forKey: key)
        changed()
    }

    private func setFont(_ family: String?, _ key: String) {
        if let family, !family.isEmpty { defaults.set(family, forKey: key) } else { defaults.removeObject(forKey: key) }
        changed()
    }

    /// A font of `family` (its regular face, or the weight asked), else nil.
    static func font(family: String?, size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont? {
        guard let family, !family.isEmpty else { return nil }
        let manager = NSFontManager.shared
        let wanted = weight >= .semibold ? manager.font(withFamily: family, traits: .boldFontMask, weight: 9, size: size) : nil
        return wanted ?? manager.font(withFamily: family, traits: [], weight: 5, size: size) ?? NSFont(name: family, size: size)
    }

    /// The names of the file lists.
    func panelFont(weight: NSFont.Weight = .regular) -> NSFont {
        Self.font(family: panelFontFamily, size: panelFontSize, weight: weight) ?? .systemFont(ofSize: panelFontSize, weight: weight)
    }

    /// Numbers that line up: sizes and dates.
    func panelDigitsFont() -> NSFont {
        Self.font(family: panelFontFamily, size: panelFontSize) ?? .monospacedDigitSystemFont(ofSize: panelFontSize, weight: .regular)
    }

    /// Fixed width in the lists: the permission bits.
    func panelFixedFont() -> NSFont {
        .monospacedSystemFont(ofSize: panelFontSize - 0.5, weight: .regular)
    }

    /// The height of a row of the lists: 20 points with the system font
    /// at 12, as it always was.
    var rowHeight: CGFloat {
        let font = panelFont()
        return max(18, (font.ascender - font.descender + font.leading).rounded(.up) + 5)
    }

    func consoleFont(weight: NSFont.Weight = .regular) -> NSFont {
        Self.font(family: consoleFontFamily, size: consoleFontSize, weight: weight)
            ?? .monospacedSystemFont(ofSize: consoleFontSize, weight: weight)
    }

    func viewerFont(size: CGFloat) -> NSFont {
        Self.font(family: viewerFontFamily, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// The families installed, and those of fixed width.
    static var families: [String] {
        NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }
    }

    static var fixedWidthFamilies: [String] {
        families.filter { family in
            guard let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 12) else { return false }
            return font.isFixedPitch
        }
    }
}
