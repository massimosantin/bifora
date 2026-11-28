import Foundation
import Testing
@testable import BiforaCore

@Suite struct DockerTests {
    private let now = Date(timeIntervalSince1970: 1_796_000_000) // November 2026
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome")!
        return calendar
    }

    @Test func readsTheAddressOfAContainer() throws {
        let location = try #require(RemoteLocation.parse("docker://web_1/usr/share"))
        #expect(location.isContainer && location.host == "web_1" && location.path == "/usr/share")
        #expect(location.url.absoluteString == "docker://web_1/usr/share")
        #expect(RemoteLocation(url: location.url) == location)
        #expect(location.server == RemoteLocation(scheme: "docker", host: "web_1"))
        #expect(location.server != RemoteLocation(host: "web_1"))
        #expect(RemoteLocation.parse("docker://db/var/lib/my data")?.path == "/var/lib/my data")
        #expect(RemoteLocation.isAddress("DOCKER://x") && RemoteLocation.isAddress("sftp://h") && !RemoteLocation.isAddress("/tmp"))
        #expect(RemoteLocation(url: URL(string: "docker://db")!)?.path == "")
    }

    @Test func readsListings() {
        let gnu = """
            total 16
            drwxr-xr-x 1 0 0 4096 Nov 29 10:00 .
            drwxr-xr-x 1 0 0 4096 Nov 29 10:00 ..
            lrwxrwxrwx 1 0 0    7 Jan  1  2024 bin -> usr/bin
            crw-rw-rw- 1 0 0 1, 3 Nov 29 10:00 null
            -rw-r--r-- 1 1000 1000 12 Nov 28 09:15 my file.txt
            drwxr-xr-x 2 0 0 4096 Mar  3  2025 etc
            drwxr-xr-x    1 0        0             4096 Nov 29 10:00 app
            """
        let entries = DockerListing.parse(gnu, now: now, calendar: calendar)
        #expect(entries.map(\.name) == ["bin", "null", "my file.txt", "etc", "app"])
        #expect(entries[0].isSymlink && !entries[0].isDirectory)
        #expect(entries[2].size == 12 && entries[3].isDirectory)
        #expect(entries[2].modified == calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 9, minute: 15)))
    }

    @Test func readsATree() {
        let output = """
            /app/:
            total 8
            drwxr-xr-x 2 0 0 4096 Nov 29 10:00 sub
            -rw-r--r-- 1 0 0 3 Nov 29 10:00 a.txt

            /app/sub:
            total 4
            -rw-r--r-- 1 0 0 5 Nov 29 10:00 b: c.txt
            -rw-r--r-- 1 0 0 5 Nov 29 10:00 odd:
            """
        let tree = DockerListing.tree(output, root: "/app/", now: now, calendar: calendar)
        #expect(tree.map(\.relative) == ["sub", "a.txt", "sub/b: c.txt", "sub/odd:"])
        #expect(tree.map(\.path) == ["/app/sub", "/app/a.txt", "/app/sub/b: c.txt", "/app/sub/odd:"])
        #expect(tree[0].isDirectory && tree[2].size == 5)
    }

    @Test func listsContainersAndFindsTheTool() {
        let output = "web\tnginx:1.27\tUp 2 hours\napi,alias\tnode:22\tUp 5 minutes\n"
        #expect(DockerListing.containers(output) == [
            DockerContainer(name: "api", image: "node:22", status: "Up 5 minutes"),
            DockerContainer(name: "web", image: "nginx:1.27", status: "Up 2 hours"),
        ])
        #expect(DockerListing.posixTimeZone(TimeZone(secondsFromGMT: 3600)!) == "LOC-1")
        #expect(DockerListing.posixTimeZone(TimeZone(secondsFromGMT: -16200)!) == "LOC+4:30")
        #expect(DockerListing.posixTimeZone(TimeZone(secondsFromGMT: 0)!) == "LOC+0")
        let home = URL(fileURLWithPath: "/Users/me")
        // docker first wherever it is; a podman alone is taken too.
        #expect(DockerTool.find(path: "/bin:/opt/podman/bin", home: home) {
            ["/opt/podman/bin/podman", "/Users/me/.orbstack/bin/docker"].contains($0)
        }?.path == "/Users/me/.orbstack/bin/docker")
        #expect(DockerTool.find(path: nil, home: home) { $0 == "/opt/podman/bin/podman" }?.path == "/opt/podman/bin/podman")
        #expect(DockerTool.find(path: "", home: home) { _ in false } == nil)
    }
}
