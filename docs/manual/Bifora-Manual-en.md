# Bifora User Manual

*Last updated: 28 November 2026*

## 1. Introduction

Bifora is an orthodox file manager for macOS: two file panels side by side, a command line under them, and every operation within reach of the keyboard. It follows Total Commander most closely for keys and behaviour, adapted to Mac conventions, and also borrows from Norton Commander, Midnight Commander and FAR Manager.

It is a native app written in Swift with AppKit, with no third-party dependencies. The interface is available in English and Italian.

### What it does

- Two panels with tabs; each tab keeps its own folder, cursor, selection, sort order and history.
- Copy, move, rename, delete and Trash, with operations that can run in the background.
- Archives (zip, tar, 7z and more) that open like folders, plus packing and unpacking.
- File search by name, content, size and date.
- A command line running your own `zsh`, and a terminal one key away.
- Git built in: status per file, staging, diffs, commits, history, branches, stash and remotes.

### Requirements

- macOS 14 (Sonoma) or later.
- `git`, for the Git features. Xcode or Apple's Command Line Tools install it; without it the rest of Bifora works and the Git settings say it is missing.
- To build from source: a full Xcode installation. The Command Line Tools alone cannot build the package.

### Building and launching

From the project folder, build and open the app:

```bash
Scripts/build-app.sh --run
```

This builds the release configuration into `build/Bifora.app` with an ad hoc signature and opens it. `Scripts/build-app.sh debug` builds the debug configuration instead. Copy `Bifora.app` to `/Applications` to keep it.

Because the signature is ad hoc, macOS asks again for the permissions it granted (Desktop, Documents, local network) after every rebuild. Grant them: without them the panels cannot list those folders.

### Where Bifora keeps its state

Settings, bookmarks, tabs, folders and window layout are stored in the preferences domain `it.santin.Bifora` and restored at the next launch.

## 2. The main window

The window is one frame with two openings: a left and a right panel, each with its own tabs, and a shared command line and button bar underneath. Exactly one panel is active at a time; Tab switches to the other one.

![The Bifora main window with two panels; two files are marked in red in the left panel](images/en/main-window.png)

*The main window. The left panel is active, with two files marked (red) and the cursor on budget.xlsx; the status line counts what is marked.*

From top to bottom the window holds:

1. **Toolbar** – buttons for the common commands. View → Show Toolbar hides it; View → Customize Toolbar… changes it.
2. **Panel header** (one per panel) – the Locations dropdown, the bookmark star, the tab strip with a **+** button, and the path of the folder shown. Inside a git repository the header also shows the branch with the commits to push and to pull.
3. **File list** – one row per item, with the columns Name, Ext., Size and Date, plus a git status column inside a repository. The first row, `..`, goes to the enclosing folder.
4. **Status line** (one per panel) – how many files and folders the folder holds and their total size, or, while files are marked, "*n* of *m* selected — *size* of *size*". It also shows the free space on the volume.
5. **Output pane** – appears when a command from the command line prints something. Ctrl+O shows or hides it; Esc hides it.
6. **Command line** – a `zsh` prompt in the folder of the active panel (section 9).
7. **Function-key bar** – F2 Refresh, F3 View, F4 Edit, F5 Copy, F6 Move, F7 New Folder, F8 Delete. Each one is also a button you can click. A right click (or Control-click) on a button lists what its key does alone and with Shift, Option and Control, for example Rename (Shift+F6) and Sort by Size (Control+F6) on F6; choose an item to run it. While you hold Shift or Option the buttons show what the keys do with it (F6 Rename, F8 Delete Permanently…), and clicking runs that; keys that do nothing with it are dimmed.

### Active and inactive panel

Commands act on the **active** panel: its marked files, or the file under the cursor when nothing is marked. Copy and move send files to the folder of the **inactive** panel. Click in a panel or press Tab to make it active.

### Tabs

Each panel can hold several tabs. A tab keeps its own folder, cursor, marks, sort order and back/forward history, and reads its folder only the first time it is shown.

| Action | Key |
| --- | --- |
| New tab on the same folder | Cmd+T |
| Open the folder under the cursor in a new tab | Cmd+Return |
| Close the tab | Cmd+W |
| Close the other tabs | Option+Cmd+W |
| Next / previous tab | Ctrl+Tab / Ctrl+Shift+Tab |

