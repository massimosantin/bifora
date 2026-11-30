# Commands: project commands, your own commands

## Purpose

Two menus run commands without typing them. Project Commands offers what
the project files around the active panel already define (the scripts of a
`package.json`, the targets of a Makefile, `swift test`, `cargo build`…).
My Commands holds command lines the user writes once in Settings, with
placeholders that stand for the files and folders of the panels when they
run. Both use the output pane and the external terminal of
[terminal.md](terminal.md).

## Concepts

- **Project file**: a file that defines commands for a project, such as
  `package.json`, a Makefile or `Cargo.toml`.
- **Project command**: one command a project file offers, run in the folder
  of that file.
- **Own command**: a command the user defines in Settings → Commands, with a
  name, a command line, where it runs, and whether to ask first.
- **Placeholder**: a word in braces in the command line of an own command,
  such as `{files}`, replaced when it runs by what is in the panels.
- **Output pane**, **external terminal**: as in [terminal.md](terminal.md).

## Requirements

### Project commands

- **CMD-01** Commands → Project Commands must list, read again each time it
  opens, the commands of the project files in the folder of the active
  panel and in each folder above it up to the top of its Git repository
  (outside a repository, of the folder only), the nearest first. Each
  project file has a section headed by its name, the tool that runs it
  when that is not `make` or `just` (as "package.json · npm"), and, for a
  folder above, " — <folder>/". With none: "No project files here".
- **CMD-02** The project files and their commands:
  - `package.json`: its scripts in the order written, run as
    `<manager> run <script>`, the manager (npm, pnpm, yarn or bun) being
    the one its `packageManager` names, else the one whose lock file is
    there or in a folder above up to the top of the repository, else npm;
  - `deno.json` or `deno.jsonc`: its tasks, as `deno task <task>`;
  - a Makefile (`GNUmakefile`, `makefile`, `Makefile`): its targets in
    order, as `make <target>`, without special targets, pattern rules and
    variables;
  - a justfile (`justfile`, `Justfile`, `.justfile`): its recipes that need
    no arguments, as `just <recipe>`, without settings, aliases and private
    recipes;
  - `Package.swift`: build, test, build (release), and run (one item per
    executable when it declares several);
  - `Cargo.toml`: build, check, test, run;
  - `go.mod`: build, test, vet, and run when there is a `main.go`;
  - a .NET project or solution (`.csproj`, `.fsproj`, `.vbproj`, `.sln`,
    `.slnx`): build, test, and run for a project; with several, each named.
- **CMD-03** The tooltip of an item must show the command it runs and, when
  the file says, what it does: the body of a script, the `## comment` on
  the line of a Makefile target, the comment above a recipe.
- **CMD-04** Choosing an item must run its command in the folder of its
  project file, in the output pane, as a line of the command output
  (TRM-50 to TRM-57), whatever the mode of the command line; the panel stays
  where it is unless the command changes folder. Ctrl+C stops it. While a
  command runs in the output pane the items are dimmed.
- **CMD-05** Holding Option while the menu is open must turn every item into
  "<name> in the Terminal", which runs it in a new window of the external
  terminal, in the folder of its project file (TRM-60).
- **CMD-06** Repeat Last Project Command (Ctrl+Cmd+R) must run the last
  project command chosen again, in the output pane; it is dimmed before the
  first one and while a command runs there. Every project command run goes
  into the history of the command line.
- **CMD-07** On a remote location there must be no project commands: the
  menu says "No project files here" and its items are dimmed.

### Defining your own commands

- **CMD-10** Settings → Commands must keep a list of the user's commands,
  kept across launches. Each has a Name (as the menu shows it), a Command
  (a command line for `zsh` with placeholders), where it Runs (In the command
  output pane, In the Terminal, In Background) and Ask before running it.
- **CMD-11** Add must make an Empty Command or one from the examples (open
  the files in Visual Studio Code, copy them to the other panel with rsync,
  pack them into a `.tar.gz` whose name is asked, compare the file with the
  one of the other panel, make the file executable and run it). Remove,
  Move Up and Move Down must change the list. The menu must follow every
  change at once.
- **CMD-12** Under the command, the page must show what it would run now,
  with the panels as they are (a question of `{ask:…}` shown as ‹Question›);
  or, in colour, why it cannot run now, or which placeholders are unknown.

### Placeholders

