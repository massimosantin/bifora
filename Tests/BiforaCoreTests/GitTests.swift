import Foundation
import Testing
@testable import BiforaCore

/// What `git status --porcelain=v2 -z --branch` writes: records ended by NUL.
private func porcelain(_ records: String...) -> Data {
    Data(records.map { $0 + "\0" }.joined().utf8)
}

private let zeros = String(repeating: "0", count: 40)

@Suite struct GitStatusParsingTests {
    @Test func readsTheBranchAndItsUpstream() {
        let status = Git.parseStatus(porcelain(
            "# branch.oid c5071bbe3c81ab9b87159e62e906742bda187b4f",
            "# branch.head main",
            "# branch.upstream origin/main",
            "# branch.ab +2 -3"))
        #expect(status.branch == "main")
        #expect(status.commit == "c5071bbe3c81ab9b87159e62e906742bda187b4f")
        #expect(status.upstream == "origin/main")
        #expect(status.ahead == 2)
        #expect(status.behind == 3)
        #expect(status.entries.isEmpty)
        #expect(status.changeCount == 0)
    }

    @Test func readsARepositoryWithoutCommitsAndADetachedHead() {
        let fresh = Git.parseStatus(porcelain("# branch.oid (initial)", "# branch.head main"))
        #expect(fresh.commit == nil)
        #expect(fresh.branch == "main")
        #expect(fresh.upstream == nil)

        let detached = Git.parseStatus(porcelain("# branch.oid \(zeros)", "# branch.head (detached)"))
        #expect(detached.branch == nil)
        #expect(detached.commit == zeros)
    }

    @Test func readsChangedFiles() {
        let status = Git.parseStatus(porcelain(
            "1 .M N... 100644 100644 100644 \(zeros) \(zeros) a.txt",
            "1 M. N... 100644 100644 100644 \(zeros) \(zeros) src/in stage.txt",
            "1 MM N... 100644 100644 100644 \(zeros) \(zeros) both.txt",
            "1 A. N... 000000 100644 100644 \(zeros) \(zeros) new.txt",
            "1 .D N... 100644 100644 000000 \(zeros) \(zeros) gone.txt",
            "1 .T N... 100644 100644 120000 \(zeros) \(zeros) link"))
        #expect(status.entries == [
            GitEntry(path: "a.txt", state: .changed(staged: nil, unstaged: .modified)),
            GitEntry(path: "src/in stage.txt", state: .changed(staged: .modified, unstaged: nil)),
            GitEntry(path: "both.txt", state: .changed(staged: .modified, unstaged: .modified)),
            GitEntry(path: "new.txt", state: .changed(staged: .added, unstaged: nil)),
            GitEntry(path: "gone.txt", state: .changed(staged: nil, unstaged: .deleted)),
            GitEntry(path: "link", state: .changed(staged: nil, unstaged: .typeChanged)),
        ])
        #expect(status.changeCount == 6)
    }

    @Test func readsRenamesWithTheOldPathInItsOwnRecord() {
        let status = Git.parseStatus(porcelain(
            "2 R. N... 100644 100644 100644 \(zeros) \(zeros) R100 dir with space/renamed.txt",
            "dir with space/è file.txt",
            "1 .M N... 100644 100644 100644 \(zeros) \(zeros) after.txt"))
        #expect(status.entries == [
            GitEntry(
                path: "dir with space/renamed.txt", state: .changed(staged: .renamed, unstaged: nil),
                originalPath: "dir with space/è file.txt"),
            GitEntry(path: "after.txt", state: .changed(staged: nil, unstaged: .modified)),
        ])
    }

    @Test func readsConflictsUntrackedAndIgnored() {
        let status = Git.parseStatus(porcelain(
            "u UU N... 100644 100644 100644 100644 \(zeros) \(zeros) \(zeros) both changed.txt",
            "? new.txt",
            "? newdir/",
            "! build/",
            "! y.log"))
        #expect(status.entries == [
            GitEntry(path: "both changed.txt", state: .conflicted),
            GitEntry(path: "new.txt", state: .untracked),
            GitEntry(path: "newdir", state: .untracked, isDirectory: true),
            GitEntry(path: "build", state: .ignored, isDirectory: true),
            GitEntry(path: "y.log", state: .ignored),
        ])
        // Ignored files are not changes.
        #expect(status.changeCount == 3)
    }

    @Test func skipsWhatItDoesNotUnderstand() {
        let status = Git.parseStatus(porcelain(
            "# stash 3", "1 .M too short", "x something new", "? ok.txt"))
        #expect(status.entries == [GitEntry(path: "ok.txt", state: .untracked)])
        #expect(Git.parseStatus(Data()).entries.isEmpty)
    }
}

