# Disk space and utilities

## Purpose

Small tools that act on the files of the active panel without being copies
or moves: seeing where disk space goes and giving back what build tools can
make again, computing and checking checksums, setting the executable bit,
renaming many files at once, and changing dates, permissions, owner, group
and Finder tags. Folder sizes in the panel are PAN-34 in
[panels.md](panels.md); Make Symbolic Link is OPS-60 in
[file-operations.md](file-operations.md).

## Concepts

- **Targets**: as in [panels.md](panels.md): the marked items of the active
  panel or, when none is marked, the item under the cursor.
- **Size on disk**: what a file takes on the volume (the blocks it uses),
  not its length, so that a folder of many small files counts for what it
  really costs.
- **Build folder**: a folder that a build tool or a package manager makes
  again by itself (`node_modules`, `.build`, `target`…), recognised only next
  to the file of its project.
- **Checksum file**: a file listing checksums of other files, as `shasum`
  and the BSD tools write them (`SHA256SUMS`, `name.sha256`…).
- **Mask**: the pattern a new name is built from in Multi-Rename, made of
  text and **placeholders** in square brackets that stand for parts of the
  old name.

## Requirements

### Disk space

- **UTL-01** View → Calculate Folder Sizes (Option+Cmd+Return) must measure
  every folder of the panel, as PAN-34 does for one: each folder shows its
  size as soon as it is measured; at the end, a list sorted by size is in
  order and the status line gives the number and total size of the folders.
- **UTL-02** Tools → What Takes Space… must read the folder of the active
  panel once, all the way down, saying how many folders it has read while it
  reads, and then show what the folder holds, largest first, with the size
  on disk of each item and a bar of its share. Links inside it must not be
  followed and other volumes must not be entered; the folder itself may be
  a link, even to another volume (PAN-27).
- **UTL-03** In that window Return or a double click must go into a folder,
  and Backspace or the arrow at the top come back up with the selection on
  the folder left, without reading the disk again.
- **UTL-04** Show in Panel must take the active panel to the item chosen.
  Move to Trash must ask first, naming the item and the space it frees, then
  move it to the Trash; the sizes of every folder above it must shrink
  accordingly.
- **UTL-05** The commands of this area need files on this Mac: they must be
  dimmed while the active panel is on a remote location
  ([remote.md](remote.md), REM-25). Checksums, Make Executable or Not,
  Multi-Rename and Change Attributes must also be dimmed inside an archive
  and in a history.

### Build folders

- **UTL-10** Tools → Clean Up Build Folders… must look, under the folder of
  the active panel, for build folders, each counted only next to the file of
  its project:

  | Folder | Next to | Tool |
  |---|---|---|
  | `node_modules`, `.next`, `.nuxt`, `.turbo`, `.parcel-cache` | `package.json` | Node.js |
  | `.build` | `Package.swift` | Swift Package Manager |
  | `target` | `Cargo.toml` or `pom.xml` | Cargo, Maven |
  | `bin`, `obj` | a `.csproj`, `.fsproj` or `.vbproj` | .NET |
  | `build`, `.gradle` | `build.gradle` or `settings.gradle` (also `.kts`) | Gradle |
  | `build`, `.dart_tool` | `pubspec.yaml` | Flutter, Dart |
  | `__pycache__` | `.py` files | Python |
  | `.venv`, `venv` | `pyvenv.cfg` inside it | Python |
  | `Pods` | `Podfile` | CocoaPods |
  | `DerivedData` | an `.xcodeproj` or `.xcworkspace` | Xcode |

  A folder with one of these names elsewhere must be left alone.
- **UTL-11** The search must not look inside a build folder found, nor
  inside `.git`; it must not follow the links it finds nor enter other
  volumes.
- **UTL-12** The list must show for each folder its project, its name, the
  tool, its size on disk and the date it was last changed, largest first,
  all ticked; the status line gives the number and total size of the
  folders and of those ticked. A folder in which Git keeps files must be
  shown dimmed, must not be tickable, and must say why.
