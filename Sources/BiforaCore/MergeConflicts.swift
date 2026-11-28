import Foundation

/// A file left in conflict by a merge, read from the markers git writes in
/// it: the text both sides agree on, and the places where they differ.
public struct ConflictedFile: Equatable, Sendable {
    /// One place where the two sides differ.
    public struct Conflict: Equatable, Sendable {
        /// The lines of the branch checked out ("ours"), of the other one
        /// ("theirs"), and of the common ancestor when git wrote it (diff3).
        public let ours: [String]
        public let theirs: [String]
        public let base: [String]?
        /// The names after the markers: `HEAD`, the other branch.
        public let oursLabel: String
        public let theirsLabel: String
    }

    public enum Part: Equatable, Sendable {
        case common([String])
        case conflict(Int)
    }

    /// How a conflict is resolved.
    public enum Choice: Equatable, Sendable {
        case ours, theirs, oursThenTheirs, theirsThenOurs
    }

    public let parts: [Part]
    public let conflicts: [Conflict]
    /// The line ending of the file, kept in the result.
    public let lineEnding: String
    public let endsWithNewline: Bool

    /// Nil when the text has no complete conflict markers.
    public init?(_ text: String) {
        lineEnding = text.contains("\r\n") ? "\r\n" : "\n"
        endsWithNewline = text.hasSuffix("\n")
        var lines = text.components(separatedBy: lineEnding)
        if endsWithNewline { lines.removeLast() }
        var parts: [Part] = []
        var conflicts: [Conflict] = []
        var common: [String] = []
        var index = 0
        func label(_ line: String, _ marker: String) -> String {
            line.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
        }
        while index < lines.count {
            let line = lines[index]
            guard line.hasPrefix("<<<<<<<") else {
                common.append(line)
                index += 1
                continue
            }
            // A conflict: ours, maybe the base, theirs.
            var ours: [String] = [], base: [String]? = nil, theirs: [String] = []
            var section = 0
            var theirsLabel = ""
            var cursor = index + 1
            var closed = false
            while cursor < lines.count {
                let inner = lines[cursor]
                if inner.hasPrefix("|||||||"), section == 0 {
                    section = 1
                    base = []
                } else if inner.hasPrefix("======="), section < 2, inner.trimmingCharacters(in: .whitespaces) == "=======" {
                    section = 2
                } else if inner.hasPrefix(">>>>>>>"), section == 2 {
                    theirsLabel = label(inner, ">>>>>>>")
                    closed = true
                    break
                } else {
                    switch section {
                    case 0: ours.append(inner)
                    case 1: base?.append(inner)
                    default: theirs.append(inner)
                    }
                }
                cursor += 1
            }
            guard closed else { return nil }
            if !common.isEmpty {
                parts.append(.common(common))
                common = []
            }
            parts.append(.conflict(conflicts.count))
            conflicts.append(Conflict(ours: ours, theirs: theirs, base: base,
                                      oursLabel: label(line, "<<<<<<<"), theirsLabel: theirsLabel))
            index = cursor + 1
        }
        if !common.isEmpty { parts.append(.common(common)) }
        guard !conflicts.isEmpty else { return nil }
        self.parts = parts
        self.conflicts = conflicts
    }

    /// The lines a conflict becomes with a choice.
    public static func lines(of conflict: Conflict, _ choice: Choice) -> [String] {
        switch choice {
        case .ours: return conflict.ours
        case .theirs: return conflict.theirs
        case .oursThenTheirs: return conflict.ours + conflict.theirs
        case .theirsThenOurs: return conflict.theirs + conflict.ours
        }
    }

    /// The file with the conflicts chosen so far resolved; a conflict not
    /// chosen keeps its markers.
    public func resolved(_ choices: [Int: Choice]) -> String {
        var lines: [String] = []
        for part in parts {
            switch part {
            case .common(let common):
                lines += common
            case .conflict(let index):
                let conflict = conflicts[index]
                if let choice = choices[index] {
                    lines += Self.lines(of: conflict, choice)
                } else {
                    lines.append("<<<<<<< " + conflict.oursLabel)
                    lines += conflict.ours
                    lines.append("=======")
                    lines += conflict.theirs
                    lines.append(">>>>>>> " + conflict.theirsLabel)
                }
            }
        }
        return lines.joined(separator: lineEnding) + (endsWithNewline ? lineEnding : "")
    }
}
