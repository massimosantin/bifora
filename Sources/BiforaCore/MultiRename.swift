import Foundation

/// A file or folder to rename.
public struct RenameEntry: Equatable, Sendable {
    public let url: URL
    public let modified: Date?

    public init(url: URL, modified: Date? = nil) {
        self.url = url
        self.modified = modified
    }

    public var name: String { url.lastPathComponent }
    var directory: URL { url.deletingLastPathComponent() }
}

/// How the letters of the new names are changed.
public enum RenameCase: String, CaseIterable, Sendable {
    case unchanged, lower, upper
    /// The first letter in capitals, the others small.
    case firstUpper
    /// The first letter of each word in capitals.
    case words
}

/// What makes the new names.
public struct RenameOptions: Equatable, Sendable {
    /// The name before the extension, with placeholders: `[N]` the old
    /// name, `[N2-5]` its letters 2 to 5, `[N3]` the third, `[N3-]` from the
    /// third on, `[E]` the old extension, `[C]` the counter, `[P]` the
    /// folder the file is in, `[Y]` `[M]` `[D]` `[h]` `[m]` `[s]` the date
    /// it was modified.
    public var nameMask = "[N]"
    /// The extension, with the same placeholders; empty for none.
    public var extensionMask = "[E]"
    /// Text to look for in the new name, and what replaces it.
    public var search = ""
    public var replacement = ""
    /// `search` is a regular expression, and `$1` in the replacement
    /// stands for its first group.
    public var usesRegularExpression = false
    public var matchesCase = false
    public var letterCase = RenameCase.unchanged
    public var counterStart = 1
    public var counterStep = 1
    /// The counter is written with at least this many digits.
    public var counterDigits = 1

    public init() {}
}

/// One row of what a multi-rename will do.
public struct RenamePlanItem: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        /// The name stays as it is.
        case unchanged
        case rename
        /// Two files of the folder would get this name.
        case duplicate
        /// A file not being renamed already has this name.
        case exists
        /// Not a name a file can have: empty, `.`, `..`, or with `/`.
        case invalid
    }

    public let entry: RenameEntry
    public let newName: String
    public let status: Status

    public var isConflict: Bool { status == .duplicate || status == .exists || status == .invalid }
}

/// The result of a renaming, one per file asked for.
public struct RenameOutcome: Equatable, Sendable {
    public let from: URL
    /// Where the file is now; nil when it could not be renamed.
    public let to: URL?
    public let error: String?
}

/// Renaming many files at once, as Total Commander's Multi-Rename Tool:
/// masks for the name and the extension, search and replace (also with
/// regular expressions), capitals, a counter.
public enum MultiRename {
    /// The new names of `entries`, in their order, and what stands in the
    /// way of each. `regexError` says why a regular expression is not one;
    /// the names are then made without the replacement.
    public static func plan(
        _ entries: [RenameEntry], options: RenameOptions, fileManager: FileManager = .default
    ) -> (items: [RenamePlanItem], regexError: String?) {
        var regex: NSRegularExpression?
        var regexError: String?
        if options.usesRegularExpression, !options.search.isEmpty {
            do {
                regex = try NSRegularExpression(
                    pattern: options.search, options: options.matchesCase ? [] : [.caseInsensitive])
            } catch {
                regexError = error.localizedDescription
            }
        }
        let names = entries.enumerated().map { index, entry in
            newName(for: entry, index: index, options: options, regex: regex, skipReplace: regexError != nil)
        }

        // Names compared without regard to capitals, as the file system does.
        var taken: [String: Int] = [:]
        for (entry, name) in zip(entries, names) {
            taken[key(entry.directory, name), default: 0] += 1
        }
        let renamedAway = Set(entries.map { key($0.directory, $0.name) })
        let items = zip(entries, names).map { entry, name -> RenamePlanItem in
            let status: RenamePlanItem.Status
            if name.isEmpty || name == "." || name == ".." || name.contains("/") || name.contains("\0") {
                status = .invalid
            } else if taken[key(entry.directory, name), default: 0] > 1 {
                status = .duplicate
            } else if name == entry.name {
                status = .unchanged
            } else if name.lowercased() != entry.name.lowercased(),
                      fileManager.fileExists(atPath: entry.directory.appendingPathComponent(name).path),
                      !renamedAway.contains(key(entry.directory, name)) {
                status = .exists
            } else {
                status = .rename
            }
            return RenamePlanItem(entry: entry, newName: name, status: status)
        }
        return (items, regexError)
    }

