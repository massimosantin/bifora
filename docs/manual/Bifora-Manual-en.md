# Bifora User Manual

*Last updated: 28 December 2026*

## 1. Introduction

Bifora is an orthodox file manager for macOS: two file panels side by side, a command line under them, and every operation within reach of the keyboard. It follows Total Commander most closely for keys and behaviour, adapted to Mac conventions, and also borrows from Norton Commander, Midnight Commander and FAR Manager.

It is a native app written in Swift with AppKit; its only third-party part is Sparkle, which keeps it up to date. The interface is available in English and Italian.

### What it does

- Two panels with tabs; each tab keeps its own folder, cursor, selection, sort order and history.
- Copy, move, rename, delete and Trash, with operations that can run in the background.
- Archives (zip, tar, 7z and more) that open like folders, plus packing and unpacking.
- File search by name, content, size and date.
- A command line running your own `zsh`, and a terminal one key away.
- Git built in: status per file, staging, diffs, commits, changes discarded, history, branches, merges, stash, tags, remotes and worktrees, comparison with any branch or commit, and merge conflicts resolved one at a time.
- Folders of servers over SFTP, and the files of Docker and Podman containers, in a panel like any other.
- Themes of colours, ready-made or your own, light and dark, and the fonts of your choice.
- Tools for developers: a viewer with syntax colours, file comparison, your editor on F4, search in files, Go to File, multi-rename and checksums.
- Help for working with AI agents: files copied as context for a language model, an agent launched in the folder, Bifora as an MCP server, and a warning before secrets leave the Mac.
- Project commands from `package.json`, Makefiles and other project files, and commands of your own.
- A `bifora` command, to open a folder of the terminal in a panel.
- What takes disk space, and a cleanup of build folders.
- Updates that install themselves, signed by Bifora.

### Requirements

- macOS 14 (Sonoma) or later.
- `git`, for the Git features. Xcode or Apple's Command Line Tools install it; without it the rest of Bifora works and Settings → For Developers → Git says it is missing.
- For the rest, the tools you already use when they are installed: the `ssh` and `sftp` of macOS for servers, your editor, your agent, and the tools of your projects (npm, make, swift, cargo…).
- To build from source: a full Xcode installation. The Command Line Tools alone cannot build the package.

### Building and launching

From the project folder, build and open the app:

```bash
Scripts/build-app.sh --run
```

This builds the release configuration into `build/Bifora.app` with an ad hoc signature and opens it. `Scripts/build-app.sh debug` builds the debug configuration instead. Copy `Bifora.app` to `/Applications` to keep it.

Because the signature is ad hoc, macOS asks again for the permissions it granted (Desktop, Documents, local network) after every rebuild. Run `Scripts/make-signing-identity.sh` once to stop that: it makes a self-signed certificate in the login keychain, and every build from then on is signed with it and keeps its permissions. Grant them: without them the panels cannot list those folders. To be asked once instead of folder by folder, give Bifora Full Disk Access: Settings → For Developers → File → **File access** says how it stands and opens that list of System Settings; turn Bifora on there, then quit and reopen it.

### Keeping Bifora up to date

**Bifora → Check for Updates…** looks for a new version. At the second launch Bifora asks whether to look by itself from then on; Settings → Updates changes that answer, and can let it download and install updates without asking. A new version is shown with its notes; **Install Update** downloads it, checks that it carries Bifora's signature, and relaunches Bifora on it. A version without that signature is never installed.

A copy downloaded from GitHub is signed with Bifora's own certificate, not one issued by Apple, and is not notarized, so macOS blocks its first launch. Open it once, then choose **Open Anyway** in System Settings → Privacy & Security; or remove the quarantine flag in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Bifora.app
```

A copy you build yourself from source updates in the same way; a build run from the terminal (`swift run`) does not.

### Where Bifora keeps its state

Settings, bookmarks, tabs, folders and window layout are stored in the preferences domain `it.santin.Bifora` and restored at the next launch.

## 2. The main window

The window is one frame with two openings: a left and a right panel, each with its own tabs, and a shared command line and button bar underneath. Exactly one panel is active at a time; Tab switches to the other one.

![The Bifora main window with two panels; two files are marked in red in the left panel](images/en/main-window.png)

*The main window. The left panel is active, with two files marked (red) and the cursor on budget.xlsx; the status line counts what is marked.*

From top to bottom the window holds:

1. **Toolbar** – buttons for the common commands. View → Show Toolbar hides it; View → Customize Toolbar… changes it.
2. **Panel header** (one per panel) – the Locations dropdown and the bookmark star, each on a colour of its own to set them apart from the tabs (Settings → Appearance chooses the look), the tab strip with a **+** button, and the path of the folder shown. Inside a git repository the header also shows the branch with the commits to push and to pull.
3. **File list** – one row per item, with the columns Name, Ext., Size and Modified, plus a git status column inside a repository. The first row, `..`, goes to the enclosing folder. A value too long for its column ends in `…`: rest the mouse on it to read it whole.
4. **Status line** (one per panel) – how many files and folders the folder holds and their total size, or, while files are marked, "*n* of *m* selected — *size* of *size*". It also shows the free space on the volume.
5. **Terminal** – a real terminal under the panels, where the command line runs (Ctrl+O shows or hides it); the output of project and own commands has a pane of its own (Ctrl+Shift+O).
6. **Command line** – a `zsh` prompt in the folder of the active panel (section 9).
7. **Function-key bar** – F2 Refresh, F3 View, F4 Edit, F5 Copy, F6 Move, F7 New Folder, F8 Delete. Each one is also a button you can click. A right click (or Control-click) on a button lists what its key does alone and with Shift, Option, Control and Command, for example Rename (Shift+F6) and Sort by Size (Control+F6) on F6; choose an item to run it. While you hold Shift or Option the buttons show what the keys do with it (F6 Rename, F8 Delete Permanently…), and clicking runs that; keys that do nothing with it are dimmed.

### Active and inactive panel

Commands act on the **active** panel: its marked files, or the file under the cursor when nothing is marked. Copy and move send files to the folder of the **inactive** panel. Click in a panel or press Tab to make it active.

### Tabs

Each panel can hold several tabs. A tab keeps its own folder, cursor, marks, sort order and back/forward history, and reads its folder only the first time it is shown. A tab is titled with the name of its folder or, on a bookmarked folder, with the name of the bookmark (unless turned off in Settings → Bookmarks); on the folder of a cloud drive, with the name of the service (**OneDrive** for `OneDrive-Personal`). Its tooltip always shows the full path.

| Action | Key |
| --- | --- |
| New tab on the same folder | Cmd+T |
| Open the folder under the cursor in a new tab | Cmd+Return |
| Close the tab | Cmd+W |
| Close the other tabs | Option+Cmd+W |
| Reopen the tab closed last | Shift+Cmd+T |
| Next / previous tab | Ctrl+Tab / Ctrl+Shift+Tab |

Drag a tab along the bar to put it elsewhere among the tabs; a line shows where it will go. Drop it on the tab bar of the other panel to move it there, at that place, with its folder and sort order; hold **Option** while dropping to copy it instead. The only tab of a panel is always copied, since a panel always keeps one.

Right-click a tab to duplicate it, open or move it to the other panel, copy its path, close it, close the others or those to its right, or reopen the one closed last. Tabs, folders and the window layout come back at the next launch.

### Menus

Every command is in the menu bar with its shortcut:

| Menu | What it holds |
| --- | --- |
| File | Open, View, Compare Files, Edit, New Folder, New File, Copy, Move, Rename, Multi-Rename, Trash and Delete, the **Archive** submenu (Pack, Unpack) and **Copy to Clipboard** (Copy Path, Copy as Context), Show in Finder |
| Edit | Undo, Cut, Copy, Paste, Select All, for text fields |
| Selection | Select and deselect by pattern, invert, select all |
| View | Refresh, hidden files, changes highlighted, sorting, folder sizes, the toolbar |
| Panels | The tabs, Reopen Closed Tab, Switch Panel, Swap Panels, Target = Source |
| Tools | Find Files, Search in Files, Compare and Synchronize Folders, What Takes Space, Clean Up Build Folders, Checksums, symbolic links, the executable bit |
| Commands | The command line, the output, My Commands, Project Commands, the terminal and the agent |
| Git | The repository of the active panel (section 8); there when the git features are turned on |
| Go | Places, history, Go to Folder, Go to File, SFTP servers, bookmarks |
| Window | Minimize, Zoom, Operations in Progress, Bring All to Front |
| Help | The manual (Cmd+?), Keyboard Shortcuts, What's New in This Version, Bifora on GitHub, Report a Problem, Acknowledgements (the licences of what Bifora uses) |

**Help → Keyboard Shortcuts** lists every key of the menus, with the menu it is in, and those of the file list; type in its field to find a command or a key. **Help → Bifora Manual** opens this manual, the PDF that comes inside the app, in the language of the interface, with the app that opens PDFs (Preview unless changed); a copy without the PDF opens the manual on GitHub instead. The search field at the top of the Help menu, added by macOS, finds any menu item by name.

### Right-click menus

The right click (or Control-click) opens a menu of what fits where you click:

| Where | What it offers |
| --- | --- |
| A file or folder | Open, Open in a New Tab, Open in the Other Panel, **Open With** (the applications that open the file, the usual one first), View, **Quick View in the Other Panel** (ticked while it is on), Edit, Compare Files, the file operations, Pack or Unpack, a **Git** submenu inside a repository, **My Commands**, Show in Finder, Copy Path, Copy as Context, Calculate Size of a folder, Checksums of a file |
| The empty part of a list, or `..` | New Folder, New File, Paste, Refresh, Sort, Show Hidden Files, Open Terminal Here, Launch Agent Here, Calculate Folder Sizes, What Takes Space, Copy Path of the Folder, Show the Folder in Finder, Add to Bookmarks |
| The path above a panel | Every folder it is in, up to the disk (on a server, up to `/`): choose one to go there; with **Option** held, it opens in the other panel. Then Copy Path of the Folder, Open in the Other Panel, Open Terminal Here, Show the Folder in Finder, Add to Bookmarks |
| The branch above a panel | Status, Show Changed Files, Commit, Fetch, Pull, Push, Branch |
| A tab | See Tabs above |
| A commit of a history | Open the Commit, Show Diff, Open on the Remote's Website, New Branch from Here, New Tag Here, Cherry-Pick, Revert, Copy Hash, Copy Message |
| The command line | Besides Cut, Copy and Paste: **History** with the commands run lately, Insert File Name, Path or Current Folder, Run in Terminal, Clear the Line |
| The output pane | Copy All, Save Output…, Repeat the command, Stop, Clear Output |
| The viewer | Open in Editor at This Line, Copy Path and Line, Go to Line…, Find… |
| Compare Files | Open This Side in Editor, the next and previous difference, Swap Sides |
| Search in Files | Open in Editor, View, Show in Panel, Copy Path, Copy Path and Line |
| Find Files | Go to File, View, Edit, Show in Finder, Copy Path |
| The Git Status window | Go to File, Stage, Unstage, Discard Changes, Copy Path |
| A key of the F-key bar | What the key does alone and with Shift, Option, Control and Command |
| A column header | The columns to show |

In the viewer and in Compare Files the right click first moves the cursor where you clicked, so "this line" is the line under the pointer.

### Drag and drop

Drag files from one panel to the other, or between Bifora and Finder or other apps. A drag that starts on a marked file carries all the marked ones together, and the icon under the pointer shows how many they are; one that starts on a file that is not marked carries that file alone.

### The Dock icon

A right click (or a long click) on Bifora's icon in the Dock opens a menu that works even while Bifora is behind other windows; every choice brings it forward.

- **What Is Going On**: the copies and moves running in the background, with how far they have got (a choice shows the Operations in Progress panel), and the repository of the active panel: branch, changes, commits to push or pull (a choice opens the Status window). The section appears only when there is something to show.
- **Open**: **New Bifora Window** starts another Bifora beside this one; **New Tab on the Left** or **on the Right** opens a tab on the folder that side shows; **Folder of the Front Finder Window** opens in a new tab what the Finder is showing (the Desktop when no Finder window is open). The first time, macOS asks whether Bifora may control the Finder; the answer can be changed in System Settings → Privacy & Security → Automation.
- **Go To**: the last ten **Recent Folders**, the **Bookmarks**, and **Places** (the favourite folders, the disks, the SFTP servers saved and used lately and the containers running), then **Go to Folder…**. A folder opens in the active panel; with **Option** held, in the other one.

Folders dropped on the Dock icon open in new tabs.

## 3. Navigating

Move the cursor with the arrow keys and press Return to open what is under it; Backspace goes back up. Everything below also works from the **Go** menu.

### Moving the cursor

| Key | Moves to |
| --- | --- |
| Up / Down | Previous / next row |
| Home / End | First / last row |
| Page Up / Page Down | One screen up / down |

### Opening items

- **Return** (or a double-click) on a folder enters it. On a file it opens it in its default app.
- On a symbolic link it does what it would on what the link leads to. A folder entered through a link keeps the path of the link, so **Backspace** goes back to where the link is.
- On an archive (zip, tar, 7z…) Return opens it like a folder (section 6).
- On an app or another package, Return launches it. **Shift+Cmd+Down** or **Ctrl+Page Down** enters the package instead (File → Show Package Contents); on a file, the same keys open it as an archive (section 6).
- **Backspace**, **Cmd+Up**, **Ctrl+Page Up** or Return on the `..` row goes to the enclosing folder, with the cursor on the folder you came from.

### History

Each tab remembers the folders it visited. **Option+Left** goes back and **Option+Right** goes forward, like a web browser.

### Recent folders (Option+Down)

Go → **Recent Folders…** (**Option+Down**, also a submenu of the right-click menu on the path above a panel) lists the last 40 folders visited in any panel and tab, the latest first; servers and containers included. Pick one to go there in the active panel; with **Option** held, each item opens in the other panel. **Clear the List** at the bottom empties it.

### Standard places

| Place | Key |
| --- | --- |
| Home | Shift+Cmd+H |
| Desktop | Shift+Cmd+D |
| Documents | Shift+Cmd+O |
| Downloads | Option+Cmd+L |
| Applications | Option+Cmd+A |
| Volumes | Shift+Cmd+C |
| Disk root | Cmd+/ |
| Go to Folder… | Shift+Cmd+G |

Go to Folder… takes an absolute path, a path relative to the panel, or one starting with `~`. If the path names a file, the panel opens its folder with the cursor on the file.

### Locations dropdown

The dropdown at the left of each panel header lists, the way Finder's sidebar does: disks and volumes with their free space, cloud drives (iCloud Drive, OneDrive, Proton Drive, Google Drive, Dropbox…), favourite folders and the file servers found on the local network. **Option+F1** opens the one of the left panel, **Option+F2** the one of the right. A cloud service goes by its name, with the account only when it has more than one, and is listed once even when a link to its folder is beside it (as OneDrive makes). The tab of the panel uses the same name; the list of files shows the names on disk.

Picking a volume or cloud drive returns to the last folder you viewed on it. **Connect to Server…** asks for an address such as `smb://server/share`; macOS asks for the password and mounts the share, which then opens in that panel. The field keeps the last ten addresses you typed: open its list to pick one, or start typing and it completes; **Remove from List** takes the one shown off the list. An address that starts with `https://` (or `http://`) is a WebDAV folder, mounted the same way: a Nextcloud or NAS folder, or a library of a SharePoint server, whose address can be pasted as the browser shows it. SharePoint Online (`….sharepoint.com`) wants a Microsoft 365 login that the WebDAV of macOS cannot do: sync the library with OneDrive and it is among the cloud drives.

