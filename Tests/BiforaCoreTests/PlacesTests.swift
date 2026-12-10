import Foundation
import Testing
@testable import BiforaCore

@Suite struct CloudDrivesTests {
    @Test func namesProviderFolders() {
        #expect(CloudDrives.title(forFolderNamed: "OneDrive-Personal") == "OneDrive – Personal")
        #expect(CloudDrives.title(forFolderNamed: "ProtonDrive-anna@example.com-folder") == "Proton Drive – anna@example.com")
        #expect(CloudDrives.title(forFolderNamed: "GoogleDrive-anna@example.com") == "Google Drive – anna@example.com")
        #expect(CloudDrives.title(forFolderNamed: "Dropbox") == "Dropbox")
        #expect(CloudDrives.title(forFolderNamed: "AltroServizio-Lavoro") == "AltroServizio – Lavoro")
    }

    @Test func findsTheDrivesOfAHome() throws {
        let box = try Sandbox()
        try box.dir("home/Library/Mobile Documents/com~apple~CloudDocs")
        try box.dir("home/Library/CloudStorage/OneDrive-Personal/Documenti")
        try box.dir("home/Library/CloudStorage/Dropbox")
        try box.file("home/Library/CloudStorage/.DS_Store")
        try box.file("home/Library/CloudStorage/a-file")
        let drives = CloudDrives.find(home: box.url("home"))
        #expect(drives.map(\.title) == ["iCloud Drive", "Dropbox", "OneDrive"])
        #expect(drives[2].url.path == box.url("home/Library/CloudStorage/OneDrive-Personal").path)
        #expect(CloudDrives.find(home: box.url("nobody")).isEmpty)
    }

    @Test func namesOnlyTheFolderOfADrive() throws {
        let box = try Sandbox()
        let storage = "home/Library/CloudStorage"
        try box.dir("home/Library/Mobile Documents/com~apple~CloudDocs/Documenti")
        try box.dir(storage + "/OneDrive-Personal/Documenti")
        func title(_ path: String) -> String? { CloudDrives.title(ofRoot: box.url(path), home: box.url("home")) }
        #expect(title(storage + "/OneDrive-Personal") == "OneDrive")
        #expect(title("home/Library/Mobile Documents/com~apple~CloudDocs") == "iCloud Drive")
        #expect(title(storage + "/OneDrive-Personal/Documenti") == nil)
        #expect(title("home/Library/Mobile Documents/com~apple~CloudDocs/Documenti") == nil)
        #expect(title(storage) == nil)
        #expect(title("home") == nil)
        // With two accounts, each has its own.
        try box.dir(storage + "/OneDrive-Lavoro")
        #expect(title(storage + "/OneDrive-Personal") == "OneDrive – Personal")
    }

    @Test func listsADriveOnceWhateverLeadsToIt() throws {
        let box = try Sandbox()
        let fm = FileManager.default
        let storage = "home/Library/CloudStorage"
        try box.dir(storage + "/OneDrive-Personal")
        try box.dir("elsewhere")
        // As OneDrive does: a link beside its own folder.
        try fm.createSymbolicLink(at: box.url(storage + "/OneDrive"), withDestinationURL: box.url(storage + "/OneDrive-Personal"))
        // A service kept elsewhere, under two links: once too.
        try fm.createSymbolicLink(at: box.url(storage + "/pCloud"), withDestinationURL: box.url("elsewhere"))
        try fm.createSymbolicLink(at: box.url(storage + "/pCloud-Altro"), withDestinationURL: box.url("elsewhere"))
        let drives = CloudDrives.find(home: box.url("home"))
        #expect(drives.map(\.title) == ["OneDrive", "pCloud"])
        #expect(drives[0].url.lastPathComponent == "OneDrive-Personal")
        #expect(CloudDrives.drive(containing: box.url(storage + "/OneDrive"), among: drives) == drives[0])
    }

    @Test func namesTheAccountsOfAServiceWithMoreThanOne() throws {
        let box = try Sandbox()
        try box.dir("home/Library/CloudStorage/OneDrive-Personal")
        try box.dir("home/Library/CloudStorage/OneDrive-Lavoro")
        try box.dir("home/Library/CloudStorage/ProtonDrive-anna@example.com-folder")
        #expect(CloudDrives.find(home: box.url("home")).map(\.title)
            == ["OneDrive – Lavoro", "OneDrive – Personal", "Proton Drive"])
    }

    @Test func tellsWhichDriveAFolderIsIn() throws {
        let box = try Sandbox()
        try box.dir("home/Library/CloudStorage/OneDrive-Personal/Documenti/Lavoro")
        try box.dir("home/Altro")
        try FileManager.default.createSymbolicLink(
            at: box.url("home/OneDrive"), withDestinationURL: box.url("home/Library/CloudStorage/OneDrive-Personal"))
        let drives = CloudDrives.find(home: box.url("home"))
        let inside = box.url("home/Library/CloudStorage/OneDrive-Personal/Documenti/Lavoro")
        #expect(CloudDrives.drive(containing: inside, among: drives)?.title == "OneDrive")
        #expect(CloudDrives.drive(containing: drives[0].url, among: drives)?.title == "OneDrive")
        #expect(CloudDrives.drive(containing: box.url("home/OneDrive/Documenti"), among: drives)?.title == "OneDrive")
        #expect(CloudDrives.drive(containing: box.url("home/Altro"), among: drives) == nil)
        #expect(CloudDrives.drive(containing: box.url("home/Library/CloudStorage"), among: drives) == nil)
    }
}