Right-click a tab to duplicate or close it. Tabs, folders and the window layout come back at the next launch.

### Menus

Every command is in the menu bar with its shortcut: **File**, **Edit**, **Selection**, **View**, **Tabs**, **Commands**, **Git**, **Go** and **Window**. Right-clicking a file opens a shorter context menu with Open, View, Edit, Copy, Move, Rename, Move to Trash, Pack, Unpack, New Folder, Show in Finder and Copy Path.

### Drag and drop

Drag files from one panel to the other, or between Bifora and Finder or other apps.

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
- On an archive (zip, tar, 7z…) Return opens it like a folder (section 6).
- On an app or another package, Return launches it. **Shift+Cmd+Down** or **Ctrl+Page Down** enters the package instead (File → Show Package Contents).
- **Backspace**, **Cmd+Up**, **Ctrl+Page Up** or Return on the `..` row goes to the enclosing folder, with the cursor on the folder you came from.

### History

Each tab remembers the folders it visited. **Option+Left** goes back and **Option+Right** goes forward, like a web browser.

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

The dropdown at the left of each panel header lists, the way Finder's sidebar does: disks and volumes with their free space, cloud drives (iCloud Drive, OneDrive, Proton Drive, Google Drive, Dropbox…), favourite folders and the file servers found on the local network. **Option+F1** opens the one of the left panel, **Option+F2** the one of the right.

Picking a volume or cloud drive returns to the last folder you viewed on it. **Connect to Server…** asks for an address such as `smb://server/share`; macOS asks for the password and mounts the share, which then opens in that panel.

### Bookmarks

Bookmarks are a list of folders shared by both panels.

- **Ctrl+D**, or a click on the star in the panel header, shows the list. Pick one to go there.
- **Cmd+D** bookmarks the folder of the active panel. A full star means the folder shown is already a bookmark; the same menu can remove it.
- **Manage Bookmarks…** (also in Settings → Bookmarks) adds, removes, renames and reorders them with Move Up / Move Down.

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

Folders stay above files and the `..` row stays first. **Shift+Cmd+.** shows or hides hidden files. **F2** or **Cmd+R** reads both panels again; Bifora also refreshes by itself when files change.

### Folder sizes

The Size column shows \<DIR> for folders and \<PKG> for apps and other packages. Press **Space** on a folder to compute its size; Space also marks it (section 4).

## 4. Selecting files

Bifora distinguishes the **cursor** (the highlighted row) from **marks** (the files picked for an operation). A command acts on the marked files of the active panel; with nothing marked, it acts on the file under the cursor. The status line shows how many files are marked and their total size.

### Marking one file at a time

| Key | Effect |
| --- | --- |
| Insert | Mark or unmark the file under the cursor and move down |
| Space | Mark or unmark the file under the cursor and stay; on a folder, also compute its size |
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

Selection → **Compare Folders** compares the lists of the two panels by name and marks in each one:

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
| Move to Trash | F8, Forward Delete or Cmd+Backspace | Asks for confirmation first |
| Delete Permanently | Shift+F8 or Shift+Forward Delete | Cannot be undone |
| Copy files to the clipboard | Cmd+C | As in Finder |
| Paste files from the clipboard | Cmd+V | Copies them into the active panel |
| Copy Path | Option+Cmd+C | Full paths of the targets, one per line |
| Show in Finder | Shift+Cmd+R | Selects the item in a Finder window |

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

**F7** asks for a name. A path such as `a/b/c` creates the intermediate folders too.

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

Commands → **Synchronize Folders…** opens a window that compares the folders of the left and right panel, subfolders included, and makes them alike. It is not modal: the panels stay usable while it is open.

![The Synchronize Folders window: files to copy to the left, files to move to the Trash struck through in red, equal files with an equals sign](images/en/sync-folders.png)

*Synchronize Folders: left to right, deleting from the right what the left lacks.*

The two folders are compared as soon as the window opens; **Compare** does it again, and so does any change of the options:

