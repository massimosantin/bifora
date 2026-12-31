<p align="center">
  <img src="Resources/AppIcon.svg" width="240" alt="A Venetian Gothic bifora drawn as an architect's elevation: two arched lights divided by a slender column, with construction lines and dimensions">
</p>

# Bifora

Bifora is an [orthodox file manager](https://en.wikipedia.org/wiki/File_manager#Orthodox_file_managers)
for macOS: two file panels side by side, a command line under them, and
every operation within reach of the keyboard.

Bifora is meant for anyone who works with files on a Mac. Some of its
features are designed with developers in mind — a viewer for source code,
Git in the panels, the commands of a project, tools for AI agents — but none
of them is needed to use it, and the most specialised ones are turned on in
Settings → For Developers.

It draws on the orthodox file managers that came before it — Norton
Commander, File Commander, Total Commander, Midnight Commander, FAR Manager
and others — and above all on two that I know well: Norton Commander, which I
used in the days of DOS, and the excellent Total Commander, which I have used
on Windows for many years with great satisfaction. On macOS I missed
something like them, and Bifora grew out of that. It follows Total Commander
most closely for keys and behaviour, adapted to the conventions of the Mac.

It is a native app written in Swift with AppKit; its only third-party
dependency is [Sparkle](https://sparkle-project.org), which keeps it up to
date.

![The Bifora window: two file panels side by side, two files marked in red in the left one, a command line and a row of function keys underneath](docs/manual/images/en/main-window.png)

## The name

A *bifora* is a window divided in two by a slender column, each half closed
by its own arch: one frame, two openings side by side. It is one of the
signatures of Romanesque and Gothic architecture, and nowhere more than in
Venice, where rows of pointed, inflected arches open the fronts of the
palaces onto the canals.

The image suits a program whose single window holds two panels. It also says
where the program comes from: Bifora is written in Italy, in a land that for
centuries belonged to the Republic of Venice, and where windows like this one
still look onto the streets.

The icon is a Venetian Gothic bifora drawn the way an architect would set it
out on squared paper, with its axes, the round arch the pointed one grows
from, and the measure of the two lights.

## Features

- **Two panels with tabs.** Each tab keeps its own folder, cursor, selection,
  sort order and history. Drag a tab along its bar to reorder the tabs, or
  onto the other panel's to move it there (with Option, to copy it). Tabs,
  folders and window layout are restored at the next launch.
- **Keyboard first.** F3 view, F4 edit, F5 copy, F6 move, F7 new folder, F8
  trash (where there is no Trash, as on network shares, it asks before
  deleting for good); Insert and Space to mark files; `+`, `-`, `*` on the
  keypad to mark by pattern.
- **Command line and terminal.** The command line types into a real
  terminal under the panels (Ctrl+O, or the whole window with
  Ctrl+Option+O): your own `zsh`, kept open, where `vi`, `top`, `less` or
  `sudo` work. A shell can be detached into a window of its own, with
  another one starting under the panels. A `cd` in the shell moves the panel, and moving the panel
  takes the shell along; a program that keeps running gets the keyboard and
  gives it back when it ends. Ctrl+Return inserts the file under the
  cursor. On an SFTP server or in a container the terminal is a shell
  there, `ssh` or `docker exec`, in the panel's folder; on a server that
  offers only SFTP the command line is dimmed. Shift+Return runs the
  command in a terminal window instead: Terminal, iTerm2, Ghostty, kitty,
  WezTerm, Alacritty or another one chosen in the settings. In Settings →
  Terminal the command line can instead run each line on its own, its
  output and exit code in a pane of output, as Bifora did before the
  terminal (on a server, with `sh` over the panel's connection).
- **Archives.** Zip, tar (with any compression), 7z and more open like
  folders. Pack with Option+F5, unpack with Option+F9; copy files into a
  zip, tar or 7z, move them out and delete them inside. Zips protected by a
  password open too: Bifora asks for it once and remembers it until it
  quits; File → Archive → Pack with Password makes a zip encrypted with
  AES-256.
- **Operations in the background.** Copy, move, pack and unpack can start in
  the background (the "In Background" button, or Option+Return, in their
  prompt), and an operation already running can be sent there from its
  progress sheet. They run side by side while the window stays usable; a
  small panel lists them with their progress and a button to stop each one,
  and the Dock icon counts them.
- **Columns of your choice.** Besides name, extension, size and date, each
  panel can show the dates of creation, last opening, last change of
  attributes and addition to the folder, the kind, permissions as in `ls -l`
  or in octal, owner and group, where a link points, Finder tags, the space
  taken on disk, file system flags and hard links. The left and right panels
  have their own columns: right-click a column header, or choose them in the
  settings.
- **Compare and synchronize folders.** Shift+F2 marks in each panel the
  files the other one lacks and the newer of two with the same name, ready
  to be copied across. Synchronize Folders compares the two folders down
  through their subfolders (by date and size, or byte by byte), proposes
  for every file a copy in either direction or a deletion, lets each one
  be changed, then does it all: both ways, one way, or mirroring one folder
  onto the other.
- **Find files.** By name or wildcard, contained text, size and date. Results
  can become the content of a panel, to copy, move or pack them together.
- **Locations.** A dropdown per panel with volumes, cloud drives (iCloud
  Drive, OneDrive, Proton Drive…), favourite folders and the file servers on
  the local network, each with its shares. Connect to Server also mounts
  WebDAV folders (`https://…`), SharePoint libraries included.
- **Cloud marks.** In cloud folders the icons tell the files that are only
  in the cloud from those on this Mac, without downloading anything.
- **SFTP panels.** A panel can show a folder of a server (Go → Connect to
  SFTP Server, Ctrl+Cmd+K, or the SFTP section of the locations dropdown,
  with the hosts of `~/.ssh/config`). The SFTP Servers window keeps
  servers under a name, in groups, each with its user, port, start folder,
  its own SSH key if it needs one, notes, and its password in the Keychain
  (shown and forgotten there); the servers used lately and the hosts of
  `~/.ssh/config` are listed with them, and any of them can be saved. It uses the `ssh` of macOS, so keys,
  ssh-agent and `~/.ssh/config` work as in the terminal; a password or a
  passphrase is asked in Bifora's own dialog and can be kept in the
  Keychain. F5 and F6 copy and move both ways (and between two servers)
  file by file: the progress follows the files, and each file that is there
  already is asked about before anything is copied (overwrite, skip, or the
  same for all). F4 opens a file of the server in your editor and sends
  each save back to the server. F3 views, Return opens, F7 makes a folder,
  Shift+F6 renames, F8 deletes. A server that offers `ssh` but no SFTP
  (a router, a NAS, a device with Dropbear or BusyBox) is worked with
  through its shell instead — `ls`, `cat`, `mkdir`, `mv`, `rm` over the
  same connection — with nothing to install and the same keys.
- **Docker containers.** A panel can show the files of a running container
  of Docker or Podman, `docker://container/folder` (Go → Open Docker
  Container, or the Containers section of the locations dropdown, which
  lists those running). It opens in the working folder of the container
  and works like an SFTP panel: F5 and F6 both ways file by file, F3, F4
  with each save sent back, F7, Shift+F6, F8. Bifora uses the `docker`
  command (Docker Desktop, OrbStack, Rancher Desktop, Homebrew) or else
  `podman`; the container needs `ls`, `mkdir`, `mv` and `rm`.
- **Kubernetes pods** (Settings → Containers, off unless turned on). The
  files of a container of a running pod open in a panel, `k8s://context/
  namespace/pod/container`, from the Kubernetes section of the locations
  dropdown or Go → Open a Kubernetes Pod: copies both ways with `cat`
  through `kubectl exec` (no `tar` needed), F3, F4, F7, Shift+F6, F8, and
  the terminal under the panels as `kubectl exec -it` in the container.
  It uses your `kubectl` and `~/.kube/config`. On a context named as
  production (`*prod*` unless changed) the panel's bar is red and every
  write asks first. Commands → Kubernetes shows a container's log in the viewer as
  it grows (or the previous one, of a crash), the ConfigMaps and Secrets
  of a namespace as read-only folders, renders Kustomize and Helm, compares
  manifests with the cluster, applies them after a question, and runs
  port-forwards, listed in the Dock menu.
- **Quick filter.** View → Quick Filter (Option+Cmd+F) opens a field above
  the list: what you type keeps only the names that contain it (or match
  it, with `*` and `?`), and the status line says how many are hidden.
  Return goes back to the rows, Esc closes it, another folder clears it.
- **Spotlight.** In Find Files, **With** chooses Bifora's own search in the
  folder, or Spotlight's index in the folder or on the whole Mac, for names
  and for text inside files, with the same size and date limits; Tools →
  Find with Spotlight (Option+Shift+Cmd+F) opens it set for the whole Mac.
  Spotlight answers at once but knows only what it has indexed.
- **Change attributes.** Tools → Change Attributes (Cmd+I) sets the date
  modified and the date created, the permission bits (owner, group, others,
  with the octal value), the owner and the group, and the Finder tags of the
  marked files, folders and what they hold too if asked. Giving files to
  another user, or to a group you are not in, asks for an administrator's
  password in the dialog of macOS. What the files share fills the form, a
  box half ticked where they differ, and only what you change is applied.
- **Quick view.** View → Quick View in the Other Panel (Ctrl+Q) turns the
  other panel into a preview of the file under the cursor, following it as
  you move: source code and logs with colours and line numbers, as in the
  viewer; JSON, property lists and Markdown laid out, or as they are written
  with Text at the top; pictures, PDFs, media and folders through Quick Look.
  It is also in the right-click menu. Ctrl+Q again, or going to that panel,
  brings its files back.
- **Recent folders.** Go → Recent Folders (Option+Down) lists the folders
  visited lately by both panels, servers included, the latest first; with
  Option a choice opens in the other panel. The list is also in the menu of
  the path above each panel, and it is kept between launches.
- **Bookmarks.** A list of folders one keystroke away (Ctrl+D), shared by both
  panels.
- **Git at a glance.** With the git features turned on (Settings → For
  Developers → Git, off unless turned on), inside a repository the panel
  shows the branch next to the path, with the commits to push and to pull,
  and a column with the state of every file: modified, staged, untracked, in
  conflict. Folders with changes inside are marked, ignored files are
  dimmed, and everything follows the repository as it changes.
- **Status in a window.** Git → Status lists what `git status` says: the
  branch and how it stands with its remote, then every changed file with
  what happened to it, deleted and renamed ones included. It follows the
  repository while open; a button hands the list to the other panel, and
  Return goes to a file.
- **Stage, compare, commit.** A Git menu, available only inside a repository,
  stages and unstages the marked files, shows what changed since the last
  commit as a coloured patch, lists every changed file of the repository in a
  panel, and commits.
- **Change your mind.** Discard Changes… takes files back to the last commit,
  and puts them as they were in the Trash first; the commit dialog can amend
  the last commit, its message or its files. A merge or a rebase that stopped
  on a conflict goes on, or is aborted, from the Git menu.
- **A repository from any folder.** Outside a repository the Git menu offers
  what makes one: Create Repository turns the folder shown into one, Clone
  Repository copies one from an address into a new folder. Add to .gitignore
  writes the chosen files and folders into the `.gitignore`, as exact names,
  and Stop Tracking takes out of the repository files that stay on disk.
- **Remotes, branches, stash.** Fetch, pull and push from the Git menu, with
  what git says in the output pane; a click on the branch in the header of a
  panel, or the Branch menu, switches, creates, merges and deletes branches;
  changes, all or those of the chosen files, can be put aside and taken back;
  tags are made, pushed and deleted; remotes are added, changed and removed. A
  file, a folder or a commit opens on the website of the remote (GitHub,
  GitLab, Bitbucket, Gitea).
- **Compare with a branch or commit.** Git → Compare with Branch or
  Commit… lists, in the active panel, the files of the folder that differ
  from a branch, a tag or a commit (`main`, `v1.0`, `HEAD~3`), new ones
  included, and opens that folder as it was there in the other panel, so
  Compare Folders, F3 and F5 work across; Shift+F3 on a file compares it
  with its version there.
- **Merge conflicts.** On a file left in conflict by a merge, Git → Resolve
  Conflict… shows one conflict at a time, ours and theirs side by side; each
  takes one side, the other, or both in either order (Cmd+1…4), and the
  resulting file is shown as it grows. Save and Mark Resolved writes it and
  stages it; Open in Editor is there to finish by hand.
- **History beside the files.** The history of the repository, of a folder
  or of a single file opens in the other panel, one row per commit. Return
  on a commit opens its files as they were, like a folder: F5 copies an old
  version back, Option+F3 shows what the commit changed. From a commit you can
  make a branch or a tag, apply it to the current branch (cherry-pick) or undo
  it with a new one (revert); the history of another branch opens without
  switching to it. Blame shows who last changed each line of a file, and a
  click on the commit shows what else it changed.
- **For developers.** A section of the settings turns on what is meant
  for whoever writes software. Bifora's own viewer, in place of Quick Look
  on F3: source code with colours and line numbers, any file in
  hexadecimal, JSON and property lists (binary ones too) laid out,
  Markdown shown as it reads (headings, lists, code, tables, pictures, and
  links that are followed), logs of
  any size opened at once and followed as they grow, as with `tail -f`.
  Compare Files (Shift+F3) shows two files side by side, the lines that
  changed lined up and the changed words marked. Files changed lately, and
  folders with such files inside, can get a yellow background: in the last
  minutes or hours, or since a moment marked with View → Highlight Changes
  from Now, to see at a glance what a build or an agent has touched.
- **Copy as Context.** File → Copy to Clipboard → Copy as Context (Option+Shift+Cmd+C) puts
  the marked files on the clipboard with their paths, in Markdown or in
  `<document>` tags, ready to paste into a chat with a language model;
  folders bring the files git does not ignore, binary files stay out, and
  the status line says about how many tokens it makes.
- **Launch Agent Here** (Ctrl+Cmd+A): Claude Code, Codex, Gemini CLI,
  Aider, OpenCode or any command chosen in the settings, started in the
  terminal of choice, in the folder of the panel or at the top of its
  repository.
- **Go to File** (Cmd+P), as the quick open of an editor: a few letters of
  the name find any file of the repository the panel is in (or of its
  folder outside one); Return takes the panel there, Cmd+Return opens the
  editor, Option+Return the viewer.
- **Search in Files** (Shift+Cmd+F): a text, a whole word or a regular
  expression looked for line by line, as `grep` does, in the folder of the
  active panel; files git ignores are skipped. Results come grouped by file
  with the lines around them; Return opens the editor at the line, F3 the
  viewer there.
- **Multi-Rename** (Ctrl+M), as in Total Commander: the marked files, or
  all those of the list, renamed together from masks for the name and the
  extension (`[N]`, `[N2-5]`, `[E]`, a counter `[C]`, the folder `[P]`, the
  date), search and replace with regular expressions, and capitals. A
  preview shows every new name and the conflicts in red before anything is
  touched; names swapped between files work, and the renaming can be undone.
- **Checksums and small tools.** Tools → Checksums computes MD5, SHA-1,
  SHA-256 and SHA-512 of the marked files, compares them with a value
  pasted in, copies or saves them as `shasum` does; on a `.sha256` or
  `SHA256SUMS` file it checks the files listed. Make Symbolic Link
  (Ctrl+Shift+F5) links the file under the cursor into the other panel;
  Make Executable or Not sets or clears the executable bits.
- **Secrets kept in.** Files such as `.env`, private keys, certificates
  and credentials have their name in purple; before they are copied as
  context, sent to an SFTP server, packed or staged in git, Bifora asks
  first, and in small files it also recognises keys and tokens of AWS,
  GitHub, OpenAI, Anthropic, Slack, Google and Stripe.
- **Your own commands.** Settings → Commands keeps commands of your own,
  with placeholders filled in from the panels: `{files}` (the marked files,
  or the one under the cursor), `{file}`, `{name}`, `{base}`, `{ext}`,
  `{dir}`, `{other}` (the folder of the other panel), `{otherFile}`,
  `{repo}`, and `{ask:Question}` for a value asked when it runs; each is
  quoted for the shell. A command runs in the output pane, in the
  terminal or in the background (shown only if it fails), and can ask
  before running, showing the line filled in. They are in Commands → My
  Commands, the first nine on Ctrl+Option+1…9; the page shows what the
  chosen one would run now, and Add offers examples.
- **Project commands.** Commands → Project Commands lists, when it opens,
  the scripts of `package.json` (run with npm, pnpm, yarn or bun, as the
  project uses), the tasks of `deno.json`, the targets of a Makefile, the
  recipes of a justfile, and build, test and run for Swift packages,
  Cargo, Go and .NET: those of the folder of the panel and of the folders
  above it in the repository. A command runs in its project's folder with
  the output in the console; with Option held it opens in the terminal.
  Ctrl+Cmd+R runs the last one again.
- **Bifora for agents (MCP).** Turn on Settings → For Developers → Editor
  and Agent → Agents, then add Bifora to your agent with the command the
  button there copies (for Claude Code, `claude mcp add --scope user bifora
  -- /Applications/Bifora.app/Contents/MacOS/Bifora --mcp`). The agent can
  ask which files you have selected and which folders the panels show,
  and show you things: a folder or a file in a panel, files marked, a list
  of the files it changed, a file in the viewer at a line, two files
  compared. It cannot change, move or delete anything. The agent starts
  `Bifora --mcp`, which talks to the Bifora you see through a socket only
  your user can open, and opens Bifora if it is not running.
- **Disk space.** View → Calculate Folder Sizes (Option+Cmd+Return)
  measures every folder of the panel, and sorting by size then orders the
  folders too. Tools → What Takes Space reads the folder of the panel
  once and shows what it holds, largest first, with its share of the
  whole: Return goes into a folder, Backspace comes back up, and an item
  can be shown in the panel or moved to the Trash. Tools → Clean Up
  Build Folders finds what tools make again by themselves (`node_modules`,
  `.build`, `target`, `bin` and `obj`, `__pycache__`, `.venv`, Gradle and
  Flutter builds, `Pods`, and Xcode's DerivedData if asked), each only
  next to the file of its project, and moves the ticked ones to the Trash;
  a folder where git keeps files is left alone.
- **Your editor.** Choose Visual Studio Code, Cursor, Zed, Xcode, TextMate,
  Sublime Text, BBEdit, a JetBrains IDE or any other application for F4,
  which then opens the marked files in it; Option+F4 opens the folder (or
  the repository you are in) as a project. In the viewer and in Compare
  Files, F4 opens the file at the line you are reading.
- **Worktrees.** Git → Worktree lists the working trees of the repository
  and opens each in a tab; it makes a new one for a branch, beside the
  repository, and removes those no longer needed.
- **Drag and drop** between the panels and with other apps.
- **The Dock icon's menu**: the operations running in the background and
  the state of the repository shown; a new Bifora window, a new tab on
  either side, the folder of the Finder window in front; recent folders,
  bookmarks, favourite places, disks, servers and containers, and Go to
  Folder. Folders open in the active panel, with Option in the other one.
- **Customisable toolbar**, and a clickable row of function keys: a right click on one lists what it does with Shift, Option, Control and Command, and while Shift or Option is held the buttons show and run those commands.
- **Automatic updates.** Bifora → Check for Updates, and by itself now and
  then once allowed: a new version is shown with its notes, downloaded,
  checked against Bifora's signature and installed (with Sparkle). Settings
  → Updates turns the automatic checks and installs on and off.
- **Themes and fonts.** Settings → Appearance chooses light, dark or as
  the system, a theme of colours (System; Classic Blue, the same in light
  and dark; Solarized and High Contrast, each with a light and a dark
  version; or your own: change any colour, light and dark, with a live
  preview, and a ready-made theme becomes a copy of your own; themes are
  exported and imported as JSON),
  colours for names by kind (`*.zip;*.7z`…; Classic Blue and Solarized
  come with rules for archives, scripts and pictures, System and High
  Contrast with none), and the fonts of the panels,
  of the command line and of the viewer.
- **English and Italian**, chosen in the settings independently of the formats
  of dates, numbers and file sizes.

## Requirements

- macOS 14 or later.
- To build: a full Xcode installation. The Command Line Tools alone cannot
  build the package; the build script switches to Xcode by itself when it
  finds it in `/Applications`.

## Installing

1. Download `Bifora-<version>-macOS.zip` from the
   [latest release](https://github.com/massimosantin/bifora/releases/latest).
   It runs on Apple silicon and Intel.
2. Unzip it and move `Bifora.app` to Applications.
3. The first launch is blocked: the app is signed with Bifora's own
   certificate, not a Developer ID one, and is not notarized by Apple. Either open it once, then
   go to System Settings → Privacy & Security and choose **Open Anyway**; or
   remove the quarantine flag in Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Bifora.app
   ```

4. At the first launch macOS asks for access to Desktop, Documents, Downloads
   and the local network: allow it, or the panels cannot list those folders.
5. For the `bifora` command in the terminal, choose Settings → Terminal →
   Install the bifora Command….

From then on Bifora updates itself: at the second launch it asks whether to
check for new versions automatically, and Bifora → Check for Updates… looks
at any time.

## Building and running

```bash
Scripts/build-app.sh --run
```

This builds the release configuration, wraps it in `build/Bifora.app` with an
ad hoc signature, and opens it. `Scripts/build-app.sh debug` builds the debug
configuration instead.

Because the signature is ad hoc, macOS asks again for the permissions it had
granted (Desktop, Documents, local network…) after every rebuild. Run
`Scripts/make-signing-identity.sh` once to stop that: it makes the self-signed
certificate "Bifora Code Signing" in the login keychain, and every build from
then on is signed with it and keeps its permissions.

### Releasing

Installed copies look for new versions in [`appcast.xml`](appcast.xml), read
from the `main` branch on GitHub. Each version there is signed with an EdDSA
key whose private half is in the login Keychain of the author (made once
with Sparkle's `generate_keys`; the public half is `SUPublicEDKey` in
`Resources/Info.plist`). To release:

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in
   `Resources/Info.plist`, add the version to `CHANGELOG.md`, and commit.
2. Run `Scripts/release.sh`: it builds the universal app (signed with the
   certificate of `Scripts/make-signing-identity.sh`, so that an update keeps
   the permissions macOS granted), zips it as
   `build/Bifora-<version>-macOS.zip`, signs the zip with
   `sign_update` (macOS asks once to let it use the key in the Keychain) and
   adds the version to `appcast.xml`.
3. Create the GitHub release `v<version>` with that zip and the PDFs of the
   two manuals, as the script suggests when it ends:
   `gh release create v<version> build/Bifora-<version>-macOS.zip docs/manual/*.pdf --title "Bifora <version>" --notes-file <note>`.
4. Commit and push `appcast.xml`: from then on, installed copies see the update.
5. Keep the two latest releases: take the older one out of `appcast.xml`,
   commit and push, then delete its GitHub release, for good, but not its tag.

Without the private key no update can be published: keep a copy of it
(`generate_keys -x <file>` exports it) somewhere safe.

## Menus and help

The menus follow what you work on: **File** for the files of the active
panel (with the Archive and Copy to Clipboard submenus), **Selection**,
**View**, **Panels** for the two panels and their tabs, **Tools** for
searching, comparing, disk space and checksums, **Commands** for the command
line, your own and the project's commands, the terminal and the agent,
**Git** and **Go**. **Help** opens the manual inside the app (Cmd+?),
**Keyboard Shortcuts** lists every key of the menus and of the file list,
searchable, and the release notes, the repository and a new issue are a
click away.

The right click works almost everywhere:

- **A file or folder:** Open, Open in the Other Panel, Open With (the
  applications that open it), View, Quick View in the Other Panel, Edit,
  Compare, the file operations, Git and your own commands in submenus, Copy Path, Copy as Context, the size of
  a folder.
- **The empty part of a list, or `..`:** New Folder, New File (also
  Shift+F4), Paste, Refresh, Sort, hidden files, the terminal and the agent
  here, the sizes of the folders, What Takes Space, the path of the folder.
- **The path above a panel:** every folder it is in, to jump there (with
  Option, in the other panel), and the path, the terminal, Finder, bookmarks.
- **The branch above a panel:** Status, Changed Files, Commit, Fetch, Pull,
  Push, branches.
- **A tab:** Duplicate, Open or Move to the Other Panel, Copy Path, Close,
  Close Others, Close Tabs to the Right, Reopen Closed Tab (also
  Shift+Cmd+T).
- **The command line:** the commands run lately, Insert Name, Path or
  Folder, Run in Terminal, Clear. **The output:** Copy All, Save Output,
  Repeat the command, Stop, Clear.
- **A commit of a history:** Open, Show Diff, Copy Hash, Copy Message.
- **The viewer:** Open in Editor at This Line, Copy Path and Line, Go to
  Line, Find. **Compare Files:** Open This Side in Editor, the next and
  previous difference, Swap Sides.
- **Search in Files, Find Files, Git status:** open in the editor, view,
  show in the panel or in Finder, stage and unstage, copy the paths.

## From the command line

Settings → Terminal → **Install the bifora Command…** puts a `bifora` link
to the app in a folder of your PATH (`~/.local/bin`, `~/bin`, Homebrew's or
`/usr/local/bin`, whichever you can write to). Then, from any terminal:

```bash
bifora -l                 # the current folder in a new tab on the left
bifora -r ~/projects      # a folder in a new tab on the right
bifora notes.txt          # its folder in a new tab of the active panel, the cursor on it
bifora -s -l ..           # the left tab shown moves there instead
bifora --view main.swift:42
bifora --compare old.txt new.txt
```

The request goes to the Bifora in front, else to the one used last; when
none is running, Bifora opens with it. The command hands the request over
and ends at once: no other process stays running. Folders dropped on the
icon in the Dock, or given to `open -a Bifora`, open in new tabs too.
`bifora --help` lists the options.

## Main keys

| Key | Action |
|---|---|
| Tab | Switch panel |
| Return / Backspace | Open / go to the parent folder |
| Space, Insert | Mark the file under the cursor |
| F3, F4 | View (Quick Look, or Bifora's viewer if chosen), edit (in the editor chosen) |
| Option+F4 | Open the folder, or the repository, in the editor as a project |
| Shift+F3 | Compare two files side by side |
| F5, F6, Shift+F6 | Copy, move, rename |
| Ctrl+M | Multi-rename the marked files, with a preview |
| F7, F8, Shift+F8 | New folder, move to Trash, delete permanently |
| Option+F5, Option+F9 | Pack, unpack |
| Option+Shift+Cmd+C | Copy the marked files as context for a language model |
| Option+Return in their prompt | Copy, move, pack or unpack in the background |
| Option+Cmd+O | Operations in progress |
| Cmd+P | Go to any file of the repository by a few letters of its name |
| Cmd+F or Option+F7 | Find files |
| Shift+Cmd+F | Search in Files: lines with a text, with the editor a key away |
| Shift+F2, Option+Cmd+S | Compare the two panels, synchronize their folders |
| Ctrl+D, Cmd+D | Bookmarks, bookmark this folder |
| Ctrl+S, Ctrl+U | Git: stage, unstage the marked files |
| Ctrl+T | Git: status of the repository in a window |
| Ctrl+G, Option+F3 | Git: list the changed files, show the differences |
| Ctrl+L | Git: history in the other panel (Return opens a commit) |
| Shift+Cmd+K | Git: commit |
| Cmd+T, Cmd+W, Ctrl+Tab | New tab, close tab, next tab |
| Option+F1, Option+F2 | Locations of the left and right panel |
| Ctrl+Cmd+K | Connect the active panel to an SFTP server |
| Option+Cmd+Return | Calculate the sizes of all folders in the panel |
| Ctrl+Cmd+R | Run the last project command again |
| Option+Cmd+F | Quick filter of the active panel |
| Option+Down | Recent folders |
| Ctrl+Q | Quick view in the other panel |
| Cmd+I | Change attributes |
| Option+Shift+Cmd+F | Find with Spotlight |
| Shift+F4 | New file, opened in your editor |
| Shift+Cmd+T | Reopen the tab closed last |
| Cmd+? | The manual |
| Ctrl+Option+1…9 | Run one of your own commands |
| Cmd+L, Ctrl+Return | Command line, insert the file name into it |
| Shift+Return | Run the command in the terminal chosen in the settings |
| Ctrl+Cmd+A | Launch the coding agent (claude unless chosen) here |
| Cmd+, | Settings |

Every command is also in the menu bar, with its shortcut.

## Project layout

| Path | Content |
|---|---|
| `Sources/BiforaCore` | File operations, archives, search, shell, formats, bookmarks, git state. No user interface; covered by unit tests. |
| `Sources/Bifora` | The AppKit application. |
| `Tests/BiforaCoreTests` | Unit tests of the core module. |
| `Resources` | `Info.plist`, the translations (`en.lproj`, `it.lproj`) and the icon: `AppIcon.svg` is the drawing, `AppIcon.icns` is built from it. |
| `Scripts/build-app.sh` | Builds the app bundle (`--universal` for Apple silicon and Intel). |
| `Scripts/release.sh` | Builds, zips and signs a release and adds it to `appcast.xml`. |
| `appcast.xml` | The versions installed copies can update to. |
| `CHANGELOG.md` | What each release added. |
| `docs/spec` | The specification: what Bifora does, area by area, as numbered requirements, and the principles they follow. |
| `docs/manual` | The user manual in English and Italian, as Markdown and PDF. |
| `docs/GLOSSARY.md` | The words Bifora uses for what it shows and does, each with a short definition. |
| `Scripts/make-icon.sh` | Rebuilds `AppIcon.icns` after a change to the drawing. |

Interface texts are written in Italian in the code and looked up in
`Resources/<language>.lproj/Localizable.strings`; a unit test fails when a
text has no English translation.

## Testing

```bash
swift test
```

runs the unit tests of the core module (set
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` first if
`xcode-select` points at the Command Line Tools).

[TESTING.md](TESTING.md) is the full test plan, usable by a person or by an
LLM agent. It also says which behaviours have been exercised so far and
which have not: in particular, most of the interaction with a real mouse and
keyboard has still to be checked by hand.

[docs/spec](docs/spec/README.md) is the specification the test plan checks:
the principles of Bifora and, area by area, what it must do. It changes in
the same commit as the code it describes.

## How it was made

Bifora was created with **Fable** and **Opus** — Claude Fable 5.2 and
Claude Opus 5.5, models by Anthropic — working through Claude Code. The
code, the tests, the translations, the icon and this documentation were
written by the models in conversation with the author, who chose what to
build and how it should behave.

## Status

This is a young project at version 0.8.8; [CHANGELOG.md](CHANGELOG.md)
lists what each release added. It is usable day to day, but see
the known limitations in [TESTING.md](TESTING.md#known-limitations) before
trusting it with files that matter.

## Disclaimer

Bifora is provided "as is", without warranty of any kind. It is a program
that copies, moves, overwrites and deletes files, and it has not been tested
exhaustively: use it at your own risk and keep backups of anything that
matters.

The author accepts no responsibility or liability for how the program works
or fails to work, nor for any loss of data or other damage arising from its
use. The full terms are in the [license](LICENSE).

## License

Released under the [MIT License](LICENSE). Updates use
[Sparkle](https://sparkle-project.org), under the MIT License with some
parts under the BSD and zlib licences; the terminal is
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), under the MIT
License; the Solarized theme uses the colours
of Ethan Schoonover's Solarized, under the MIT License. Their notices are
in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md), and in the app under
Help → Acknowledgements.

Norton Commander, Total Commander and the other products named above are
trademarks of their respective owners. They are cited only to describe the
tradition this program belongs to; Bifora is not affiliated with any of them.