@Suite struct GitDirectoryStatesTests {
    private var status: GitStatus {
        var status = GitStatus()
        status.entries = [
            GitEntry(path: "a.txt", state: .changed(staged: nil, unstaged: .modified)),
            GitEntry(path: "src/b.txt", state: .changed(staged: .modified, unstaged: nil)),
            GitEntry(path: "src/deep/c.txt", state: .changed(staged: .added, unstaged: nil)),
            GitEntry(path: "docs/guide.md", state: .changed(staged: .added, unstaged: .modified)),
            GitEntry(path: "docs/removed.md", state: .changed(staged: nil, unstaged: .deleted)),
            GitEntry(path: "lib/merge.c", state: .conflicted),
            GitEntry(
                path: "new/place.txt", state: .changed(staged: .renamed, unstaged: nil),
                originalPath: "old/place.txt"),
            GitEntry(path: "notes.txt", state: .untracked),
            GitEntry(path: "drafts", state: .untracked, isDirectory: true),
            GitEntry(path: "tools/scratch", state: .untracked, isDirectory: true),
            GitEntry(path: "build", state: .ignored, isDirectory: true),
            GitEntry(path: "logs/today.log", state: .ignored),
        ]
        return status
    }

    @Test func rootShowsFilesAndFoldersWithChanges() {
        let states = status.states(inDirectory: "")
        #expect(states.whole == nil)
        #expect(states["a.txt"] == .entry(.changed(staged: nil, unstaged: .modified)))
        #expect(states["notes.txt"] == .entry(.untracked))
        #expect(states["drafts"] == .entry(.untracked))
        #expect(states["build"] == .entry(.ignored))
        #expect(states["src"] == .folder(.staged))
        #expect(states["docs"] == .folder([.staged, .unstaged]))
        #expect(states["lib"] == .folder(.conflicted))
        #expect(states["tools"] == .folder(.unstaged))
        // A rename marks the folder it left and the one it went to.
        #expect(states["new"] == .folder(.staged))
        #expect(states["old"] == .folder(.staged))
        // An ignored file does not mark its folder; a clean file has no state.
        #expect(states["logs"] == nil)
        #expect(states["README.md"] == nil)
    }

    @Test func subfolderShowsOnlyWhatIsInside() {
        let src = status.states(inDirectory: "src/")
        #expect(src.rows == [
            "b.txt": .entry(.changed(staged: .modified, unstaged: nil)),
            "deep": .folder(.staged),
        ])
        let deep = status.states(inDirectory: "src/deep/")
        #expect(deep.rows == ["c.txt": .entry(.changed(staged: .added, unstaged: nil))])
        #expect(status.states(inDirectory: "logs/")["today.log"] == .entry(.ignored))
        // Where the renamed file was there is no row to mark.
        #expect(status.states(inDirectory: "old/").rows.isEmpty)
        // "src" is not a prefix of "srcs".
        #expect(status.states(inDirectory: "sr/").rows.isEmpty)
    }

    @Test func everythingInsideAnUntrackedOrIgnoredFolderHasItsState() {
        #expect(status.states(inDirectory: "drafts/").whole == .untracked)
        #expect(status.states(inDirectory: "drafts/2026/")["any.txt"] == .entry(.untracked))
        #expect(status.states(inDirectory: "tools/scratch/")["x"] == .entry(.untracked))
        #expect(status.states(inDirectory: "build/debug/")["bifora.o"] == .entry(.ignored))
        #expect(status.states(inDirectory: "tools/").whole == nil)
    }

    @Test func namesThatDifferOnlyInUnicodeFormAreTheSame() {
        var status = GitStatus()
        // Composed in git, decomposed as some volumes give names back.
        status.entries = [GitEntry(path: "caff\u{E8}/per\u{F2}.txt", state: .untracked)]
        #expect(status.states(inDirectory: "")["caffe\u{300}"] == .folder(.unstaged))
        #expect(status.states(inDirectory: "caffe\u{300}/")["pero\u{300}.txt"] == .entry(.untracked))
    }
}