@Suite struct NetworkServerTests {
    @Test func buildsTheBonjourAddress() {
        #expect(NetworkServer(name: "NAS", serviceType: NetworkServer.smb).url?.absoluteString == "smb://NAS._smb._tcp.local")
        #expect(NetworkServer(name: "Mac di Anna", serviceType: NetworkServer.afp).url?.absoluteString
            == "afp://Mac%20di%20Anna._afpovertcp._tcp.local")
    }

    @Test func listsEachServerOnce() {
        let found = [
            NetworkServer(name: "NAS", serviceType: NetworkServer.afp),
            NetworkServer(name: "Questo Mac", serviceType: NetworkServer.smb),
            NetworkServer(name: "NAS", serviceType: NetworkServer.smb),
            NetworkServer(name: "Archivio", serviceType: NetworkServer.afp),
            NetworkServer(name: "NAS", serviceType: NetworkServer.afp),
        ]
        #expect(NetworkServer.merge(found, excluding: "Questo Mac") == [
            NetworkServer(name: "Archivio", serviceType: NetworkServer.afp),
            NetworkServer(name: "NAS", serviceType: NetworkServer.smb),
        ])
    }

    @Test func readsTheSharesOfAServer() {
        let output = """
            Share                                           Type    Comments
            -------------------------------
            [OneDrive] Windows 11                           Disk
            IPC$                                            Pipe    Remote IPC
            C$                                              Disk    Default share
            Foto 2024                                       Disk    Le foto
            Stampante                                       Printer

            3 shares listed
            """
        #expect(NetworkServer.shares(fromSmbutilView: output) == ["[OneDrive] Windows 11", "Foto 2024"])
        #expect(NetworkServer(name: "NAS", serviceType: NetworkServer.smb).url(ofShare: "Foto 2024")?.absoluteString
            == "smb://NAS._smb._tcp.local/Foto%202024")
    }

    @Test func readsTypedAddresses() {
        #expect(NetworkServer.url(fromTyped: " smb://nas.local/dati ")?.absoluteString == "smb://nas.local/dati")
        #expect(NetworkServer.url(fromTyped: "nas.local/Foto 2024")?.absoluteString == "smb://nas.local/Foto%202024")
        #expect(NetworkServer.url(fromTyped: "\\\\server\\share")?.absoluteString == "smb://server/share")
        #expect(NetworkServer.url(fromTyped: "afp://vecchio.local")?.scheme == "afp")
        #expect(NetworkServer.url(fromTyped: "") == nil)
        #expect(NetworkServer.url(fromTyped: "smb://") == nil)
        #expect(NetworkServer.url(fromTyped: "file:///etc/passwd") == nil)
        #expect(NetworkServer.url(fromTyped: "javascript://x/y") == nil)
    }

    @Test func readsWebDAVAddresses() {
        func typed(_ text: String) -> String? { NetworkServer.url(fromTyped: text)?.absoluteString }
        #expect(typed("https://dav.example.com/remote.php/dav/files/anna") == "https://dav.example.com/remote.php/dav/files/anna")
        #expect(typed("webdav://nas.local:5005/dati") == "http://nas.local:5005/dati")
        #expect(typed("davs://nas.local/Foto 2024") == "https://nas.local/Foto%202024")
        // Pasted from a browser, already encoded: not encoded twice.
        #expect(typed("https://nas.local/Foto%202024?a=b") == "https://nas.local/Foto%202024?a=b")
        #expect(typed("smb://nas.local/Foto%202024") == "smb://nas.local/Foto%202024")
        // A SharePoint library as the browser shows it, then a folder in it.
        #expect(typed("https://intranet.example.com/sites/Team/Shared%20Documents/Forms/AllItems.aspx")
            == "https://intranet.example.com/sites/Team/Shared%20Documents")
        #expect(typed("https://contoso.sharepoint.com/sites/Team/Shared%20Documents/Forms/AllItems.aspx?id=%2Fsites%2FTeam%2FShared%20Documents%2FA%20%26%20B&viewid=1c2d")
            == "https://contoso.sharepoint.com/sites/Team/Shared%20Documents/A%20&%20B")
        #expect(typed("http://sp/Docs/Forms/AllItems.aspx?RootFolder=%2FDocs%2F2026&View=%7B1%7D") == "http://sp/Docs/2026")
        // Any other page is left alone.
        #expect(typed("https://example.com/Forms/guida.html?id=/x") == "https://example.com/Forms/guida.html?id=/x")
        #expect(NetworkServer.isSharePointOnline(URL(string: "https://contoso.sharepoint.com/sites/Team")!))
        #expect(!NetworkServer.isSharePointOnline(URL(string: "https://sharepoint.example.com/sites/Team")!))
    }
}
