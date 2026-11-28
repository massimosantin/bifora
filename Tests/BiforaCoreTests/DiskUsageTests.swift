import Foundation
import Testing
@testable import BiforaCore

@Suite struct DiskUsageTests {
    @Test func measuresEveryFolderOnce() throws {
        let box = try Sandbox()
        try box.file("a/big.bin", String(repeating: "x", count: 100_000))
        try box.file("a/b/small.txt", "s")
        try box.file("c.txt", String(repeating: "y", count: 20_000))
        let tree = DiskUsage.scan(box.root)
        let root = box.root.standardizedFileURL.path
        let a = try #require(tree.sizes[root + "/a"]), b = try #require(tree.sizes[root + "/a/b"])
        #expect(a > b && b > 0)
        #expect(a >= 100_000)
        #expect(tree.total > a)
        #expect(tree.folders == 3)

        // A level at a time, largest first, the folders measured by the tree.
        let entries = DiskUsage.entries(of: box.root, in: tree)
        #expect(entries.map(\.name) == ["a", "c.txt"])
        #expect(entries[0].size == a && entries[0].isDirectory)
        #expect(DiskUsage.size(of: box.url("a")) == a)

        // What goes to the Trash comes off the folders that held it.
        var after = tree
        after.remove(URL(fileURLWithPath: root + "/a/b"), size: b)
        #expect(after.sizes[root + "/a/b"] == nil)
        #expect(after.sizes[root + "/a"] == a - b)
        #expect(after.total == tree.total - b)
    }

    @Test func findsBuildFoldersByTheirProjects() throws {
        let box = try Sandbox()
        try box.file("web/package.json", "{}")
        try box.file("web/node_modules/left-pad/package.json", "{}")
        try box.file("web/node_modules/left-pad/node_modules/x/i.js", "")
        try box.file("web/.next/cache/a", "")
        try box.file("tool/Package.swift", "")
        try box.file("tool/.build/debug/tool", "")
        try box.file("rust/Cargo.toml", "")
        try box.file("rust/target/debug/r", "")
        try box.file("app/App.csproj", "")
        try box.file("app/bin/Debug/a.dll", "")
        try box.file("app/obj/project.assets.json", "")
        try box.file("py/main.py", "")
        try box.file("py/__pycache__/main.pyc", "")
        try box.file("py/.venv/pyvenv.cfg", "")
        // Without the file of their project they are left alone.
        try box.file("notes/target/keep.txt", "")
        try box.file("notes/bin/script.sh", "")
        try box.file("notes/build/report.pdf", "")
        try box.file("notes/venv/readme.txt", "")
        try box.file("repo/.git/objects/x", "")

        let found = BuildFolders.find(in: box.root)
        let root = box.root.standardizedFileURL.path
        let relative = Dictionary(uniqueKeysWithValues: found.map { (String($0.url.path.dropFirst(root.count + 1)), $0.tool) })
        #expect(relative == [
            "web/node_modules": "Node.js", "web/.next": "Next.js", "tool/.build": "Swift Package Manager",
            "rust/target": "Cargo", "app/bin": ".NET", "app/obj": ".NET", "py/__pycache__": "Python", "py/.venv": "Python",
        ])
        #expect(found.first { $0.tool == "Cargo" }?.project.lastPathComponent == "rust")

        // A build folder chosen directly counts too.
        #expect(BuildFolders.find(in: box.url("rust/target")).map(\.tool) == ["Cargo"])
        try box.file("home/Library/Developer/Xcode/DerivedData/Bifora-dkqfxzbwgcbrkhgqpgnmcvqzgsgy/Build/x", "")
        try box.file("home/Library/Developer/Xcode/DerivedData/ModuleCache.noindex/y", "")
        try box.file("home/Library/Developer/Xcode/DerivedData/.DS_Store", "")
        #expect(BuildFolders.xcodeDerivedData(home: box.url("home")).map(\.url.lastPathComponent)
            == ["Bifora-dkqfxzbwgcbrkhgqpgnmcvqzgsgy", "ModuleCache.noindex"])
        #expect(BuildFolders.xcodeDerivedData(home: box.url("nobody")).isEmpty)
        #expect(BuildFolders.derivedDataProject("Bifora-dkqfxzbwgcbrkhgqpgnmcvqzgsgy") == "Bifora")
        #expect(BuildFolders.derivedDataProject("ModuleCache.noindex") == "ModuleCache.noindex")

        // One that git keeps files in is not made only by a tool.
        guard Git.executable != nil else { return }
        try Git.initialize(box.url("rust"))
        _ = try Git.run(["add", "-f", "target/debug/r"], in: box.url("rust"))
        #expect(BuildFolders.holdsTrackedFiles(box.url("rust/target")))
        #expect(!BuildFolders.holdsTrackedFiles(box.url("web/node_modules")))
    }
}
