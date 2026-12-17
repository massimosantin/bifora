# The app: settings, languages, menus, the `bifora` command

## Purpose

What holds the areas together: the Settings window and where each section
leads, the two languages and the formats of dates and numbers, the menu bar
and Help, the toolbar, the bar of function keys and the right-click menus,
the `bifora` command that opens Bifora from a terminal, where the app keeps
its state, and how it holds up with large folders and odd names. The menu
of the Dock icon is PAN-60 in [panels.md](panels.md).

## Concepts

- **Settings**: the window of Bifora → Settings…, one section per tab.
- **Interface language**: the language of every text Bifora shows, Italian
  or English.
- **Formats**: how dates, numbers and file sizes are written, chosen apart
  from the language.
- **Function-key bar**: the row of buttons at the bottom of the window, one
  per function key from F2 to F8.
- **The `bifora` command**: a link, in a folder of the user's PATH, to the
  program inside the app; run from a terminal, it passes a request to
  Bifora and ends.
- **Preferences domain**: where macOS keeps the preferences of an app;
  Bifora's is `it.santin.Bifora`.

## Requirements

### Settings

- **APP-01** Bifora → Settings… (Cmd+,) must open one window with a tab per
  section, in the alphabetical order of their titles in the interface
  language. The window is wide enough to show every tab in either language,
  and keeps its width from one section to another.
- **APP-02** The sections and what they configure:

  | Section | Configures | Described in |
  |---|---|---|
  | Appearance | themes, colours, name colours, fonts, the marks of cloud files | [appearance.md](appearance.md); [panels.md](panels.md), PAN-18, PAN-19 |
  | Bookmarks | the list of bookmarks, their names on tabs | [panels.md](panels.md), PAN-44, PAN-53, PAN-54 |
  | Columns | the columns of each panel | [panels.md](panels.md), PAN-14 |
  | Commands | the user's own commands | `commands.md` |
  | Containers | Docker, Podman and Kubernetes on or off, production contexts | [remote.md](remote.md), REM-40, REM-60 |
  | For Developers | four pages: Viewer, Editor and Agent, File (with File access: whether Bifora has Full Disk Access, and a button that opens that list of System Settings), Git (the git features on or off) | `viewer.md`, [agents.md](agents.md), [git.md](git.md) |
  | Formats | dates, numbers, file sizes | APP-13 |
  | Language | the interface language | APP-10, APP-11 |
  | Terminal | the terminal application, the command line, the `bifora` command | [terminal.md](terminal.md), APP-60 |
  | Updates | automatic checks and installs | [updates.md](updates.md) |

- **APP-03** Every change in Settings must apply at once, except the
  language (APP-11).
- **APP-04** A section in pages must show again the page chosen last. An
  option may explain itself in a tooltip.
- **APP-05** A few choices live in the menus rather than in Settings and must
  be remembered too: Commands → Type into the Command Line from the Panels
  (on by default), View → Show Hidden Files, View → Show Toolbar and the
  arrangement of the toolbar.

### Languages and formats

- **APP-10** Every text Bifora shows must exist in Italian and English
  (constitution, principle 8). Settings → Language must offer the system
  language, English and Italiano (each language named in itself). The
  system language is the first of macOS's preferred languages that Bifora
  has, English when it has none of them.
- **APP-11** A new language must apply from the next launch; the section
  says so, and Restart Now, available only when the language chosen is not
  the one in use, relaunches Bifora in it.
- **APP-12** The parts of the interface provided by macOS (the standard
  dialogs, file choosers, the Customize Toolbar sheet) and the explanations
  of the permissions macOS asks for at the first launch must follow the
  chosen language too.
- **APP-13** Settings → Formats must choose, independently of the language:

  | Setting | Choices |
  |---|---|
  | Dates | System; 31/12/2026 23:59; 12/31/2026 11:59 PM; 2026-12-31 23:59; 31.12.2026 23:59; Custom |
  | Pattern (Custom) | d day, M month, y year, H hour (h with AM/PM, a), m minutes, s seconds |
  | Numbers | System; 1.234,56; 1,234.56; 1 234,56; 1'234.56 |
  | File sizes | Abbreviated (1.2 MB) or In bytes (1,234,567) |

  An Example line must preview the result; the panels must follow at once;
  the names of months follow the interface language; the free space of a
  volume stays abbreviated.
- **APP-14** The language and the formats must be kept across launches.

### Menus and help

- **APP-20** The menu bar must hold Bifora, File, Edit, Selection, View,
  Panels, Tools, Commands, Git, Go, Window and Help, and every command of
  the app must be in a menu with its shortcut. File holds the Archive and
  Copy to Clipboard submenus; Tools the searches, Compare and Synchronize
  Folders, disk space, attributes, checksums, links and the executable bit.
