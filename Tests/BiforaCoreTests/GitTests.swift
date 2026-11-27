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

@Suite struct GitStateIndexTests {
    private var index: GitStateIndex {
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
        return GitStateIndex(status)
    }

    @Test func filesHaveTheirOwnState() {
        #expect(index.state(of: "a.txt") == .entry(.changed(staged: nil, unstaged: .modified)))
        #expect(index.state(of: "src/b.txt") == .entry(.changed(staged: .modified, unstaged: nil)))
        #expect(index.state(of: "src/deep/c.txt") == .entry(.changed(staged: .added, unstaged: nil)))
        #expect(index.state(of: "notes.txt") == .entry(.untracked))
        #expect(index.state(of: "logs/today.log") == .entry(.ignored))
        // A clean file has no state; where a renamed file was there is nothing.
        #expect(index.state(of: "README.md") == nil)
        #expect(index.state(of: "src/clean.txt") == nil)
        #expect(index.state(of: "old/place.txt") == nil)
    }

    @Test func foldersSumUpTheChangesInside() {
        #expect(index.state(of: "src") == .folder(.staged))
        #expect(index.state(of: "src/deep") == .folder(.staged))
        #expect(index.state(of: "docs") == .folder([.staged, .unstaged]))
        #expect(index.state(of: "lib") == .folder(.conflicted))
        #expect(index.state(of: "tools") == .folder(.unstaged))
        // A rename marks the folder it left and the one it went to.
        #expect(index.state(of: "new") == .folder(.staged))
        #expect(index.state(of: "old") == .folder(.staged))
        // An ignored file does not mark its folder.
        #expect(index.state(of: "logs") == nil)
        // "src" is not "sr" nor "srcs".
        #expect(index.state(of: "sr") == nil)
        #expect(index.state(of: "srcs") == nil)
    }

    @Test func everythingInsideAnUntrackedOrIgnoredFolderHasItsState() {
        #expect(index.state(of: "drafts") == .entry(.untracked))
        #expect(index.state(of: "drafts/2026/any.txt") == .entry(.untracked))
        #expect(index.state(of: "tools/scratch/x") == .entry(.untracked))
        #expect(index.state(of: "build") == .entry(.ignored))
        #expect(index.state(of: "build/debug/bifora.o") == .entry(.ignored))
        // A changed file is not a folder: nothing is "inside" it.
        #expect(index.state(of: "a.txt/x") == nil)
    }

