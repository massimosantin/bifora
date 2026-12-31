# Changelog

What each release of Bifora added, newest first. The two latest releases
are on [GitHub](https://github.com/massimosantin/bifora/releases), with the
app, the manual in English and Italian, and fuller notes; the source of
every version stays under its tag.

## 0.8.8 — 2026-12-31

- **The manual, reworded.** The introduction and Open as Archive describe
  Bifora's keys on their own terms, in English and in Italian. The app works
  as in 0.8.7.

## 0.8.7 — 2026-12-31

- **Pictures in Markdown.** Formatted, in the viewer and in the quick view,
  draws the pictures a Markdown file names, written as Markdown or as an HTML
  `<img>`, when they are files on this Mac. They are no wider than the window.
  Pictures on the network are not fetched: their description stands in their
  place, as a link.
- **Links in Markdown are followed.** A link to a heading scrolls to it; one
  to another file opens it in a viewer of its own, on the heading it names; a
  folder is shown in the active panel; pictures and PDFs open in their
  application.
- **The margin of what is laid out is whole.** Markdown opened scrolled a
  little down and to the right, which hid part of the margin added in 0.8.6.

## 0.8.6 — 2026-12-31

- **The viewer opens laid out.** A file that can be laid out (Markdown, JSON,
  a property list) now opens in Formatted; Text and Hex are a click or a
  keystroke away. A file opened on a line, or to follow its end, still opens
  in Text.
- **Room around what is laid out.** In Formatted the content keeps a wider
  margin from the edges of the window.

## 0.8.5 — 2026-12-30

- **The terminal's cursor stays at the prompt.** On a Mac whose language and
  region make a pair macOS has no locale for, such as English in Italy, a
  prompt with icons (Oh My Posh, for example) left the cursor some columns to
  its right. The terminal now starts in `en_US.UTF-8` there.
- **The terminal's colours are named.** Settings → Appearance → Colours now
  says which colours the terminal shares with the command output: background,
  text and cursor.

## 0.8.4 — 2026-12-28

- **A name already taken is said.** New Folder with the name of something
  that exists did nothing and gave no message; now it says so. On servers,
  in containers and in pods the same words replace a technical error.
- **Renaming no longer loses files.** On an SFTP server, renaming to the
  name of an existing file replaced that file without asking. On this Mac,
  renaming a folder to the name of another one merged the two. Both are now
  refused, and nothing is touched.

## 0.8.3 — 2026-12-22

- **The Locations menu and the star stand apart from the tabs.** Each is now
  on a colour of its own, indigo and yellow with the System theme. Settings →
  Appearance → Theme → Header chooses among six looks: Plain, as before, Soft
  colours, Full colours, Separate area, Tabs joined to the path, and Star in
  the path bar. The two colours are part of the theme, in the Colours page.

## 0.8.2 — 2026-12-22

- **Security: repositories that run commands.** The settings inside a git
  repository, for example one from a zip, can make git run commands, even
  just to read its state. Bifora now lists them and asks before using git
  there, and without a yes it does not. Before, entering such a folder with
  the git features on, or using Go to File, Search in Files, Copy as Context
  or Clean Up Build Folders on it, was enough to run them.
- **Security: ssh on a Mac with several accounts.** Bifora checks that the
  folder of its ssh connections in `/tmp` is yours alone; another account
  could have made it first and read the passwords passed to ssh.

## 0.8.1 — 2026-12-17

- **Who wrote this line.** Git → Show Authors of the Lines (Blame) lists a
  file with the commit, date and author that last changed each line; the
  tooltip has the message, a click shows everything the commit changed.
- **Open on the Remote's Website.** From the Git menu or the right click, a
  file, a folder or a commit of a history opens in the browser, on GitHub,
  GitLab, Bitbucket, or Gitea, Forgejo and Codeberg.
- **Stash only some files.** Stash Chosen Files…, in the Stash menu and in the
  right click, puts aside the changes of the marked files and leaves the
  others where they are, staged ones too.

## 0.8.0 — 2026-12-17

- **Change your mind.** Git → Discard Changes… takes the chosen files back to
  the last commit, after putting them as they are in the Trash. The commit
  dialog can amend the last commit, its message or its files, and warns when
  it was already pushed; in a clean repository Commit… opens to do only that.
- **What stopped goes on.** A merge, rebase, cherry-pick or revert that
  stopped on a conflict is continued or aborted from the Git menu, which
  names it; so does the Status window.
- **Merge a branch.** Git → Branch → Merge into “main” brings another branch
  into the one you are on. Show History of opens the history of another
  branch, in the other panel, without switching to it.
- **From a commit.** The right click on a commit of a history, or Git → Commit
  under the Cursor, makes a branch or a tag there, applies the commit to the
  current branch (cherry-pick) or undoes it with a new one (revert).
- **Tags.** Git → Tags lists them, makes them, sends them to the remote and
  deletes them.
- **Stop Tracking.** Takes files out of the repository and leaves them on
  disk; Add to .gitignore offers it for files git already tracks.
- The cursor of a history stays on its commit when a new branch or tag
  changes the row.

## 0.7.19 — 2026-12-17

- **Every section of the settings in sight.** The settings window is wider:
  the last sections no longer hide behind the » button of its toolbar, as
  For Developers did in Italian, where the git features are turned on. The
  pictures of the manual show the settings as they are now.

## 0.7.18 — 2026-12-17

- **Git only for those who want it.** The git features are off unless turned
  on in Settings → For Developers → Git, which takes the place of the Git
  section. Without them there is no Git menu, no git button in the toolbar,
  and no branch or Git column in the panels. After this update, turn them on
  there if they are gone; a choice made with the old option is kept.

## 0.7.17 — 2026-12-17

- **Conflict markers stay out of commits.** Stage, Stage All and a commit
  of every change refuse a file in conflict that still holds git's markers,
  and say which one it is; Commit… says so before asking for the message.
- **A merge can always be completed.** Commit… stays available while a merge
  waits for its commit, also when every conflict was resolved with your own
  lines and nothing differs; the dialog says that it completes the merge, and
  the Status window that there is one to complete.

## 0.7.16 — 2026-12-11

- **The manual on dragging marked files.** The manual, in the app and in
  PDF, now says how a drag carries the marked files.

## 0.7.15 — 2026-12-11

- **Marked files dragged together, and it shows.** A drag that starts on a
  marked file carries all the marked ones as items of their own: the icon
  under the pointer shows how many they are.

## 0.7.14 — 2026-12-10

- **Addresses remembered in Connect to Server.** The dialog lists the last
  ten addresses typed, to pick from; Remove from List takes one off.
- **Any SFTP server off the list.** In the SFTP Servers window Delete (or
  Backspace) now also takes a host of `~/.ssh/config` off the list; the file
  is not touched, and the host still opens when its name is typed.
- **Full Disk Access.** Settings → For Developers → File says whether Bifora
  has it and opens that list of System Settings; with it macOS stops asking
  folder by folder.
- **A signature that lasts.** The app is signed with Bifora's own
  certificate instead of ad hoc, so macOS keeps the permissions it granted
  from one update to the next. It asks for them once more after this update.

## 0.7.13 — 2026-12-10

- **WebDAV folders and SharePoint libraries.** Connect to Server… mounts an
  `https://` or `http://` address as a WebDAV volume and shows it in the
  panel, as it does a network share; macOS asks for the login. The address
  of a SharePoint library can be pasted as the browser shows it. SharePoint
  Online wants a Microsoft 365 login that the WebDAV of macOS cannot do: a
  mount that fails there points to the OneDrive sync.
- **Addresses pasted already encoded.** An address with `%20` in it is no
  longer encoded a second time.

## 0.7.12 — 2026-12-07

- **Shares of the network servers.** In the locations dropdown each SMB
  server of the local network opens a submenu with its shares; picking one
  mounts it and shows it in the panel. A server that wants a login first
  says so, and Connect… leaves the password and the share to macOS.

## 0.7.11 — 2026-12-03

- **Formatted files in the quick view.** JSON, property lists, Markdown, RTF
  and SVG show laid out in the other panel (Ctrl+Q); Text and Formatted, at
  the top, choose between this and the file as it is written. The quick view
  is also in the right-click menu of a file, and follows changes of the theme
  and of the viewer's settings.
- **Line numbers in the quick view.** They were meant to be there, but did
  not show.
- **Space moves down.** Space marks or unmarks the item under the cursor and
  goes to the next row, as Insert does; on a folder it still computes its
  size.

## 0.7.10 — 2026-12-03

- **Links that lead out of a git repository.** Copy as Context on such a link
  copied the files of the whole repository, and Search in Files started from
  it searched the whole repository. Both now read the folder the link leads
  to, as they do outside a repository.

## 0.7.9 — 2026-12-03

- **Tabs named after cloud drives.** On the folder of a cloud drive the tab
  shows the name of the service, as the dropdown does: OneDrive instead of
  OneDrive-Personal, iCloud Drive instead of com~apple~CloudDocs. Its tooltip
  still shows the full path, and a bookmark you renamed keeps its name.

## 0.7.8 — 2026-12-03

- **Links moved to a server keep their files.** In 0.7.7, moving a link to a
  folder to a server with some files skipped put in the Trash the files the
  link leads to. Now they stay, and only the link goes, once all was sent.
- **Each cloud drive once.** OneDrive puts a link beside its own folder, and
  the dropdown of the panels listed both. A drive is now listed once, by the
  name of its service, with the account only when there is more than one.

## 0.7.7 — 2026-12-02

- **Links to folders open.** A symbolic link to a folder refused to open: it
  is now entered under its own path, and Backspace goes back to where the
  link is. Searches, Go to File, comparisons and disk space work inside it,
  and a link selected for Copy as Context, the check for secrets or an
  upload is no longer read as empty. A link to an application launches it.

## 0.7.6 — 2026-12-02

- **Cloud marks on the icons.** In the folders of iCloud Drive, OneDrive and
  the other cloud services, a blue cloud marks what is only in the cloud and
  a green tick the files on this Mac. The tooltip of the icon says it in
  words, the marks follow downloads by themselves, and showing them
  downloads nothing. Settings → Appearance can turn them off.

## 0.7.5 — 2026-12-02

- **Tabs named after bookmarks.** A tab on a bookmarked folder shows the
  name of the bookmark instead of the folder's; its tooltip still shows the
  full path. Settings → Bookmarks can turn this off.
- **Rename in Settings → Bookmarks.** A Rename button edits the name of the
  selected bookmark in its row: Return keeps it, Esc leaves it as it was.

## 0.7.4 — 2026-12-02

- **Rename in place.** Hold the mouse button still on a file or folder for
  a moment and its name opens in a field over the row, the base name
  selected: Return renames, Esc or a click elsewhere leaves it as it was.
  A click or a drag works as before. On servers, containers and pods too.
- **Rename a bookmark from its menu.** The bookmarks menu (the star, Ctrl+D)
  offers Rename for the bookmark of the folder shown, and, with Option
  held, for any of them; an empty name gives back the name of the folder.

## 0.7.3 — 2026-12-01

- **Cut values show whole.** A name or value too long for its column, ending
  in `…`, shows whole over its cell while the mouse rests on it, as in the
  list view of the Finder: in the panels and in every other list of the app.
- In Synchronize Folders, Return shows the row in both panels and
  Cmd+Return synchronizes; before, Return synchronized whenever there was
  something to do.

## 0.7.2 — 2026-12-01

- **Open as Archive** (Shift+Cmd+Down, or Ctrl+Page Down) enters any
  file as an archive, whatever its name: a `.pak`, `.apk` or `.docx` that is
  a zip, say. The File menu names it so with the
  cursor on a file, a file that is not an archive Bifora can read gets a
  message instead of a beep, and it works on servers, containers and pods.
- The manuals and the test plan now say what the app does where they had
  fallen behind; every case of the test plan has its own ID.
- `bifora --help` names `k8s://` addresses too.

## 0.7.1 — 2026-11-30

- **A specification of Bifora** in `docs/spec`: the principles of the app
  and, area by area, what it must do, as numbered requirements.
- Fixed: Stage in the right-click menu of the Git Status window staged files
  that may hold secrets without asking first.
- Fixed: Run and Run in Terminal were not dimmed on a server with only SFTP,
  nor on ConfigMaps and Secrets.
- Fixed: your own commands running in the background went on after Bifora
  quit; they now end with it.

## 0.7.0 — 2026-11-30

- **Settings → Containers**: Docker and Podman containers (on, as before),
  Kubernetes pods (off unless turned on) and the production contexts.
- **Kubernetes pods in a panel**: the running pods of kubectl's current
  context in the locations dropdown, one item per container, and Go →
  Open a Kubernetes Pod for any context. Their files are browsed, viewed,
  edited and copied both ways through `kubectl exec`, with no `tar` needed;
  the terminal and the command line run `kubectl exec -it` there.
- **Production contexts** (`*prod*` unless changed): a red panel bar, and
  every write asks first.
- **Commands → Kubernetes**: a container's log followed in the viewer, or
  the previous one of a crash; ConfigMaps and Secrets as read-only
  folders; render with Kustomize or Helm; compare with the cluster and
  apply after a question; port-forwards, listed in the Dock menu.
- Fixed: a folder of a remote panel could show the icon of a file.
- Recent folders show servers, containers and pods by their readable
  address.

## 0.6.9 — 2026-11-30

- Fixed: an archive entered from an SFTP server or a container left you,
  at `..`, in a temporary folder of this Mac. Return on an archive there
  now enters a copy of it, `..` goes back to the server's folder and the
  copy is deleted; the header shows the archive's address on the server.

## 0.6.8 — 2026-11-30

- **Change what an archive holds**: F5 or F6 into a zip, tar or 7z open in
  the other panel adds files to it (Cmd+V and dragging too), F8 inside it
  deletes them, F6 inside it moves them out. The archive is packed again
  in its format and replaced only when complete; a protected zip keeps
  its password.
- Fixed: packing one folder named like `Nuwa.Lindale.App` proposed
  `Nuwa.Lindale.zip`; the whole name is kept now.

## 0.6.7 — 2026-11-30

- Fixed: a folder named like an application, such as a repository cloned
  as `Nuwa.Lindale.App`, showed as a broken app and could not be entered.
  It is now a folder, with a folder's icon and kind, unless it really is
  laid out like a bundle.

## 0.6.6 — 2026-11-29

- **A real terminal under the panels**: the command line types into your
  own `zsh`, kept open, where `vi`, `top`, `less` and `sudo` work. A `cd`
  in the shell moves the panel and moving the panel takes the shell along;
  a program that keeps running gets the keyboard and gives it back. Ctrl+O
  shows it, Ctrl+Option+O (or the zoom button) in the whole window, and on
  a server or in a container it is a shell there (`ssh`, `docker exec`).
- **Detach the terminal** into a window of its own; another shell starts
  under the panels.
- **Terminal or command output**, in Settings → Terminal: the command line
  can still run each line on its own with its output and exit code, as
  before; Ctrl+O shows the one chosen, Ctrl+Shift+O the other.
- **Help → Acknowledgements**: the licences of Sparkle, SwiftTerm and
  Solarized, also in `THIRD-PARTY-NOTICES.md`.
- Fixed: Markdown laid out in the viewer did not wrap its paragraphs when
  Wrap was off.

## 0.6.5 — 2026-11-29

- **The SFTP Servers window** (Ctrl+Cmd+K): servers kept by name, in
  groups, each with its user, port, start folder, an SSH key of its own,
  notes and its password in the Keychain; the servers used lately and the
  hosts of `~/.ssh/config` with them. The locations dropdown and the Dock
  menu list the saved servers by name.
- **Servers with no SFTP** (routers, NAS boxes, devices with Dropbear or
  BusyBox) open through their shell: `ls`, `cat`, `mkdir`, `mv`, `rm` over
  the same connection, nothing to install.
- **The command line on a server or in a container** runs there, in the
  panel's folder, and a `cd` moves the panel; Shift+Return and Open
  Terminal Here open `ssh` (or `docker exec`) in the terminal. On a server
  that offers only SFTP it is dimmed.
- Fixed: the output pane showed its first lines, not the last, when it
  opened or grew after a command.

## 0.6.4 — 2026-11-29

- **Markdown as it reads** in the viewer's Formatted mode (Cmd+3):
  headings, bold and italic, lists, quotes, code, tables and links that
  open in the browser, in the colours of the theme.
- The README says who Bifora is for and where it comes from.

## 0.6.3 — 2026-11-29

- **Zip archives protected by a password open.** The names are listed
  without the password; the first time a file has to come out (F5,
  Option+F9, Return, F3, Quick Look) the password is asked, asked again
  when wrong, and remembered for that archive until Bifora quits.
- **Pack with Password…** (File → Archive) makes a zip encrypted with
  AES-256. Only zips can be protected.
- Fixed: extracting from a protected zip could leave Bifora waiting
  forever, and a wrong password left files full of zeros.
- Fixed: the fields of the password dialogs, of the passphrase of an SFTP
  key and of Open Docker Container had no width and could not be used.

## 0.6.2 — 2026-11-29

- **Settings → Appearance in four pages**: Theme, Colours, Name Colours,
  Fonts, each with its preview, instead of one very tall page.

## 0.6.1 — 2026-11-29

- Colours and name rules can be changed on any theme: the first change to
  a ready-made one makes a copy "(custom)" and uses it.
- The colour lists say what they are for, with Light and Dark heads; a new
  name rule gets a colour that reads on the theme's background.
- The viewer's font size is on the Appearance page.

## 0.6.0 — 2026-11-29

- **Settings → Appearance**, with a live preview.
- **Light or dark** for Bifora alone, or as the system is.
- **Themes of colours** for the panels, the bar above them, the Git
  letters, the command line, the output and the viewer: System, Classic
  Blue, Solarized and High Contrast, each light and dark.
- **Your own themes**: change any colour, light and dark; rename, delete,
  export and import them as JSON.
- **Colours for names by kind**, with patterns such as `*.zip;*.7z`.
- **Fonts** for the panels (the rows follow), the command line and the
  viewer.

## 0.5.3 — 2026-11-29

- **The Dock icon's menu**: what is going on (operations in the background,
  the repository of the active panel), what can be opened (a new Bifora
  window, a new tab on either side, the folder of the front Finder window)
  and where to go (recent folders, bookmarks, places, disks, SFTP servers,
  containers, Go to Folder). Folders open in the active panel, with Option
  in the other one.
