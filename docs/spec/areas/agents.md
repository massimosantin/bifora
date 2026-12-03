# Agents: Copy as Context, Launch Agent, MCP server, secrets

## Purpose

Bifora works with language models and coding agents both ways: it hands
files to a chat or an agent, starts an agent in the folder being looked at,
and lets an agent ask what the user is looking at and show things in
Bifora, without ever changing files. Files that may hold secrets are named
before they leave the Mac or go into Git (constitution, principle 11). The
highlighting of files changed lately, useful to see what an agent touched,
is in [git.md](git.md) (GIT-100 to GIT-102).

## Concepts

- **Context**: one text made of files, each with its path and its content,
  to paste into a chat with a language model.
- **Secret file**: a file that probably holds passwords, keys or tokens,
  recognised by its name or, when small, by what it holds.
- **Agent**: a coding agent that runs in a terminal (Claude Code, Codex and
  others), installed by the user.
- **MCP server**: Bifora's own program started by an agent with `--mcp`,
  which speaks the Model Context Protocol to the agent and passes each
  request to the Bifora the user sees.
- **Tool**: one request an agent can make to the MCP server.
- **Targets**: as in [panels.md](panels.md): the marked items, or the item
  under the cursor.

## Requirements

### Copy as Context

- **AGT-01** File → Copy to Clipboard → Copy as Context
  (Option+Shift+Cmd+C), also in the right-click menu of a row and in the
  toolbar, must put on the clipboard the targets as one text: each file
  once, in path order, with its path from the top of the repository (from
  the folder shown outside one; a file outside that base by its whole
  path) and its content.
- **AGT-02** A folder must bring the files inside it: in a repository those
  git does not ignore, committed or new; elsewhere all but hidden files and
  the folders of dependencies and builds (`.git`, `node_modules`, `.build`,
  `DerivedData`, `Pods`, `.venv`, `venv`, `__pycache__`, `target`, `dist`,
  `build`, `.gradle`, `.idea`, `.swiftpm`). A file chosen by itself is
  copied even when git ignores it or it is hidden. A link to a folder among
  the targets counts as the folder; links inside a folder are not followed.
  A folder a link leads to out of the repository counts as outside one.
- **AGT-03** Binary files and files over 256 KB must stay out, and the text
  must stop growing at 1 MB, the files past it left out. The status line
  must say how many files were copied, about how many tokens they make
  (four characters a token) and how many were left out; its tooltip lists
  each one left out with its reason (binary, too large, over the limit,
  unreadable). With no text file to copy the clipboard is not touched and
  the status line says so.
- **AGT-04** The text must be Markdown (unless changed), each file a
  heading with its path and its content in a fenced block named after its
  language, the fence longer than any run of backticks inside; or XML, a
  `<documents>` element with one `<document>` per file holding `<source>`
  (the path) and `<document_content>`. Settings → For Developers → File →
  Copy as Context chooses.
- **AGT-05** Copy as Context must be dimmed inside an archive, in a history
  and on a remote location.

### Secrets

- **AGT-10** With Settings → For Developers → File → Secrets on (unless
  turned off), files whose names usually hold secrets must have their name
  in the secret colour (purple unless the theme changes it), with a tooltip
  saying why: `.env` and its variants (not `.env.example`, `.sample`,
  `.template`, `.dist`, `.defaults`); private SSH keys (`id_rsa`,
  `id_ed25519` and the like); keys and certificates (`.pem`, `.p12`,
  `.pfx`, `.p8`, `.keystore`, `.jks`, `.ppk`); password databases
  (`.kdbx`); credentials (`.npmrc`, `.pypirc`, `.netrc`, `.git-credentials`,
  `.htpasswd`, `.pgpass`, `credentials`, `credentials.json`, `secrets.json`
  and its YAML and TOML forms, `.dockercfg`, `auth.json`,
  `service-account*.json`, `*.secret`, `*.secrets`). Public keys and
  Keynote's `.key` files are not secrets by name. The panels judge by name
  only.
- **AGT-11** Before files are copied as context, copied or moved from this
  Mac to a remote location ([remote.md](remote.md)), packed into an archive
  (`archives.md`) or put into the Git index by Stage, Stage All or a commit
  of every change ([git.md](git.md)), Bifora must look through them
  (folders, and links to folders among the targets, searched through, `.git`
  and the folders of dependencies left out) and, when some probably hold
  secrets, name them with their reasons (the first eight, then how many more)
  and ask.
- **AGT-12** Besides names, files up to 256 KB must be searched for keys and
  tokens: private keys, AWS access keys, GitHub tokens, Anthropic and
  OpenAI keys, Slack tokens, Google API keys and Stripe live keys. Larger
  files are judged by their name only.
- **AGT-13** For Copy as Context the question must offer Leave Them Out
  (the default: the others are copied), Include Them Anyway, and Cancel
  (nothing is copied, and the status line says so). The other commands
  offer Cancel (the default: nothing is done) and Go On Anyway.
- **AGT-14** With Secrets off there must be no colour and no question.

### Launch Agent Here

- **AGT-20** Commands → Launch Agent Here (Ctrl+Cmd+A), also in the
  right-click menu below the rows and in the toolbar, must run the agent's
  command in the terminal chosen in Settings → Terminal (`terminal.md`),
  with the user's shell configuration, as if typed there. It starts in the
  folder of the active panel or, when Starts in says so, at the top of its
  repository (the folder shown outside a repository).
