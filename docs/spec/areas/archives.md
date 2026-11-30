# Archives

## Purpose

An archive is shown and handled like a folder: the user walks into it,
takes files out of it, puts files in and deletes them, with the same keys
as anywhere else (constitution, principle 2). This area also covers making
new archives, unpacking whole ones, and zips protected by a password. How
items are copied, moved and asked about in general is in
[file-operations.md](file-operations.md); an archive on a server or in a
container is reached as in [remote.md](remote.md).

## Concepts

- **Archive**: a file of one of the formats of ARC-01, recognised by the
  end of its name, whatever the capitals.
- **Member**: a file or folder stored in an archive, with its path inside
  it.
- **Archive panel**: a panel whose location is a folder inside an archive;
  its address runs through the archive as if it were a folder
  (`…/Photos.zip/Photos`).
- **Editable archive**: an archive whose members Bifora can add, replace
  and remove (ARC-30). Any other archive can only be read.
- **Protected zip**: a zip whose members are encrypted with a password;
  the names of its members can be read without it.
- **Targets**, **active** and **inactive panel**: as in
  [panels.md](panels.md).

## Requirements

### Formats

- **ARC-01** Bifora must open and extract these formats: zip (`.zip`,
  `.jar`), tar (`.tar`), tar with gzip (`.tar.gz`, `.tgz`), with bzip2
  (`.tar.bz2`, `.tbz`, `.tbz2`), with xz (`.tar.xz`, `.txz`), with zstd
  (`.tar.zst`), 7-Zip (`.7z`), RAR (`.rar`) and cpio (`.cpio`). It must be
  able to create `.zip`, `.tar`, `.tar.gz`, `.tgz`, `.tar.bz2`, `.tbz`,
  `.tar.xz`, `.txz` and `.7z`.
- **ARC-02** Archives must be read and written with what macOS provides,
  with nothing else to install.
- **ARC-03** Open as Archive (Shift+Cmd+Down, or Ctrl+Page Down as in
  Total Commander) must try any file as an archive, whatever its name, so
  that archives under another name (`.pak`, `.docx`, `.epub`, `.apk`…) can
  be entered; on a server, container or pod too, through a copy (REM-20).
  The menu item must read Open as Archive with the cursor on a file, and
  Show Package Contents on a package or folder. A file that is not an
  archive must leave the panel where it was, with a message saying it is
  not in a format Bifora can read. An archive opened this way is changed
  only if its name is one Bifora can write (ARC-01).

### Browsing an archive

- **ARC-10** Return (or a double click) on an archive must enter it
  (PAN-21); `..` at its top level must go back to the folder that holds it,
  with the cursor on the archive. Inside, the user moves as in folders:
  Backspace, back and forward, tabs, sorting, marking.
- **ARC-11** An archive panel must list the members of the folder shown
  with their names, sizes and dates. A folder that the archive names only
  through the files in it must still appear. Hidden members follow Show
  Hidden Files. A member whose path would lead out of the archive (`..`)
  must not be shown.
- **ARC-12** An archive must be read once and its listing remembered until
  the file changes (its date or size), so that moving between its folders
  does not read it again.
- **ARC-13** Return on an archive inside an archive must enter it in turn.
- **ARC-14** Return on a file inside an archive must take a copy of it out
  to a temporary place and open it in its application. F3 must preview it
  from such a copy, in Quick Look or in Bifora's viewer
  ([viewer.md](viewer.md)); the title of the viewer shows its path inside
  the archive. A copy is taken once for each version of the archive.
- **ARC-15** An archive that cannot be read (damaged, not really an
  archive, or encrypted in a format other than zip) must be refused with a
  message that says so; the panel stays where it was.
- **ARC-16** A tab left inside an archive must reopen inside it at the next
  launch.
- **ARC-17** An archive of a remote location is entered from a copy on this
  Mac, as REM-20 says; the header shows the archive's address on the
  server, and the copy is deleted when the panel leaves it. Such a copy can
  only be read (ARC-30).

### Extracting

- **ARC-20** Inside an archive, F5 (or Option+F9) must extract the targets
  to a destination proposed as the inactive panel's folder and editable as
  for a copy (OPS-01, OPS-02), keeping their folders. Items already at the
  destination must be asked about as for a copy (OPS-10).
