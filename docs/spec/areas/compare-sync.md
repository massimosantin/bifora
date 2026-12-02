# Folders compared and synchronised

## Purpose

Two folders of this Mac, usually those of the two panels, can be compared
down through their subfolders and made alike: what one lacks or holds in an
older version is copied from the other, and what is extra may go to the
Trash. The user sees every difference first, with what will be done to it,
and can change it row by row before anything is touched. Comparing the two
lists of the panels by marking their items, Compare Folders (Shift+F2), is
PAN-36 in [panels.md](panels.md).

## Concepts

- **Left folder**, **right folder**: the two folders compared, at first
  those of the left and right panel.
- **Row**: a file or folder found on one side only, or on both sides.
  Folders found on both sides have no row of their own: only what they hold
  does.
- **State** of a row: left only, right only, newer on the left, newer on the
  right, equal, different (no date to tell which is newer: same date,
  different size), a file facing a folder, or a folder that cannot be read.
- **Action** of a row: copy to the right (→), copy to the left (←), move to
  the Trash on one side (✕), or nothing (= when the two are equal, ≠ when
  they differ).
- **Direction**: Both ways, Left to right or Right to left; it sets the
  action each row starts with, its **proposed action**.
- **Source** and **destination**: in a one-way direction, the side the files
  come from and the side they go to.
- **Mirror**: a one-way direction with Delete from the destination what the
  source lacks, which makes the destination an exact copy of the source.

## Requirements

### Opening and comparing

- **SYNC-01** Tools → Synchronize Folders… (Option+Cmd+S) must open a window
  on the folders of the left and right panel (inside an archive, the folder
  that holds it) and compare them at once. The window is not modal: the
  panels stay usable while it is open. The command is dimmed while either
  panel is on a remote location. Opened again while a synchronization runs,
  the window only comes to the front.
- **SYNC-02** The two folders must be compared again with Compare, when a
  folder is typed and confirmed or swapped, and whenever an option changes. While comparing, the status line
  names the folder being read and Compare becomes Stop; Stop or Esc ends the
  comparison ("Comparison stopped"). Esc with nothing running closes the
  window.
