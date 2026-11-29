import Foundation
import Testing
@testable import BiforaCore

@Suite struct AttributesTests {
    @Test func changesOnlyWhatIsAsked() {
        let change = AttributeChange(setBits: 0o111, clearBits: 0o022)
        #expect(change.mode(from: 0o666) == 0o755)
        #expect(change.mode(from: 0o640) == 0o751)
        #expect(AttributeChange().isEmpty && !change.isEmpty)
        let tags = AttributeChange(addTags: ["Red", "Work"], removeTags: ["Old"])
        #expect(tags.tags(from: ["Old", "Work", "Home"]) == ["Work", "Home", "Red"])
    }

    @Test func readsWhatFilesShareAndChangesThem() throws {
        let box = try Sandbox()
        let a = try box.file("a.txt"), b = try box.file("b.txt")
        let folder = try box.dir("f")
        let inner = try box.file("f/inner.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: a.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: b.path)
        try FileAttributes.setTags(["Red", "Work"], of: a)
        try FileAttributes.setTags(["Work"], of: b)

        let shared = FileAttributes.shared([a, b])
        #expect(shared.bits[0o400] == true && shared.bits[0o040] == nil && shared.bits[0o100] == false)
        #expect(shared.commonTags == ["Work"] && shared.someTags == ["Red"])

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let count = try FileAttributes.apply(
            AttributeChange(modified: date, setBits: 0o100, addTags: ["Blue"], removeTags: ["Work"]), to: [a, b])
        #expect(count == 2)
        let after = FileAttributes.shared([a, b])
        #expect(after.modified == date && after.bits[0o100] == true && after.bits[0o040] == nil)
        #expect(after.commonTags == ["Blue"] && after.someTags == ["Red"])

        // Into folders only when asked.
        try FileAttributes.apply(AttributeChange(clearBits: 0o004), to: [folder])
        #expect(FileAttributes.shared([inner]).bits[0o004] == true)
        #expect(try FileAttributes.apply(AttributeChange(clearBits: 0o004, recursive: true), to: [folder]) == 2)
        #expect(FileAttributes.shared([inner]).bits[0o004] == false)
    }

    @Test func changesTheOwnerAndTheGroup() throws {
        #expect(!AttributeChange(group: 20).isEmpty && AttributeChange(owner: 501, group: 20).withoutOwnership.isEmpty)
        let a = URL(fileURLWithPath: "/tmp/a b"), b = URL(fileURLWithPath: "/tmp/-c")
        #expect(FileAttributes.chownArguments(AttributeChange(owner: 0, group: 80), urls: [a, b]) == ["-h", "0:80", "--", "/tmp/a b", "/tmp/-c"])
        #expect(FileAttributes.chownArguments(AttributeChange(group: 20, recursive: true), urls: [a]) == ["-R", "-P", ":20", "--", "/tmp/a b"])
        #expect(FileAttributes.chownArguments(AttributeChange(owner: 501), urls: [a]) == ["-h", "501", "--", "/tmp/a b"])
        #expect(FileAttributes.chownArguments(AttributeChange(setBits: 0o100), urls: [a]) == nil)

        let box = try Sandbox()
        let file = try box.file("mine.txt")
        let shared = FileAttributes.shared([file])
        #expect(shared.owner == getuid())
        // Another group of mine: allowed without an administrator.
        var list = [gid_t](repeating: 0, count: 64)
        let count = Int(getgroups(Int32(list.count), &list))
        if let other = list.prefix(count).first(where: { $0 != shared.group }) {
            try FileAttributes.apply(AttributeChange(group: other), to: [file])
            #expect(FileAttributes.shared([file]).group == other)
        }
        // To root: only an administrator may.
        if getuid() != 0 {
            #expect(throws: (any Error).self) { try FileAttributes.apply(AttributeChange(owner: 0), to: [file]) }
            do { try FileAttributes.apply(AttributeChange(owner: 0), to: [file]) } catch {
                #expect(FileAttributes.needsAdministrator(error))
            }
        }
        #expect(Account.users().contains { $0.id == getuid() } && Account.users().contains { $0.id == 0 })
        #expect(Account.groups().contains { $0.name == "staff" } && !Account.groups().contains { $0.name.hasPrefix("_") })
        #expect(Account.userName(0) == "root" && Account.groupName(20) == "staff")
    }
}
