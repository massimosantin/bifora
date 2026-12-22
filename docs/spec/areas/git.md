# Git

## Purpose

Inside a Git repository the panels show the state of every file and of the
branch, and the Git menu stages, commits, discards changes, compares, browses
the history and talks to the remotes, with the `git` installed on the Mac and the user's
own configuration (constitution, principle 4). This area also covers the
window that resolves merge conflicts, worktrees, and the highlighting of
files changed lately, which helps to see what a build or an agent touched.
Copying files as context and the questions about secrets are in
[agents.md](agents.md).

## Concepts

- **Repository**: the Git repository the folder shown by the active panel
  is in, found from any of its subfolders. A linked worktree and a
  submodule are repositories of their own.
- **Worktree**: a folder of a repository with its own branch checked out;
  the first one is the **main** worktree.
- **Index**: what is staged, that is, what the next commit takes.
- **Mark**: the letters of `git status` shown for a row in the **Git
  column**.
- **Ref**: a branch, a tag, or a commit given by its hash or an expression
  such as `HEAD~3`.
- **History**: a list of commits shown in a panel instead of files.
- **Commit folder**: the files of one commit as they were, browsed as a
  read-only folder.
- **Changed files list**: the changed files of a repository shown as the
  list of a panel.
- **Conflict**: a place in a file where a merge, pull or stash stopped,
  between git's markers, with **ours** (the branch checked out) and
  **theirs** (the other side).
- **Operation stopped halfway**: a merge, rebase, cherry-pick or revert that
  git began and did not finish, usually because of a conflict.
- **Targets**: as in [panels.md](panels.md): the marked items, or the item
  under the cursor.

## Requirements

### What the panels show

- **GIT-01** A panel on a folder of this Mac inside a repository must show,
  at the end of its header, the branch, then `↑n` commits to push, `↓n` to
  pull and `●n` changed paths, each only when it is not zero. A detached
  HEAD shows the short commit in brackets; a repository with no commits
  shows its branch. Hovering over it says the repository path, the remote
  branch followed and the counts in words.
- **GIT-02** A Git column must follow the Name column, with the letters of
  `git status`: green for a staged change and orange for an unstaged one
  (M modified, A added, D deleted, R renamed, C copied, T type changed),
  both when a file has both; an orange `?` for untracked, a red `U` for a
  conflict. Clean files have no mark. The colours follow the theme
  (`appearance.md`).
- **GIT-03** A folder with changes inside must show a dot: red with a
  conflict, otherwise orange if something is not staged, green if
  everything is. An untracked folder shows `?` and so does every row
  inside it. Ignored files and folders, and every row inside an ignored
  folder, are dimmed like hidden files, with no mark.
- **GIT-04** Hovering over a mark must say what it means in words
  ("Staged: modified · Not staged: modified").
- **GIT-05** Marks and counts must follow the repository within a couple
  of seconds of a change made anywhere (Bifora, its command line, a
  terminal, another app), without touching the panel. Every panel and tab
  in the same repository shows the same state. Writes inside ignored
  folders must not make git run, and the panels stay responsive.
- **GIT-06** Outside a repository, in an archive and on a remote location
  there must be no Git column and no branch, and the Name column takes the
  room. A list of search results inside a repository keeps the column,
  with the state of each result.
- **GIT-07** Clicking the branch in a header must open the Branch menu
  (GIT-80) under it; right-clicking it must offer Status, Show Changed
  Files, Commit…, Fetch, Pull, Push and the Branch submenu.
- **GIT-08** Settings → For Developers → Git → Turn on the git features (off
  unless turned on) must bring and remove, at once and in every panel, all
  that this area describes: the Git menu with its keys in Keyboard Shortcuts
  and in the function-key bar, the Git buttons of the toolbar (also in
  Customize Toolbar), the Git submenu of the right click, the line of the
  Dock menu, the branch, the Git column and the dimming of ignored files.
  Turned on, the toolbar gets the Git buttons of a fresh installation. When
  `git` is missing, the option is dimmed and the page says that Xcode or the
  Command Line Tools install it; there are no marks and no Git commands.
- **GIT-09** The Dock menu must show the state of the repository of the
  active panel ([panels.md](panels.md), PAN-60): branch, number of changes,
  commits to push and to pull; choosing it opens Status (GIT-30).