A server of the local network opens a submenu with its shares, read when you first point at it. Picking a share mounts it and opens it in the panel; macOS asks for the password if needed. A server that shows its shares only after a login says so: **Connect…**, at the bottom of the submenu, lets macOS ask for the password and the share.

In the folders of a cloud service, icons tell where a file is:

| Mark | Meaning |
| --- | --- |
| Blue cloud | Only in the cloud: macOS downloads the file when something opens it. On a folder: its list has never been read on this Mac |
| Green tick | The file is available on this Mac |

A folder already read has no mark, since what is inside may be in either place. Rest the mouse on the icon to read the state. The marks follow downloads within a couple of seconds, and showing them downloads nothing. "Always keep on this device" of OneDrive looks like any file available on this Mac. Settings → Appearance (Theme page) turns the marks off.

### Bookmarks

Bookmarks are a list of folders shared by both panels.

- **Ctrl+D**, or a click on the star in the panel header, shows the list. Pick one to go there.
- **Cmd+D** bookmarks the folder of the active panel. A full star means the folder shown is already a bookmark; the same menu can remove it.
- **Rename “name”…** in the same menu gives the bookmark of the folder shown another name; with **Option** held, every bookmark of the menu turns into Rename, so any of them can be renamed from there. An empty name gives back the name of the folder.
- **Manage Bookmarks…** (also in Settings → Bookmarks) adds, removes, renames and reorders them with Move Up / Move Down.
- A tab on a bookmarked folder shows the name of the bookmark; the tooltip still shows the full path.

### Working with both panels

| Action | Key |
| --- | --- |
| Switch panel | Tab or Shift+Tab |
| Swap the folders of the two panels | Cmd+U |
| Open the same folder in the other panel (Target = Source) | Cmd+E |

### Sorting and display

Click a column header to sort by it; click again to reverse. From the keyboard:

| Sort by | Key |
| --- | --- |
| Name | Ctrl+F3 |
| Extension | Ctrl+F4 |
| Date | Ctrl+F5 |
| Size | Ctrl+F6 |

Folders stay above files and the `..` row stays first. **Shift+Cmd+.** shows or hides hidden files.

### Quick filter (Option+Cmd+F)

View → **Quick Filter** opens a field above the list: what you type keeps only the names that contain it, whatever the capitals and accents; with `*`, `?` or `;` it is a pattern, as in Select Group (`*.swift;*.ts`). The status line says how many rows are hidden. Marks stay on hidden rows too, and commands act on what you see. **Esc** in the field, or Option+Cmd+F again, closes it and shows everything; going to another folder closes it too. **F2** or **Cmd+R** reads both panels again; Bifora also refreshes by itself when files change.

### Folder sizes

The Size column shows \<DIR> for folders and \<PKG> for apps and other packages. Press **Space** on a folder to compute its size; Space also marks it (section 4).

**View → Calculate Folder Sizes** (**Option+Cmd+Return**) computes the size of every folder of the panel, a row at a time, and the status line gives the total when it is done. Sorted by size, the folders are then ordered by theirs too. To see what fills a folder, level by level, use What Takes Space (section 11).

## 4. Selecting files

Bifora distinguishes the **cursor** (the highlighted row) from **marks** (the files picked for an operation). A command acts on the marked files of the active panel; with nothing marked, it acts on the file under the cursor. The status line shows how many files are marked and their total size.

### Marking one file at a time

| Key | Effect |
| --- | --- |
| Insert | Mark or unmark the file under the cursor and move down |
| Space | Mark or unmark the file under the cursor and move down; on a folder, also compute its size |
| Shift+Down / Shift+Up | Mark or unmark and move down / up, to mark a run of files |

### Marking by pattern

| Command | Key |
| --- | --- |
| Select Group… | keypad + or Cmd++ |
| Deselect Group… | keypad − or Cmd+− |
| Invert Selection | keypad \* or Cmd+\* |
| Select All | Cmd+A |
| Deselect All | Shift+Cmd+A |

Select Group… and Deselect Group… ask for a name pattern. Patterns use shell wildcards and ignore case:

- `*` stands for any run of characters, `?` for one character.
- Several patterns are separated by `;`, for example `*.jpg; *.png`.
- `*.*` matches every file, with or without an extension.

The `..` row is never marked. Marks belong to the tab: each tab keeps its own.

### Comparing the two panels (Shift+F2)

Tools → **Compare Folders** compares the lists of the two panels by name and marks in each one:

- what the other panel lacks, files and folders alike;
- the newer of two files with the same name (dates less than two seconds apart count as equal);
- both files when they have the same date but a different size, and both items when a file in one panel has the name of a folder in the other.

Folders found in both panels are not looked into: to compare what they hold, use Synchronize Folders (section 5). Names match whatever their capitals when either volume ignores capitals, as macOS volumes usually do. When nothing differs, a message says that the panels hold the same files.

The marks are ordinary marks: **F5** in each panel then copies what is missing or newer to the other side.

## 5. File operations

Every operation acts on the marked files of the active panel, or on the file under the cursor when nothing is marked. Copy and move propose the folder of the other panel as the destination.

| Operation | Key | Notes |
| --- | --- | --- |
| Copy | F5 | To the other panel, or to any path typed |
| Move / Rename | F6 | Moves; with one file and a new name, renames it |
| Rename | Shift+F6 | Renames the file under the cursor in place |
| New Folder | F7 | Creates a folder in the active panel |
| New File | Shift+F4 | Creates an empty file and opens it in your editor |
| Move to Trash | F8, Forward Delete or Cmd+Backspace | Asks for confirmation first |
| Delete Permanently | Shift+F8 or Shift+Forward Delete | Cannot be undone |
| Copy files to the clipboard | Cmd+C | As in Finder |
| Paste files from the clipboard | Cmd+V | Copies them into the active panel |
| Copy Path | Option+Cmd+C | Full paths of the targets, one per line |
| Copy as Context | Option+Shift+Cmd+C | The files with their contents, for a language model (section 12) |
| Show in Finder | Shift+Cmd+R | Selects the item in a Finder window |
| Multi-Rename… | Ctrl+M | Renames many files at once from a pattern |
| Make Symbolic Link… | Ctrl+Shift+F5 | A link to the item, in the folder of the other panel |

### Copy and move

1. Mark the files, or put the cursor on one.
2. Press **F5** to copy or **F6** to move. A dialog shows what will be copied and proposes the folder of the other panel.
3. Edit the destination if needed and press **Return** (or click Copy / Move). Press **Option+Return**, or click **In Background**, to run it in the background instead.

How the destination is read:

- It is a folder to copy **into** when it ends with `/`, when it is an existing folder, or when more than one file is copied.
- Otherwise, with a single file, it is the file's new full name: F6 with a new name renames or moves-and-renames.
- Relative paths are resolved against the active panel's folder, and `~` stands for your home folder.
- A folder cannot be copied or moved into itself, even through a symbolic link or with different capitals.

On the same volume a copy is cloned when the file system supports it (APFS), so it is instant and takes no extra space.

### When a file already exists

If a file with the same name is in the destination, Bifora shows both, with their sizes and dates, and asks:

| Button | Effect |
| --- | --- |
| Overwrite | Replace this file |
| Overwrite All | Replace this and every later clash |
| Skip | Leave this file as it is |
| Skip All | Leave every later clash as it is |
| Cancel | Stop the operation |

When an item cannot be copied, for example a socket or device file, the error dialog offers Skip, Skip All or Cancel; the operation goes on with the next item unless you cancel.

### Rename and New Folder

**Shift+F6** asks for the new name with only the base name selected, so the extension stays unless you change it. A name cannot contain `/`.

With the mouse, press a file or a folder and hold the button still for a moment (less than a second): its name opens in a field over the row, the base name selected. **Return** renames; **Esc**, or a click anywhere else, leaves the name as it was. Moving the mouse while holding drags the item as usual. It works on remote locations too, not in archives or in a history.

**F7** asks for a name. A path such as `a/b/c` creates the intermediate folders too. A name that exists already is refused.

### Multi-Rename (Ctrl+M)

File → **Multi-Rename…** renames the marked files together, or every file of the list when nothing is marked. The new name is built from two masks, one for the name and one for the extension, where these placeholders stand for parts of the old name:

| Placeholder | Stands for |
| --- | --- |
| `[N]` | The name, without the extension |
| `[N1-3]` | Letters 1 to 3 of the name |
| `[N4-]` | The name from the fourth letter on |
| `[E]` | The extension |
| `[C]` | A counter: its start, step and digits are set below the masks |
| `[P]` | The name of the folder the file is in |
| `[Y]-[M]-[D]` | The date the file was modified |
| `[h].[m].[s]` | The time it was modified |

The **Placeholders** menu inserts them. Below, **Find** and **Replace with** change a text in every name, also as a regular expression (`$1` in the replacement stands for the first group) and with **Match case**, and **Letters** sets the capitals: As they are, all small, ALL CAPITALS, First letter capital or Capitals For Each Word.

![The Multi-Rename sheet renaming six photos to Venice-001.JPG and on](images/en/multi-rename.png)

*Multi-Rename: six photos renamed with the mask `Venice-[C]` and a counter of three digits.*

The list shows every old and new name as you type. Names that would clash, or that a file cannot have, are shown in red with the reason, and **Rename** stays dimmed until there are none. Names swapped between files are handled. After renaming, **Undo Renaming** puts the old names back while the sheet is open and, once they all are, closes the sheet.

### Dates, permissions, owner and tags (Cmd+I)

Tools → **Change Attributes…** (**Cmd+I**, also in the right-click menu of a file) changes, for the file under the cursor or the marked ones:

- the **modification and creation dates**, each with its checkbox, and **Now** to set the present moment;
- the **permissions**, as a grid of read, write and execute for owner, group and others, with the octal value beside it; a box that differs between the files shows a dash and is left alone unless you click it;
- the **owner** and the **group**, chosen from the users of this Mac (and root) and its groups; when the files differ, **Different: each stays as it is** leaves them alone;
- the **Finder tags**: those shared by all are shown, and you can add and remove names.

You can give your files to any group you belong to. Giving them to another user, or to a group you are not in, needs an administrator: Bifora changes the rest, then macOS asks for an administrator's password in its own dialog (Bifora never sees it) and changes the owner and the group; if you cancel, they stay as they were and the sheet says so.

