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
    /// Posted when the git features must be shown or hidden.
    static let gitDidChange = Notification.Name("Bifora.GitPreferenceDidChange")
    static let cloudStateDidChange = Notification.Name("Bifora.CloudStateDidChange")
    static let commandLineModeDidChange = Notification.Name("Bifora.CommandLineModeDidChange")
    static let containersDidChange = Notification.Name("Bifora.ContainersDidChange")
    /// Posted when the columns of a side change; the side is the
    /// `PanelSide` raw value under `sideKey` in the user info.
    static let columnsDidChange = Notification.Name("Bifora.ColumnsDidChange")
    static let sideKey = "side"
    /// Posted when a setting of the viewer changes: colours, line numbers,
    /// wrapping, size of the text.
    static let viewerDidChange = Notification.Name("Bifora.ViewerPreferencesDidChange")
    static let userCommandsDidChange = Notification.Name("Bifora.UserCommandsDidChange")
    /// Posted when what counts as a recent change, or whether it shows, changes.
    static let recentChangesDidChange = Notification.Name("Bifora.RecentChangesDidChange")

    enum Key {
        static let language = "language"
        static let dateStyle = "dateStyle"
        static let customDatePattern = "customDatePattern"
        static let numberStyle = "numberStyle"
        static let sizeStyle = "sizeStyle"
        /// The name it had when it was only the state in the panels.
        static let showsGit = "showsGitStatus"
        static let trustedGitRepositories = "trustedGitRepositories"
        static let bookmarkTabTitles = "bookmarkTabTitles"
        static let showsCloudState = "showsCloudState"
        static let terminalApp = "terminalApp"
        static let commandLineMode = "commandLineMode"
        static let showsDocker = "showsDocker"
        static let showsKubernetes = "showsKubernetes"
        static let productionContexts = "productionContexts"
        static let permissionsStyle = "permissionsStyle"
        static let ownerStyle = "ownerStyle"
        static func columns(_ side: PanelSide) -> String { side.rawValue + "Columns" }
        static let builtInViewer = "builtInViewer"
        static let viewerColours = "viewerColours"
        static let viewerLineNumbers = "viewerLineNumbers"
        static let viewerWraps = "viewerWraps"
        static let quickViewFormatted = "quickViewFormatted"
        static let viewerFontSize = "viewerFontSize"
        static let highlightsRecent = "highlightsRecentChanges"
        static let recentPeriod = "recentChangesPeriod"
        static let recentMark = "recentChangesMark"
        static let contextFormat = "contextFormat"
        static let editor = "editor"
        static let agentCommand = "agentCommand"
        static let agentFolder = "agentFolder"
        static let protectsSecrets = "protectsSecrets"
        static let acceptsAgents = "acceptsAgents"
        static let userCommands = "userCommands"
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

    /// Whether the git features are there: the Git menu, its toolbar
    /// buttons, branch and file states in the panels. Off unless turned on.
    var showsGit: Bool {
        get { defaults.bool(forKey: Key.showsGit) }
        set {
            guard newValue != showsGit else { return }
            defaults.set(newValue, forKey: Key.showsGit)
            NotificationCenter.default.post(name: Self.gitDidChange, object: self)
        }
    }

    /// The repositories whose configuration runs commands and that the
    /// user trusted: root path → the settings accepted, one a line. Other
    /// settings ask again.
    var trustedGitRepositories: [String: String] {
        get { defaults.dictionary(forKey: Key.trustedGitRepositories) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Key.trustedGitRepositories) }
    }

    /// The same question from any thread, as git is run in the background.
    nonisolated static func acceptsGit(_ settings: String, of root: String) -> Bool {
        UserDefaults.standard.dictionary(forKey: Key.trustedGitRepositories)?[root] as? String == settings
    }

    // MARK: - Bookmarks

    /// Whether a tab on a bookmarked folder shows the name of the bookmark
    /// instead of the name of the folder. On unless turned off.
    var bookmarkTabTitles: Bool {
        get { defaults.object(forKey: Key.bookmarkTabTitles) as? Bool ?? true }
        set {
            guard newValue != bookmarkTabTitles else { return }
            defaults.set(newValue, forKey: Key.bookmarkTabTitles)
            // The tabs listen to the bookmarks for their titles.
            NotificationCenter.default.post(name: BookmarkStore.didChangeNotification, object: self)
        }
    }

    // MARK: - Cloud

    /// Whether the icons of the files of a cloud folder tell if they are
    /// only in the cloud or on this Mac. On unless turned off.
    var showsCloudState: Bool {
        get { defaults.object(forKey: Key.showsCloudState) as? Bool ?? true }
        set {
            guard newValue != showsCloudState else { return }
            defaults.set(newValue, forKey: Key.showsCloudState)
            NotificationCenter.default.post(name: Self.cloudStateDidChange, object: self)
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

    /// Where the command line runs its lines.
    enum CommandLineMode: String {
        /// Typed into the terminal under the panels, a real shell kept open.
        case terminal
        /// Each line run on its own, its output and exit code in the output
        /// pane.
        case output
    }

    /// The terminal unless the output was chosen.
    var commandLineMode: CommandLineMode {
        get { defaults.string(forKey: Key.commandLineMode).flatMap(CommandLineMode.init(rawValue:)) ?? .terminal }
        set {
            guard newValue != commandLineMode else { return }
            defaults.set(newValue.rawValue, forKey: Key.commandLineMode)
            NotificationCenter.default.post(name: Self.commandLineModeDidChange, object: self)
        }
    }

    // MARK: - Containers

    /// Docker and Podman containers in the menus, where docker or podman
    /// is installed. On unless turned off.
    var showsDocker: Bool {
        get { defaults.object(forKey: Key.showsDocker) as? Bool ?? true }
        set { setContainers(newValue, Key.showsDocker) }
    }

    /// The pods of Kubernetes in the menus. Off unless turned on.
    var showsKubernetes: Bool {
        get { defaults.bool(forKey: Key.showsKubernetes) }
        set { setContainers(newValue, Key.showsKubernetes) }
    }

    /// The contexts where writing asks first, as patterns: `*prod*;live-*`.
    var productionContexts: String {
        get { defaults.string(forKey: Key.productionContexts) ?? "*prod*" }
        set {
            defaults.set(newValue, forKey: Key.productionContexts)
            NotificationCenter.default.post(name: Self.containersDidChange, object: self)
        }
    }

    private func setContainers(_ value: Bool, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: Self.containersDidChange, object: self)
    }

    // MARK: - For developers

    /// Whether F3 opens text files in Bifora's own viewer instead of Quick
    /// Look. Off unless chosen.
    var usesBuiltInViewer: Bool {
        get { defaults.bool(forKey: Key.builtInViewer) }
        set { defaults.set(newValue, forKey: Key.builtInViewer) }
    }

    /// The viewer colours source code. On unless turned off.
    var viewerColours: Bool {
        get { defaults.object(forKey: Key.viewerColours) as? Bool ?? true }
        set { setViewer(newValue, Key.viewerColours) }
    }

    /// The viewer numbers the lines. On unless turned off.
    var viewerLineNumbers: Bool {
        get { defaults.object(forKey: Key.viewerLineNumbers) as? Bool ?? true }
        set { setViewer(newValue, Key.viewerLineNumbers) }
    }

    /// The viewer wraps long lines. Off unless chosen.
    var viewerWraps: Bool {
        get { defaults.bool(forKey: Key.viewerWraps) }
        set { setViewer(newValue, Key.viewerWraps) }
    }

    /// The quick view shows JSON, property lists, Markdown, RTF and SVG laid
    /// out, not as they are written. On unless turned off.
    var quickViewFormatted: Bool {
        get { defaults.object(forKey: Key.quickViewFormatted) as? Bool ?? true }
        set { setViewer(newValue, Key.quickViewFormatted) }
    }

    static let viewerFontSizes: ClosedRange<CGFloat> = 8...32
    static let defaultViewerFontSize: CGFloat = 12

    /// Size of the text in the viewer and in the comparison of files.
    var viewerFontSize: CGFloat {
        get {
            let size = defaults.double(forKey: Key.viewerFontSize)
            return size > 0 ? min(max(CGFloat(size), Self.viewerFontSizes.lowerBound), Self.viewerFontSizes.upperBound)
                : Self.defaultViewerFontSize
        }
        set { setViewer(Double(newValue), Key.viewerFontSize) }
    }

    /// The panels give a yellow background to files changed lately, and to
    /// folders with such files inside. Off unless chosen.
    var highlightsRecentChanges: Bool {
        get { defaults.bool(forKey: Key.highlightsRecent) }
        set { setRecent(newValue, Key.highlightsRecent) }
    }

    /// How far back a change counts as recent, in seconds; 15 minutes
    /// unless chosen.
    var recentChangesPeriod: TimeInterval {
        get {
            let period = defaults.double(forKey: Key.recentPeriod)
            return period > 0 ? period : 15 * 60
        }
        set { setRecent(newValue, Key.recentPeriod) }
    }

    /// A moment chosen with View → Highlight Changes from Now: changes
    /// count from it instead of for the period.
    var recentChangesMark: Date? {
        get { defaults.object(forKey: Key.recentMark) as? Date }
        set { setRecent(newValue, Key.recentMark) }
    }

    /// Bundle identifier of the editor of F4 and Option+F4; nil for the
    /// editor of plain text of the system.
    var editorIdentifier: String? {
        get { defaults.string(forKey: Key.editor) }
        set {
            if let newValue { defaults.set(newValue, forKey: Key.editor) } else { defaults.removeObject(forKey: Key.editor) }
        }
    }

    /// The command of Launch Agent Here: `claude` unless changed.
    var agentCommand: String {
        get {
            let command = defaults.string(forKey: Key.agentCommand)?.trimmingCharacters(in: .whitespaces) ?? ""
            return command.isEmpty ? AgentPreset.defaultCommand : command
        }
        set { defaults.set(newValue, forKey: Key.agentCommand) }
    }

    /// Where the agent starts: the folder of the panel unless chosen.
    var agentFolder: AgentFolder {
        get { defaults.string(forKey: Key.agentFolder).flatMap(AgentFolder.init(rawValue:)) ?? .panel }
        set { defaults.set(newValue.rawValue, forKey: Key.agentFolder) }
    }

    /// Files that probably hold secrets are marked in the panels, and a
    /// question comes before they leave this Mac or go into git. On unless
    /// turned off.
    var protectsSecrets: Bool {
        get { defaults.object(forKey: Key.protectsSecrets) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: Key.protectsSecrets)
            // The panels draw their rows again.
            NotificationCenter.default.post(name: Self.formatsDidChange, object: self)
        }
    }

    /// Whether agents may read the panels and show files through the MCP
    /// server (`Bifora --mcp`). Off unless turned on.
    var acceptsAgents: Bool {
        get { defaults.bool(forKey: Key.acceptsAgents) }
        set {
            defaults.set(newValue, forKey: Key.acceptsAgents)
            MCPService.shared.update()
        }
    }

    /// The user's own commands, in the order of their menu.
    var userCommands: [UserCommand] {
        get { UserCommand.decode(defaults.data(forKey: Key.userCommands)) }
        set {
            defaults.set(UserCommand.encode(newValue), forKey: Key.userCommands)
            NotificationCenter.default.post(name: Self.userCommandsDidChange, object: self)
        }
    }

    /// How Copy as Context writes the files: Markdown unless chosen.
    var contextFormat: ContextFormat {
        get { defaults.string(forKey: Key.contextFormat).flatMap(ContextFormat.init(rawValue:)) ?? .markdown }
        set { defaults.set(newValue.rawValue, forKey: Key.contextFormat) }
    }

    private func setRecent(_ value: Any?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        NotificationCenter.default.post(name: Self.recentChangesDidChange, object: self)
    }

    private func setViewer(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: Self.viewerDidChange, object: self)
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
