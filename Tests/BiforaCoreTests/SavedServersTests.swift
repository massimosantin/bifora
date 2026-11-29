import Foundation
import Testing
@testable import BiforaCore

@Suite struct SavedServersTests {
    @Test func describesAServer() {
        let server = SavedServer(name: " NAS ", host: "nas.local", user: "admin", port: 2222, folder: "/volume1", keyFile: "~/.ssh/nas")
        #expect(server.location == RemoteLocation(user: "admin", host: "nas.local", port: 2222, path: "/volume1"))
        #expect(server.title == "NAS")
        #expect(server.address == "admin@nas.local:2222:/volume1")
        #expect(server.identityOptions == ["-i", NSHomeDirectory() + "/.ssh/nas"])
        #expect(SavedServer(host: "box").title == "box")
        #expect(SavedServer(host: "box").identityOptions.isEmpty)
        #expect(SavedServer(location: RemoteLocation(user: "me", host: "h", port: 22, path: "/srv")).folder == "/srv")

        // The same server whatever the folder; not another user or port.
        #expect(server.matches(RemoteLocation(user: "admin", host: "nas.local", port: 2222, path: "/other")))
        #expect(!server.matches(RemoteLocation(user: "root", host: "nas.local", port: 2222)))
        #expect(!server.matches(RemoteLocation(user: "admin", host: "nas.local")))
        #expect(!server.matches(RemoteLocation(scheme: RemoteLocation.dockerScheme, host: "nas.local")))
    }

    @Test func saysWhatIsWrong() {
        #expect(SavedServer(host: "ok.example.com", user: "me", port: 22, folder: "/srv").problem == nil)
        #expect(SavedServer(host: " ").problem != nil)
        #expect(SavedServer(host: "two words").problem != nil)
        #expect(SavedServer(host: "me@host").problem != nil)
        #expect(SavedServer(host: "h", user: "a b").problem != nil)
        #expect(SavedServer(host: "h", port: 70_000).problem != nil)
        #expect(SavedServer(host: "h", port: -1).problem != nil)
        #expect(SavedServer(host: "h", folder: "relative").problem != nil)
    }

    @Test func groupsAndKeeps() throws {
        let servers = [
            SavedServer(name: "web", group: "Lavoro", host: "w"),
            SavedServer(name: "NAS", host: "n"),
            SavedServer(name: "api", group: "Lavoro", host: "a"),
            SavedServer(name: "router", group: "Casa", host: "r"),
        ]
        let grouped = ServerLibrary.grouped(servers)
        #expect(grouped.map(\.group) == ["", "Casa", "Lavoro"])
        #expect(grouped[2].servers.map(\.name) == ["api", "web"])
        #expect(ServerLibrary.groups(servers) == ["Casa", "Lavoro"])
        #expect(ServerLibrary.server(for: RemoteLocation(host: "r", path: "/x"), in: servers)?.name == "router")
        #expect(ServerLibrary.uniqueName("NAS", among: servers) == "NAS 2")
        #expect(ServerLibrary.uniqueName("new", among: servers) == "new")

        let back = ServerLibrary.decode(try ServerLibrary.encode(servers))
        #expect(back == servers)
        // What an older Bifora wrote, with fields missing, still reads.
        let old = ServerLibrary.decode(Data(#"[{"id":"1","name":"x","host":"h"}]"#.utf8))
        #expect(old == [SavedServer(id: "1", name: "x", host: "h")])
        #expect(ServerLibrary.decode(Data("nonsense".utf8)).isEmpty)
    }
}