With folders among the targets, **What the folders hold too** changes what they hold as well. Only what you touched is written; the rest stays as it was on each file.

### Checksums, links and the executable bit

- Tools → **Checksums…** computes the MD5, SHA-1, SHA-256 and SHA-512 of the marked files; the menu at the top chooses which one is shown. Paste a value into **Compare with** to check it: the matching file is marked in green. **Copy** and **Save…** write the checksums as `shasum` does. On a file of checksums, such as `SHA256SUMS` or `name.sha256`, the same command checks every file it lists.
- Tools → **Make Symbolic Link…** (**Ctrl+Shift+F5**) makes, in the folder of the other panel, a link to the item under the cursor.
- Tools → **Make Executable or Not** sets the executable bits of the marked files, or clears them when they are all set.

![The Checksums window showing the SHA-256 of a zip file, matching the value pasted in](images/en/checksums.png)

*Checksums: the SHA-256 of a download compared with the value published for it.*

### Trash and permanent deletion

**F8** moves the targets to the Trash after a confirmation listing them. **Shift+F8** deletes them for good after a confirmation that says it cannot be undone.

Some volumes have no Trash, as is usual for network shares. When an item cannot go to the Trash, Bifora asks first: **Delete** (this item for good), **Delete All**, **Skip** or **Cancel**. Nothing is deleted without that answer.

### Operations in the background

Copy, move, pack and unpack can run in the background, side by side, while the window stays usable.

- Start one in the background with **In Background** or **Option+Return** in its dialog.
- An operation already running shows a progress sheet; its **In Background** button sends it to the background and gives the window back.
- The **Operations in Progress** panel (Window menu, **Option+Cmd+O**) lists each one with its destination, a progress bar and a Stop button. It appears when one starts and closes after the last one ends.
- The Dock icon shows how many are running.
- When an operation goes to the background, the marks in its panel are cleared, so the panel is free for the next task.
- Quitting while operations run asks first: **Stop and Quit** stops them, and what they already did stays done.

### Synchronizing folders (Option+Cmd+S)

Tools → **Synchronize Folders…** opens a window that compares the folders of the left and right panel, subfolders included, and makes them alike. It is not modal: the panels stay usable while it is open.

![The Synchronize Folders window: files to copy to the left, files to move to the Trash struck through in red, equal files with an equals sign](images/en/sync-folders.png)

*Synchronize Folders: left to right, deleting from the right what the left lacks.*

The two folders are compared as soon as the window opens; **Compare** does it again, and so does any change of the options below. While they are compared, Compare becomes **Stop**, and Stop or Esc ends the comparison; with nothing running, Esc closes the window.

| Option | What it does |
| --- | --- |
| Left, Right | The two folders. The button beside them swaps them |
| Subfolders | Compare the whole trees; without it only the files of the two folders themselves |
| By content | Read files of the same size and compare them byte by byte. Slower, but exact: two files with the same content are equal whatever their dates |
| Ignore dates | Only size (and content) count |
| Ignore differences of exactly one hour | Equal dates one hour apart, as FAT disks show after a change of daylight saving time |
| Hidden files | Include hidden files and folders |
| Files | Compare only the files matching these patterns, as `*.jpg; *.png`. Folders are always compared |

Every row is a file or folder that is on one side only, or on both sides; folders on both sides have no row of their own, only what they hold does. The name is coloured by what was found: blue where the left one is alone or newer, green for the right one, red when the two differ with nothing to tell which is newer (same date, different size) or when a file faces a folder, grey when equal, orange for a folder that cannot be read on one side (its tooltip says so), which is left alone. The column in the middle shows what synchronizing will do:

| Mark | Action |
| --- | --- |
| → | Copy to the right, replacing what is there |
| ← | Copy to the left, replacing what is there |
| ✕ | Move to the Trash; the side that goes is struck through in red |
| = | Nothing: the files are equal |
| ≠ | Nothing, although the files differ |
| ! | Nothing: the folder cannot be read |

The **Direction** sets the action each row starts with:

- **Both ways**: what is on one side only, or newer, is copied to the other side. Files that differ with the same date are left alone.
- **Left to right** or **Right to left**: what is missing or older at the destination, or differs from the source with the same date, is copied there; what is newer at the destination, and what only the destination has, is left alone.
- With **Delete from the destination what the source lacks**, one way only, the destination becomes an exact copy of the source: extra files go to the Trash, and every file that differs is replaced, even a newer one.

**Show** hides or shows the rows on the left only, on the right only, different and equal (equal ones are hidden at first).

To change what happens to some rows, select them (Cmd-click and Shift-click select several) and:

| Key or action | Effect |
| --- | --- |
| → or > | Copy to the right |
| ← or < | Copy to the left |
| = | No action |
| Backspace | Move to the Trash, for files on one side only |
| Space | Back to the action the direction proposes |
| Click on the middle column | Next action: →, ←, none |
| Right-click | All of these, Delete on the Left and Delete on the Right included, then Proposed Action and Show in Panels |
| Double-click, Return | Show the file in both panels |

An action given to a folder also goes to all it holds. Changing the direction gives every row its proposed action again.

The status line counts the rows and sums up what will happen. **Synchronize…** (Cmd+Return) shows the same summary and asks before starting; when something is to be deleted the question says so. Then the files are copied, the folders that are partly copied are made, and the deletions go to the Trash (where there is none, as on network shares, Bifora asks before deleting for good). A progress bar and **Stop** (or Esc) follow the work, and the window cannot be closed meanwhile. At the end the folders are compared again and both panels are refreshed.

### Errors and full disks

If the destination fills up, or a network share goes away, the copy stops with an error instead of retrying for ever. Files already copied stay; the error says which file failed.

### Undo

File operations cannot be undone from the Edit menu. Use the Trash (F8) rather than permanent deletion when in doubt.

## 6. Archives

Archives open like folders: press Return on one to walk around inside it. Bifora reads them through the system `tar` (libarchive), so it needs nothing else installed.

| Format | Extensions | Open and extract | Create |
| --- | --- | --- | --- |
| Zip | `.zip`, `.jar` (open only) | Yes | `.zip` |
| Tar | `.tar` | Yes | Yes |
| Tar + gzip | `.tar.gz`, `.tgz` | Yes | Yes |
| Tar + bzip2 | `.tar.bz2`, `.tbz`, `.tbz2` | Yes | `.tar.bz2`, `.tbz` |
| Tar + xz | `.tar.xz`, `.txz` | Yes | Yes |
| Tar + zstd | `.tar.zst` | Yes | No |
| 7-Zip | `.7z` | Yes | Yes |
| RAR | `.rar` | Yes | No |
| cpio | `.cpio` | Yes | No |

### Browsing an archive

- **Return** on an archive enters it; `..` at its top level goes back to the folder that holds it.
- **Open as Archive** (**Shift+Cmd+Down**, or **Ctrl+Page Down** as in Total Commander) enters any file as an archive, whatever its name: a `.pak`, `.apk`, `.docx` or `.epub` that is a zip, say. File → Open as Archive shows this name when the cursor is on a file. If the file is not an archive Bifora can read, a message says so and the panel stays where it was. It works on servers and in containers too, through a copy.
- **F3** previews a file inside the archive from a copy taken out on the side.
- **Return** on a file inside an archive extracts it to a temporary place and opens it.
- An archive is read once and remembered until the file changes, so moving between its folders is fast.

![The left panel showing the Photos folder inside Photos.zip](images/en/archive.png)

*Inside an archive: the path runs through Photos.zip as if it were a folder.*

### Changing what an archive holds

In the archives of this Mac whose format Bifora can make (`.zip`, `.tar`, `.tar.gz`, `.tgz`, `.tar.bz2`, `.tbz`, `.tar.xz`, `.txz`, `.7z`) files can be added, removed and replaced:

- **F5** with an archive open in the other panel copies the files into it, into the folder of the archive shown; **F6** moves them there: once the archive has been written, the originals are deleted for good, not moved to the Trash. Cmd+V and dragging onto the archive's panel work too. When a file of the same name is already in the archive, Bifora asks before replacing it.
- **F8** (or Cmd+Backspace) inside an archive deletes the marked files. Archives have no Trash, so the deletion is for good, and the confirmation says so.
- **F6** inside an archive moves files out: they are extracted to the other panel, then taken out of the archive. Those skipped over a conflict stay in the archive.

Bifora unpacks the archive into a temporary folder next to it, makes the change and packs it again in the same format; the real archive is replaced only when the new one is complete, so a cancelled or failed operation leaves it as it was. A big archive takes the time of unpacking and packing it whole. A zip protected by a password stays protected, with the same password.

Renaming and creating folders inside an archive is not possible, nor changing an archive that can only be read: a `.rar`, `.cpio`, `.tar.zst`, `.jar` or `.tbz2`, an archive opened inside another archive, or the copy of an archive taken from a server, a container or a pod (section 10). Bifora says so with "This archive can only be read…". There, unpack, edit and pack again.

### Extracting

- Inside an archive, mark the files and press **F5** (or **Option+F9**). They are extracted to the other panel, keeping their folders.
- Outside, mark one or more archive files and press **Option+F9** (File → Archive → Unpack…). Confirm or edit the destination folder; the contents go straight into it.
- Several archives are unpacked one after the other, stopping at the first failure.

### Packing

1. Mark the files and folders to pack.
2. Press **Option+F5** (File → Archive → Pack…). The dialog proposes the other panel's folder and a name: the file's name without its extension for one file, the whole name for one folder (`Nuwa.Lindale.App` becomes `Nuwa.Lindale.App.zip`), the current folder's name for several, with `.zip`.
3. Change the extension to choose the format, for example `photos.tar.gz` or `photos.7z`. A destination ending in `/` keeps the proposed name.
4. Press **Return**, or **Option+Return** for the background.

If the archive exists, Bifora asks before replacing it. The archive is written under a temporary name and put in place only when complete, so a cancelled or failed pack leaves nothing half-written. Paths inside the archive are relative to the folder shown.

### Archives protected by a password

A zip protected by a password opens like any other: its names can be read without the password. The first time a file has to come out (F5, Option+F9, Return, F3), Bifora asks for the password in a field that hides it; a wrong one is asked again. The password is remembered for that archive until Bifora quits, and written nowhere. When the password is not given, nothing is extracted and nothing half-made is left behind.

File → Archive → **Pack with Password…** (also in the right-click menu) packs as Pack does, into a `.zip` whose files are encrypted with AES-256: the password is typed twice. Without it the files cannot be opened, and Bifora does not keep it. The names of the files stay readable, as in every zip. AES-256 zips open in Bifora, in 7-Zip, Keka and The Unarchiver; Finder's own Archive Utility does not open them.

Only zips can be protected: the 7z, rar and other formats that are encrypted cannot be opened or made by the system's archive tool that Bifora uses.

## 7. Viewing, editing and searching

F3 shows the file under the cursor, Shift+F3 compares two files, F4 opens it in your editor, and three searches find files by name, lines by their text, and any file of a project by a few letters.

### Viewing (F3)

**F3** opens the Quick Look preview of the file under the cursor; F3 again closes it. While the preview is open, Up, Down, Home, End, Page Up and Page Down keep moving through the list and the preview follows the cursor. Files inside an archive are previewed too.

With Settings → For Developers → Viewer → **F3 opens files in Bifora's viewer**, F3 opens text in Bifora's own viewer instead, while pictures, PDFs, audio and video stay in Quick Look. File → **View in Bifora** opens the viewer whatever that setting says.

