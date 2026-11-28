import Foundation

/// One row of two files shown side by side: a line of each, or a line of
/// one facing a gap in the other.
public struct DiffRow: Equatable, Sendable {
    public enum Kind: Sendable {
        /// The same line on both sides.
        case same
        /// A line of the left file replaced by a line of the right one.
        case changed
        /// A line only the right file has.
        case added
        /// A line only the left file has.
        case removed
    }

    public let kind: Kind
    /// Index of the line in the left file; nil for a gap.
    public let left: Int?
    /// Index of the line in the right file; nil for a gap.
    public let right: Int?

    public init(_ kind: Kind, left: Int?, right: Int?) {
        self.kind = kind
        self.left = left
        self.right = right
    }
}

/// The lines of two texts lined up, with what differs between them.
public struct LineDiff: Equatable, Sendable {
    public let rows: [DiffRow]

    /// The runs of rows that differ, to go from one to the next.
    public var blocks: [Range<Int>] {
        var blocks: [Range<Int>] = []
        var start: Int?
        for (index, row) in rows.enumerated() {
            if row.kind == .same {
                if let open = start { blocks.append(open..<index) }
                start = nil
            } else if start == nil {
                start = index
            }
        }
        if let open = start { blocks.append(open..<rows.count) }
        return blocks
    }

    public var isIdentical: Bool { rows.allSatisfy { $0.kind == .same } }

    /// How many lines changed, were added and were removed.
    public var counts: (changed: Int, added: Int, removed: Int) {
        var counts = (changed: 0, added: 0, removed: 0)
        for row in rows {
            switch row.kind {
            case .changed: counts.changed += 1
            case .added: counts.added += 1
            case .removed: counts.removed += 1
            case .same: break
            }
        }
        return counts
    }

    /// Lines up `left` and `right`. With `ignoringWhitespace`, lines that
    /// differ only in spaces and tabs count as the same.
    public static func compare(_ left: [String], _ right: [String], ignoringWhitespace: Bool = false) -> LineDiff {
        func key(_ line: String) -> String {
            guard ignoringWhitespace else { return line }
            return line.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        }
        // Lines as numbers: comparing numbers is what the algorithm does
        // most, and equal lines get equal numbers.
        var numbers: [String: Int] = [:]
        func number(_ line: String) -> Int {
            let line = key(line)
            if let known = numbers[line] { return known }
            let new = numbers.count
            numbers[line] = new
            return new
        }
        let a = left.map(number)
        let b = right.map(number)

        // What both start and end with needs no search.
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
              a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        let middleA = Array(a[prefix..<(a.count - suffix)])
        let middleB = Array(b[prefix..<(b.count - suffix)])

        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in middleB.difference(from: middleA) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset + prefix)
            case .insert(let offset, _, _): inserted.insert(offset + prefix)
            }
        }

        var rows: [DiffRow] = []
        rows.reserveCapacity(max(a.count, b.count))
        var i = 0, j = 0
        while i < a.count || j < b.count {
            var removedRun = 0
            while i + removedRun < a.count, removed.contains(i + removedRun) { removedRun += 1 }
            var insertedRun = 0
            while j + insertedRun < b.count, inserted.contains(j + insertedRun) { insertedRun += 1 }
            if removedRun == 0 && insertedRun == 0 {
                guard i < a.count, j < b.count else { break }
                rows.append(DiffRow(.same, left: i, right: j))
                i += 1
                j += 1
                continue
            }
            // Lines taken out facing lines put in are changed lines.
            let paired = min(removedRun, insertedRun)
            for k in 0..<paired { rows.append(DiffRow(.changed, left: i + k, right: j + k)) }
            for k in paired..<removedRun { rows.append(DiffRow(.removed, left: i + k, right: nil)) }
            for k in paired..<insertedRun { rows.append(DiffRow(.added, left: nil, right: j + k)) }
            i += removedRun
            j += insertedRun
        }
        return LineDiff(rows: rows)
    }

    /// The part of two changed lines that differs: what is left once the
    /// characters they start and end with in common are set aside. In
    /// UTF-16 units, as the text system counts.
    public static func changedRanges(_ left: String, _ right: String) -> (left: NSRange, right: NSRange) {
        let a = Array(left.utf16), b = Array(right.utf16)
        var start = 0
        while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
        var end = 0
        while end < a.count - start, end < b.count - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        return (NSRange(location: start, length: a.count - start - end),
                NSRange(location: start, length: b.count - start - end))
    }
}

/// Compares two files byte by byte.
public enum FileBytes {
    /// The offset of the first byte that differs; nil when the files are
    /// the same. A file that is the start of the other differs where it ends.
    public static func firstDifference(_ a: URL, _ b: URL, shouldStop: () -> Bool = { false }) throws -> Int64? {
        let first = try FileHandle(forReadingFrom: a)
        let second = try FileHandle(forReadingFrom: b)
        defer {
            try? first.close()
            try? second.close()
        }
        var offset: Int64 = 0
        while !shouldStop() {
            let x = try first.read(upToCount: 1 << 20) ?? Data()
            let y = try second.read(upToCount: 1 << 20) ?? Data()
            if x.isEmpty && y.isEmpty { return nil }
            if x != y {
                let common = zip(x, y).prefix { $0 == $1 }.count
                return offset + Int64(common)
            }
            offset += Int64(x.count)
        }
        return nil
    }
}