- **GIT-110** No git command may run in a repository whose own configuration,
  or that of a submodule, makes git run a command (`core.fsmonitor`,
  filters, `textconv`, `core.sshCommand`, `gpg.program` and the like) until
  the user accepts those settings; what is in `~/.gitconfig` is the user's
  and does not count. A panel that enters it lists them and asks, with no
  key that confirms. A yes is kept for exactly those settings, a no until
  Bifora restarts; other settings ask again. Not accepted: no marks, no Git
  commands, Go to File and the searches list the files without git, and the
  cleanup of build folders leaves its folders unticked. Hooks are not in
  the question: they run for what the user does, never for a reading.

### The Git menu and making repositories

- **GIT-10** The commands of the Git menu must act on the repository of the
  active panel and on its targets. Inside a repository: Stage, Unstage and
  Add to .gitignore need a target (not `..`), Discard Changes… one with
  changes, as Stash Chosen Files… does (GIT-88), Stop Tracking… one that
  git tracks, Show Authors of the Lines exactly one, a file git tracks;
  Open on the Remote's Website takes one target or none; Stage All and
  Stash Changes… need a change; Commit… needs a
  change, a merge to complete (GIT-66) or a commit to amend (GIT-27);
  Continue and Abort need an operation stopped halfway (GIT-67); the
  commands of Commit under the Cursor need a commit of a history (GIT-47); Resolve Conflict… needs the cursor on a file in
  conflict; Create Repository… is dimmed.
- **GIT-11** In a folder of this Mac outside any repository only Create
  Repository… and Clone Repository… must be available; the Branch, Stash,
  Tags, Remotes and Worktree submenus hold one dimmed line saying that the active
  panel is not in a repository. In an archive or on a remote location
  every Git command is dimmed; in a list of results Create Repository… and
  Clone Repository… are. The Git buttons of the toolbar follow the same
  rules.
- **GIT-12** The right-click menu of a file or folder in a repository must
  have a Git submenu: Stage, Unstage, Discard Changes…, Stash Chosen
  Files…, Show Diff, Show History, Show Authors of the Lines (Blame), Open
  on the Remote's Website, Add to .gitignore, Stop Tracking…, Resolve
  Conflict….
- **GIT-13** Git commands of a window run one at a time: one asked for
  while another runs is refused with a beep.
- **GIT-14** Create Repository… must ask first, then make the folder shown
  a repository leaving its files as they are: it adds the hidden `.git`
  and, when there is none, a `.gitignore` that leaves out `.DS_Store`. The
  first branch is `main` unless the user's git configuration names
  another. The column and the branch appear, every file `?`.
- **GIT-15** Clone Repository… must ask for an address and for the name of
  the new folder, proposing the last part of the address without `.git`,
  and clone into the folder shown, with a sheet that can stop it. After it
  the cursor is on the new folder and git's words are in the output pane.
  A name that exists or an address that does not answer gives git's error
  in the output pane, which opens; nothing is left behind.