- **UTL-13** Xcode's DerivedData too must add the folders of
  `~/Library/Developer/Xcode/DerivedData`, one per project, named after the
  project. The choice is kept across launches.
- **UTL-14** Move to Trash must ask first, with the number of folders and the
  space they free, then move the ticked folders to the Trash; they leave the
  list and the totals follow. Show in Panel takes the active panel to the
  folder chosen.

### Checksums

- **UTL-20** Tools → Checksums… (also in the right-click menu of a file) must
  compute, for the files among the targets (folders are left out), their
  MD5, SHA-1, SHA-256 and SHA-512, with progress while it computes; SHA-256
  is shown first and a menu at the top chooses which one is shown.
  Closing the window stops the work.
- **UTL-21** A value pasted into Compare with must be compared with each
  file, whatever its capitals and spaces: the file that matches is marked in
  green, the others as different in red, and the status line says how many
  match.
- **UTL-22** Copy and Save… must write the checksums shown as `shasum` does
  (`hash  name`, one per line); Save proposes `<ALGORITHM>SUMS` (such as
  `SHA256SUMS`), or `name.<algorithm>` (such as `name.sha256`) for one file.
- **UTL-23** Checksums on a single checksum file (named with the extension
  of an algorithm, or with `sums` in its name, or starting with `checksum`)
  must instead check every file it lists, in its folder: each one matches,
  differs or is missing or unreadable, and the status line counts them, in
  red when not all match. The GNU form (`hash  name`, `hash *name`) and the
  BSD form (`SHA256 (name) = hash`) must both be read; comments and lines
  that are neither are ignored.

### The executable bit

- **UTL-30** Tools → Make Executable or Not must, for the files among the
  targets (folders are left out), add the executable bit wherever reading is
  allowed (owner, group, others), or take every executable bit away when all
  of them already are executable. The other bits must stay as they were; the
  status line says which was done and to how many files.

### Multi-Rename

- **UTL-40** File → Multi-Rename… (Ctrl+M) must open a sheet with the marked
  items of the active panel, or with every item of the list when none is
  marked (`..` never). In a list of search results, each file is renamed in
  its own folder.
- **UTL-41** The new name must be built from a mask for the name and one for
  the extension, where the placeholders stand for:

  | Placeholder | Stands for |
  |---|---|
  | `[N]` | the name, without the extension |
  | `[N3]`, `[N1-3]`, `[N4-]` | letter 3 of the name; letters 1 to 3; from the fourth on |
  | `[E]` | the extension |
  | `[C]` | the counter |
  | `[P]` | the name of the folder the file is in |
  | `[Y]`, `[M]`, `[D]` | year, month and day the file was modified |
  | `[h]`, `[m]`, `[s]` | hour, minutes and seconds it was modified |

  An unknown or unclosed placeholder must be left as written. The
  Placeholders menu inserts one where the cursor is.
- **UTL-42** The counter must have a start, a step and a number of digits;
  negative values are allowed.
- **UTL-43** Find and Replace with must change a text in every new name, with
  or without regard to capitals, or as a regular expression where `$1` in the
  replacement stands for the first group. A regular expression that is not
  valid must be said in the status line, and the names made without the
  replacement.
- **UTL-44** Letters must set the capitals of the new names: as they are,
  all small, ALL CAPITALS, First letter capital, Capitals For Each Word.
- **UTL-45** The list must show every old name and its new name as the user
  types, unchanged names in grey. A new name must be shown in red, with the
  reason, when another file of the same folder would get it, when a file not
  being renamed already has it, or when no file can have it (empty, `.`,
  `..`, or with `/`). Rename stays dimmed while there is any such conflict
  or nothing changes; the status line counts the files, those that change
  and the conflicts.
