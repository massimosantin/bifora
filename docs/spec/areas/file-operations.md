# File operations

## Purpose

Copying, moving, renaming, making folders and deleting the targets of the
active panel, safely: nothing is overwritten or deleted without a question,
long operations show their progress, can be cancelled and can run in the
background. The same operations on remote locations are in
[remote.md](remote.md); packing and unpacking in `archives.md`.

## Concepts

- **Targets**, **active** and **inactive panel**: as in
  [panels.md](panels.md).
- **Destination**: where a copy or move goes; the folder of the inactive
  panel unless the user types another.
- **Clash**: an item of the same name already at the destination.
- **Operation**: one copy, move, pack or unpack started by the user, with
  its progress.

## Requirements

### Copy and move

- **OPS-01** F5 (copy) and F6 (move) must show what will be copied or moved
  and propose the folder of the inactive panel as the destination, which the
  user can edit before confirming with Return or the button.
- **OPS-02** The destination must be read as a folder to copy *into* when it
  ends with `/`, names an existing folder, or more than one item is copied;
  otherwise, with one item, as its new full name (F6 with a new name
  renames, or moves and renames). Relative paths are taken from the active
  panel's folder; `~` is the home folder.
- **OPS-03** A folder must never be copied or moved into itself, nor a file
  onto itself, even through a symbolic link or with other capitals: the
  operation is refused with a message and nothing is lost.
- **OPS-04** Folders must be copied with everything they hold. A copy must
  keep contents, permissions, the dates of files and folders, extended
  attributes and flags. On the same volume, a file system that can clone
  files (APFS) must clone them.
- **OPS-05** A move on the same volume must be a rename. Across volumes it
  must copy, then remove from the source only what was copied; what cannot
  be removed stays, with an error each.
- **OPS-06** When the operation ends, both panels must show the result and
  the marks of the source panel must be cleared.

### Clashes and errors

- **OPS-10** Before replacing an item, the user must be asked, with the name,
  size and date of both: Overwrite, Overwrite All, Skip, Skip All or Cancel.
  Each does what it says; the "All" answers hold for the rest of the
  operation.
- **OPS-11** An item that cannot be copied (a socket, a device, an error
  while reading or writing) must be reported with Skip, Skip All or Cancel;
  the operation goes on with the next item unless cancelled.
- **OPS-12** A destination that fills up must stop the file being written
  with "No space left on device" and the same choices; no truncated file may
  stay behind.
- **OPS-13** A destination that goes away (a network share) must give an
  error instead of retrying for ever; what was already copied stays.

### Rename and new folder

- **OPS-20** Shift+F6 must ask for the new name of the item under the cursor
  with only the base name selected; a name cannot contain `/`; changing only
  the capitals must work.
- **OPS-21** F7 must ask for a name and make the folder; a path such as
  `a/b/c` makes the intermediate folders too, and the cursor goes to the
  first one.
- **OPS-22** Shift+F4 must make an empty file and open it in the user's
  editor.
- **OPS-23** A press of the mouse button on a row, held still for less
  than a second, must open the name of the item in a field over the row,
  with only the base name selected (OPS-20). Return must rename it; Esc or
  a click elsewhere must leave it as it was. Moving the mouse before the
  delay must drag as usual, and releasing it must be a plain click. Not on
  `..`, in an archive or in a history; on a remote location as REM-24.

### Deleting

- **OPS-30** F8 (and Forward Delete, Cmd+Backspace) must move the targets to
  the Trash after a confirmation that lists them.
- **OPS-31** Shift+F8 must delete the targets for good, after a confirmation
  that says it cannot be undone.
- **OPS-32** On a volume with no Trash, an item that cannot go to the Trash
  must not be deleted without a second question: Skip (the default), Delete,
  Delete All or Cancel.

### Progress and the background

- **OPS-40** An operation that lasts more than a moment must show a progress
  sheet with the item being handled and a Cancel button that stops it.
- **OPS-41** Copy, move, pack and unpack must be able to run in the
  background: started with In Background or Option+Return in their dialog,
  or sent there from the progress sheet. The window must stay usable and a
  new operation can start.
- **OPS-42** The Operations in Progress panel (Option+Cmd+O) must list each
  operation running in the background with its destination, its progress and
  a Stop button; it appears when one starts and goes away after the last
  one. The Dock icon must show how many are running, and the Dock menu list
  them.
- **OPS-43** An operation stopped must clean up what it left half done (a
  partial archive).
- **OPS-44** Quitting while operations run must ask first: Cancel keeps the
  app open; Stop and Quit stops them, and what they already did stays done.
- **OPS-45** A clash or an error of an operation in the background must still
  be asked, in a dialog over the window, while the operation waits.

### Clipboard and drag and drop

- **OPS-50** Cmd+C must put the targets on the clipboard as files, which the
  Finder can paste; Cmd+V must copy files from the clipboard into the active
  panel.
- **OPS-51** Copy Path (Option+Cmd+C) must put the full paths of the targets
  on the clipboard, one per line.
- **OPS-52** Dragging items from one panel to the other must copy them (with
  Command, move them) into the location shown, or into the folder row they
  are dropped on, which lights up alone. A drag that starts on a marked
  item must carry all the marked items, each as an item of its own, so that
  the picture under the pointer shows how many they are; a drag that starts
  on an item that is not marked must carry that item alone, and leave the
  marks as they are. Items dragged in from the Finder are copied; items
  dragged out are accepted by the Finder and by other apps, all of them.
- **OPS-53** A drop of a folder onto itself, of an item into the folder it is
  already in, or into an archive or a list of results must be refused: no
  highlight, nothing happens.

### Other operations

- **OPS-60** Make Symbolic Link (Ctrl+Shift+F5) must make, in the folder of
  the inactive panel, a link to the item under the cursor.
- **OPS-61** Show in Finder (Shift+Cmd+R) must select the item in a Finder
  window.

## Limits

- Operations cannot be undone; the Trash is the way back.
- Copies do not check free space first. Sockets and devices are not copied
  (an error each); hard links are copied as separate files.
- Operations in the background are not coordinated with each other: two
  writing the same files get in each other's way. Their questions hold the
  whole app until answered. Rename, new folder, trash and delete start in
  the window.

## Acceptance

Each case is given with its section of TESTING.md.

- Manual cases: 5 F-01 to F-22, 10b BG-01 to BG-09, 11 DD-01 to DD-06.
- The automated tests of file operations and transfer plans in BiforaCore
  (copy, move, clashes, errors, full disks, a folder into itself).
- Checked by hand only: OPS-30 and OPS-31 (5 F-08, F-09), OPS-50 (5 F-15).

## In Bifora

Copies, moves and deletions are `FileOperation` and `TransferPlan`
(BiforaCore); the dialogs and the sheets are in `MainWindowController` and
`Dialogs.swift`; operations in the background and their panel in
`Operations.swift`; drag and drop in `PanelViewController`; the long press,
the drag of the marked items (a dragging session of its own, since the table
drags only the row under the mouse) and the field that renames in place are
`FileTableView` and `InPlaceEditor` in `PanelViews.swift`.
