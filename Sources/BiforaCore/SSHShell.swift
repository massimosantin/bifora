import Foundation

/// The scripts sent to a server that has no SFTP, only a shell. They are
/// for `sh`, as POSIX writes it, so that bash, dash, zsh and BusyBox all
/// run them; the server needs `ls`, `cat`, `mkdir`, `mv` and `rm`.
///
/// The login shell of the user (which may be fish or csh) only ever reads
/// fixed commands: the scripts, and every name in them, reach `sh` as what
/// it is given to read.
public enum ShellScript {
    /// What ssh runs for a script: `sh` reading it from its input.
    static let command = "sh -s"
    static let probeAnswer = "BIFORA-SHELL-OK"
    /// Whether there is an `sh` to talk to.
    static let probeCommand = "sh -c 'echo " + probeAnswer + "'"

    /// Written before what a script answers: whatever the files of the
    /// login shell print on starting comes before it and is left out.
    static let marker = "\u{1}BIFORA-DATA\u{1}"
    private static let printMarker = #"printf '\001BIFORA-DATA\001'"#

    /// `text` between single quotes, as sh reads it whatever it holds.
    public static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    private static func words(_ paths: [String]) -> String {
        paths.map(quote).joined(separator: " ")
    }

    /// Every script: English messages, dates in UTC (read back as such, so
    /// they are right whatever the zone of the server), then the marker.
    static func script(_ body: String) -> String {
        "LC_ALL=C; export LC_ALL; TZ=UTC0; export TZ\n" + printMarker + "\n" + body + "\n"
    }

    public static func list(_ path: String) -> String { script("exec ls -lan -- " + quote(path)) }
    /// Folders that cannot be read make it end with 1; the rest is there.
    public static func tree(_ root: String) -> String { script("exec ls -lanR -- " + quote(root)) }
    /// The file or folder itself, links followed.
    public static func facts(_ path: String) -> String { script("exec ls -lndL -- " + quote(path)) }
    public static let home = script("pwd")
    public static func makeDirectory(_ path: String) -> String { script("exec mkdir -- " + quote(path)) }
    public static func makeFolders(_ paths: [String]) -> String { script("exec mkdir -p -- " + words(paths)) }
    /// Ends with 3, having done nothing, when the new name is taken: mv
    /// would put it inside a folder of that name.
    public static func rename(_ from: String, _ to: String) -> String {
        script("if [ -e \(quote(to)) ] || [ -h \(quote(to)) ]; then exit 3; fi\nexec mv -- \(quote(from)) \(quote(to))")
    }
    public static func remove(_ path: String) -> String { script("exec rm -rf -- " + quote(path)) }
    public static func removeFiles(_ paths: [String]) -> String { script("exec rm -f -- " + words(paths)) }
    /// Folders that still hold something stay, with no error.
    public static func removeFolders(_ paths: [String]) -> String { script("rmdir -- " + words(paths) + " 2>/dev/null\nexit 0") }

    /// A file's bytes, after the marker and one letter: `x` when it can
    /// be run, `-` when not.
    public static func download(_ path: String) -> String {
        script("if [ -x \(quote(path)) ]; then printf x; else printf -; fi\nexec cat -- \(quote(path))")
    }

    /// What ssh runs for an upload: it reads three lines (the path, the
    /// permissions in octal, the date as `touch -t` takes it, in UTC) and
    /// then the bytes of the file, to the end.
    static let uploadCommand = "sh -c '"
        + #"IFS= read -r p || exit 1; IFS= read -r m; IFS= read -r t; "#
        + #"cat > "$p" || exit 1; chmod "$m" "$p" 2>/dev/null; TZ=UTC0 touch -t "$t" "$p" 2>/dev/null; exit 0"#
        + "'"

    /// The lines an upload begins with; nil for a path with a line break,
    /// which they cannot carry.
    public static func uploadHeader(path: String, permissions: Int, modified: Date?) -> String? {
        guard !path.contains("\n"), !path.contains("\r") else { return nil }
        let date = modified.map { stamp.string(from: $0) } ?? ""
        return path + "\n" + String(permissions & 0o7777, radix: 8) + "\n" + date + "\n"
    }

