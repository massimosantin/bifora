import Foundation

/// Where every line of a file starts, found in its bytes a piece at a time:
/// a file of any size can then be shown one line at a time, without
/// reading it all. Lines end with the byte 10 (`\n`), so the encoding must
/// be one where that byte is always a newline (UTF-8, the Latin ones).
public struct LineIndex: Equatable, Sendable {
    /// Offset of the first byte of each line. The first line starts at 0.
    public private(set) var starts: [Int64] = [0]
    /// How many bytes have been looked at.
    public private(set) var length: Int64 = 0

    public init() {}

    /// Reads `bytes`, which follow those read so far.
    public mutating func add(_ bytes: Data) {
        let base = length
        bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let start = raw.baseAddress else { return }
            var position = 0
            let count = raw.count
            while position < count,
                  let found = memchr(start + position, 10, count - position) {
                let index = start.distance(to: found)
                starts.append(base + Int64(index) + 1)
                position = index + 1
            }
        }
        length += Int64(bytes.count)
    }

    /// The number of lines. A file that ends with a newline has no empty
    /// line after it; an empty file has none.
    public var lineCount: Int {
        guard length > 0 else { return 0 }
        return starts.last == length ? starts.count - 1 : starts.count
    }

    /// The bytes of a line, without the `\n` or `\r\n` that ends it.
    public func range(ofLine line: Int) -> Range<Int64> {
        let start = starts[line]
        let end = line + 1 < starts.count ? starts[line + 1] - 1 : length
        return start..<max(start, end)
    }

    /// The line a byte belongs to.
    public func line(containing offset: Int64) -> Int {
        // The last start at or before the offset.
        var low = 0, high = starts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= offset { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// Indexes a whole file, a megabyte at a time. `shouldStop` is asked
    /// between pieces; when it says yes, what was read so far is returned.
    public static func build(for url: URL, shouldStop: () -> Bool = { false }) throws -> LineIndex {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var index = LineIndex()
        while !shouldStop(), let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            index.add(chunk)
        }
        return index
    }
}

/// The text of a line, from its bytes: without a final `\r`, and with tabs
/// left as they are.
public func lineText(_ bytes: Data, encoding: TextEncoding) -> String {
    var body = bytes
    if body.last == 13 { body = body.dropLast() }
    return TextSniffer.decode(body, as: encoding)
}