| Option | What it does |
| --- | --- |
| Left, Right | The two folders. The button beside them swaps them |
| Subfolders | Compare the whole trees; without it only the files of the two folders themselves |
| By content | Read files of the same size and compare them byte by byte. Slower, but exact: two files with the same content are equal whatever their dates |
| Ignore dates | Only size (and content) count |
| Ignore differences of exactly one hour | Equal dates one hour apart, as FAT disks show after a change of daylight saving time |
| Hidden files | Include hidden files and folders |
| Files | Compare only the files matching these patterns, as `*.jpg; *.png`. Folders are always compared |

Every row is a file or folder that is on one side only, or on both sides; folders on both sides have no row of their own, only what they hold does. The name is coloured by what was found: blue where the left one is alone or newer, green for the right one, red when the two differ with nothing to tell which is newer (same date, different size) or when a file faces a folder, grey when equal. The column in the middle shows what synchronizing will do:

| Mark | Action |
| --- | --- |
| → | Copy to the right, replacing what is there |
| ← | Copy to the left, replacing what is there |
| ✕ | Move to the Trash; the side that goes is struck through in red |
| = | Nothing: the files are equal |
| ≠ | Nothing, although the files differ |

The **Direction** sets the action each row starts with:

- **Both ways**: what is on one side only, or newer, is copied to the other side. Files that differ with the same date are left alone.
- **Left to right** or **Right to left**: what is missing or older at the destination is copied there; what is newer at the destination, and what only the destination has, is left alone.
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
| Right-click | All of these, Delete on the Left and Delete on the Right included |
| Return, double-click | Show the file in both panels |

An action given to a folder also goes to all it holds. Changing the direction gives every row its proposed action again.

The status line counts the rows and sums up what will happen. **Synchronize…** (Return) shows the same summary and asks before starting; when something is to be deleted the question says so. Then the files are copied, the folders that are partly copied are made, and the deletions go to the Trash (where there is none, as on network shares, Bifora asks before deleting for good). A progress bar and **Stop** (or Esc) follow the work, and the window cannot be closed meanwhile. At the end the folders are compared again and both panels are refreshed.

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
- **F3** previews a file inside the archive from a copy taken out on the side.
- **Return** on a file inside an archive extracts it to a temporary place and opens it.
- An archive is read once and remembered until the file changes, so moving between its folders is fast.

![The left panel showing the Photos folder inside Photos.zip](images/en/archive.png)

*Inside an archive: the path runs through Photos.zip as if it were a folder.*

Archives are read-only. Rename, delete, new folder and copying into an archive are refused with: "Archives can only be read. To change what is in one, unpack it, edit it and pack it again."

### Extracting

- Inside an archive, mark the files and press **F5** (or **Option+F9**). They are extracted to the other panel, keeping their folders.
- Outside, mark one or more archive files and press **Option+F9** (File → Unpack…). Confirm or edit the destination folder; the contents go straight into it.
- Several archives are unpacked one after the other, stopping at the first failure.

### Packing

1. Mark the files and folders to pack.
2. Press **Option+F5** (File → Pack…). The dialog proposes the other panel's folder and a name: the file's name for one item, the current folder's name for several, with `.zip`.
3. Change the extension to choose the format, for example `photos.tar.gz` or `photos.7z`. A destination ending in `/` keeps the proposed name.
4. Press **Return**, or **Option+Return** for the background.

If the archive exists, Bifora asks before replacing it. The archive is written under a temporary name and put in place only when complete, so a cancelled or failed pack leaves nothing half-written. Paths inside the archive are relative to the folder shown.

## 7. Viewing, editing and searching

F3 previews with Quick Look, F4 opens the file in your text editor, and Cmd+F finds files across a folder tree.

### Viewing (F3)

**F3** opens the Quick Look preview of the file under the cursor; F3 again closes it. While the preview is open, Up, Down, Home, End, Page Up and Page Down keep moving through the list and the preview follows the cursor. Files inside an archive are previewed too.

### Editing (F4)

**F4** opens the file under the cursor in the app macOS uses for plain text, or in TextEdit when there is none. To use another editor, make it the default for plain text in Finder (Get Info → Open with → Change All). F4 does nothing on folders, inside archives or in a history list.

### Finding files (Cmd+F or Option+F7)

The Find Files window searches the active panel's folder by default. It is not modal: the panels stay usable while it runs, and the results stay there to come back to.

![The Find Files window with four PDF files found](images/en/find-files.png)

