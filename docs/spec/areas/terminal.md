# Command line and terminal

## Purpose

Under the panels a command line runs shell commands in the folder of the
active panel, without leaving the keyboard of the file list. What is typed
there goes either to a real terminal kept open under the panels or, one line
at a time, to a pane that collects the output; it can also be sent to a
window of the user's own terminal application. This area covers the command
line, both ways of running it, the terminal under the panels and its
windows, the same on servers, containers and pods. The `bifora` command that opens
Bifora from a terminal is in [app.md](app.md). The project commands and the user's own
commands, which write into the same output pane, are in
[commands.md](commands.md).

## Concepts

- **Command line**: the line under the panels, with a prompt showing where a
  command will run and a field holding the command.
- **Mode**: how the command line runs a line, chosen in Settings →
  Terminal → Command line: in the **built-in terminal** (the default) or in
  the **command output**.
- **Terminal**: the pane under the panels holding a real shell with a
  terminal, kept open between commands.
- **Output pane**: the pane under the panels where lines run in the command
  output mode, the project commands and the user's own commands write.
- **Pane under the panels**: the terminal or the output pane, whichever is
  shown; only one is shown at a time.
- **Place** of a panel: this Mac, or the server, container or pod of a
  remote location ([remote.md](remote.md)) when that takes commands.
- **Idle**: a shell waiting at its prompt with no program running in it.
- **External terminal**: the terminal application chosen in Settings →
  Terminal (Terminal of macOS unless changed).
- **Quoted**: written as one shell word: unchanged when it holds only
  letters, digits and `_ @ % + : , . / -`, otherwise in single quotes, with
  a single quote inside written so that the shell reads it back unchanged.

## Requirements

### The command line

- **TRM-01** The command line must show, before its field, where a command
  will run: the folder of the active panel (inside an archive, the folder
  that holds the archive), or the server, container or pod and its folder.
  The empty field says what will run the command: "zsh command" on this
  Mac; on a remote location "Command on the server" or "Command in the
  container", "sh command on the server" or "sh command in the container"
  in the command output mode.
- **TRM-02** With Commands → Type into the Command Line from the Panels on
  (the default, kept across launches), a printable character typed in a
  file list without Command or Control must go to the end of the command
  line while the list keeps the keyboard focus; Option is allowed, since it
  types `[ ] { } @ ~` on many keyboards. Space while the line is empty, and
  the keypad `+`, `-` and `*`, must still mark files. With the option off,
  typed letters stay with the file list.
- **TRM-03** In a file list, while the line holds text: Return must run it
  (TRM-30, TRM-50), Shift+Return run it in the external terminal (TRM-60),
  Backspace delete its last character, Left and Right put the keyboard focus
  in the line to edit it, Esc clear it. Esc on an empty line must hide the
  pane under the panels.
- **TRM-04** Cmd+L (Commands → Command Line) must put the keyboard focus in
  the line. There, Up and Down must walk through the earlier commands and
  come back to the line being typed without losing it; Tab, Shift+Tab, or Esc
  on an empty line must give the keyboard back to the file list; Esc on a line
  with text clears it.
- **TRM-05** Every command run from the line must be added to its history,
  a repeated one moved to the end rather than listed twice; the last 200 are
  kept across launches.
- **TRM-06** A line longer than the field must show its end, where typing
  lands, while the field has no focus.
- **TRM-07** The right click on the command line must offer the usual
  editing items, then History (the latest commands), Insert File Name,
  Insert File Path, Insert Current Folder, Run in Terminal and Clear the
  Line.
- **TRM-08** Where no command can run (a server that offers only SFTP, the
  ConfigMaps and Secrets of a namespace) the field must be dimmed and say
  why ("This server offers only SFTP: no commands", "No commands run
  here"), typing in the panels must not reach it, nothing typed there runs,
  and Open Terminal Here must be dimmed. All must work again as soon as the
  active panel is somewhere else.

### Inserting names and paths

- **TRM-10** Insert File Name (Ctrl+Return) must insert the name of the item
  under the cursor, Insert File Path (Ctrl+Shift+Return) its full path, each
  quoted and followed by a space; Insert Current Folder (Ctrl+P) the folder
  of the active panel, quoted and ending in `/` (on a remote location its
  path there, `~` for the home folder). The text goes at the caret while
  the line is being edited, else at the end. With nothing under the cursor
  Bifora beeps.

### Choosing how lines run

- **TRM-20** Settings → Terminal → Command line must offer In the built-in
  terminal (the default) and In the command output. The choice applies at
  once and is kept across launches.
- **TRM-21** Both panes must always be reachable: Ctrl+O must show or hide
  the one the command line writes into and Ctrl+Shift+O the other one (Show
  Terminal and Show Command Output in the Commands menu exchange their keys
  when the mode changes). The toolbar button of the command pane acts on
  the one the command line writes into.
- **TRM-22** The project commands and the user's own commands must write
  into the output pane whatever the mode ([commands.md](commands.md)).

### The built-in terminal

- **TRM-30** The terminal must run the user's `zsh` as a login, interactive
  shell with a real terminal, reading the user's `.zshenv`, `.zprofile`,
  `.zshrc` and `.zlogin` from where the user keeps them (their `ZDOTDIR`,
  or the home folder), so that prompt, aliases, functions, history and
  colours are the user's. Programs that take the whole screen or ask
  questions (`vi`, `top`, `less`, `sudo` asking for a password, `git commit`
  opening an editor) must work in it.
- **TRM-31** The shell must start the first time it is needed, in the
  folder of the active panel, and stay open while the terminal is hidden.
  When it ends (`exit`), the terminal must say "Shell ended: Return in the
  command line opens another one", and the next line (or showing the
  terminal again) starts a new one. The shells end when the window closes
  or Bifora quits.
