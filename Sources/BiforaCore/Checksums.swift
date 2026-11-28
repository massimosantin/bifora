import CryptoKit
import Foundation

/// The checksums Bifora computes.
public enum ChecksumAlgorithm: String, CaseIterable, Sendable {
    case md5, sha1, sha256, sha512

    public var name: String {
        switch self {
        case .md5: return "MD5"
        case .sha1: return "SHA-1"
        case .sha256: return "SHA-256"
        case .sha512: return "SHA-512"
        }
    }

    /// The extension of a file of checksums of this kind.
    public var fileExtension: String { rawValue }

    /// How many hexadecimal digits the checksum has.
    public var length: Int {
        switch self {
        case .md5: return 32
        case .sha1: return 40
        case .sha256: return 64
        case .sha512: return 128
        }
    }

    /// The algorithm of a checksum, from its length.
    public static func of(_ hash: String) -> ChecksumAlgorithm? {
        allCases.first { $0.length == hash.count }
    }
}

/// Checksums of a file: all algorithms in one reading.
public enum Checksum {
    /// The checksums of `url`, in lowercase hexadecimal. `progress` gets
    /// the bytes read so far; `shouldStop` is asked between pieces and
    /// stops with `CancellationError`.
    public static func compute(
        _ url: URL, progress: (Int64) -> Void = { _ in }, shouldStop: () -> Bool = { false }
    ) throws -> [ChecksumAlgorithm: String] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var md5 = Insecure.MD5()
        var sha1 = Insecure.SHA1()
        var sha256 = SHA256()
        var sha512 = SHA512()
        var read: Int64 = 0
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            if shouldStop() { throw CancellationError() }
            md5.update(data: chunk)
            sha1.update(data: chunk)
            sha256.update(data: chunk)
            sha512.update(data: chunk)
            read += Int64(chunk.count)
            progress(read)
        }
        func hex<D: Digest>(_ digest: D) -> String { digest.map { String(format: "%02x", $0) }.joined() }
        return [
            .md5: hex(md5.finalize()), .sha1: hex(sha1.finalize()),
            .sha256: hex(sha256.finalize()), .sha512: hex(sha512.finalize()),
        ]
    }

    /// The same checksum, written with any capitals and spaces.
    public static func matches(_ a: String, _ b: String) -> Bool {
        func clean(_ text: String) -> String { text.filter { !$0.isWhitespace }.lowercased() }
        let left = clean(a)
        return !left.isEmpty && left == clean(b)
    }
}

/// Files listing checksums, as `shasum` and `md5sum` write them.
public enum ChecksumFile {
    public struct Line: Equatable, Sendable {
        public let hash: String
        public let name: String
        public let algorithm: ChecksumAlgorithm?
    }

    /// True for a name that is usually a file of checksums.
    public static func isChecksumFile(named name: String) -> Bool {
        let lower = name.lowercased()
        let ext = (lower as NSString).pathExtension
        return ChecksumAlgorithm.allCases.contains { $0.fileExtension == ext }
            || lower.contains("sums") || lower.hasPrefix("checksum")
    }

    /// The lines of such a file: `<hash>  <name>` (with `*` before the name
    /// for binary mode) or `SHA256 (<name>) = <hash>`. Other lines are
    /// left out.
    public static func parse(_ text: String) -> [Line] {
        TextLines.split(text).compactMap { raw -> Line? in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            // BSD: ALGO (name) = hash
            if let open = line.firstIndex(of: "("), let close = line.range(of: ") = ", options: .backwards) {
                let label = line[..<open].trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "-", with: "")
                let name = String(line[line.index(after: open)..<close.lowerBound])
                let hash = String(line[close.upperBound...]).trimmingCharacters(in: .whitespaces).lowercased()
                guard isHex(hash) else { return nil }
                let algorithm = ChecksumAlgorithm(rawValue: label) ?? ChecksumAlgorithm.of(hash)
                return Line(hash: hash, name: name, algorithm: algorithm)
            }
            // GNU: hash  name, or hash *name
            guard let space = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else { return nil }
            let hash = String(line[..<space]).lowercased()
            var name = line[space...].drop { $0 == " " || $0 == "\t" }
            if name.first == "*" { name = name.dropFirst() }
            guard isHex(hash), !name.isEmpty else { return nil }
            return Line(hash: hash, name: String(name), algorithm: ChecksumAlgorithm.of(hash))
        }
    }

    private static func isHex(_ text: String) -> Bool {
        !text.isEmpty && ChecksumAlgorithm.of(text) != nil && text.allSatisfy(\.isHexDigit)
    }

    /// The text of a file of checksums, as `shasum` writes it.
    public static func text(_ entries: [(name: String, hash: String)]) -> String {
        entries.map { "\($0.hash)  \($0.name)\n" }.joined()
    }
}

/// Small changes developers make to files.
public enum FileUtilities {
    /// The permissions with the executable bits added where the reading
    /// ones are (`rw-r--r--` becomes `rwxr-xr-x`), or all taken away.
    public static func executableMode(_ mode: Int, executable: Bool) -> Int {
        if executable {
            var result = mode
            for (read, execute) in [(0o400, 0o100), (0o040, 0o010), (0o004, 0o001)] where mode & read != 0 {
                result |= execute
            }
            return result
        }
        return mode & ~0o111
    }

    public static func isExecutable(_ mode: Int) -> Bool { mode & 0o100 != 0 }

    /// Makes the files executable, or not executable when all of them
    /// already are. Returns whether they became executable.
    @discardableResult
    public static func toggleExecutable(_ urls: [URL], fileManager: FileManager = .default) throws -> Bool {
        let modes = try urls.map { url -> Int in
            (try fileManager.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
        }
        let makeExecutable = !modes.allSatisfy(isExecutable)
        for (url, mode) in zip(urls, modes) {
            try fileManager.setAttributes(
                [.posixPermissions: NSNumber(value: executableMode(mode, executable: makeExecutable))], ofItemAtPath: url.path)
        }
        return makeExecutable
    }

    /// The path of `target` seen from `directory`, for a relative link:
    /// `../lib/a.txt`.
    public static func relativePath(to target: URL, from directory: URL) -> String {
        let to = target.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let from = directory.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        var common = 0
        while common < to.count, common < from.count, to[common] == from[common] { common += 1 }
        let up = Array(repeating: "..", count: from.count - common)
        let parts = up + to[common...]
        return parts.isEmpty ? "." : parts.joined(separator: "/")
    }
}