- **ARC-21** Outside an archive, Option+F9 (File → Archive → Unpack…, also
  in the right-click menu of an archive) must unpack the marked archives,
  or the one under the cursor, into a folder proposed as the inactive
  panel's and editable (a relative path is taken from the active panel's
  folder, `~` is the home folder). The contents go straight into that
  folder. With a folder among the targets, or a target that is not an
  archive, nothing happens but a beep.
- **ARC-22** Several archives must be unpacked one after the other,
  stopping at the first that fails or is cancelled.
- **ARC-23** A destination inside an archive that cannot be changed must be
  refused with a message, before anything is extracted.
- **ARC-24** Extracting is an operation (OPS-40): it shows its progress, can
  be cancelled, and can be sent to the background (Option+Return in the
  dialog, OPS-41). A failure or a cancel while the archive is being read
  must leave nothing of it at the destination.

### Changing what an archive holds

- **ARC-30** The editable archives must be those of a format Bifora can
  create (ARC-01) that are files of this Mac. An archive in a format that
  can only be read (`.rar`, `.cpio`, `.tar.zst`, `.jar`, `.tbz2`), an
  archive opened inside another archive, and the copy of an archive of a
  remote location can only be read.
- **ARC-31** With an editable archive open in the inactive panel, F5 must
  copy the targets into the folder of the archive shown there, proposed as
  the destination; F6 must move them there, deleting the originals only
  once the archive has been written. Cmd+V into an archive panel, and
  dropping items onto it, must add them in the same way.
- **ARC-32** When members of the same names are already in the archive,
  Bifora must ask once, before changing anything, naming them (the first
  ten); confirming replaces them, so that each name is in the archive once.
  Cancelling leaves the archive as it was.
- **ARC-33** Inside an editable archive, F8 (also Shift+F8, Forward Delete
  and Cmd+Backspace) must delete the targets, folders with everything in
  them, after a confirmation that says that archives have no Trash and that
  the deletion cannot be undone.
- **ARC-34** Inside an editable archive, F6 must move the targets out: they
  are extracted as with F5 (ARC-20), then removed from the archive. Those
  skipped over a clash, or that failed, must stay in the archive.
- **ARC-35** A change must rewrite the whole archive in its own format and
  replace the archive only when the new one is complete: a failure or a
  cancel must leave the archive as it was and nothing else behind. An
  archive whose members are all deleted stays as an empty archive.
- **ARC-36** A protected zip must stay protected, with the same password,
  after a change; its password is asked when not yet known (ARC-51).
- **ARC-37** Inside an archive, the menu items of rename, new folder, new
  file, F4, Change Attributes, Multi-Rename, checksums, links, the
  executable bit, Copy as Context and packing must be dimmed, and so must
  move and delete inside an archive that can only be read. Rename (Shift+F6),
  new folder (F7) and Pack (Option+F5) typed inside any archive, and F5 or F6 into, F6 and F8
  inside, or Cmd+V into an archive that can only be read, must be refused
  with the message "This archive can only be read…", which names the
  archives that can be changed and says to unpack, change and pack again.
  Cmd+C inside an archive does nothing.

### Packing

- **ARC-40** Option+F5 (File → Archive → Pack…, also in the right-click
  menu) must pack the targets into a new archive. The dialog proposes the
  inactive panel's folder and a name: for one file, its name without its
  extension; for one folder, its whole name (`Nuwa.Lindale.App` gives
  `Nuwa.Lindale.App.zip`); for several items, the name of the folder shown;
  followed by `.zip`.
- **ARC-41** The extension typed must choose the format, among those that
  can be created (ARC-01); any other must be refused with a message that
  lists them. A destination ending with `/`, or naming an existing folder,
  must keep the proposed name inside it; a relative path is taken from the
  active panel's folder, `~` is the home folder, and missing folders are
  made.
- **ARC-42** An archive that already exists must be replaced only after a
  question. The new archive must be written under a temporary name and put
  in place only when complete, so that a cancel or a failure leaves nothing
  half-written and the old archive untouched.
- **ARC-43** Paths inside the new archive must be relative to the folder
  shown; packing from a list of search results keeps each file's folders
  ([search.md](search.md)). The Finder's `.DS_Store` files and the
  extended metadata of macOS must be left out.
- **ARC-44** Before packing or adding to an archive files that may hold
  secrets, Bifora must name them and ask, when that warning is on
  (constitution, principle 11; `agents.md`).
