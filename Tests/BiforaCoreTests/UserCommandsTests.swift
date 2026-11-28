import Foundation
import Testing
@testable import BiforaCore

@Suite struct UserCommandsTests {
    private let context = UserCommandContext(
        files: ["/w/a b.txt", "/w/c.swift"], file: "/w/a b.txt", directory: "/w",
        otherDirectory: "/backup/it's", otherFile: "/backup/it's/old.txt", repository: "/w")

    @Test func fillsEveryPlaceholder() throws {
        func expand(_ template: String) throws -> String { try UserCommandTemplate.expand(template, context: context) }
        #expect(try expand("code {files}") == "code '/w/a b.txt' /w/c.swift")
        #expect(try expand("cp {file} {other}") == #"cp '/w/a b.txt' '/backup/it'\''s'"#)
        #expect(try expand("echo {name} {base} {ext}") == "echo 'a b.txt' 'a b' txt")
        #expect(try expand("cd {dir} && git -C {repo} status") == "cd /w && git -C /w status")
        #expect(try expand("diff {file} {otherFile}") == #"diff '/w/a b.txt' '/backup/it'\''s/old.txt'"#)
        #expect(try expand("awk '{{print $1}}' {file}") == "awk '{print $1}' '/w/a b.txt'")
        #expect(try expand("no placeholders") == "no placeholders")
        #expect(try expand("open {") == "open {")
    }

    @Test func asksEachQuestionOnce() throws {
        var asked: [String] = []
        let line = try UserCommandTemplate.expand("tar czf {ask:Archive name}.tgz {files} && echo {ask:Archive name}", context: context) {
            asked.append($0)
            return "my files"
        }
        #expect(line == "tar czf 'my files'.tgz '/w/a b.txt' /w/c.swift && echo 'my files'")
        #expect(asked == ["Archive name"])
        #expect(throws: UserCommandError.cancelled) {
            try UserCommandTemplate.expand("x {ask:Why}", context: context) { _ in nil }
        }
    }

    @Test func saysWhatIsMissingOrWrong() throws {
        let bare = UserCommandContext(files: [], file: nil, directory: "/w")
        #expect(throws: UserCommandError.nothingFor("files")) { try UserCommandTemplate.expand("ls {files}", context: bare) }
        #expect(throws: UserCommandError.nothingFor("other")) { try UserCommandTemplate.expand("ls {other}", context: bare) }
        #expect(throws: UserCommandError.nothingFor("repo")) { try UserCommandTemplate.expand("ls {repo}", context: bare) }
        #expect(throws: UserCommandError.unknownPlaceholder("fiels")) { try UserCommandTemplate.expand("ls {fiels}", context: context) }
        #expect(UserCommandTemplate.unknownPlaceholders(in: "a {fiels} {files} {ask:x} {{lit}} {nope}") == ["fiels", "nope"])
        // A dotfile has no extension.
        let dotfile = UserCommandContext(files: ["/w/.env"], file: "/w/.env", directory: "/w")
        #expect(try UserCommandTemplate.expand("{base}|{ext}", context: dotfile) == ".env|''")
    }

    @Test func keepsTheListAsJSON() {
        let list = [UserCommand(name: "Open", command: "code {files}"),
                    UserCommand(name: "Sync", command: "rsync -av {files} {other}", mode: .terminal, asksFirst: true)]
        #expect(UserCommand.decode(UserCommand.encode(list)) == list)
        #expect(UserCommand.decode(nil).isEmpty)
        #expect(UserCommand.decode(Data("garbage".utf8)).isEmpty)
    }
}
