# Bifora test plan

This document lists the checks needed to validate Bifora. It is written
to be followed by a person or by an LLM agent: every test has an identifier,
the steps to perform and the result to expect.

- [How to use this plan](#how-to-use-this-plan)
- [Setup](#setup)
- [Notes for LLM agents](#notes-for-llm-agents)
- [Automated tests](#automated-tests)
- [Manual test cases](#manual-test-cases)
- [Known limitations](#known-limitations)
- [Reporting a failure](#reporting-a-failure)

## How to use this plan

1. Do the [setup](#setup) once: build the app and create the test folders.
2. Run the [automated tests](#automated-tests). They must all pass before
   going on.
3. Walk through the [manual test cases](#manual-test-cases) in order. Each
   area is independent of the others, so areas can be skipped or shared out.
4. Record the outcome of each test as **pass**, **fail** or **blocked** (could
   not be performed), with a note for anything other than a pass.

The **Checked** column says how far each test has been exercised so far:

| Value | Meaning |
|---|---|
| `auto` | The logic is covered by the unit tests in `Tests/`. |
| `scripted` | Exercised inside the running app through the debug hook (see below), with commands sent by code. |
| `never` | Never exercised. Real mouse and keyboard input falls here for every area: all the scripted checks bypass it. |

A test marked `scripted` still needs a person at the keyboard at least once:
the scripted run proves the command works, not that the key or the click
reaches it.

### Safety rules

- Work only inside the test folders created below. The app really copies,
  moves and deletes.
- Never test deletion on anything you care about. Prefer **Move to Trash**
  (F8) to **Delete Permanently** (Shift+F8) unless the test asks for it.
- The app keeps its state in the preferences domain `it.santin.Bifora`.
  Back it up before testing and restore it afterwards (commands below).

## Setup

### Build

Requires macOS 14 or later and a full Xcode (the Command Line Tools alone
cannot build the package).

```bash
Scripts/build-app.sh            # release build in build/Bifora.app
Scripts/build-app.sh debug      # debug build, needed for the scripted checks
open build/Bifora.app
```

The script prints `Creato build/Bifora.app` on success. If the build
fails the previous bundle is left in place: do not test it by mistake.

### Preferences backup

```bash
defaults export it.santin.Bifora /tmp/bifora-prefs.plist   # before
defaults delete it.santin.Bifora                           # after…
defaults import it.santin.Bifora /tmp/bifora-prefs.plist   # …restore
```

### Test folders

```bash
T=/tmp/mc-test
rm -rf "$T" && mkdir -p "$T/left/Docs/sub" "$T/left/Old reports" "$T/left/App.app/Contents" "$T/right/out"
cd "$T/left"
printf 'The budget is in order.\n' > 'final report.txt'
printf 'nothing useful\n'          > Notes.TXT
printf 'BUDGET draft\n'            > Docs/report-draft.md
printf 'detailed budget\n'         > Docs/sub/notes.txt
printf 'hidden budget\n'           > Docs/.secret.txt
printf 'x\n'                       > 'name with [brackets] *star.txt'
printf 'y\n'                       > 'però è così.txt'
head -c 5000    /dev/zero > medium.bin
head -c 2500000 /dev/zero > Docs/large.bin
touch -t 202501010900 Docs/sub/notes.txt
ln -s 'final report.txt' link-to-report
(cd "$T/left" && zip -qr ../right/sample.zip Docs 'final report.txt' && tar -czf ../right/sample.tar.gz Docs)
```

Unless a test says otherwise, the left panel shows `/tmp/mc-test/left` and
the right panel `/tmp/mc-test/right`. Use **Go → Go to Folder…** (Shift+Cmd+G)
to get there.

## Notes for LLM agents

An agent that cannot see the screen or move the mouse can still exercise most
commands through a hook compiled into **debug builds only**. Launch the binary
inside the bundle with these environment variables:

| Variable | Effect |
|---|---|
| `BIFORA_SNAPSHOT=/path/out.png` | After the steps, renders the main window to that PNG and exits. Required to enable the hook. An open settings window is saved as `out-settings.png`, an open Find files window as `out-search.png` (its status line is also printed on stderr). |
| `BIFORA_ACTIONS=step,step,…` | Steps run in order, about half a second apart. Steps are comma-separated, so a step cannot contain a comma. |
| `BIFORA_ANSWERS=a\|b\|c` | Answers, in order, to the text prompts the steps open. `@default` accepts the proposed value. `@bg:` in front of an answer to the prompt of copy, move, pack or unpack presses "In Background" instead of the main button (`@bg:@default`, `@bg:/tmp/x.tar.xz`). A prompt whose field has a list (Connect to Server) prints the list and is saved as `out-prompt.png`; `@forget:<entry>` in front presses Remove from List on that entry, and the next answer goes to the prompt asked again. |

Steps:

| Step | Effect |
|---|---|
| `name:` (any action, e.g. `markAll:`, `copyFiles:`, `findFiles:`, `goParent:`) | Sends that command as a menu would. The names are the `@objc` methods of `MainWindowController` and `AppDelegate`. |
| `type:some text` | Presses those characters. |
| `key:<keyCode>:<mods>:<char>` | Presses a key: `key:36` Return, `key:36:control+shift`, `key:35:control:p`. Add `function` to the modifiers for arrows and F-keys. |
| `toolbar:<id>` | Presses a toolbar button if present and enabled (`toolbar:goBack`). |
| `drop:<copy\|move>:<row name or empty>:<path>\|<path>` | Drops files on the active list or on one of its rows. |
| `locations:` / `location:<title>` | Prints the locations dropdown, with the submenu of each network server (opening it starts reading its shares: list again after a few seconds) / picks one of its items. |
| `bookmarks:` / `bookmark:<title>` | Prints the bookmarks menu / picks one of its items. |
| `tabs:` | Prints the tabs of both panels as their bars show them, each with its tooltip. |
| `bookmarkSettings:` / `bookmarkSettingsRename:<row>` / `bookmarkSettingsTabTitles:` | With Settings → Bookmarks open (`settingsTab:bookmarks`): prints its rows and option / selects a row and clicks Rename / clicks the option of the tab titles. |
| `cloud:` / `cloud=<name>:<online\|local>` / `cloud=<on\|off>` | Prints the cloud mark of each row / gives a made-up state to the files of that name / the setting. |
| `longPress:<name>` / `renameField:` | Holds the mouse button on a row until its name opens in a field / prints the text of that field. |
| `search:<name>\|<text>\|<size>\|<date>` | Fills the Find files window and starts. Size is `mode:value:unit` by menu position (`1:1.5:1` = at least 1.5 KB); date is the position in the date menu. |
| `searchGo:<row>` / `searchFeed:` | Shows one result in the panel / shows all of them in the panel. |
| `settingsTab:<id>` | Opens the settings window on `formats`, `developers`, `language`, `bookmarks` or `terminal`. |
| `git:` | Prints the git state of the active panel: the branch line of the header, then mark, name and description of every row that has one (`git: -` outside a repository). |
| `headerStyle=<style>` | Chooses the Header of Settings → Appearance: `plain`, `soft`, `full`, `zone`, `attached` or `pathStar`. |
| `gitStatus=on` / `gitStatus=off` | Turns the git state on or off, as the Git page of For Developers does. |
| `mark:<name>\|<name>` | Marks exactly those rows of the active panel. |
| `gitMenu:<list>` / `gitMenu:<list>\|<title>\|<title>` | Prints one of the lists of the Git menu (`branches`, `stashes`, `tags`, `remotes`, `worktrees`) as it would open / chooses one of its items by the titles, or their beginnings, that lead to it. Its questions are answered from `BIFORA_ANSWERS`: a text for a name, `yes` to confirm. |
| `console:` | Prints the output pane. |
| `gitStatusText:` | Prints what the git status window shows. While open, the window is also saved as `out-status.png`. |
| `gitStatusFill:` / `gitStatusGo:<path>` | Presses "Show in the Other Panel" / goes to the first file of the status whose path starts so. |
| `cursor:<name>` | Puts the cursor of the active panel on that row; in a history, on the commit with that short name. |
| `rows:` | Prints the header of the active panel, its rows (the cursor marked with `>`) and its status line. |
| `menu:<title>` | Prints the items of a menu of the menu bar and whether each is available now (`menu:Git`). |
| `gitDiffText:` | Prints what the differences window shows. While open, the window is also saved as `out-diff.png`. |
| `gitBlameText:` | Prints what the window of the authors of the lines shows, also saved as `out-blame.png`; `gitBlameClick:<n>` clicks the commit of line n. |
| `gitCommitDialog:` | Saves the commit dialog, as it would open, as `out-commit.png`. The dialog itself is answered from `BIFORA_ANSWERS` (the message; empty cancels; `@amend:` in front ticks the box that amends the last commit). |
| `format:<key>=<value>` | Changes a format (`format:dateStyle=iso`). |
| `operations:` | Prints the operations running in the background, one per line. While open, the operations panel is also saved as `out-operations.png`. |
| `debugSendToBackground:` | Presses "In Background" on the progress sheet of the operation holding the window. A sheet still on the window at the end is saved as `out-sheet.png`. |
| `fkeyMenu:<n>` | Prints the right-click menu of the F*n* button: each item with its shortcut, `+` if available now, `-` if not; a lone `-` is a separator. |
| `fkeyChoose:<n>\|<title>` | Runs that item of the F*n* menu, as choosing it would (`fkeyChoose:6\|Rinomina…`). |
| `fkeyFlags:<mods>` | Holds those modifiers down as a real key press would (`fkeyFlags:shift+option`; `fkeyFlags:` lets them go) and prints the labels of the F-key bar, dimmed ones in brackets. |
| `fkeyPress:<n>` | Clicks the F*n* button with the labels as they are. |
| `wait:<seconds>` / `terminate:` | Pauses / quits through the normal quit path. |
| `quit:` | Quits as the menu does. Use it rather than `terminate:` while operations are running: `terminate:` runs inside a block of the main queue, where the wait for them to stop never ends. Asking to stop them takes `yes` from `BIFORA_ANSWERS`. |

The starting state comes from the preferences, so set it before launching:

```bash
defaults write it.santin.Bifora leftTabs  -array '{path="/tmp/mc-test/left";sort="name:asc";}'
defaults write it.santin.Bifora rightTabs -array '{path="/tmp/mc-test/right";sort="name:asc";}'
defaults write it.santin.Bifora activeIsRight -bool false
defaults write it.santin.Bifora language en      # it, en or system
BIFORA_SNAPSHOT=/tmp/out.png BIFORA_ACTIONS='markAll:,wait:0.5' \
  build/Bifora.app/Contents/MacOS/Bifora
```

Things an agent must know:

- **Check the build is a debug one** (`strings` on the binary shows
  `BIFORA_SNAPSHOT`). A release build ignores the variables, opens as a
  normal app and never exits.
- **`App non attiva` on stderr** means the app could not come to the front
  (screen locked, user busy elsewhere). Commands sent by name still work;
  simulated keys and menu shortcuts are not reliable in that run.
- **A modal dialog freezes the run.** A conflict or error dialog raised by a
  copy or move blocks the remaining steps and the final exit. Choose
  destinations and names that cannot collide, and kill the process if it
  happens.
- **Operations finish fast on a local disk.** Copies on the same APFS volume
  are clones and zip packing of a few hundred MB takes a second or two: to
  catch one while it runs, pack random data into a `.tar.xz`
  (`head -c 250000000 /dev/urandom > big/data.bin`). The run ends with
  `exit(0)` even while operations are running, leaving a hidden partial
  archive (`.XXXXXXXX-name.tar.xz`) next to the destination: delete it.
- **Do not script deletion.** A panel whose folder cannot be opened falls
  back to an ancestor, possibly the home folder. For the same reason the
  question for an item that cannot go to the Trash is answered "Skip" in a
  scripted run, with a `cestino:` line on stderr.
- **A network share that stopped answering hangs any command touching it**,
  even `ls`. Check with `timeout 5 ls /Volumes/<share>` first.
- **Copies are slower the first time a file is read** on a Mac with an
  endpoint security product (Microsoft Defender): each file is scanned when
  Bifora opens it. Apple's own tools such as `ditto` are not, so they are no
  fair benchmark.
- **Some folders are off limits** to a process started from a sandboxed or
  unprivileged session: `~/Library/CloudStorage` (OneDrive, Proton Drive…)
  and the Finder's sidebar lists return "Operation not permitted".
- The interface texts are Italian in the source and translated at run time;
  with `language=en` menus and messages are in English.

## Automated tests

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer   # if xcode-select points at the Command Line Tools
swift test
```

Expected: every test passes. They cover the core module (no user interface):

| Area | What is checked |
|---|---|
| File items and directory loading | Names and extensions, hidden files, sorting with folders first, wildcards. |
| Transfer plan | Destination typed as folder, new name or relative path; refusing a copy onto itself or into itself, also through a symbolic link. |
| File operations | Copy, move, rename (also case-only), merge of folders, conflicts (skip, overwrite, all, cancel), errors, trash, permanent delete, cancellation, tree size. A tree of hundreds of files in nested folders with an empty folder, a hidden file and a link, with progress that never goes back and ends at 100%; named pipes made anew; a move done file by file (as across volumes) keeping the dates of the folders. An item that cannot go to the Trash: the question (skip, delete, delete all, cancel) and nothing deleted without one. |
| Shell | Quoting of names, plain text from terminal output, running a command, exit codes, `cd` tracking, syntax errors, empty standard input, large and non-ASCII output, stopping a command, ending it at once (when Bifora quits) even if it ignores Ctrl+C, background jobs, command history, the script for "run in Terminal" and how each known terminal is started on it. |
| Archives | Recognising archives, parsing listings, missing folders, create/list/extract for zip, tar, tar.gz and 7z with awkward names, path inside an archive, cache refresh, failures and cancellation; a zip encrypted with AES-256 by Bifora, its names listed without the password and its contents not stored in clear, extraction refused without the password and with a wrong one, done with the right one, a plain zip not minding a password, encryption refused for a 7z. Members added, replaced and removed in zip, tar, tar.gz and 7z (an empty archive when nothing is left), the archive unchanged after a failure or a cancel and nothing left behind, read-only formats refused, a protected zip still protected after a change. |
| Places | Names of cloud folders, finding them, each once whatever links lead to it, accounts named only when a service has several, the name of the folder of a drive and of no other, which drive a folder is in, network server addresses, typed server addresses, WebDAV addresses in every spelling, one already encoded kept as it is, the folder of a SharePoint page. |
| Cloud files | Only in the cloud, on this Mac, nothing to say (folders, links, files elsewhere); which folders are of the cloud, through links too. |
| Localisation and formats | Language choice, every text has an English translation with the same arguments, date styles, thousands separators, sizes abbreviated and in bytes. |
| Linked folders | A folder opened through a link (and a link to a link) listed under the link, a link to an application, a broken link; searches, comparison and disk space in it; a selected link copied as context and uploaded; in a repository, a link that leads out of it searched and copied as context. |
| Search | Name patterns, whole tree, subfolders, hidden files, content (case, read boundaries, UTF-16), size and date filters, cancellation. |
| Comparing and synchronizing folders | Rows on one side, newer, equal, of different size, a file against a folder, folders on one side with what they hold, without subfolders, by content, dates ignored, two seconds and one hour apart, hidden files and name patterns, symbolic links by target, names in either Unicode form and with other capitals, cancellation. Actions proposed for each direction and for a mirror, which actions a row allows, a whole folder as one step and a partial one made at the destination, copies both ways with deletions, a file replacing a folder. The marks of Compare Folders between two panels. |
| Bookmarks | Naming, no duplicates, move, rename, change path, remove, saving and loading. |
| Recent changes | The moment from which changes count (period or mark), files changed after it, folders with a change deep inside, a file removed, changes inside `.git` left out, the limit of entries looked at. |
| Copy as Context | Markdown with a fence longer than any run of backticks inside, XML in `<document>` tags, paths from the base or whole outside it, each file once; outside git hidden files and the folders of dependencies left out, inside git ignored files left out of folders but kept when chosen; binary, too large and over the limit left out with their reason. |
| Search in files | Lines found with the lines around, without repeating them; binary files left out; case, whole word, file patterns, regular expressions and a broken one, plain text taken literally; ignored files skipped in a repository and outside one, all files when asked, paths from a subfolder; the limit of matches and a search cancelled. |
| Secrets | Names of secrets (`.env` and its variants, SSH keys, certificates, credentials, password databases) and look-alikes that are not (`.env.example`, public keys, Keynote files); keys and tokens of AWS, GitHub, OpenAI, Anthropic, Slack, Google, Stripe and private keys found in text; folders searched through with `.git` and dependencies left out; large files judged by their name only. |
| Merge conflicts | Conflicts read from git's markers, with the common ancestor when git writes it (diff3), their labels and the text around them; a file without markers or with one never closed refused; each conflict resolved with ours, theirs or both in either order, those not chosen keeping their markers; Windows line endings and the last newline kept. |
| Docker | `docker://` addresses read and written, told apart from a server of the same name; listings of GNU and BusyBox `ls` with links (their target left out), devices, spaces, dates of this year and older; a whole tree from `ls -R` with odd names (`:` inside and at the end); running containers from `ps`, one name of several; the time zone of this Mac for a container without zone files; `docker` found before `podman` in the PATH and where the apps put it, a link left by an app removed not taken. |
| Git compare | A branch, tag or commit found by name, a wrong one refused; the files changed, removed and added since it, untracked ones included, under a folder or in all the repository; a file as it was there, or none when it was not. |
| Spotlight | The query of the form: a name anywhere or as a pattern, several names, the text inside (with or without case), size and dates; nothing to find refused; in a folder or on the whole Mac; hidden paths and subfolders filtered as the form says. |
| Attributes | Bits set and cleared, the others kept; tags added and removed in their order; what files share (dates, each bit, owner, group, the tags of all and of some); dates, bits and tags written, into folders only when asked, inside first; a file given to another group of one's own; giving it to root refused as needing an administrator; the arguments of `chown` (owner, group or both, into folders without following links, paths after `--`); the users of the Mac with root and its groups, without the accounts of services. |
| Recent folders | The latest first, each once, up to the limit; paths made standard; servers by their address and back to a URL; the list cleared. |
| Quick filter | A text found anywhere in the name, whatever the capitals and accents; `*`, `?` and `;` as patterns; an empty filter keeps everything. |
| Command line | The program told apart from the app (the `bifora` name, options short and long, a path, but not the `-Key value` pairs of AppKit and Xcode, nor `--mcp` and `--from-cli`); sides, paths relative to the folder of the terminal, `~`, `sftp://`, `--left=`, `--`, `-s`, `--view file:line`, `--compare`, help, version, wrong options and missing values; the request kept as JSON. The link: the folders of the PATH chosen in order, the link found, made, replaced, and a real file under its name left alone. |
| User commands | Every placeholder filled and quoted (spaces, a quote in a path), `{{` and `}}` kept as braces, a lone `{` left alone; a question of `{ask:…}` asked once however often it appears, its cancel stopping the command; what is missing (no file, no other folder, no repository) and unknown placeholders named; a dotfile without an extension; the list kept as JSON. |
| Project commands | The scripts of package.json in the order written (escaped quotes, other objects around them), the manager chosen by `packageManager` or by the lock file; Makefile targets with their `##` comments, without special targets, patterns, variables and recipes; justfile recipes with their comments, without settings, aliases, private ones and those that need arguments; the executables of a Package.swift; Cargo, Go (run only with main.go) and .NET (each project named when there are several); the groups of a folder and of those above it up to the top of the repository, only the folder without one. |
| MCP | The protocol as an agent speaks it: the handshake with the version asked (or the latest), notifications without a reply, the list of the seven tools with their schemas, a call handed to the app and its failure given as a result, unknown tools and methods, bad JSON, the loop until the input ends. The socket: in a folder of this user with mode 700, itself 600, one call a connection, eight at once, nothing there once stopped; a folder of someone else refused. |
| Disk space | Bytes on disk of every folder of a tree read once, the folders of a level largest first, what goes to the Trash taken off every folder that held it; build folders found only next to the file of their project (`node_modules`, `.next`, `.build`, `target` of Cargo, `bin` and `obj` of .NET, `__pycache__`, `.venv` with `pyvenv.cfg`), not inside `.git` nor inside one found, the same names elsewhere left alone; Xcode's DerivedData under a given home, the name of its projects; a folder where git keeps files recognised. |
| SFTP | Addresses typed in every form and as URLs, parent and child folders; listings of `sftp` with dates of this year and of others, links, hidden files; paths escaped so that spaces, quotes and `*`, `?`, `[` are taken literally. On a private ssh server started by the test: connecting, home folder, listing, download and upload of files and folders with awkward names, rename, new folder, deleting folders with what they hold, a missing folder; folders read a level at a time, copies planned file by file (the places taken found first, files and folders that cannot replace each other left out, the sources of a move removed deepest first), each command of a batch followed as it starts; a passphrase asked through `SSH_ASKPASS`, and a connection refused without the right key. |
| Servers without SFTP | Names quoted for `sh` whatever they hold; the lines an upload begins with, a name with a line break refused; what the login shell prints before the marker left out, the marker split between chunks, the executable letter. On a private ssh server with no SFTP subsystem: SFTP chosen when there is some, the shell when not (and kept by a sibling connection); home folder, listing with awkward names and dates right to the minute in UTC, a missing folder; download of files and folders with the executable bit and the date, upload of a large file and a folder with permissions and date, progress growing within a file; tree, places taken, rename (a taken name refused), new folder, delete, and the sources of a move removed. |
| Kubernetes | The address of a pod kept in a URL and read back (a context with `:` and `/`, namespace, container, folder), its title and the address shown; children, parents and the server keep the pod; Docker and SFTP addresses as before. The pods kubectl lists, sorted, with their containers and phase; names of contexts; the patterns of production contexts. The arguments of kubectl: context, namespace, container, `-i` and `-t`, the terminal in the folder with bash or sh. On a real cluster, when `BIFORA_TEST_KUBECONFIG` names its config: contexts, pods, listing, tree, download of a file and a folder, upload with permissions, rename (a taken name refused), delete, a missing folder. |
| Kubernetes tools | The arguments of logs (following, or the previous container), port-forward, helm template, the ConfigMaps and Secrets of a namespace, diff and apply with `-k` for a kustomization and `-f` for files; ports typed as `8080:80` or one number, wrong ones refused. ConfigMaps and Secrets read from JSON (a Secret's values and binaryData decoded, other kinds left out), the address of their folders, their connection refusing to write. |
| Saved servers | Where a saved server goes (user, port, folder) and its title and address; the same server whatever the folder, not with another user or port nor a container; its key as `-i` with `~` expanded, none when empty; a missing or wrong server, user, port or folder refused; groups in order (no group first) and names within them; a free name for a copy; kept as JSON and read back, fields missing from an older Bifora left empty. |
| Terminal on servers | Whether a server takes commands: with SFTP, with only its shell, and with only SFTP (and a sibling connection knows it); the ssh that opens a shell there with a terminal, in the folder, port and quoting included; `docker exec -it` in the folder of a container. |
| Commands on servers | A line run with `sh` on a server (the command output mode): what the login shell prints before the start mark left out, marks cut between pieces, the folder a `cd` ended in, an exit with no folder, a connection that never started shown whole, the folder quoted in the script; on private ssh servers with and without SFTP, output and errors in order, the folder after `cd`, an exit code, a missing folder; a server with only SFTP refused. |
| Terminal shell | The startup files of zsh, run by a real login and interactive zsh: the user's `.zshenv`, `.zprofile`, `.zshrc` and `.zlogin` read in order from their `ZDOTDIR`, the folder reported with OSC 7 at the prompt (accents and spaces encoded), `ZDOTDIR` the user's again at the end; the folder read back from a report; the environment (TERM, LANG kept or set, the user's ZDOTDIR); the `cd` typed into the shell. |
| Agents | The known agents and their commands, a command with options not taken for one of them; the folder of the panel or the top of the repository; the script starts the command in the folder. |
| Go to file | Letters in order and not, capitals and spaces ignored, letters across folders; the file name before the folders, letters in a row before scattered ones, a shorter path first; the limit of results. |
| Checksums and utilities | MD5, SHA-1, SHA-256, SHA-512 of known texts and of an empty file, a file read in several pieces with progress, cancelled; checksums compared whatever their capitals and spaces; files of checksums in the GNU and BSD forms with comments and bad lines; executable bits added where reading is allowed and taken away; relative paths between folders. |
| Multi-rename | Masks with the name, letters of it, the extension, the counter (start, step, digits, negative), the folder and the date; unknown and unclosed placeholders left as written; plain and regular-expression replacement with groups, case and its absence; small, capital, first-letter and word capitals; conflicts between new names, with files on disk, with names that cannot be, a broken regular expression; names swapped, capitals changed, undo, a file gone in the meantime. |
| Editors | How each kind of editor opens a file at a line: `vscode://` URLs with spaces escaped, TextMate's `txmt://` with the file URL inside, `xed --line`, a JetBrains executable with `--line`, a tool missing from the bundle and an unknown editor falling back to opening the file. |
| Themes | Colours read from `#RGB`, `#RRGGBB` and `#RRGGBBAA` and written back, wrong ones refused; the ready-made themes (System with no colours of its own, the others with a light and a dark colour for every part), the role of each kind of code; names coloured by the first rule they match, folders never; own themes kept as JSON and read back; a theme imported from a file, alone or in a list, given a new id and a name, without unknown parts and unreadable colours; free names for copies. |
| Viewer and comparison of files | Text told from binary data, the encoding guessed (byte order marks, UTF-8 cut at the end of a sample, Windows Latin 1), bytes decoded without losing the rest of the text, characters cut in two kept for later, line endings, lines split; the index of the lines of a large file read in pieces; the language of a file from its name; colours of code (comments, strings over several lines, escapes, numbers, keywords, `#` in a shell), of JSON keys, YAML, INI sections, XML tags, Markdown, patches and logs; JSON laid out with keys in order and empty containers kept, binary property lists as XML; Markdown read into blocks (headings, paragraphs, numbered and nested lists, quotes, code with its language, rules, tables with a header) with bold, italic, code, struck text and links, pictures written as Markdown and as HTML with their width, the names headings are linked by, a line break inside a paragraph as a space; hexadecimal rows; two texts lined up (changed, added, removed lines, runs of differences, whitespace ignored), the changed part of a line, the first byte where two files differ. |
| Git | Parsing of `git status` (branch, upstream, changes, renames, conflicts, untracked, ignored), state of any path and of the folders above it, finding the repository from a subfolder, a linked working tree and a stray `.git`; on real repositories: changes, ahead/behind, conflicts, detached HEAD, and that reading the state writes nothing. Staging files, folders and deletions, names with `*` and `[`, unstaging (also before the first commit), commit with what is staged, nothing to commit, a hook that refuses, conflict markers refused by every way of staging, a merge that changes nothing completed, a merge seen in a linked working tree, differences staged, not staged and of an untracked file. Parsing of the log, history of the repository, of a file, of a folder and through a rename, a repository with no commits, a commit exported as an archive and read back, a commit as a patch. Remotes listed, added, changed, removed, and names that git would read as options refused; push (first, later, refused, with no remote to go to), fetch, pull, a command cancelled; branches listed, created, switched (also refused over changes), deleted (merged, unmerged, forced), a branch of a remote followed; worktrees listed (parsed and on a real repository, also from a linked one), added with a new and an existing branch, refused for a branch checked out elsewhere and for names read as options, removed (refused with changes until forced), pruned once their folder is gone; changes stashed with new files, shown, applied, popped, dropped. A repository made in a folder (first branch, `.gitignore` added only if missing), the folder name of a clone from its address, a clone made, refused where something exists and from an address that is not there; ignore patterns for names with `*`, `[`, `\`, trailing spaces, written once and read back by git. |

## Manual test cases

### 1. Launch and layout

| ID | Steps | Expected | Checked |
|---|---|---|---|
| L-01 | Launch the app. | One window with two file panels side by side, a toolbar, a command line and a row of F-key buttons at the bottom. One panel has a highlighted path header: it is the active one. | scripted |
| L-02 | Drag the divider between the panels; resize the window; quit and relaunch. | Window size and divider position are restored. | never |
| L-03 | Open a folder with a very long path in one panel. | The path is cut at its start; the divider does not move. | scripted |
| L-04 | Make the window as narrow as it goes. | Nothing overlaps; long names, tab titles and paths are truncated. | never |

### 2. Navigation

| ID | Steps | Expected | Checked |
|---|---|---|---|
| N-01 | Move the cursor with ↑ ↓, Home, End, Page Up, Page Down. | The cursor moves accordingly and stays visible. | never |
| N-02 | Press Return on `Docs`; then Backspace. | Enters the folder; Backspace returns to the parent with the cursor on `Docs`. | scripted |
| N-03 | Press Return on `..`. | Goes to the parent folder. | scripted |
| N-04 | Press Tab. | The other panel becomes active. | scripted |
| N-05 | Enter two folders, then Option+← twice and Option+→ once. | Back and forward walk the history of that tab. Toolbar Back/Forward are enabled only when there is somewhere to go. | scripted |
| N-06 | Press Return on `final report.txt`. | The file opens in its default app. | never |
| N-07 | Press Return on `App.app`; then Ctrl+Page Down on it. | Return launches it as an app would (or does nothing harmful); Ctrl+Page Down enters it as a folder. | never |
| N-08 | Go → Home, Desktop, Documents, Downloads, Applications, Volumes, Disk Root. | Each goes to that folder (macOS may ask permission the first time). | never |
| N-09 | Go → Go to Folder…, type `~/Library` and a path to a file. | A folder is opened; a file opens its folder with the cursor on it. A wrong path shows an error and the panel stays where it was. | never |
| N-10 | Panels → Swap Panels (Cmd+U); Panels → Target = Source (Cmd+E). | Folders are exchanged; the other panel shows the same folder as the active one. | never |
| N-11 | Create a file in the shown folder from the Terminal. | The list updates by itself within a second. | never |
| N-12 | Delete the shown folder from the Terminal. | The panel falls back to the nearest existing ancestor. | scripted |
| N-13 | Press Return on `link-to-report`. | Opens the target of the link. | never |
| N-14 | The Dock icon's menu, the active panel in a repository with changes. | What Is Going On shows the branch and the number of changes (and the operations in the background, if any); Open, then Go To with Recent Folders, Bookmarks and Places (favourites, disks, SFTP servers, containers) and Go to Folder…. | scripted |
| N-15 | From the Dock menu: New Tab on the Right; a place; a place with Option; a recent folder. | A tab on the right on its folder, made active; the place in the active panel; with Option in the other one. | scripted |
| N-16 | Folder of the Front Finder Window, with a Finder window open, with none, and with the permission refused. | The folder (or the Desktop) in a new tab; refused, a message points to Privacy & Security → Automation. | never |
| N-17 | New Bifora Window. | Another Bifora opens beside this one. | never |
| N-18 | Return on links to a folder (absolute, relative, to another link, to `/etc`); enter a subfolder; Backspace twice. In the linked folder: create a file from the Terminal, copy files in and out, New Folder. | The folder opens under the path of the link and follows changes; Backspace goes back to where the link is, with the cursor on it. | scripted |

### 3. Marking files

| ID | Steps | Expected | Checked |
|---|---|---|---|
| M-01 | Press Space on a file, then on a folder. | The item turns red (marked) and the cursor moves down; on the last row it stays. On a folder its total size is computed and shown. Space on a marked item unmarks it and moves down. | scripted |
| M-02 | Press Insert (or Shift+↓) repeatedly. | Each press marks the item and moves the cursor down. | never |
| M-03 | Cmd+click some rows. | Each click toggles the mark of that row. | never |
| M-04 | Cmd+A; then Shift+Cmd+A. | Everything is marked; then nothing is. The status line shows the count and size of the marked items. | scripted |
| M-05 | Selection → Select Group…, type `*.txt`. | Only matching names are marked. Deselect Group… removes them. | scripted |
| M-06 | Selection → Invert Selection. | Marked and unmarked items swap. | never |
| M-07 | Mark some items and change folder. | Marks are cleared. | scripted |

### 4. Sorting and hidden files

| ID | Steps | Expected | Checked |
|---|---|---|---|
| V-01 | Click each column header twice. | The list sorts by that column, ascending then descending; folders stay first; `..` stays at the top. | never |
| V-02 | View → Sort by Name / Extension / Date / Size (Ctrl+F3–F6). | Same result as clicking the headers; the menu shows a check on the current key. | scripted |
| V-03 | View → Show Hidden Files (Shift+Cmd+.). | `.secret.txt` appears in `Docs`, dimmed; toggling hides it again. The toolbar eye icon follows. | scripted |
| V-04 | Quit and relaunch. | Sort order per tab and the hidden-files setting are restored. | scripted |
| V-05 | Right-click a column header of the left panel; tick Permissions, Owner, Group and Link Target. | The columns appear in the left panel only, in every tab of that side; the right panel does not change. Permissions read as in `ls -l` (`@` for extended attributes, `+` for an ACL); a broken link shows its target in orange. Name cannot be unticked. | scripted (columns given at launch; not the click) |
| V-06 | Sort by each new column (click its header twice). | Folders stay first; files sort by the value shown, ascending then descending. | auto (permissions) |
| V-07 | Drag a header to another place; widen a column; quit and relaunch. | Order and widths are kept for that side. Name and Git cannot be moved, and nothing can be dropped before them. | never |
| V-08 | Header menu → Copy to the Other Panel; then Restore Default Columns. | The other side gets the same columns and widths; the defaults are Extension, Size and Modified again. | never |
| V-09 | Open a git history (or an archive) with extra columns shown. | A history shows only subject and date; in an archive the extra columns stay empty. | never |
| V-10 | Narrow a column until its values are cut (`…`), then rest the mouse on one; do the same on a value that fits. | The cut value shows whole over its cell, in the same colour; one that fits shows nothing. The same in Find Files, Synchronize Folders, Git Status and the other lists of the app. | never |
| V-11 | Open a folder of iCloud Drive with files downloaded and not; the same in OneDrive or another service. Rest the mouse on the icons. | Blue cloud on files only in the cloud and on folders never opened, green tick on files on this Mac, nothing on other folders; the tooltip of the icon says so. Nothing is downloaded. | scripted (iCloud only) |
| V-12 | In such a folder, download a file from the Finder, then remove the download. | The mark changes by itself within a few seconds, the cursor stays. | scripted (made-up states) |
| V-13 | Settings → Appearance, Theme: turn the marks off and on. | They go and come back at once in both panels. | scripted |

### 5. File operations

Unless stated, the destination is the folder of the other panel.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| F-01 | F5 on a file, accept the proposed destination. | The file is copied; both panels refresh. | scripted |
| F-02 | Mark several files and a folder, F5. | All are copied, folders with their content. Marks are cleared. | scripted |
| F-03 | F5, type a new file name instead of a folder. | The file is copied under the new name. | auto |
| F-04 | F5 on a file that already exists at the destination. | A dialog offers Overwrite, Overwrite All, Skip, Skip All, Cancel, and shows size and date of both files. Each choice does what it says. | auto |
| F-05 | F6 on a file. | The file is moved. | scripted |
| F-06 | Shift+F6 on a file; change only the case of a letter. | The file is renamed; the base name is preselected in the prompt. | scripted |
| F-07 | F7, type `a/b/c`. | The nested folders are created; the cursor goes to `a`. | scripted |
| F-07a | F7 with the name of a folder, or of a file, that exists; Shift+F6 on a folder, to the name of another folder. | "… already exists" both times; nothing is made, and the two folders are not merged. | scripted |
| F-08 | F8 on a file, confirm. | The file goes to the Trash (check in the Finder). | never |
| F-09 | Shift+F8 on a test file, confirm. | The file is deleted for good, after a warning that it cannot be undone. | never |
| F-10 | Copy a folder into itself or a file onto itself. | Refused with a clear message; nothing is lost. | auto |
| F-11 | Copy a large folder (hundreds of MB). | A progress sheet appears after a moment, shows the current file, and Cancel stops the copy. | never |
| F-12 | Copy to a folder you cannot write to (e.g. `/System`). | An error dialog per file with Skip, Skip All, Cancel. | never |
| F-13 | F3 on a file; move the cursor with the arrows. | A Quick Look preview opens and follows the cursor. F3 again closes it. | never |
| F-14 | F4 on a text file. | It opens in the default text editor. | never |
| F-15 | Cmd+C on files, then Cmd+V in the other panel. | The files are copied there. They can also be pasted in the Finder. | never |
| F-16 | File → Show in Finder; File → Copy to Clipboard → Copy Path. | The Finder shows the item; the clipboard holds its full path. | never |
| F-17 | Right-click a file. | A context menu with the same commands appears and works. | never |
| F-18 | Click each F-key button at the bottom. | Same effect as the key. | never |
| F-18a | Right-click each F-key button (and Control-click one). | A menu with what the key does alone, then with Shift and Option, then with Control: F2 Refresh, Compare Folders (⇧F2), Volumes of the Right Panel (⌥F2); F6 Move/Rename, Rename (⇧F6), Sort by Size (⌃F6) and so on. Items that cannot be used now are dimmed; choosing one runs it. | scripted |
| F-18b | Hold Shift, then Option, then both, then Command; click F6 while holding Shift. | With Shift the bar reads F2 Compare Folders, F6 Rename, F8 Delete Permanently and the other keys are dimmed; with Option F2 Volumes of the Right Panel, F3 Show Diff, F5 Pack, F7 Find Files; with both all dimmed; Command and Control leave the labels alone. Shift+click on F6 renames. Letting go restores the labels, also when a dialog opened meanwhile. | scripted (keys pressed by hand: never) |
| F-19 | F8 on a file of a volume without a Trash (a network share, or a FAT disk image with a plain file called `.Trashes` at its root). | After the usual question, a second one: the item cannot go to the Trash; Skip (the default, Return), Delete, Delete All, Cancel. Skip leaves the file; Delete All does not ask again for the other items. | auto (core) |
| F-20 | Copy and move across volumes a folder of about 25,000 items in nested folders with hidden files, links, a hard link, a named pipe, a read-only folder, a locked file, an app bundle and names with accents and emoji. | The copy is identical (contents, permissions, dates of files and folders, extended attributes, flags). The move leaves behind only what cannot be removed (the locked file, the contents of the read-only folder), with an error each. | scripted |
| F-21 | Copy onto a volume with too little space. | An error "No space left on device" for the file that does not fit, with Skip, Skip All, Cancel; no truncated file stays behind. | scripted (core) |
| F-22 | Hold the mouse button still on a file such as `nota.txt` for about a second; type a name and press Return. Again on a folder, and press Esc; again, and click another row. Then a quick click, and a press followed at once by a drag. | The name opens in a field over the row, only `nota` selected; Return renames it and the cursor follows it; Esc and the click elsewhere leave the name as it was. The quick click only moves the cursor; the drag drags. On `..`, in an archive or a history nothing opens. | scripted (press, Return, Esc; click elsewhere and drag never) |

### 6. Tabs and saved state

| ID | Steps | Expected | Checked |
|---|---|---|---|
| T-01 | Cmd+T. | A new tab on the same folder opens in the active panel. | scripted |
| T-02 | Cmd+Return on a folder. | The folder opens in a new tab. | scripted |
| T-03 | Ctrl+Tab, Ctrl+Shift+Tab; click a tab. | The selected tab changes; each tab keeps its own folder, cursor, marks, sort order and history. | scripted |
| T-04 | Cmd+W; the × on a tab; middle-click a tab. | The tab closes. The last tab cannot be closed. | scripted |
| T-05 | Option+Cmd+W; right-click a tab. | The other tabs close; the context menu offers Duplicate, Close, Close Others. | scripted |
| T-06 | Open several tabs on both sides, quit, relaunch. | All tabs come back with their folders, sort orders, selected tab and active panel. | scripted |
| T-07 | Remove a folder shown in a background tab, relaunch. | That tab opens the nearest existing ancestor. | scripted |
| T-08 | Open nine tabs in one panel. | Tabs shrink and truncate; the panel does not widen. | scripted |
| T-09 | Drag a tab along its bar, before the first and after the last; drop it where it was. | A line shows where it goes; the tabs are reordered, the dragged tab stays shown; dropped in place, nothing changes. | scripted, and by mouse |
| T-10 | Drag a tab onto the other panel's bar; again with Option; drag the only tab of a panel. | Moved there at the line, with its folder and sort order, shown, and that panel active; with Option, copied; the only tab is copied. | scripted, and by mouse (move) |

### 7. Locations dropdown

| ID | Steps | Expected | Checked |
|---|---|---|---|
| D-01 | Open the dropdown at the left of the tabs (Option+F1 / Option+F2). | Sections: Volumes (with free space), Cloud, Favourites, Network. | scripted |
| D-02 | Pick another volume, browse, pick the first volume again. | Each volume returns to the last folder visited on it. The dropdown shows the volume the panel is in. | scripted |
| D-03 | Mount and unmount a disk or disk image. | The list updates. | never |
| D-04 | Pick iCloud Drive, OneDrive, Proton Drive or another cloud entry. | The panel shows that folder (macOS may ask permission); the dropdown shows the cloud drive, not the disk. OneDrive appears once, also with the link `OneDrive` beside `OneDrive-Personal` in `~/Library/CloudStorage`. The tab reads OneDrive, iCloud Drive and so on, its tooltip the full path; in a subfolder it reads the subfolder's name. | scripted (OneDrive and Proton Drive: in a home made for the test) |
| D-05 | Pick each favourite. | The panel goes there. | scripted |
| D-06 | Open the dropdown on a network with file servers. | Servers appear under Network a moment after opening (macOS asks permission for the local network the first time). This Mac is not listed. | scripted |
| D-07 | Pick a server; log in. | macOS asks for credentials and share; once mounted, the panel shows the new volume. | never |
| D-08 | Connect to Server…, type `smb://server/share`, `server/share`, `\\server\share`, and nonsense. | The first three connect; nonsense is refused with a beep. | auto |

### 8. Command line

| ID | Steps | Expected | Checked |
|---|---|---|---|
| C-01 | With the focus in a panel, type `ls -la`. | The text appears in the command line; the panel keeps the focus. | scripted |
| C-02 | Press Return. | The command runs in the folder of the active panel; its output appears in a pane above the command line. | scripted |
| C-03 | Type `cd Docs` Return; `cd ..` Return; `cd /tmp && ls` Return. | The panel follows every change of folder. | scripted |
| C-04 | Ctrl+Return on a file with spaces in its name. | The name is inserted, quoted. | scripted |
| C-05 | Ctrl+Shift+Return; Ctrl+P. | The full path of the file; the folder of the panel. | scripted |
| C-06 | Run `false`; run `nonexistent-command`. | The pane shows the exit code in red; the shell's own error message for the second. | scripted |
| C-07 | Run `sleep 30; echo after`, then Ctrl+C or the Stop button. | The command stops at once; `after` is not printed; the pane says it was interrupted. | scripted |
| C-08 | Cmd+L, run two commands, press ↑ twice, ↓ once. | The history is walked; the line being typed is not lost. History survives a relaunch. | scripted |
| C-09 | Esc with text; Esc again; Backspace with text; Space with an empty line. | Clears the line; closes the output pane; deletes one character; marks the file. | scripted |
| C-10 | Type a line longer than the field without giving it the focus. | The end of the line stays visible. | scripted |
| C-11 | Shift+Return with a command; Commands → Open Terminal Here. | A window of the terminal chosen in the settings (Terminal by default) opens in the folder and runs the command; the window stays open. | never |
| C-12 | Run a command that uses one of your shell aliases or tools installed with Homebrew. | It works as in the Terminal. | scripted |
| C-13 | Uncheck Commands → Type into the Command Line from the Panels, type a letter in a panel. | The cursor jumps to the first file starting with it instead. | scripted |
| C-14 | Quit while a command is running. | The command is stopped; no orphan process is left (`pgrep`). | scripted |
| C-15 | Run `yes` and stop it after a few seconds. | The app stays responsive; the output pane does not grow without limit. | never |

### 9. Toolbar

| ID | Steps | Expected | Checked |
|---|---|---|---|
| B-01 | Click every toolbar button. | Each does what its tooltip says. | scripted |
| B-02 | Go to `/`; start in a fresh tab. | Up is dimmed at the root; Back and Forward are dimmed without history. | scripted |
| B-03 | Right-click the toolbar → Customize Toolbar…; add and remove buttons; relaunch. | The sheet lists every available button; the arrangement is remembered. | never |
| B-04 | View → Hide Toolbar / Show Toolbar. | The toolbar hides and comes back. | never |

### 10. Archives

| ID | Steps | Expected | Checked |
|---|---|---|---|
| A-01 | Press Return on `sample.zip` and on `sample.tar.gz`. | The archive opens like a folder; the header shows the path inside it. | scripted |
| A-02 | Enter `Docs` inside the archive; Backspace out to the real folder. | Navigation works as in folders, including back/forward and tabs. | scripted |
| A-03 | Mark files inside the archive and press F5. | They are extracted to the other panel, with the usual conflict questions. | scripted |
| A-04 | Option+F9 on an archive. | The whole archive is unpacked into the chosen folder. | scripted |
| A-05 | Mark files and a folder, Option+F5; try `.zip`, `.tar.gz`, `.7z`; try `.rar`. | The archive is created with that format; `.rar` is refused as unsupported. | scripted (zip) |
| A-06 | Option+F5 on one folder named `Nuwa.Lindale.App`. | The name proposed is `Nuwa.Lindale.App.zip`. | scripted |
| A-07 | With `box.zip` open in the other panel, F5 a folder and a file; F5 the file again. | They are added to the archive; the second time Bifora asks before replacing it, and the file is there once. | scripted |
| A-08 | Inside the archive, F8 on a file; F6 on another. | The first is deleted after a confirmation that says it is for good; the second lands in the other panel and is gone from the archive. | scripted |
| A-09 | F5 into a `.rar` open in the other panel; F8 inside it. | Both are refused with "This archive can only be read…". | never |
| A-10 | On an SFTP server, Return on a `.zip`; enter a folder of it; `..` twice. | The header shows the archive's address on the server; the last `..` lands in the server's folder with the cursor on the archive, and the copy on this Mac is gone. | scripted (copy only) |
| A-11 | Option+F5 onto an archive that already exists. | Asks before replacing it. | never |
| A-12 | Inside `box.zip` try Shift+F6 and F7; F8 on a file, F6 of a file to the other panel, F4 and a save. Then F5, F8 and Cmd+V inside a `.rar` or `.jar`. | Shift+F6 and F7 are refused ("This archive can only be read…" says why); F8 deletes for good after a question that says archives have no Trash; F6 extracts the file and takes it out of the archive; F4 edits a temporary copy. In the `.rar` and `.jar` every change is refused with the same message. | never |
| A-13 | Press Return on a file inside an archive; F3 on it. | A temporary copy opens in its app; Quick Look shows it. | never |
| A-14 | Press Return on an archive that is inside an archive. | It is entered in turn. | scripted |
| A-15 | File menu with the cursor on `game.pak` (a zip renamed); Shift+Cmd+Down on it; then on `notes.dat` (plain text); on a folder; Ctrl+Page Down on a `.docx`. | The item reads Open as Archive on a file and Show Package Contents on the folder; `game.pak` and the `.docx` are entered as archives; on `notes.dat` a message says it is not in a format Bifora can read, and the panel stays. | scripted (all but the .docx) |
| A-16 | Open a damaged or fake `.zip`. | A message says it cannot be read; the panel stays put. | auto |
| A-17 | Open an archive with thousands of entries, and a protected 7z. | The first lists (after a pause on first open); the 7z cannot be read, and a message says so. | never |
| A-18 | Quit with a tab inside an archive; relaunch. | The tab reopens inside the archive. | scripted |
| A-19 | A zip protected by a password (`zip -P` or AES): Option+F9 with a wrong password, then the right one. | The names are listed without a password; the password is asked, asked again when wrong, and the files come out whole; tar never waits for a password. | scripted |
| A-20 | The same, cancelling the password. | Nothing is extracted and no file full of zeros is left. | scripted |
| A-21 | Inside the protected zip: F5 of a file, then F3 in Bifora's viewer, then Quick Look on another. | The password is asked once and remembered for the archive; the viewer and Quick Look show the real text. | scripted (F5, viewer) |
| A-22 | File → Archive → Pack with Password…, the password typed twice (once differently). | Asked again when the two differ; a .zip that tar opens only with that password; a name other than .zip is refused. | scripted (zip made and checked) |

### 10b. Operations in the background

Use a folder of a few hundred MB of random data and pack it as `.tar.xz`, so
that each operation lasts long enough to watch.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| BG-01 | Option+F5 on the folder, type a `.tar.xz` name, press **In Background**. | No sheet: the window stays usable at once. The Operations in Progress panel appears with "Packing → name.tar.xz", the item being packed and a stop button; the Dock icon shows 1. The marks of the panel are cleared. | scripted |
| BG-02 | While BG-01 runs, start a second one the same way, with another name. | Both rows are listed and both archives are completed; the Dock icon counts 2, then 1, then nothing. The panel goes away with the last one. | scripted |
| BG-03 | F5 on a large folder with **Option+Return** in the prompt. | Same as the button: the copy runs in the background. | never |
| BG-04 | Start a pack normally (Return); when the sheet appears press **In Background**. | The sheet closes, the operation goes on in the panel and the window is usable again; a new operation can start. | scripted |
| BG-05 | Press the stop button of a row. | The row says it is cancelling, then disappears; a partial archive is removed. | never |
| BG-06 | Unpack an archive in the background (Option+F9, In Background). | The files arrive in the chosen folder; the staging folder is gone. | scripted |
| BG-07 | With an operation in the background, quit (Cmd+Q). | Asks whether to stop it. Cancel keeps the app open; Stop and Quit cancels it, removes the partial archive and quits. | scripted |
| BG-08 | Window → Operations in Progress (Option+Cmd+O) with nothing running. | The panel opens and says no operations are in progress. | never |
| BG-09 | A background copy onto files that already exist. | The usual Overwrite/Skip dialog comes up over the window while the copy waits for the answer. | never |

### 11. Drag and drop

| ID | Steps | Expected | Checked |
|---|---|---|---|
| DD-01 | Drag a file from one panel to the empty area of the other. | The file is copied there; the whole list lights up while dragging. | scripted (drop only) |
| DD-02 | Drag a file onto a folder row. | It is copied into that folder; only that row lights up. | scripted (drop only) |
| DD-03 | Repeat DD-01 holding Command. | The file is moved. | scripted (drop only) |
| DD-04 | Mark three files and drag one of them to the other panel, then to the Finder; drag a file that is not marked. | All three travel together, and the picture under the pointer shows the number 3; the file that is not marked travels alone and the marks stay. | never |
| DD-05 | Drag from the Finder into a panel, and from a panel to the Finder or the Desktop. | Files are copied in; the Finder accepts the files dragged out. | never |
| DD-06 | Drop a folder onto itself; a file into the folder it is already in; anything into an archive or a result list. | Refused: no highlight, nothing happens. | scripted |

### 12. Find files

| ID | Steps | Expected | Checked |
|---|---|---|---|
| S-01 | Cmd+F (or Option+F7). | The Find files window opens with the folder of the active panel. | never |
| S-02 | Search `*.txt`; then `report`. | Wildcards match whole names; a word without wildcards matches anywhere in the name; folders are found too. | scripted |
| S-03 | Search with **Containing text** `budget`, with and without **Match case**. | Only files containing the text; case is respected when asked. | scripted |
| S-04 | Toggle Subfolders, Hidden Files, Inside packages. | Results change accordingly (`.secret.txt`, content of `App.app`). | scripted |
| S-05 | Size: At least 1 KB; At most 1.5 MB (also typed `1,5`); an invalid value. | Only files in range; folders are left out; the invalid value is refused with a message. | scripted |
| S-06 | Modified: Today, Last 7 days, Last year, Between two dates. | Only files changed in that period (`Docs/sub/notes.txt` is dated 2025). | scripted (not the date pickers) |
| S-07 | Search a large tree (your home folder) and press Esc or Stop. | Results appear while searching; the status line shows the folder in progress; the search stops at once. The panels stay usable meanwhile. | never |
| S-08 | Double-click a result, or select it and press Go to File. | The active panel opens its folder with the cursor on the file. | scripted |
| S-09 | Click the column headers of the results. | Results sort by name, folder, size, date. | never |
| S-10 | Show in Panel. | The results become the list of the active panel: tab named Results, names shown with their folder, header ending with "search results". | scripted |
| S-11 | In that list: mark all and F5; Shift+F6 on one; Option+F5 on all. | Copies the real files; renames the file in its own folder and keeps it in the list; the archive keeps the folders. | scripted |
| S-12 | In that list: F8 on a test file; F6 on another. | The files are trashed / moved and leave the list. | never |
| S-13 | Press Return on `..` in the list. | Back to the folder that was searched. | scripted |
| S-14 | Search a folder that does not exist. | A message in the status line; nothing else happens. | never |

### 12b. Comparing and synchronizing folders

Setup for these tests (not part of the common test folders):

```bash
S=/tmp/mc-sync; rm -rf "$S" && mkdir -p "$S/L/docs/deep" "$S/L/newdir" "$S/R/docs" "$S/R/olddir" && cd "$S"
echo same > L/same.txt; cp -p L/same.txt R/same.txt
echo new > L/newer.txt; echo old > R/newer.txt; touch -t 202601011200 R/newer.txt
echo l > L/only-left.txt; echo r > R/only-right.txt
echo a > L/docs/a.txt; cp -p L/docs/a.txt R/docs/a.txt
echo b > L/docs/deep/b.txt; echo x > L/newdir/x.txt; echo o > R/olddir/o.txt
echo abc > L/size.txt; echo abcd > R/size.txt; touch -t 202601011200 L/size.txt R/size.txt
```

Left panel on `/tmp/mc-sync/L`, right panel on `/tmp/mc-sync/R`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| Y-01 | Tools → Compare Folders (Shift+F2). | Left: `newdir`, `newer.txt`, `only-left.txt`, `size.txt` marked. Right: `olddir`, `only-right.txt`, `size.txt` marked. `docs` and `same.txt` are not. | scripted |
| Y-02 | Shift+F2 with both panels on the same folder. | A message says the panels hold the same files; nothing is marked. | never |
| Y-03 | Tools → Synchronize Folders… (Option+Cmd+S). | The window opens on the two folders and lists `docs/deep`, `docs/deep/b.txt`, `newdir`, `newdir/x.txt` and `only-left.txt` with →, `olddir`, `olddir/o.txt` and `only-right.txt` with ←, `newer.txt` with → and `size.txt` with ≠. Equal files are hidden; Show → Equal shows `same.txt` and `docs/a.txt` with =. | scripted |
| Y-04 | Direction Left to right; then tick Delete from the destination…. | Right-only rows lose their arrow; `size.txt` gets →. With the box ticked the right-only rows get ✕ and their right side is struck through. | scripted |
| Y-05 | Select a row and press ←, →, =, Space; click the middle column; right-click. | The action changes accordingly; Space goes back to the proposed one; the click cycles →, ←, none; the menu offers every action. On `newdir` the action goes to `newdir/x.txt` too. | scripted (keys and clicks never) |
| Y-06 | Back to Both ways, set `only-right.txt` to = and `size.txt` to →, press Synchronize… (or Cmd+Return in the list), confirm. | The files are copied both ways, `docs/deep` and `newdir` appear on the right and `olddir` on the left; `only-right.txt` stays only on the right. The list is compared again and both panels refresh. | scripted |
| Y-07 | Direction Right to left with Delete…, Synchronize…. | The question says how many files go to the Trash; after it, `only-left.txt` and `newdir` are in the Trash and the left folder matches the right one. | never |
| Y-08 | Tick By content, Ignore dates, a pattern `*.md`. | The list is compared again each time, with what each option implies. | scripted (options set by code) |
| Y-09 | Double-click a row, or press Return. | Both panels open the folders of the row, the cursor on the file where it exists; Return does not synchronize, even when Synchronize… is available. | scripted |
| Y-10 | Start a synchronization of a large folder and press Stop (or Esc); try to close the window meanwhile. | It stops; the window does not close while it runs. Quitting meanwhile asks first. | never |

### 12c. Viewer and comparison of files

Setup for these tests:

```bash
D=/tmp/mc-view; rm -rf "$D" && mkdir -p "$D/L" "$D/R" && cd "$D"
printf 'let a = 1 // one\nlet b = "two"\n' > L/code.swift
printf 'let a = 1 // one\nlet b = "three"\nlet c = 4\n' > R/code.swift
printf '{"name":"Bifora","list":[1,2,{"x":true}],"empty":{}}' > L/data.json
printf '<?xml version="1.0"?><plist version="1.0"><dict><key>A</key><string>b</string></dict></plist>' > L/bin.plist
plutil -convert binary1 L/bin.plist
for i in $(seq 1 300000); do echo "2026-01-01 10:00:00 INFO line $i of a long log"; done > L/big.log
head -c 4096 /dev/urandom > L/random.bin
```

Left panel on `/tmp/mc-view/L`, right panel on `/tmp/mc-view/R`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| VW-01 | Settings → For Developers: tick "F3 opens files in Bifora's viewer". F3 on `code.swift`; then F3 on a picture. | The viewer opens with colours and line numbers; the status line says lines, size, UTF-8, LF, Swift. The picture opens in Quick Look as before. With the box unticked F3 is Quick Look for every file. | scripted |
| VW-02 | File → View in Bifora on `data.json`. | It opens in Formatted, with a margin around the content: the JSON is laid out one value per line, keys in their order, `{}` kept. Cmd+1 goes back to the text as it is. | scripted |
| VW-03 | View `bin.plist`. | It opens laid out as XML; Text shows the binary bytes. | scripted |
| VW-04 | View a `.md` file. | It opens in Formatted, with a margin around the content: headings in large bold, bold, italic, inline code, struck words, a link that opens in the browser, numbered and nested lists, a quote with its bar, a code block, a rule and a table with its header; a picture kept beside the file drawn in its place, as wide as the window at most; a click on a link to a heading moves there, one to another `.md` file opens it in a viewer of its own, one to the web opens the browser; Colours, Line Numbers and Wrap are dimmed. Cmd+1 shows the source again, coloured. | scripted |
| VW-05 | View `random.bin`. | It opens in hexadecimal: offset, 16 bytes with a gap after 8, characters with dots. | scripted |
| VW-06 | View `big.log` (more than 16 MB). | It opens at once, "large file: shown a line at a time"; scrolling is smooth to the end; Cmd+F finds a text and selects its line, Cmd+G finds the next; Cmd+L goes to a line. | scripted (find); scrolling never |
| VW-07 | In the viewer: untick and tick Colours, Line numbers, Wrap; Cmd+= and Cmd+−; change the encoding to Mac Roman. | Each change shows at once and is kept for the next viewer and in the settings. | never |
| VW-08 | Tick Follow on a small log, then `echo more >> file` in a terminal. | The new line appears within a second and the view scrolls to it; it works on `big.log` too. A file replaced (as a log rotated) is read again. | scripted |
| VW-09 | Cmd+F in the text view; Esc; F3; Cmd+W. | The find bar opens; Esc closes the find bar first, then the viewer; F3 and Cmd+W close it too. | never |
| VW-10 | View a file inside a zip archive and inside a commit of a history. | It is taken out once and shown; the title shows its path inside the archive. | never |
| VW-11 | Cursor on `code.swift` in the left panel, File → Compare Files (Shift+F3). | The two files side by side: line 2 changed with the changed word marked, line 3 added on the right facing a grey gap; numbers beside the real lines only. The two sides scroll together. | scripted |
| VW-12 | Cmd+↓, Cmd+↑, the arrow buttons. | They go from one block of differences to the next; the subtitle says which. | never |
| VW-13 | Mark two files in one panel and Shift+F3; Shift+F3 with the cursor on `..`. | The two marked files are compared; without files a message says what to choose. | never |
| VW-14 | Compare a file with a copy of itself with CRLF line endings; with Ignore whitespace, a copy with tabs for spaces. | "The text is the same; only the line endings differ"; "The text is the same, whitespace aside". | never |
| VW-15 | Compare `random.bin` with another binary file. | "Binary files: compared byte by byte" and the first byte where they differ. | never |

### 12d. Recent changes and worktrees

Setup: a repository whose files are two hours old, then one file changed deep
inside and one created.

```bash
W=/tmp/mc-recent; rm -rf "$W" && mkdir -p "$W/app/src/deep" "$W/app/docs" && cd "$W/app"
git init -q && echo a > README.md && echo b > src/deep/x.swift && echo c > docs/guide.md
git add -A && git -c user.name=T -c user.email=t@example.com commit -q -m one
find . -path ./.git -prune -o -exec touch -A -020000 {} +
echo changed > src/deep/x.swift && echo new > notes.md
```

Left panel on `/tmp/mc-recent/app`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| RC-01 | Settings → For Developers: tick "Highlight files changed lately", period Last 15 minutes. | `src` and `notes.md` get a yellow background, `docs` and `README.md` do not; the status line says "Changed lately: 2"; the tooltip of `notes.md` says when it was modified. | scripted |
| RC-02 | `touch docs/guide.md` in a terminal; `printf x >> README.md`. | Within a few seconds `docs` and `README.md` turn yellow too, though README is written in place. | never |
| RC-03 | View → Highlight Changes from Now. | Every row goes back to normal; the item now reads "Changes Highlighted since" and the time, ticked. A file changed afterwards turns yellow. Choosing the item again goes back to the period. | scripted (title and rows) |
| RC-04 | Wait past the period with nothing changing. | The rows lose their colour within seconds of becoming old. | never |
| RC-05 | Git → Worktree. | The main working tree is listed, ticked, with its branch and folder; New Worktree… below. | scripted |
| RC-06 | New Worktree…, branch `feature`, the folder proposed (`/tmp/mc-recent/app-feature`). | The folder is made with `feature` checked out and opens in a new tab of the active panel; the list shows both, the new one ticked when its tab is active. | scripted |
| RC-07 | A branch only on a remote, as `origin/topic`, typed as `topic`. | The new worktree follows `origin/topic`. | never |
| RC-08 | Create a file in the new worktree, then Remove Worktree → feature from the main one. | A question, then a second one because of the changes; after it the folder is gone and the branch stays. | scripted |
| RC-09 | Delete a worktree folder by hand, open the list. | It shows "(folder gone)", dimmed; "Forget Worktrees That Are Gone" removes it. | never |

### 12e. Copy as Context

Setup: a repository with an ignored log, an ignored build folder and a binary file.

```bash
C=/tmp/mc-context; rm -rf "$C" && mkdir -p "$C/proj/src" "$C/proj/build" && cd "$C/proj"
git init -q && printf 'build/\n*.log\n' > .gitignore
printf 'func greet() -> String {\n    "hello"\n}\n' > src/greet.swift && printf '# Proj\n' > README.md
echo noise > src/run.log && echo out > build/out.o && head -c 300 /dev/urandom > src/icon.bin
```

Left panel on `/tmp/mc-context/proj`. These tests replace the text on the clipboard.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| X-01 | Cursor on `src`, File → Copy to Clipboard → Copy as Context (Option+Shift+Cmd+C); paste into a text editor. | `## src/greet.swift` and its code in a ```` ```swift ```` block. The status line says one file copied, about how many tokens, one left out; its tooltip says `src/icon.bin — binary`. `run.log` is not there. | scripted |
| X-02 | Settings → For Developers → Copy as Context: XML; mark `README.md` and `src`; copy. | `<documents>` with a `<document>` for each, `<source>` with the path, `<document_content>` with the text. | scripted |
| X-03 | Mark `src/run.log` itself and copy. | It is copied: a file chosen by hand counts even when git ignores it. | never |
| X-04 | Copy a folder outside any repository with a `.env`, `node_modules` and a file over 256 KB. | The `.env` and `node_modules` are left out; the large file is left out with its reason in the tooltip. | never |
| X-05 | Copy Path vs Copy as Context in the context menu of a row; both in an archive. | Both are in the menu; Copy as Context is dimmed inside an archive and in a history. | never |

### 12f. Editor

| ID | Steps | Expected | Checked |
|---|---|---|---|
| E-00 | Settings → For Developers: the four pages Viewer, Editor and Agent, File, Git. | Each page is short; the window takes its height; the page chosen is shown again next time; the long explanations are in the tooltips of the controls. | scripted |
| E-01 | Settings → For Developers → Editor: the list. | The system text editor (with its name), then the known editors installed, each with its icon, then Other Application…. | scripted |
| E-02 | Choose an editor; F4 on a file; mark three files and F4. | The file opens in that editor; the three marked files open together. With the system text editor chosen F4 works as before. | never |
| E-03 | Option+F4 with the cursor on a folder; on a file inside a repository; outside a repository. | The folder under the cursor, the root of the repository, the folder shown: each opens as a project. With the system text editor a message says to choose an editor. | scripted (folder shown) |
| E-04 | In the viewer, go to line 42 (Cmd+L) and press F4. | The editor opens the file at line 42 (Visual Studio Code, Cursor, Zed, Xcode, TextMate, Sublime Text, BBEdit, JetBrains); other editors open the file. In hexadecimal and laid out, the file opens without a line. | scripted (TextMate) |
| E-05 | In Compare Files, click a line of the right side and press F4; click in a gap and press F4. | The right file opens at that line; from a gap, at the nearest line above. | never |
| E-06 | Other Application…: choose an application that is not an editor Bifora knows. | It is listed and chosen; F4 opens files in it, without lines. | never |

### 12g. Multi-rename

Setup: `D=/tmp/mc-rename; rm -rf "$D" && mkdir -p "$D" && cd "$D" && for n in IMG_0007.JPG IMG_0012.JPG IMG_0003.JPG notes.txt photo-2.jpg; do echo $n > $n; done`; left panel on it.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| MR-01 | Mark the three `IMG_` files, File → Multi-Rename (Ctrl+M). | A sheet lists them with their new names, the same as the old ones in grey; Rename is dimmed. | scripted |
| MR-02 | Name `photo-[C]`; then letters "all small". | `IMG_0007.JPG` would be `photo-2.jpg`, which exists: in red with a tooltip, Rename dimmed, the status line counts one conflict. | scripted |
| MR-03 | Name `Holiday [C]`, digits 2; Rename; Undo Renaming. | `Holiday 01.JPG` to `03`; the panel follows. Undo gives back the old names and closes the sheet. | scripted |
| MR-04 | Nothing marked, Ctrl+M; search `^IMG_0*(\d+)` as a regular expression, replace `shot-$1`. | All files of the folder are listed; the three photos become `shot-3.JPG`, `shot-7.JPG`, `shot-12.JPG`, the others stay. | scripted |
| MR-05 | Placeholders menu with the cursor in the name field; a broken expression `(`; Esc. | The placeholder goes where the cursor is; the status line says the expression is not valid; Esc closes the sheet without renaming. | never |
| MR-06 | Ctrl+M in a list of search results with files of several folders. | Each file is renamed in its own folder; a duplicate is only one in the same folder. | never |

### 12h. Search in Files

Left panel on the `Sources` folder of this repository.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| SI-01 | Tools → Search in Files (Shift+Cmd+F); `LineNumberGutter`, files `*.swift`, Match case, lines around 1; Find. | Results grouped by file with the count, the word highlighted, one line of context above and below in grey; the status line counts lines, files with them and files read. | scripted |
| SI-02 | Tick Regular expression and search `LineNumberGutter(`. | The status line says the expression is not valid, in red. | scripted |
| SI-03 | Select a result and press F3; Return; Show in Panel. | The viewer opens on that line, selected; the editor of the settings opens at the line; the active panel goes to the file. | scripted (F3) |
| SI-04 | Search a common word in a large tree (your home folder) and press Esc or Stop. | Results appear file by file while it runs; it stops at once, "stopped" in the status line. | never |
| SI-05 | Untick "Skip the files git ignores" in a repository with a `build/` folder. | Files inside `build/` and other ignored ones are searched too. | never |

### 12i. Checksums and utilities

Setup: in a test folder `abc.txt` containing `abc`, `b.txt`, a `run.sh` with permissions 644, and a `SHA256SUMS` listing `abc.txt` with its right SHA-256, `b.txt` with a wrong one and `missing.txt`. The other panel on an empty folder.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| CK-01 | Mark `abc.txt` and `b.txt`, Tools → Checksums…; paste `BA7816BF…15AD` in Compare with. | A window computes them (SHA-256 shown; MD5, SHA-1, SHA-512 a menu away); `abc.txt` matches in green, `b.txt` differs in red; the status line says one of two matches. | scripted |
| CK-02 | Copy; Save…. | The clipboard and the saved file hold `hash  name` lines, as `shasum -a 256` writes them; the name proposed is `SHA256SUMS`, or `name.sha256` for one file. | never |
| CK-03 | Checksums on `SHA256SUMS`. | A verification: `abc.txt` matches, `b.txt` differs, `missing.txt` is missing; the status line in red counts them. | scripted |
| CK-04 | Make Executable or Not on `run.sh`, twice. | `rwxr-xr-x`, then `rw-r--r--`; the status line says which. | scripted (first time) |
| CK-05 | Make Symbolic Link (Ctrl+Shift+F5) on `abc.txt`. | Asks where, proposing the folder of the other panel; the link appears there, pointing at the file. | scripted |

### 12j. Go to File

Left panel on `docs` of this repository.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| J-01 | Go → Go to File (Cmd+P); type `pvc`. | A box over the window lists `PanelViewController.swift` first, the letters P, V, C highlighted, its folder below; the status line counts the files of the repository. | scripted |
| J-02 | Type `ckwin`, Return. | The box closes; the panel goes to `Sources/Bifora` with the cursor on `ChecksumWindow.swift`. | scripted |
| J-03 | ↓ and ↑, Cmd+Return, Option+Return, Esc, a click elsewhere. | The selection moves; the editor opens the file; the viewer opens it; Esc and a click elsewhere close the box. | never |
| J-04 | Cmd+P outside a repository, in the home folder. | The files of the folder and below, hidden ones and dependency folders left out, up to 100,000. | never |

### 12k. Launch Agent Here

| ID | Steps | Expected | Checked |
|---|---|---|---|
| LA-01 | Settings → For Developers → Agent: the list; choose Codex; type `claude --continue` in Command. | Claude Code, Codex, Gemini CLI, Aider, OpenCode and Other command; Command follows the choice; a command typed by hand shows Other command. | scripted (list) |
| LA-02 | In a subfolder of a repository, Commands → Launch Agent Here (Ctrl+Cmd+A). | The terminal of the Terminal section opens in the folder of the panel and runs the command; with Starts in: the top of the repository, it opens there. | never |
| LA-03 | An agent that is not installed. | The terminal says the command is not found and stays open in the folder. | never |

### 12k2. Terminal under the panels

| ID | Steps | Expected | Checked |
|---|---|---|---|
| TM-01 | Type `ls -1 <folder>` in a file list, Return. | The terminal opens under the panels with your zsh prompt and the listing; the keyboard stays in the panels. | scripted |
| TM-02 | `cd '<folder>/sub dir'` from the command line; then move the panel to another folder with the terminal open. | The active panel goes to `sub dir`; moving the panel clears the shell's line and types ` builtin cd -- '<folder>'`, which the shell follows. | scripted (first part) |
| TM-03 | `vi <file>`, Return; Esc, `:wq`, Return. | vi fills the terminal and gets the keyboard; after `:wq` the keyboard is back in the panels and they are read again. | scripted |
| TM-04 | Ctrl+O; Ctrl+O at the prompt; Ctrl+Cmd+O while `top` runs; Ctrl+Option+O. | The terminal shows with the keyboard, then hides; Ctrl+Cmd+O moves the keyboard to the panels and back while top runs; Ctrl+Option+O hides the panels and shows the terminal in the whole window, and back. | scripted (whole window) |
| TM-05 | In the terminal: F5, Ctrl+C on `sleep 10`, Esc in vi, Option+5 and Option+8 on an Italian keyboard. | Each goes to the program, not to the menus; Option makes [ and ] (not Meta). | never |
| TM-06 | `exit` in the terminal, then a new line. | "Shell ended" is written; the next line opens a new shell. | never |
| TM-10 | Settings → Terminal → Command line: In the command output; `echo classico; false` from the command line; Ctrl+O and Ctrl+Shift+O; back to In the built-in terminal. | The line runs on its own: "classico" and "[exit code 1]" in the output pane; Ctrl+O now shows or hides the output and Ctrl+Shift+O the terminal; on a server the command runs with sh (placeholder "sh command on the server"). Back to the terminal, the keys swap again. | scripted (output mode, settings page) |
| TM-08 | `echo first` from the command line, then the arrow button of the terminal's bar (or Ctrl+Option+Cmd+O); close the new window. | A window "zsh — <folder>" holds the first shell with its output; under the panels a new shell starts; closing the window ends its shell. | scripted (detach) |
| TM-09 | The zoom button of the terminal's bar, twice. | The terminal fills the window and the button shows arrows pointing in; then the panels come back. | scripted |
| TM-07 | A project command (Ctrl+Cmd+R) and Ctrl+Shift+O. | Its output opens in the output pane, not in the terminal, with its exit code; Ctrl+Shift+O hides and shows it. | never |

### 12l. SFTP panels

Setup: a server you can reach with ssh. For a private one on this Mac,
as in the automated tests: make a host key and a client key with
`ssh-keygen`, write an `sshd_config` with `Port 2222`, `ListenAddress
127.0.0.1`, `HostKey`, `AuthorizedKeysFile`, `UsePAM no`, `StrictModes no`,
`Subsystem sftp internal-sftp`, and start `/usr/sbin/sshd -f` on it.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| SF-01 | Go → Connect to SFTP Server (Ctrl+Cmd+K), `user@host:/folder`. | The panel shows the folder of the server: names (spaces, quotes, `*`, `[1]` included), sizes, dates; the header shows the `sftp://` address, the dropdown the server, the tab its folder. | scripted |
| SF-02 | A server seen for the first time; a key with a passphrase; a server that wants a password. | Bifora asks to confirm the key of the server, then the passphrase or the password in its own dialog; "Remember in the Keychain" keeps the password for the next time. Cancel leaves the panel where it was. | scripted (key, passphrase, cancel); password never |
| SF-03 | Mark a file and a folder on the server, F5 to a local panel where some of the files exist already; F6 a local folder to the server, where a file has the name of one of its subfolders. | Both are copied, folders with what they hold, and the progress names each file. Each file that exists is asked about before the copy starts (Overwrite, Overwrite All, Skip, Skip All, Cancel), with size and date of both. The subfolder that cannot replace a file is named in a message and stays; after the move only what was copied is in the Trash, and the folders it emptied. | scripted |
| SF-04 | F7, Shift+F6, F8 on the server. | A folder is made; the file is renamed; after a question that says there is no Trash, it is deleted. F7 and Shift+F6 to a name that exists: "… already exists", and the file there is not replaced. | scripted (the refusal: auto, core only) |
| SF-05 | F3 and Return on a file of the server. | It is copied to this Mac and shown in the viewer, or opened in its application. | scripted (viewer) |
| SF-06 | F6 between two folders of the same server, one of the folders with a name that exists there; F5 between two servers. | The free name is renamed on the server; the taken one is copied file by file, with the questions, then removed. The copy between servers goes through a folder of this Mac. | scripted |
| SF-07 | Quit with a tab on the server and open Bifora again. | The tab connects again to the same folder (asking for the password if not kept). | never |
| SF-08 | Commands that need files on this Mac (pack, checksums, git…) with the cursor on the server. | They are dimmed. | scripted |
| SF-09 | F4 on a file of the server; change it in the editor and save twice. | The file opens in the chosen editor (a copy in the temporary folder); a second after each save the copy goes back to the server, and the status line of the panel says so. A failed upload shows an error and is tried again at the next save. | scripted (saves made from the shell) |
| SF-10 | The same server with no `Subsystem sftp` line in its `sshd_config`: connect, then F3, F5, F6, F7, Shift+F6, F8 and F4 as above. | The panel shows the folder as with SFTP, and its status line adds "No SFTP, through the shell"; everything else works the same, with the progress growing within a large file. | scripted (connect, listing, status line) |
| SF-11 | Ctrl+Cmd+K: New…, a name, a group, the server, port, start folder and a key of its own, notes; Save. Then New… with a host with a space and port 99999. Then choose the saved server and Connect; Duplicate; Delete; Edit… on a server used lately. | The window lists the saved servers by group, then those used lately and the hosts of `~/.ssh/config`. The wrong one is refused in red, and nothing is saved. The saved server opens in its folder with its key (no other key given); it is in the locations dropdown by name, marked. Duplicate makes "… (copy)"; Edit… on a recent one is Save… and keeps it. | scripted (save, refusal, connect with its key, dropdown) |
| SF-12 | With the command output mode (Settings → Terminal → Command line), on a server (with and without SFTP): `seq 1 200` in the command line, then `cd 'sub dir' && ls`; Shift+Return on `ls`; Option+Cmd+T. Then a server with `ForceCommand internal-sftp`, and Tab to a local panel. | The prompt shows the server and folder and the field says "sh command on the server"; the output shows 200 at the bottom, then `b.txt`, and the panel moves into `sub dir`. A terminal opens with ssh in the folder. On the SFTP-only server the field is dimmed, "This server offers only SFTP: no commands", and typing does not reach it; on the local panel it works again. | scripted (all but the terminal) |
| SF-13 | With the built-in terminal (the default), on a server (with and without SFTP): `ls -1` in the command line; Shift+Return on `ls`; Option+Cmd+T. Then a server with `ForceCommand internal-sftp`, and Tab to a local panel. | The terminal opens with `ssh <server>` in its bar, in the panel's folder, runs the line and has the keyboard; a terminal application opens with ssh in the folder. On the SFTP-only server the command line is dimmed, "This server offers only SFTP: no commands"; on the local panel it works again. | scripted (all but the terminal application) |

### 12l2. Docker containers

Setup: Docker or Podman running; a throwaway container, for example `podman run -d --rm --name bifora-test --entrypoint sleep docker.io/library/redis:6 infinity`, with `/srv/app` holding `a file.txt`, `sub dir/b.txt` and a link to `sub dir`; a local folder with `up.txt` and `upfolder/x.txt`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| DK-01 | The locations dropdown. | A Containers section lists `bifora-test` (image and state in its tip) and Open a Container…; with the panel in it, it is the one marked. Without docker or podman the section is not there. | scripted |
| DK-02 | Go → Open Docker Container…, `bifora-test`, folder empty; then `/srv/app`. | The working folder of the container (`/data`); then `/srv/app` with its names, the link and the folder; Return enters `sub dir`. | scripted |
| DK-03 | F5 of `sub dir` and F6 of `a file.txt` to the local panel; F5 of `up.txt` and F6 of `upfolder` from it. | Copied with their dates, the moved file gone from the container, the moved folder in the Trash of this Mac; both panels show it. | scripted |
| DK-04 | Shift+F6 `up.txt` to `renamed.txt`, F7 `made`, F8 `upfolder`. | Renamed; the folder is made; after a question that says a container has no Trash, it is deleted. A name taken is refused, not moved inside the folder. | scripted |
| DK-05 | F3 and F4 on `renamed.txt`; change it in the editor and save. | The viewer shows it; the save goes back into the container ("saved to bifora-test"). | scripted |
| DK-06 | Go → Open Docker Container with a container stopped (or by its address). | "The container … is not running."; the panel stays where it was. | scripted |
| DK-07 | Docker installed but not started. | The section says Docker does not answer, with the reason in the tip. | never |
| DK-08 | An Alpine (BusyBox) container. | Listing, copies and dates as with Debian. | never |

### 12l4. Themes and fonts

Setup: a folder with `notes.txt` changed in a repository, `photos.zip`, `build.sh`, `picture.png`, `.env`, `.hidden` and a folder.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| TH-01 | The System theme. | The panels look as before themes: names in the text colour, hidden and ignored ones grey, selected red, `.env` purple, the cursor and the bar in the accent colour. | scripted |
| TH-02 | Settings → Appearance, Theme: Classic Blue. | Blue background, cyan names, white folders, selected yellow, `photos.zip` magenta, `build.sh` green, `picture.png` yellow; the bar of the active panel cyan, of the other dark blue; the command line black. Everything changes at once, without reopening. | scripted |
| TH-03 | Solarized and High Contrast, with Appearance Light, then Dark. | Each in its light and its dark version. | never |
| TH-04 | Duplicate; change a colour; ↺; Add Rule `*.md`; Rename…; Delete…. | A copy, "(copy)" in its name, selected; the colour changes the panels and the preview at once; ↺ goes back to macOS's; `.md` names take the rule's colour; the name changes; after the question the System theme is back. | scripted (duplicate, colour, rule) |
| TH-07 | On a ready-made theme (Classic Blue): Add Rule, or change a colour. | "Classic Blue (custom)" is made and put in use, with the change; the ready-made theme stays as it was; the new rule's colour reads well on the blue background. | scripted |
| TH-09 | Settings → Appearance: Theme, Colours, Name Colours, Fonts. | Four pages, each with its preview, none taller than about 600 points; the page chosen last comes back. | scripted |
| TH-08 | The sizes next to Panels, Command line and Viewer. | Each changes its text at once; the viewer's size is the one Cmd+= and Cmd+− change in the viewer. | never |
| TH-05 | Export…, then Import… of that file and of a file that is not a theme. | The JSON file; the theme comes back with a free name; the other file is refused. | never |
| TH-06 | Panels: another family and 16 pt; Command line: Menlo 14; Viewer: another fixed-width family. | The rows grow with the font; the command line and the output use Menlo; a viewer opened after uses the family. | never |
| TH-10 | Look at the locations dropdown and the star in every theme, light and dark; bookmark the folder shown; Settings → Appearance → Colours: change "Locations menu". | Each stands on a light wash of its own colour (System: indigo and yellow), apart from the tabs, and stays readable; the star fills; the new colour shows at once in the background, the border and the text. | scripted |
| TH-11 | Theme page, Header: each choice in turn, light and dark, with several tabs, then Plain; reopen Bifora. | The look changes at once in both panels and is kept; Plain is the bar as it was before the choice. | scripted |
| TH-12 | Header: Tabs joined to the path; Tab to the other panel; another tab; Classic Blue. | The selected tab always has the colour of the path bar below it, active or not, with no line or corner between them. | scripted |
| TH-13 | Header: Star in the path bar, inside a repository; then Ctrl+Q. | The star is at the end of the path, after the branch; Quick View hides the one of the panel it covers. A click on it and Ctrl+D open the bookmarks under it. | scripted (not the click) |

### 12l5. Kubernetes pods

Setup: a cluster and a running pod `shop/web` with containers `app` and `sidecar`, `/srv` holding `a file [1].txt` and `sub dir/b.txt`. Without one: `podman run -d --name bifora-k3s --privileged -p 16443:6443 docker.io/rancher/k3s:v1.31.4-k3s1 server --disable=traefik --disable=metrics-server`, copy `/etc/rancher/k3s/k3s.yaml` out with the port 16443, name its context `bifora-test-prod`, add a context `bifora-test-dev` on the same cluster, and run Bifora with `KUBECONFIG` pointing to it. For the automated test: `BIFORA_TEST_KUBECONFIG=<config> swift test --filter KubernetesClusterTests`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| K-01 | Settings → Containers. | Docker and Podman containers on, Kubernetes pods off, Production contexts `*prod*`, and where kubectl is. With Kubernetes off neither the dropdown nor Go show pods. | scripted |
| K-02 | Turn Kubernetes pods on; open the locations dropdown. | A section "Kubernetes — bifora-test-prod" lists the running pods, `shop/web › app` and `shop/web › sidecar` one each, and Open a Pod…. | scripted |
| K-03 | Open `shop/web › app` in context `bifora-test-dev`, go to `/srv`. | The panel shows `k8s://bifora-test-dev/shop/web/app:/srv` on a blue bar, `sub dir` with a folder icon, `a file [1].txt`. | scripted |
| K-04 | The same in `bifora-test-prod`; F7 answered No, then Yes. | The bar is red; F7 asks "bifora-test-prod is a production context"; No makes nothing, Yes makes the folder. | scripted |
| K-05 | `ls -la` from the command line on the pod. | The terminal opens "kubectl exec shop/web › app" in `/srv` and lists it. | scripted |
| K-06 | F5 both ways, F6, Shift+F6, F8, F4 with a save, on the dev pod. | As on a Docker container; F4's save goes back into the pod. | never |
| K-07 | Go → Open a Kubernetes Pod…: change the context, choose a pod and a container, a folder. | The pods of the context chosen, the containers of the pod; Open shows the folder. | never |
| K-08 | On `shop/web › app`: Commands → Kubernetes → Container Log; wait. | The viewer shows the log with Follow on, a new line every two seconds; closing it stops kubectl. | scripted |
| K-09 | With the panel on this Mac: Previous Container Log, choosing `shop/crasher › job`. | The log of the run that crashed, output and error. | scripted |
| K-10 | On a pod: ConfigMaps and Secrets…; into `secrets/db-credentials`; F3 on `password`; F7. | Folders `configmaps` and `secrets`; the keys with their sizes; the decoded value; F7 refused ("can only be read"); the status line says Read only. | scripted (listing) |
| K-11 | On a local kustomization folder: Render with Kustomize, Compare with the Cluster, Apply to the Cluster… (in `bifora-test-prod`). | The rendered manifests and the diff in the viewer; Apply asks twice (production) and shows "configmap/… created/configured" in the output pane. | scripted |
| K-12 | On `shop/site › nginx`: Port-forward… `18080:80`; `curl localhost:18080`; the Dock menu. | The nginx page; "Stop the port-forward localhost:18080 → shop/site › nginx:80" in What Is Going On, which stops it. | scripted (start, curl, Dock) |

### 12l3. Automatic updates

Setup: two copies of the app built with `Scripts/build-app.sh`, the second with a higher `CFBundleShortVersionString` and `CFBundleVersion`, zipped and signed with `sign_update`; an `appcast.xml` listing it, served over HTTP (Sparkle takes no `file://` address: `python3 -m http.server --bind 127.0.0.1` will do), and `SUFeedURL` of the first copy pointing at it. To leave the real key alone, a throwaway key can sign both: its public half in `SUPublicEDKey` of the copies, the private one given with `sign_update --ed-key-file`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| U-01 | The Bifora menu of a copy built with the script; of a build run from the terminal. | Check for Updates… enabled; disabled where there is no Info.plist with the feed and the key. | scripted (enabled) |
| U-02 | Automatic installs on; a check in the background (`updateInBackground:` in a scripted run, with `BIFORA_TEST_UPDATES=1`), then quit. | The update is found, downloaded and checked; on quitting it replaces the copy, which now has the new version. | scripted |
| U-03 | The same with a wrong `sparkle:edSignature` in the list. | "The update is improperly signed…": nothing is installed. | scripted |
| U-04 | Check for Updates… with the list having nothing newer. | "You're up to date". | never |
| U-05 | Check for Updates… with a newer version, automatic installs off. | Sparkle's window shows the version and its notes (the GitHub release); Install Update installs and relaunches. | never |
| U-06 | Settings → Updates. | The version, the two choices (the second only with the first), Check Now, the date of the last check. | scripted |
| U-07 | `Scripts/release.sh` with the real key. | The zip and its item in `appcast.xml`, signed; the script refuses a build number already listed. | never |

### 12m. Secrets

Setup: a repository with `.env`, a `config.swift` holding `AKIAIOSFODNN7EXAMPLE`, and a `main.swift`; hidden files shown.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| Z-01 | Look at the panel. | `.env` has its name in purple, with a tooltip saying why; `config.swift` does not (the panels judge by name). | scripted |
| Z-02 | Mark all three, Copy as Context; "Leave Them Out". | The question lists `.env` and `config.swift` with their reasons; only `main.swift` is copied. "Include Them Anyway" copies all three; Cancel copies nothing. | scripted (leave out) |
| Z-03 | Pack `.env`; stage `.env` in git; Stage All; Commit with "all changes". | The question comes first each time; Cancel stops there, Go On Anyway goes on. | scripted (pack, stage) |
| Z-04 | F5 of `.env` to an SFTP panel. | The question comes before the copy. | never |
| Z-05 | Settings → For Developers → untick Secrets. | No purple, no questions. | never |

### 12n. Disk space

Setup: a folder with `web/package.json` and `web/node_modules`, `tool/Package.swift` and `tool/.build`, `notes/target` without a project file, `repo/Cargo.toml` and `repo/target` with a file committed in git, and a large file in `other`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| DS-01 | Sort by size, then View → Calculate Folder Sizes (Option+Cmd+Return). | Each folder shows its size as it is measured; at the end the folders are sorted by it and the status line gives their number and total. | scripted |
| DS-02 | Tools → What Takes Space. | "Reading… N folders" while it reads, then what the folder holds, largest first, with sizes on disk and a bar of the share of each. | scripted |
| DS-03 | Return on `web`, then Backspace; double-click a folder; the button with the arrow. | Into the folder and back, the cursor on the folder left. | scripted (Return and Backspace by name) |
| DS-04 | Choose `other`, Move to Trash, confirm; Show in Panel on another row. | It goes to the Trash and the sizes above it shrink; the panel goes to the item. | scripted (trash) |
| DS-05 | Tools → Clean Up Build Folders. | `web/node_modules` (Node.js) and `tool/.build` (Swift Package Manager) are ticked, largest first, with size and date; `repo/target` is dimmed and cannot be ticked (git keeps files in it); `notes/target` is not there. | scripted |
| DS-06 | Untick `tool`, Move to Trash, confirm. | Only `node_modules` goes to the Trash and leaves the list; the totals follow. | scripted |
| DS-07 | Tick "Xcode's DerivedData too". | The folders of `~/Library/Developer/Xcode/DerivedData` are added, named after their projects; the choice is remembered. | never |

### 12o. Agents (MCP)

Setup: Settings → For Developers → Editor and Agent → tick Agents; a folder `src` with `a.swift` and `b.swift`, and `other/d.txt`. An MCP client: Claude Code with the command the button copies, or a script that starts `Bifora --mcp` and writes JSON-RPC lines to it.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| AG-01 | Copy the Command for Claude Code; Copy the JSON Entry. | `claude mcp add --scope user bifora -- <path of the running Bifora> --mcp`; a `"bifora"` entry with that command and `["--mcp"]`. | never |
| AG-02 | initialize, tools/list. | Server `bifora` with the version of the app; seven tools. | scripted |
| AG-03 | get_selection with nothing marked; show_path on `src/a.swift`; get_selection again. | "Nothing is selected"; the panel goes to `src` with the cursor on `a.swift` and Bifora comes forward; then the path of `a.swift`. | scripted |
| AG-04 | mark_files of `a.swift` and `b.swift` in the right panel; then of two files in different folders. | The right panel shows `src` with both marked, and get_selection of the right panel lists them; the second call fails saying the files must be in one folder. | scripted |
| AG-05 | show_files of three files in different folders and one that is missing. | The active panel lists the three under their common folder; the answer says one path was missing. | scripted |
| AG-06 | view_file at line 2; compare_files of `a.swift` and `b.swift`. | The viewer opens at line 2; the comparison shows one changed line. | scripted |
| AG-07 | show_path with a relative path; get_state. | An error that asks for an absolute path; JSON with the active side and, for each panel, location, kind, cursor and marked files. | scripted |
| AG-08 | Untick Agents, call any tool. | The answer says Bifora does not take requests from agents and where to allow them; Bifora is not opened. | scripted |
| AG-09 | Quit Bifora with Agents ticked, call a tool. | Bifora opens in the background and answers. | never |

### 12p. Project commands

Setup: a git repository with a Makefile (`hello: ## Say hello`, and `fail:` that exits with 3) and `web/package.json` with the scripts `greet` and `build` and a `package-lock.json`; the panel in `web/src`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| PC-01 | Commands → Project Commands. | A section "package.json · npm — web/" with greet and build, then "Makefile — bfproj/" with hello and fail; the tooltip shows the command and what it runs. | scripted (content) |
| PC-02 | Choose greet; then hello. | The console runs `npm run greet` in `web`, then `make hello` at the top of the repository; the panel stays where it is. | scripted |
| PC-03 | Ctrl+Cmd+R; choose fail. | hello runs again; fail ends with its exit code shown. | scripted |
| PC-04 | Hold Option in the menu and choose an item. | The items say "in the Terminal"; the command opens in the terminal of the settings, in the folder of its project. | never |
| PC-05 | In Bifora's own folder; in a folder with no project file; on an SFTP server. | build, test, build (release), run of Swift; "No project files here" in the last two. | scripted (first two) |

### 12q. Your own commands

Setup: a folder with `a.txt` and `b c.txt`, the other panel on its subfolder `other`. Settings → Commands with: Echo `echo files: {files}; echo other: {other}` in the output pane; Touch `touch {dir}/made-by-bifora.txt` in the background; Ask `echo {ask:Word} {name}` asking first; Bad `ls {fiels}`; Fail `ls /nonexistent` in the background.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| UC-01 | Commands → My Commands. | The five, with ⌃⌥1…5, then Edit Commands…, which opens the page. | scripted |
| UC-02 | Mark both files, ⌃⌥1. | The output pane runs `echo files: /tmp/…/a.txt '/tmp/…/b c.txt'; echo other: …`. | scripted |
| UC-03 | ⌃⌥2. | Nothing in sight while it runs; the status line says it is done and `made-by-bifora.txt` appears in the panel. | scripted |
| UC-04 | Cursor on `a.txt`, ⌃⌥3, answer `hello`, confirm. | The question asks Word; the confirmation shows `echo hello a.txt`; the output pane prints it. Cancel at either step runs nothing. | scripted |
| UC-05 | ⌃⌥4; ⌃⌥5. | "Cannot run" naming `{fiels}`; "failed (code 1)" with the end of the output, in a message and in the status line. | scripted |
| UC-06 | Settings → Commands: Add → an example; edit name, command, Runs, Ask; Move Up/Down; Remove. | The list and the menu follow at once; under the command, what it would run with the panels as they are, or why it cannot, in colour; ⌃⌥ numbers follow the order. | scripted (page shown) |
| UC-07 | A panel on an SFTP server. | My Commands are dimmed. | never |

### 12r. Command line

Setup: Settings → Terminal → Install the bifora Command…; folders `/tmp/bfcli/a` and `/tmp/bfcli/b` with `file.txt` and `righe.txt`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| BC-01 | Bifora not running; in `/tmp/bfcli/a`, `bifora -l`. | Bifora opens, not tied to the terminal, with a new tab on the left at `/tmp/bfcli/a`; the command ends at once with code 0. | scripted (through the program in the app) |
| BC-02 | Bifora running; in `/tmp/bfcli`, `bifora -r b/file.txt`. | A new tab on the right at `b`, the cursor on `file.txt`, the right panel active, Bifora in front; in about a tenth of a second. | scripted |
| BC-03 | `bifora -l /tmp/bfcli/a -r`; `bifora -s -l righe.txt`. | Tabs on both sides, the right one active; then the left tab shown moves to `b`, on `righe.txt`, no new tab. | scripted (through a link) |
| BC-04 | `bifora --view righe.txt:2`; `bifora --compare a b`. | The viewer opens at line 2; the comparison opens. | scripted (viewer) |
| BC-05 | `bifora -l /nope`; `bifora -x`; `bifora --help`; `bifora --version`. | "does not exist", code 1; "Unknown option", code 2; the help; the version. | scripted |
| BC-06 | Two copies of Bifora running; bring one to the front, `bifora -r …`; then the other. | Each time the tab opens in the copy in front. | scripted |
| BC-07 | Drop a folder on the icon in the Dock; `open -a Bifora /tmp/bfcli/a`. | A new tab in the active panel. | scripted (open -a) |
| BC-08 | Settings → Terminal. | The note says where `bifora` is and whether it leads to this copy; Install proposes the folders of the PATH you can write to, or gives the `sudo ln` command to copy. | scripted (note) |

### 12s. Menus and help

| ID | Steps | Expected | Checked |
|---|---|---|---|
| H-01 | Look at the menu bar. | Bifora, File, Edit, Selection, View, Panels, Tools, Commands, Git, Go, Window, Help. File has the Archive and Copy to Clipboard submenus; Panels the tabs and Swap Panels, Target = Source, Switch Panel; Tools the searches, Compare and Synchronize Folders, disk space, checksums, links and the executable bit. | scripted (Panels, Tools, Help, File) |
| H-02 | Every shortcut of the menus. | The same keys as before the menus moved; no two items share one. | scripted |
| H-03 | Help → Bifora Manual (Cmd+?). | The PDF of the manual in the language of the interface opens; without it in the app, the manual on GitHub. | never |
| H-04 | Help → Keyboard Shortcuts; type `tab`. | Every key of the menus with its menu (and submenu), and the keys of the file list; typing filters the list. | scripted (list) |
| H-05 | Help → What's New, Bifora on GitHub, Report a Problem. | The release of this version, the repository, a new issue with the versions of Bifora and macOS written in it. | never |
| H-06 | Help, the search field at the top. | macOS searches the menus by name. | never |

### 12t. Right-click menus

Setup: a repository with `a.swift` changed since the commit, `b.swift`, a folder `src` and `x.zip`; the other panel on its parent.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| RM-01 | Right click on `a.swift`, on `src`, on `x.zip`. | Open, Open in the Other Panel, Open With (the usual application first, then the others, Other Application…; not for folders), View, Quick View in the Other Panel (ticked while it is on), Edit, Compare Files, the file operations, Pack (and Unpack on the archive), Git (Stage, Unstage, Discard Changes…, Stash Chosen Files…, Show Diff, Show History, Show Authors of the Lines (Blame), Open on the Remote's Website, Add to .gitignore, Stop Tracking…, and Resolve Conflict… on a file in conflict) inside a repository, My Commands when there are some, Show in Finder, Copy Path, Copy as Context; Calculate Size on a folder, Checksums on a file. | scripted |
| RM-02 | Right click below the rows, and on `..`. | New Folder, New File, Paste, Refresh, Sort (the order ticked), Show Hidden Files, Open Terminal Here, Launch Agent Here, Calculate Folder Sizes, What Takes Space, Copy Path of the Folder, Show the Folder in Finder, Add to Bookmarks; in a history, the commands that change files dimmed. | scripted |
| RM-03 | New File (Shift+F4), `new.txt`. | The file is made, the cursor on it, and it opens in the editor; a name that exists is refused. | scripted (file made) |
| RM-04 | Right click on the path above a panel; choose a folder; hold Option. | Every folder up to the disk, the one shown ticked; a choice goes there with the cursor on the folder you came from; with Option the items say "in the Other Panel" and open it there. Below: Copy Path of the Folder, Open in the Other Panel, Open Terminal Here, Show the Folder in Finder, Add to Bookmarks. On a server, its folders up to `/`. | scripted (list) |
| RM-05 | Right click on the branch. | Status, Show Changed Files, Commit, Fetch, Pull, Push, Branch. | scripted |
| RM-06 | Right click on a tab; close a tab and Panels → Reopen Closed Tab (Shift+Cmd+T). | Duplicate, Open in the Other Panel, Move to the Other Panel (not for the only tab), Copy Path, Close, Close Others, Close Tabs to the Right (not for the last one), Reopen Closed Tab; the closed tab comes back. | scripted (menu) |
| RM-07 | Right click on the command line; on the output after `echo hi`. | The usual Cut, Copy, Paste, then History with the latest commands, Insert File Name, Path, Current Folder, Run in Terminal, Clear the Line. The output: Copy All, Save Output…, Repeat "echo hi", Stop (only while running), Clear Output. | scripted |
| RM-08 | Show History, right click on a commit. | Open the Commit, Show Diff, Open on the Remote's Website, the commands of Commit under the Cursor, Copy Hash, Copy Message. | scripted |
| RM-09 | Viewer and Compare Files: right click on a line. | The cursor goes there; Open in Editor at This Line, Copy Path and Line, Go to Line…, Find…; in the comparison Open This Side in Editor, next and previous difference, Swap Sides (the window opens again with the sides exchanged). | scripted (lists) |
| RM-10 | Search in Files, Find Files, Git Status: right click on a row. | The row is selected; Open in Editor, View, Show in Panel, Copy Path, Copy Path and Line; Go to File, View, Edit, Show in Finder, Copy Path; Go to File, Stage, Unstage, Copy Path. | scripted (Search in Files) |

### 12u. Quick filter

Setup: a folder with `Forecast.swift`, `Station.swift`, `app.ts`, `notes.txt` and a folder `sub`; mark `notes.txt` and `Station.swift`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| Q-01 | View → Quick Filter (Option+Cmd+F), type `swift`. | A field opens above the list; only `..`, `Forecast.swift` and `Station.swift` stay; the status line starts with "Filter "swift": 3 hidden" and counts one marked of two. | scripted |
| Q-02 | Type `*.ts;*.txt`. | `app.ts` and `notes.txt`. | scripted |
| Q-03 | Return; F5. | The rows have the keyboard; only the marked files shown are copied. | never |
| Q-04 | Esc in the field (or Option+Cmd+F again). | Every row again, both marks back. | scripted (closed) |
| Q-05 | Enter `sub`, come back. | The filter is gone. | never |

### 12v. Recent folders

| ID | Steps | Expected | Checked |
|---|---|---|---|
| RF-01 | Visit `/tmp/bfqf`, its `sub`, back up; Go → Recent Folders (Option+Down). | A menu under the header of the active panel: `/tmp/bfqf`, `/tmp/bfqf/sub`, then the earlier ones, the folder shown ticked; a choice goes there; with Option, in the other panel. | scripted (in the path menu) |
| RF-02 | Right click on the path. | A Recent Folders submenu with the same list. | scripted |
| RF-03 | Clear the List; quit and open Bifora again. | The list is empty, then fills again; it survives a new launch. | never |

### 12w. Quick view

Setup: a folder with a Swift file, a PNG picture and a subfolder.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| QV-01 | Cursor on the Swift file, View → Quick View in the Other Panel (Ctrl+Q). | The other panel shows the name, the folder and size, and the code with colours and line numbers; the two panels keep their widths. | scripted |
| QV-02 | Move to the picture, then to the folder. | Quick Look shows the picture, then the folder. | scripted (Quick Look chosen; its picture never) |
| QV-03 | A file inside an archive, on a server, a commit. | A note says the quick view shows files of this Mac. | never |
| QV-04 | Ctrl+Q again; or Tab to the other panel. | Its files come back. | never |
| QV-05 | A text file over 1 MB. | Its first MB, said so in the line under the name. | never |
| QV-06 | Cursor on a JSON on one line, an XML and a binary property list, a Markdown file, an RTF text, an SVG picture. | The JSON one value per line and the property lists as XML, with colours and line numbers; the Markdown as a document, with its pictures, without numbers; the RTF and the SVG drawn by Quick Look. Text and Formatted are at the top (not for the binary property list). | scripted |
| QV-07 | Text at the top, then another such file; Formatted. | Both show as they are written, then laid out again; the keys stay with the list. | scripted (keys never) |
| QV-08 | A JSON that is not valid; a Markdown file over 1 MB. | Text, without Text and Formatted at the top. | scripted |
| QV-09 | With the quick view on, Cmd+, → For Developers → Viewer: turn off Line numbers; change the theme. | The preview follows at once. | scripted (theme only) |
| QV-10 | Right click on a file → Quick View in the Other Panel, twice. | On, then off; ticked in the menu while on. | scripted |

### 12x. Change attributes

Setup: `notes.txt` with mode 644 and `app.ts` with 600.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| AT-01 | Mark both, Tools → Change Attributes (Cmd+I). | The sheet: dates (not ticked), the permission grid with owner read and write ticked, group read half ticked, octal `6?0`; the tags they share. | scripted |
| AT-02 | Tick owner execute, untick others read, tags `Blue`, `Work`; Apply. | `notes.txt` 740, `app.ts` 700; both have the tags Blue and Work; nothing else changes. | scripted |
| AT-03 | Modified ticked, a date; Now. | The date is written; Now ticks both dates at the present moment. | scripted (date) |
| AT-04 | A folder, What the folders hold too. | The change reaches every item inside. | never |
| AT-05 | A file of another user. | The error is shown in the sheet, which stays open. | never |
| AT-06 | Two files in different groups; Cmd+I. | Owner shows the user; Group shows "Different: each stays as it is". | scripted |
| AT-07 | Group: a group of your own (`everyone`); Apply. | Both files change group, no password asked. | scripted |
| AT-08 | Owner: root, or a group you are not in; Apply; then cancel the password. | macOS asks for an administrator's password; with it, the owner changes; cancelled, the sheet says "Owner and group not changed: cancelled" and the rest is applied. | never |

### 12y. Spotlight

| ID | Steps | Expected | Checked |
|---|---|---|---|
| SP-01 | Find Files in the project folder, With: Spotlight, in the folder; name `*.md`, text `quick filter`. | Only the Markdown files that contain it, at once. | scripted |
| SP-02 | Tools → Find with Spotlight (Option+Shift+Cmd+F); name `SpotlightTests`. | The window is set to the whole Mac; the file is found wherever it is. | scripted |
| SP-03 | Spotlight with neither name nor text. | "With Spotlight, give a name or a text to find." | never |
| SP-04 | Subfolders unticked; hidden files unticked. | Only files directly in the folder; nothing under a hidden folder. | never |
| SP-05 | Show in Panel on the results. | The files found become the list of the active panel. | never |

### 12z. Compare with a branch or commit

Setup: a repository tagged `v1`; then `a.txt` changed, `b.txt` removed, `docs/new.md` added.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| CB-01 | Git → Compare with Branch or Commit…, `v1`. | The active panel, "— compared with v1", lists `a.txt` and `docs/new.md`; the status line counts 2 different, 1 new, 1 removed; the other panel shows the folder as it was in `v1`, with `b.txt`. | scripted |
| CB-02 | Shift+F3 on `a.txt`. | Compare Files: `v1:a.txt` on the left, the file on the right, one changed line. | scripted |
| CB-03 | Shift+F3 on `docs/new.md`. | "“new.md” is new". | never |
| CB-04 | A name that is no branch, tag or commit. | The error says so; the panels stay. | never |
| CB-05 | F5 from the other panel. | An old version is copied back. | never |

### 12za. Resolve a merge conflict

Setup: a repository where `main` and `feature` both changed lines 2 and 18 of `app.swift`; `git merge feature` stopped in conflict.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| MC-01 | Cursor on `app.swift`; the Git menu and the Git submenu of the file. | Resolve Conflict… is there and enabled; on a file not in conflict it is disabled. | scripted |
| MC-02 | Git → Resolve Conflict…. | "Conflict 1 of 2", "Ours (HEAD)" and "Theirs (feature)" side by side; the resulting file below with the conflict marked and in view; Save and Mark Resolved disabled. | scripted |
| MC-03 | Use Ours, then Both, Theirs First. | The window moves to the next conflict by itself; the result shows the lines chosen; "Resolved: 2 of 2"; Save and Mark Resolved enabled. | scripted |
| MC-04 | Save and Mark Resolved. | The file is written as shown; `git status` shows it staged (`M `), no longer in conflict; the window closes and the panel shows the new state. | scripted |
| MC-05 | Cmd+↑, Cmd+↓, Cmd+1…4, Esc. | Move between conflicts, choose, close without writing. | never |
| MC-06 | A file in conflict whose markers were already removed by hand. | "No conflict markers in …" suggests staging it. | never |
| MC-07 | Open in Editor. | The file opens in the chosen editor with its markers. | never |
| MC-08 | With the conflict still open: Git → Commit…, then Stage All; Stage on the file. | Each is refused with "There are still conflict markers in: app.swift"; Commit… does not ask for a message; `git status` still shows `UU`. | scripted (Commit… and Stage All), auto (all three, core only) |
| MC-09 | Resolve every conflict with Use Ours, so that nothing differs; Git → Status, then Commit…. | Status says "Merge to complete with a commit"; Commit… is enabled, its dialog says that it completes the merge and "Include every change" is not ticked; after it `git log` shows a commit with two parents. | scripted (resolved from a terminal) |
| MC-10 | With the merge stopped: the Git menu; Abort the Merge…, and confirm. | The menu has "Continue the Merge…" and "Abort the Merge…"; after it no file is in conflict and the branch is where it was. | scripted |
| MC-11 | A rebase stopped in conflict: Git → Status; Continue the Rebase with the conflict open, then after resolving and staging it. | Status says "Stopped: rebase"; the first time git's refusal opens the output pane; the second the rebase ends and the header shows the branch again. | scripted |
| MC-12 | A rebase stopped in conflict: Abort the Rebase…. With nothing stopped: the Git menu. | The branch and the files are as before the rebase. Otherwise both items are dimmed, "Continue What Stopped" and "Abort What Stopped…". | auto (the rebase, core only); scripted (the menu) |

### 13. Bookmarks

| ID | Steps | Expected | Checked |
|---|---|---|---|
| BM-01 | Click the star next to the locations dropdown, or press Ctrl+D. | A menu with the bookmarks, then Add/Remove for the current folder, Rename… when it is a bookmark, and Manage Bookmarks…. Empty at first. | scripted (content only) |
| BM-02 | Cmd+D in two different folders; Cmd+D again in the same one. | Both are added; the repeat only beeps. The star is filled while the current folder is a bookmark. | scripted |
| BM-03 | Pick a bookmark from the menu in each panel. | That panel goes to the folder. The bookmark of the current folder has a check. | scripted |
| BM-04 | Remove the current folder from the menu. | It leaves the list; the star empties. | scripted |
| BM-05 | Manage Bookmarks…: rename one, change a path, reorder, remove, add with the folder chooser. | The Bookmarks section of the settings opens; every change shows at once in the menus. | never |
| BM-06 | Quit and relaunch. | Bookmarks are still there, in the same order. | scripted |
| BM-07 | Pick a bookmark whose folder no longer exists. | An error message; the panel stays put. | never |
| BM-08 | In a bookmarked folder, Rename “name”… in the bookmarks menu, type a new name; then again with the name left empty. Open the menu holding Option. | The bookmark takes the new name in the menu and in Settings → Bookmarks; the empty name gives back the folder's. With Option each bookmark reads Rename “name”… and renames that one. | scripted (Option never) |
| BM-09 | Settings → Bookmarks: select a bookmark, click Rename, type a new name and press Return; then Rename again, type something and press Esc. | Return keeps the new name in the list, in the menu and on any tab of that folder; Esc leaves the name as it was. | scripted |
| BM-10 | Open a tab on a bookmarked folder; enter a subfolder and come back; rename the bookmark; hover the tab. Then turn off "On tabs, the name of the bookmark instead of the folder's" in Settings → Bookmarks. | The tab reads the bookmark's name only on the bookmarked folder and follows the rename at once; the tooltip shows the full path. Turned off, the tab reads the folder's name. | scripted |

### 14. Settings

| ID | Steps | Expected | Checked |
|---|---|---|---|
| P-01 | Bifora → Settings… (Cmd+,). | A window with one tab per section, in alphabetical order of their titles in the current language. | scripted |
| P-02 | Formats → Dates: try every style and a custom pattern such as `EEE d MMMM yyyy`. | Dates in the panels change at once; month names follow the language of the interface. | scripted |
| P-03 | Formats → Numbers: try every separator style. | Sizes in the panels and the example line follow. | scripted |
| P-04 | Formats → File sizes: Abbreviated / In bytes. | The Size column switches between `1.2 MB` and exact bytes; free disk space stays abbreviated. | scripted |
| P-05 | Language: choose another language. | A note says it applies at the next launch; Restart Now becomes available. | scripted (not the click) |
| P-06 | Press Restart Now. | The app quits and reopens in the chosen language. | never |
| P-07 | Choose System language. | The app follows the first of macOS's preferred languages that it supports, English otherwise. | auto |
| P-08 | Quit and relaunch. | Formats and language are remembered. | scripted |
| P-09 | Terminal: open the menu. | Terminal and every other known terminal installed on this Mac (iTerm2, Ghostty, kitty, WezTerm, Alacritty), with their icons, then Other Application…. | scripted (closed menu only) |
| P-10 | Choose iTerm2, then Commands → Open Terminal Here; Shift+Return with a command. | iTerm2 opens a window in the folder and runs the command; no `Bifora-*.command` is left in the temporary folder. | scripted (Open Terminal Here) |
| P-11 | Choose Ghostty, kitty, WezTerm or Alacritty, if installed, and repeat P-10. | The same, in that terminal. | never |
| P-12 | Other Application…: pick an application with no bundle identifier; then one that is installed. | A beep and no change; then the application is chosen and gets the script to open. | never |
| P-13 | With `defaults write it.santin.Bifora terminalApp dev.example.missing`, open the section and press Shift+Return. | An orange note says the application is not installed; the command runs in Terminal. | scripted (the note) |
| P-14 | Columns: choose Left, tick and untick columns, reorder them by dragging and with Move Up / Move Down. | The left panel follows at once; the list shows the name, then the shown columns in order, then the hidden ones. Header menu → Column Settings… opens this section on the side clicked. | scripted (the section; not the clicks) |
| P-15 | Columns → Permissions: Octal number; Owner and Group: By number. | The panels show `644` and the numeric uid and gid. | never |

### 15. Localisation

Run with the interface in Italian and again in English.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| I-01 | Open every menu of the menu bar. | Every item is in the chosen language; no stray text in the other one. | scripted (English: main window, dropdown, dialogs seen) |
| I-02 | Trigger the prompts (F5, F6, F7, F8, Shift+F6, Option+F5, Go to Folder, Select Group). | Titles, messages and buttons are in the chosen language. | never |
| I-03 | Provoke errors (copy onto itself, unreadable archive, write into an archive). | Messages are in the chosen language. | never |
| I-04 | Open Customize Toolbar and a file chooser. | The parts provided by macOS follow the chosen language too. | never |
| I-05 | Check the first-launch permission requests (Desktop, Documents, local network…). | Their explanations are in the chosen language. | never |

### 16. Robustness

| ID | Steps | Expected | Checked |
|---|---|---|---|
| RB-01 | Open a folder with tens of thousands of files (e.g. a large `node_modules`). | It lists in a reasonable time; scrolling and sorting stay fluid. | never |
| RB-02 | Work with `name with [brackets] *star.txt` and `però è così.txt`: copy, rename, pack, insert into the command line and run `cat` on it. | Every command handles the names correctly. | auto |
| RB-03 | Open a folder you have no permission to read. | An error message; the panel stays where it was. | never |
| RB-04 | Unplug an external disk shown in a panel. | The panel falls back to an existing folder; no crash. | never |
| RB-05 | Start a copy while another one holds the window with its progress sheet; then send the first to the background and start the second. | The window is busy while the first sheet is shown; once the first runs in the background, the second starts and both run side by side in Operations in Progress. | never |
| RB-06 | Switch between light and dark appearance. | Every part of the window stays readable. | never |
| RB-07 | Leave the app open for a long session with tabs on changing folders. | Memory use stays stable; lists keep updating. | never |

### 17. Git

Turn on Settings → For Developers → Git → Turn on the git features. Make a repository under the test folder with a commit, then: modify a file,
stage another, change a staged one again, add a new file, change a file in a
subfolder, and list a folder and a pattern in `.gitignore`.

| ID | Steps | Expected | Checked |
|---|---|---|---|
| G-01 | Open the repository in a panel. | A Git column appears after the name: `M` orange (modified), `M` green (staged), `MM` (both), `A` green (added), `?` (untracked). Clean files have no mark. | scripted |
| G-02 | Look at the folders. | A folder with changes inside has a dot: orange if something is not staged, green if all of it is, red with a conflict. An untracked folder has `?`. | scripted |
| G-03 | Look at the ignored files and folders. | Their names are dimmed like hidden files; no mark. | scripted |
| G-04 | Look at the path header. | At its right end: the branch, `↑n` commits to push, `↓n` to pull, `●n` changed files. Its tooltip says the same in words. | scripted (not the tooltip) |
| G-05 | Enter a subfolder; an untracked folder; an ignored folder. | Only the files inside are marked; in an untracked folder every row is `?`; in an ignored one every row is dimmed. | scripted (subfolder) |
| G-06 | Go to a folder outside any repository; into an archive. | The Git column and the branch disappear and the name column takes the room. | scripted (outside a repository) |
| G-07 | From a terminal, modify a file and run `git add` on another. | Within a couple of seconds the marks and the count in the header follow, without touching the panel. | scripted |
| G-08 | Run `git commit`, `git switch` and `git init` from the command line of Bifora. | The header and the marks follow when the command ends; after `git init` in a plain folder the column appears. | never |
| G-09 | Open the same repository in both panels and in several tabs. | All of them show the same state and change together. | scripted (two panels) |
| G-10 | Settings → For Developers → Git: turn the git features off and on. | Off (as on a first launch): no Git menu, no Git buttons in the toolbar nor in Customize Toolbar, no Git submenu in the right click, no Git keys in Keyboard Shortcuts, nothing on F3 with Option, no column and no branch in any panel. On: all of it comes back, the buttons before the flexible space. | scripted (not Customize Toolbar) |
| G-11 | Check out a commit (`git switch --detach`); make a repository with no commits. | The header shows the short commit in brackets; the new repository shows its branch and every file as `?`. | auto (core only) |
| G-12 | Open a linked working tree (`git worktree add`) and a submodule. | Each shows its own branch and state. | auto (working tree, core only) |
| G-13 | Hover over a mark. | A tooltip says what it means ("Staged: modified · Not staged: modified"). | scripted (texts only) |
| G-14 | Work in a repository while a build writes into an ignored folder. | The panels stay responsive; git is not run for those changes. | never |
| G-15 | Open the Git menu inside a repository, with the cursor on `..` and on a file; then in a folder outside any repository. | Inside: every item is available, Stage and Unstage only with a file chosen. Outside: every item is dimmed except Create Repository… and Clone Repository…, and so are the Git buttons of the toolbar. | scripted (menu) |
| G-16 | Mark a modified file, an untracked one, a folder with changes and an ignored file; Git → Stage (Ctrl+S). | The files turn green (`M`, `A`), the dot of the folder turns green, the ignored file is left alone without a message; the marks are cleared. | scripted |
| G-17 | Mark a staged file, a folder with staged changes and a clean file; Git → Unstage (Ctrl+U). | The staged ones go back to orange; the files on disk are untouched; the clean file is left alone. | scripted |
| G-18 | Delete a tracked file in a subfolder, then stage the subfolder; or Git → Stage All. | The deletion is staged too: the dot of the folder is green and `git status` shows `D`. | auto (core only) |
| G-19 | On a file with staged and unstaged changes: Git → Show Diff (Option+F3). Also with several files marked, on an untracked file, on `..`. | A window with the patch in sections Staged / Not staged / Untracked: added lines green, removed red. On `..` it covers the folder shown. Cmd+F searches, Esc closes. | scripted (text and picture; not Cmd+F, Esc) |
| G-20 | Git → Show Changed Files (Ctrl+G). | The active panel lists every changed file of the repository with its path, tab named Changes, header ending with "changed files". `..` goes back to the root of the repository. | scripted |
| G-21 | In that list: stage a file, unstage another, commit; change a file from a terminal. | The list follows the repository: committed files leave it, newly changed ones enter it. | scripted (stage, unstage, commit) |
| G-22 | Git → Commit… (Shift+Cmd+K) with some files staged; write a message of several lines. | A dialog says the branch and how many files are staged and not; Return starts a new line, Cmd+Return commits, and Commit is dimmed while the message is empty. Only the staged files are committed; the header shows one more commit to push. | scripted (commit and picture of the dialog; not the keys) |
| G-23 | Git → Commit… with nothing staged. | "Include every change" is ticked and cannot be unticked: the commit takes every change, new files included. | never |
| G-24 | Git → Commit… and tick "Include every change" with some files staged. | Everything is committed, not only what was staged. | never |
| G-25 | Commit in a repository whose hook refuses it, or without `user.name`. | The message of git or of the hook is shown; nothing is committed. | auto (core only) |
| G-26 | Show search results from inside a repository in the panel. | The Git column stays, with the state of each result. | never |
| G-27 | With the cursor on `..` at the root of a repository: Git → Show History (Ctrl+L). | The other panel becomes active and lists the commits, newest first: short name, subject, branches and tags in brackets, date. Tab named History, header ending with "history", only the Name and Date columns. The status line says who made the commit under the cursor and how many commits there are. | scripted |
| G-28 | The same on a file; on a folder; with several files marked. | Only the commits that touched them; the header says of what. The history of a single file goes on through its renames. | scripted (a file) |
| G-29 | Press Return (or double-click) on a commit. | The panel shows the files of that commit as they were, as a folder inside `… @ <commit>.tar`. From the history of a file it opens on that file. | scripted |
| G-30 | Inside a commit: walk the folders, F3 on a file, F5 to copy a file or a folder to the other panel. | It behaves as any archive: read-only, and the copy brings the old version back. | never (it is the archive code, see section 10) |
| G-31 | Press Return on `..` at the top of a commit. | Back to the history it was opened from, with the cursor on that commit. | scripted |
| G-32 | On a commit of a history: Git → Show Diff (Option+F3). | The differences window shows the commit: author, date, message and its patch; in the history of a file, only that file. | scripted (whole repository) |
| G-33 | In a history: F5, F6, Shift+F6, F7, F8, F4, mark with Space or Cmd+A; drag a row. | Nothing happens: commits are not files. The matching menu items are dimmed. | scripted (commands sent by name; not keys, mouse, menus) |
| G-34 | With a history open, make a commit (from Bifora or a terminal) or switch branch. | The list follows within a couple of seconds. | never |
| G-35 | Show the history of a repository with no commits. | An empty list. | auto (core only) |
| G-36 | Quit with a tab inside a commit and relaunch within a week. | The tab opens inside the commit again. | never |
| G-37 | Git → Push with commits to send; then Fetch and Pull. | A sheet appears if it takes more than a moment. What git said is in the output pane (Ctrl+Shift+O), which opens by itself only if git failed. After a push the header shows no commits to send. | scripted (a remote on disk; not the sheet) |
| G-38 | Push a new branch that follows no remote branch. | It goes to `origin` (or to the only remote) and follows it from then on. | auto (core only) |
| G-39 | Push, fetch or pull from a real server; press Cancel on the sheet during a long one. | The command works with the keys and passwords that work in the Terminal without typing anything; Cancel stops it and shows no error. | never |
| G-40 | Pull when the remote has commits and so does the branch; pull with a conflict. | Git's own message in the output pane; with a conflict the files show `U` in the panel. | never |
| G-41 | Open Git → Branch. Click the branch in the header of a panel. | The local branches, the current one ticked; branches of the remotes with no local one in a submenu; New Branch…; Delete Branch. The same menu opens under the header. | scripted (menu content; not the click) |
| G-42 | Choose another branch; then a branch of a remote. | The panel shows the files of that branch and its name in the header. The remote branch becomes a local one that follows it. | scripted (local); auto (remote, core only) |
| G-43 | Switch branch with changes that the other branch would overwrite. | Git's refusal is shown; nothing changes. | auto (core only) |
| G-44 | New Branch… with a name; with an empty one; with `--x`. | The branch is made from the commit checked out and becomes the current one; empty cancels; the odd name is refused. | scripted (a name); auto (the others, core only) |
| G-45 | Delete Branch on a merged branch; on one with commits of its own. | A question first; for the second a further, plainer one before its commits are lost. | scripted (merged); auto (the other, core only) |
| G-46 | Git → Stash → Stash Changes…, with and without a description. | Every change, new files included, leaves the folder; ignored files stay. The stash is listed in the menu with its description and date. | scripted |
| G-47 | Pop the Latest Stash; from the submenu of a stash: Apply and Keep, Pop, Show Diff, Delete…. | The changes come back (and the stash goes, or stays with Apply); Show Diff opens the patch; Delete asks first. | scripted (pop the latest) |
| G-48 | Git → Remotes: Add Remote…, Change Address…, Remove…. | The list shows each remote with its address and follows every change; Remove asks first. | scripted (add, remove) |
| G-49 | Open the Branch, Stash and Remotes submenus outside a repository. | Each has one dimmed line saying the active panel is not in a repository. | scripted (Branch) |
| G-50 | In a folder outside any repository: open the Git menu. | Only Create Repository… and Clone Repository… are available. | scripted |
| G-51 | Git → Create Repository… and confirm. | The files are untouched; `.git` appears (with hidden files shown) and a `.gitignore` with `.DS_Store`, unless the folder had one. The Git column and the branch appear, every file is `?`, and Create Repository… is dimmed from then on. | scripted |
| G-52 | Git → Clone Repository…: give an address, accept the proposed folder name. | A sheet while it runs; the new folder appears with the cursor on it, and git's words are in the output pane. | scripted (a repository on disk; not the sheet) |
| G-53 | Clone into a name that exists already; from an address that does not exist; cancel a long clone. | Git's error in the output pane, which opens; nothing is left behind. | auto (the first two, core only) |
| G-54 | Clone from a real server (SSH and HTTPS). | It works when `git clone` works in the Terminal without typing anything. | never |
| G-55 | On an untracked file, then on an untracked folder: Git → Add to .gitignore. | A line with the exact path is added to the `.gitignore` at the root of the repository (`/name`, `/folder/`); the row is dimmed. Asked twice, nothing is added twice. | scripted (a folder) |
| G-56 | The same on a file git already tracks. | The line is added, and a question offers to stop tracking it; accepted, the file stays on disk, dimmed, and `git status` shows `D `. | scripted |
| G-57 | The same on files named `a[1]*.txt` and `trailing space `. | Only those files are ignored, not others that the name would match as a pattern. | auto (core only) |
| G-58 | In a repository with changes: Git → Status (Ctrl+T). | A window named after the repository: the branch and how it stands with its remote, the counts of staged, not staged and untracked files, then one row per changed path with its mark and what changed. Conflicts first, then staged, then not staged, then untracked; a renamed file shows where it was, a deleted one is listed. | scripted |
| G-59 | In that window: Show in the Other Panel. | The panel beside the one the command came from lists the changed files (as Ctrl+G does in the active panel) and takes the focus. Pressed again, it fills the same panel. | scripted (once) |
| G-60 | Double-click a row, or select it and press Return (Go to File). On a deleted file. | The active panel opens the folder of the file with the cursor on it; for a deleted file, its folder. | scripted (an existing file) |
| G-61 | With the window open, stage, commit or change files from the panels or a terminal. | The list follows within a couple of seconds, keeping the selection where it can. | never |
| G-62 | Git → Status in a clean repository; then outside a repository. | "No changes: the working tree is clean" and both buttons dimmed; outside a repository the command is dimmed. | never |
| G-63 | Press Esc in the window; open it again from another repository. | Esc closes it; opened again it shows the other repository. | never |
| G-64 | Mark a modified file and a new one: Git → Discard Changes…; also on a folder, on a deleted file (through its folder or the Status window), on a renamed one. | A question says how many go back to the last commit and how many new ones leave the folder. The files are as in the last commit, staged changes included, the new ones are gone, and the versions of before are in the Trash. | scripted (a modified and a new file, with the question made scriptable for the run); auto (the others, core only) |
| G-65 | Discard on a file in conflict; on a clean or ignored file; on `..`. | The command is dimmed. | never |
| G-66 | Discard while another git command holds the index (`touch .git/index.lock`). | Git's error; the file is as it was before, not in the Trash. | auto (core only) |
| G-67 | Git → Commit… with a file staged: tick "Amend the last commit". | The message of the last commit appears if the field was empty; after it `git log` has as many commits as before, the last one with the file added and the new message. | scripted |
| G-68 | Git → Commit… in a clean repository, with the last commit pushed. | The dialog says "Amend the last commit on main", with its message, the box ticked and fixed, and a warning in red about the push. The header then shows `↑1 ↓1`. | scripted |
| G-69 | On a tracked file, then on a folder: Git → Stop Tracking…. On an untracked or ignored one. | After a question the files stay on disk as `?` and `git status` shows them deleted (`D `). On the others the command is dimmed. | scripted (a file); auto (a folder, core only) |
| G-70 | Git → Branch → Show History of → another branch. | The other panel lists the commits of that branch, "— history of" its name; the branch checked out does not change. | scripted |
| G-71 | On a commit of that history: Apply to the Current Branch (Cherry-Pick)…; then again on the same one. | After a question naming commit and branch, the branch has one more commit with those changes. The second time git says there is nothing to commit, and nothing is left halfway. | scripted (once); auto (twice, core only) |
| G-72 | On a commit of the history: Undo with a New Commit (Revert)…; a cherry-pick that conflicts, then Abort. | A commit "Revert …" takes the changes out. With a conflict the file shows `U`, Status says "Stopped: cherry-pick", and Abort takes everything back. | scripted |
| G-73 | On an older commit: New Tag Here…, then New Branch from Here…; the same from Git → Commit under the Cursor. | The tag appears on the row and the cursor stays on that commit; the new branch is checked out, its history ends there. | scripted (commands sent by name) |
| G-74 | Git → Branch → Merge into “main” → a branch that goes in cleanly; then one that conflicts. | A question names both sides. The first is merged, git's words in the output pane; the second opens the pane with git's message, and the files show `U`. | scripted |
| G-75 | Git → Tags: New Tag… with a message and without; Show History; Push to the Remote; Delete…. | The list has each tag with its date, newest first; a push sends only that tag to `origin`; Delete asks first. | scripted (from a commit, with a message; push; delete); auto (the others, core only) |
| G-76 | Push a tag with several remotes, none called `origin`; with no remote. New Tag… with a name already taken, with `--x`. | An error says why; nothing changes. | auto (no remote and the names, core only) |
| G-77 | On a file changed in several commits and since the last one: Git → Show Authors of the Lines (Blame); click a commit; rest the pointer on it. On an untracked file, a folder, two marked files, a picture. | Each line has its commit, date, author and number, those not committed say so; the click opens that commit in the Diff window and this one stays; the tooltip says the message. Dimmed on the others, an error on the picture. | scripted (lines and click; dimmed on two files and in a history); auto (untracked and picture, core only); by hand (the tooltip) |
| G-78 | With the remote on GitHub: Open on the Remote's Website on a file, a folder, `..`, a commit of a history. A scripted run prints the address (`page:`) and opens nothing. | The pages `/blob/main/…`, `/tree/main/…`, `/tree/main`, `/commit/…`. | scripted |
| G-79 | The same on a commit not pushed, on a new file, with a remote on a disk; on a branch that follows nothing; with a token in the address of the remote; on GitLab, Bitbucket, Codeberg. | An error says to push first, or that the remote is not on a website. Otherwise the page of the commit checked out, never with the token, each site in its own form. | scripted (the errors on a commit and on a disk); auto (the others, core only) |
| G-80 | With something staged in a file, mark another changed one and a folder with a new file inside: Stash Chosen Files…, then Pop. The same on a renamed file and on a deleted one, staged. | Only their changes leave the folder and are in the stash; the staged file stays staged. Pop brings them back. | scripted; auto (renamed and deleted, core only) |
| G-81 | `git config core.fsmonitor 'touch /tmp/ran; false'` in a repository, then enter it: answer no, leave and come back, open Go to File; restart, answer yes. The same with the setting in a submodule. | The question lists the setting; Return does not confirm it. After no: no marks, no second question, the files are listed, `/tmp/ran` is not there (a prompt in the terminal that shows the git state may make it). After yes: marks as usual. | scripted (no and yes, in the repository); auto (the submodule and the other settings, core only); by hand (the keys) |

## Known limitations

These are choices or gaps, not failures.

- Files can be added to, replaced in and removed from the archives Bifora
  can make (zip, tar and its compressed forms, 7z), by unpacking and packing
  the whole archive again: a big one takes that time. Renaming and new
  folders inside an archive are not possible, nor changing rar, cpio,
  tar.zst, jar or an archive opened inside another one.
- The password of a protected zip is given to the system's `tar` on its
  command line: while it runs, another user of the same Mac could read it
  with `ps`. Only zips can be protected; encrypted 7z and rar archives
  cannot be read.
- Copies do not check the free space first: a destination that fills up
  gives an error for each file that no longer fits. Sockets and devices are
  not copied (an error each); hard links are copied as separate files.
- An operation in the background still asks its questions (a file that
  already exists, an error) in a dialog that holds the whole app until it is
  answered. Operations in the background are not coordinated with each
  other: two that write the same files at the same time get in each other's
  way. Rename, new folder, trash and delete start in the window; a long one
  can be sent to the background from its sheet. Git commands cannot.
- The columns other than name, extension, size and date stay empty inside
  an archive.
- Files inside an archive cannot be dragged out, and edits to a file opened
  from an archive stay in a temporary copy.
- The first opening of a very large archive reads its whole index and blocks
  the window meanwhile.
- In the command output mode (Settings → Terminal → Command line) a line
  has no terminal behind it: interactive programs (`vim`, `ssh`, `top`)
  need the built-in terminal or Shift+Return, and only the folder carries
  over from one command to the next, not shell variables. In the built-in
  terminal, the panel does not follow a `cd` made in a shell on a server,
  container or pod.
- A new language applies at the next launch.
- The viewer reads texts up to 16 MB whole; larger ones are shown a line at
  a time, without colours or wrapping, and lines longer than 4,000
  characters are cut there. A large file in UTF-16 shows its first 16 MB.
  The comparison of files works line by line up to 16 MB a file; larger
  and binary files are compared byte by byte only, and nothing can be
  copied from one side to the other.
- SFTP shows the progress file by file, not within a file: a single large
  file shows no progress until it is done. A file cannot replace a folder
  nor a folder a file: those are left out and named. A file edited with F4
  goes back to the server only while Bifora is open, and replaces the file
  there without checking whether someone else changed it meanwhile.
  Servers are reached with the `ssh` of macOS: keyboard-interactive logins
  other than a password and a passphrase are not supported.
- `bifora` finds a running Bifora by a socket each one opens: a copy of 0.3.0 or
  older has none, and the command then opens a new Bifora beside it.
  Bifora is brought to the front through LaunchServices; on some versions
  of macOS a window of another space may stay where it is.
- The MCP server offers tools only, no resources or prompts, and answers
  one agent call at a time on the main thread. It reaches only the Bifora
  whose `--mcp` the agent starts: with two copies of the app, the one that
  listens is the one open.
- Disk space is measured in the blocks files use: files that share their
  blocks (hard links, APFS clones) count once for each name, so a folder
  may seem to take more than it frees. Calculate Folder Sizes, like Space,
  counts the length of the files instead. Other volumes and the targets of
  links are not entered.
- The highlighting of recent changes looks into each folder of the list
  every five seconds, up to 20,000 entries a folder; changes deeper than
  that are not seen, and build folders (`node_modules`, `.build`) count like
  any other. Inside archives only the dates of the rows count.
- The colours of the viewer come from a simple scanner, not a parser:
  regular expressions in JavaScript and nested string interpolation can
  confuse them.
- A tab showing search results reopens on the searched folder after a relaunch.
- The Finder's own sidebar favourites are protected by macOS and are not read;
  the Favourites section lists the standard folders.
- Bookmarks have no submenus and no paired folder for the other panel.
- Git has no commands to discard changes, amend a commit, merge or rebase a
  branch, or for tags; use the command line.
- Add to .gitignore writes exact paths in the `.gitignore` at the root of
  the repository: patterns such as `*.log`, and `.gitignore` files in
  subfolders, are edited by hand.
- Push, fetch, pull and clone cannot ask for a password or a passphrase, nor
  whether to trust a new server: they work when the same command works in
  the Terminal without typing anything, and otherwise show git's error. Do
  it once from the Terminal (Shift+Return in the command line).
- A branch that follows no remote branch is pushed to `origin`, or to the
  only remote; with several remotes and none called `origin` the first push
  is for the command line.
- Stash always takes new files too, and bringing a stash back does not
  restore what was staged.
- A history lists the 2000 most recent commits, in one line each, without
  the graph of branches and merges.
- Opening a commit writes all its files to an archive in the caches folder
  first (removed after a week): in a very large repository this takes time,
  with nothing on screen meanwhile. Files the repository marks
  `export-ignore` are not in it.
- A tab showing a history reopens on the folder of the repository after a
  relaunch.
- The Git column cannot be sorted by.
- A deleted file has no row, not even in the list of changed files: it
  counts in the dot of its folder and in the number in the header, and is
  staged with its folder or with Stage All.
- The differences of an untracked folder are not shown, only its name.
- A folder reached under a name that differs in case from the one git knows
  shows no marks.
- In a very large repository the marks arrive some time after the list.
- Without the certificate of `Scripts/make-signing-identity.sh` the app is
  signed ad hoc: after each rebuild macOS asks again for the permissions it
  had granted.

## Reporting a failure

For each failed or blocked test record:

```text
ID:            F-04
Outcome:       fail | blocked
Build:         output of `git rev-parse --short HEAD`, release or debug
macOS:         version
Language:      it | en
Steps taken:   only where they differ from the plan
Observed:      what happened, with the exact text of any message
Expected:      from the plan
Attachments:   screenshot or snapshot PNG, console output
```