- **APP-21** No two menu items may share a shortcut.
- **APP-22** The Bifora menu must hold About Bifora, Check for Updates…
  ([updates.md](updates.md)), Settings…, Hide Bifora, Hide Others, Show All
  and Quit Bifora.
- **APP-23** Help must hold:
  - **Bifora Manual** (Cmd+?): the manual shipped with the app, as PDF, in
    the interface language; without it in the app, the manual on GitHub;
  - **Keyboard Shortcuts** (APP-24);
  - **What's New in This Version**: the release of this version on GitHub;
  - **Bifora on GitHub**: the repository;
  - **Report a Problem…**: a new issue on GitHub with the versions of
    Bifora and of macOS already written in it;
  - **Acknowledgements**: the notices of the third-party components
    (constitution, principle 7), laid out in the viewer.

  The search field macOS adds at the top of Help must find any menu item by
  name.
- **APP-24** The Keyboard Shortcuts window must list every key of the menus
  with the menu (and submenu) it is in, read from the menus themselves so
  that it is never out of date, and the keys of the file list; typing in its
  field must filter by command or key.
- **APP-25** A command that cannot act where the user is must be dimmed in
  the menus or refused with a beep or a message, never silently ignored
  (constitution, principle 2).

### Toolbar

- **APP-30** The toolbar must show buttons with icons for common commands,
  each with a tooltip saying what it does, with its key when it has one. A
  fresh installation shows Back, Forward, Up, Home, Refresh, Find; New Tab,
  Swap, Match (Target = Source), Hidden Files; View, Edit, New Folder; the
  Git buttons Status, History, Diff, Stage, Commit, Pull, Push when the git
  features are on ([git.md](git.md), GIT-08); and, at the
  right, Open Terminal Here and the terminal under the panels.
- **APP-31** Back and Forward must be dimmed without history, and Up at the
  root.
- **APP-32** View → Show Toolbar must hide and show it. View → Customize
  Toolbar… (also from the right-click menu of the toolbar) must offer every
  available button (besides those above: Bookmarks, Compare and
  Synchronize Folders, From Now (files changed from this moment), Copy as
  Context, Search in Files, Compare Files, Open Folder in Editor, Copy,
  Move, Rename, Multi-Rename, Trash, Pack, Unpack, Select All, Invert, Copy
  Path, Finder, the other Git commands, Launch Agent Here) and spaces; the
  arrangement is kept across launches.

### Function-key bar

- **APP-40** The bar at the bottom of the window must show F2 Refresh, F3
  View, F4 Edit, F5 Copy, F6 Move, F7 New Folder, F8 Delete; a click on a
  button must do what its key does.
- **APP-41** While Shift or Option (or both) are held, the buttons must show
  what their keys do with them (F6 Rename, F8 Delete Permanently…) and a
  click must run that; a key that does nothing with them is dimmed. Control
  and Command must leave the labels alone. Letting go, or the window losing
  the keyboard (a dialog, another app), must restore the labels.
- **APP-42** A right click (or Control-click) on a button must list what its
  key does alone, then with Shift and Option, then with Control and Command,
  read from the menus so that it always matches them; items that cannot act
  now are dimmed; choosing one runs it.

### Right-click menus

- **APP-50** A right click (or Control-click) must open a menu of what fits
  where the user clicks. Each menu is described with its area:

  | Where | Described in |
  |---|---|
  | a file or folder; the empty part of a list or `..`; the path above a panel; a tab; a column header | [panels.md](panels.md), [file-operations.md](file-operations.md) |
  | the branch above a panel; a commit of a history; the Git Status window | [git.md](git.md) |
  | the command line; the output pane | [terminal.md](terminal.md) |
  | the viewer; Compare Files | `viewer.md` |
  | Search in Files; Find Files | `search.md` |
  | a button of the function-key bar | APP-42 |

- **APP-51** A right click on a row of a list must first select that row; in
  the viewer and in Compare Files it must first move the cursor to the line
  under the pointer, so that "this line" is that line.
- **APP-52** Items of a right-click menu that cannot act there must be
  dimmed (in a history, for example, the commands that change files).

### The `bifora` command

- **APP-60** Settings → Terminal → Install the bifora Command… must put a
  link called `bifora` to the app's program in a folder of the user's PATH,
  proposing those the user can write to, in this order: `~/.local/bin`,
  `~/bin`, Homebrew's folder, `/usr/local/bin`. When none can be written to,
  it must give the `sudo ln -sf …` command to copy into a terminal. A link
  already there is replaced; a file under that name that is not a link is
  left alone and named.
- **APP-61** A note under the button must say where `bifora` is and whether it
  leads to this copy of Bifora or to another one.