![Bifora's viewer showing a Swift file with syntax colours and line numbers](images/en/viewer.png)

*The viewer on a Swift file: colours, line numbers, and at the bottom the lines, size, encoding, line endings and language.*

The viewer shows:

- **Text**, with syntax colours and line numbers for source code (Swift, C, C++, Objective-C, C#, Java, Kotlin, JavaScript, TypeScript, Go, Rust, Python, Ruby, PHP, shell scripts, SQL, JSON, YAML, TOML, XML, HTML, CSS, Markdown, Makefiles and Dockerfiles), and the encoding chosen by itself or from the menu.
- **Hex**, any file as bytes in hexadecimal and as text.
- **Formatted**, JSON and property lists (binary ones too) laid out with indentation, and Markdown shown as it reads: headings, bold and italic, lists, quotes, code, tables, pictures and links. Text shows the same Markdown as source, with its marks coloured. JSON over 16 MB is not laid out: Formatted stays dimmed.

A file that can be laid out opens in Formatted, with a margin around it that makes it easier to read; Text and Hex are one click or keystroke away. A binary file opens in Hex, anything else in Text.

In a Markdown document the pictures kept in files beside it are drawn in their place; those on the network are not fetched, and show their description as a link. A click on a link follows it: to a heading of the same document, to another file (in a viewer of its own, so that closing it brings you back), to a folder (in the active panel), or to the browser for a web address.

Texts up to 16 MB are read whole; larger ones, such as long logs, open at once and are shown a line at a time. **Follow** keeps showing what is added at the end of the file as it grows, as `tail -f` does, and reads the file again when a log is rotated. Follow is dimmed in Formatted, and choosing Formatted turns it off.

| Key | In the viewer |
| --- | --- |
| Cmd+1 / Cmd+2 / Cmd+3 | Text / Hex / Formatted |
| Cmd+F | Find; Cmd+G and Shift+Cmd+G find the next and previous |
| Cmd+L | Go to a line; in Hex, to an offset |
| Cmd+R | Read the file again |
| Cmd+= / Cmd+− / Cmd+0 | Larger / smaller text / the usual size |
| F4 | Open the file in your editor at the line you are reading |
| Cmd+W | Close |

In Hex, and in a large file shown a line at a time, **Cmd+F** asks for the text in a dialog and looks for it in the bytes of the file from the selected row on, ignoring capitals; **Cmd+G** finds the next one, while **Shift+Cmd+G** only beeps there. In Hex, **Cmd+L** asks for an offset in hexadecimal (with or without `0x`) and goes to its row.

**Colours**, **Line numbers** and **Wrap** are switches at the top of the window; their defaults are in Settings → For Developers → Viewer.

### Quick view beside the list (Ctrl+Q)

View → **Quick View in the Other Panel** (**Ctrl+Q**, also in the right-click menu of a file) turns the other panel into a preview of the file under the cursor, which follows the cursor as you move: text and source code, its first megabyte, with line numbers and with colours up to 512 KB; anything else (pictures, PDFs, documents, media, folders) through Quick Look. The other panel keeps its folder underneath: Ctrl+Q again, or Tab to it, brings it back.

JSON and property lists are laid out, Markdown reads as a document with its pictures and links, RTF texts and SVG pictures are drawn. **Text** and **Formatted**, at the top of the preview of such a file, choose between this and the file as it is written; the choice stays for the next files. A JSON, a property list or a Markdown file over 1 MB, and a JSON that is not valid, show as text.

### Comparing files (Shift+F3)

File → **Compare Files** (**Shift+F3**) shows two files side by side: the two marked ones, or the file under the cursor and the file with the same name (or under the cursor) in the other panel.

![Two versions of Forecast.swift side by side, with the changed lines in yellow and the removed ones in red](images/en/compare-files.png)

*Compare Files: changed lines in yellow with the changed words marked, lines only one side has in red or green facing a gap.*

Lines that only one file has face a gap in the other, so both sides scroll together. **Cmd+Down** and **Cmd+Up** go to the next and previous difference, and the title says which one you are at. **Ignore whitespace** leaves out changes of spaces only. **Reload** (**Cmd+R**) reads both files again. **F4** opens the side with the keyboard in your editor, at the line of the cursor. The right click on a side offers **Swap Sides**, which opens the comparison again with the left and right files exchanged.

The comparison shows the differences; it does not change the files. Files larger than 16 MB, and binary files, are compared byte by byte: the window says whether they are the same and where they first differ.

### Editing (F4)

**F4** opens the marked files, or the file under the cursor, in your editor. Choose it in Settings → For Developers → Editor and Agent, which lists the editors it knows that are installed: Visual Studio Code (and its Insiders edition), VSCodium, Cursor, Windsurf, Zed, Sublime Text, Xcode, TextMate, BBEdit, Nova, CotEditor, the JetBrains IDEs (IntelliJ IDEA, PyCharm, WebStorm, GoLand, CLion, Rider, RubyMine, PhpStorm) and Android Studio, then **Other Application…** for any other. Without a choice, F4 uses the app macOS uses for plain text, or TextEdit.

**Option+F4** (File → **Open Folder in Editor**) opens a folder as a project: the folder under the cursor, else the repository you are in, else the folder shown. From the viewer, from Compare Files and from Search in Files, F4 opens the file at the right line, in the editors that allow it: all those above but Nova and CotEditor.

F4 does nothing on folders, inside archives or in a history list. On an SFTP server it edits a copy and sends every save back (section 10).

### Finding files (Cmd+F or Option+F7)

The Find Files window searches the active panel's folder by default. It is not modal: the panels stay usable while it runs, and the results stay there to come back to.

![The Find Files window with four PDF files found](images/en/find-files.png)

*Find Files: searching for "pdf" in a folder and its subfolders.*

| Field | What it does |
| --- | --- |
| Find | Names or patterns separated by `;`. A word without `*` or `?` matches anywhere in the name: `rel` finds `report-final.txt`. Empty finds every file. |
| In | The folder to search from |
| Containing text | Optional text the file must contain. Files are read in pieces, as UTF-8 or UTF-16 |
| Size | Any size, At least or At most, in bytes, KB, MB or GB; 1 KB is 1,000 bytes, 1 MB a million |
| Modified | Any date, Today, Last 7 days, Last 30 days, Last year, or Between two dates |
| Subfolders | Search the whole tree, or only the folder itself |
| Hidden files | Include hidden files and folders |
| Inside packages | Look inside apps and other packages |
| Match case | Make the containing-text search case-sensitive |
| With | Bifora's own search in the folder, Spotlight in the folder, or Spotlight on the whole Mac |

**Spotlight** answers at once from the index macOS keeps, for names and for the text inside documents, but finds only what it has indexed: not hidden folders, not most build folders, not external disks left out of Spotlight. Tools → **Find with Spotlight** (**Option+Shift+Cmd+F**) opens the window set for the whole Mac.

Click **Start Search** to run it. The list shows each file's name, folder, size and date as they are found. **Esc** stops a running search, and closes the window when none runs. A search stops after 20,000 results; narrow it if you see that message.

With the results:

- **Go to File** opens the file's folder in the active panel with the cursor on it.
- **Show in Panel** turns every result into the list of the active panel. From there copy, move, pack or delete them together with the usual keys.

### Searching in files (Shift+Cmd+F)

Tools → **Search in Files…** looks for a text in the files of the active panel's folder, line by line, as `grep` does.

![Search in Files showing the lines with "temperature" in a project, grouped by file](images/en/search-in-files.png)

*Search in Files: "temperature" as a whole word, with one line of context around each match.*

- **Find** is the text; **Regular expression**, **Match case** and **Whole word** change how it is matched.
- **In files** limits the search to some names, for example `*.swift; *.ts`.
- **Lines around** shows that many lines before and after each match.
- **Skip the files git ignores** leaves out what `.gitignore` names; outside a repository, hidden files and the folders of dependencies and builds.

The results come grouped by file, with each match marked. **Return** (Open in Editor) opens the file in your editor at the line, **F3** shows it in the viewer at the line, and **Show in Panel** takes the active panel to the folder of the selected file, with the cursor on it.

### Go to File (Cmd+P)

Go → **Go to File…** finds any file of the repository the panel is in (of its folder, outside a repository) from a few letters of its name, as the quick open of an editor does. The letters need only appear in order: `fore` finds `Forecast.swift` and `ForecastTests.swift`.

![Go to File with "fore" typed and two files found](images/en/go-to-file.png)

*Go to File: the letters typed are marked in each name.*

**Return** takes the panel to the file, **Cmd+Return** opens it in your editor, **Option+Return** in the viewer, and **Esc** closes the box.

## 8. Git integration

The git features are off until you turn them on: tick Settings → For Developers → Git → **Turn on the git features**. Until then there is no Git menu, no Git button in the toolbar and no mark in the panels.

Inside a git repository the panels show the state of every file, and the **Git** menu stages, compares, commits and syncs. The commands apply to the repository of the active panel, and to its marked files or the file under the cursor. Outside a repository only Create Repository… and Clone Repository… are available. Git features need `git` installed (section 16).

A repository can carry settings that make git run commands, some of them even just to read its state. When Bifora finds any, in the repository or in its submodules, it lists them and asks before using git there. Choose **Trust and Use Git** only if you know where the repository comes from. Bifora remembers a yes until those settings change; after a no it does not use git in that repository, and asks again when you restart Bifora or the settings change.

### What the panels show

The panel header shows the branch next to the path, followed by:

- `↑n` – commits to push; `↓n` – commits to pull; `●n` – changed paths.
- A detached HEAD shows the short commit id in brackets instead of a branch.
- Hover over it for the repository path, the remote branch it tracks and the counts in words.

The **Git** column marks each file with the letters of `git status`:

| Mark | Meaning |
| --- | --- |
| Green letter | Change staged: M modified, A added, D deleted, R renamed, C copied, T type changed |
| Orange letter | The same, not staged. A file can carry both, for example green M and orange M |
| Orange `?` | Untracked |
| Red `U` | In conflict |
| `●` on a folder | Changes inside: red with conflicts, orange with unstaged changes, green with staged ones only |
| Dimmed name | Ignored by git |

Hover over a mark for its meaning in words. The marks follow the repository as it changes, including changes made outside Bifora.

![A repository in the left panel with the Git column, and the history of style.css in the right panel](images/en/git-panel.png)

*Left: the Git column and the branch in the header (main, 4 changed paths). Right: the history of style.css, opened with Ctrl+L.*

### Staging and committing

| Command | Key | What it does |
| --- | --- | --- |
| Stage | Ctrl+S | Adds the changes of the chosen files. A folder stands for everything inside it, deleted files included |
| Unstage | Ctrl+U | Takes the chosen files back out of the index; the files themselves are not touched |
| Stage All | – | Stages every change of the repository |
| Discard Changes… | – | Takes the chosen files back to the last commit |
| Commit… | Shift+Cmd+K | Commits what is staged |

The Commit dialog names the branch, counts the staged files and those with unstaged changes, and asks for the message. Tick **Include every change, new files too** to stage everything first.

![The Commit dialog with a message field and the Include every change checkbox](images/en/git-commit.png)

*The Commit dialog.*

Tick **Amend the last commit instead of making a new one** to correct the last commit: its message is there to change, and what is staged, if anything, is added to it. With nothing to commit, Commit… opens ready to amend. If the last commit was already pushed the dialog warns you: git refuses the next push, which has to be forced on the command line (`git push --force-with-lease`).

### Discarding changes

Git → **Discard Changes…** (also in the Git submenu of the right-click menu and in the Status window) takes the marked files, or the one under the cursor, back to the last commit, staged changes included. Deleted files come back, renamed ones return to their old name, and new files leave the folder; on a folder it applies to everything inside.

Bifora asks first, and puts the files as they are in the **Trash**: if you change your mind, take them back from there. Files in conflict are left alone.

### Seeing what changed

- **Status** (**Ctrl+T**) opens a window with what `git status` says: the branch, how it stands with its remote, and every changed file. Conflicts come first, then staged, unstaged and untracked files; deleted and renamed files are listed too. The window follows the repository while open. **Return** on a file goes to it in a panel; **Show in the Other Panel** hands the whole list to the panel beside the active one.
- **Show Changed Files** (**Ctrl+G**) makes every changed file of the repository the list of the active panel, to mark, stage and compare them there.
- **Show Diff** (**Option+F3**) opens a window with the changes since the last commit, coloured as a patch: added lines green, removed lines red, staged and unstaged parts apart. On `..` it covers the whole folder shown. Very long patches are cut; use `git diff` on the command line for the rest.
- **Show Authors of the Lines (Blame)** opens a window with the lines of a file, each with the commit that last changed it, its date and its author. Rest the pointer on a commit to read its message; click it to see everything it changed, in the Diff window. Lines you have changed since the last commit say "not committed".

![The Status window listing four changed files](images/en/git-status.png)

*The Status window (Ctrl+T).*

![The Diff window showing staged, not staged and untracked changes in colour](images/en/git-diff.png)

*The Diff window (Option+F3) on the whole repository.*

### History

**Show History** (**Ctrl+L**) lists commits in the panel beside the active one, one row per commit, up to the 2,000 most recent.

- With files marked, or the cursor on a file, it is their history; a single file is followed through renames.
- On `..`, it is the history of the folder shown.
- **Return** on a commit opens its files as they were, like a folder. **F5** copies an old version back out; **Option+F3** shows what that commit changed.

With the cursor on a commit, the right click and Git → **Commit under the Cursor** offer:

- **New Branch from Here…** makes a branch from that commit and switches to it; **New Tag Here…** gives the commit a name.
- **Apply to the Current Branch (Cherry-Pick)…** adds to the branch you are on a new commit with the same changes: with the history of another branch open, it is how you take just one commit from it.
- **Undo with a New Commit (Revert)…** adds a commit that takes those changes out; the original stays in the history.

To see the history of another branch without switching to it, choose Git → Branch → **Show History of**.

Old commits are kept as cached archives, so a tab left inside a commit reopens at the next launch. The cache is cleared after a week of disuse.

### Comparing with a branch, tag or commit

Git → **Compare with Branch or Commit…** asks for a name (`main`, `v1.0`, `HEAD~3`, a commit hash; the last one used is proposed) and turns the active panel into the list of the files of its folder that differ from it: changed, new (untracked ones included) and removed, with the counts in the status line. The other panel opens the same folder as it was there, so that **F3** and **Compare Folders** work across. **Shift+F3** on a file compares it with its version there; **F5** from the other panel copies an old version back.

### Resolving merge conflicts

After a merge, pull or stash that stops in conflict, the files concerned are marked in the Git column. Git → **Resolve Conflict…** (also in the Git submenu of the right-click menu) opens such a file in a window of its own:

- one conflict at a time, **ours** (the branch checked out) on the left and **theirs** on the right, each named as git names it; **Cmd+Up** and **Cmd+Down** move between conflicts;
- **Use Ours**, **Use Theirs**, **Both, Ours First** and **Both, Theirs First** (**Cmd+1** to **Cmd+4**) decide the one shown and move to the next still open;
- below, the resulting file as it stands, with the conflict shown marked and in view;
- **Save and Mark Resolved** (**Cmd+S**), enabled once every conflict is decided, writes the file and stages it, which is how git learns that it is resolved; **Open in Editor** is there to finish by hand instead.

![The Resolve Conflict window: ours and theirs side by side, the four choices, and the resulting file with the second conflict highlighted](images/en/merge-conflict.png)

*Resolve Conflict: the first conflict taken from "rounding", the second still to decide.*

Then commit as usual to complete the merge, also when the result is the same as your last commit: the Commit dialog says that it completes the merge.

A file that still holds conflict markers cannot be staged, since for git that would mean it is resolved: Stage, Stage All and Commit… say which files they are and leave everything as it was.

A **rebase** stops on conflicts too, for instance in a pull when git is set to rebase. While something is stopped halfway, two items of the Git menu name it:

- **Continue the Rebase** goes on once the conflicts are resolved and staged; it may stop again at the next commit. For a merge, **Continue the Merge…** opens the Commit dialog.
- **Abort the Rebase…** (or **Merge…**) takes everything back to before it began, after a question: the conflicts resolved so far are lost.

### Fetch, pull and push

| Command | What it does |
| --- | --- |
| Fetch | Downloads what is new on the remotes without touching your files |
| Pull | Downloads what is new and updates the branch |
| Push | Sends the branch's commits to the remote |

Each shows a sheet with a Stop button while it runs; git's messages go to the output pane. A branch that tracks no remote branch is pushed to `origin`, or to the only remote there is, and tracks it from then on. Only when there are several remotes and none is called `origin` does Push refuse: push the branch the first time from the command line.

**Open on the Remote's Website** opens in your browser the page of the file or folder under the cursor, on GitHub, GitLab, Bitbucket, or Gitea, Forgejo and Codeberg; on `..` that of the folder shown, and on a commit of a history that of the commit. Only what is already on the remote can be opened: push first. If it is missing there though you pushed it from elsewhere, choose Fetch.

### Branches, stash and remotes

The **Branch** submenu, also opened by clicking the branch in a panel header, lists local and remote branches to switch to, plus **New Branch…** and **Delete Branch**. Deleting a branch with commits that are in no other branch asks again, with **Delete Anyway**. Deletion is local only.

**Merge into “main”** (the name is that of the branch you are on) lists the other branches: choose one to bring its commits into yours. Bifora asks first; if the merge stops on conflicts, resolve them as described above, or abort it. **Show History of** opens the history of another branch in the other panel.

The **Stash** submenu puts changes aside and takes them back:

- **Stash Changes…** takes every change, new files too, out of the folder and keeps it, with an optional description.
- **Stash Chosen Files…**, also in the right-click menu, does the same with the marked files only, or the one under the cursor. The other changes stay where they are, staged ones too.
- **Pop the Latest Stash** brings back the most recent one.
- Each stash has **Apply and Keep**, **Pop**, **Show Diff** and **Delete…**. A deleted stash is lost.

The **Tags** submenu gives names to commits, usually versions:

- **New Tag…** names the commit you are on; with a message, the tag also keeps who made it and when.
- Each tag has **Show History**, **Push to the Remote** and **Delete…**. Push alone does not send the tags; a tag is deleted only here, not on the remote.

The **Remotes** submenu adds a remote, changes its address, or removes it. Removing a remote only makes the repository forget it.

### Worktrees

A worktree is another folder of the same repository, checked out on another branch, so that two branches can be open at once. The **Worktree** submenu lists them, with a tick on the one you are in; choosing one opens it in a new tab.

- **New Worktree…** asks for a branch (a name that does not exist yet makes a new branch from the current one) and for the folder, which must not exist; Bifora proposes one next to the repository.
- **Remove Worktree** removes one of the others, its folder included, after a question. Changes not committed in it are lost, and git refuses when there are some unless you confirm again.
- **Forget Worktrees That Are Gone** appears when the folder of a worktree was deleted by hand.

### Creating and cloning repositories

- **Create Repository…** makes the folder shown a repository. The files stay as they are: Bifora adds the hidden `.git` folder and, if there is none, a `.gitignore` that leaves out Finder's `.DS_Store` files.
- **Clone Repository…** asks for an address, such as `git@github.com:name/project.git`, and clones it into a new folder inside the one shown.
- **Add to .gitignore** writes the chosen files and folders into the repository's `.gitignore` as exact names. When some are already tracked, git goes on tracking them, and Bifora offers to stop.
- **Stop Tracking…** takes the chosen files out of the repository and leaves them on your disk. The next commit removes them for everyone: whoever pulls it has them deleted.

## 9. Command line and terminal

The line under the panels runs commands in a real `zsh`, in the folder of the active panel. Return runs a command inside Bifora; Shift+Return runs it in a terminal window.

### Typing a command

You do not need to click the command line. With **Type into the Command Line from the Panels** on (Commands menu, on by default), any printable key typed in a file list goes to the command line while the list keeps the focus. Space still marks files while the line is empty, and the keypad marking keys (+, − and \*) always go to the list, also with text on the line.

| Key | In the file list, with text on the line |
| --- | --- |
| Return | Run the command in the terminal under the panels |
| Shift+Return | Run the command in the terminal chosen in Settings |
| Backspace | Delete the last character |
| Left / Right | Move into the line to edit it |
| Esc | Clear the line; on an empty line, hide the terminal or the output |

**Cmd+L** puts the keyboard focus in the line. There, Up and Down walk through earlier commands, and Tab, or Esc on an empty line, goes back to the file list.

### Inserting names and paths

| Command | Key |
| --- | --- |
| Insert File Name (of the file under the cursor) | Ctrl+Return |
| Insert File Path (full path) | Ctrl+Shift+Return |
| Insert Current Folder | Ctrl+P |

Names with spaces or characters the shell would interpret are wrapped in single quotes.

### Terminal or command output

The command line works in one of two ways, chosen in Settings → Terminal → **Command line**:

- **In the built-in terminal** (the default): the line is typed into a real shell under the panels, kept open, where interactive programs work. See *The terminal* below.
- **In the command output**: each line runs on its own, as a separate `zsh`, and its output goes to the output pane with its exit code. See *The command output* below.

Both panes are always there: **Ctrl+O** shows or hides the one the command line writes into, **Ctrl+Shift+O** the other one (the menu items move their keys when the choice changes). The project commands and your own commands always use the output pane.

### The terminal

With the built-in terminal chosen, the command line types into a real terminal under the panels: your `zsh`, started once and kept open, with your `.zprofile` and `.zshrc`, your prompt, aliases, history and colours. Programs that take the whole screen or ask questions work in it: `vi`, `top`, `less`, `htop`, `git commit` opening your editor, `sudo` asking for your password.

- **Return** on the command line types the line into the terminal, which opens under the panels. A command that ends at once leaves the keyboard in the panels; one still running after half a second (`vi`, `top`, a question) gets the keyboard, and gives it back to the panels when it ends. The panels are read again when the shell is back at its prompt.
- If a program is still running in the terminal, Return beeps, keeps the line and gives the keyboard to the terminal.
- The panel and the shell follow each other: a `cd` in the shell (or `pushd`, a `zoxide` jump) moves the active panel, and moving the panel takes the shell to the same folder, as long as the shell waits at its prompt (Bifora types the `cd` for you, with a space in front, so that it stays out of the history where zsh is told to).
- Inside an archive the shell is in the folder that holds the archive.
- With the keyboard, the terminal gets every key without Command, those of the menus too (F-keys, Ctrl+C, Esc, Tab); Command keys still go to the menus.
- The shell knows it runs in Bifora: `TERM_PROGRAM` is `Bifora`. Bifora starts it with `ZDOTDIR` pointing to a folder of its own (in Application Support), whose files read yours from where you keep them and add one hook that reports the folder at each prompt; `ZDOTDIR` is yours again once the shell has started.
- If the shell ends (`exit`), the next line opens a new one.

| Command | Key |
| --- | --- |
| Show or hide the terminal, with the keyboard | Ctrl+O (Ctrl+Shift+O with the command output chosen) |
| Back to the panels, from the prompt | Ctrl+O |
| Keyboard to the terminal, or back to the panels, whatever runs | Ctrl+Cmd+O |
| Terminal in the whole window (panels hidden), and back | Ctrl+Option+O, or the zoom button of its bar |
| Detach Terminal into a Window | Ctrl+Option+Cmd+O, or the arrow button of its bar |
| Hide the terminal | Esc in the file list, or its close button |

**Detach** moves the shell shown, with what runs in it, to a window of its own, and starts another one under the panels. The detached shell no longer follows the panels (its window is titled with its folder); it goes on until it ends, and closing its window ends it. Several can be detached.

The font is the one of the command line, and the colours are those of the theme, the same as the command output: in Settings → Appearance → Colours, **Terminal and output background**, **Terminal and output text** and **Terminal cursor and commands**. A prompt that uses the symbols of a Nerd Font needs that font chosen there.

### On a server or in a container

When the active panel is on an SFTP server, in a container or in a Kubernetes pod, the terminal shows a shell there instead: `ssh` with a terminal over the connection the panel already has, started in the panel's folder (for a container, `docker exec -it`; for a pod, `kubectl exec -it` with the context, namespace and container of the panel; in both, with bash when there is one). Each place keeps its own shell while it runs, and the terminal shows the one of the active panel. Bifora cannot tell when a shell on a server, in a container or in a pod waits at its prompt, so a line sent there gives the keyboard to the terminal at once, and the panel does not follow a `cd` made there.

A server that offers only SFTP, with no shell, takes no commands, in either way, and neither do the ConfigMaps and Secrets of a namespace (section 10): the command line is dimmed and says why ("This server offers only SFTP: no commands", "No commands run here"), Open Terminal Here is dimmed, and the terminal shows the shell of this Mac. They come back as soon as the active panel is somewhere else.

### The command output

With the command output chosen, each line of the command line runs on its own:

- zsh starts as a login, interactive shell, so `.zprofile` and `.zshrc` apply: your PATH, aliases and functions work as in Terminal.
- Pipes, globbing and variables all work. There is no terminal behind the command: standard input is empty, and output and errors arrive together. Use Shift+Return, or switch to the built-in terminal, for interactive programs such as `vim`, `top` or `ssh`.
- When the command ends, the panel follows the shell to the folder it ended in, so `cd`, `cd .. && make`, `pushd` or a `zoxide` jump move the panel.
- Inside an archive, commands run in the folder that holds the archive.
- One command runs at a time; **Ctrl+C** (Commands → Stop Command) interrupts it.
- On an SFTP server, in a container or in a pod the command runs there, with `sh` in the panel's folder, over the connection the panel already has (for a container, with `docker exec`; for a pod, with `kubectl exec`); a `cd` moves the panel on the server. Your login shell's aliases do not apply there, since the command is run by `sh`. Stop closes the connection of the command; a program on the server that writes nothing may go on until it ends.

The output pane, where also the project commands and your own commands write, keeps the output of earlier commands, with the exit code of each and a button to stop the running one. Colours and escape sequences are stripped. It shows the last lines as they come, also after it opens or grows; scrolling back to read stops that, and scrolling to the end starts it again.

![The output pane under the panels showing the result of du -sh](images/en/command-output.png)

*The output pane after running `du -sh *` from the command line.*

| Command | Key |
| --- | --- |
| Show or hide the output | Ctrl+O with the command output chosen, else Ctrl+Shift+O |
| Hide the output | Esc |
| Clear Output | Cmd+K |
| Stop the command | Ctrl+C |

### Terminal windows

- **Shift+Return** runs the command line in a new terminal window, in the active panel's folder.
- **Open Terminal Here** (**Option+Cmd+T**) opens a terminal in that folder.
- On a server, in a container or in a pod, both open `ssh` (or `docker exec -it`, or `kubectl exec -it`) in the panel's folder.

Both use the terminal chosen in Settings → Terminal → **External terminal**: Terminal, iTerm2, Ghostty, kitty, WezTerm or Alacritty when installed, or any other app picked with **Other Application…**. An app Bifora does not know is given a script to open, as when you open one from Finder. If the chosen terminal is uninstalled, Terminal is used and Settings says so.

### Opening Bifora from a terminal

Settings → Terminal → **Install the bifora Command…** puts a link called `bifora` to the app in a folder of your PATH: it proposes those you can write to, `~/.local/bin` first, then `~/bin`, Homebrew's folder and `/usr/local/bin`. When none can be written to, it gives the `sudo ln -sf …` command to copy into a terminal. Then:

| Command | What it does |
| --- | --- |
| `bifora -l` | The current folder of the terminal in a new tab on the left |
| `bifora -r ~/projects` | A folder in a new tab on the right |
| `bifora notes.txt` | Its folder in a new tab of the active panel, the cursor on the file |
| `bifora -s -l ..` | The tab shown on the left moves there, instead of a new tab |
| `bifora --view main.swift:42` | The viewer, at line 42 |
| `bifora --compare old.txt new.txt` | Compare Files on the two |
| `bifora --left=~/a --right=~/b` | A folder on each side, in new tabs |
| `bifora -- -draft.txt` | After `--` every argument is a path, even one starting with `-` |
| `bifora -h` or `--help`, `bifora -v` or `--version` | The options; the version |

Paths are taken from the folder of the terminal; `sftp://`, `docker://` and `k8s://` addresses work too. The request goes to the Bifora in front; if none is, to the one used last; if none is running, Bifora opens with it, not tied to the terminal. The command passes the request and ends at once: no other process stays running. A path that does not exist gives an error and exit code 1.

Folders dropped on the icon of Bifora in the Dock, or given to `open -a Bifora`, open in new tabs of the active panel too.

## 10. SFTP servers and containers

A panel can show a folder of a server reached with SSH, or the files of a running container, and most commands work there as on this Mac.

### Connecting

Go → **Connect to SFTP Server…** (**Ctrl+Cmd+K**) opens the **SFTP Servers** window. It lists the servers you saved, by group, then those used lately and the hosts of `~/.ssh/config`. Choose one and press **Connect** (or Return, or double-click it) to open it in the active panel, or **In the Other Panel**. To go somewhere not in the list, type its address in **Address**, in any of these forms:

- `user@server`, which opens your home folder there;
- `user@server:/var/www`, or `server:folder` for a folder under the home folder;
- `sftp://user@server:2222/var/www`, with a port;
- a host of `~/.ssh/config`, by its name.

**New…** saves a server under a name (what is typed in Address fills it in), and **Edit…** changes the one chosen; on a server used lately or a host of `~/.ssh/config` the button is **Save…** and keeps it. **Delete** (or Backspace, with the list selected) takes the chosen row off the list: a saved server after a confirmation, one used lately or a host of `~/.ssh/config` at once. The file `~/.ssh/config` is not touched, and the host still opens when you type its name in Address. For each server:

- **Name** and **Group**: the group (Work, Home, Clients…) gathers servers in the list; leave it empty for none;
- **Server**, **User**, **Port** and **Start folder**: an empty user is the one of this Mac, or the one `~/.ssh/config` gives; an empty folder is the home folder;
- **SSH key**: a private key for this server only (**Choose…** opens `~/.ssh`); empty, ssh uses the keys it finds by itself, `ssh-agent` and `~/.ssh/config`;
- **Password**: says whether one is saved in the Keychain; **Forget** removes it, and a new one typed below is saved there;
- **Notes**: anything worth remembering, shown in the list and as the tip in the menus.

**Duplicate** copies a server, to make one like it; **Delete** removes a saved server (the server can still be reached by its address, and a password in the Keychain stays until Forget) or takes one off the servers used lately.

The Locations dropdown of each panel lists, under SFTP, the saved servers by name, with their group, then those used lately and the hosts of `~/.ssh/config`; the Dock menu has them under Go To → Places. A tab left on a server connects again at the next launch.

Bifora uses the `ssh` and `sftp` of macOS, so your keys, `ssh-agent` and `~/.ssh/config` work as in Terminal, and one connection is shared by everything done on the same server. The first time it meets a server, Bifora shows its key and asks whether to trust it. A passphrase or a password is asked in Bifora's own dialog; **Remember in the Keychain** keeps the password for the next time.

### Working on the server

| Key | On a server |
| --- | --- |
| F3, Return | Copy the file to this Mac and show it in the viewer, or open it in its application |
| Return on an archive | Copy the archive to this Mac and enter it like a folder; `..` at its top goes back to the server's folder, and the copy is deleted. The copy can only be read: extracting works, changing it does not, since that would not change the archive on the server |
| F4 | Edit it: see below |
| F5 / F6 | Copy / move between the server and this Mac, or between two servers |
| Shift+F6 | Rename |
| F7 | New folder |
| F8 | Delete, after a question: a server has no Trash |

Copies and moves go file by file: the progress names each file, and before anything is copied Bifora asks about each file that is already there (Overwrite, Overwrite All, Skip, Skip All, Cancel), with the size and date of both. A file cannot replace a folder nor a folder a file: those are left out and named at the end. A move removes from the source only what was copied. Between two folders of the same server a move is a rename; between two servers the files pass through this Mac.

**F4** copies the file to a temporary folder and opens it in your editor. Each time you save it, about a second later, the file goes back to the server, and the status line of the panel says so. This works while Bifora is open, and replaces the file on the server without checking whether someone else changed it meanwhile.

Commands that need files on this Mac, such as packing, checksums, git or Search in Files, are dimmed while the active panel is on a server. The command line runs on the server instead (section 9).

### Servers with no SFTP

Some servers let you in with `ssh` but offer no SFTP: routers, NAS boxes and small devices with Dropbear or BusyBox, or servers where it has been turned off. Bifora notices it on connecting and works on them through their shell instead, with the same address, the same keys and nothing to install. The status line of the panel then says **No SFTP, through the shell**.

Everything above works the same way: the panel is listed with `ls`, files travel through `cat` over the ssh connection, with their permissions and date, and new folders, renames and deletions use `mkdir`, `mv` and `rm`. The server needs a POSIX `sh` (whatever the login shell of the user is) and those commands, which even BusyBox has. Dates are exact to the minute for recent files and to the day for older ones, as `ls` writes them, and a name with a line break in it cannot be copied.

### Docker and Podman containers

Go → **Open Docker Container…** lists the containers running and asks for a folder (empty: the working folder of the container); the **Containers** section of the Locations dropdown lists them too, with their image. The panel then shows `docker://container/folder`, and works as on an SFTP server: the same keys, copies and moves file by file in both directions with the same questions, F4 with each save sent back into the container, F8 after a question (a container has no Trash).

Bifora uses the `docker` command (from Docker Desktop, OrbStack, Rancher Desktop or Homebrew) or, when there is none, `podman`. Inside the container it runs `ls`, `mkdir`, `mv` and `rm`: images that have no shell tools at all cannot be browsed. A stopped container is not started: Bifora says it is not running.

They are shown when **Docker and Podman containers** is on in Settings → **Containers**, as it is unless turned off.

### Kubernetes pods

With **Kubernetes pods** on in Settings → **Containers** (it is off unless turned on), the files of a container of a running pod open in a panel like those of a server:

- The **Kubernetes** section of the Locations dropdown, headed by the current context of kubectl, lists the running pods of every namespace, `namespace/pod`, one item for each container of a pod with more than one. Go → **Open a Kubernetes Pod…** asks for a context (any of `~/.kube/config`), a running pod, a container and, if you like, a folder.
- The panel shows `k8s://context/namespace/pod/container:folder`, starting in the working folder of the container. The keys, copies and moves both ways, F3, F4 with each save sent back, F7, Shift+F6 and F8 work as on a server or a Docker container. Files travel with `cat` through `kubectl exec`, with their date and permissions, so the container needs no `tar`; it needs `sh`, `ls`, `cat`, `mkdir`, `mv` and `rm`, and images with no shell tools (distroless) cannot be browsed.
- The terminal under the panels, the command line and Open Terminal Here run `kubectl exec -it` in the container, in the panel's folder, with bash when there is one.
- Bifora uses the `kubectl` of this Mac, found in the PATH of your login shell or where Homebrew, Docker Desktop, Rancher Desktop and OrbStack put it, and your `~/.kube/config` (or `KUBECONFIG`), so contexts, credentials and the plugins of EKS, GKE and AKS work as in Terminal.

**Production contexts.** In Settings → Containers, **Production contexts** lists names of contexts with `*` and `?`, separated by semicolons (`*prod*` unless changed). On a pod of one of them the bar of the panel is red, and every write asks first, naming the context: copying or moving into the pod, moving out of it, New Folder, Rename, Delete, and F4 before the file opens in the editor.

### Kubernetes: logs, configuration, manifests, port-forwards

Commands → **Kubernetes**, there when Kubernetes pods are on in Settings → Containers, has the rest:

- **Container Log** opens the log of the container of the active panel in the viewer, the last 5,000 lines and then each new one as it comes (Follow is on); closing the viewer, or quitting Bifora, stops it. **Previous Container Log** shows the log of the container before its last restart, the one that crashed. With the panel elsewhere, both ask for a container of any pod of the current context, running or not.
- **ConfigMaps and Secrets…** opens, in the active panel, the namespace of its pod (or one chosen) as two folders, `configmaps` and `secrets`, with a folder for each object and a file for each key, holding its value; a Secret's is decoded. They can be viewed and copied, not changed: the status line says Read only, and the command line is dimmed. The folder at the top is read again each time it is shown.
- **Render with Kustomize** shows in the viewer the manifests a kustomization builds (`kubectl kustomize`), for the folder under the cursor, or the folder shown when the cursor is on `..`. **Render with Helm** does the same for a chart with `helm template`, when helm is installed.
- **Compare with the Cluster** shows in the viewer what `kubectl diff` finds between the marked manifests (or a kustomization) and the current context, or says there are no differences.
- **Apply to the Cluster…** asks first, naming the context (and once more on a production context), then runs `kubectl apply` in the output pane, with its exit code.
- **Port-forward…**, on a pod, asks for a port of this Mac and one of the pod (`8080:80`) and runs `kubectl port-forward` until stopped: **Running Port-forwards** in the same menu, and What Is Going On in the Dock menu, list them, each with an item that stops it. Quitting Bifora stops them all.

## 11. Disk space

Three commands show where the space goes and give back what build tools can make again.

### Folder sizes

**View → Calculate Folder Sizes** (**Option+Cmd+Return**) measures every folder of the panel (section 3).

### What Takes Space

Tools → **What Takes Space…** reads the folder of the active panel once, all the way down, and shows what it holds, largest first, with the share of each item as a bar.

![What Takes Space inside a project, with web and .build the largest folders](images/en/what-takes-space.png)

*What Takes Space: the folders and files of a project, largest first.*

**Return** or a double-click goes into a folder, and **Backspace** or the arrow at the top comes back up. **Show in Panel** takes the active panel to the item; **Move to Trash** moves it to the Trash after a question, and the sizes above it shrink. Sizes are what the files take on disk.

### Cleaning up build folders

Tools → **Clean Up Build Folders…** looks, under the folder of the active panel, for the folders that build tools and package managers make again by themselves. Each counts only next to the file of its project, so a folder that happens to have the same name is left alone:

| Folder | Next to | Tool |
| --- | --- | --- |
| `node_modules`, `.next`, `.nuxt`, `.turbo`, `.parcel-cache` | `package.json` | Node.js |
| `.build` | `Package.swift` | Swift Package Manager |
| `target` | `Cargo.toml` or `pom.xml` | Cargo, Maven |
| `bin`, `obj` | a `.csproj`, `.fsproj` or `.vbproj` | .NET |
| `build`, `.gradle` | `build.gradle` or `settings.gradle` | Gradle |
| `build`, `.dart_tool` | `pubspec.yaml` | Flutter, Dart |
| `__pycache__` | `.py` files | Python |
| `.venv`, `venv` | `pyvenv.cfg` inside it | Python |
| `Pods` | `Podfile` | CocoaPods |
| `DerivedData` | an `.xcodeproj` or `.xcworkspace` | Xcode |

![Clean Up Build Folders listing node_modules and .build of a project, both ticked](images/en/build-folders.png)

*Clean Up Build Folders: what can go, with its size and the date it was last changed.*

**Xcode's DerivedData too** adds the folders of `~/Library/Developer/Xcode/DerivedData`, one for each project. A folder where git keeps files is shown dimmed and cannot be ticked. **Move to Trash** moves the ticked folders to the Trash; the next install or build makes them again.

## 12. Working with agents and language models

Bifora helps both ways: it hands files to a chat or an agent, and it lets an agent see and show what you are working on.

![Panels inside a repository: three files changed lately with a yellow background, the git states, and .env in purple](images/en/developer-panels.png)

*A project in both panels: the files changed lately have a yellow background, `.env` has its name in purple because it holds secrets.*

### Copy as Context (Option+Shift+Cmd+C)

File → Copy to Clipboard → **Copy as Context** puts the marked files on the clipboard, each with its path and its content, ready to paste into a chat with a language model. A folder brings the files it holds: in a repository those git does not ignore, elsewhere all but hidden files and the folders of dependencies and builds. Binary files and files over 256 KB stay out, and the text stops at 1 MB. The status line says how many files were copied and about how many tokens they make.

The format is Markdown, with each file in a fenced block, or XML with `<document>` tags, as chosen in Settings → For Developers → File.

### Files changed lately

With Settings → For Developers → File → **Highlight files changed lately**, the rows of the files changed in the chosen period (the last minutes, hours or day), and of the folders that hold such files, get a yellow background, and the status line counts them. View → **Highlight Changes from Now** counts only what changes from that moment: useful before letting an agent work or starting a build, to see at a glance what it touched.

### Secrets

Files that usually hold secrets have their name in purple: `.env` and its variants (not `.env.example`), private SSH keys, certificates and keys (`.pem`, `.p12`…), password databases, and credentials such as `.npmrc`, `.netrc` or `credentials.json`. Before such files are copied as context, sent to an SFTP server, packed into an archive or staged in git, Bifora names them and asks; in small files it also recognises keys and tokens of AWS, GitHub, OpenAI, Anthropic, Slack, Google and Stripe. Copy as Context offers **Leave Them Out** (the other files are copied), **Include Them Anyway** or Cancel; the other commands **Go On Anyway** or Cancel. Settings → For Developers → File turns this off.

### Launch Agent Here (Ctrl+Cmd+A)

Commands → **Launch Agent Here** starts a coding agent in the terminal chosen in Settings → Terminal, with your shell configuration, as if you typed it. Settings → For Developers → Editor and Agent chooses Claude Code, Codex, Gemini CLI, Aider, OpenCode or any other command (options included, such as `claude --continue`), and whether it starts in the folder of the panel or at the top of its repository. The agent must be installed.

### Bifora for agents (MCP)

Bifora can act as an MCP server, so that an agent such as Claude Code can ask which files you have selected and which folders you are looking at, and show you things in Bifora. It cannot change, move or delete files.

1. Tick Settings → For Developers → Editor and Agent → **Agents can read the panels and show you files (MCP)**.
2. Click **Copy the Command for Claude Code** and run it in a terminal; it adds Bifora to Claude Code for every project. For other agents (Claude Desktop, Cursor, Codex…), click **Copy the JSON Entry** and paste it into the `mcpServers` section of their configuration.
3. Ask the agent, for example, "which files have I selected in Bifora?".

![The Editor and Agent page of the For Developers settings, with the Agents option ticked](images/en/settings-developers.png)

*Settings → For Developers → Editor and Agent: the editor of F4, the agent of Ctrl+Cmd+A, and the MCP server.*

The agent starts Bifora's own program with `--mcp`, which passes each request to the Bifora you see through a connection only your user of the Mac can open; when Bifora is not running it is opened. The tools it offers:

| Tool | What it does |
| --- | --- |
| `get_selection` | The marked files of a panel, or the file under the cursor |
| `get_state` | Both panels: location, kind (`folder`, `archive`, `list of files`, `git history`, or the scheme of a remote place: `sftp`, `docker`, `k8s`, or `k8scfg` for ConfigMaps and Secrets), active side, cursor and marked files |
| `show_path` | Shows a folder, or a file with the cursor on it, in a panel, showing hidden files when the item is hidden; the address of a server, container or pod (`sftp://`, `docker://`, `k8s://`) opens it |
| `mark_files` | Marks files of one folder in a panel, showing hidden files when one of them is hidden |
| `show_files` | Lists files from any folders in the active panel, for example those the agent changed |
| `view_file` | Opens a file in the viewer, at a line |
| `compare_files` | Opens the comparison of two files |

With the option off, the agent is told where to turn it on, and Bifora is not opened.

## 13. Project commands and your own commands

### Project commands

Commands → **Project Commands** lists, each time it opens, the commands of the project files in the folder of the active panel and in the folders above it, up to the top of the repository (outside a repository, of the folder only):

| Project file | Commands |
| --- | --- |
| `package.json` | Its scripts, run with npm, pnpm, yarn or bun as the project uses (its `packageManager`, or its lock file) |
| `deno.json`, `deno.jsonc` | Its tasks |
| `GNUmakefile`, `makefile` or `Makefile` (the first one found, as make does) | Its targets; a `## comment` on the line becomes the tooltip |
| `justfile`, `Justfile` or `.justfile` | Its recipes that need no arguments, private ones left out; the comment above a recipe becomes the tooltip |
| `Package.swift` | build, test, build (release), and run for an executable: with several executables, one run for each, named after it |
| `Cargo.toml` | build, check, test, run |
| `go.mod` | build, test, vet, and run with a `main.go` |
| `.csproj`, `.fsproj`, `.vbproj`, `.sln`, `.slnx` | build, test, and run for a project; with more than one of these files in the folder, a build and a test for each file and a run for each project |

Each section of the menu shows at most 60 commands. The tooltip of a command shows the line it runs and, when the file says, what it does: the body of a script or a task, the comment of a target or a recipe.

A command runs in the folder of its project file, with the output in the output pane, as from the command line; **Ctrl+C** stops it. Hold **Option** while the menu is open to run it in the terminal instead. **Repeat Last Project Command** (**Ctrl+Cmd+R**) runs the last one again.

### Your own commands

Settings → **Commands** keeps commands you write yourself. Each has a name, a command line, where it runs, and **Ask before running it**. In the command line, placeholders stand for what is in the panels when it runs:

| Placeholder | Stands for |
| --- | --- |
| `{files}` | The marked files, or the file under the cursor |
| `{file}` | The file under the cursor |
| `{name}`, `{base}`, `{ext}` | Its name, its name without the extension, its extension |
| `{dir}` | The folder of the active panel |
| `{other}` | The folder of the other panel |
| `{otherFile}` | The file under the cursor of the other panel |
| `{repo}` | The top of the git repository |
| `{ask:Question}` | A value asked when the command runs |

Bifora puts each value in quotes for the shell, so write the placeholders without quotes: `code {files}`, `rsync -av {files} {other}`, `tar czf {ask:Archive name}.tar.gz {files}`. `{{` and `}}` stand for the braces themselves.

![The Commands page of Settings, with four commands and what the first one would run now](images/en/settings-commands.png)

*Settings → Commands: under the command, what it would run with the panels as they are now.*

A command runs:

- **In the command output pane**;
- **In the Terminal**, for programs that ask questions;
- **In the background**, out of sight: the status line says when it is done, and a message shows the end of its output if it fails.

**Add** makes an empty command or one from the examples. The commands are in Commands → **My Commands**, and the first nine also run with **Ctrl+Option+1** to **9**. A command whose placeholder has nothing to stand for (no file in the other panel, no repository) is not run, and a message says why.

## 14. Settings

Open Settings with **Cmd+,** (Bifora → Settings…). It has ten sections, listed alphabetically in the interface language: Appearance, Bookmarks, Columns, Commands, Containers, For Developers, Formats, Language, Terminal and Updates. Changes apply at once, except the language.

### Appearance

**Appearance** chooses how Bifora looks, in four pages chosen at the top: **Theme**, **Colours**, **Name Colours** and **Fonts**. Each shows a small preview drawn with what is chosen.

- **Appearance** (Theme page): As the System, Light or Dark, for Bifora alone.
- **Theme** (Theme page): the colours of the panels (background, names, folders, hidden and ignored files, selected files, secrets, broken links, the cursor in the active and in the inactive panel, files changed lately), of the bar above each panel, of the Locations dropdown and the bookmark star, of the Git letters, of the command line and its output, and of the viewer and its code. Four come ready: **System** (the colours of macOS, as before themes), **Classic Blue** (blue background and cyan names, as on the commanders of DOS, with the same colours in light and dark), **Solarized** and **High Contrast**, these two with a light and a dark version. Classic Blue and Solarized also have rules that colour the names of archives, scripts and pictures; System and High Contrast have no rules for the colours of names. Ready-made themes stay as they are: the first colour or rule you change in one makes a copy of your own, named "(custom)", and puts it in use; **Duplicate** makes a copy at any time. Your themes can be renamed and deleted. **Export…** writes a theme to a JSON file and **Import…** reads one, to share themes between Macs and people.
- **Header** (Theme page): how the Locations dropdown and the bookmark star are told from the tabs. **Plain** uses the controls of macOS; **Soft colours**, the initial choice, and **Full colours** give each its colour; **Separate area** puts them on a different background, closed by a line; **Tabs joined to the path** leaves them plain and joins the selected tab to the path bar, in its colour; **Star in the path bar** moves the star to the end of the path, next to the folder it is about.
- **Cloud** (Theme page): marks on the icons the files only in the cloud and those on this Mac (see "Locations dropdown"); on unless turned off.
- **Colours** (Colours page): the list of the parts of Bifora, in groups (panels, header, Git, command line, viewer, code colours), each with a well for the **Light** appearance and one for the **Dark**; click a well to choose its colour. The Locations menu and the bookmarks need one colour each, used with the Soft and Full colours of the header: background, border and text follow from it. ↺ goes back to the colour macOS uses there.
- **Rules** (Name Colours page): rules that give a colour to files by their name. Each rule has its patterns (as in Select Group, such as `*.zip;*.7z`, typed in the field and confirmed with Return) and a light and a dark colour; the first rule that matches wins, and selected, hidden and secret files keep their own colours. **Add Rule** adds one, with a colour that reads well on the theme's background; − removes it.
- **Panels**, **Command line** and **Viewer** (Fonts page): the font family (the system's, or any installed; fixed-width families only for the command line and the viewer) and the size; the rows of the panels grow and shrink with their font. The size of the viewer is also changed in the viewer with Cmd+= and Cmd+−.

Everything applies at once. Windows already open with text in them, such as the viewer, take the new theme the next time they open.

### Bookmarks

The list of bookmarked folders, with Name and Path columns. **Add…** picks a folder; **Rename** edits the name of the selected bookmark in its row (Return keeps it, Esc leaves it as it was; a name or a path can also be edited by clicking it); **Remove**, **Move Up** and **Move Down** edit the list. **On tabs, the name of the bookmark instead of the folder's** (on by default) titles a tab on a bookmarked folder with the name of the bookmark; turned off, tabs show the name of the folder. The tooltip of a tab shows the full path either way. The same list opens from the star in each panel (Ctrl+D), and Cmd+D adds the active panel's folder.

### Columns

Which columns each panel shows, and in what order: tick the columns and drag them. Besides Name, Ext., Size and Modified there are Kind, Created, Attributes changed, Last opened, Added, Permissions, Owner, Group, Link target, Tags, On disk, Flags and Hard links. Each panel has its own columns, the same for all its tabs; a right click on the column headers chooses them too.

### Commands

Your own commands (section 13).

### Containers

**Docker and Podman containers** (on unless turned off) and **Kubernetes pods** (off unless turned on) choose whether the running containers and pods are offered in the Locations dropdown and in the Go menu (section 10); a note under them says where kubectl was found, or how to install it. **Production contexts** lists the Kubernetes contexts where every write asks first.

### For Developers

Four pages, chosen at the top:

- **Viewer**: whether F3 opens Bifora's viewer, and the defaults of syntax colours, line numbers and wrapping (section 7).
- **Editor and Agent**: the editor of F4 and Option+F4 (section 7), the agent of Launch Agent Here and where it starts, and the MCP server for agents (section 12).
- **File**: secrets, the highlighting of files changed lately and its period, and the format of Copy as Context (section 12).
- **Git**: **Turn on the git features** (off unless turned on) shows the Git menu, its buttons in the toolbar, the branch in the panel header, the Git column and ignored files dimmed (section 8). When `git` is missing, the page says so: Xcode and Apple's Command Line Tools install it.

Hold the pointer on an option to read more about it.

### Formats

How dates, numbers and file sizes are written, independently of the interface language. An **Example** line previews the result.

| Setting | Choices |
| --- | --- |
| Dates | System; 31/12/2026 23:59; 12/31/2026 11:59 PM; 2026-12-31 23:59; 31.12.2026 23:59; Custom |
| Pattern (Custom dates) | d day, M month, y year, H hour (h with AM/PM, a), m minutes, s seconds; for example `dd/MM/yyyy HH:mm` |
| Numbers | System; 1.234,56; 1,234.56; 1 234,56; 1'234.56 |
| File sizes | Abbreviated (1.2 MB) or In bytes (1,234,567) |

![The Formats section of the Settings window](images/en/settings-formats.png)

*Settings → Formats.*

### Language

**Language** chooses English, Italian, or the system language (English when the system uses neither). The new language is used from the next launch; **Restart Now** relaunches Bifora straight away.

### Updates

**Updates** shows the version of Bifora and whether it looks for new versions by itself, and if so whether it downloads and installs them without asking. **Check Now** looks at once; the date of the last check is under it.

### Terminal

**Command line** chooses how the command line runs a line: **In the built-in terminal** (the default) or **In the command output** (section 9).

**External terminal** chooses the app used by Shift+Return on the command line and by Open Terminal Here (Option+Cmd+T). It lists the known terminals that are installed, plus **Other Application…** for any other app (section 9).

**Install the bifora Command…** puts the `bifora` command in a folder of your PATH; the note under it says where it is and whether it leads to this copy of Bifora (section 9).

### Other preferences

A few choices live in the menus rather than in Settings, and are remembered too:

- **Commands → Type into the Command Line from the Panels** (on by default).
- **View → Show Hidden Files** (Shift+Cmd+.).
- **View → Show Toolbar** and **Customize Toolbar…**, to add, remove and reorder toolbar buttons.
- Sort order, tabs, folders and window size, which are restored per panel and per tab.

## 15. Keyboard shortcut reference

Every shortcut in Bifora, grouped as in the menu bar. Cursor, Open and Selection keys act on the file list that has the focus; every other command is also in the menus.

| Area | Action | Key |
| --- | --- | --- |
| Panels | Switch panel | Tab, Shift+Tab |
| Panels | Swap panels | Cmd+U |
| Panels | Target = Source | Cmd+E |
| Panels | Refresh | F2, Cmd+R |
| Panels | Show hidden files | Shift+Cmd+. |
| Panels | Sort by name / extension / date / size | Ctrl+F3 / F4 / F5 / F6 |
| Panels | Calculate Folder Sizes | Option+Cmd+Return |
| Panels | Quick Filter | Option+Cmd+F |
| Panels | Quick View in the other panel | Ctrl+Q |
| Cursor | First / last row | Home / End |
| Cursor | Page up / down | Page Up / Page Down |
| Open | Open the item | Return |
| Open | Enter an app or package; open a file as an archive | Shift+Cmd+Down, Ctrl+Page Down |
| Open | Enclosing folder | Backspace, Cmd+Up, Ctrl+Page Up |
| Go | Back / forward | Option+Left / Option+Right |
| Go | Home | Shift+Cmd+H |
| Go | Desktop | Shift+Cmd+D |
| Go | Documents | Shift+Cmd+O |
| Go | Downloads | Option+Cmd+L |
| Go | Applications | Option+Cmd+A |
| Go | Volumes | Shift+Cmd+C |
| Go | Disk root | Cmd+/ |
| Go | Go to Folder… | Shift+Cmd+G |
| Go | Go to File… | Cmd+P |
| Go | Recent Folders… | Option+Down |
| Go | Connect to SFTP Server… | Ctrl+Cmd+K |
| Go | Locations of the left / right panel | Option+F1 / Option+F2 |
| Go | Bookmarks | Ctrl+D |
| Go | Add to Bookmarks | Cmd+D |
| Tabs | New tab | Cmd+T |
| Tabs | Open folder in a new tab | Cmd+Return |
| Tabs | Close tab | Cmd+W |
| Tabs | Close other tabs | Option+Cmd+W |
| Tabs | Reopen closed tab | Shift+Cmd+T |
| Tabs | Next / previous tab | Ctrl+Tab / Ctrl+Shift+Tab |
| Selection | Mark and move down | Insert |
| Selection | Mark and move down (and size a folder) | Space |
| Selection | Mark and move down / up | Shift+Down / Shift+Up |
| Selection | Select Group… | keypad +, Cmd++ |
| Selection | Deselect Group… | keypad −, Cmd+− |
| Selection | Invert Selection | keypad *, Cmd+* |
| Selection | Select All / Deselect All | Cmd+A / Shift+Cmd+A |
| Selection | Compare Folders | Shift+F2 |
| Files | View (Quick Look or Bifora's viewer) | F3 |
| Files | Compare Files | Shift+F3 |
| Files | Edit in your editor | F4 |
| Files | Open Folder in Editor | Option+F4 |
| Files | Copy | F5 |
| Files | Move / Rename | F6 |
| Files | Rename in place | Shift+F6 |
| Files | New Folder | F7 |
| Files | New File | Shift+F4 |
| Files | Move to Trash | F8, Forward Delete, Cmd+Backspace |
| Files | Delete Permanently | Shift+F8, Shift+Forward Delete |
| Files | Copy / paste files via the clipboard | Cmd+C / Cmd+V |
| Files | Copy Path | Option+Cmd+C |
| Files | Copy as Context | Option+Shift+Cmd+C |
| Files | Multi-Rename… | Ctrl+M |
| Files | Make Symbolic Link… | Ctrl+Shift+F5 |
| Files | Show in Finder | Shift+Cmd+R |
| Files | Change Attributes… | Cmd+I |
| Archives | Pack | Option+F5 |
| Archives | Unpack | Option+F9 |
| Operations | Run in the background (in a dialog) | Option+Return |
| Operations | Operations in Progress | Option+Cmd+O |
| Search | Find Files | Cmd+F, Option+F7 |
| Search | Search in Files… | Shift+Cmd+F |
| Search | Find with Spotlight | Option+Shift+Cmd+F |
| Commands | Synchronize Folders… | Option+Cmd+S |
| Commands | Launch Agent Here | Ctrl+Cmd+A |
| Commands | Repeat Last Project Command | Ctrl+Cmd+R |
| Commands | My Commands, the first nine | Ctrl+Option+1 … 9 |
| Command line | Focus the command line | Cmd+L |
| Command line | Run in Bifora / in the terminal | Return / Shift+Return |
| Command line | Insert file name / full path | Ctrl+Return / Ctrl+Shift+Return |
| Command line | Insert current folder | Ctrl+P |
| Command line | Stop the command | Ctrl+C |
| Command line | Show or hide the terminal | Ctrl+O |
| Command line | Terminal or panels | Ctrl+Cmd+O |
| Command line | Terminal in the whole window | Ctrl+Option+O |
| Command line | Show or hide the output of commands | Ctrl+Shift+O |
| Command line | Clear Output | Cmd+K |
| Command line | Clear the line, then hide the output | Esc |
| Command line | Open Terminal Here | Option+Cmd+T |
| Git | Stage / Unstage | Ctrl+S / Ctrl+U |
| Git | Commit… | Shift+Cmd+K |
| Git | Status window | Ctrl+T |
| Git | Show Diff | Option+F3 |
| Git | Show Changed Files | Ctrl+G |
| Git | Show History | Ctrl+L |
| Resolve Conflict | Previous / next conflict | Cmd+Up / Cmd+Down |
| Resolve Conflict | Ours / theirs / both, ours first / both, theirs first | Cmd+1 / 2 / 3 / 4 |
| Resolve Conflict | Save and Mark Resolved | Cmd+S |
| Viewer | Text / Hex / Formatted | Cmd+1 / Cmd+2 / Cmd+3 |
| Viewer | Find, next, previous | Cmd+F, Cmd+G, Shift+Cmd+G |
| Viewer | Go to a line | Cmd+L |
| Viewer | Larger / smaller / usual text | Cmd+= / Cmd+− / Cmd+0 |
| Viewer, Compare | Open in the editor at the line | F4 |
| Viewer, Compare | Read the files again | Cmd+R |
| Compare | Next / previous difference | Cmd+Down / Cmd+Up |
| App | Settings | Cmd+, |
| App | Bifora Manual | Cmd+? |
| App | Minimize | Cmd+M |
| App | Hide Bifora / Hide Others | Cmd+H / Option+Cmd+H |
| App | Quit | Cmd+Q |

On a Mac keyboard without F-keys labels, hold **fn** to use F1–F12, or turn on "Use F1, F2, etc. keys as standard function keys" in System Settings → Keyboard. Without a numeric keypad, use Cmd++, Cmd+− and Cmd+\* for group selection. Most Mac keyboards have no Insert key: use Space or Shift+Down to mark instead.

## 16. Troubleshooting and FAQ

Most problems come from macOS permissions, a missing `git`, or a limit Bifora sets on purpose. Find the symptom below.

| Symptom | Cause | What to do |
| --- | --- | --- |
| macOS asks again for access to Desktop, Documents or the local network | The app was rebuilt with an ad hoc signature, which changes at every build | Allow access again, or run `Scripts/make-signing-identity.sh` once: builds then keep one signature |
| A folder shows as empty or cannot be opened | macOS privacy protection denied access | Allow it in System Settings → Privacy & Security → Files and Folders (or Full Disk Access) |
| There is no Git menu and no Git button | The git features are off | Tick Settings → For Developers → Git → Turn on the git features |
| The Git commands are dimmed, all but Create Repository… and Clone Repository… | The active panel is not inside a repository | Go into the repository |
| One repository shows no branch and its Git commands are dimmed | You did not trust the commands in its settings | Restart Bifora, go into the repository and choose Trust and Use Git, if you know where it comes from |
| No branch or Git column appears | `git` is not installed, or the option is off | Install Xcode or the Command Line Tools (`xcode-select --install`), then check Settings → For Developers → Git |
| F8 asks to delete permanently | The volume has no Trash, as on most network shares | Confirm only if you mean it; otherwise Cancel and copy the files elsewhere first |
| "This archive can only be read…" | Nothing can be renamed or made inside an archive, and nothing changed in a `.rar`, `.cpio`, `.tar.zst`, `.jar` or `.tbz2`, in an archive inside another, or in the copy of a server's archive | Unpack, edit, and pack again |
| "unsupported format" when packing | The extension cannot be written | Use .zip, .tar, .tar.gz, .tgz, .tar.bz2, .tar.xz or .7z |
| An interactive program (vim, top, ssh) hangs or prints nothing | The command line has no terminal and empty input | Press Ctrl+C, then run it with Shift+Return |
| A command does nothing on Return | Another command is still running | Wait, or stop it with Ctrl+C |
| Shift+Return opens Terminal, not your terminal | The chosen terminal is no longer installed | Pick another one in Settings → Terminal |
| "Showing the first 20000 results" | The search hit its limit | Narrow the name, folder, size or date |
| History shows "The 2000 most recent commits" | History lists at most 2,000 commits | Use `git log` on the command line for older ones |
| A diff ends with "the rest was cut" | Very long patches are cut to keep the window responsive | Run `git diff` on the command line |
| Push fails: "push it the first time from the command line" | The branch tracks no remote branch, and there are several remotes, none called `origin` | Run `git push -u <remote> <branch>` once |
| Push fails after amending a commit: "rejected", "non-fast-forward" | The commit you amended was already on the remote | If nobody else works on that branch, run `git push --force-with-lease` on the command line |
| Revert or Cherry-Pick fails: "is a merge but no -m option was given" | Git must know which side of a merge to keep | Run `git revert -m 1 <commit>` on the command line |
| Open on the Remote's Website: the page does not exist | The site is private and you are not signed in, or it runs something Bifora does not recognise by its name | Sign in on the site; otherwise look for the file there |
| Open on the Remote's Website: "is not on a website that can be opened" | The remote is a folder, or its address uses a name from your ssh configuration | Give the remote its full address: Git → Remotes → Change Address… |
| A copy stops with an error part-way | The disk is full or a share went away | Free space or reconnect, then copy again; choose Skip All for files already there |
| The language did not change | It applies at the next launch | Click Restart Now in Settings → Language |
| Quitting asks about running operations | Background operations are still running | Wait, or choose Stop and Quit; completed work stays |
| F3 opens Quick Look, not the viewer | Bifora's viewer is off | Tick Settings → For Developers → Viewer → F3 opens files in Bifora's viewer, or use File → View in Bifora |
| F4 opens TextEdit | No editor is chosen | Choose one in Settings → For Developers → Editor and Agent |
| An SFTP server cannot be reached, or refuses the login | ssh cannot connect with what it knows | Try `ssh user@server` in Terminal: Bifora uses the same keys and `~/.ssh/config` |
| Packing, checksums or git are dimmed | The active panel is on an SFTP server | Copy the files to this Mac first |
| The agent says Bifora does not take requests | The MCP option is off | Tick Agents in Settings → For Developers → Editor and Agent |
| Project Commands says "No project files here" | No project file in the folder, or above it inside the repository | Go to the folder of the project |
| "Nothing to put in place of {other}" | A placeholder has nothing to stand for, here because the other panel is on a server | Change the panels, or the command |

### Frequently asked questions

**Can I undo a copy, move or delete?** No. Prefer F8 (Trash) over Shift+F8, which cannot be undone.

**Where are my settings stored?** In the preferences domain `it.santin.Bifora`. To back them up or reset Bifora, use `defaults export it.santin.Bifora backup.plist` and `defaults delete it.santin.Bifora` while it is not running.

**Why does F4 open the wrong editor?** F4 uses the editor chosen in Settings → For Developers → Editor and Agent, and without a choice the default app for plain text.

**Can I browse a commit like a folder?** Yes. Ctrl+L shows the history in the other panel; Return on a commit opens its files as they were.

**Does an agent connected through MCP see all my files?** No: only what the panels show and what you mark. It can show you files, but it cannot change, move or delete them, and only programs of your own user can reach Bifora.
