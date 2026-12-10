# Panels, tabs and navigation

## Purpose

The main window shows two file panels side by side. This area covers what a
panel shows, how the user moves around in it and between the two, how items
are picked for an operation, and how tabs and the places of the Mac are
reached. What is done with the items picked is in
[file-operations.md](file-operations.md).

## Concepts

- **Panel**: one of the two halves of the window. It shows one **tab** at a
  time.
- **Active panel**: the panel commands act on; exactly one is active. The
  other is the **inactive** panel, the usual destination.
- **Tab**: a place in a panel with its own folder, cursor, marks, sort order
  and back/forward history.
- **Location**: what a tab shows. A folder of this Mac, or an archive, a
  remote location ([remote.md](remote.md)), a list of results, a Git history.
- **Cursor**: the highlighted row of the active panel.
- **Marked items**: the items picked for an operation, shown in red.
- **Targets**: the marked items of the active panel or, when none is marked,
  the item under the cursor.
- **Header**: the bar above a list, with the locations dropdown, the bookmark
  star, the tabs and the address of the location.
- **Status line**: the line below a list.
- **Cloud drive**: the folder of this Mac a cloud service keeps in sync:
  iCloud Drive, or a folder of `~/Library/CloudStorage`.

## Requirements

### The window

- **PAN-01** The window must hold, from top to bottom: a toolbar, two panels
  side by side (each with its header, its list and its status line), the
  pane under the panels (terminal or command output), the command line and
  a bar of function-key buttons.
- **PAN-02** The header of the active panel must be highlighted, so that the
  active panel can be told at a glance. A panel on a production location
  shows its header in red ([remote.md](remote.md)).
- **PAN-03** The window must remember its size and the position of the
  divider between the panels across launches.
- **PAN-04** A long address must be cut at its start, and long names and tab
  titles truncated, without moving the divider or overlapping.
- **PAN-05** A name or value cut short by the width of its column, in the
  panels and in the other lists of the app, must show whole over its cell
  while the mouse rests on it; one that fits shows nothing. The tooltips of
  a list are for what the text itself does not say.
- **PAN-06** The icon of an item of this Mac must be the one the system gives
  it; a folder named like an application that is not one has the icon of a
  folder. A symbolic link has the icon of what it leads to with the arrow of
  the system. Remote items are REM-26.

### Lists

- **PAN-10** A list must show one row per item, with at least the columns
  Name, Extension, Size and Date, and a first row `..` leading to the
  enclosing location (none at the root of a disk or of a remote location).
- **PAN-11** Folders must be listed above files and `..` must stay first,
  whatever the sort order.
- **PAN-12** The size of a folder must read `<DIR>` and of a package `<PKG>`
  until it is computed (PAN-34).
- **PAN-13** Hidden items must be shown only when the user asks (View → Show
  Hidden Files), dimmed; the choice is kept across launches.
- **PAN-14** The user must be able to choose more columns per side
  (permissions as `ls -l` shows them, owner, group, link target and others),
  reorder and widen them, copy the layout to the other side and restore the
  default. Name stays first.
- **PAN-15** Sorting must be by name, extension, date or size (and by any
  shown column), ascending or descending, by clicking a header or with
  Ctrl+F3 to Ctrl+F6. The sort order belongs to the tab and is kept across
  launches.
- **PAN-16** A list must update by itself within about a second when the
  folder changes on disk, keeping the cursor on the same item where it still
  exists. If the folder shown disappears, the panel must go to its nearest
  existing ancestor.
- **PAN-17** The status line must show the number of files and folders and
  their total size, or, while items are marked, how many and how large they
  are out of the total; and the free space of the volume.
- **PAN-18** In the folders of a cloud service (iCloud Drive, OneDrive and
  the others the system knows) the icon of a file must carry a mark: a blue
  cloud when its content is only in the cloud, a green tick when it is on
  this Mac. A folder has the cloud when its list was never read, and no mark
  otherwise. The tooltip of the icon says the state in words. Outside cloud
  folders, in archives, on servers and in a Git history there are no marks.
- **PAN-19** Showing the marks must never download anything, and they must
  follow a change of state within a few seconds. The settings (Appearance,
  Theme page) can turn them off at once; they are on by default.

### Moving around

- **PAN-20** Up, Down, Home, End, Page Up and Page Down must move the cursor
  and keep it visible.