*Find Files: searching for "pdf" in a folder and its subfolders.*

| Field | What it does |
| --- | --- |
| Find | Names or patterns separated by `;`. A word without `*` or `?` matches anywhere in the name: `rel` finds `report-final.txt`. Empty finds every file. |
| In | The folder to search from |
| Containing text | Optional text the file must contain. Files are read in pieces, as UTF-8 or UTF-16 |
| Size | Any size, At least or At most, in bytes, KB, MB or GB |
| Modified | Any date, Today, Last 7 days, Last 30 days, Last year, or Between two dates |
| Subfolders | Search the whole tree, or only the folder itself |
| Hidden files | Include hidden files and folders |
| Inside packages | Look inside apps and other packages |
| Match case | Make the containing-text search case-sensitive |

Click **Start Search** to run it. The list shows each file's name, folder, size and date as they are found. **Esc** stops a running search, and closes the window when none runs. A search stops after 20,000 results; narrow it if you see that message.

With the results:

- **Go to File** opens the file's folder in the active panel with the cursor on it.
- **Show in Panel** turns every result into the list of the active panel. From there copy, move, pack or delete them together with the usual keys.

## 8. Git integration

Inside a git repository the panels show the state of every file, and the **Git** menu stages, compares, commits and syncs. The commands apply to the repository of the active panel, and to its marked files or the file under the cursor. Outside a repository only Create Repository… and Clone Repository… are available. Git features need `git` installed (section 12).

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

Hover over a mark for its meaning in words. The marks follow the repository as it changes, including changes made outside Bifora. Settings → Git turns them off.

![A repository in the left panel with the Git column, and the history of style.css in the right panel](images/en/git-panel.png)

*Left: the Git column and the branch in the header (main, 4 changed paths). Right: the history of style.css, opened with Ctrl+L.*

### Staging and committing

| Command | Key | What it does |
| --- | --- | --- |
| Stage | Ctrl+S | Adds the changes of the chosen files. A folder stands for everything inside it, deleted files included |
| Unstage | Ctrl+U | Takes the chosen files back out of the index; the files themselves are not touched |
| Stage All | – | Stages every change of the repository |
| Commit… | Shift+Cmd+K | Commits what is staged |

The Commit dialog names the branch, counts the staged files and those with unstaged changes, and asks for the message. Tick **Include every change, new files too** to stage everything first.

![The Commit dialog with a message field and the Include every change checkbox](images/en/git-commit.png)

*The Commit dialog.*

### Seeing what changed

- **Status** (**Ctrl+T**) opens a window with what `git status` says: the branch, how it stands with its remote, and every changed file. Conflicts come first, then staged, unstaged and untracked files; deleted and renamed files are listed too. The window follows the repository while open. **Return** on a file goes to it in a panel; **Show in the Other Panel** hands the whole list to the panel beside the active one.
- **Show Changed Files** (**Ctrl+G**) makes every changed file of the repository the list of the active panel, to mark, stage and compare them there.
- **Show Diff** (**Option+F3**) opens a window with the changes since the last commit, coloured as a patch: added lines green, removed lines red, staged and unstaged parts apart. On `..` it covers the whole folder shown. Very long patches are cut; use `git diff` on the command line for the rest.

![The Status window listing four changed files](images/en/git-status.png)

*The Status window (Ctrl+T).*

![The Diff window showing staged, not staged and untracked changes in colour](images/en/git-diff.png)

*The Diff window (Option+F3) on the whole repository.*

### History

**Show History** (**Ctrl+L**) lists commits in the panel beside the active one, one row per commit, up to the 2,000 most recent.

- With files marked, or the cursor on a file, it is their history; a single file is followed through renames.
- On `..`, it is the history of the folder shown.
- **Return** on a commit opens its files as they were, like a folder. **F5** copies an old version back out; **Option+F3** shows what that commit changed.

Old commits are kept as cached archives, so a tab left inside a commit reopens at the next launch. The cache is cleared after a week of disuse.

### Fetch, pull and push

| Command | What it does |
| --- | --- |
| Fetch | Downloads what is new on the remotes without touching your files |
| Pull | Downloads what is new and updates the branch |
| Push | Sends the branch's commits to the remote |