- **APP-62** The command must take:

  | Command | What it does |
  |---|---|
  | `bifora -l [path]`, `--left`, `--left=path` | the folder (by default the terminal's) in a new tab on the left |
  | `bifora -r [path]`, `--right`, `--right=path` | the same on the right |
  | `bifora path` | its folder in a new tab of the active panel |
  | `bifora -s …`, `--same-tab` | the tab shown changes folder instead of a new tab |
  | `bifora --view file[:line]` | the viewer, at that line |
  | `bifora --compare a b` | Compare Files on the two |
  | `bifora --help`, `-h`; `--version`, `-v` | the options; the version |
  | `--` | what follows is a path, not an option |

  A path to a file opens its folder with the cursor on the file. Paths are
  taken from the folder of the terminal, with `~`; `sftp://` and `docker://`
  addresses work too. Several folders may be given at once; the side of the
  last one becomes active.
- **APP-63** The request must go to the Bifora in front; if none is in front,
  to the one used last; if none is running, Bifora must open with it, not
  tied to the terminal. Bifora comes forward.
- **APP-64** The command must end at once, leaving no process running, with
  exit code 0; a path that does not exist must give "does not exist" and
  code 1; an unknown option or a missing value an error, the hint to run
  `bifora --help`, and code 2. It writes in the interface language.
- **APP-65** Folders given to `open -a Bifora`, like those dropped on the
  Dock icon (PAN-60), must open in new tabs of the active panel.

### State

- **APP-70** Settings, bookmarks, tabs, folders and the window layout must be
  kept in the preferences domain `it.santin.Bifora` and come back at the
  next launch. Exporting or deleting that domain while Bifora is not running
  (`defaults export`, `defaults delete`) must back it up or reset Bifora.
- **APP-71** Passwords must never be kept there: they go to the Keychain
  (constitution, principle 5; [remote.md](remote.md)).
- **APP-72** Bifora must send no telemetry and reach the network only for
  what the user asks and for update checks the user allowed (constitution,
  principle 11).

### Robustness

- **APP-80** A folder of tens of thousands of items must list in a reasonable
  time, with scrolling and sorting still fluid.
- **APP-81** Names with spaces, quotes, brackets, `*` and accents must be
  handled by every command: copy, rename, pack, insertion into the command
  line and the commands run on them.
- **APP-82** A folder the user cannot read must give an error message and
  leave the panel where it was.
- **APP-83** A disk unplugged while a panel shows it must send the panel to a
  folder that exists (PAN-16), without crashing.
- **APP-84** A long session with tabs on folders that change must keep its
  memory use stable and its lists up to date.

## Limits

- Two languages, Italian and English; a new one applies at the next launch.
- The manual opens in the system's PDF viewer, not in a window of Bifora.
- The `bifora` command reaches only a Bifora of the same user on the same
  Mac.
- The function-key bar has F2 to F8 only.

## Acceptance

- Settings: 14 P-01 to P-08, P-14, P-15 (P-09 to P-13 are of the Terminal
  section, [terminal.md](terminal.md)).
- Localisation: 15 I-01 to I-05; the automated tests of localisation and
  formats (language choice, every text translated with the same arguments,
  date styles, separators, sizes).
- Menus and help: 12s H-01 to H-06.
- Toolbar: 9 B-01 to B-04.
- Function-key bar: 5 F-18, F-18a, F-18b.
- Right-click menus: 12t (right-click menus) RM-01 to RM-10.
- The `bifora` command: 12r BC-01 to BC-08; the automated tests of the command
  line (arguments, paths, the link and the folders of the PATH).
- Robustness: 16 RB-01 to RB-04, RB-07.
- Not covered: APP-04, APP-05, APP-21 beyond the scripted check of H-02,
  APP-25 as a whole, APP-52, APP-70 (backup and reset), APP-71, APP-72.

## In Bifora

The Settings window is `SettingsWindowController` in `Settings.swift`
(with the sections Formats, Git and Language); sections in pages derive
from `PagedSettingsViewController` (`DeveloperSettings.swift`). The language
is `Localization` (BiforaCore) and `Preferences` (`Preferences.swift`);
formats are `FormatSettings` and `FileFormatter` in `Formatting.swift`. The
menus are `MainMenu` (`MainMenu.swift`); Help and the Keyboard Shortcuts
window are in `HelpMenu.swift` (`ShortcutsWindowController`). The toolbar is
`MainToolbar` and `ToolbarCommand` in `Toolbar.swift`; the function-key bar
is `FunctionKeyBar` in `PanelViews.swift`; the right-click menus of the
panels are in `ContextMenus.swift`. The `bifora` command is read by
`LaunchArguments` and installed by `CommandLineTool` (BiforaCore); the
program side and the listening app are `LaunchCommandLine` and
`LaunchControl` in `LaunchControl.swift`; the Terminal section is
`TerminalSettingsViewController` in `Terminal.swift`; the start in
`main.swift`.
