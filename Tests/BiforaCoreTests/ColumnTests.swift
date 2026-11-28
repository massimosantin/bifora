import Foundation
import Testing
@testable import BiforaCore

@Suite struct FileDetailsTests {
    @Test func writesPermissionsAsLsDoes() {
        #expect(FileDetails(mode: S_IFDIR | 0o755).symbolicPermissions == "drwxr-xr-x")
        #expect(FileDetails(mode: S_IFREG | 0o644).symbolicPermissions == "-rw-r--r--")
        #expect(FileDetails(mode: S_IFLNK | 0o755).symbolicPermissions == "lrwxr-xr-x")
        #expect(FileDetails(mode: S_IFREG | 0o4755).symbolicPermissions == "-rwsr-xr-x")
        #expect(FileDetails(mode: S_IFREG | 0o2644).symbolicPermissions == "-rw-r-Sr--")
        #expect(FileDetails(mode: S_IFDIR | 0o1777).symbolicPermissions == "drwxrwxrwt")
        #expect(FileDetails(mode: S_IFREG | 0o600, hasExtendedAttributes: true).symbolicPermissions == "-rw-------@")
        #expect(FileDetails(mode: S_IFREG | 0o600, hasACL: true).symbolicPermissions == "-rw-------+")
    }

    @Test func writesPermissionsAsANumber() {
        #expect(FileDetails(mode: S_IFDIR | 0o755).octalPermissions == "755")
        #expect(FileDetails(mode: S_IFREG | 0o4755).octalPermissions == "4755")
        #expect(FileDetails(mode: S_IFREG | 0o7).octalPermissions == "007")
    }

    @Test func namesTheFlags() {
        #expect(FileDetails().flagNames == "")
        #expect(FileDetails(flags: UInt32(UF_IMMUTABLE) | UInt32(UF_HIDDEN)).flagNames == "uchg,hidden")
    }

    @Test func readsAFile() throws {
        let box = try Sandbox()
        let file = try box.file("a.txt", "hello")
        chmod(file.path, 0o640)
        let details = try #require(FileDetails.read(file, for: [.permissions, .owner]))
        #expect(details.octalPermissions == "640")
        #expect(details.symbolicPermissions.hasPrefix("-rw-r-----"))
        #expect(details.owner == getuid())
        #expect(details.links == 1)
        #expect(details.created != nil)
        #expect(details.allocated > 0)
        #expect(AccountNames.user(getuid()) == NSUserName())
    }

    @Test func readsWhereALinkPoints() throws {
        let box = try Sandbox()
        try box.file("target.txt")
        try FileManager.default.createSymbolicLink(atPath: box.url("good").path, withDestinationPath: "target.txt")
        try FileManager.default.createSymbolicLink(atPath: box.url("bad").path, withDestinationPath: "missing.txt")
        let good = try #require(FileDetails.read(box.url("good"), for: [.linkTarget]))
        #expect(good.isSymlink)
        #expect(good.linkTarget == "target.txt")
        #expect(!good.linkIsBroken)
        let bad = try #require(FileDetails.read(box.url("bad"), for: [.linkTarget]))
        #expect(bad.linkTarget == "missing.txt")
        #expect(bad.linkIsBroken)
        // Without the column the target is not read.
        #expect(FileDetails.read(box.url("good"), for: [])?.linkTarget == nil)
    }

    @Test func loadsAndSortsByDetails() throws {
        let box = try Sandbox()
        for (name, mode) in [("a", 0o600), ("b", 0o644), ("c", 0o400)] {
            chmod(try box.file(name).path, mode_t(mode))
        }
        let plain = try DirectoryLoader.load(box.root, showHidden: false)
        #expect(plain.allSatisfy { $0.details == nil })
        let items = try DirectoryLoader.load(box.root, showHidden: false, details: [.permissions])
        let sorted = DirectoryLoader.sort(items, by: FileSortOrder(key: .permissions, ascending: true))
        #expect(sorted.map(\.name) == ["c", "a", "b"])
        let descending = DirectoryLoader.sort(items, by: FileSortOrder(key: .permissions, ascending: false))
        #expect(descending.map(\.name) == ["b", "a", "c"])
    }
}

@Suite struct ColumnLayoutTests {
    @Test func startsWithTheStandardColumns() {
        #expect(ColumnLayout(encoded: nil) == .standard)
        #expect(ColumnLayout.standard.keys == [.ext, .size, .date])
        // Saved empty: only the name.
        #expect(ColumnLayout(encoded: []).keys.isEmpty)
        #expect(ColumnLayout.standard.contains(.name))
    }

    @Test func savesOrderAndWidths() {
        var layout = ColumnLayout.standard
        layout.toggle(.owner)
        layout.setWidth(140.4, of: .date)
        layout.setWidth(1, of: .size)
        #expect(layout.encoded == ["ext:56", "size:60", "date:140", "owner:80"])
        #expect(ColumnLayout(encoded: layout.encoded) == layout)
        // Unknown columns and the name are dropped, duplicates kept once.
        let read = ColumnLayout(encoded: ["name:300", "bogus:10", "size", "size:99", "link:abc"])
        #expect(read.keys == [.size, .linkTarget])
        #expect(read.width(of: .size) == SortKey.size.defaultWidth)
    }

    @Test func showsHidesAndMovesColumns() {
        var layout = ColumnLayout.standard
        layout.toggle(.name)
        #expect(layout == .standard)
        layout.toggle(.permissions)
        layout.toggle(.ext)
        #expect(layout.keys == [.size, .date, .permissions])
        #expect(layout.detailColumns == [.permissions])
        layout.move(from: 2, to: 0)
        #expect(layout.keys == [.permissions, .size, .date])
        layout.reorder([.date, .name, .size])
        #expect(layout.keys == [.date, .size, .permissions])
    }

    @Test func everyColumnIsInTheMenus() {
        #expect(Set(SortKey.groups.joined()) == Set(SortKey.allCases))
        #expect(SortKey.groups.joined().count == SortKey.allCases.count)
    }
}