- **Owner and group in Change Attributes** (Cmd+I); another user, or a
  group you are not in, asks for an administrator's password.

## 0.5.2 — 2026-11-29

- **Drag tabs** along their bar to reorder them, or onto the other panel's
  bar to move them there (with Option, to copy them).

## 0.5.1 — 2026-11-29

- Fixed: the `bifora` command, run through its link, wrote in Italian
  whatever the language of the app.

## 0.5.0 — 2026-11-29

- **Automatic updates** with Sparkle: Bifora → Check for Updates, and
  checks by itself once allowed; each version is signed.
- **Merge conflicts** resolved one conflict at a time, ours and theirs side
  by side (Git → Resolve Conflict…).
- **Compare with a branch or commit**: the files that differ, and the
  folder as it was there in the other panel.
- **Docker and Podman containers** in a panel, like an SFTP server.
- **Quick filter** (Option+Cmd+F), **quick view** in the other panel
  (Ctrl+Q), **recent folders** (Option+Down).
- **Change Attributes** (Cmd+I): dates, permissions and Finder tags.
- **Spotlight** in Find Files, in the folder or on the whole Mac.

## 0.4.0 — 2026-11-28

- **The `bifora` command**: opens folders of the terminal in Bifora
  (`bifora -l`, `-r`, a file at a line, a comparison of two files).
- **Menus in order**: File, Panels, Tools, Commands, and a Help menu with
  the manual and the keyboard shortcuts.
- **Right-click menus** on files, folders, the path, the branch, tabs, the
  command line, the output, commits, the viewer and the search windows.
- **New File** (Shift+F4) and **Reopen Closed Tab** (Shift+Cmd+T).

## 0.3.0 — 2026-11-28

- **For developers**: the built-in viewer with syntax colours and file
  comparison; your editor on F4; Search in Files and Go to File; Git
  worktrees and recent changes highlighted.
- **For agents**: Copy as Context, Launch Agent Here, Bifora as an MCP
  server, and a warning before secrets leave the Mac.
- **SFTP panels**, **disk space** (folder sizes, What Takes Space, Clean Up
  Build Folders), **project commands**, **your own commands**,
  multi-rename, checksums, links and the executable bit.

## 0.2.0 — 2026-11-28

The first release: two panels with tabs; keyboard first with a row of
function keys; a command line running `zsh`; archives opened like folders;
operations in the background; columns of your choice; Compare and
Synchronize Folders; Find Files; locations and bookmarks; Git in the
panels, from status to push; English and Italian.
