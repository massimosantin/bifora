import Foundation

/// A file that can be shown laid out rather than as it is written.
public enum FormattedKind: Sendable {
    case json, propertyList, markdown

    /// What a file is, by its name and the beginning of its bytes; nil when
    /// it has no form of its own to show.
    public static func of(name: String, sample: Data) -> FormattedKind? {
        if PrettyFormat.isBinaryPropertyList(sample) || name.lowercased().hasSuffix(".plist") { return .propertyList }
        guard !TextSniffer.isBinary(sample) else { return nil }
        let language = SyntaxLanguage.forFile(named: name)
        if language == .markdown { return .markdown }
        let first = sample.first { ![9, 10, 13, 32].contains($0) }
        return language == .json || first == 0x7B || first == 0x5B ? .json : nil
    }
}

/// Data shown in a form easier to read: JSON laid out one value per line,
/// property lists (binary ones too) as XML.
public enum PrettyFormat {
    /// The JSON laid out again, two spaces per level. Keys keep their order
    /// and values are left exactly as written. Nil when the text is not
    /// JSON.
    public static func json(_ text: String) -> String? {
        guard let first = text.first(where: { !$0.isWhitespace }), first == "{" || first == "[",
              let data = text.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil else {
            return nil
        }
        let characters = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView()
        var depth = 0
        var inString = false
        var escaped = false

        func newline() {
            output.append("\n")
            for _ in 0..<(depth * 2) { output.append(" ") }
        }
        func nextSignificant(after index: Int) -> (Int, Unicode.Scalar)? {
            var next = index + 1
            while next < characters.count {
                let scalar = characters[next]
                if !(scalar == " " || scalar == "\n" || scalar == "\r" || scalar == "\t") { return (next, scalar) }
                next += 1
            }
            return nil
        }

        var index = 0
        while index < characters.count {
            let scalar = characters[index]
            if inString {
                output.append(scalar)
                if escaped {
                    escaped = false
                } else if scalar == "\\" {
                    escaped = true
                } else if scalar == "\"" {
                    inString = false
                }
                index += 1
                continue
            }
            switch scalar {
            case "\"":
                inString = true
                output.append(scalar)
            case "{", "[":
                output.append(scalar)
                // An empty object or array stays on one line.
                if let (next, close) = nextSignificant(after: index), close == (scalar == "{" ? "}" : "]") {
                    output.append(close)
                    index = next
                } else {
                    depth += 1
                    newline()
                }
            case "}", "]":
                depth = max(0, depth - 1)
                newline()
                output.append(scalar)
            case ",":
                output.append(scalar)
                newline()
            case ":":
                output.append(":")
                output.append(" ")
            case " ", "\n", "\r", "\t":
                break
            default:
                output.append(scalar)
            }
            index += 1
        }
        return String(output) + "\n"
    }

    /// True for the bytes of a binary property list.
    public static func isBinaryPropertyList(_ data: Data) -> Bool {
        data.starts(with: Array("bplist".utf8))
    }

    /// A property list, binary or XML, as XML text. Nil when the bytes are
    /// not a property list.
    public static func propertyList(_ data: Data) -> String? {
        // The old text format would take almost any word for a list.
        let head = String(decoding: data.prefix(256), as: UTF8.self)
        guard isBinaryPropertyList(data) || head.contains("<plist") || head.contains("<?xml") else { return nil }
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let xml = try? PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0) else {
            return nil
        }
        return String(data: xml, encoding: .utf8)
    }
}

/// Bytes as rows of hexadecimal numbers, as in a hex editor.
public enum HexDump {
    public static let bytesPerRow = 16

    /// How many digits the offsets need for a file of this size: eight at
    /// least.
    public static func offsetDigits(forSize size: Int64) -> Int {
        max(8, String(max(0, size - 1), radix: 16).count)
    }

    /// One row: its offset, the bytes in hexadecimal (a wider gap after the
    /// eighth) and the bytes as characters, a dot for those that are not
    /// printable.
    public static func row(_ bytes: [UInt8], offset: Int64, offsetDigits: Int) -> (offset: String, hex: String, text: String) {
        let digits = String(offset, radix: 16, uppercase: true)
        let offsetText = String(repeating: "0", count: max(0, offsetDigits - digits.count)) + digits
        var hex = ""
        var text = ""
        for position in 0..<bytesPerRow {
            if position == 8 { hex += " " }
            if position < bytes.count {
                let byte = bytes[position]
                hex += (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true)
                text.append(byte >= 32 && byte < 127 ? Character(Unicode.Scalar(byte)) : ".")
            } else {
                hex += "  "
            }
            if position < bytesPerRow - 1 { hex += " " }
        }
        return (offsetText, hex, text)
    }
}