- **TRM-32** The shell must know it runs in Bifora: `TERM_PROGRAM` is
  `Bifora`, `TERM` is `xterm-256color` and `COLORTERM` is `truecolor`;
  `LANG` is set from the language of the Mac when the user's environment has
  none. Bifora may start the shell on startup files of its own, which read
  the user's and only add the report of the folder of TRM-35; once they are
  read `ZDOTDIR` must be the user's again (or unset, when the user had
  none).
- **TRM-33** Return on the command line must type the line into the shell of
  the active panel's place and show the terminal. A shell just started gets
  the line once it is at its prompt, so that it is not shown twice. A command
  that ends at once leaves the keyboard in the panels; one still running
  after half a second (`vi`, `top`, a question) gets the keyboard, and gives
  it back to the panels when the shell is idle again. When the shell is idle
  again both panels must be read again.
- **TRM-34** If a program is still running in the terminal, Return must
  beep, keep the line and give the keyboard to the terminal.
- **TRM-35** The panel and the shell of this Mac must follow each other.
  The shell reports its folder at each prompt (OSC 7, names with spaces and
  accents encoded); a new folder there (`cd`, `pushd`, a jump tool such as
  `zoxide`) must move the active panel to it. When the active panel moves
  to another folder of this Mac while the terminal is shown and the shell is
  idle, Bifora must clear the shell's line and type a `cd --` to the
  folder, preceded by a space so that zsh, where told to, keeps it out of
  the history; never while a program runs. Inside an
  archive the shell goes to the folder that holds the archive.
- **TRM-36** While the terminal has the keyboard, every key without Command
  must go to the program in it, also those the menus use (F-keys, Ctrl+C,
  Esc, Tab); keys with Command still reach the menus. Option must not act as
  Meta, so that it types the characters of the keyboard layout (`[` and `]`
  on an Italian keyboard).
- **TRM-37** The keys of the terminal (Commands menu):
  - Show Terminal (Ctrl+O in the built-in terminal mode) must show it with
    the keyboard, or hide it; Ctrl+O typed in the terminal while the shell is
    idle hides it and gives the keyboard back to the panels;
  - Terminal or Panels (Ctrl+Cmd+O) must give the keyboard to the terminal
    (showing it), or back to the panels, whatever runs in it;
  - Terminal in the Whole Window (Ctrl+Option+O, or the zoom button of its
    bar) must hide the panels and give the terminal the whole window, the
    button then showing arrows pointing in; again, the panels come back;
  - Esc in the file list on an empty line, or the close button of its bar,
    must hide it.
- **TRM-38** Detach Terminal into a Window (Ctrl+Option+Cmd+O, or the arrow
  button of its bar) must move the shell shown, with what runs in it, into a
  window of its own, and start another shell under the panels. The window is
  titled "zsh — <folder>", following the shell's folder (on a remote place,
  as in TRM-40). The detached shell no longer follows the panels nor moves
  them; it goes on until it ends, which closes its window, and closing its
  window ends it. Several shells may be detached.