- **SYNC-03** A folder that does not exist, the same folder on both sides,
  or a folder inside an archive must be refused with a message in the window
  ("The folder “…” does not exist.", "The left and the right folder are the
  same.", "Only folders can be synchronized, not archives."), and nothing is
  compared.
- **SYNC-04** The window must offer:
  - Left and Right, the two folders, editable, with a button that swaps
    them;
  - Subfolders (on at first): compare the whole trees; without it, only the
    files of the two folders themselves;
  - By content: files of the same size are read and compared byte by byte;
    two files with the same content are equal whatever their dates;
  - Ignore dates: only size (and content) count;
  - Ignore differences of exactly one hour: dates exactly one hour apart
    are equal, as on FAT disks after a change of daylight saving time;
    unavailable while Ignore dates is on;
  - Hidden Files: hidden files and folders are compared too; it starts as
    the panels show hidden files;
  - Files: only the files matching these patterns (`*` and `?`, several
    separated by `;`, as `*.jpg; *.png`) are compared; folders always are.
- **SYNC-05** Items must be matched by name whatever the Unicode form of
  their accents, and without regard to capitals on a volume that ignores
  them. Dates less than two seconds apart must count as equal. A symbolic
  link inside the folders must be compared as a link, by its target, and
  never followed; a folder to compare may itself be a link (PAN-27).

### Rows

- **SYNC-10** The list must hold one row per file or folder on one side only
  or on both sides, in the order of a tree: in each folder its subfolders
  first, then its files, each by name; a folder on one side only is followed
  by all it holds. Each row shows the name, the size and date on each side
  (`<DIR>` for a folder) and, in the middle, its action.
- **SYNC-11** The name of a row must be coloured by its state: blue where the
  left one is alone or newer, green for the right one, red when the two
  differ with nothing to tell which is newer or when a file faces a folder,
  grey when equal. A folder that cannot be read on one side must show it
  and take no action.
- **SYNC-12** The middle column must show the action: → copy to the right,
  ← copy to the left, ✕ move to the Trash with the side that goes struck
  through in red, = nothing because the two are equal, ≠ nothing although
  they differ.
- **SYNC-13** Show must hide or show the rows on the left only, on the right
  only, different, and equal; equal rows are hidden at first.
- **SYNC-14** The status line must count the rows on the left only, on the
  right only, different and equal, and sum up what synchronizing will do:
  the files and bytes copied each way and the items to delete (or that only
  folders are to be made), or "Nothing to synchronize".

### Direction and actions

- **SYNC-20** Both ways must propose to copy what is on one side only, or
  newer, to the other side. Rows that differ with the same date, and a file
  facing a folder, are left alone.
- **SYNC-21** Left to right (and, the other way round, Right to left) must
  propose to copy what is missing at the destination, older there, or
  different with the same date. What is newer at the destination, what only
  the destination has and a file facing a folder are left alone.
- **SYNC-22** Delete from the destination what the source lacks, available
  only in a one-way direction, must propose to move to the Trash what only
  the destination has, and to replace every item that differs, a newer one
  and a file facing a folder included.
- **SYNC-23** Changing the direction or that option must give every row its
  proposed action again.
- **SYNC-24** The user must be able to change the action of the selected
  rows (Cmd-click and Shift-click select several): → or > copy to the
  right, ← or < copy to the left, = no action, Backspace move to the Trash
  (only for rows on one side only; otherwise a beep), Space back to the
  proposed action. A click on the middle column must turn a row to the next
  action of →, ←, none. The right click must offer all of them, Delete on
  the Left and Delete on the Right included, Proposed Action and Show in
  Panels. An action a row cannot take (a copy from the side where it is
  missing, a deletion of nothing) is not given to it.
- **SYNC-25** An action given to a folder must go to everything it holds.
- **SYNC-26** Return or a double click on a row must show it in both panels:
  each panel goes to the folder of the row on its side (or the nearest one
  that exists), with the cursor on the file where it exists. Return must
  never start the synchronization.

### Synchronizing

- **SYNC-30** Synchronize… (the button, or Cmd+Return) must be available
  only when there is something to do and no comparison runs. It must show the summary (files and bytes to
  copy each way, items to move to the Trash on each side, and that files
  already at a destination are replaced) and ask before starting; the
  question is marked as destructive when something is to be deleted.
- **SYNC-31** Synchronizing must make the folders needed first, then copy,
  replacing what is at the destination without asking again (the choice was
  made row by row), then move to the Trash what is to be deleted. A folder
  copied or deleted with all it holds is one step; a folder only partly
  copied is made at the destination and its chosen items handled one by
  one. A file may replace a folder, and a folder a file, when that is the
  action chosen.
- **SYNC-32** Where an item cannot go to the Trash (a network share), it
  must not be deleted for good without asking (OPS-32).
- **SYNC-33** While it runs, a progress bar and the name of the item under
  way must show, Synchronize… becomes Stop, and the folders and options
  cannot be changed. Stop or Esc must stop it after the step under way. The
  window must not close meanwhile, and quitting Bifora must ask first
  (OPS-44).
- **SYNC-34** An error on an item must be asked about (Skip, Skip All,
  Cancel); at the end the items that failed are listed, with their reason,
  in a message.
- **SYNC-35** At the end the folders must be compared again and both panels
  read again. A synchronization stopped says "Synchronization stopped".

## Limits

- Only folders of this Mac can be compared and synchronized: not remote
  locations, nor archives.
- Copies replace what is at the destination without checking what changed
  there since the comparison; nothing is merged inside a file.
- There is no undo: deleted items are in the Trash, replaced files are
  gone.
- The options of the window are not kept across launches.

## Acceptance

- Section 12b, Comparing and synchronizing folders: Y-03 to Y-10 (Y-01 and
  Y-02 are for PAN-36).
- The automated tests of comparing and synchronizing folders: rows of each
  state, without subfolders, by content, dates ignored, two seconds and one
  hour apart, hidden files and patterns, symbolic links by target, names in
  either Unicode form and with other capitals, cancellation; the actions
  proposed for each direction and for a mirror, the actions a row allows, a
  whole folder as one step and a partial one made at the destination,
  copies both ways with deletions, a file replacing a folder.
- By requirement: SYNC-01: Y-03; SYNC-04, SYNC-05: Y-08 and the automated
  tests; SYNC-10 to SYNC-13: Y-03, Y-04; SYNC-20 to SYNC-22: Y-03, Y-04 and
  the automated tests; SYNC-24, SYNC-25: Y-05; SYNC-26: Y-09; SYNC-30,
  SYNC-31, SYNC-35: Y-06, Y-07; SYNC-33: Y-10.
- Not covered: SYNC-02, SYNC-03, SYNC-14, SYNC-23, SYNC-32, SYNC-34.
- Checked by hand only (never scripted): Y-07 (a mirror with deletions),
  Y-10 (stopping, closing, quitting), the keys and clicks of Y-05.

## In Bifora

The comparison is `DirectoryComparison` with `ComparisonOptions` and its
rows `ComparisonEntry`, which also give the proposed actions; the plan and
its execution are `SyncPlan` and `SyncOperation` (BiforaCore). The window
is `SyncWindowController` (`SyncWindow.swift`), opened by
`MainWindowController.synchronizeDirectories`. Compare Folders between the
panels is `PanelComparison` (BiforaCore) and
`MainWindowController.compareDirectories`.