@Suite struct GitRepositoryTests {
    /// Options that keep the user's own configuration (signing, hooks,
    /// default branch) out of the repositories made here.
    private static let neutral = [
        "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false",
        "-c", "core.hooksPath=/dev/null", "-c", "init.defaultBranch=main",
    ]

    @discardableResult
    private func git(_ box: Sandbox, _ arguments: String..., in folder: String = "") throws -> String {
        let result = try Git.run(Self.neutral + arguments, in: folder.isEmpty ? box.root : box.url(folder))
        #expect(result.status == 0, "git \(arguments.joined(separator: " ")): \(result.errors)")
        return String(decoding: result.output, as: UTF8.self)
    }

    private func makeRepository(_ box: Sandbox) throws {
        try git(box, "init", "-q")
        try box.file(".gitignore", "build/\n*.log\n")
        try box.file("a.txt", "a")
        try box.file("src/b.txt", "b")
        try box.file("src/però è così.txt", "c")
        try git(box, "add", "-A")
        try git(box, "commit", "-q", "-m", "one")
    }

    @Test func findsGit() {
        #expect(Git.executable != nil)
        #expect(Git.findExecutable(developerDirectory: "/nowhere")?.path != "/nowhere/usr/bin/git")
    }

    @Test func locatesTheRepositoryFromAnyFolderInside() throws {
        let box = try Sandbox()
        #expect(Git.locate(box.root) == nil)
        try makeRepository(box)
        try box.dir("src/deep/er")

        let root = try #require(Git.locate(box.root))
        #expect(root.root.path == box.root.standardizedFileURL.path)
        #expect(root.prefix == "")
        #expect(root.gitDirectory.path == box.url(".git").standardizedFileURL.path)

        let deep = try #require(Git.locate(box.url("src/deep/er")))
        #expect(deep.root == root.root)
        #expect(deep.prefix == "src/deep/er/")

        // The inside of .git is not part of the working tree.
        #expect(Git.locate(box.url(".git")) == nil)
        #expect(Git.locate(box.url(".git/objects")) == nil)
    }

    @Test func aStrayDotGitIsNotARepository() throws {
        let box = try Sandbox()
        try box.dir("project/.git")
        try box.file("other/.git", "not a pointer")
        #expect(Git.locate(box.url("project")) == nil)
        #expect(Git.locate(box.url("other")) == nil)
    }

    @Test func locatesALinkedWorkingTree() throws {
        let box = try Sandbox()
        try box.dir("main")
        try git(box, "init", "-q", in: "main")
        try box.file("main/a.txt", "a")
        try git(box, "add", "-A", in: "main")
        try git(box, "commit", "-q", "-m", "one", in: "main")
        try git(box, "worktree", "add", "-q", "-b", "side", "../linked", in: "main")
        try box.dir("linked/sub")

        let location = try #require(Git.locate(box.url("linked/sub")))
        #expect(location.root.path == box.url("linked").standardizedFileURL.path)
        #expect(location.prefix == "sub/")
        #expect(location.gitDirectory.path.hasSuffix("/main/.git/worktrees/linked"))
        #expect(try Git.status(of: location.root).branch == "side")
    }

