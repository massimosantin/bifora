import AppKit
import BiforaCore

/// The two sides of the window. Each has its own columns, shared by its tabs.
enum PanelSide: String, CaseIterable {
    case left, right

    var other: PanelSide { self == .left ? .right : .left }

    var title: String { self == .left ? L("Sinistro") : L("Destro") }
}

/// What the user chooses in the settings window, kept in the defaults.
@MainActor
final class Preferences {
    static let shared = Preferences()
    /// Posted when dates, numbers or sizes must be written differently.
    static let formatsDidChange = Notification.Name("Bifora.FormatsDidChange")
    /// Posted when the git state must be shown or hidden in the panels.
    static let gitDidChange = Notification.Name("Bifora.GitPreferenceDidChange")
    /// Posted when the columns of a side change; the side is the
    /// `PanelSide` raw value under `sideKey` in the user info.
    static let columnsDidChange = Notification.Name("Bifora.ColumnsDidChange")
    static let sideKey = "side"

    private enum Key {
        static let language = "language"
        static let dateStyle = "dateStyle"
        static let customDatePattern = "customDatePattern"
        static let numberStyle = "numberStyle"
        static let sizeStyle = "sizeStyle"
        static let showsGitStatus = "showsGitStatus"
        static let terminalApp = "terminalApp"
        static let permissionsStyle = "permissionsStyle"
        static let ownerStyle = "ownerStyle"
        static func columns(_ side: PanelSide) -> String { side.rawValue + "Columns" }
        /// The system's own key: which language AppKit uses for this app.
        static let appleLanguages = "AppleLanguages"
    }

    private let defaults = UserDefaults.standard
    private(set) var formatter: FileFormatter

    private init() {
        formatter = FileFormatter(Self.readFormats(defaults), locale: Self.formattingLocale)
    }

    /// Month and day names in the language of the interface; order and
    /// separators of the "system" styles from the region of the Mac.
    private static var formattingLocale: Locale {
        guard let region = Locale.current.region?.identifier else { return Locale(identifier: Localization.language) }
        return Locale(identifier: "\(Localization.language)_\(region)")
    }

    // MARK: - Language

    /// Selects the language of the interface. Run first thing at launch:
    /// every text shown later is looked up in it.
    nonisolated static func applyLanguageAtLaunch() {
        let preference = UserDefaults.standard.string(forKey: Key.language)
        Localization.use(Localization.resolve(preference: preference, preferredLanguages: Locale.preferredLanguages))
    }

    /// "system", or one of `Localization.supported`. A change takes effect
    /// at the next launch.
    var language: String {
        get { defaults.string(forKey: Key.language) ?? Localization.system }
        set {
            defaults.set(newValue, forKey: Key.language)
            // The parts of the interface that macOS provides (standard
            // dialogs, the toolbar sheet) follow this key.
            if Localization.supported.contains(newValue) {
                defaults.set([newValue], forKey: Key.appleLanguages)
            } else {
                defaults.removeObject(forKey: Key.appleLanguages)
            }
        }
    }

    /// The language the interface would be in after a restart.
    var languageAfterRestart: String {
        // The system's own list, not the one this app may have overridden.
        let system = defaults.persistentDomain(forName: UserDefaults.globalDomain)?[Key.appleLanguages] as? [String] ?? []
        return Localization.resolve(preference: language, preferredLanguages: system)
    }

    // MARK: - Git

    /// Whether the panels show branch and file states inside a git
    /// repository. On unless turned off.
    var showsGitStatus: Bool {
        get { defaults.object(forKey: Key.showsGitStatus) as? Bool ?? true }
        set {
            guard newValue != showsGitStatus else { return }
            defaults.set(newValue, forKey: Key.showsGitStatus)
            NotificationCenter.default.post(name: Self.gitDidChange, object: self)
        }
    }

    // MARK: - Terminal

    /// Bundle identifier of the application behind "Run in Terminal" and
    /// "Open Terminal Here". The Terminal of macOS until another is chosen.
    var terminalIdentifier: String {
        get { defaults.string(forKey: Key.terminalApp) ?? TerminalApp.defaultIdentifier }
        set {
            if newValue == TerminalApp.defaultIdentifier {
                defaults.removeObject(forKey: Key.terminalApp)
            } else {
                defaults.set(newValue, forKey: Key.terminalApp)
            }
        }
    }