- **TRM-39** The bar of the terminal must show which shell it holds ("zsh —
  <folder>", or the remote one as in TRM-40) and its buttons. The terminal
  must use the font of the command line and the colours of the command
  output of the theme ([appearance.md](appearance.md)).

### On servers, containers and pods

- **TRM-40** When the active panel is on a remote location that takes
  commands, the terminal must show a shell there instead, started in the
  panel's folder:
  - on a server, `ssh` with a terminal (`-t`) over the connection the panel
    already has, running the user's login shell there ("ssh <server>");
  - in a Docker or Podman container, `docker exec -it` (or `podman`), with
    `bash` when the container has it, else `sh` ("docker exec
    <container>");
  - in a container of a Kubernetes pod, `kubectl exec -it` with the
    context, namespace and container of the panel, the same way ("kubectl
    exec <pod>").
- **TRM-41** Each place must keep its own shell while it runs, and the
  terminal must show the shell of the active panel's place, changing when
  the active panel changes place (Tab to the other panel included).
- **TRM-42** Bifora cannot tell when a shell on a server, container or pod
  is idle: a line sent there must give the keyboard to the terminal at once,
  the panel must not follow a `cd` made there, and the shell must not
  follow the panel.
- **TRM-43** Where no command can run (TRM-08), the terminal must show the
  shell of this Mac, in either mode.

### The command output

- **TRM-50** In the command output mode, Return must run the line on its
  own in a new `zsh`, login and interactive so that `.zprofile` and `.zshrc`
  apply, in the folder of the active panel (inside an archive, the folder
  that holds it). Pipes, globbing, variables, aliases and functions work as
  in a terminal. Only the folder carries over from one line to the next.
- **TRM-51** There must be no terminal behind such a line: its standard
  input is empty, and its output and errors arrive together, in the order
  written, as plain text (colours and other escape sequences removed,
  carriage returns as line breaks).
- **TRM-52** When the line ends, the panel it was run from must follow the
  shell to the folder it ended in (`cd`, `cd .. && make`, `pushd`, a jump
  tool), and both panels must be read again.
- **TRM-53** One line must run at a time: Return while one runs beeps and
  keeps the line. Commands → Stop Command (Ctrl+C) and the Stop button must
  interrupt the running line at once, with every process it started.
  Quitting Bifora must stop it, leaving no process behind.
- **TRM-54** The output pane must keep the output of the earlier lines, each
  headed by its folder and command and closed by its outcome:
  `[exit code N]` when it failed, `[interrupted]` when stopped. Its bar must
  show the last command, its state (running…, done, the exit code in red,
  interrupted) and, while it runs, a Stop button. It must show itself when
  the line writes something, after a moment for a quiet line, and when the
  line fails.
- **TRM-55** The output pane must keep the last lines in sight as they come,
  also after it opens or grows; scrolling back to read must stop this, and
  scrolling to the end start it again. It must not grow without limit (the
  oldest output is dropped), and the window must stay responsive while a
  line floods it.
- **TRM-56** Show Command Output (Ctrl+O in this mode, else Ctrl+Shift+O)
  must show or hide the output pane; Esc in the file list on an empty line
  hides it; Clear Output (Cmd+K) empties it, and hides it when nothing runs.
- **TRM-57** The right click on the output must offer Copy All, Save
  Output…, Repeat "<command>" (not while one runs), Stop (only while one
  runs) and Clear Output.
- **TRM-58** On a remote location that takes commands, the line must run
  there with `sh`, in the panel's folder, over the connection the panel
  already has (`docker exec` or `kubectl exec` for a container), following
  TRM-51 to TRM-57. What the login shell prints on starting must not be
  shown; the user's aliases of this Mac do not apply. A `cd` must move the
  panel on the server, if it is still there. A connection that fails must
  show why in the output. Stop closes the connection of the line.

### Terminal windows

- **TRM-60** Run in Terminal (Shift+Return) must run the line in a new
  window of the external terminal, in the folder of the active panel
  (inside an archive, the folder that holds it), with the user's login,
  interactive `zsh`, leaving a shell open there afterwards. The line goes
  into the history. Nothing must be left in the temporary folder.
- **TRM-61** Open Terminal Here (Option+Cmd+T, also in the right-click menus
  of the list and of the path, and as a toolbar button) must open the
  external terminal in the folder of the active panel.
- **TRM-62** On a remote location that takes commands, both must open a
  shell there in the panel's folder: `ssh` with a terminal on a server,
  `docker exec -it` or `kubectl exec -it` in a container; with Run in
  Terminal the line runs there first.
- **TRM-63** Settings → Terminal → External terminal must list Terminal and
  the other known terminals installed on this Mac (iTerm2, Ghostty, kitty,
  WezTerm, Alacritty) with their icons, then Other Application…, which
  accepts any application with a bundle identifier (one without is refused
  with a beep). An application Bifora does not know is given a script to
  open, as Finder would open it.
- **TRM-64** If the chosen terminal is no longer installed, Terminal must be
  used, and Settings → Terminal must say so in a note.

### Opening Bifora from a terminal

The `bifora` command, which opens folders of a terminal in Bifora, is
specified in [app.md](app.md) as APP-60 to APP-65.

## Limits

- The panel does not follow a shell on a server, container or pod, nor that
  shell the panel; Bifora cannot tell when such a shell waits at its prompt.
- In the command output mode there is no terminal behind a line:
  interactive programs (`vim`, `top`, `ssh`) need the built-in terminal or
  Shift+Return, and only the folder carries over from one line to the next.
- On a remote location, stopping a line closes its connection; a program
  there that writes nothing may go on until it ends.
- A detached terminal no longer follows the panels.
- A prompt that uses the symbols of a Nerd Font needs that font chosen as
  the font of the command line.
- `bifora` finds a running Bifora through a socket each one opens: a copy of
  0.3.0 or older has none, and a new Bifora opens beside it. On some
  versions of macOS a window on another space may stay where it is.

## Acceptance

Two sections of TESTING.md are numbered 12t, and some case IDs are used by
more than one section: the section is named with each range below.

- Section 8, Command line: C-01 to C-15.
- Section 12t, Terminal under the panels: T-01 to T-10 (not the T-01 to
  T-10 of section 6, Tabs).
- Section 12r, Command line (the `bifora` command): L-01 to L-08 (not the
  L-01 to L-04 of section 1).
- Section 12l, SFTP panels: F-12 (not the F-12 of section 5).
- Section 14, Settings: P-09 to P-13 (the external terminal).
- Section 12t, Right-click menus: R-07 (the command line and the output),
  R-02 and R-04 (Open Terminal Here).
- Automated tests in TESTING.md: Shell (quoting, plain text, running a
  line, exit codes, `cd` tracking, empty input, stopping, history, the
  script for the external terminal and how each terminal is started),
  Terminal shell (startup files, OSC 7, environment, the `cd` typed),
  Terminal on servers (which servers take commands, `ssh -t` and
  `docker exec -it` in the folder), Kubernetes (the arguments of the
  terminal of a pod).
  The tests of a line run with `sh` on a private server (RemoteCommandTests)
  have no row of their own in TESTING.md.
- By requirement: TRM-01: 12l F-12, 12t T-10; TRM-02: C-01, C-13;
  TRM-03: C-09; TRM-04, TRM-05: C-08 and the automated Shell tests;
  TRM-06: C-10; TRM-07: R-07; TRM-08 and TRM-43: 12l F-12; TRM-10: C-04,
  C-05; TRM-20, TRM-21: 12t T-10, T-07; TRM-22: 12t T-07; TRM-30: 12t
  T-01, T-03, C-12 and the automated Terminal shell tests; TRM-31: 12t
  T-06; TRM-32: the automated Terminal shell tests; TRM-33: 12t T-01,
  T-03; TRM-35: 12t T-02; TRM-36: 12t T-05; TRM-37: 12t T-04, T-09;
  TRM-38: 12t T-08; TRM-40: the automated Terminal on servers and
  Kubernetes tests; TRM-50, TRM-51: C-02, C-12, 12t T-10; TRM-52: C-03;
  TRM-53: C-07, C-14; TRM-54: C-06, 12t T-10; TRM-55: C-15; TRM-56: C-09;
  TRM-57: R-07; TRM-58: 12l F-12; TRM-60, TRM-61: C-11, 14 P-10, P-11;
  TRM-62: 12l F-12; TRM-63: 14 P-09, P-11, P-12; TRM-64: 14 P-13.
- Not covered: TRM-34, TRM-39, TRM-41, TRM-42. TRM-40 has no manual case
  (12l F-12 runs the command output mode on a server, not the terminal).
- Checked by hand only (never scripted): C-11, C-15, 12t T-05, T-06, T-07,
  14 P-11, P-12; the terminal part of 12l F-12.

## In Bifora

The command line and the output pane are `CommandLineView` and
`ConsoleView` (`CommandLine.swift`); the terminal under the panels is
`TerminalPane`, with a `TerminalSession` per place, the keys in
`BiforaTerminalView` and the detached windows `TerminalWindowController`
(`EmbeddedTerminal.swift`, on SwiftTerm). The startup files, the OSC 7
report and the `cd` typed are `TerminalShell` (BiforaCore). A line of the
command output is a `ShellCommand`; quoting, history, the script for the
external terminal and the known terminals are `ShellQuote`,
`CommandHistory`, `TerminalScript` and `TerminalApp` (`ShellCommand.swift`),
plain text `TerminalText`. On a remote location a line is a `RemoteCommand`
(`RemoteCommandScript`), and the shell of the terminal comes from
`terminalLaunch` and `scriptLaunch` of each `RemoteFileSystem`. The external
terminal and Settings → Terminal are `TerminalLauncher` and
`TerminalSettingsViewController` (`Terminal.swift`); the mode is
`Preferences.commandLineMode`, and `MainMenu.applyCommandLineMode` swaps the
keys. The actions are in `MainWindowController`. The `bifora` command is
`LaunchArguments` and `CommandLineTool` (BiforaCore), with
`LaunchCommandLine` and `LaunchControl` in `LaunchControl.swift`.