    /// A date as `touch -t` takes it, in UTC.
    public static func touchStamp(_ date: Date) -> String { stamp.string(from: date) }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMddHHmm.ss"
        return formatter
    }()

    /// The dates of the listings, which are in UTC.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// What a script wrote after the marker; all of it when there is none.
    public static func answer(_ output: String) -> String {
        guard let range = output.range(of: marker) else { return output }
        return String(output[range.upperBound...])
    }

    /// Reads the bytes of a download as they come: what is before the
    /// marker is dropped, the letter after it kept apart.
    public struct DownloadReader {
        private var pending = Data()
        private let marker = Data(ShellScript.marker.utf8)
        public private(set) var foundMarker = false
        public private(set) var executable = false
        private var started = false

        public init() {}

        /// The bytes of the file in `chunk`.
        public mutating func take(_ chunk: Data) -> Data {
            if started { return chunk }
            pending.append(chunk)
            if !foundMarker {
                guard let range = pending.range(of: marker) else {
                    // The marker may be split between two chunks.
                    if pending.count >= marker.count { pending = Data(pending.suffix(marker.count - 1)) }
                    return Data()
                }
                foundMarker = true
                pending = Data(pending[range.upperBound...])
            }
            guard let letter = pending.first else { return Data() }
            executable = letter == UInt8(ascii: "x")
            started = true
            let rest = Data(pending.dropFirst())
            pending = Data()
            return rest
        }
    }
}

/// The files of a server that has no SFTP, through its shell: what
/// `SFTPConnection` does when `transport` is `.shell`.
extension SFTPConnection {
    private static let progressStep: Int64 = 1 << 20

    /// Runs a script with sh on the server; what it wrote after the marker.
    @discardableResult
    func shell(_ script: String, accepting: (Int32) -> Bool = { $0 == 0 }) throws -> String {
        let result = try run("/usr/bin/ssh", shellArguments(ShellScript.command), input: Data(script.utf8), timeout: timeout)
        guard accepting(result.status) else { throw SFTPError.failed(Self.reason(result.errors)) }
        return ShellScript.answer(result.output)
    }

    func shellList(_ path: String) throws -> [RemoteEntry] {
        DockerListing.parse(try shell(ShellScript.list(path)), calendar: ShellScript.calendar)
    }

    func shellHome() throws -> String {
        let folder = try shell(ShellScript.home).trimmingCharacters(in: .whitespacesAndNewlines)
        return folder.hasPrefix("/") ? folder : "/"
    }

    func shellTree(_ root: String) throws -> [RemoteTreeEntry] {
        DockerListing.tree(try shell(ShellScript.tree(root), accepting: { $0 <= 1 }), root: root, calendar: ShellScript.calendar)
    }

    func shellPerform(_ steps: [TransferStep], onProgress: @escaping (TransferStep, Double) -> Void) throws {
        for step in steps where step.kind == .makeLocalFolder {
            try FileManager.default.createDirectory(atPath: step.target, withIntermediateDirectories: true)
        }
        let folders = steps.filter { $0.kind == .makeRemoteFolder }.map(\.target)
        for chunk in stride(from: 0, to: folders.count, by: 200) {
            try shell(ShellScript.makeFolders(Array(folders[chunk..<min(chunk + 200, folders.count)])))
        }
        let copies = steps.filter(\.copiesFile)
        let total = Double(max(1, copies.reduce(Int64(0)) { $0 + max($1.size, 1) }))
        var done: Int64 = 0
        for step in copies {
            onProgress(step, Double(done) / total)
            let before = done, size = max(step.size, 1)
            let report: (Int64) -> Void = { bytes in onProgress(step, Double(before + min(bytes, size)) / total) }
            if step.kind == .download {
                try shellDownloadFile(step.source, to: step.target, modified: step.modified, progress: report)
            } else {
                try shellUploadFile(step.source, to: step.target, progress: report)
            }
            done += size
        }
    }

