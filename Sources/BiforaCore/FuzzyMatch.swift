import Foundation

/// A path that matches what was typed, and how well.
public struct FuzzyResult: Equatable, Sendable {
    public let path: String
    public let score: Int
    /// The characters of the path that matched the letters typed, as
    /// offsets of `Character`s.
    public let positions: [Int]

    public init(path: String, score: Int, positions: [Int]) {
        self.path = path
        self.score = score
        self.positions = positions
    }
}

/// Matching a few letters against paths, as the quick open of an editor
/// does: the letters must come in order, not next to each other; matches in
/// the file name, at the start of words and in a row count more.
public enum FuzzyMatch {
    /// How `query` matches `path`; nil when it does not. Spaces in the
    /// query are ignored, capitals too.
    public static func match(_ query: String, _ path: String) -> FuzzyResult? {
        let letters = Array(query.lowercased().filter { !$0.isWhitespace })
        guard !letters.isEmpty else { return FuzzyResult(path: path, score: 0, positions: []) }
        let characters = Array(path)
        let lower = characters.map { Character($0.lowercased()) }
        let nameStart = (characters.lastIndex(of: "/").map { $0 + 1 }) ?? 0

        // Within the file name if it can be, else over the whole path.
        if let positions = window(letters, lower, from: nameStart) {
            return FuzzyResult(path: path, score: score(positions, characters, nameStart: nameStart) + 60, positions: positions)
        }
        guard let positions = window(letters, lower, from: 0) else { return nil }
        return FuzzyResult(path: path, score: score(positions, characters, nameStart: nameStart), positions: positions)
    }

    /// Where the letters are, as fzf finds them: forward to the first place
    /// where they all are, then back from its end to the shortest stretch.
    private static func window(_ letters: [Character], _ text: [Character], from start: Int) -> [Int]? {
        var index = start
        var matched = 0
        var end = -1
        while index < text.count {
            if text[index] == letters[matched] {
                matched += 1
                if matched == letters.count {
                    end = index
                    break
                }
            }
            index += 1
        }
        guard end >= 0 else { return nil }
        var positions = [Int](repeating: 0, count: letters.count)
        var letter = letters.count - 1
        index = end
        while letter >= 0, index >= start {
            if text[index] == letters[letter] {
                positions[letter] = index
                letter -= 1
            }
            index -= 1
        }
        return positions
    }

    private static func isBoundary(_ characters: [Character], _ index: Int) -> Bool {
        guard index > 0 else { return true }
        let previous = characters[index - 1]
        if "/_-. ".contains(previous) { return true }
        return previous.isLowercase && characters[index].isUppercase
    }

    private static func score(_ positions: [Int], _ characters: [Character], nameStart: Int) -> Int {
        var score = 0
        var previous = -2
        for position in positions {
            score += 16
            if isBoundary(characters, position) { score += 10 }
            if position == previous + 1 { score += 14 }
            if position == nameStart { score += 12 }
            previous = position
        }
        // A shorter stretch, and a shorter path, are closer to what was meant.
        if let first = positions.first, let last = positions.last {
            score -= (last - first + 1 - positions.count)
        }
        score -= characters.count / 8
        return score
    }

    /// The paths that match, best first, at most `limit` of them.
    public static func rank(_ query: String, _ paths: [String], limit: Int = 100) -> [FuzzyResult] {
        var results = paths.compactMap { match(query, $0) }
        results.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.path.count != b.path.count { return a.path.count < b.path.count }
            return a.path < b.path
        }
        return Array(results.prefix(limit))
    }
}