    @Test func reportsBranchAndChanges() throws {
        let box = try Sandbox()
        try makeRepository(box)
        let clean = try Git.status(of: box.root)
        #expect(clean.branch == "main")
        #expect(clean.commit?.count == 40)
        #expect(clean.upstream == nil)
        #expect(clean.entries.isEmpty)

        try box.file("a.txt", "changed")
        try box.file("src/però è così.txt", "changed")
        try git(box, "add", "src/però è così.txt")
        try box.file("new file.txt", "n")
        try box.file("fresh/inside/x.txt", "x")
        try box.file("build/out.o", "o")
        try box.file("src/trace.log", "l")
        try git(box, "mv", "src/b.txt", "src/renamed.txt")

        let status = try Git.status(of: box.root)
        #expect(Set(status.entries) == [
            GitEntry(path: "a.txt", state: .changed(staged: nil, unstaged: .modified)),
            GitEntry(path: "src/però è così.txt", state: .changed(staged: .modified, unstaged: nil)),
            GitEntry(
                path: "src/renamed.txt", state: .changed(staged: .renamed, unstaged: nil),
                originalPath: "src/b.txt"),
            GitEntry(path: "new file.txt", state: .untracked),
            GitEntry(path: "fresh", state: .untracked, isDirectory: true),
            GitEntry(path: "build", state: .ignored, isDirectory: true),
            GitEntry(path: "src/trace.log", state: .ignored),
        ])
        #expect(status.changeCount == 5)

        let location = try #require(Git.locate(box.url("src")))
        let rows = status.states(inDirectory: location.prefix)
        #expect(rows["renamed.txt"] == .entry(.changed(staged: .renamed, unstaged: nil)))
        #expect(rows["trace.log"] == .entry(.ignored))
        #expect(status.states(inDirectory: "")["src"] == .folder(.staged))
    }

    @Test func reportsAheadAndBehindItsUpstream() throws {
        let box = try Sandbox()
        try box.dir("work")
        try git(box, "init", "-q", "--bare", "origin.git")
        try git(box, "init", "-q", in: "work")
        try box.file("work/a.txt", "a")
        try git(box, "add", "-A", in: "work")
        try git(box, "commit", "-q", "-m", "one", in: "work")
        try git(box, "remote", "add", "origin", "../origin.git", in: "work")
        try git(box, "push", "-q", "-u", "origin", "main", in: "work")
        try box.file("work/a.txt", "b")
        try git(box, "commit", "-q", "-am", "two", in: "work")

        let status = try Git.status(of: box.url("work"))
        #expect(status.upstream == "origin/main")
        #expect(status.ahead == 1)
        #expect(status.behind == 0)
    }

    @Test func reportsConflictsAndADetachedHead() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try git(box, "checkout", "-q", "-b", "side")
        try box.file("a.txt", "side")
        try git(box, "commit", "-q", "-am", "side")
        try git(box, "checkout", "-q", "main")
        try box.file("a.txt", "main")
        try git(box, "commit", "-q", "-am", "main")
        // The merge stops on the conflict: its exit status is not zero.
        _ = try Git.run(Self.neutral + ["merge", "-q", "side"], in: box.root)
        #expect(try Git.status(of: box.root).entries == [GitEntry(path: "a.txt", state: .conflicted)])

        try git(box, "merge", "--abort")
        try git(box, "checkout", "-q", "--detach")
        let detached = try Git.status(of: box.root)
        #expect(detached.branch == nil)
        #expect(detached.commit?.count == 40)
    }

    @Test func doesNotWriteToTheRepository() throws {
        let box = try Sandbox()
        try makeRepository(box)
        // A file touched without changing it makes git want to refresh the index.
        try box.file("a.txt", "a")
        let index = box.url(".git/index")
        let before = try Data(contentsOf: index)
        _ = try Git.status(of: box.root)
        #expect(try Data(contentsOf: index) == before)
    }

    @Test func failsOutsideARepository() throws {
        let box = try Sandbox()
        #expect(throws: GitError.self) { try Git.status(of: box.root) }
    }
}
