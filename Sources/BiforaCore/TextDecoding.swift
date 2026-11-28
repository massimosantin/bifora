import Foundation

/// How the bytes of a file are read as text in the viewer.
public enum TextEncoding: String, CaseIterable, Sendable {
    case utf8
    case utf16LittleEndian
    case utf16BigEndian
    case windowsLatin1
    case macRoman

    public var stringEncoding: String.Encoding {
        switch self {
        case .utf8: return .utf8
        case .utf16LittleEndian: return .utf16LittleEndian
        case .utf16BigEndian: return .utf16BigEndian
        case .windowsLatin1: return .windowsCP1252
        case .macRoman: return .macOSRoman
        }
    }

    /// The usual name of the encoding, the same in every language.
    public var name: String {
        switch self {
        case .utf8: return "UTF-8"
        case .utf16LittleEndian: return "UTF-16 LE"
        case .utf16BigEndian: return "UTF-16 BE"
        case .windowsLatin1: return "Windows Latin 1"
        case .macRoman: return "Mac Roman"
        }
    }

    /// True when a line ends with a single byte 10, so that lines can be
    /// found in the bytes without decoding them.
    public var hasSingleByteNewline: Bool {
        self != .utf16LittleEndian && self != .utf16BigEndian
    }
}

/// How the lines of a text end.
public enum LineEnding: String, Sendable {
    case lf, crlf, cr, mixed, none

    public var name: String {
        switch self {
        case .lf: return "LF"
        case .crlf: return "CRLF"
        case .cr: return "CR"
        case .mixed: return "LF/CRLF"
        case .none: return ""
        }
    }
}

/// Looks at the first bytes of a file to tell text from binary data and
/// guess the encoding.
public enum TextSniffer {
    /// How many bytes are enough to judge.
    public static let sampleSize = 64 * 1024

    /// The encoding announced by a byte order mark, and its length.
    public static func byteOrderMark(_ data: Data) -> (TextEncoding, Int)? {
        let bytes = [UInt8](data.prefix(3))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { return (.utf8, 3) }
        if bytes.starts(with: [0xFF, 0xFE]) { return (.utf16LittleEndian, 2) }
        if bytes.starts(with: [0xFE, 0xFF]) { return (.utf16BigEndian, 2) }
        return nil
    }

    /// True for bytes that are not text: a NUL byte, or many control
    /// characters. Text in UTF-16 with its byte order mark is text.
    public static func isBinary(_ sample: Data) -> Bool {
        if let (encoding, _) = byteOrderMark(sample), encoding != .utf8 { return false }
        guard !sample.isEmpty else { return false }
        var controls = 0
        for byte in sample {
            if byte == 0 { return true }
            // Tab, line feed, form feed, carriage return and escape (the
            // colours of a log) are at home in text.
            if byte < 0x20, byte != 9, byte != 10, byte != 12, byte != 13, byte != 27 { controls += 1 }
        }
        return controls * 10 > sample.count
    }

    /// The encoding of a text: the one of its byte order mark, UTF-8 when
    /// the bytes are valid UTF-8, Windows Latin 1 otherwise. A sample taken
    /// from a longer file (`isWholeFile` false) may end in half a character.
    public static func encoding(of sample: Data, isWholeFile: Bool = true) -> TextEncoding {
        if let (encoding, _) = byteOrderMark(sample) { return encoding }
        return isValidUTF8(sample, allowingCutEnd: !isWholeFile) ? .utf8 : .windowsLatin1
    }

    /// Whether the bytes are UTF-8. With `allowingCutEnd`, a character cut
    /// in half at the end (a sample taken from a longer file) is accepted.
    public static func isValidUTF8(_ data: Data, allowingCutEnd: Bool = false) -> Bool {
        let bytes = [UInt8](data)
        var index = 0
        while index < bytes.count {
            let lead = bytes[index]
            let length: Int
            switch lead {
            case 0x00...0x7F: length = 1
            case 0xC2...0xDF: length = 2
            case 0xE0...0xEF: length = 3
            case 0xF0...0xF4: length = 4
            default: return false
            }
            if index + length > bytes.count {
                guard allowingCutEnd else { return false }
                return bytes[(index + 1)...].allSatisfy { $0 & 0xC0 == 0x80 }
            }
            for offset in 1..<length where bytes[index + offset] & 0xC0 != 0x80 { return false }
            index += length
        }
        return true
    }

    /// How many bytes at the start of `data` make whole characters: what is
    /// left over waits for the bytes that follow.
    public static func completePrefixLength(_ data: Data, encoding: TextEncoding) -> Int {
        switch encoding {
        case .utf16LittleEndian, .utf16BigEndian:
            return data.count - data.count % 2
        case .windowsLatin1, .macRoman:
            return data.count
        case .utf8:
            let bytes = [UInt8](data.suffix(4))
            // Back from the end to the first byte of the last character.
            for back in 1...max(1, bytes.count) where back <= bytes.count {
                let byte = bytes[bytes.count - back]
                if byte & 0xC0 == 0x80 { continue }
                let length: Int
                switch byte {
                case 0xC0...0xDF: length = 2
                case 0xE0...0xEF: length = 3
                case 0xF0...0xF7: length = 4
                default: length = 1
                }
                return length > back ? data.count - back : data.count
            }
            return data.count
        }
    }

    /// The bytes as text. Bytes that are not valid in the encoding become
    /// replacement characters instead of losing the whole text.
    public static func decode(_ data: Data, as encoding: TextEncoding) -> String {
        var body = data
        if let (mark, length) = byteOrderMark(data), mark == encoding { body = data.dropFirst(length) }
        if let text = String(data: body, encoding: encoding.stringEncoding) { return text }
        switch encoding {
        case .utf8:
            return String(decoding: body, as: UTF8.self)
        case .windowsLatin1:
            // A few bytes have no character in Windows Latin 1.
            return String(data: body, encoding: .isoLatin1) ?? ""
        default:
            return String(decoding: body, as: UTF8.self)
        }
    }

    /// How the lines of a text end.
    public static func lineEnding(of text: String) -> LineEnding {
        var lf = false, crlf = false, cr = false
        let units = Array(text.utf16.prefix(sampleSize))
        var index = 0
        while index < units.count {
            if units[index] == 13 {
                if index + 1 < units.count, units[index + 1] == 10 {
                    crlf = true
                    index += 1
                } else {
                    cr = true
                }
            } else if units[index] == 10 {
                lf = true
            }
            index += 1
        }
        switch (lf, crlf, cr) {
        case (false, false, false): return .none
        case (true, false, false): return .lf
        case (false, true, false): return .crlf
        case (false, false, true): return .cr
        default: return .mixed
        }
    }
}

/// The lines of a text, without what ends them: `\n`, `\r\n` or `\r`.
public enum TextLines {
    public static func split(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        // "\r\n" is a single Character in Swift.
        var lines = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }
            .map(String.init)
        // A text that ends with a newline has no empty last line.
        if lines.count > 1, lines.last == "" { lines.removeLast() }
        return lines
    }
}