Each shows a sheet with a Stop button while it runs; git's messages go to the output pane. If the branch tracks no remote branch and there is more than one remote, push it the first time from the command line.

### Branches, stash and remotes

The **Branch** submenu, also opened by clicking the branch in a panel header, lists local and remote branches to switch to, plus **New Branch…** and **Delete Branch**. Deleting a branch with commits that are in no other branch asks again, with **Delete Anyway**. Deletion is local only.

The **Stash** submenu puts changes aside and takes them back:

- **Stash Changes…** takes every change, new files too, out of the folder and keeps it, with an optional description.
- **Pop the Latest Stash** brings back the most recent one.
- Each stash has **Apply and Keep**, **Pop**, **Show Diff** and **Delete…**. A deleted stash is lost.

The **Remote** submenu adds a remote, changes its address, or removes it. Removing a remote only makes the repository forget it.

### Creating and cloning repositories

- **Create Repository…** makes the folder shown a repository. The files stay as they are: Bifora adds the hidden `.git` folder and, if there is none, a `.gitignore` that leaves out Finder's `.DS_Store` files.
- **Clone Repository…** asks for an address, such as `git@github.com:name/project.git`, and clones it into a new folder inside the one shown.
- **Add to .gitignore** writes the chosen files and folders into the repository's `.gitignore` as exact names. Bifora warns when some are already tracked: they stay tracked until you run `git rm --cached` on them.

## 9. Command line and terminal

The line under the panels runs commands in a real `zsh`, in the folder of the active panel. Return runs a command inside Bifora; Shift+Return runs it in a terminal window.

### Typing a command

You do not need to click the command line. With **Type into the Command Line from the Panels** on (Commands menu, on by default), any printable key typed in a file list goes to the command line while the list keeps the focus. Space and the keypad marking keys still mark files while the line is empty.

| Key | In the file list, with text on the line |
| --- | --- |
| Return | Run the command in Bifora |
| Shift+Return | Run the command in the terminal chosen in Settings |
| Backspace | Delete the last character |
| Left / Right | Move into the line to edit it |
| Esc | Clear the line; on an empty line, hide the output pane |

**Cmd+L** puts the keyboard focus in the line. There, Up and Down walk through earlier commands, and Tab, or Esc on an empty line, goes back to the file list.

### Inserting names and paths

| Command | Key |
| --- | --- |
| Insert File Name (of the file under the cursor) | Ctrl+Return |
| Insert File Path (full path) | Ctrl+Shift+Return |
| Insert Current Folder | Ctrl+P |

Names with spaces or characters the shell would interpret are wrapped in single quotes.

### How commands run

- zsh starts as a login, interactive shell, so `.zprofile` and `.zshrc` apply: your PATH, aliases and functions work as in Terminal.
- Pipes, globbing and variables all work. There is no terminal behind the command: standard input is empty, and output and errors arrive together. Use Shift+Return for interactive programs such as `vim`, `top` or `ssh`.
- When the command ends, the panel follows the shell to the folder it ended in, so `cd`, `cd .. && make`, `pushd` or a `zoxide` jump move the panel.
- Inside an archive, commands run in the folder that holds the archive.
- One command runs at a time; **Ctrl+C** (Commands → Stop Command) interrupts it.

### The output pane

The output pane opens when a command prints something. It keeps the output of earlier commands, with the exit code of each and a button to stop the running one. Colours and escape sequences are stripped.

![The output pane under the panels showing the result of du -sh](images/en/command-output.png)

*The output pane after running `du -sh *` from the command line.*

| Command | Key |
| --- | --- |
| Show or hide the output | Ctrl+O |
| Hide the output | Esc |
| Clear Output | Cmd+K |

### Terminal windows

- **Shift+Return** runs the command line in a new terminal window, in the active panel's folder.
- **Open Terminal Here** (**Option+Cmd+T**) opens a terminal in that folder.

Both use the terminal chosen in Settings → Terminal: Terminal, iTerm2, Ghostty, kitty, WezTerm or Alacritty when installed, or any other app picked with **Other Application…**. An app Bifora does not know is given a script to open, as when you open one from Finder. If the chosen terminal is uninstalled, Terminal is used and Settings says so.

## 10. Settings

