# Finding: Find Files, Search in Files, Go to File

## Purpose

Three searches find what the panels do not show at a glance: Find Files
looks for files by name, content, size and date, with Bifora's own search
or with Spotlight; Search in Files finds the lines that hold a text, as
`grep` does; Go to File reaches any file of a project from a few letters of
its name. The results lead back to the panels, where the usual keys work on
them. The quick filter, which narrows the list of one panel as the user
types, is specified as PAN-37 in [panels.md](panels.md) and is not repeated
here.

## Concepts

- **Find Files window**: the window of Find Files, with its form and its
  list of results. There is one, and it is not modal.
- **Engine**: what Find Files searches with: Bifora's own search, which
  reads the folder, or **Spotlight**, which asks the index macOS keeps, in
  the folder or on the whole Mac.
- **Name pattern**: one or more names separated by `;`, each with `*` and
  `?` as wildcards; a part without wildcards matches anywhere in the name
  (`rel` finds `report-final.txt`). Capitals are ignored, and `*.*` matches
  every name.
- **Results list**: the files found by Find Files shown as the list of a
  panel's tab.
- **Search in Files window**: the window of Search in Files, with its form
  and its matches grouped by file. There is one, and it is not modal.
- **Go to File box**: the box of Go to File, over the main window.
- **Ignored files**: the files `git` ignores in a repository; outside one,
  hidden files and the folders of dependencies and builds
  (`node_modules`, `.build`, `DerivedData`, `Pods`, `.venv`, `venv`,
  `__pycache__`, `target`, `dist`, `build`, `.gradle`, `.idea`,
  `.swiftpm`).

## Requirements

### Find Files: the form

- **FIND-01** Cmd+F or Option+F7 (Tools → Find Files…) must open the Find
  Files window with the active panel's folder in In and Hidden files ticked
  as Show Hidden Files is. While a search runs, opening it again leaves the
  form and the results as they are. The panels stay usable while the
  window is open and while it searches.
- **FIND-02** Find must take a name pattern; empty, it finds every item.
  Folders are found as well as files.
- **FIND-03** Containing text, when given, must keep only files (not
  folders nor links) whose content holds the text. Files are read in
  pieces, so their size does not matter and a text across two pieces is
  found; the content is read as UTF-8, or as UTF-16 when the file starts
  with its byte order mark. Match case makes this text, and only it,
  case-sensitive.
- **FIND-04** Size must offer Any size, At least and At most, with a number
  in bytes, KB, MB or GB (powers of 1,000), decimals written with a point
  or a comma. With a size, folders are left out. A value that is not a
  number must be refused with a message in the status line.
- **FIND-05** Modified must offer Any date, Today (since midnight), Last 7
  days, Last 30 days, Last year, and Between two dates, whole days with
  both ends included, in either order.
- **FIND-06** Subfolders (ticked unless changed) must search the whole tree,
  or, unticked, only the folder itself; Hidden files must include hidden
  items and folders; Inside packages must look inside applications and
  other packages (a folder only named like one is searched as a folder).
- **FIND-07** In must name an existing folder (`~` allowed); otherwise the
  status line says that the folder does not exist and nothing else
  happens.

### Find Files: running and results

- **FIND-10** Start Search (or Return) must run the search, the button
  becoming Stop. Results must appear while they are found, each with its
  name, folder, size and date, and the status line count them and name the
  folder being searched.
- **FIND-11** Esc or Stop must stop a running search at once, the status
  line saying how many were found and that the search stopped; Esc with no
  search running must close the window.
- **FIND-12** A search must stop after 20,000 results, saying that only the
  first ones are shown and that the search should be narrowed.
- **FIND-13** Clicking a column header must sort the results by name,
  folder, size or date. When a search ends, the first result is selected.
- **FIND-14** Go to File (the button, or a double click on a result) must
  open the result's folder in the active panel with the cursor on it,
  showing hidden files when the result is hidden. A right click on a result
  must offer Go to File, View and Edit (for files), Show in Finder and Copy
  Path.
- **FIND-15** Show in Panel, once the search has ended, must make every
  result the list of the active panel: its tab is named Results, each row
  shows the path from the folder searched, the header ends with "— search
  results", and `..` goes back to the folder searched.