- **GIT-16** Add to .gitignore must write each target as an exact path from
  the root (`/name`, `/folder/`) into the `.gitignore` at the root of the
  repository, escaped so that it matches only that item (`*`, `[`, `\`,
  trailing spaces), never twice; ignored targets are skipped. When some
  were already tracked, which git goes on tracking, it must offer to stop
  (GIT-17).
- **GIT-17** Stop Tracking… must take the targets out of the index and leave
  them on disk; a folder stands for everything inside it. It asks first,
  saying that the next commit removes them from the repository and that who
  pulls it has them deleted. Untracked, ignored and conflicted targets are
  left out.

### Staging and committing

- **GIT-20** Stage (Ctrl+S) must add the changes of the targets to the
  index. A folder stands for everything inside it, deleted files included;
  ignored files are left out without a message; names with `*` or `[` are
  taken literally. The marks are cleared afterwards.
- **GIT-21** Unstage (Ctrl+U) must take back out of the index the targets
  that have something staged, also before the first commit; the files on
  disk are untouched and clean targets are left alone. The marks are
  cleared afterwards.
- **GIT-22** Stage All must stage every change of the repository, new and
  deleted files included.
- **GIT-23** Before Stage, Stage All or a commit of every change puts files
  that may hold secrets into the index, Bifora must name them and ask
  ([agents.md](agents.md), AGT-11).
- **GIT-24** Commit… (Shift+Cmd+K) must open a dialog that names the
  branch, counts the staged files and those with changes not staged
  (untracked and in conflict included), and takes a message of several
  lines: Return starts a new line, Cmd+Return commits, and Commit is
  dimmed while the message is empty.
- **GIT-25** Only what is staged must be committed, unless "Include every
  change, new files too" is ticked, which stages everything first. With
  nothing staged the box is ticked and cannot be unticked, unless the commit
  completes a merge (GIT-66); with nothing left unstaged it cannot be ticked.
- **GIT-26** A commit refused by git or by a hook (or without `user.name`)
  must show git's or the hook's message, and nothing is committed. After a
  commit the header counts one more commit to push.
- **GIT-27** The commit dialog must offer "Amend the last commit instead of
  making a new one", unless there is no commit yet or an operation is
  stopped halfway. Ticked, an empty message becomes that of the last commit,
  and nothing staged is needed; the new commit takes the place of the last
  one. With nothing to commit Commit… opens the dialog with the box ticked
  and fixed, its title saying that it amends. When the last commit is already
  on a branch of a remote, the dialog says that git will refuse the push.
- **GIT-28** Discard Changes… must take the targets back to the last commit,
  staged changes included: changed and deleted files as they were there, a
  renamed one under its old name, new files away. A folder stands for
  everything inside it. It asks first, saying how many go back and how many
  new ones leave the folder. The files as they are on disk must go to the
  Trash first; when one cannot, or git fails, everything is put back as it
  was and the error is shown. Files in conflict and submodules are left
  alone; ignored files are not touched, unless inside a new folder that goes.

### Seeing what changed

- **GIT-30** Status (Ctrl+T) must open a window named after the repository
  with the branch (or the commit, or "No commits"), how it stands with its
  remote branch (commits to send and to receive, or that it follows none),
  the counts of staged, not staged, untracked and conflicted files, then
  one row per changed path with its mark, its path and what changed in
  words: conflicts first, then staged, not staged, untracked. A renamed
  file shows where it was; a deleted one is listed.
- **GIT-31** The Status window must follow the repository while it is open,
  keeping the selection where it can. In a clean repository it says "No
  changes: the working tree is clean" with its buttons dimmed. Esc closes
  it; opened again from another repository, it shows that one.
- **GIT-32** In the Status window, Go to File (Return, double click) must
  show the file in the active panel with the cursor on it (a deleted file:
  its folder); Show in the Other Panel must fill the panel beside the one
  the command came from with the changed files list (GIT-33) and give it
  the focus. The right-click menu of a row offers Go to File, Stage,
  Unstage, Discard Changes… (GIT-28) and Copy Path.
- **GIT-33** Show Changed Files (Ctrl+G) must make the active panel list
  every changed file of the repository by its path from the root, in a tab
  named Changes with a header ending in "changed files"; `..` goes back to
  the root. The list follows the repository: committed files leave it,
  newly changed ones enter it. Files there can be marked, staged and
  compared as anywhere.
- **GIT-34** Show Diff (Option+F3) must open a window with the changes
  since the last commit of the targets, or on `..` of the whole folder
  shown, in sections Staged, Not staged and Untracked, coloured as a patch
  (added lines green, removed red). Untracked files are shown as added, the
  first 30 in full and the others counted; an untracked folder by its name.
  With nothing changed it says so. Cmd+F searches, Esc closes.
- **GIT-35** A patch too long to show must be cut, with a line saying to
  use `git diff` on the command line for the rest.
- **GIT-36** Show Authors of the Lines (Blame) must open a window of its own
  with the lines of the target as they are on disk, each after the short id
  of the commit that last changed it, its date, its author and the number of
  the line; a line changed since the last commit says "not committed". The
  commit is dimmed on the lines that follow one of the same commit, and its
  tooltip says its message. A click on the id shows that commit in the
  differences window, leaving this one open. Cmd+F searches, Esc closes. A
  file that is not text gives an error; one too long is cut as in GIT-35.

### History

- **GIT-40** Show History (Ctrl+L) must list commits in the other panel,
  which becomes active: newest first, up to the 2,000 most recent, one row
  each with short id, subject, branches and tags in brackets, and date. The
  tab is named History, the header ends with "history" (and says of what),
  only the Name and Date columns are shown, and the status line says who
  made the commit under the cursor and how many commits there are.
- **GIT-41** With targets it must be their history (only the commits that
  touched them), a single file followed through its renames; on `..`,
  that of the folder shown, the whole repository at its root. A
  repository with no commits gives an empty list.
- **GIT-42** Return (or a double click) on a commit must open its commit
  folder, `<repository> @ <commit>.tar`, read-only like an archive
  (`archives.md`): F3 views, F5 copies an old version out. From the
  history of a file it opens with the cursor on that file. Return on `..`
  at its top goes back to the history with the cursor on that commit.
- **GIT-43** Option+F3 on a commit must show its author, date, message and
  patch; in the history of a file, only that file. The right-click menu of
  a commit offers Open the Commit, Show Diff, Open on the Remote's Website
  (GIT-75), the commands of GIT-47, Copy Hash and Copy Message.
- **GIT-44** The rows of a history are commits, not files: copy, move,
  rename, new folder, delete, edit, marking and dragging must do nothing
  there, and their menu items are dimmed.
- **GIT-45** A history must follow the repository: after a commit or a
  switch of branch, from Bifora or elsewhere, it is read again within a
  couple of seconds. The cursor stays on its commit, also when a new branch
  or tag changes the row.
- **GIT-46** A commit folder must be kept for a week after it was last
  made, so that a tab left inside it opens there again at the next launch.
  A tab left on a history reopens on the folder of the repository.

- **GIT-47** On a commit of a history, the right-click menu and Git → Commit
  under the Cursor must offer: New Branch from Here…, which makes a branch
  from that commit and switches to it; New Tag Here… (GIT-87); Apply to the
  Current Branch (Cherry-Pick)…, which adds a commit with the same changes;
  Undo with a New Commit (Revert)…, which adds one that takes them out. The
  last two ask first, naming the commit and the branch, run as in GIT-70, are
  dimmed while an operation is stopped halfway, and stop on a conflict as a
  merge does (GIT-67). When the changes are already there, or already gone,
  git's message is shown and nothing is left halfway.
- **GIT-48** Show History of, in the Branch submenu, must list the other
  local branches and those of the remotes, and Show History in the submenu of
  a tag must be there: each shows, in the other panel, the history of the
  whole repository up to that branch or tag, without switching to it, with
  its name in the header.

### Comparing with a branch, tag or commit

- **GIT-50** Compare with Branch or Commit… must ask for a ref, proposing
  the last one used (`HEAD~1` the first time). A name that is no branch,
  tag or commit is refused with an error and the panels stay as they were.
- **GIT-51** The active panel must then list the files under its folder
  that differ from the ref: changed and new (untracked included). The
  header ends with "compared with" and the ref; the status line counts the
  files that differ, how many are new, and how many were removed.
- **GIT-52** The other panel must show the same folder as it was in the ref
  (a commit folder, GIT-42), removed files included, so that F3, F5 (an old
  version copied back) and Compare Folders work across.
- **GIT-53** Shift+F3 on a file of that list must compare `<ref>:<path>` on
  the left with the file as it is on the right (`viewer.md`); on a file
  that did not exist there, a message says that it is new.

### Resolving merge conflicts

- **GIT-60** After a merge, pull or stash stops in conflict, the files
  concerned show `U` (GIT-02). Resolve Conflict… (Git menu and the Git
  submenu of the right-click menu) must be enabled only with the cursor on
  a file in conflict.
- **GIT-61** It must open a window for that file showing one conflict at a
  time, "Conflict n of m": ours on the left and theirs on the right, each
  named as git names it ("Ours (HEAD)", "Theirs (feature)"); below, the
  resulting file as it stands, with the conflict shown marked and in view;
  and "Resolved: n of m". Cmd+Up and Cmd+Down move between conflicts.
- **GIT-62** Use Ours, Use Theirs, Both, Ours First and Both, Theirs First
  (Cmd+1 to Cmd+4) must decide the conflict shown and move to the next one
  still open. A conflict not decided keeps its markers in the result.
- **GIT-63** Save and Mark Resolved (Cmd+S), enabled once every conflict is
  decided, must write the file as shown, keeping its line endings and its
  last newline, and stage it, so that git counts it resolved; the window
  closes and the panel shows the new state. Esc closes the window without
  writing. Open in Editor opens the file with its markers in the editor of
  Settings, to finish by hand.
- **GIT-64** A file in conflict with no complete markers (already edited by
  hand, or a marker never closed) must not open the window: a message says
  there are no conflict markers and suggests staging it.
- **GIT-65** A file in conflict that still holds git's markers must not be
  staged, since staging tells git that it is resolved: Stage, Stage All and
  a commit of every change are refused with a message naming the files, and
  nothing is staged. Commit… says so before asking for the message. Files in
  conflict with no markers, and markers in files not in conflict, are staged
  as any other.
- **GIT-66** While a merge waits for its commit, Commit… must be available
  also when nothing differs from the last commit, as after resolving every
  conflict with ours; its dialog says that the commit completes the merge,
  and does not force "Include every change" once no file is in conflict. The
  Status window says that there is a merge to complete.
- **GIT-67** While an operation is stopped halfway, the Git menu must name it
  in two items. "Continue the Merge…" opens the dialog of Commit…; "Continue
  the Rebase" (or Cherry-Pick, Revert) goes on with the messages the commits
  have, with a Stop button and git's words in the output pane as in GIT-70,
  and may stop again at the next commit. "Abort the …" asks first, saying
  that what was resolved or staged since is lost, and takes the files and the
  branch back to before it began. The Status window names the operation.
  Otherwise both items are dimmed.

### Remotes: fetch, pull, push

- **GIT-70** Fetch, Pull and Push must run for the repository with a sheet
  that appears if it takes more than a moment and has a Stop button; Stop
  ends it without an error. Git's messages go to the output pane
  (`terminal.md`), which opens by itself only when git failed. The header
  counts follow.
- **GIT-71** Push, fetch, pull and clone must use the user's git, keys, ssh
  agent and credential helpers, and work when the same command works in
  the Terminal without typing anything; otherwise they show git's error.
  They never ask for a password, a passphrase or a new host key.
- **GIT-72** Pushing a branch that follows no remote branch must send it to
  `origin`, or to the only remote, and make it follow it from then on. With
  several remotes none of which is `origin`, or with none, an error says
  why.
- **GIT-73** A pull that stops on diverging work or a conflict must show
  git's own message; files in conflict then show `U`.
- **GIT-74** The Remotes submenu must list each remote with its address,
  each with Change Address… and Remove…, then Add Remote…, which asks for a
  name (`origin` proposed when free) and an address. Remove asks first and
  only makes the repository forget the remote. Names that git would read
  as options are refused. The list follows every change.

- **GIT-75** Open on the Remote's Website must open in the browser the page
  of the target, on `..` that of the folder shown, or on a commit of a
  history that of the commit. A file or folder is shown on the branch
  followed; when there is none, or it does not have the item, in the commit
  checked out, if a remote has it. What no remote has, as far as the last
  fetch or push knows, gives an error saying to push it first, except the
  root of the repository, which opens its home page. The address is made from
  that of the remote (`git@host:`, `ssh://` or `https://`), as GitHub,
  GitLab, Bitbucket, or Gitea, Forgejo and Codeberg write it; a user name, a
  password or a token in it must never be in the page opened. A remote on a
  disk, or named by an alias of the configuration of ssh, gives an error.

### Branches and stashes

- **GIT-80** The Branch submenu must list the local branches, the current
  one ticked (the branch it follows in its tooltip), or a dimmed line with
  the commit when HEAD is detached; a Remote Branches submenu with the
  branches of the remotes that have no local branch; New Branch…; the
  submenus Merge into “branch” (GIT-86) and Show History of (GIT-48); and a
  Delete Branch submenu with the other local branches.
- **GIT-81** Choosing a local branch must switch to it: the panels show its
  files and its name. Choosing a remote branch must make a local branch that
  follows it and switch to it. A switch git refuses (changes it would
  overwrite) shows git's refusal and changes nothing.
- **GIT-82** New Branch… must ask for a name and make the branch from the
  commit checked out, then switch to it. An empty name cancels; a name git
  would read as an option (`--x`) is refused.
- **GIT-83** Delete Branch must ask first, saying that it is deleted only
  here, not on the remotes. A branch with commits that are in no other
  branch asks again, more plainly, with Delete Anyway, before its commits
  are lost.
- **GIT-84** The Stash submenu must offer Stash Changes… (only with
  changes), which asks for an optional description and takes every change,
  new files included and ignored ones excluded, out of the working tree;
  and Pop the Latest Stash, dimmed when there is none.
- **GIT-85** Each stash must be listed with its description and date, with
  Apply and Keep, Pop, Show Diff (its patch in the differences window) and
  Delete…, which asks first and says it cannot be undone.
- **GIT-86** Merge into “branch” must list the other local branches and those
  of the remotes; choosing one asks first, naming both sides, then merges it
  into the branch checked out, as in GIT-70. The merge commit has the message
  git gives it. A merge that stops on a conflict shows git's message and
  leaves the files to resolve (GIT-60, GIT-67).
- **GIT-87** The Tags submenu must offer New Tag…, for the commit checked
  out, then list the tags, newest first, with their date. New Tag… asks for a
  name and for an optional message, with which the tag also keeps its author
  and date. Each tag has Show History (GIT-48), Push to the Remote, which
  sends it to `origin` or to the only remote (with several and no `origin`,
  an error says why), and Delete…, which asks first and deletes it only here.

- **GIT-88** Stash Chosen Files…, in the Stash submenu and in the right-click
  menu, must put aside only the changes of the targets, new, deleted and
  renamed files included, a folder standing for everything inside it, after
  asking for an optional description. Every other change stays as it is, and
  stays staged if it was. Files in conflict and submodules are left out. It
  is dimmed while an operation is stopped halfway. When git fails, the index
  is put back as it was.

### Worktrees

- **GIT-90** The Worktree submenu must list the worktrees of the repository
  with their branch (or commit) and folder, the one the active panel is in
  ticked; choosing one opens it in a new tab of the active panel. A locked
  worktree says so in its tooltip.
- **GIT-91** New Worktree… must ask for a branch and for a folder that must
  not exist, proposing `<repository>-<branch>` beside the main worktree.
  A name that is no branch makes a new branch from the commit checked out;
  a branch only on a remote is made to follow it; a local branch is checked
  out. The new worktree opens in a new tab. Git's refusal (a branch checked
  out elsewhere, a name read as an option) is shown.
- **GIT-92** Remove Worktree must list the other worktrees (not the main
  one, not the one shown) and remove the one chosen, its folder included,
  after a question saying that the branch and its commits stay. With
  changes not committed or new files in it, git refuses and a second
  question, with Remove Anyway, forces it.
- **GIT-93** A worktree whose folder was deleted by hand must be listed with
  "(folder gone)", dimmed, and Forget Worktrees That Are Gone must appear
  and make the repository forget it.

### Files changed lately

- **GIT-100** With Settings → For Developers → File → Highlight files changed
  lately (off unless turned on), in any folder, the rows of files modified
  within the period (last 5 or 15 minutes, last hour, last 4 or 24 hours;
  15 minutes unless changed) and of folders holding such files at any depth
  (`.git` left out) must have the highlight background (yellow unless the
  theme changes it). The status line counts them ("Changed lately: n"); the
  tooltip of a row says when it was modified, or that the folder holds
  files changed lately.
- **GIT-101** View → Highlight Changes from Now must count only what changes
  from that moment, turning the highlighting on if it was off; the item
  then reads "Changes Highlighted since" and the time, ticked. Choosing it
  again goes back to the period.
- **GIT-102** The highlighting must follow the disk within seconds, files
  written in place included, and a row must lose it within seconds of
  becoming older than the period.

## Limits

- No command begins a rebase, interactive or not: that is for the command
  line. Git commands cannot be sent to the background.
- Push does not send the tags, and a tag already on a remote is deleted there
  from the command line. A merge commit cannot be applied or undone: git asks
  which side to keep, and its message is shown.
- The history of a branch not checked out is read again after a command of
  Bifora, not when that branch moves from elsewhere.
- Amending reaches only the last commit, and Bifora never forces a push.
- Discarding keeps in the Trash the file as it is on disk: a staged version
  that differs from it is lost.
- Add to .gitignore writes exact paths in the `.gitignore` at the root;
  patterns and `.gitignore` files in subfolders are edited by hand.
- A commit of a rebase cannot be skipped, nor its message changed on the way.
  A file in conflict with no markers, such as a picture, is staged as it is on disk.
- Push, fetch, pull and clone cannot ask for credentials (GIT-71).
- Stash always takes new files too, and bringing a stash back does not
  restore what was staged. Of a chosen file whose staged version differs from
  the one on disk, only the one on disk is put aside.
- Blame is of the file as it is now, not of an old version of it.
- A website is told by the name of its host: one that does not say what it
  runs is taken to be like GitHub, and its pages may not be found.
- A history lists the 2,000 most recent commits, one line each, without the
  graph of branches and merges. Opening a commit first writes all its files
  to an archive in the caches folder, which takes time in a very large
  repository; files marked `export-ignore` are not in it.
- The Git column cannot be sorted by. A deleted file has no row, not even
  in the changed files list: it counts in the dot of its folder and in the
  header, and is staged with its folder or with Stage All.
- The differences of an untracked folder are not shown, only its name.
- A folder reached under a name that differs in case from the one git
  knows shows no marks. In a very large repository the marks arrive some
  time after the list.
- The highlighting of files changed lately looks into each folder of the
  list every five seconds, up to 20,000 entries a folder; deeper changes
  are not seen, and build folders count like any other. Inside archives
  only the dates of the rows count.

## Acceptance

- GIT-01 to GIT-08: G-01 to G-14, G-26 (section 17); GIT-07: G-41 and the
  right click on the branch, 12t RM-05.
- GIT-10 to GIT-16: G-15, G-49 to G-57; the Git submenu of a file: 12t
  RM-01 and MC-01; the toolbar: 9 B-01. GIT-17: G-56, G-69.
- GIT-20 to GIT-28: G-16 to G-18, G-22 to G-25, G-64 to G-68; GIT-23: Z-03 (12m).
- GIT-30 to GIT-36: G-19 to G-21, G-58 to G-63, G-77; the right click on a row
  of Status: 12t RM-10.
- GIT-40 to GIT-48: G-27 to G-36, G-70 to G-73; the right click on a commit: 12t RM-08;
  the columns of a history: V-09.
- GIT-50 to GIT-53: 12z CB-01 to CB-05.
- GIT-60 to GIT-67: MC-01 to MC-12 (12za).
- GIT-70 to GIT-75: G-37 to G-40, G-48, G-78, G-79.
- GIT-80 to GIT-88: G-41 to G-47, G-74 to G-76, G-80.
- GIT-90 to GIT-93: RC-05 to RC-09 (12d).
- GIT-100 to GIT-102: 12d RC-01 to RC-04.
- Automated tests: Git, Git compare, Merge conflicts and Recent changes in
  TESTING.md, on real repositories made by the tests.
- Not covered: GIT-08 (the message when `git` is missing), GIT-09, GIT-13, GIT-35, the tooltip of a
  locked worktree (GIT-90), Delete Branch never listing the current branch
  (GIT-80).

## In Bifora

The core of Git is `Git` (with `GitStatus`, `GitPending`, `GitTag`, `GitBlameLine`, `GitWorktree`, `GitIgnore` and
`GitCancellation`) in `Git.swift` of BiforaCore; conflicts are read and
resolved by `ConflictedFile` (`MergeConflicts.swift`) and files changed
lately by `RecentChanges`. In the app, `GitRepositoryMonitor` keeps the
state of a repository for its panels and `GitText` writes the marks and the
header (`GitMonitor.swift`); the Git menu is built in `MainMenu.swift` and
its commands are in `GitCommands.swift` (with `CommitDialog` and
`DiffWindowController`) and `GitRepository.swift` (fetch, pull, push,
continue and abort, merge, cherry-pick, revert, tags, branches, stashes, remotes, worktrees, and `GitMenuList` for the
submenus). The Status window is `GitStatusWindowController`; histories and
commit folders are `GitHistoryRequest` and `GitSnapshots`
(`GitHistory.swift`) with the panel in `PanelViewController`; Compare with
Branch or Commit is `GitCompare.swift`; Resolve Conflict is
`MergeWindowController`; the right-click menus are in `ContextMenus.swift`;
the Git page of For Developers is in `Settings.swift` and the highlighting of recent
changes in `DeveloperSettings.swift`.
