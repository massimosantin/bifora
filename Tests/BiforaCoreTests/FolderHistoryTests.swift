import Foundation
import Testing
@testable import BiforaCore

@Suite struct FolderHistoryTests {
    @Test func keepsTheLatestFirstAndOnce() {
        var history = FolderHistory(limit: 3)
        history.add(URL(fileURLWithPath: "/a"))
        history.add(URL(fileURLWithPath: "/b/"))
        history.add(URL(string: "sftp://me@host/srv")!)
        history.add(URL(fileURLWithPath: "/a/x/.."))
        #expect(history.entries == ["/a", "sftp://me@host/srv", "/b"])
        history.add(URL(fileURLWithPath: "/c"))
        #expect(history.entries == ["/c", "/a", "sftp://me@host/srv"])
        #expect(FolderHistory.url(of: "/c")?.path == "/c")
        #expect(FolderHistory.url(of: "sftp://me@host/srv")?.host == "host")
        history.clear()
        #expect(history.entries.isEmpty)
        #expect(FolderHistory(entries: ["1", "2", "3", "4"], limit: 2).entries == ["1", "2"])
    }
}