- **FIND-16** In a results list the usual commands must act on the real
  files: copy, move, pack (the archive keeps each file's folders, ARC-43),
  rename in the file's own folder (the file stays in the list), delete and
  move to the Trash (the files leave the list). Paste is not available
  there.
- **FIND-17** Find Files must be dimmed while the active panel is on a
  remote location (REM-25).
- **FIND-18** The folder searched may be a link (PAN-27), the results then
  having the path of the link. Links inside it must not be followed; one
  found that leads to a folder must be listed as a folder, and in a results
  list Return enters it. The same folders can be searched by Search in
  Files and Go to File.

### Find Files with Spotlight

- **FIND-20** With must offer Bifora in the folder (the default), Spotlight
  in the folder, and Spotlight on the whole Mac. Tools → Find with
  Spotlight (Option+Shift+Cmd+F) must open the window set to Spotlight on
  the whole Mac.
- **FIND-21** With Spotlight, the form must become a query to the index of
  macOS: the name pattern (capitals and accents ignored), the text inside
  documents (case as Match case says), the size and the dates. The answer
  comes at once, even on the whole Mac.
- **FIND-22** With Spotlight and neither a name nor a text, the search must
  be refused with "With Spotlight, give a name or a text to find."
- **FIND-23** In the folder, Spotlight's results must follow the form:
  without Subfolders, only items directly in the folder; without Hidden
  files, nothing inside a hidden folder. On the whole Mac, In is dimmed.
  Inside packages is offered only with Bifora's own search.
- **FIND-24** Spotlight's results must be listed, limited, opened and shown
  in the panel as Bifora's own (FIND-10 to FIND-16); a path found that no
  longer exists is left out.

### Search in Files

- **FIND-30** Shift+Cmd+F (Tools → Search in Files…) must open the Search in
  Files window on the active panel's folder, which it names. While a search
  runs, opening it again leaves the folder as it is. It is dimmed while the
  active panel is on a remote location (REM-25).
- **FIND-31** Find must take the text to look for, taken literally unless
  Regular expression is ticked; Match case and Whole word change how it
  matches. A regular expression that is not valid must be said in red in
  the status line, with the reason.
- **FIND-32** In files must limit the search to names matching a name
  pattern (`*.swift; *.ts`), empty for every file. Lines around (0 to 3,
  1 unless changed) must show that many lines before and after each match.
- **FIND-33** Skip the files git ignores (ticked unless changed) must read,
  in a repository, only the files git tracks and the new ones it does not
  ignore, and outside a repository leave out hidden files and the folders
  of dependencies and builds; unticked, every file is read. A folder a link
  leads to out of the repository counts as outside one. The `.git`
  folder is never read, and packages are not entered.
- **FIND-34** Binary files and files over 8 MB must not be read. A line
  counts once, with its first match marked; lines over 400 characters are
  cut in the results.
- **FIND-35** Results must come file by file while the search runs, grouped
  by file with its path from the folder and its number of matches; each
  match is marked in its line, and the lines around are grey and shown once
  even where matches are close. The status line must count the lines
  found, the files with them and the files read.
- **FIND-36** A search must stop at 20,000 matches, saying so. Esc or Stop
  must stop it at once ("stopped" in the status line); Esc with no search
  running closes the window.
- **FIND-37** On a match, Return (Open in Editor, or a double click) must
  open the file in the editor at its line (VIEW-82); F3 (View) must open it
  in the viewer with the line selected; Show in Panel must take the active
  panel to the file's folder with the cursor on it. A right click must
  offer Open in Editor, View, Show in Panel, Copy Path and Copy Path and
  Line.

### Go to File

- **FIND-40** Cmd+P (Go → Go to File…) must open the Go to File box over
  the window, on the top of the repository the active panel is in, or on
  the panel's folder outside a repository (or when `git` is missing). It is
  dimmed while the active panel is on a remote location (REM-25).
- **FIND-41** The box must look among, in a repository, the files git
  tracks and the new ones it does not ignore; outside one, the files of the
  folder and below, without hidden ones and the folders of dependencies and
  builds, without entering packages, up to 100,000. The status line counts
  them and names the folder.
- **FIND-42** A file must match when the letters typed appear in its path in
  that order, capitals and spaces ignored (`fore` finds `Forecast.swift`).
  The best come first: letters in the file name before letters in its
  folders, letters in a row and at the start of words before scattered
  ones, shorter paths before longer ones. At most 100 are shown, the
  letters found marked and the folder below the name; with nothing typed,
  the first 100 files.
- **FIND-43** Up and Down must move the selection; Return must take the
  active panel to the file's folder with the cursor on it, Cmd+Return open
  the file in the editor, Option+Return in the viewer; Esc or a click
  elsewhere closes the box.
- **FIND-44** The letters typed must be kept when the box opens again on the
  same folder, and cleared on another.

## Limits

- Spotlight finds only what it has indexed: not hidden folders, not most
  build folders, not disks left out of Spotlight.
- A tab showing a results list reopens on the folder searched after a
  relaunch.
- Search in Files reads text files up to 8 MB, line by line; a match across
  two lines is not found.
- Go to File reads the list of files again only after a minute: a file made
  meanwhile may be missing until then.
- None of the three searches looks inside archives or on remote locations.

## Acceptance

- Manual cases of section 12 (Find files): S-01 to S-14; of 12y
  (Spotlight): SP-01 to SP-05; of 12h (Search in Files): SI-01 to SI-05; of
  12j (Go to File): J-01 to J-04; the right-click menus of the search
  windows: RM-10 (12t).
  - FIND-01: S-01 (12); FIND-02: S-02; FIND-03: S-03; FIND-06: S-04;
    FIND-04: S-05; FIND-05: S-06; FIND-10, FIND-11: S-07; FIND-14: S-08;
    FIND-13: S-09; FIND-15: S-10, S-13; FIND-16: S-11, S-12; FIND-07:
    S-14.
  - FIND-21: SP-01 (12y); FIND-20: SP-02; FIND-22: SP-03; FIND-23: SP-04;
    FIND-24: SP-05.
  - FIND-30 to FIND-32, FIND-35: SI-01 (12h); FIND-31: SI-02; FIND-37:
    SI-03; FIND-36: SI-04; FIND-33: SI-05.
  - FIND-40, FIND-42: J-01; FIND-43: J-02, J-03; FIND-41: J-04.
- Automated tests in TESTING.md: Search (name patterns, whole tree,
  subfolders, hidden files, content with case, read boundaries and UTF-16,
  size and date filters, cancellation), Spotlight (the query of the form,
  nothing to find refused, folder or whole Mac, hidden paths and subfolders
  filtered), Search in files, and Go to file.
- FIND-18: the automated tests of linked folders; Return on such a result
  is not covered.
- FIND-33, links out of a repository: the automated tests of linked folders.
- Not covered by a case: FIND-12 and the limit of FIND-36 beyond the
  automated tests, FIND-17, FIND-34 (files over 8 MB), FIND-44.

## In Bifora

Find Files is `SearchWindowController` in `SearchWindow.swift`, with the
search itself `FileSearch` and `SearchCriteria` (`FileSearch.swift`) and
Spotlight's query `SpotlightSearch` (`Spotlight.swift`) in BiforaCore; name
patterns are `Wildcard` in `DirectoryLoader.swift`. Search in Files is
`CodeSearchWindowController` in `CodeSearchWindow.swift` and `TextSearch`
in `TextSearch.swift`. Go to File is `QuickOpenController` in
`QuickOpen.swift` and `FuzzyMatch` in `FuzzyMatch.swift`. The files git
knows are listed by `Git.listFiles` and the skipped folders are
`ContextExport.skippedFolders`, both in `ContextExport.swift`. The menu
commands (`findFiles`, `findWithSpotlight`, `searchInFiles`, `quickOpen`)
and the results list (`showResults` in `PanelViewController.swift`) start
from `MainWindowController.swift`. The tests are `FileSearchTests.swift`,
`SpotlightTests.swift`, `TextSearchTests.swift` and `FuzzyMatchTests.swift`.
