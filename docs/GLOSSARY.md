# Bifora glossary

The words Bifora uses for what it shows and does, as they appear in the app,
in the [manual](manual/Bifora-Manual-en.md) and in the
[specification](spec/README.md). Names in *italics* are entries of this
glossary; names in **bold** inside a definition are commands or settings.
Where this page and the specification differ, the specification is right.

- [The window and the panels](#the-window-and-the-panels)
- [Picking files](#picking-files)
- [Places and navigation](#places-and-navigation)
- [File operations](#file-operations)
- [Comparing and synchronizing folders](#comparing-and-synchronizing-folders)
- [Archives](#archives)
- [Viewing, editing and comparing files](#viewing-editing-and-comparing-files)
- [Searching](#searching)
- [Git](#git)
- [Command line and terminal](#command-line-and-terminal)
- [Servers, containers and pods](#servers-containers-and-pods)
- [Disk space and file tools](#disk-space-and-file-tools)
- [Agents and language models](#agents-and-language-models)
- [Commands](#commands)
- [Appearance and settings](#appearance-and-settings)
- [Updates](#updates)
- [Words with more than one meaning](#words-with-more-than-one-meaning)

## The window and the panels

Specification: [panels.md](spec/areas/panels.md), [app.md](spec/areas/app.md).

**Bifora**: The app. A *bifora* is, in Italian architecture, a window split in
two by a small column: one frame, two openings, like the main window.

**Orthodox file manager**: A file manager with two panels side by side and a
command line, driven mostly from the keyboard, in the tradition of Norton
Commander and Total Commander.

**Panel**: One of the two halves of the main window. It shows one *tab* at a
time.

**Active panel**: The panel that commands act on. Exactly one is active.

**Inactive panel**, or **other panel**: The panel that is not active; the usual
*destination* of a copy or a move.

**Tab**: A view inside a panel, with its own *location*, *cursor*, *marks*,
sort order and back/forward history.

**Header**: The bar above a list. It holds the *locations dropdown*, the
*bookmark* star, the tabs, the address of the location and, in a
*repository*, the branch.

**List**: The rows of a panel, one per *item*, with folders above files.

**Item**: A file, a folder or anything else that has a row in a list.

**`..` row**: The first row of a list, which leads to the enclosing location.
It is never marked.

**Status line**: The line below a list. It counts files and folders, or what
is marked, and shows the free space of the volume.

**Function-key bar**: The row of buttons at the bottom of the window, one for
each key from F2 to F8.

**Package**: A folder that macOS shows as a single file, such as an app. Its
size reads `<PKG>` until computed.

**Hidden files**: Items macOS does not normally show, such as names that start
with a dot. They appear, dimmed, with **Show Hidden Files**.

## Picking files

Specification: [panels.md](spec/areas/panels.md).

**Cursor**: The highlighted row of a panel. Moving it picks nothing.

**Mark**, **marked item**: An item picked for an operation, shown in red
unless the *theme* changes it. Marks belong to the tab and are cleared when it
goes to another location. Menus and the status line also say "select" and
"selected" for this.

**Targets**: What a command acts on: the marked items of the active panel or,
when none is marked, the item under the cursor.

**Pattern**: A name with the wildcards `*` (any run of characters) and `?` (one
character), ignoring capitals. Several are separated by `;`, as in
`*.jpg; *.png`.

**Select Group**, **Deselect Group**: Marking or unmarking by pattern.

**Quick filter**: A field above a list that keeps only the names matching what
is typed. It hides rows; it does not mark or search.

**Compare Folders**: The command that compares the lists of the two panels and
marks what is missing or newer in each. It does not look into subfolders; for
that, see *Synchronize Folders*.

## Places and navigation

Specification: [panels.md](spec/areas/panels.md).

**Location**: What a tab shows: a folder of this Mac, the inside of an
*archive*, a *remote location*, a *results list* or a Git *history*.

**Locations dropdown**: The menu at the left of a header with the volumes,
*cloud drives*, favourite folders, file servers and remote locations.

**Volume**: A disk, a partition or a mounted network share.

**Cloud drive**: A folder of this Mac that a cloud service keeps in sync, such
as iCloud Drive or OneDrive.

**Cloud mark**: The sign on an icon that says where the content of a file is:
a blue cloud when only in the cloud, a green tick when on this Mac.

**Connect to Server**: The command that mounts a file server (SMB or WebDAV) as
a volume. Once mounted it is a folder of this Mac like any other, not a remote
location.

**Bookmark**: A folder kept in a list shared by both panels, under its own name
or another one.

**Recent folders**: The last 40 locations visited, in any panel and tab.

**Swap Panels**: Exchanging the locations of the two panels.

**Target = Source**: Showing the location of the active panel in the other one
too.

## File operations

Specification: [file-operations.md](spec/areas/file-operations.md).

**Operation**: One copy, move, pack or unpack, with its progress.

**Destination**: Where a copy or a move goes: the folder of the inactive panel,
unless another is typed.

**Clash**: An item of the same name already at the destination. Bifora asks
whether to overwrite it or skip it.

**Background operation**: An operation that goes on while the window stays
usable. The **Operations in Progress** panel lists them.

**Trash** and **permanent deletion**: F8 moves to the Trash, from which files
can be taken back; Shift+F8 deletes for good. Archives, servers, containers,
pods and most network shares have no Trash.

## Comparing and synchronizing folders

Specification: [compare-sync.md](spec/areas/compare-sync.md).

**Synchronize Folders**: The window that compares two folders, subfolders
included, and makes them alike after showing what it will do.

**Row**: A file or folder found on one side only, or a file found on both.

**State**: What the comparison found for a row: on one side only, newer on one
side, equal, different, a file facing a folder, or a folder that cannot be
read.

**Action**: What synchronizing will do to a row: copy to the right (→), copy to
the left (←), move to the Trash (✕) or nothing (= or ≠).

**Direction**: **Both ways**, **Left to right** or **Right to left**. It sets
the *proposed action* of every row.

**Proposed action**: The action a row starts with, before the user changes it.

**Source**: In a one-way direction, the side files come from.

**Mirror**: A one-way direction that also deletes from the destination what the
source lacks, making it an exact copy of the source.

## Archives

Specification: [archives.md](spec/areas/archives.md).

**Archive**: A file that holds other files, such as a `.zip`, `.tar.gz` or
`.7z`, and opens like a folder.

**Member**: A file or folder stored in an archive.

**Editable archive**: An archive whose members can be added, replaced and
removed. Any other can only be read.

**Pack**, **unpack**: Making an archive from the targets; taking the content of
an archive out of it. "Extract" means the same as unpack, usually of some
members only.

**Protected zip**: A zip whose members are encrypted with a password. The names
of its members can be read without it.

**Open as Archive**: Entering a file as an archive whatever its name, such as a
`.docx` or an `.apk`.

## Viewing, editing and comparing files

Specification: [viewer.md](spec/areas/viewer.md).

**Viewer**: Bifora's own window for reading a file. It never changes it.

**Text**, **Hex**, **Formatted**: The modes of the viewer: the file as text, as
bytes, or laid out (JSON, property lists, Markdown).

**Large file**: A file over 16 MB, which the viewer does not read whole.

**Follow**: Showing what is added at the end of a file as it grows, as
`tail -f` does.

**Quick Look**: The preview of macOS, for pictures, PDFs, documents and media.

**Quick view**: The other panel turned into a preview of the file under the
cursor.

**Compare Files**: The window that shows two files side by side with their
differences.

**Editor**: The application that F4 opens files in, chosen in Settings.

## Searching

Specification: [search.md](spec/areas/search.md).

**Find Files**: The search for files by name, content, size and date.

**Engine**: What Find Files searches with: Bifora's own search, which reads the
folder, or *Spotlight*.

**Spotlight**: The index of files kept by macOS. It answers at once, but finds
only what it has indexed.

**Results list**: The files found, shown as the list of a panel with **Show in
Panel**, so that the usual commands work on them.

**Search in Files**: The search for the lines that hold a text, as `grep` does.

**Go to File**: The box that finds a file of a project from a few letters of
its name, in order but not necessarily adjacent.

**Ignored files**: What Git ignores in a repository; outside one, hidden files
and the folders of dependencies and builds.

## Git

Specification: [git.md](spec/areas/git.md). Words of Git itself (branch,
commit, stash, fetch, pull, push) keep the meaning Git gives them.

**Repository**: The Git repository that holds the folder of the active panel.

**Git column**: The column with the state of each file, in the letters of
`git status`: green when *staged*, orange when not, red in *conflict*.

**Index**, **staged**: The changes the next commit will take. **Stage** adds to
it and **Unstage** takes out of it, without touching the files.

**Discard**: To take files back to the last commit; as they were they go to the
Trash.

**Amend**: To make the last commit again, with another message or more changes,
instead of a new one.

**Untracked**: A file Git does not follow yet, shown with `?`. **Stop
Tracking** makes it so again, leaving the file on disk.

**Tag**: A name given to a commit, such as a version.

**Cherry-pick**, **revert**: A new commit on the branch checked out with the
changes of another one, or that takes them out.

**Blame**: The lines of a file, each with the commit that last changed it and
its author. In Bifora the command is Show Authors of the Lines.

**Changed files list**: Every changed file of a repository, shown as the list
of a panel.

**Ref**: A branch, a tag or a commit, given by name, by hash or by an
expression such as `HEAD~3`.

**History**: A list of commits shown in a panel instead of files.

**Commit folder**: The files of a commit as they were, browsed as a read-only
folder.

**Conflict**: A place in a file where a merge, a pull or a stash stopped because
both sides changed it.

**Ours**, **theirs**: The two sides of a conflict: the branch checked out, and
the other one.

**Stopped halfway**: Said of a merge, rebase, cherry-pick or revert that Git
began and did not finish; **Continue** goes on with it, **Abort** takes
everything back to before it began.

**Worktree**: Another folder of the same repository, with its own branch
checked out.

**Files changed lately**: Files modified within a chosen period, highlighted in
yellow, in a repository or out of one.

## Command line and terminal

Specification: [terminal.md](spec/areas/terminal.md).

**Command line**: The line under the panels that runs shell commands in the
folder of the active panel.

**Mode**: Where the command line runs a line: in the *built-in terminal* (the
default) or in the *command output*.

**Built-in terminal**: The pane under the panels that holds a real shell, kept
open between commands. Interactive programs work in it.

**Command output**, **output pane**: The pane under the panels that collects
the output and the exit code of commands. *Project commands* and *own
commands* write there too.

**External terminal**: The terminal application chosen in Settings, opened with
Shift+Return or **Open Terminal Here**.

**Place**: Where commands of a panel run: this Mac, or the server, container or
pod the panel shows. Each place has its own shell.

**Idle**: Said of a shell that waits at its prompt with no program running.

**Detached terminal**: A shell moved from under the panels to its own window.
It no longer follows the panels.

**`bifora` command**: A command for the terminal that opens folders and files
in Bifora.

## Servers, containers and pods

Specification: [remote.md](spec/areas/remote.md).

**Remote location**: A folder that is not on this Mac: on an SFTP server, in a
Docker or Podman *container*, or in a Kubernetes *pod*. Its address starts with
`sftp://`, `docker://` or `k8s://`.

**Connection**: What reaches a server. One is kept per server and shared by
everything done there.

**Transport**: How the files of a server are reached: SFTP, or the shell of a
server that offers no SFTP.

**Saved server**: A server kept in the **SFTP Servers** window under a name,
optionally in a **group**.

**Container**: A running Docker or Podman container, or one of the containers
of a pod.

**Pod**: The Kubernetes unit that runs one or more containers, found in a
*namespace* of a cluster.

**Namespace**: The Kubernetes division that pods, ConfigMaps and Secrets belong
to.

**Kubernetes context**: An entry of the user's Kubernetes configuration, which
says which cluster to use and as whom.

**Production context**: A Kubernetes context whose name matches the patterns in
Settings. Its header is red, and every write asks first.

**ConfigMaps and Secrets**: The configuration objects of a namespace, shown as
read-only folders with a file for each key.

**Manifest**: A file that describes Kubernetes objects. Bifora can render
manifests, compare them with the cluster and apply them.

**Port-forward**: A port of this Mac that leads to a port of a pod until it is
stopped or Bifora quits.

## Disk space and file tools

Specification: [utilities.md](spec/areas/utilities.md).

**Size on disk**: The space a file takes on the volume, not its length.

**What Takes Space**: The window that shows what a folder holds, largest first,
level by level.

**Build folder**: A folder that a build tool or a package manager can make
again, such as `node_modules`. It counts only next to the file of its project.

**Checksum**: A value computed from the content of a file (MD5, SHA-1, SHA-256,
SHA-512), used to check that two copies are the same.

**Checksum file**: A file that lists the checksums of other files, such as
`SHA256SUMS`.

**Multi-Rename**: Renaming many files at once from a *mask*.

**Mask**: The pattern a new name is built from in Multi-Rename, made of text
and *placeholders* such as `[N]` and `[C]`.

**Attributes**: The dates, permissions, owner, group and Finder tags of a file,
changed with **Change Attributes**.

## Agents and language models

Specification: [agents.md](spec/areas/agents.md).

**Agent**: A coding agent that runs in a terminal, such as Claude Code or
Codex, installed by the user. **Launch Agent Here** starts it.

**Context**: A text made of files, each with its path and its content, to paste
into a chat with a language model. **Copy as Context** makes it.

**Secret file**: A file that probably holds passwords, keys or tokens. Its name
is purple, and Bifora asks before it is copied as context, sent to a remote
location, packed or staged.

**MCP server**: The part of Bifora that lets an agent ask what the panels show
and show things in them, through the Model Context Protocol. It cannot change,
move or delete files.

**Tool**: One request an agent can make to the MCP server, such as
`get_selection`.

## Commands

Specification: [commands.md](spec/areas/commands.md).

**Project file**: A file that defines commands for a project, such as
`package.json` or a Makefile.

**Project command**: A command that a project file offers, run in the folder of
that file.

**Own command**: A command line the user writes in Settings, found in the
**My Commands** menu.

**Placeholder**: A word that stands for something known only later: in braces
in an own command (`{files}`), in square brackets in a mask (`[N]`).

## Appearance and settings

Specification: [appearance.md](spec/areas/appearance.md),
[app.md](spec/areas/app.md).

**Appearance**: Light or dark, for Bifora alone or as the system is.

**Theme**: A set of colours for the *parts* of Bifora, light and dark, with its
*name rules*.

**Ready-made theme**: One of the four themes that come with Bifora. It cannot
be changed, only copied.

**Own theme**: A theme made by the user.

**Part**: A place of the interface that takes a colour, such as the cursor or
the background of the panels.

**Name rule**: Patterns of names with the colour that matching files are
written in.

**Interface language**: The language of the texts Bifora shows: English or
Italian.

**Formats**: How dates, numbers and file sizes are written, chosen apart from
the language.

## Updates

Specification: [updates.md](spec/areas/updates.md).

**Feed**, or **appcast**: The published list of the versions that installed
copies can update to.

**Version** and **build number**: The number users see, such as `0.7.16`, and
the one that only grows, which tells which version is newer.

**Bifora's signature**: The signature of each release. An update without a
valid one is refused.

**Bifora's certificate**: The self-signed certificate that signs the app's
code, so that macOS keeps the permissions it granted across updates.

**Quarantine**: The mark macOS puts on downloaded files, which makes it check
an app before its first launch.

## Words with more than one meaning

| Word | Meanings |
| --- | --- |
| Action | What synchronizing will do to a row; in general, any command |
| Compare | **Compare Folders** marks differences in the two panels; **Synchronize Folders** goes through subfolders and makes them alike; **Compare Files** shows two files side by side; **Compare with Branch or Commit** and **Compare with the Cluster** use Git and Kubernetes |
| Conflict | In Git, a merge to resolve. For a name already taken at the destination, the word is *clash* |
| Context | Files copied for a language model, or a Kubernetes context |
| History | The folders a tab has visited, the commits of a repository, or the commands typed on the command line |
| Mark | An item picked for an operation; also the letters of the Git column and the signs of cloud files |
| Placeholder | `{…}` in own commands, `[…]` in Multi-Rename |
| Quick | *Quick filter* narrows a list, *Quick view* is a preview in the other panel, *Quick Look* is the preview of macOS |
| Secret | A file that probably holds credentials, or a Kubernetes Secret |
| Server | **Connect to Server** mounts an SMB or WebDAV share as a volume; **Connect to SFTP Server** opens a remote location; the *MCP server* is Bifora itself, for agents |
| Source | The side files come from when synchronizing; in **Target = Source**, the active panel |
| Target | *Targets* are the items a command acts on; in **Target = Source**, the other panel; in a Makefile, a project command |
