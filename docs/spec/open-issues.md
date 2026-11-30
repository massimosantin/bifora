# Open issues

Differences found while writing the specification, between what it
requires and what the manual, TESTING.md or the code say. Each is removed
from here once put right. The requirements follow the code unless the code
is the one that is wrong (section 1).

## 1. The code breaks a principle or a requirement

- **Staging from the Git Status window skips the secrets question.** Stage
  in its right-click menu stages at once, without naming files that may hold
  secrets (constitution, principle 11; AGT-11, GIT-32). Stage and Stage All
  of the Git menu do ask.
- **Run and Run in Terminal are not dimmed on a server that offers only
  SFTP.** The validation of the menus has two cases for them and the second,
  which would dim them, is never reached (TRM-08). Nothing runs
  there anyway.
- **Your own commands run In Background may outlive Bifora.** Quitting
  stops the command of the output pane, not those (constitution, principle
  6). Not confirmed by running it.
- **Classic Blue has the same colours in light and dark**, while the manual,
  the README and CHANGELOG 0.6.0 say each ready-made theme has both. High
  Contrast has no rules for the colours of names. Either the themes or the
  text should change (LOOK).

## 2. The manual is out of date or says less than the app does

- Archives: the troubleshooting table still says archives are read-only;
  moving files into an archive deletes the originals for good once it is
  written, which is not said; `.tbz2` and the copy of an archive taken from
  a server can only be read, and are not listed (ARC).
- Command line: section 9, "On a server or in a container", leaves out
  Kubernetes pods (`kubectl exec`) and the dimmed line on ConfigMaps and
  Secrets; the keypad marking keys always go to the list, also with text on
  the line; Settings → Terminal calls its popup "External terminal" and has
  the Command line choice (TRM).
- Git: the submenu is Remotes, not Remote; outside a repository Create
  Repository and Clone Repository stay available; the Status window lists
  conflicts first; with several remotes Bifora pushes to `origin` when
  there is one; Settings → Git off dims the Git commands too (GIT).
- Agents: `get_state` also reports `git history` and the scheme of a remote
  place (`sftp`, `docker`, `k8s`, `k8scfg`); `show_path` opens remote
  addresses and shows hidden files when the item is hidden; Copy as Context
  also offers Include Them Anyway and Cancel (AGT).
- Viewer: in Hex and in large files Cmd+F asks in a dialog, Shift+Cmd+G
  only beeps and Cmd+L asks for an offset; the quick view colours text up
  to 512 KB; more editors are known than listed; JSON over 16 MB is not
  laid out; Formatted turns Follow off; Compare Files can swap its sides
  (VIEW).
- Search: Show in Panel of Search in Files takes the panel to the file,
  it does not list the files found; sizes in Find Files count 1 KB as 1,000
  bytes (FIND).
- Synchronize Folders: one way also copies files of the same date that
  differ; Esc closes the window when nothing runs; the window can say a
  folder cannot be read; which action Return takes in the list (SYNC).
- Project commands: more project files are read than the table lists
  (`deno.jsonc`, `GNUmakefile`, `Justfile`, `.fsproj`, `.slnx`…), one run per
  executable of a Swift package, one item per .NET project (CMD).
- Menus: Help → Bifora Manual opens the PDF in the default PDF app; the
  right-click menu of an F-key also lists the combinations with Command;
  Multi-Rename's Undo also closes the sheet, and Find has a case option;
  `bifora` also accepts `docker://`, `-h`, `-v`, `--left=`, `--right=` and
  `--`; Settings has eleven sections, Containers included (APP, UTL).
- Releases: README step 3 attaches only the zip, while the release script
  also attaches the manuals; the manual does not cover the first launch
  being blocked (UPD).

## 3. TESTING.md

- **Case IDs repeat across sections** (A, B, C, D, F, G, J, K, L, M, P, R,
  S, T, U, V, W; two sections are numbered 12t). The specification cites
  each case with its section; giving every section its own prefix would
  remove the ambiguity.
- The second A-07 of section 10 expects F6, F8 and Cmd+V to be refused in
  every archive: since 0.6.8 they work in archives Bifora can change.
- 17 G-15 says every item of the Git menu is dimmed outside a repository;
  G-50 and the app keep Create and Clone available. G-58 puts staged files
  first; the app puts conflicts first. 14 E-00 calls a page "Files"; it is
  "File". 12t R-01 leaves Resolve Conflict out of the Git submenu.
- 12t T-02 expects ` cd -- '<folder>'`; the shell receives the line cleared
  and ` builtin cd -- '<folder>'`.
- 12l F-12 holds only in the command output mode; no case covers the
  built-in terminal on a server.
- 16 R-05 expects a second operation to be refused with a beep, against
  operations running side by side in the background (OPS-41).
- The tests of a line run with `sh` on a server have no row among the
  automated tests.

## 4. Minor

- Comments in the code place What Takes Space, Clean Up Build Folders and
  Search in Files under Commands, and Make Symbolic Link and Make Executable
  under File: the menu bar has them in Tools.