- **ARC-45** Packing is an operation (OPS-40, OPS-41): Return starts it in
  the window, Option+Return in the background. When it ends, a panel
  showing the destination folder shows the new archive, with its cursor on
  it.
- **ARC-46** Pack and Unpack must be dimmed in a Git history, and on a
  remote location (REM-25).

### Archives protected by a password

- **ARC-50** A protected zip must open like any other: the names, sizes and
  dates of its members are listed without the password.
- **ARC-51** The first time a member has to come out (F5, F6, Option+F9,
  Return, F3, Quick Look, Bifora's viewer, Compare Files, or a change of the
  archive), Bifora must ask for the password in a field that hides it; a
  wrong one must be asked for again, saying it is not the right one.
- **ARC-52** The password must be kept for that archive until Bifora quits,
  only in memory, and written nowhere (constitution, principle 5).
- **ARC-53** When the password is not given, nothing must be extracted and
  no file half-made, or full of zeros, left behind. The Quick Look preview
  of a member then stays empty and does not ask again by itself.
- **ARC-54** An archive that is not a protected zip must never ask for a
  password nor wait for one.
- **ARC-55** File → Archive → Pack with Password… (also in the right-click
  menu) must pack as ARC-40 does, into a `.zip` only (another extension is
  refused with a message), after asking for the password twice in hidden
  fields and again when the two differ. The members must be encrypted with
  AES-256; their names stay readable, as in every zip. Bifora must not keep
  the password.

## Limits

- Changing an archive unpacks and packs it whole: a large archive takes the
  time, and the free space next to it, of doing both.
- Members cannot be renamed and folders cannot be made inside an archive.
- Only zips can be protected; encrypted 7z and RAR archives cannot be read.
  A protected zip made by Bifora (AES-256) does not open in the Finder's
  Archive Utility, but does in 7-Zip, Keka and The Unarchiver.
- The password of a protected zip is passed to the system's archive tool on
  its command line: while it runs, another user of the same Mac could read
  it in the list of processes.
- The first opening of a very large archive reads its whole index and holds
  the window meanwhile.
- The columns other than name, extension, size and date stay empty inside an
  archive.
- Members cannot be dragged out of an archive, and changes made to a file
  opened from an archive stay in its temporary copy.

## Acceptance

- Manual cases of section 10 (Archives) of TESTING.md, whose IDs A-06 to
  A-10 are used twice there:
  - ARC-10: A-01, A-02; ARC-13: the second A-09; ARC-14: the second A-08;
    ARC-03: the second A-10; ARC-15: A-11, A-12; ARC-16: A-13; ARC-17: the
    first A-10.
  - ARC-20: A-03; ARC-21: A-04.
  - ARC-31, ARC-32: the first A-07; ARC-33, ARC-34: the first A-08; ARC-37:
    the first A-09.
  - ARC-40, ARC-41: A-05, the first A-06; ARC-42: the second A-06.
  - ARC-50 to ARC-55: A-14 to A-17.
  - The right-click menu with Pack and Unpack: R-01 (12t).
- Automated tests: Archives in TESTING.md (recognising archives, listings,
  folders left out by the archive, create, list and extract for zip, tar,
  tar.gz and 7z with awkward names, cache refresh, failures and
  cancellation, protected zips, members added, replaced and removed, the
  archive unchanged after a failure or a cancel, read-only formats refused).
- Not covered by a case: ARC-02, ARC-22, ARC-23, ARC-24 (the cancel), the
  `.DS_Store` files of ARC-43, ARC-44 (see `agents.md`), ARC-45 in the
  background, ARC-46. The second A-07 of section 10 still expects F6, F8 and
  Cmd+V to be refused in every archive: it predates ARC-31 to ARC-34.

## In Bifora

Archives are read and written through the system's `tar` (libarchive) by
`Archive`, `ArchiveListing` and `ArchiveJob` in `Archive.swift`
(BiforaCore); changing an archive is `ArchiveEdit` in `ArchiveEdit.swift`.
Packing, unpacking, extracting, copying into an archive, deleting in it and
the check of what can be changed (`checkEditable`) are in
`MainWindowController.swift`; the passwords typed are kept by
`ArchivePasswords` in `MainWindowController+Remote.swift`, and asked by
`Prompt.password` in `Dialogs.swift`. Entering archives, and the copy of a
server's archive, are in `PanelViewController.swift`. The tests are
`ArchiveTests.swift` and `ArchiveEditTests.swift`.
