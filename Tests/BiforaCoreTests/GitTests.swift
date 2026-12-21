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

    @Test func knowsTheSettingsThatRunCommands() {
        #expect(Git.runsCommand("core.fsmonitor", "touch /tmp/x"))
        #expect(!Git.runsCommand("core.fsmonitor", "true"))
        #expect(!Git.runsCommand("core.fsmonitor", "0"))
        #expect(Git.runsCommand("filter.Mine.clean", "cat"))
        #expect(Git.runsCommand("filter.a.b.process", "x"))
        #expect(Git.runsCommand("diff.pdf.textconv", "pdftotext"))
        #expect(Git.runsCommand("merge.ours.driver", "true"))
        #expect(!Git.runsCommand("filter.lfs.required", "true"))
        #expect(!Git.runsCommand("filter.x.clean", ""))
        #expect(!Git.runsCommand("user.name", "fsmonitor"))
    }

    @Test func findsTheCommandsOfARepositoryAndOfItsSubmodules() throws {
        let box = try Sandbox()
        try box.dir("top")
        try box.dir("sub")
        try git(box, "init", "-q", in: "sub")
        try git(box, "commit", "-q", "--allow-empty", "-m", "s", in: "sub")
        try git(box, "init", "-q", in: "top")
        // Without commits yet, and with nothing that runs.
        #expect(Git.riskyConfiguration(of: box.url("top")) == [])
        try git(box, "-c", "protocol.file.allow=always", "submodule", "add", "-q", box.url("sub").path, "sub", in: "top")
        try git(box, "commit", "-q", "-m", "one", in: "top")
        #expect(Git.riskyConfiguration(of: box.url("top")) == [])

        try git(box, "config", "filter.x.clean", "touch pwned; cat", in: "top/sub")
        #expect(Git.riskyConfiguration(of: box.url("top")) == ["filter.x.clean=touch pwned; cat"])
        try git(box, "config", "core.fsmonitor", "touch pwned", in: "top")
        #expect(Git.riskyConfiguration(of: box.url("top")) == ["core.fsmonitor=touch pwned"])
        #expect(!FileManager.default.fileExists(atPath: box.url("top/pwned").path))
        #expect(!FileManager.default.fileExists(atPath: box.url("top/sub/pwned").path))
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
    private func configure(_ box: Sandbox, in folder: String = "") throws {
        try git(box, "config", "user.name", "Test", in: folder)
        try git(box, "config", "user.email", "test@example.com", in: folder)
        try git(box, "config", "commit.gpgsign", "false", in: folder)
        try git(box, "config", "core.hooksPath", "/dev/null", in: folder)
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

    /// A merge of `side` into `main` stopped on a conflict in `src/b.txt`.
    private func makeConflict(_ box: Sandbox) throws {
        try makeRepository(box)
        try configure(box)
        try git(box, "checkout", "-q", "-b", "side")
        try box.file("src/b.txt", "side\n")
        try git(box, "commit", "-q", "-am", "side")
        try git(box, "checkout", "-q", "main")
        try box.file("src/b.txt", "main\n")
        try git(box, "commit", "-q", "-am", "main")
        _ = try Git.run(Self.neutral + ["merge", "-q", "side"], in: box.root)
    }

    @Test func refusesToStageConflictMarkers() throws {
        let box = try Sandbox()
        try makeConflict(box)
        try box.file("a.txt", "changed")
        #expect(throws: GitError.self) { try Git.stageAll(in: box.root) }
        #expect(throws: GitError.self) { try Git.stage(["src/b.txt"], in: box.root) }
        #expect(throws: GitError.self) { try Git.stage(["src"], in: box.root) }
        #expect(try short(box) == [".M a.txt", "UU src/b.txt"])
        // The rest of the repository is not held back.
        try Git.stage(["a.txt"], in: box.root)
        #expect(try short(box) == ["M. a.txt", "UU src/b.txt"])

        // One marker left behind is enough, whatever the line endings.
        try box.file("src/b.txt", "main\r\n>>>>>>> side\r\n")
        #expect(throws: GitError.self) { try Git.stageAll(in: box.root) }
        // Put right by hand, it is staged as any other.
        try box.file("src/b.txt", "both\n")
        try Git.stageAll(in: box.root)
        #expect(try short(box) == ["M. a.txt", "M. src/b.txt"])
    }

    @Test func stagesMarkersOfAFileNotInConflict() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try box.file("a.txt", "<<<<<<< an example\n")
        try Git.stageAll(in: box.root)
        #expect(try short(box) == ["M. a.txt"])
    }

    @Test func completesAMergeThatChangesNothing() throws {
        let box = try Sandbox()
        try makeConflict(box)
        var status = try Git.status(of: box.root)
        #expect(status.isMerging && status.canCommit && status.commitsEverything)

        // Resolved with the lines of the branch checked out: nothing differs.
        try box.file("src/b.txt", "main\n")
        try Git.stage(["src/b.txt"], in: box.root)
        status = try Git.status(of: box.root)
        #expect(status.changeCount == 0)
        #expect(status.isMerging && status.canCommit && !status.commitsEverything)

        try Git.commit(message: "merge side", in: box.root)
        status = try Git.status(of: box.root)
        #expect(!status.isMerging && !status.canCommit)
        #expect(try git(box, "log", "-1", "--format=%P").split(separator: " ").count == 2)
    }

    @Test func abandonsAMerge() throws {
        let box = try Sandbox()
        try makeConflict(box)
        try Git.abort(.merge, in: box.root)
        let status = try Git.status(of: box.root)
        #expect(status.pending == nil && status.changeCount == 0)
        #expect(box.read("src/b.txt") == "main\n")
    }

    /// A rebase of `main` on `side` stopped on a conflict in `src/b.txt`.
    private func makeRebaseConflict(_ box: Sandbox) throws {
        try makeConflict(box)
        try git(box, "merge", "--abort")
        _ = try Git.run(Self.neutral + ["rebase", "-q", "side"], in: box.root)
    }

    @Test func goesOnWithARebaseOrAbandonsIt() throws {
        let box = try Sandbox()
        try makeRebaseConflict(box)
        var status = try Git.status(of: box.root)
        #expect(status.pending == .rebase && !status.isMerging && !status.canAmend)
        // With the conflict open it does not go on.
        #expect(try !Git.resume(.rebase, in: box.root).succeeded)

        try Git.abort(.rebase, in: box.root)
        status = try Git.status(of: box.root)
        #expect(status.pending == nil && status.branch == "main")
        #expect(box.read("src/b.txt") == "main\n")

        _ = try Git.run(Self.neutral + ["rebase", "-q", "side"], in: box.root)
        try box.file("src/b.txt", "both\n")
        try Git.stage(["src/b.txt"], in: box.root)
        #expect(try Git.resume(.rebase, in: box.root).succeeded)
        status = try Git.status(of: box.root)
        #expect(status.pending == nil && status.branch == "main" && status.canAmend)
        #expect(try git(box, "log", "--format=%s") == "main\nside\none\n")
    }

    @Test func goesOnWithARebaseThatChangesNothing() throws {
        let box = try Sandbox()
        try makeRebaseConflict(box)
        try box.file("src/b.txt", "side\n")
        try Git.stage(["src/b.txt"], in: box.root)
        #expect(try Git.resume(.rebase, in: box.root).succeeded)
        #expect(try Git.status(of: box.root).pending == nil)
        #expect(try git(box, "log", "--format=%s") == "side\none\n")
    }

    @Test func mergesABranch() throws {
        let box = try Sandbox()
        try makeConflict(box)
        try Git.abort(.merge, in: box.root)
        // One that stops on a conflict, one that does not, one that is not there.
        #expect(try !Git.merge("side", in: box.root).succeeded)
        #expect(try Git.status(of: box.root).isMerging)
        try Git.abort(.merge, in: box.root)

        try git(box, "switch", "-q", "-c", "topic", "HEAD~1")
        try box.file("topic.txt", "t")
        try git(box, "add", "-A")
        try git(box, "commit", "-q", "-m", "topic")
        try git(box, "switch", "-q", "main")
        #expect(try Git.merge("topic", in: box.root).succeeded)
        #expect(box.exists("topic.txt"))
        #expect(try git(box, "log", "-1", "--format=%s") == "Merge branch 'topic'\n")
        #expect(try !Git.merge("nowhere", in: box.root).succeeded)
        #expect(throws: GitError.self) { try Git.merge("--abort", in: box.root) }
    }

    @Test func appliesAndUndoesACommit() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        try git(box, "switch", "-q", "-c", "topic")
        try box.file("topic.txt", "t")
        try git(box, "add", "-A")
        try git(box, "commit", "-q", "-m", "topic")
        let commit = try #require(try Git.log(limit: 1, in: box.root).first)
        try git(box, "switch", "-q", "main")
        try git(box, "commit", "-q", "--allow-empty", "-m", "two")

        // The history of a branch that is not checked out.
        #expect(try Git.log(of: "topic", limit: 10, in: box.root).map(\.subject) == ["topic", "one"])
        #expect(try Git.log(limit: 10, in: box.root).map(\.subject) == ["two", "one"])
        #expect(throws: GitError.self) { try Git.log(of: "nowhere", limit: 10, in: box.root) }

        #expect(try Git.replay(.cherryPick, commit: commit.hash, in: box.root).succeeded)
        #expect(box.exists("topic.txt"))
        // Again: there is nothing to add, and nothing is left halfway.
        try box.file("a.txt", "not committed")
        #expect(try !Git.replay(.cherryPick, commit: commit.hash, in: box.root).succeeded)
        #expect(try Git.status(of: box.root).pending == nil)
        #expect(box.read("a.txt") == "not committed")

        #expect(try Git.replay(.revert, commit: commit.hash, in: box.root).succeeded)
        #expect(!box.exists("topic.txt"))
        #expect(try Git.log(limit: 1, in: box.root).first?.subject == "Revert \"topic\"")
        #expect(try !Git.replay(.revert, commit: commit.hash, in: box.root).succeeded)
        #expect(try Git.status(of: box.root).pending == nil)
    }

    @Test func aCherryPickInConflictGoesOnOrIsAbandoned() throws {
        let box = try Sandbox()
        try makeConflict(box)
        try Git.abort(.merge, in: box.root)
        #expect(try !Git.replay(.cherryPick, commit: "side", in: box.root).succeeded)
        #expect(try Git.status(of: box.root).pending == .cherryPick)
        // A second one does not throw the first away.
        #expect(try !Git.replay(.cherryPick, commit: "side", in: box.root).succeeded)
        #expect(try Git.status(of: box.root).pending == .cherryPick)
        try Git.abort(.cherryPick, in: box.root)
        #expect(try Git.status(of: box.root).pending == nil)

        _ = try Git.replay(.cherryPick, commit: "side", in: box.root)
        try box.file("src/b.txt", "both\n")
        try Git.stage(["src/b.txt"], in: box.root)
        #expect(try Git.resume(.cherryPick, in: box.root).succeeded)
        #expect(try Git.log(limit: 1, in: box.root).first?.subject == "side")
    }

    @Test func makesABranchAndTagsFromACommit() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        try git(box, "config", "tag.gpgSign", "false")
        #expect(try Git.tags(in: box.root).isEmpty)
        try git(box, "commit", "-q", "--allow-empty", "-m", "two")
        try Git.createTag("plain", message: " ", at: "HEAD~1", in: box.root)
        try Git.createTag("v1", message: "The first\n\nwith notes", in: box.root)
        #expect(try Set(Git.tags(in: box.root).map(\.name)) == ["plain", "v1"])
        #expect(try git(box, "log", "-1", "--format=%s", "plain") == "one\n")
        #expect(try git(box, "tag", "-l", "--format=%(contents:subject)", "v1") == "The first\n")
        #expect(throws: GitError.self) { try Git.createTag("v1", message: "", in: box.root) }
        #expect(throws: GitError.self) { try Git.createTag("--list", message: "", in: box.root) }

        #expect(throws: GitError.self) { try Git.pushTag("v1", in: box.root) }
        try git(box, "init", "-q", "--bare", "remote.git")
        try git(box, "remote", "add", "elsewhere", box.url("remote.git").path)
        #expect(try Git.pushTag("v1", in: box.root).succeeded)
        #expect(try git(box, "ls-remote", "--tags", "--refs", "elsewhere").hasSuffix("refs/tags/v1\n"))
        try Git.deleteTag("v1", in: box.root)
        #expect(try Git.tags(in: box.root).map(\.name) == ["plain"])

        try Git.createBranch("old", from: "HEAD~1", in: box.root)
        #expect(try Git.status(of: box.root).branch == "old")
        #expect(try Git.log(limit: 5, in: box.root).map(\.subject) == ["one"])
    }

    @Test func stopsTrackingFilesThatStayOnDisk() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try Git.untrack(["a.txt", "src"], in: box.root)
        #expect(box.read("a.txt") == "a" && box.exists("src/b.txt"))
        #expect(try short(box) == [
            "?? a.txt", "?? src", "D. a.txt", "D. src/b.txt", "D. src/però è così.txt",
        ])
        try box.file("new.txt", "n")
        #expect(throws: GitError.self) { try Git.untrack(["new.txt"], in: box.root) }
    }

    @Test func amendsTheLastCommit() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        try box.file("a.txt", "changed")
        try Git.stage(["a.txt"], in: box.root)
        try Git.commit(message: "tow\n\nbody", in: box.root)
        #expect(try Git.lastCommit(in: box.root).message == "tow\n\nbody")

        // The message alone, then with a file that was left out.
        try Git.commit(message: "two", amend: true, in: box.root)
        try box.file("new.txt", "n")
        try Git.stage(["new.txt"], in: box.root)
        try Git.commit(message: "two", amend: true, in: box.root)
        #expect(try git(box, "log", "--format=%s") == "two\none\n")
        #expect(try git(box, "show", "--name-only", "--format=", "HEAD") == "a.txt\nnew.txt\n")

        #expect(try !Git.lastCommit(in: box.root).isOnRemote)
        try git(box, "init", "-q", "--bare", "remote.git")
        try git(box, "remote", "add", "origin", box.url("remote.git").path)
        try git(box, "push", "-q", "origin", "main")
        #expect(try Git.lastCommit(in: box.root).isOnRemote)
    }

    /// Stands in for the Trash: a folder git does not look at.
    private func bin(_ box: Sandbox) -> (URL) throws -> URL? {
        { url in
            let place = box.url(".git/trash/" + url.lastPathComponent)
            try FileManager.default.createDirectory(at: box.url(".git/trash"), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: place)
            return place
        }
    }

    @Test func discardsChangesKeepingThemInTheTrash() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        try box.file("we[i]rd*.txt", "w")
        try box.file("old.txt", "a file long enough to be seen as renamed\n")
        try Git.stageAll(in: box.root)
        try Git.commit(message: "two", in: box.root)

        try box.file("a.txt", "staged")
        try git(box, "mv", "old.txt", "renamed.txt")
        try box.file("added.txt", "added")
        try Git.stageAll(in: box.root)
        try box.file("a.txt", "on disk")
        try box.file("we[i]rd*.txt", "changed")
        try box.file("src/b.txt", "changed")
        try FileManager.default.removeItem(at: box.url("src/però è così.txt"))
        try box.file("fresh/one.txt", "1")
        try box.file("fresh/two.txt", "2")

        // Only what is asked for, and only one file of a new folder.
        try Git.discard(["a.txt", "fresh/one.txt", "src"], in: box.root, trash: bin(box))
        #expect(try short(box) == [".M we[i]rd*.txt", "?? fresh", "A. added.txt", "R. renamed.txt"])
        #expect(box.read("a.txt") == "a" && box.read("src/b.txt") == "b" && box.exists("src/però è così.txt"))
        #expect(box.read(".git/trash/a.txt") == "on disk" && box.read(".git/trash/b.txt") == "changed")
        #expect(box.exists("fresh/two.txt") && !box.exists("fresh/one.txt"))

        try Git.discard(["we[i]rd*.txt", "renamed.txt", "added.txt", "fresh"], in: box.root, trash: bin(box))
        #expect(try short(box) == [])
        #expect(box.exists("old.txt") && !box.exists("renamed.txt") && !box.exists("added.txt") && !box.exists("fresh"))
        #expect(box.read(".git/trash/added.txt") == "added" && box.exists(".git/trash/fresh/two.txt"))
    }

    @Test func aDiscardThatFailsPutsTheFilesBack() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try box.file("a.txt", "mine")
        try box.file("src/b.txt", "mine too")
        // Another git command holds the index.
        try box.file(".git/index.lock", "")
        #expect(throws: GitError.self) { try Git.discard(["a.txt"], in: box.root, trash: bin(box)) }
        #expect(box.read("a.txt") == "mine")
        try FileManager.default.removeItem(at: box.url(".git/index.lock"))

        // The second file cannot go to the Trash: the first comes back.
        struct NoTrash: Error {}
        let trash = bin(box)
        #expect(throws: NoTrash.self) {
            try Git.discard(["a.txt", "src"], in: box.root, trash: { url in
                if url.lastPathComponent == "b.txt" { throw NoTrash() }
                return try trash(url)
            })
        }
        #expect(box.read("a.txt") == "mine" && box.read("src/b.txt") == "mine too")
    }

    @Test func discardLeavesConflictsAndSubmodulesAlone() throws {
        let box = try Sandbox()
        try makeConflict(box)
        #expect(Git.discardable(["src"], status: try Git.status(of: box.root), in: box.root).restored.isEmpty)

        var status = GitStatus()
        status.entries = [GitEntry(path: "src", state: .changed(staged: nil, unstaged: .modified))]
        #expect(Git.discardable(["src"], status: status, in: box.root).restored.isEmpty)
    }

    @Test func seesAMergeInALinkedWorkingTree() throws {
        let box = try Sandbox()
        try makeConflict(box)
        try git(box, "merge", "--abort")
        try git(box, "worktree", "add", "-q", "-b", "other", "linked", "main")
        _ = try Git.run(Self.neutral + ["merge", "-q", "side"], in: box.url("linked"))
        #expect(try Git.status(of: box.url("linked")).isMerging)
        #expect(try !Git.status(of: box.root).isMerging)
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

    @Test func makesARepository() throws {
        let box = try Sandbox()
        try box.file("project/a.txt", "a")
        let project = box.url("project")
        #expect(Git.locate(project) == nil)
        try Git.initialize(project, ignoringSystemFiles: true)

        #expect(Git.locate(project)?.prefix == "")
        let status = try Git.status(of: project)
        #expect(status.branch?.isEmpty == false)
        #expect(status.commit == nil)
        #expect(box.read("project/.gitignore") == ".DS_Store\n")
        #expect(Set(status.entries.map(\.path)) == [".gitignore", "a.txt"])

        // A .gitignore that is already there is left as it is.
        try box.file("other/.gitignore", "mine\n")
        try Git.initialize(box.url("other"), ignoringSystemFiles: true)
        #expect(box.read("other/.gitignore") == "mine\n")
        try box.dir("bare")
        try Git.initialize(box.url("bare"))
        #expect(!box.exists("bare/.gitignore"))
        #expect(box.exists("bare/.git/HEAD"))
    }

    @Test func namesTheFolderOfAClone() {
        #expect(Git.cloneName(for: "git@github.com:me/project.git") == "project")
        #expect(Git.cloneName(for: "https://example.org/group/My Project.git/") == "My Project")
        #expect(Git.cloneName(for: "https://example.org/plain") == "plain")
        #expect(Git.cloneName(for: "/Users/me/repos/thing/.git") == "thing")
        #expect(Git.cloneName(for: "../origin.git") == "origin")
        #expect(Git.cloneName(for: "host:project") == "project")
        #expect(Git.cloneName(for: " backup.bundle\n") == "backup")
        #expect(Git.cloneName(for: "") == "repository")
        #expect(Git.cloneName(for: "https://example.org/") == "example.org")
    }

    @Test func clonesARepository() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        #expect(try Git.push(in: box.url("work")).succeeded)
        try box.dir("copies")
        let copies = box.url("copies")

        let report = try Git.clone("../origin.git", into: copies, name: "mine", cancellation: nil)
        #expect(report.succeeded, "\(report.output)")
        #expect(report.command == "git clone -- ../origin.git mine")
        #expect(box.read("copies/mine/a.txt") == "one\n")
        #expect(try Git.status(of: box.url("copies/mine")).upstream == "origin/main")

        // Where there is something already, git refuses and says why.
        let again = try Git.clone("../origin.git", into: copies, name: "mine")
        #expect(!again.succeeded)
        #expect(again.output.contains("already exists"))
        let missing = try Git.clone("../no-such.git", into: copies, name: "none")
        #expect(!missing.succeeded)
        #expect(!box.exists("copies/none"))

        #expect(throws: GitError.self) { try Git.clone("--upload-pack=x", into: copies, name: "x") }
        #expect(throws: GitError.self) { try Git.clone("../origin.git", into: copies, name: "a/b") }
        #expect(throws: GitError.self) { try Git.clone("../origin.git", into: copies, name: "") }
    }

    @Test func writesIgnorePatterns() {
        #expect(GitIgnore.pattern(for: "build", isDirectory: true) == "/build/")
        #expect(GitIgnore.pattern(for: "src/notes.txt", isDirectory: false) == "/src/notes.txt")
        #expect(GitIgnore.pattern(for: "we[i]rd*?.txt", isDirectory: false) == "/we\\[i]rd\\*\\?.txt")
        #expect(GitIgnore.pattern(for: "back\\slash", isDirectory: false) == "/back\\\\slash")
        #expect(GitIgnore.pattern(for: "ends with spaces  ", isDirectory: false) == "/ends with spaces\\ \\ ")
        #expect(GitIgnore.pattern(for: "#not a comment", isDirectory: false) == "/#not a comment")

        #expect(GitIgnore.adding(["/a", "/b/"], to: "") == "/a\n/b/\n")
        #expect(GitIgnore.adding(["/a", "/c"], to: "*.log\n/a\n") == "*.log\n/a\n/c\n")
        // A last line without its line break gets one first.
        #expect(GitIgnore.adding(["/a", "/a"], to: "*.log") == "*.log\n/a\n")
        #expect(GitIgnore.adding([], to: "*.log") == "*.log\n")
    }

    @Test func ignoresFilesAndFolders() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try box.file("notes [draft]*.txt", "n")
        try box.file("notes other.txt", "n")
        try box.file("cache/data.bin", "d")
        try box.file("src/local.cfg", "c")
        try box.file("ends with space ", "e")

        let added = try GitIgnore.add([
            ("notes [draft]*.txt", false), ("cache", true), ("src/local.cfg", false),
            ("ends with space ", false), ("build", true),
        ], in: box.root)
        // "build/" was there already, as written by hand.
        #expect(added == ["/notes \\[draft]\\*.txt", "/cache/", "/src/local.cfg", "/ends with space\\ ", "/build/"])
        #expect(box.read(".gitignore")?.hasPrefix("build/\n*.log\n/notes") == true)

        let states = Dictionary(uniqueKeysWithValues: try Git.status(of: box.root).entries.map { ($0.path, $0.state) })
        #expect(states["notes [draft]*.txt"] == .ignored)
        #expect(states["cache"] == .ignored)
        #expect(states["src/local.cfg"] == .ignored)
        #expect(states["ends with space "] == .ignored)
        // The pattern is the name, not a pattern: the other file is not caught.
        #expect(states["notes other.txt"] == .untracked)
        #expect(states[".gitignore"] == .changed(staged: nil, unstaged: .modified))

        // Asked again, nothing is written.
        #expect(try GitIgnore.add([("cache", true)], in: box.root).isEmpty)
        // With no .gitignore the file is made.
        try box.dir("fresh")
        try Git.initialize(box.url("fresh"))
        #expect(try GitIgnore.add([("x.txt", false), ("line\nbreak", false)], in: box.url("fresh")) == ["/x.txt"])
        #expect(box.read("fresh/.gitignore") == "/x.txt\n")
    }

    @Test func readsTheRemotes() {
        let remotes = Git.parseRemotes("""
            origin\tgit@example.com:me/project.git (fetch)
            origin\tgit@example.com:me/project.git (push)
            mirror\thttps://example.org/a b.git (fetch)
            mirror\tssh://example.org/push.git (push)
            nonsense

            """)
        #expect(remotes == [
            GitRemote(name: "origin", url: "git@example.com:me/project.git", pushURL: nil),
            GitRemote(name: "mirror", url: "https://example.org/a b.git", pushURL: "ssh://example.org/push.git"),
        ])
    }

    @Test func managesRemotes() throws {
        let box = try Sandbox()
        try makeRepository(box)
        #expect(try Git.remotes(in: box.root).isEmpty)
        try Git.addRemote("origin", url: "../origin.git", in: box.root)
        try Git.addRemote(" backup ", url: "https://example.org/x.git", in: box.root)
        #expect(try Git.remotes(in: box.root).map(\.name).sorted() == ["backup", "origin"])
        try Git.setRemoteURL("backup", url: "https://example.org/y.git", in: box.root)
        #expect(try Git.remotes(in: box.root).first { $0.name == "backup" }?.url == "https://example.org/y.git")
        try Git.removeRemote("backup", in: box.root)
        #expect(try Git.remotes(in: box.root).map(\.name) == ["origin"])

        // Nothing typed may be read by git as an option.
        #expect(throws: GitError.self) { try Git.addRemote("x", url: "--upload-pack=touch /tmp/x", in: box.root) }
        #expect(throws: GitError.self) { try Git.addRemote("-x", url: "u", in: box.root) }
        #expect(throws: GitError.self) { try Git.addRemote("", url: "u", in: box.root) }
        #expect(throws: GitError.self) { try Git.addRemote("origin", url: "again", in: box.root) }
    }

    /// `work` with one commit and `origin.git`, an empty repository to push to.
    private func makeWorkAndOrigin(_ box: Sandbox) throws {
        try git(box, "init", "-q", "--bare", "origin.git")
        try box.dir("work")
        try git(box, "init", "-q", in: "work")
        try configure(box, in: "work")
        try box.file("work/a.txt", "one\n")
        try git(box, "add", "-A", in: "work")
        try git(box, "commit", "-q", "-m", "one", in: "work")
        try Git.addRemote("origin", url: "../origin.git", in: box.url("work"))
    }

    @Test func pushesFetchesAndPulls() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        let work = box.url("work")

        // The first push makes the branch follow the remote one.
        let first = try Git.push(in: work)
        #expect(first.succeeded, "\(first.output)")
        #expect(first.command == "git push -u origin main")
        #expect(try Git.status(of: work).upstream == "origin/main")
        try box.file("work/a.txt", "two\n")
        try git(box, "commit", "-q", "-am", "two", in: "work")
        #expect(try Git.status(of: work).ahead == 1)
        let second = try Git.push(in: work)
        #expect(second.succeeded)
        #expect(second.command == "git push")
        #expect(second.output.contains("main -> main"))
        #expect(try Git.status(of: work).ahead == 0)

        // Someone else pushes a commit.
        try git(box, "clone", "-q", "origin.git", "other")
        try configure(box, in: "other")
        try box.file("other/b.txt", "theirs\n")
        try git(box, "add", "-A", in: "other")
        try git(box, "commit", "-q", "-m", "three", in: "other")
        #expect(try Git.push(in: box.url("other")).succeeded)

        // Fetch sees it; pull brings it in.
        #expect(try Git.status(of: work).behind == 0)
        #expect(try Git.fetch(in: work).succeeded)
        #expect(try Git.status(of: work).behind == 1)
        #expect(!box.exists("work/b.txt"))
        let pull = try Git.pull(in: work)
        #expect(pull.succeeded, "\(pull.output)")
        #expect(box.read("work/b.txt") == "theirs\n")
        #expect(try Git.status(of: work).behind == 0)
    }

    @Test func reportsAPushThatIsRefused() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        let work = box.url("work")
        #expect(try Git.push(in: work).succeeded)
        try git(box, "clone", "-q", "origin.git", "other")
        try configure(box, in: "other")
        try box.file("other/b.txt", "theirs\n")
        try git(box, "add", "-A", in: "other")
        try git(box, "commit", "-q", "-m", "theirs", in: "other")
        #expect(try Git.push(in: box.url("other")).succeeded)

        // Behind the remote: git says so, and nothing is thrown.
        try box.file("work/a.txt", "mine\n")
        try git(box, "commit", "-q", "-am", "mine", in: "work")
        let refused = try Git.push(in: work)
        #expect(!refused.succeeded)
        #expect(refused.output.contains("rejected"))
    }

    @Test func aPushNeedsARemoteToGoTo() throws {
        let box = try Sandbox()
        try makeRepository(box)
        #expect(throws: GitError.self) { try Git.push(in: box.root) }
        // Two remotes, none called origin: which one is not ours to guess.
        try Git.addRemote("one", url: "../one.git", in: box.root)
        try Git.addRemote("two", url: "../two.git", in: box.root)
        #expect(throws: GitError.self) { try Git.push(in: box.root) }
    }

    @Test func stopsACommandWhenCancelled() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        let cancellation = GitCancellation()
        cancellation.cancel()
        #expect(cancellation.isCancelled)
        #expect(throws: GitError.cancelled) { try Git.fetch(in: box.url("work"), cancellation: cancellation) }
    }

    @Test func listsCreatesSwitchesAndDeletesBranches() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        let work = box.url("work")
        #expect(try Git.push(in: work).succeeded)
        #expect(try Git.branches(in: work) == [
            GitBranch(name: "main", isRemote: false, isCurrent: true, upstream: "origin/main"),
            GitBranch(name: "origin/main", isRemote: true, isCurrent: false, upstream: nil),
        ])

        try Git.createBranch("topic/new idea".replacingOccurrences(of: " ", with: "-"), in: work)
        #expect(try Git.status(of: work).branch == "topic/new-idea")
        #expect(try Git.branches(in: work).first { $0.isCurrent }?.name == "topic/new-idea")
        try Git.switchBranch("main", in: work)
        #expect(try Git.status(of: work).branch == "main")
        // Nothing new on it: it goes without a question.
        try Git.deleteBranch("topic/new-idea", in: work)

        // A branch with a commit that is nowhere else is not thrown away
        // unless asked twice.
        try Git.createBranch("precious", in: work)
        try box.file("work/a.txt", "precious\n")
        try git(box, "commit", "-q", "-am", "precious", in: "work")
        try Git.switchBranch("main", in: work)
        #expect(box.read("work/a.txt") == "one\n")
        do {
            try Git.deleteBranch("precious", in: work)
            Issue.record("an unmerged branch was deleted")
        } catch {
            #expect(Git.isUnmerged(error))
        }
        try Git.deleteBranch("precious", force: true, in: work)
        #expect(try Git.branches(in: work).filter { !$0.isRemote }.map(\.name) == ["main"])

        #expect(throws: GitError.self) { try Git.switchBranch("no-such-branch", in: work) }
        #expect(throws: GitError.self) { try Git.createBranch("main", in: work) }
        #expect(throws: GitError.self) { try Git.createBranch("--orphan", in: work) }
        #expect(!Git.isUnmerged(GitError.failed("something else")))
    }

    @Test func refusesToSwitchOverChangesThatWouldBeLost() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        let work = box.url("work")
        try Git.createBranch("other", in: work)
        try box.file("work/a.txt", "on other\n")
        try git(box, "commit", "-q", "-am", "other", in: "work")
        try Git.switchBranch("main", in: work)
        try box.file("work/a.txt", "not committed\n")
        #expect(throws: GitError.self) { try Git.switchBranch("other", in: work) }
        #expect(box.read("work/a.txt") == "not committed\n")
        #expect(try Git.status(of: work).branch == "main")
    }

    @Test func followsABranchOfTheRemote() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        let work = box.url("work")
        #expect(try Git.push(in: work).succeeded)
        try Git.createBranch("topic", in: work)
        #expect(try Git.push(in: work).succeeded)

        try git(box, "clone", "-q", "origin.git", "other")
        let other = box.url("other")
        let remote = try Git.branches(in: other).filter(\.isRemote).map(\.name).sorted()
        #expect(remote == ["origin/main", "origin/topic"])
        try Git.trackBranch("origin/topic", in: other)
        let current = try #require(try Git.branches(in: other).first { $0.isCurrent })
        #expect(current.name == "topic")
        #expect(current.upstream == "origin/topic")
    }

    @Test func putsChangesAsideAndBringsThemBack() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        let work = box.url("work")
        #expect(try Git.stashes(in: work).isEmpty)
        try box.file("work/a.txt", "changed\n")
        try box.file("work/new.txt", "new\n")

        try Git.stash(message: "  half an idea ", in: work)
        // The working tree is as the last commit: new files went too.
        #expect(try Git.status(of: work).entries.isEmpty)
        #expect(box.read("work/a.txt") == "one\n")
        #expect(!box.exists("work/new.txt"))
        let stashes = try Git.stashes(in: work)
        #expect(stashes.map(\.name) == ["stash@{0}"])
        #expect(stashes[0].message == "On main: half an idea")
        #expect(abs(stashes[0].date.timeIntervalSinceNow) < 120)
        let patch = try Git.showStash("stash@{0}", in: work)
        #expect(patch.contains("+changed"))
        #expect(patch.contains("new.txt"))

        // Applied, it stays; dropped, it is gone.
        try Git.applyStash("stash@{0}", keep: true, in: work)
        #expect(box.read("work/a.txt") == "changed\n")
        #expect(box.read("work/new.txt") == "new\n")
        #expect(try Git.stashes(in: work).count == 1)
        try Git.dropStash("stash@{0}", in: work)
        #expect(try Git.stashes(in: work).isEmpty)

        // Without a message, and popped: back and gone in one step.
        try Git.stash(message: "", in: work)
        #expect(try Git.stashes(in: work).first?.message.hasPrefix("WIP on main") == true)
        try Git.applyStash("stash@{0}", keep: false, in: work)
        #expect(box.read("work/a.txt") == "changed\n")
        #expect(try Git.stashes(in: work).isEmpty)
        #expect(throws: GitError.self) { try Git.applyStash("stash@{0}", keep: false, in: work) }
    }

    @Test func putsAsideOnlyTheChosenFiles() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        for name in ["old", "gone", "other"] { try box.file("\(name).txt", "\(name)\n1\n2\n3\n") }
        try git(box, "add", "-A")
        try git(box, "commit", "-q", "-m", "two")
        // Staged elsewhere: not chosen, and must stay so.
        try box.file("other.txt", "staged\n")
        try git(box, "add", "other.txt")
        try git(box, "mv", "old.txt", "renamed.txt")
        try git(box, "rm", "-q", "gone.txt")
        try box.file("src/b.txt", "changed")
        try box.file("src/new [1].txt", "new")
        try box.file("a.txt", "mine")
        try git(box, "add", "a.txt")
        func state() throws -> [String] {
            try git(box, "status", "--porcelain", "-uall").split(separator: "\n").map(String.init).sorted()
        }
        let before = try state()

        // A folder, with a new file inside; a renamed and a deleted one, staged.
        try Git.stash(["src", "renamed.txt", "gone.txt"], message: " some ", in: box.root)
        #expect(try state() == ["M  a.txt", "M  other.txt"])
        #expect(box.read("old.txt")?.hasPrefix("old") == true)
        #expect(box.exists("gone.txt"))
        #expect(!box.exists("renamed.txt"))
        #expect(!box.exists("src/new [1].txt"))
        #expect(try Git.stashes(in: box.root).map(\.message).first?.hasSuffix("some") == true)
        let patch = try Git.showStash("stash@{0}", in: box.root)
        #expect(patch.contains("src/b.txt") && patch.contains("new [1].txt") && patch.contains("gone.txt"))
        #expect(!patch.contains("other.txt") && !patch.contains("a.txt b/a.txt"))

        // Nothing changed there: an error, and nothing moves.
        let between = try state()
        #expect(throws: GitError.self) { try Git.stash(["src"], message: "", in: box.root) }
        #expect(try state() == between)
        #expect(try Git.stashes(in: box.root).count == 1)

        // Only the index differs: git has nothing to put aside, and what is staged stays.
        try box.file("a.txt", "a")
        #expect(throws: GitError.self) { try Git.stash(["a.txt"], message: "", in: box.root) }
        #expect(try state() == ["M  other.txt", "MM a.txt"])
        try box.file("a.txt", "mine")

        // Back: every change is there again, though not all staged as before.
        try Git.applyStash("stash@{0}", keep: false, in: box.root)
        #expect(box.read("src/b.txt") == "changed" && box.read("src/new [1].txt") == "new")
        #expect(box.exists("renamed.txt") && !box.exists("gone.txt") && !box.exists("old.txt"))
        #expect(try state().count >= before.count)
    }

    @Test func putsAsideAFileWhileAnotherIsInConflict() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        try box.file("a.txt", "aside")
        try Git.stash(message: "", in: box.root)
        try box.file("a.txt", "committed")
        try git(box, "commit", "-q", "-am", "two")
        #expect(throws: GitError.self) { try Git.applyStash("stash@{0}", keep: true, in: box.root) }
        try box.file("src/b.txt", "changed")
        let conflict = box.read("a.txt")
        #expect(throws: GitError.self) { try Git.stash(["a.txt"], message: "", in: box.root) }
        try Git.stash(["src/b.txt", "a.txt"], message: "", in: box.root)
        #expect(box.read("src/b.txt") == "b")
        #expect(box.read("a.txt") == conflict)
        #expect(try Git.status(of: box.root).entries.map(\.state) == [.conflicted])
        #expect(try !Git.showStash("stash@{0}", in: box.root).contains("a.txt"))
    }

    @Test func saysWhoChangedEachLine() throws {
        let box = try Sandbox()
        try makeRepository(box)
        try configure(box)
        try box.file("però [x].txt", "one\r\n\r\nthree\r\n")
        try git(box, "add", "-A")
        try git(box, "commit", "-q", "-m", "First of these")
        try box.file("però [x].txt", "one\r\n\tsecond author 1\r\nthree\r\n")
        try git(box, "commit", "-q", "-am", "Second", "--author=Ada L. <ada@example.com>")
        try box.file("però [x].txt", "one\r\n\tsecond author 1\r\nthree\r\nnot yet")

        let lines = try Git.blame("però [x].txt", in: box.root)
        #expect(lines.map(\.text) == ["one", "\tsecond author 1", "three", "not yet"])
        #expect(lines.map { $0.commit?.subject } == ["First of these", "Second", "First of these", nil])
        #expect(lines[1].commit?.author == "Ada L.")
        #expect(lines[1].commit?.hash == (try Git.log(limit: 1, in: box.root).first?.hash))
        #expect(abs(lines[0].commit?.date.timeIntervalSinceNow ?? 999) < 120)

        try box.file("untracked.txt", "x")
        #expect(throws: GitError.self) { try Git.blame("untracked.txt", in: box.root) }
        try Data([0x89, 0x50, 0, 1, 2, 10, 0, 3]).write(to: box.url("picture.png"))
        try git(box, "add", "picture.png")
        #expect(throws: GitError.self) { try Git.blame("picture.png", in: box.root) }
        try box.file("empty.txt", "")
        try git(box, "add", "empty.txt")
        #expect(try Git.blame("empty.txt", in: box.root).isEmpty)
    }

    @Test(arguments: [
        ("git@github.com:owner/name.git", "https://github.com/owner/name"),
        ("github.com:owner/name", "https://github.com/owner/name"),
        ("ssh://git@git.example.com:2222/group/sub/name.git", "https://git.example.com/group/sub/name"),
        // Never the token that a clone may have left in the address.
        ("https://user:secret@github.com/owner/name.git/", "https://github.com/owner/name"),
        ("http://intranet:8080/owner/name", "http://intranet:8080/owner/name"),
        ("../origin.git", nil), ("/Volumes/x/a:b.git", nil), ("file:///tmp/a.git", nil),
        ("work:owner/name.git", nil), ("javascript://x.com/%0aalert(1)", nil), ("git@a.com/evil:x", nil), ("git@github.com:", nil),
    ] as [(String, String?)])
    func findsTheSiteOfARemote(address: String, site: String?) {
        #expect(Git.site(of: address)?.url?.absoluteString == site)
    }

    @Test func writesTheAddressOfAPageAsEachSiteDoes() throws {
        func pages(_ host: String) throws -> [String] {
            let site = try #require(Git.site(of: "git@\(host):o/n.git"))
            return [.files(ref: "main", isBranch: true, path: "a b#?.txt", isFolder: false),
                    .files(ref: "abc", isBranch: false, path: "", isFolder: true), .commit("abc"), .home]
                .compactMap { (page: Git.SitePage) in Git.url(page, on: site)?.absoluteString.replacingOccurrences(of: "https://\(host)/o/n", with: "") }
        }
        #expect(try pages("github.com") == ["/blob/main/a%20b%23%3F.txt", "/tree/abc", "/commit/abc", ""])
        #expect(try pages("gitlab.example.com") == ["/-/blob/main/a%20b%23%3F.txt", "/-/tree/abc", "/-/commit/abc", ""])
        #expect(try pages("bitbucket.org") == ["/src/main/a%20b%23%3F.txt", "/src/abc", "/commits/abc", ""])
        #expect(try pages("codeberg.org") == ["/src/branch/main/a%20b%23%3F.txt", "/src/commit/abc", "/commit/abc", ""])
    }

    @Test func opensOnlyWhatTheRemoteHas() throws {
        let box = try Sandbox()
        try makeWorkAndOrigin(box)
        let work = box.url("work")
        #expect(throws: GitError.self) { try Git.webPage(in: work) } // a folder of the disk is no site
        // Pushed to a folder, then said to be on a site: nothing goes out.
        func onSite(_ remote: String = "origin") throws {
            try Git.setRemoteURL(remote, url: "git@github.com:\(remote)/n.git", in: work)
        }
        try onSite()
        #expect(try Git.webPage(in: work).absoluteString == "https://github.com/origin/n")
        #expect(throws: GitError.self) { try Git.webPage(path: "a.txt", in: work) }
        try Git.setRemoteURL("origin", url: "../origin.git", in: work)
        try box.file("work/src/x.txt", "x")
        try git(box, "add", "-A", in: "work")
        try git(box, "commit", "-q", "-m", "x", in: "work")
        #expect(try Git.push(in: work).succeeded)
        try onSite()
        let pushed = try git(box, "rev-parse", "HEAD", in: "work").trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(try Git.webPage(in: work).absoluteString == "https://github.com/origin/n/tree/main")
        #expect(try Git.webPage(path: "src/x.txt", in: work).absoluteString == "https://github.com/origin/n/blob/main/src/x.txt")
        #expect(try Git.webPage(path: "src", in: work).absoluteString == "https://github.com/origin/n/tree/main/src")
        #expect(try Git.webPage(commit: pushed, in: work).absoluteString == "https://github.com/origin/n/commit/\(pushed)")

        // A branch that follows nothing: the same files, by their commit.
        try Git.createBranch("topic", in: work)
        #expect(try Git.webPage(path: "a.txt", in: work).absoluteString == "https://github.com/origin/n/blob/\(pushed)/a.txt")
        try box.file("work/new.txt", "n")
        try git(box, "add", "-A", in: "work")
        try git(box, "commit", "-q", "-m", "n", in: "work")
        let local = try git(box, "rev-parse", "HEAD", in: "work").trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(throws: GitError.self) { try Git.webPage(path: "new.txt", in: work) }
        #expect(throws: GitError.self) { try Git.webPage(commit: local, in: work) }
        // The remote that has the commit, not the first one.
        try git(box, "init", "-q", "--bare", "fork.git")
        try Git.addRemote("fork", url: "../fork.git", in: work)
        try git(box, "push", "-q", "fork", "topic", in: "work")
        try onSite("fork")
        #expect(try Git.webPage(commit: local, in: work).absoluteString == "https://github.com/fork/n/commit/\(local)")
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

extension GitRepositoryTests {
    @Test func readsTheListOfWorktrees() {
        let text = """
        worktree /work/app
        HEAD 1111111111111111111111111111111111111111
        branch refs/heads/main

        worktree /work/app-topic
        HEAD 2222222222222222222222222222222222222222
        branch refs/heads/topic/one
        locked reason given

        worktree /work/app-old
        HEAD 3333333333333333333333333333333333333333
        detached
        prunable gitdir file points to non-existent location

        """
        let trees = Git.parseWorktrees(text)
        #expect(trees.map(\.path.path) == ["/work/app", "/work/app-topic", "/work/app-old"])
        #expect(trees.map(\.branch) == ["main", "topic/one", nil])
        #expect(trees.map(\.isMain) == [true, false, false])
        #expect(trees.map(\.isLocked) == [false, true, false])
        #expect(trees.map(\.isPrunable) == [false, false, true])
        #expect(trees[0].head == "1111111111111111111111111111111111111111")
        #expect(Git.suggestedWorktreePath(for: "topic/one", beside: URL(fileURLWithPath: "/work/app")).path == "/work/app-topic-one")
    }

    @Test func addsListsAndRemovesWorktrees() throws {
        let box = try Sandbox()
        try box.dir("repo")
        try git(box, "init", "-q", in: "repo")
        try box.file("repo/a.txt", "one\n")
        try git(box, "add", "-A", in: "repo")
        try git(box, "commit", "-q", "-m", "one", in: "repo")
        let repo = box.url("repo")

        // A new branch in a new folder, and a branch that already exists.
        try Git.addWorktree(at: box.url("repo-topic"), branch: "topic", createBranch: true, in: repo)
        try git(box, "branch", "other", in: "repo")
        try Git.addWorktree(at: box.url("repo-other"), branch: "other", createBranch: false, in: repo)
        #expect(box.read("repo-topic/a.txt") == "one\n")
        var trees = try Git.worktrees(in: repo)
        #expect(trees.map { $0.path.resolvingSymlinksInPath().lastPathComponent } == ["repo", "repo-other", "repo-topic"])
        #expect(trees.map(\.branch) == ["main", "other", "topic"])
        // The same list from inside a linked working tree.
        #expect(try Git.worktrees(in: box.url("repo-topic")).count == 3)
        #expect(Git.locate(box.url("repo-topic"))?.root.lastPathComponent == "repo-topic")

        // A branch checked out elsewhere, and names git would read as options, are refused.
        #expect(throws: GitError.self) { try Git.addWorktree(at: box.url("again"), branch: "topic", createBranch: false, in: repo) }
        #expect(throws: GitError.self) { try Git.addWorktree(at: box.url("x"), branch: "-f", createBranch: true, in: repo) }

        // Changes not committed hold a removal back until it is forced.
        try box.file("repo-topic/new.txt", "draft\n")
        do {
            try Git.removeWorktree(box.url("repo-topic"), in: repo)
            Issue.record("a working tree with changes was removed")
        } catch {
            #expect(Git.isDirtyWorktree(error))
        }
        try Git.removeWorktree(box.url("repo-topic"), force: true, in: repo)
        #expect(!box.exists("repo-topic"))

        // A folder deleted by hand is forgotten by prune.
        try FileManager.default.removeItem(at: box.url("repo-other"))
        trees = try Git.worktrees(in: repo)
        #expect(trees.last?.isPrunable == true)
        try Git.pruneWorktrees(in: repo)
        #expect(try Git.worktrees(in: repo).count == 1)
    }
}

@Suite struct GitCompareTests {
    @Test func listsWhatChangedSinceACommit() throws {
        guard Git.executable != nil else { return }
        let box = try Sandbox()
        let root = box.root
        try box.file("a.txt", "one")
        try box.file("b.txt", "two")
        try box.file("docs/c.md", "three")
        try Git.initialize(root)
        _ = try Git.run(["-c", "user.email=t@example.com", "-c", "user.name=T", "add", "-A"], in: root)
        _ = try Git.run(["-c", "user.email=t@example.com", "-c", "user.name=T", "commit", "-qm", "first"], in: root)
        _ = try Git.run(["tag", "v1"], in: root)
        try box.file("a.txt", "one, changed")
        try FileManager.default.removeItem(at: box.url("b.txt"))
        try box.file("docs/new.md", "new")

        let commit = try Git.commit(named: "v1", in: root)
        #expect(commit.subject == "first")
        #expect(throws: GitError.self) { try Git.commit(named: "nope", in: root) }

        let all = try Git.changes(since: "v1", under: "", in: root)
        #expect(all.map(\.path) == ["a.txt", "b.txt", "docs/new.md"])
        #expect(all.map(\.change) == [.modified, .deleted, .added])
        #expect(try Git.changes(since: "v1", under: "docs", in: root).map(\.path) == ["docs/new.md"])
        #expect(try Git.contents(of: "a.txt", at: "v1", in: root) == Data("one".utf8))
        #expect(try Git.contents(of: "docs/new.md", at: "v1", in: root) == nil)
    }
}
