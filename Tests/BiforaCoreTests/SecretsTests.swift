import Foundation
import Testing
@testable import BiforaCore

@Suite struct SecretsTests {
    @Test func knowsSecretNames() {
        for name in [".env", ".env.local", ".env.production", "prod.env", "id_ed25519", "server.pem", "cert.p12",
                     "AuthKey_ABC.p8", ".npmrc", ".netrc", "credentials", "service-account-prod.json", "vault.kdbx"] {
            #expect(Secrets.kind(ofName: name) != nil, "\(name)")
        }
        for name in [".env.example", ".env.sample", ".env.template", "id_ed25519.pub", "main.swift", "README.md",
                     "environment.ts", "keys.txt", "credentials.md", "Talk.key", "pubkey.asc"] {
            #expect(Secrets.kind(ofName: name) == nil, "\(name)")
        }
    }

    @Test func findsSecretsInText() {
        #expect(Secrets.kind(ofContent: "-----BEGIN OPENSSH PRIVATE KEY-----\nabc") == "chiave privata")
        #expect(Secrets.kind(ofContent: "aws_access_key_id = AKIAIOSFODNN7EXAMPLE") == "chiave di accesso AWS")
        #expect(Secrets.kind(ofContent: "token: ghp_" + String(repeating: "a", count: 36)) == "token di GitHub")
        #expect(Secrets.kind(ofContent: "ANTHROPIC_API_KEY=sk-ant-api03-" + String(repeating: "x", count: 40)) == "chiave di Anthropic")
        #expect(Secrets.kind(ofContent: "key = 'sk-proj-" + String(repeating: "Ab1", count: 15) + "'") == "chiave di OpenAI")
        #expect(Secrets.kind(ofContent: "xoxb-1234567890-abcdefghij") == "token di Slack")
        #expect(Secrets.kind(ofContent: "AIza" + String(repeating: "B", count: 35)) == "chiave delle API di Google")
        #expect(Secrets.kind(ofContent: "sk_live_" + String(repeating: "9", count: 24)) == "chiave di Stripe")
        #expect(Secrets.kind(ofContent: "let skip = 1 // nothing to see, sk-short") == nil)
        #expect(Secrets.kind(ofContent: "-----BEGIN PUBLIC KEY-----") == nil)
    }

    @Test func scansFilesAndFolders() throws {
        let box = try Sandbox()
        try box.file("app/.env", "TOKEN=1")
        try box.file("app/.env.example", "TOKEN=")
        try box.file("app/src/config.swift", "let key = \"AKIAIOSFODNN7EXAMPLE\"")
        try box.file("app/src/main.swift", "print(1)")
        try box.file("app/node_modules/x/.env", "TOKEN=2")
        try box.file("app/.git/config", "-----BEGIN RSA PRIVATE KEY-----")
        try Data(repeating: 65, count: Secrets.contentLimit + 10).write(to: box.url("app/big.txt"))
        let found = Secrets.scan([box.url("app")]).map { ContextExport.relativePath(of: $0.url, from: box.url("app")) }.sorted()
        #expect(found == [".env", "src/config.swift"])
        #expect(Secrets.check(box.url("app/.env")) == .name("variabili d'ambiente"))
        #expect(Secrets.check(box.url("app/src/config.swift")) == .content("chiave di accesso AWS"))
        #expect(Secrets.check(box.url("app/src/config.swift"), readingContent: false) == nil)
        #expect(Secrets.scan([box.url("app/src/main.swift")]).isEmpty)
    }
}