- **PAN-21** Return (or a double click) on a folder must enter it; on a file,
  open it in its default application; on an archive, enter it as a folder;
  on an application or package, launch it (Ctrl+Page Down enters it).
- **PAN-22** Backspace, Cmd+Up, Ctrl+Page Up and Return on `..` must go to
  the enclosing location with the cursor on the item just left.
- **PAN-23** Each tab must keep a back and forward history (Option+Left,
  Option+Right); back and forward are available only when there is
  somewhere to go.
- **PAN-24** Go must reach the standard places of the Mac (home, Desktop,
  Documents, Downloads, Applications, Volumes, disk root) with their keys.
- **PAN-25** Go to Folder must accept an absolute path, a path relative to
  the panel, or one starting with `~`; a path to a file opens its folder
  with the cursor on the file; a wrong path is refused and the panel stays.
- **PAN-26** Recent Folders (Option+Down) must list the last 40 locations
  visited in any panel, remote ones included and shown by their readable
  address, the latest first; with Option an item opens in the other panel.
- **PAN-27** A symbolic link must open as what it leads to: a folder is
  entered, an application launched, a file opened. A folder entered through
  a link is shown under the path of the link, and its enclosing location is
  the one that holds the link. Everything done in such a folder (listing,
  searching, comparing, measuring, copying) must work as in the folder itself.
  What a command does with a link among its targets is in its own area.

### Both panels

- **PAN-30** Tab (and Shift+Tab) must make the other panel active; a click in
  a panel makes it active.
- **PAN-31** Swap Panels (Cmd+U) must exchange the locations of the two
  panels; Target = Source (Cmd+E) must show the active location in the
  other panel too.

### Marking

- **PAN-32** Insert must mark or unmark the item under the cursor and move
  down; Shift+Down and Shift+Up must do it while moving; Cmd+click must
  toggle a row.
- **PAN-33** Select All, Deselect All, Invert Selection, Select Group and
  Deselect Group must mark by name patterns with `*` and `?`, case ignored,
  several separated by `;`, `*.*` matching every file. `..` is never marked.
- **PAN-34** Space must mark or unmark the item under the cursor and move
  down; on a folder it must also compute and show its size. Calculate Folder Sizes
  computes every folder of the list.
- **PAN-35** Marks belong to the tab and must be cleared when the tab goes to
  another location.
- **PAN-36** Compare Folders (Shift+F2) must mark in each panel what the
  other lacks and the newer of two files with the same name (dates under
  two seconds apart count as equal), or say that the panels hold the same
  files.
- **PAN-37** The quick filter (Option+Cmd+F) must keep only the names that
  contain what is typed, case and accents ignored, or match it as a pattern
  when it has `*`, `?` or `;`; the status line says how many rows are
  hidden; commands act on what is shown; Esc or going elsewhere closes it.

### Tabs

- **PAN-40** Cmd+T must open a tab on the same location; Cmd+Return a tab on
  the folder under the cursor; Cmd+W close the tab (never the last one);
  Option+Cmd+W close the others; Shift+Cmd+T reopen the one closed last;
  Ctrl+Tab and Ctrl+Shift+Tab move between tabs.
- **PAN-41** A tab must be draggable along its bar to another place, and onto
  the other panel's bar to move it there (with Option, to copy it); the only
  tab of a panel is always copied.
- **PAN-42** All tabs of both panels, with their locations and sort orders,
  the selected tab of each panel and the active panel must come back at the
  next launch. A tab whose folder no longer exists opens its nearest
  existing ancestor; a tab on a remote location connects again.
- **PAN-43** Tabs must shrink and truncate their titles rather than widen the
  panel.
- **PAN-44** A tab is titled with the name of its folder; on a folder of this
  Mac that is a bookmark, with the name of the bookmark, unless turned off in
  the settings of the bookmarks (on by default). The title follows renaming,
  adding and removing bookmarks at once. On the folder of a cloud drive it is
  the name the drive has in the locations dropdown (PAN-50), also when that
  choice is off; a bookmark hides it only if its name is not that of the
  folder. Inside the drive it is the name of the folder. A folder entered
  through a link (PAN-27) has the name of the link; opened by itself, its own,
  whatever links lead to it. The tooltip of a tab always shows the full path.

### Places and bookmarks

