import Foundation
import Testing
@testable import BiforaCore

@Suite struct CloudFilesTests {
    private let file = UInt16(S_IFREG) | 0o644
    private let folder = UInt16(S_IFDIR) | 0o755
    private let link = UInt16(S_IFLNK) | 0o755
    private let dataless = UInt32(SF_DATALESS)

    @Test func tellsFilesOnlyInTheCloudFromThoseHere() {
        #expect(CloudFiles.state(mode: file, flags: dataless, inCloudFolder: true) == .onlineOnly)
        #expect(CloudFiles.state(mode: file, flags: dataless | UInt32(UF_HIDDEN), inCloudFolder: true) == .onlineOnly)
        #expect(CloudFiles.state(mode: file, flags: 0, inCloudFolder: true) == .local)
        #expect(CloudFiles.state(mode: file, flags: 0, inCloudFolder: false) == nil)
    }

    @Test func saysNothingOfFoldersAndLinksOnThisMac() {
        #expect(CloudFiles.state(mode: folder, flags: dataless, inCloudFolder: true) == .onlineOnly)
        #expect(CloudFiles.state(mode: folder, flags: 0, inCloudFolder: true) == nil)
        #expect(CloudFiles.state(mode: link, flags: 0, inCloudFolder: true) == nil)
    }

    @Test func readsTheStateOfAFileOnDisk() throws {
        let box = try Sandbox()
        try box.file("a.txt")
        #expect(CloudFiles.state(of: box.url("a.txt"), inCloudFolder: true) == .local)
        #expect(CloudFiles.state(of: box.url("a.txt"), inCloudFolder: false) == nil)
        #expect(CloudFiles.state(of: box.url("missing"), inCloudFolder: true) == nil)
    }

    @Test func findsCloudFolders() throws {
        let box = try Sandbox()
        let home = box.url("home")
        try box.dir("home/Library/Mobile Documents/com~apple~CloudDocs/Lavoro")
        try box.dir("home/Library/CloudStorage/OneDrive-Personal/Foto")
        try box.dir("home/Library/CloudStorageOld/a")
        try box.dir("home/Altro")
        try FileManager.default.createSymbolicLink(
            at: box.url("home/OneDrive"), withDestinationURL: box.url("home/Library/CloudStorage/OneDrive-Personal"))
        func isCloud(_ path: String) -> Bool { CloudFiles.isCloudFolder(box.url("home/" + path), home: home) }
        #expect(isCloud("Library/Mobile Documents/com~apple~CloudDocs"))
        #expect(isCloud("Library/Mobile Documents/com~apple~CloudDocs/Lavoro"))
        #expect(isCloud("Library/CloudStorage/OneDrive-Personal/Foto"))
        #expect(isCloud("OneDrive/Foto"))
        #expect(!isCloud("Library/CloudStorage"))
        #expect(!isCloud("Library/CloudStorageOld/a"))
        #expect(!isCloud("Altro"))
    }
}