- **AGT-21** Settings → For Developers → Editor and Agent must offer as
  Agent Claude Code (`claude`, the default), Codex (`codex`), Gemini CLI
  (`gemini`), Aider (`aider`), OpenCode (`opencode`) and Other command. The
  Command field follows the choice and can be edited, options included
  (`claude --continue`); a command that is not exactly one of the list
  shows Other command.
- **AGT-22** An agent that is not installed must leave the terminal saying
  the command is not found, open in the folder. Launch Agent Here is dimmed
  on a remote location.

### The MCP server

- **AGT-30** Settings → For Developers → Editor and Agent → "Agents can read
  the panels and show you files (MCP)" must be off unless turned on, and
  take effect at once.
- **AGT-31** Copy the Command for Claude Code must copy `claude mcp add
  --scope user bifora -- <program of the running Bifora> --mcp`, the path
  quoted for the shell when needed; Copy the JSON Entry must copy a
  `"bifora"` entry with that program as `command` and `["--mcp"]` as
  `args`, for the `mcpServers` section of other agents.
- **AGT-32** Started with `--mcp`, Bifora's program must open no window and
  speak the Model Context Protocol (JSON-RPC 2.0, one message a line on
  standard input and output) until its input ends: server `bifora` with
  the version of the app; the protocol version asked when supported
  (2024-11-05 to 2025-11-25), the latest otherwise; tools only, the seven
  of AGT-41 to AGT-47; no reply to notifications; errors for bad JSON and
  unknown methods or tools.
- **AGT-33** Each call must be passed to the Bifora the user sees through a
  connection only the same user of the Mac can open. When Bifora is not
  running and the option is on, it is opened in the background and
  answers. With the option off, the answer says that Bifora does not take
  requests from agents and where to allow them, and Bifora is not opened.
- **AGT-34** No tool may change, move or delete files: they read the panels
  and change only what Bifora shows.

### The tools

- **AGT-40** Tools that take a panel must accept `active` (the default),
  `other`, `left` or `right`. Paths must be absolute, `~` allowed; a
  relative path, a missing file or a wrong argument gives an error that
  says what is wrong.
- **AGT-41** `get_state` must answer, as JSON, which side is active and,
  for each panel, its location, its kind (folder, archive, list of files,
  git history, or the kind of remote location), the number of items, the
  item under the cursor and the marked items (the first 1,000, with their
  count beyond).
- **AGT-42** `get_selection` must answer the absolute paths of the marked
  files of a panel, one a line, or the file under the cursor when none is
  marked, or that nothing is selected.
- **AGT-43** `show_path` must show a folder in a panel, or the folder of a
  file with the cursor on it, showing hidden files when the item is hidden,
  and bring Bifora to the front. The address of a remote location
  (`sftp://`, `docker://`, `k8s://`) opens it.
- **AGT-44** `mark_files` must go to the folder of the files in a panel and
  mark them, the cursor on the first. Files of different folders are
  refused, pointing to `show_files`; missing ones are named.
- **AGT-45** `show_files` must list files from any folders in the active
  panel, as a list of results under their common folder (`..` goes back to
  it), each once, up to 10,000; the answer says how many paths were
  missing or repeated, and fails when none exists.
- **AGT-46** `view_file` must open a file in the viewer (`viewer.md`), at a
  line when given; a folder or a missing file is refused.
- **AGT-47** `compare_files` must open the comparison of two files
  (`viewer.md`), `left` and `right`; each must be an existing file.

## Limits

- Copy as Context leaves out binary files, files over 256 KB and what is
  past 1 MB of text; the count of tokens is an estimate.
- Secrets are recognised by name and by a few patterns of well-known keys:
  others are not found. The panels colour by name only.
- Launch Agent Here does not install the agent and does not run on a
  remote location.
- The MCP server offers tools only, no resources or prompts, and answers
  one call at a time. It reaches only the Bifora whose program the agent
  starts: with two copies of the app, the one that listens is the one
  open.

## Acceptance

- AGT-01 to AGT-05: X-01 to X-05 (12e); the pages of For Developers: E-00.
- AGT-10 to AGT-14: Z-01 to Z-05 (12m).
- AGT-20 to AGT-22: LA-01 to LA-03 (12k); the right-click menu below the
  rows: 12t RM-02.
- AGT-30 to AGT-47: AG-01 to AG-09 (12o).
- Automated tests: Copy as Context, Secrets, Agents and MCP in TESTING.md
  (the protocol, the seven tools and their schemas, the socket: its
  folder of mode 700, itself 600, a folder of someone else refused).
- AGT-02, links to folders: the automated tests of linked folders.
- Not covered: AGT-05 on a remote location, AGT-11 for a move to a remote
  location, AGT-41 with an
  archive or a remote location, AGT-43 with a hidden item or a remote
  address, the 10,000 paths of AGT-45, AGT-46 with a folder.

## In Bifora

Copy as Context is `ContextExport` (BiforaCore) and `copyAsContext` in
`MainWindowController.swift`; secrets are recognised by `Secrets`
(`Secrets.swift`) and asked about by `SecretsWarning`
(`SecretsWarning.swift`). The agents are `AgentPreset` and `AgentFolder`
(`Agents.swift`) and `launchAgent` in `MainWindowController.swift`. The
protocol, the tools offered and the socket are `MCPServer`, `MCPTools`,
`MCPSocket` and `MCPSocketListener` (`MCP.swift`); `main.swift` starts
`MCPBridge` for `--mcp`, and `MCPService` listens in the app
(`MCPService.swift`); the tools run in `MainWindowController+Agents.swift`.
The settings are the Editor and Agent and File pages of
`DeveloperSettings.swift`.