    // MARK: - Columns

    private var layouts: [PanelSide: ColumnLayout] = [:]

    /// The columns of the panels of a side.
    func columns(for side: PanelSide) -> ColumnLayout {
        if let layout = layouts[side] { return layout }
        let layout = ColumnLayout(encoded: defaults.stringArray(forKey: Key.columns(side)))
        layouts[side] = layout
        return layout
    }

    func setColumns(_ layout: ColumnLayout, for side: PanelSide) {
        guard layout != columns(for: side) else { return }
        layouts[side] = layout
        defaults.set(layout.encoded, forKey: Key.columns(side))
        NotificationCenter.default.post(
            name: Self.columnsDidChange, object: self, userInfo: [Self.sideKey: side.rawValue])
    }

    var permissionsStyle: PermissionsStyle {
        get { defaults.string(forKey: Key.permissionsStyle).flatMap(PermissionsStyle.init(rawValue:)) ?? .symbolic }
        set {
            guard newValue != permissionsStyle else { return }
            defaults.set(newValue.rawValue, forKey: Key.permissionsStyle)
            NotificationCenter.default.post(name: Self.formatsDidChange, object: self)
        }
    }

    var ownerStyle: OwnerStyle {
        get { defaults.string(forKey: Key.ownerStyle).flatMap(OwnerStyle.init(rawValue:)) ?? .name }
        set {
            guard newValue != ownerStyle else { return }
            defaults.set(newValue.rawValue, forKey: Key.ownerStyle)
            NotificationCenter.default.post(name: Self.formatsDidChange, object: self)
        }
    }

    // MARK: - Formats

    var formats: FormatSettings {
        get { formatter.settings }
        set {
            guard newValue != formatter.settings else { return }
            defaults.set(newValue.dateStyle.rawValue, forKey: Key.dateStyle)
            defaults.set(newValue.customDatePattern, forKey: Key.customDatePattern)
            defaults.set(newValue.numberStyle.rawValue, forKey: Key.numberStyle)
            defaults.set(newValue.sizeStyle.rawValue, forKey: Key.sizeStyle)
            formatter = FileFormatter(newValue, locale: Self.formattingLocale)
            NotificationCenter.default.post(name: Self.formatsDidChange, object: self)
        }
    }

    private static func readFormats(_ defaults: UserDefaults) -> FormatSettings {
        var settings = FormatSettings()
        if let style = defaults.string(forKey: Key.dateStyle).flatMap(DateStyle.init(rawValue:)) {
            settings.dateStyle = style
        }
        if let pattern = defaults.string(forKey: Key.customDatePattern) { settings.customDatePattern = pattern }
        if let style = defaults.string(forKey: Key.numberStyle).flatMap(NumberStyle.init(rawValue:)) {
            settings.numberStyle = style
        }
        if let style = defaults.string(forKey: Key.sizeStyle).flatMap(SizeStyle.init(rawValue:)) {
            settings.sizeStyle = style
        }
        return settings
    }
}

/// Dates and sizes as text, in the formats chosen in the settings.
@MainActor
enum Format {
    /// A size in a sentence: always with its unit.
    static func bytes(_ count: Int64) -> String { Preferences.shared.formatter.size(count) }
    /// A size that is always rounded: free space on a disk.
    static func roundedBytes(_ count: Int64) -> String { Preferences.shared.formatter.abbreviated(count) }
    /// A size in the Size column.
    static func columnSize(_ count: Int64) -> String { Preferences.shared.formatter.columnSize(count) }
    static func date(_ date: Date) -> String { Preferences.shared.formatter.date(date) }

    static func permissions(_ details: FileDetails) -> String {
        Preferences.shared.permissionsStyle == .octal ? details.octalPermissions : details.symbolicPermissions
    }

    static func owner(_ details: FileDetails) -> String {
        Preferences.shared.ownerStyle == .number ? String(details.owner) : AccountNames.user(details.owner)
    }

    static func group(_ details: FileDetails) -> String {
        Preferences.shared.ownerStyle == .number ? String(details.group) : AccountNames.group(details.group)
    }
}