    @Test func namesThatDifferOnlyInUnicodeFormAreTheSame() {
        var status = GitStatus()
        // Composed in git, decomposed as some volumes give names back.
        status.entries = [GitEntry(path: "caff\u{E8}/per\u{F2}.txt", state: .untracked)]
        let index = GitStateIndex(status)
        #expect(index.state(of: "caffe\u{300}") == .folder(.unstaged))
        #expect(index.state(of: "caffe\u{300}/pero\u{300}.txt") == .entry(.untracked))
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
        let index = GitStateIndex(status)
        #expect(index.state(of: location.prefix + "renamed.txt") == .entry(.changed(staged: .renamed, unstaged: nil)))
        #expect(index.state(of: location.prefix + "trace.log") == .entry(.ignored))
        #expect(index.state(of: "src") == .folder(.staged))
        #expect(index.state(of: "fresh/inside/x.txt") == .entry(.untracked))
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

    /// The entries of the status, as "XY path" with dots for "unchanged".
    private func short(_ box: Sandbox) throws -> [String] {
        try Git.status(of: box.root).entries.map { entry in
            switch entry.state {
            case .changed(let staged, let unstaged):
                return "\(staged?.rawValue ?? ".")\(unstaged?.rawValue ?? ".") \(entry.path)"
            case .conflicted: return "UU \(entry.path)"
            case .untracked: return "?? \(entry.path)"
            case .ignored: return "!! \(entry.path)"
            }
        }.sorted()
    }

    @Test func stagesFilesFoldersAndDeletions() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try box.file("a.txt", "changed")
        try box.file("new.txt", "n")
        try box.file("src/b.txt", "changed")
        try box.file("src/more/x.txt", "x")
        try FileManager.default.removeItem(at: box.url("src/però è così.txt"))
        #expect(try short(box) == [".D src/però è così.txt", ".M a.txt", ".M src/b.txt", "?? new.txt", "?? src/more"])

        try Git.stage(["a.txt", "new.txt"], in: box.root)
        #expect(try short(box) == [".D src/però è così.txt", ".M src/b.txt", "?? src/more", "A. new.txt", "M. a.txt"])

        // A folder stands for what is inside, deleted files included.
        try Git.stage(["src"], in: box.root)
        #expect(try short(box) == [
            "A. new.txt", "A. src/more/x.txt", "D. src/però è così.txt", "M. a.txt", "M. src/b.txt",
        ])
        try Git.stage([], in: box.root)
    }

    @Test func takesNamesAsTheyAre() throws {
        let box = try Sandbox()
        try makeRepository(box)
        // As a pattern this name would match the other file too.
        try box.file("we[i]rd*.txt", "x")
        try box.file("weird-other.txt", "x")
        try Git.stage(["we[i]rd*.txt"], in: box.root)
        #expect(try short(box) == ["?? weird-other.txt", "A. we[i]rd*.txt"])
        try Git.unstage(["we[i]rd*.txt"], in: box.root)
        #expect(try short(box) == ["?? we[i]rd*.txt", "?? weird-other.txt"])
    }

    @Test func refusesToStageAnIgnoredFile() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try box.file("trace.log", "l")
        #expect(throws: GitError.self) { try Git.stage(["trace.log"], in: box.root) }
    }

    @Test func stagesEverythingAndUnstages() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try box.file("a.txt", "changed")
        try box.file("src/b.txt", "changed")
        try box.file("new.txt", "n")
        try FileManager.default.removeItem(at: box.url("src/però è così.txt"))
        try Git.stageAll(in: box.root)
        #expect(try short(box) == ["A. new.txt", "D. src/però è così.txt", "M. a.txt", "M. src/b.txt"])

        try Git.unstage(["a.txt", "src"], in: box.root)
        #expect(try short(box) == [".D src/però è così.txt", ".M a.txt", ".M src/b.txt", "A. new.txt"])
        // The files themselves are untouched.
        #expect(box.read("a.txt") == "changed")
        // An untracked path is none of its business.
        try box.file("other.txt", "o")
        #expect(throws: GitError.self) { try Git.unstage(["other.txt"], in: box.root) }
    }

    @Test func unstagesBeforeTheFirstCommit() throws {
        let box = try Sandbox()
        try git(box, "init", "-q")
        try box.file("a.txt", "a")
        try box.file("dir/b.txt", "b")
        try Git.stageAll(in: box.root)
        #expect(try short(box) == ["A. a.txt", "A. dir/b.txt"])
        try Git.unstage(["dir"], in: box.root)
        #expect(try short(box) == ["?? dir", "A. a.txt"])
        #expect(box.exists("dir/b.txt"))
    }

    /// Identity and signing for the commits made through `Git.commit`,
    /// which reads them from the configuration of the repository.
    private func configure(_ box: Sandbox) throws {
        try git(box, "config", "user.name", "Test")
        try git(box, "config", "user.email", "test@example.com")
        try git(box, "config", "commit.gpgsign", "false")
        try git(box, "config", "core.hooksPath", "/dev/null")
    }

    @Test func commitsWhatIsStaged() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        try box.file("a.txt", "changed")
        try box.file("src/b.txt", "changed")
        try Git.stage(["a.txt"], in: box.root)

        let message = "Change a\n\n# not a comment\n-m is not an option here"
        let name = try Git.commit(message: message, in: box.root)
        #expect(name.count >= 7)
        #expect(try git(box, "log", "-1", "--format=%B").trimmingCharacters(in: .whitespacesAndNewlines) == message)
        #expect(try git(box, "log", "-1", "--format=%h").trimmingCharacters(in: .whitespacesAndNewlines) == name)
        // What was not staged is still to commit.
        #expect(try short(box) == [".M src/b.txt"])
    }

    @Test func refusesACommitWithNothingStaged() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        try box.file("a.txt", "changed")
        #expect(throws: GitError.self) { try Git.commit(message: "nothing", in: box.root) }
        #expect(try git(box, "log", "--format=%s") == "one\n")
    }

    @Test func reportsWhatAHookSaysWhenItRefuses() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        let hook = try box.file("hooks/pre-commit", "#!/bin/sh\necho 'the tests fail' >&2\nexit 1\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        try git(box, "config", "core.hooksPath", box.url("hooks").path)
        try box.file("a.txt", "changed")
        try Git.stage(["a.txt"], in: box.root)
        #expect(throws: GitError.failed("the tests fail")) { try Git.commit(message: "refused", in: box.root) }
    }

    @Test func readsTheLog() {
        let record = { (fields: [String]) in fields.joined(separator: "\u{1F}") + "\0" }
        let commits = Git.parseLog(Data((
            record(["aaaa1111", "aaaa", "Ada Lovelace", "1700000000", "HEAD -> main, origin/main, tag: v1.0", "Fix: the parser"])
            + record(["bbbb2222", "bbbb", "Bob", "1600000000", "", "A subject\u{1F}with a separator in it"])
            + "broken record\0").utf8))
        #expect(commits == [
            GitCommit(
                hash: "aaaa1111", shortHash: "aaaa", subject: "Fix: the parser", author: "Ada Lovelace",
                date: Date(timeIntervalSince1970: 1_700_000_000), refs: ["HEAD -> main", "origin/main", "tag: v1.0"]),
            GitCommit(
                hash: "bbbb2222", shortHash: "bbbb", subject: "A subject\u{1F}with a separator in it", author: "Bob",
                date: Date(timeIntervalSince1970: 1_600_000_000)),
        ])
        #expect(Git.parseLog(Data()).isEmpty)
    }

    /// A repository with three commits: the second renames a file, the
    /// third changes another.
    private func makeHistory(_ box: Sandbox) throws {
        try makeRepository(box)
        try configure(box)
        try git(box, "mv", "src/b.txt", "src/renamed.txt")
        try git(box, "commit", "-q", "-m", "two: rename b")
        try box.file("a.txt", "a changed\n")
        try git(box, "commit", "-q", "-am", "three: change a")
        try git(box, "tag", "v1")
    }

    @Test func listsTheHistory() throws {
        let box = try Sandbox()
        try makeHistory(box)
        let all = try Git.log(limit: 100, in: box.root)
        #expect(all.map(\.subject) == ["three: change a", "two: rename b", "one"])
        #expect(all[0].author == "Test")
        #expect(all[0].hash.count == 40)
        #expect(all[0].hash.hasPrefix(all[0].shortHash))
        #expect(all[0].refs.contains("HEAD -> main"))
        #expect(all[0].refs.contains("tag: v1"))
        #expect(all[1].refs.isEmpty)
        #expect(abs(all[0].date.timeIntervalSinceNow) < 120)

        #expect(try Git.log(limit: 2, in: box.root).count == 2)
        // Of a file, of a folder, and through a rename.
        #expect(try Git.log(["a.txt"], limit: 100, in: box.root).map(\.subject) == ["three: change a", "one"])
        #expect(try Git.log(["src"], limit: 100, in: box.root).map(\.subject) == ["two: rename b", "one"])
        #expect(try Git.log(["src/renamed.txt"], limit: 100, in: box.root).map(\.subject) == ["two: rename b"])
        #expect(try Git.log(["src/renamed.txt"], follow: true, limit: 100, in: box.root).map(\.subject)
            == ["two: rename b", "one"])
        #expect(try Git.log(["no such file"], limit: 100, in: box.root).isEmpty)
    }

    @Test func aRepositoryWithoutCommitsHasNoHistory() throws {
        let box = try Sandbox()
        try git(box, "init", "-q")
        #expect(try Git.log(limit: 10, in: box.root).isEmpty)
    }

    @Test func exportsACommitAsAnArchive() throws {
        let box = try Sandbox()
        try makeHistory(box)
        let first = try #require(try Git.log(limit: 100, in: box.root).last)
        let archive = box.url("out/first commit.tar")
        try box.dir("out")
        try Git.export(first.hash, to: archive, in: box.root)

        // The files as they were then: before the rename and the change.
        let listing = try Archive.list(archive)
        let names = try Archive.items(at: ArchiveLocation(archive: archive, innerPath: "src"), showHidden: true)
            .map(\.name).sorted()
        #expect(names == ["b.txt", "però è così.txt"])
        #expect(listing.entries.contains { $0.path == "a.txt" })
        try ArchiveJob.extract(archive, paths: ["a.txt"], to: box.url("out")).run()
        #expect(box.read("out/a.txt") == "a")
        #expect(box.read("a.txt") == "a changed\n")
        // Nothing half-written is left beside it.
        #expect(box.names("out").sorted() == ["a.txt", "first commit.tar"])

        #expect(throws: GitError.self) { try Git.export("nosuchcommit", to: box.url("out/x.tar"), in: box.root) }
        #expect(!box.exists("out/x.tar"))
    }

    @Test func showsACommitAsAPatch() throws {
        let box = try Sandbox()
        try makeHistory(box)
        let commits = try Git.log(limit: 100, in: box.root)
        let third = try Git.show(commits[0].hash, in: box.root)
        #expect(third.contains("three: change a"))
        #expect(third.contains("Author: Test <test@example.com>"))
        #expect(third.contains("+a changed"))
        let first = try Git.show(commits[2].hash, paths: ["a.txt"], in: box.root)
        #expect(first.contains("+++ b/a.txt"))
        #expect(!first.contains("src/b.txt"))
    }

    @Test func showsDifferences() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try box.file("a.txt", "in the index")
        try Git.stage(["a.txt"], in: box.root)
        try box.file("a.txt", "in the working tree")
        try box.file("src/b.txt", "changed")
        try box.file("new.txt", "brand new\n")

        let staged = try Git.diff(["a.txt"], staged: true, in: box.root)
        #expect(staged.contains("+in the index"))
        #expect(!staged.contains("working tree"))
        let unstaged = try Git.diff(["a.txt"], staged: false, in: box.root)
        #expect(unstaged.contains("-in the index"))
        #expect(unstaged.contains("+in the working tree"))
        #expect(!unstaged.contains("src/b.txt"))

        // No path: every change. A folder: what is inside.
        #expect(try Git.diff([], staged: false, in: box.root).contains("src/b.txt"))
        #expect(try Git.diff(["src"], staged: false, in: box.root).contains("+changed"))
        #expect(try Git.diff(["src"], staged: true, in: box.root).isEmpty)

        let added = try Git.diffOfUntracked("new.txt", in: box.root)
        #expect(added.contains("new file mode"))
        #expect(added.contains("+brand new"))
    }
}