    /// Copies one file of the server here, with its date and, when it can
    /// be run, the executable bit.
    func shellDownloadFile(_ remote: String, to local: String, modified: Date?, progress: @escaping (Int64) -> Void) throws {
        let fm = FileManager.default
        guard fm.createFile(atPath: local, contents: nil), let handle = FileHandle(forWritingAtPath: local) else {
            throw SFTPError.failed(L("Impossibile scrivere «%@».", local))
        }
        var reader = ShellScript.DownloadReader()
        var written: Int64 = 0, reported: Int64 = 0
        var writeError: Error?
        let result: Result
        do {
            result = try run("/usr/bin/ssh", shellArguments(ShellScript.command), input: Data(ShellScript.download(remote).utf8),
                             timeout: timeout, onData: { chunk in
                let bytes = reader.take(chunk)
                guard !bytes.isEmpty, writeError == nil else { return }
                do { try handle.write(contentsOf: bytes) } catch { writeError = error }
                written += Int64(bytes.count)
                if written - reported >= Self.progressStep {
                    reported = written
                    progress(written)
                }
            })
        } catch {
            try? handle.close()
            try? fm.removeItem(atPath: local)
            throw error
        }
        try? handle.close()
        guard result.status == 0, writeError == nil, reader.foundMarker else {
            try? fm.removeItem(atPath: local)
            if let writeError { throw writeError }
            throw SFTPError.failed(Self.reason(result.errors))
        }
        var attributes: [FileAttributeKey: Any] = [.posixPermissions: reader.executable ? 0o755 : 0o644]
        if let modified { attributes[.modificationDate] = modified }
        try? fm.setAttributes(attributes, ofItemAtPath: local)
    }

    /// Copies one local file to the server, with its permissions and date.
    func shellUploadFile(_ local: String, to remote: String, progress: @escaping (Int64) -> Void) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: local)
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o644
        guard let header = ShellScript.uploadHeader(
            path: remote, permissions: permissions, modified: attributes[.modificationDate] as? Date) else {
            throw SFTPError.failed(L("«%@» ha un a capo nel nome: senza SFTP non si può copiare.", (remote as NSString).lastPathComponent))
        }
        guard let file = FileHandle(forReadingAtPath: local) else { throw SFTPError.failed(L("Impossibile leggere «%@».", local)) }
        defer { try? file.close() }
        let step = Self.progressStep
        let result = try run("/usr/bin/ssh", shellArguments(ShellScript.uploadCommand), input: Data(header.utf8), feed: { pipe in
            // A server that stops reading makes the writes fail, not Bifora.
            _ = fcntl(pipe.fileDescriptor, F_SETNOSIGPIPE, 1)
            var sent: Int64 = 0, reported: Int64 = 0
            while let chunk = try? file.read(upToCount: Int(step)), !chunk.isEmpty {
                guard (try? pipe.write(contentsOf: chunk)) != nil else { break }
                sent += Int64(chunk.count)
                if sent - reported >= step {
                    reported = sent
                    progress(sent)
                }
            }
        }, timeout: timeout)
        guard result.status == 0 else { throw SFTPError.failed(Self.reason(result.errors)) }
    }

    func shellDownload(_ paths: [String], to directory: URL, onItem: (String) -> Void) throws {
        for path in paths {
            let name = (path as NSString).lastPathComponent
            onItem(name)
            guard let entry = DockerListing.parse(try shell(ShellScript.facts(path)), calendar: ShellScript.calendar).first else {
                throw SFTPError.failed(L("«%@» non c'è più.", name))
            }
            let item = RemoteTreeEntry(path: path, relative: name, isDirectory: entry.isDirectory, size: entry.size, modified: entry.modified)
            let trees = entry.isDirectory ? [path: try shellTree(path)] : [:]
            try shellPerform(SFTPTransfer.downloadSteps([item], trees: trees, into: directory)) { _, _ in }
        }
    }

    func shellRemove(_ items: [(path: String, isDirectory: Bool)], onItem: (String) -> Void) throws {
        for item in items {
            onItem((item.path as NSString).lastPathComponent)
            try shell(ShellScript.remove(item.path))
        }
    }

    func shellRemoveSources(of steps: [TransferStep]) throws {
        let files = steps.filter(\.copiesFile).map(\.source)
        for chunk in stride(from: 0, to: files.count, by: 200) {
            try shell(ShellScript.removeFiles(Array(files[chunk..<min(chunk + 200, files.count)])))
        }
        // Deepest first; one that still holds something skipped stays.
        let folders = steps.filter { !$0.copiesFile && !$0.source.isEmpty }.map(\.source)
            .sorted { $0.split(separator: "/").count > $1.split(separator: "/").count }
        if !folders.isEmpty { try shell(ShellScript.removeFolders(folders)) }
    }

    func shellRename(_ moves: [(from: String, to: String)]) throws {
        for move in moves {
            var taken = false
            try shell(ShellScript.rename(move.from, move.to), accepting: { status in
                taken = status == 3
                return status == 0 || taken
            })
            if taken { throw SFTPError.failed(L("«%@» esiste già.", (move.to as NSString).lastPathComponent)) }
        }
    }
}