- **PAN-50** The locations dropdown of each panel (Option+F1 left, Option+F2
  right) must list the volumes with their free space, the cloud drives, the
  favourite folders and the file servers of the local network, then the
  remote locations turned on in Settings ([remote.md](remote.md)). It shows
  the volume, drive or remote location the panel is in. A cloud drive must
  be listed once, whatever links lead to it, named after its service, with
  the account only when the service has more than one. The lists of files
  show the names on disk, links included.
- **PAN-51** Picking a volume or cloud drive must return to the last folder
  visited on it.
- **PAN-52** Connect to Server must accept `smb://server/share`,
  `server/share` and `\\server\share`, let macOS ask for credentials and
  mount the share, then show it; anything else is refused. An SMB server of
  the local network must list its disk shares in a submenu, read without
  asking for a password, and picking one must mount and show it; when the
  server needs a login the submenu must say so and still offer Connect.
  An `http://` or `https://` address (also `webdav://`, `dav://`,
  `webdavs://`, `davs://`) must be mounted as a WebDAV volume, never opened
  in the browser; the address of a SharePoint library copied from the
  browser (`…/Forms/AllItems.aspx`, with its `id` or `RootFolder`) must be
  turned into that of the folder it shows. A mount that fails must say why,
  and for SharePoint Online point to the OneDrive sync. The field must
  offer the last ten addresses typed, the latest first, each once, and
  complete what is typed from them; Remove from List must take the one
  shown off the list, for good.
- **PAN-53** Bookmarks are one list shared by both panels: Cmd+D adds the
  active folder, Ctrl+D (or the star) shows the list, and they can be
  renamed, removed and reordered. The star is full when the folder shown is
  a bookmark.
- **PAN-54** A bookmark must be renamable from its menu: Rename "name"… for
  the bookmark of the folder shown, and, with Option held, for any
  bookmark of the menu. It asks for the name; an empty one gives back the
  name of the folder, Cancel leaves it as it was. The settings of the
  bookmarks rename too: Rename edits the name of the selected bookmark in
  its row, Return keeps it and Esc leaves it as it was.

### The Dock icon

- **PAN-60** The menu of the Dock icon must offer, while Bifora is behind
  other windows: what is going on (operations in the background, the
  repository of the active panel, port-forwards), new windows and tabs, the
  folder of the front Finder window, the last ten recent folders, bookmarks
  and places.
  A folder opens in the active panel, with Option in the other one. Folders
  dropped on the icon open in new tabs.

## Limits

- The columns other than name, extension, size and date stay empty inside
  an archive.
- The files a cloud service is told to always keep on the Mac are not told
  apart from the others on this Mac.
- A link has no mark of its own beyond the arrow of the system: a broken one
  looks like any other, and in archives and on remote locations, where icons
  follow the kind of item, links have no arrow.
- A new language applies at the next launch.

## Acceptance

Each case is given with its section of TESTING.md.

- Manual cases: 1 L-01 to L-04, 2 N-01 to N-18, 3 M-01 to M-07, 4 V-01 to
  V-13, 6 T-01 to T-10, 7 D-01 to D-08.
- PAN-18 and PAN-19: 4 V-11 to V-13 and the automated tests of cloud files.
- PAN-05: 4 V-10 (by hand only).
- PAN-27: 2 N-18 and the automated tests of linked folders.
- PAN-44 and PAN-50 on cloud drives: 7 D-04 and the automated tests of
  places; more than one account by those tests only.
- PAN-44 on a folder entered through a link, PAN-06: not covered.
- PAN-36: 12b Y-01 and Y-02; its rules (two seconds, capitals) by the
  automated tests of comparing folders.
- PAN-37: 12u (quick filter); PAN-26: 12v (recent folders); PAN-44, PAN-53
  and PAN-54: 13 (bookmarks); the right-click menus: 12t Right-click menus.
- Checked by hand only: PAN-03 and PAN-04 (1 L-02, L-04).

## In Bifora

The window and the two panes are `MainWindowController` and
`PaneController` (tabs, the locations dropdown); a list is a
`PanelViewController` with its views in `PanelViews.swift`. Folders are read
by `DirectoryLoader` and items are `FileItem` (BiforaCore); columns are
`FileColumns`; the state of cloud files is `CloudFiles` (BiforaCore, from the
`SF_DATALESS` flag) and its mark `CloudBadge`; links to folders are
`LinkedFolder` (BiforaCore); recent folders are `RecentFolders.swift`;
places and cloud drives `Places.swift`; bookmarks `Bookmarks.swift`; the
Dock menu `DockMenu.swift`.