- **UTL-46** Rename must give every file its new name, including names
  swapped between files and changes of capitals only; a file that cannot be
  renamed keeps its old name and is counted in the status line. The panel
  follows.
- **UTL-47** After renaming, Undo Renaming must give back the old names and
  close the sheet. Esc closes the sheet without renaming.

### Change attributes

- **UTL-50** Tools → Change Attributes… (Cmd+I, also in the right-click menu
  of a file) must open a sheet for the targets.
- **UTL-51** The modification and the creation date must each have a
  checkbox, unticked when the sheet opens; only a ticked date is written.
  Now must tick both and set them to the present moment.
- **UTL-52** The permissions must be a grid of read, write and execute for
  owner, group and others, with the octal value beside it. A bit that
  differs between the targets must show a dash (and `?` in the octal value)
  and be left alone on each file unless the user clicks it; a click on it
  sets it.
- **UTL-53** Owner and group must be chosen from the users of this Mac (with
  root, without the accounts of system services) and its groups. When the
  targets differ, Different: each stays as it is must be shown and leave
  them alone.
- **UTL-54** Giving the targets to a group the user belongs to must need no
  password. Giving them to another user, or to a group the user is not in,
  must apply the rest first, then ask for an administrator's password in
  the system's own dialog (Bifora never sees it); cancelled, the owner and
  group stay as they were and the sheet says so ("Owner and group not
  changed: cancelled").
- **UTL-55** The Finder tags shared by all targets must be shown and can be
  added and removed by name; tags only some targets have must be listed
  apart and kept.
- **UTL-56** With folders among the targets, What the folders hold too must
  be offered: it carries every change to everything inside them, without
  following links.
- **UTL-57** Only what the user touched must be written; the rest stays as it
  was on each file. An error must be shown in the sheet, which stays open.

## Limits

- What Takes Space reads the folder once: changes made elsewhere while it is
  open are not shown, only what it moves to the Trash itself.
- Every command of this area works on the files of this Mac only (UTL-05):
  copy the files here first.
- Make Executable or Not leaves folders alone.
- Undo Renaming exists only while the Multi-Rename sheet is open.
- Clean Up Build Folders finds Xcode's DerivedData only in its default
  place.

## Acceptance

- UTL-01 to UTL-04, UTL-10 to UTL-14: 12n DS-01 to DS-07; the automated
  tests of disk space.
- UTL-20 to UTL-23, UTL-30: 12i CK-01 to CK-04; the automated tests of
  checksums and utilities. Make Symbolic Link: 12i CK-05 (OPS-60).
- UTL-40 to UTL-47: 12g MR-01 to MR-06; the automated tests of multi-rename.
- UTL-50 to UTL-57: 12x AT-01 to AT-08; the automated tests of attributes.
- The right-click items Checksums and Calculate Size: 12t (right-click
  menus) RM-01.
- Not covered: UTL-05; UTL-20's progress and stop in the window (only in the
  automated tests).

## In Bifora

The windows of disk space are `DiskUsageWindowController` and
`CleanupWindowController` in `SpaceWindows.swift`; sizes on disk and build
folders are `DiskUsage`, `DiskUsageTree` and `BuildFolders` in
`DiskUsage.swift` (BiforaCore). Checksums are `ChecksumWindowController`
(`ChecksumWindow.swift`) over `Checksum`, `ChecksumFile` and
`FileUtilities` (`Checksums.swift`, which also sets the executable bits).
Multi-Rename is `MultiRenameController` (`MultiRenameWindow.swift`) over
`MultiRename` (`MultiRename.swift`); Change Attributes is
`AttributesSheetController` (`AttributesSheet.swift`) over `FileAttributes`
(`Attributes.swift`). The commands are methods of `MainWindowController`
(`multiRename`, `showChecksums`, `toggleExecutable`, `showDiskUsage`,
`cleanUpBuildFolders`) and the Tools menu is in `MainMenu.swift`.