- **CMD-20** The placeholders must stand for:
  - `{files}`: the marked files of the active panel, or the file under the
    cursor;
  - `{file}`: the file under the cursor (or the first marked one);
  - `{name}`, `{base}`, `{ext}`: its name, its name without the extension,
    its extension (a name starting with a dot, as `.env`, is all base and
    no extension);
  - `{dir}`: the folder of the active panel;
  - `{other}`: the folder of the other panel, when it is on this Mac;
  - `{otherFile}`: the file under the cursor of the other panel, when it is
    on this Mac;
  - `{repo}`: the top of the Git repository of the active panel;
  - `{ask:Question}`: a value asked when the command runs.
  Paths are full, as the panels show them.
- **CMD-21** Every value must be quoted for the shell (as in terminal.md),
  `{files}` giving each path quoted and separated by spaces, so that
  placeholders are written without quotes. `{{` and `}}` must stand for the
  braces themselves; a `{` with no `}` after it stays as written.
- **CMD-22** Each `{ask:Question}` must be asked in a dialog titled with the
  command's name; the same question written more than once is asked once,
  and a question left empty asks "Value:". Cancel must run nothing.
- **CMD-23** A placeholder with nothing to stand for (no file, the other
  panel not on this Mac or with no file under the cursor, no repository),
  or one that does not exist (a typo such as `{fiels}`), must stop the
  command before it runs, with a message "Cannot run “<name>”" that names
  the placeholder.

### Running your own commands

- **CMD-30** Commands → My Commands must list the commands in their order,
  the first nine with Ctrl+Option+1 to Ctrl+Option+9, then Edit Commands…,
  which opens Settings → Commands; with none, "No commands of your own". The
  right-click menu of a file must offer them too when there are some.
- **CMD-31** With Ask before running it, the command line filled in must be
  shown and run only after a yes, once the questions of `{ask:…}` are
  answered.
- **CMD-32** A command that runs In the command output pane must run as a
  line of the command output in the folder of the active panel (TRM-50 to
  TRM-57) and go into the history of the command line; while another
  command runs there, Bifora beeps and runs nothing.
- **CMD-33** A command that runs In the Terminal must run in a new window of
  the external terminal, in the folder of the active panel (TRM-60).
- **CMD-34** A command that runs In Background must run out of sight, in the
  folder of the active panel: the status line of the panel says "“<name>”
  running…", then "“<name>” done", and both panels are read again. If it
  fails, the status line says "“<name>” failed (code N)" and a message shows
  the same with the command line and the end of its output. Several may run
  at once. Those still running when Bifora quits must end with it, with what
  they started (constitution, principle 6).
- **CMD-35** My Commands must be dimmed while the active panel is on a
  remote location.

## Limits

- Project files are read by Bifora with simple rules, not by their tools: a
  target defined in an included Makefile or through a variable is not
  listed, nor a recipe that needs arguments; each section lists at most 60
  commands.
- Project commands and own commands run on this Mac only.
- A command in the background cannot be followed or stopped from Bifora.

## Acceptance

- Section 12p, Project commands: J-01 to J-05 (not the J-01 to J-04 of
  section 12j).
- Section 12q, Your own commands: U-01 to U-07 (not the U-01 to U-07 of
  section 12l3).
- Section 12t, Terminal under the panels: T-07 (a project command writes
  into the output pane). Section 12t, Right-click menus: R-01 (My Commands
  in the menu of a file).
- The automated tests of project commands (package.json in order with its
  manager, Makefile, justfile, Package.swift, Cargo, Go, .NET, the folders
  above up to the top of the repository) and of user commands (every
  placeholder filled and quoted, braces, questions asked once and their
  cancel, what is missing and unknown placeholders named, dotfiles, the
  list kept).
- By requirement: CMD-01, CMD-03: J-01; CMD-02: J-01, J-05 and the
  automated tests; CMD-04: J-02, J-03, 12t T-07; CMD-05: J-04; CMD-06:
  J-03; CMD-07: J-05; CMD-10 to CMD-12: U-06; CMD-20, CMD-21: U-02 and the
  automated tests; CMD-22, CMD-31: U-04; CMD-23: U-05; CMD-30: U-01, R-01;
  CMD-32: U-02; CMD-34: U-03, U-05; CMD-35: U-07.
- Not covered: CMD-33.
- Checked by hand only (never scripted): J-04, U-07, the server of J-05.

## In Bifora

Project files are read by `ProjectCommands`, giving `ProjectCommandGroup`s
of `ProjectCommand`s (BiforaCore); the menu is `ProjectCommandsMenu`
(`ProjectCommandsMenu.swift`). Own commands are `UserCommand`, filled in by
`UserCommandTemplate` from a `UserCommandContext` (BiforaCore); the menu,
their running and Settings → Commands are `UserCommandsMenu` and
`UserCommandsSettingsViewController` (`UserCommandsUI.swift`). Both run
through `MainWindowController.runInConsole` and `openInTerminal`.
