import Foundation
import Testing
@testable import BiforaCore

@Suite struct BookmarkListTests {
    private func url(_ path: String) -> URL { URL(fileURLWithPath: path) }

    @Test func namesABookmarkAfterItsFolder() {
        #expect(Bookmark(url: url("/Users/anna/Progetti/")) == Bookmark(title: "Progetti", path: "/Users/anna/Progetti"))
        #expect(Bookmark(url: url("/")) == Bookmark(title: "/", path: "/"))
        #expect(Bookmark(url: url("/a/b/../c")).path == "/a/c")
    }

    @Test func addsEachFolderOnce() {
        var list = BookmarkList()
        let added = [
            list.add(url("/a/Progetti")), list.add(url("/a/Foto"), title: "  Le mie foto "),
            list.add(url("/a/Progetti/")), list.add(url("/a/x/../Progetti")),
        ]
        #expect(added == [true, true, false, false])
        #expect(list.items == [
            Bookmark(title: "Progetti", path: "/a/Progetti"), Bookmark(title: "Le mie foto", path: "/a/Foto"),
        ])
        #expect(list.index(of: url("/a/Foto/")) == 1)
        #expect(list.index(of: url("/a/Altro")) == nil)
    }

    @Test func movesRenamesAndRemoves() {
        var list = BookmarkList([
            Bookmark(title: "Uno", path: "/1"), Bookmark(title: "Due", path: "/2"), Bookmark(title: "Tre", path: "/3"),
        ])
        let down = list.move(at: 0, by: 1)
        #expect(down == 1)
        #expect(list.items.map(\.title) == ["Due", "Uno", "Tre"])
        let pastTheEnd = list.move(at: 2, by: 1)
        let beforeTheStart = list.move(at: 0, by: -1)
        let up = list.move(at: 2, by: -1)
        #expect(pastTheEnd == nil)
        #expect(beforeTheStart == nil)
        #expect(up == 1)
        #expect(list.items.map(\.title) == ["Due", "Tre", "Uno"])

        list.rename(at: 0, to: " Secondo ")
        list.rename(at: 1, to: "   ")
        #expect(list.items.map(\.title) == ["Secondo", "3", "Uno"])

        list.setPath(at: 2, to: "/nuovo/posto/")
        list.setPath(at: 1, to: "relativo")
        list.setPath(at: 0, to: "")
        #expect(list.items.map(\.path) == ["/2", "/3", "/nuovo/posto"])
        list.setPath(at: 0, to: "~/Documenti")
        #expect(list.items[0].path == NSHomeDirectory() + "/Documenti")

        list.remove(at: 1)
        list.remove(at: 9)
        #expect(list.items.map(\.title) == ["Secondo", "Uno"])
    }

    @Test func survivesBeingSaved() {
        var list = BookmarkList()
        list.add(url("/a/Progetti"))
        list.add(url("/a/Foto"), title: "Le mie foto")
        #expect(BookmarkList(encoded: list.encoded) == list)
        #expect(BookmarkList(encoded: nil).items.isEmpty)
        // Damaged entries: no path is dropped, no title is rebuilt.
        let damaged = BookmarkList(encoded: [["title": "Senza percorso"], ["path": "/a/b"], ["title": "", "path": "/c"]])
        #expect(damaged.items == [Bookmark(title: "b", path: "/a/b"), Bookmark(title: "c", path: "/c")])
    }
}