Open Settings with **Cmd+,** (Bifora → Settings…). It has five sections, listed alphabetically in the interface language. Changes apply at once, except the language.

### Bookmarks

The list of bookmarked folders, with Name and Path columns. **Add…** picks a folder; **Remove**, **Move Up** and **Move Down** edit the list. The same list opens from the star in each panel (Ctrl+D), and Cmd+D adds the active panel's folder.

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

### Git

**Show git status in the panels** turns on or off the branch in the panel header, the Git column and the dimming of ignored files. When `git` is missing, this section says so: Xcode and Apple's Command Line Tools install it.

### Language

**Language** chooses English, Italian, or the system language (English when the system uses neither). The new language is used from the next launch; **Restart Now** relaunches Bifora straight away.

### Terminal

**Terminal** chooses the app used by Shift+Return on the command line and by Open Terminal Here (Option+Cmd+T). It lists the known terminals that are installed, plus **Other Application…** for any other app (section 9).

### Other preferences

A few choices live in the menus rather than in Settings, and are remembered too:

- **Commands → Type into the Command Line from the Panels** (on by default).
- **View → Show Hidden Files** (Shift+Cmd+.).
- **View → Show Toolbar** and **Customize Toolbar…**, to add, remove and reorder toolbar buttons.
- Sort order, tabs, folders and window size, which are restored per panel and per tab.

## 11. Keyboard shortcut reference

Every shortcut in Bifora, grouped as in the menu bar. Cursor, Open and Selection keys act on the file list that has the focus; every other command is also in the menus.

| Area | Action | Key |
| --- | --- | --- |
| Panels | Switch panel | Tab, Shift+Tab |
| Panels | Swap panels | Cmd+U |
| Panels | Target = Source | Cmd+E |
| Panels | Refresh | F2, Cmd+R |
| Panels | Show hidden files | Shift+Cmd+. |
| Panels | Sort by name / extension / date / size | Ctrl+F3 / F4 / F5 / F6 |
| Cursor | First / last row | Home / End |
| Cursor | Page up / down | Page Up / Page Down |
| Open | Open the item | Return |
| Open | Enter an app or package | Shift+Cmd+Down, Ctrl+Page Down |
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
| Go | Locations of the left / right panel | Option+F1 / Option+F2 |
| Go | Bookmarks | Ctrl+D |
| Go | Add to Bookmarks | Cmd+D |
| Tabs | New tab | Cmd+T |
| Tabs | Open folder in a new tab | Cmd+Return |
| Tabs | Close tab | Cmd+W |
| Tabs | Close other tabs | Option+Cmd+W |
| Tabs | Next / previous tab | Ctrl+Tab / Ctrl+Shift+Tab |
| Selection | Mark and move down | Insert |
| Selection | Mark and stay (and size a folder) | Space |
| Selection | Mark and move down / up | Shift+Down / Shift+Up |
| Selection | Select Group… | keypad +, Cmd++ |
| Selection | Deselect Group… | keypad −, Cmd+− |
| Selection | Invert Selection | keypad *, Cmd+* |
| Selection | Select All / Deselect All | Cmd+A / Shift+Cmd+A |
| Selection | Compare Folders | Shift+F2 |
| Files | View (Quick Look) | F3 |
| Files | Edit | F4 |
| Files | Copy | F5 |
| Files | Move / Rename | F6 |
| Files | Rename in place | Shift+F6 |
| Files | New Folder | F7 |
| Files | Move to Trash | F8, Forward Delete, Cmd+Backspace |
| Files | Delete Permanently | Shift+F8, Shift+Forward Delete |
| Files | Copy / paste files via the clipboard | Cmd+C / Cmd+V |
| Files | Copy Path | Option+Cmd+C |
| Files | Show in Finder | Shift+Cmd+R |
| Archives | Pack | Option+F5 |
| Archives | Unpack | Option+F9 |
| Operations | Run in the background (in a dialog) | Option+Return |
| Operations | Operations in Progress | Option+Cmd+O |
| Search | Find Files | Cmd+F, Option+F7 |
| Commands | Synchronize Folders… | Option+Cmd+S |
| Command line | Focus the command line | Cmd+L |
| Command line | Run in Bifora / in the terminal | Return / Shift+Return |
| Command line | Insert file name / full path | Ctrl+Return / Ctrl+Shift+Return |
| Command line | Insert current folder | Ctrl+P |
| Command line | Stop the command | Ctrl+C |
| Command line | Show or hide the output | Ctrl+O |
| Command line | Clear Output | Cmd+K |
| Command line | Clear the line, then hide the output | Esc |
| Command line | Open Terminal Here | Option+Cmd+T |
| Git | Stage / Unstage | Ctrl+S / Ctrl+U |
| Git | Commit… | Shift+Cmd+K |
| Git | Status window | Ctrl+T |
| Git | Show Diff | Option+F3 |
| Git | Show Changed Files | Ctrl+G |
| Git | Show History | Ctrl+L |
| App | Settings | Cmd+, |
| App | Minimize | Cmd+M |
| App | Hide Bifora / Hide Others | Cmd+H / Option+Cmd+H |
| App | Quit | Cmd+Q |

