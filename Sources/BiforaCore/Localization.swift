import Foundation

/// The language of the interface.
///
/// The texts in the code are the Italian ones and double as keys: each
/// language has a `Localizable.strings` in its `.lproj` folder of the app
/// that maps them to its own. A text with no translation shows as written.
public enum Localization {
    /// Languages the app is translated into, as language codes.
    public static let supported = ["en", "it"]
    /// Preference value meaning "follow the system".
    public static let system = "system"

    private static let lock = NSLock()
    private static var table: Bundle?
    private static var current = "it"

    /// The language in use.
    public static var language: String { lock.withLock { current } }

    /// The language to use for a preference ("system", "it", "en") given
    /// the languages the user prefers, most wanted first. Without a match
    /// the interface is in English.
    public static func resolve(preference: String?, preferredLanguages: [String]) -> String {
        if let preference, supported.contains(preference) { return preference }
        for identifier in preferredLanguages {
            let code = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() }
            if let code, supported.contains(code) { return code }
        }
        return "en"
    }

    /// Selects the language, loading its translations from `bundle`.
    /// Called once at launch, before any text is shown.
    public static func use(_ language: String, in bundle: Bundle = .main) {
        let folder = bundle.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
        lock.withLock {
            current = language
            table = folder
        }
    }

    static func translate(_ key: String) -> String {
        guard let table = lock.withLock({ table }) else { return key }
        return table.localizedString(forKey: key, value: key, table: nil)
    }
}

/// The text `key` in the language of the interface. With arguments, the
/// text is a format (`%@`, `%d`; `%1$@` when a language needs another order).
public func L(_ key: String, _ arguments: CVarArg...) -> String {
    let text = Localization.translate(key)
    return arguments.isEmpty ? text : String(format: text, arguments: arguments)
}
