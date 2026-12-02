import Foundation

/// Why a file probably holds a secret.
public enum SecretReason: Equatable, Sendable {
    /// Its name is one secrets are kept under: `.env`, `id_ed25519`, `*.pem`.
    case name(String)
    /// Something in it looks like a key or a token: what, by its name.
    case content(String)

    public var description: String {
        switch self {
        case .name(let kind), .content(let kind): return kind
        }
    }
}

/// A file found with a secret, and why.
public struct SecretFile: Equatable, Sendable {
    public let url: URL
    public let reason: SecretReason

    public init(url: URL, reason: SecretReason) {
        self.url = url
        self.reason = reason
    }
}

/// Recognises files that probably hold passwords, keys or tokens, so that
/// they are not handed out by mistake: to a language model, to a server,
/// into an archive or into git.
public enum Secrets {
    /// Names that are examples, not secrets.
    private static let examples = ["example", "sample", "template", "dist", "defaults"]

    /// The kind of secret a file name stands for; nil for an ordinary name.
    public static func kind(ofName name: String) -> String? {
        let lower = name.lowercased()
        let ext = (lower as NSString).pathExtension
        if lower == ".env" || lower.hasPrefix(".env.") || lower.hasSuffix(".env") {
            let suffix = lower.split(separator: ".").last.map(String.init) ?? ""
            return examples.contains(suffix) ? nil : L("variabili d'ambiente")
        }
        if ["id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", "id_ecdsa_sk", "id_ed25519_sk"].contains(lower) { return L("chiave privata SSH") }
        // Not `.key` (Keynote uses it) nor `.asc` and `.gpg` (public keys,
        // encrypted data): a private key in them is found by its content.
        if ["pem", "p12", "pfx", "p8", "keystore", "jks", "ppk", "kdbx"].contains(ext) {
            return ext == "kdbx" ? L("archivio di password") : L("chiave o certificato")
        }
        if [".npmrc", ".pypirc", ".netrc", ".git-credentials", ".htpasswd", ".pgpass", "credentials", "credentials.json",
            "secrets.json", "secrets.yml", "secrets.yaml", "secrets.toml", ".dockercfg", "auth.json"].contains(lower) {
            return L("credenziali")
        }
        if lower.hasPrefix("service-account") && ext == "json" { return L("chiave di un account di servizio") }
        if ext == "secret" || ext == "secrets" { return L("segreti") }
        return nil
    }

    private static let patterns: [(String, NSRegularExpression)] = [
        (L("chiave privata"), #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#),
        (L("chiave di accesso AWS"), #"\b(AKIA|ASIA)[0-9A-Z]{16}\b"#),
        (L("token di GitHub"), #"\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36}\b|\bgithub_pat_[A-Za-z0-9_]{60,}"#),
        (L("chiave di Anthropic"), #"\bsk-ant-[A-Za-z0-9_-]{20,}"#),
        (L("chiave di OpenAI"), #"\bsk-(proj-)?[A-Za-z0-9_-]{32,}"#),
        (L("token di Slack"), #"\bxox[baprs]-[A-Za-z0-9-]{10,}"#),
        (L("chiave delle API di Google"), #"\bAIza[0-9A-Za-z_-]{35}\b"#),
        (L("chiave di Stripe"), #"\b(sk|rk)_live_[0-9A-Za-z]{20,}"#),
    ].map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }

    /// What in `text` looks like a secret; nil when nothing does.
    public static func kind(ofContent text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        return patterns.first { $0.1.firstMatch(in: text, range: range) != nil }?.0
    }

    /// Files larger than this are judged by their name only.
    public static let contentLimit = 256 * 1024

    /// Why a file holds a secret, by its name, then by what it holds.
    public static func check(_ url: URL, readingContent: Bool = true) -> SecretReason? {
        if let kind = kind(ofName: url.lastPathComponent) { return .name(kind) }
        guard readingContent,
              let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= contentLimit,
              let data = try? Data(contentsOf: url), !TextSniffer.isBinary(data.prefix(TextSniffer.sampleSize)) else { return nil }
        return kind(ofContent: String(decoding: data, as: UTF8.self)).map(SecretReason.content)
    }

    /// The files with secrets among `urls`, folders searched through
    /// (`.git` and the folders of dependencies left out), at most `limit`
    /// files read.
    public static func scan(_ urls: [URL], limit: Int = 20_000, shouldStop: () -> Bool = { false }) -> [SecretFile] {
        var found: [SecretFile] = []
        var seen = 0
        func look(_ url: URL) {
            seen += 1
            if let reason = check(url) { found.append(SecretFile(url: url, reason: reason)) }
        }
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            guard isDirectory.boolValue else {
                look(url)
                continue
            }
            guard let walker = FileManager.default.enumerator(
                at: LinkedFolder.real(url), includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey], options: [.skipsPackageDescendants]) else { continue }
            for case let file as URL in walker {
                if seen >= limit || shouldStop() { return found }
                let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                if values?.isDirectory == true {
                    let name = file.lastPathComponent
                    if name == ".git" || ContextExport.skippedFolders.contains(name) { walker.skipDescendants() }
                } else if values?.isRegularFile == true {
                    look(file)
                }
            }
        }
        return found
    }
}