On a Mac keyboard without F-keys labels, hold **fn** to use F1–F12, or turn on "Use F1, F2, etc. keys as standard function keys" in System Settings → Keyboard. Without a numeric keypad, use Cmd++, Cmd+− and Cmd+\* for group selection. Most Mac keyboards have no Insert key: use Space or Shift+Down to mark instead.

## 12. Troubleshooting and FAQ

Most problems come from macOS permissions, a missing `git`, or a limit Bifora sets on purpose. Find the symptom below.

| Symptom | Cause | What to do |
| --- | --- | --- |
| macOS asks again for access to Desktop, Documents or the local network | The app was rebuilt; its ad hoc signature changed | Allow access again. It happens after every rebuild |
| A folder shows as empty or cannot be opened | macOS privacy protection denied access | Allow it in System Settings → Privacy & Security → Files and Folders (or Full Disk Access) |
| The Git menu is greyed out | The active panel is not inside a repository | Go into the repository, or use Create Repository… / Clone Repository… |
| No branch or Git column appears | `git` is not installed, or the option is off | Install Xcode or the Command Line Tools (`xcode-select --install`), then check Settings → Git |
| F8 asks to delete permanently | The volume has no Trash, as on most network shares | Confirm only if you mean it; otherwise Cancel and copy the files elsewhere first |
| Rename, delete or new folder is refused inside an archive | Archives are read-only | Unpack, edit, and pack again |
| "unsupported format" when packing | The extension cannot be written | Use .zip, .tar, .tar.gz, .tgz, .tar.bz2, .tar.xz or .7z |
| An interactive program (vim, top, ssh) hangs or prints nothing | The command line has no terminal and empty input | Press Ctrl+C, then run it with Shift+Return |
| A command does nothing on Return | Another command is still running | Wait, or stop it with Ctrl+C |
| Shift+Return opens Terminal, not your terminal | The chosen terminal is no longer installed | Pick another one in Settings → Terminal |
| "Showing the first 20000 results" | The search hit its limit | Narrow the name, folder, size or date |
| History shows "The 2000 most recent commits" | History lists at most 2,000 commits | Use `git log` on the command line for older ones |
| A diff ends with "the rest was cut" | Very long patches are cut to keep the window responsive | Run `git diff` on the command line |
| Push fails: "push it the first time from the command line" | The branch tracks no remote branch and there are several remotes | Run `git push -u <remote> <branch>` once |
| A copy stops with an error part-way | The disk is full or a share went away | Free space or reconnect, then copy again; choose Skip All for files already there |
| The language did not change | It applies at the next launch | Click Restart Now in Settings → Language |
| Quitting asks about running operations | Background operations are still running | Wait, or choose Stop and Quit; completed work stays |

### Frequently asked questions

**Can I undo a copy, move or delete?** No. Prefer F8 (Trash) over Shift+F8, which cannot be undone.

**Where are my settings stored?** In the preferences domain `it.santin.Bifora`. To back them up or reset Bifora, use `defaults export it.santin.Bifora backup.plist` and `defaults delete it.santin.Bifora` while it is not running.

**Why does F4 open the wrong editor?** F4 uses the default app for plain text. Change it in Finder with Get Info → Open with → Change All on a `.txt` file.

**Can I browse a commit like a folder?** Yes. Ctrl+L shows the history in the other panel; Return on a commit opens its files as they were.