    private static func key(_ directory: URL, _ name: String) -> String {
        directory.standardizedFileURL.path + "/" + name.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// The new name of one entry, the `index`-th of the list.
    static func newName(
        for entry: RenameEntry, index: Int, options: RenameOptions, regex: NSRegularExpression?, skipReplace: Bool = false
    ) -> String {
        let old = entry.name as NSString
        let base = old.deletingPathExtension
        let ext = old.pathExtension
        let counter = options.counterStart + index * options.counterStep
        var digits = String(abs(counter))
        if digits.count < options.counterDigits {
            digits = String(repeating: "0", count: options.counterDigits - digits.count) + digits
        }
        let values = Placeholders(
            base: base, ext: ext, counter: (counter < 0 ? "-" : "") + digits,
            parent: entry.directory.lastPathComponent, date: entry.modified)
        let newBase = values.render(options.nameMask)
        let newExt = values.render(options.extensionMask)
        var name = newExt.isEmpty ? newBase : newBase + "." + newExt

        if !options.search.isEmpty, !skipReplace {
            if let regex {
                name = regex.stringByReplacingMatches(
                    in: name, range: NSRange(name.startIndex..., in: name), withTemplate: options.replacement)
            } else if !options.usesRegularExpression {
                name = name.replacingOccurrences(
                    of: options.search, with: options.replacement,
                    options: options.matchesCase ? [] : [.caseInsensitive])
            }
        }

        switch options.letterCase {
        case .unchanged: break
        case .lower: name = name.lowercased()
        case .upper: name = name.uppercased()
        case .firstUpper: name = name.prefix(1).uppercased() + name.dropFirst().lowercased()
        case .words: name = name.capitalized
        }
        return name
    }

    /// Renames the files of the plan that change. Each goes first to a
    /// temporary name in its folder, then to the new one: names swapped
    /// between two files (`a` to `b` and `b` to `a`) work. A file that
    /// cannot get its new name goes back to its old one.
    public static func apply(_ items: [RenamePlanItem], fileManager: FileManager = .default) -> [RenameOutcome] {
        let moves = items.filter { $0.status == .rename }
        var parked: [(item: RenamePlanItem, temporary: URL)] = []
        var outcomes: [RenameOutcome] = []
        for (index, item) in moves.enumerated() {
            let temporary = item.entry.directory.appendingPathComponent(".bifora-rename-\(UUID().uuidString)-\(index)")
            do {
                try fileManager.moveItem(at: item.entry.url, to: temporary)
                parked.append((item, temporary))
            } catch {
                outcomes.append(RenameOutcome(from: item.entry.url, to: nil, error: error.localizedDescription))
            }
        }
        for (item, temporary) in parked {
            let target = item.entry.directory.appendingPathComponent(item.newName)
            do {
                try fileManager.moveItem(at: temporary, to: target)
                outcomes.append(RenameOutcome(from: item.entry.url, to: target, error: nil))
            } catch {
                // Back where it was, so that nothing is left with a strange name.
                try? fileManager.moveItem(at: temporary, to: item.entry.url)
                outcomes.append(RenameOutcome(from: item.entry.url, to: nil, error: error.localizedDescription))
            }
        }
        return outcomes
    }

    /// The plan that gives back the old names to what `outcomes` renamed.
    public static func undoPlan(_ outcomes: [RenameOutcome]) -> [RenamePlanItem] {
        outcomes.compactMap { outcome in
            guard let to = outcome.to else { return nil }
            return RenamePlanItem(entry: RenameEntry(url: to), newName: outcome.from.lastPathComponent, status: .rename)
        }
    }
}

/// The values the placeholders of a mask stand for.
private struct Placeholders {
    let base: String
    let ext: String
    let counter: String
    let parent: String
    let date: Date?

    func render(_ mask: String) -> String {
        var result = ""
        var rest = Substring(mask)
        while let open = rest.firstIndex(of: "[") {
            result += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "]") else {
                result += rest[open...]
                return result
            }
            let token = String(rest[rest.index(after: open)..<close])
            result += value(of: token) ?? "[\(token)]"
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }

    private func value(of token: String) -> String? {
        switch token {
        case "N": return base
        case "E": return ext
        case "C": return counter
        case "P": return parent
        case "Y", "M", "D", "h", "m", "s":
            guard let date else { return "" }
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            let number: Int
            switch token {
            case "Y": return String(format: "%04d", parts.year ?? 0)
            case "M": number = parts.month ?? 0
            case "D": number = parts.day ?? 0
            case "h": number = parts.hour ?? 0
            case "m": number = parts.minute ?? 0
            default: number = parts.second ?? 0
            }
            return String(format: "%02d", number)
        default:
            break
        }
        // [N2-5], [N3], [N3-]: letters of the name, counted from 1.
        guard token.first == "N" || token.first == "E" else { return nil }
        let source = token.first == "N" ? base : ext
        let range = token.dropFirst()
        let bounds = range.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = bounds.first.flatMap({ Int($0) }), first >= 1 else { return nil }
        let characters = Array(source)
        let last: Int
        if bounds.count == 1 {
            last = first
        } else if bounds[1].isEmpty {
            last = characters.count
        } else if let value = Int(bounds[1]), value >= first {
            last = value
        } else {
            return nil
        }
        guard first <= characters.count else { return "" }
        return String(characters[(first - 1)..<min(last, characters.count)])
    }
}
