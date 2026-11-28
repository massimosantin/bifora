import Foundation

/// Find Files through Spotlight's index: the criteria of the form made
/// into a query for `mdfind`, in a folder or on the whole Mac.
public enum SpotlightSearch {
    public enum QueryError: Error, Equatable, LocalizedError {
        case nothingToFind

        public var errorDescription: String? {
            L("Con Spotlight indica un nome o un testo da cercare.")
        }
    }

    /// A value inside double quotes for a query.
    static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return "$time.iso(\(formatter.string(from: date)))"
    }

    /// The query for the criteria: names (a name without wildcards is
    /// looked for anywhere), the text inside, size and dates.
    public static func query(_ criteria: SearchCriteria) throws -> String {
        var parts: [String] = []
        let names = criteria.name.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !names.isEmpty {
            let clauses = names.map { name -> String in
                let pattern = name.contains("*") || name.contains("?") ? name : "*" + name + "*"
                return "kMDItemFSName == " + quoted(pattern) + "cd"
            }
            parts.append(clauses.count == 1 ? clauses[0] : "(" + clauses.joined(separator: " || ") + ")")
        }
        let text = criteria.text.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty {
            parts.append("kMDItemTextContent == " + quoted("*" + text + "*") + (criteria.caseSensitive ? "" : "cd"))
        }
        guard !parts.isEmpty else { throw QueryError.nothingToFind }
        if let minimum = criteria.minimumSize { parts.append("kMDItemFSSize >= \(minimum)") }
        if let maximum = criteria.maximumSize { parts.append("kMDItemFSSize <= \(maximum)") }
        if let from = criteria.modifiedFrom { parts.append("kMDItemFSContentChangeDate >= " + iso(from)) }
        if let to = criteria.modifiedTo { parts.append("kMDItemFSContentChangeDate <= " + iso(to)) }
        return parts.joined(separator: " && ")
    }

    /// The arguments of `mdfind`: the folder of the criteria, unless the
    /// whole Mac is asked.
    public static func arguments(_ criteria: SearchCriteria, wholeMac: Bool) throws -> [String] {
        (wholeMac ? [] : ["-onlyin", criteria.directory.path]) + [try query(criteria)]
    }

    /// Whether a path found is one the form wants: hidden ones only if
    /// asked; without subfolders, only what is directly in the folder.
    public static func keeps(_ path: String, criteria: SearchCriteria, wholeMac: Bool) -> Bool {
        let components = path.split(separator: "/")
        if !criteria.includeHidden, components.contains(where: { $0.hasPrefix(".") }) { return false }
        if !wholeMac, !criteria.includeSubfolders {
            return (path as NSString).deletingLastPathComponent == criteria.directory.standardizedFileURL.path
        }
        return true
    }
}
