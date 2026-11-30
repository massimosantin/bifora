# Bifora specification

This folder describes **what Bifora does**, area by area, in words that do
not depend on how it is built. It is the reference for what the app is meant
to do: the manual explains how to use it, [TESTING.md](../../TESTING.md)
checks that it does it, the code is one way of doing it.

It is written for people and for coding agents alike: someone who has never
seen Bifora should be able to understand each area, and an agent should be
able to rebuild or change it without guessing.

## How it is organised

| File | What it holds |
|---|---|
| [constitution.md](constitution.md) | The principles every area follows and no feature may break. |
| `areas/*.md` | One file per area of the app: what the user can do there, as numbered requirements. |
| [open-issues.md](open-issues.md) | Where the manual, TESTING.md or the code disagree with the specification, until fixed. |

### Areas

| Area | File | Status |
|---|---|---|
| Panels, tabs and navigation | [areas/panels.md](areas/panels.md) | written |
| File operations | [areas/file-operations.md](areas/file-operations.md) | written |
| Remote locations: servers, containers, pods | [areas/remote.md](areas/remote.md) | written |
| Archives | [areas/archives.md](areas/archives.md) | written |
| Command line and terminal | [areas/terminal.md](areas/terminal.md) | written |
| Viewer and comparison of files | [areas/viewer.md](areas/viewer.md) | written |
| Finding: Find Files, Search in Files, Go to File, quick filter | [areas/search.md](areas/search.md) | written |
| Folders compared and synchronised | [areas/compare-sync.md](areas/compare-sync.md) | written |
| Git | [areas/git.md](areas/git.md) | written |
| Agents: Copy as Context, Launch Agent, MCP server, secrets | [areas/agents.md](areas/agents.md) | written |
| Disk space and utilities (checksums, multi-rename, attributes) | [areas/utilities.md](areas/utilities.md) | written |
| Commands: project commands, your own commands | [areas/commands.md](areas/commands.md) | written |
| Appearance: themes, colours, fonts | [areas/appearance.md](areas/appearance.md) | written |
| Settings, languages, menus, Dock menu, `bifora` command | [areas/app.md](areas/app.md) | written |
| Updates and releases | [areas/updates.md](areas/updates.md) | written |

## How an area is written

Each area file has the same parts, in this order:

1. **Purpose**: what the area is for, in two or three sentences.
2. **Concepts**: the words the area uses, defined once (a *panel*, a
   *marked* item, a *remote location*…). Other areas may refer to them.
3. **Requirements**: numbered `AREA-NN`, grouped under headings. Each one
   says what the user can do or see, and what must hold, using **must** for
   what is required and **may** for what is allowed. A requirement describes
   behaviour that can be observed from outside: keys, menus, dialogs,
   results on disk or on a server. It does not name classes, frameworks or
   languages.
4. **Limits**: what the area deliberately does not do, so that a missing
   behaviour is not mistaken for a bug.
5. **Acceptance**: the test cases of [TESTING.md](../../TESTING.md) that
   check the requirements, by their IDs (`F-04`, `K-11`…). A requirement
   with no test case is listed as *not covered*.
6. **In Bifora**: where the area lives in the macOS implementation (Swift
   and AppKit), for orientation. This part is not normative: another
   implementation (Trifora, say) keeps the requirements and ignores it.

Requirement IDs are never reused: a requirement that is dropped stays in the
file marked *withdrawn*, with the version that dropped it.

## Keeping it true

The specification changes with the code, in the same commit:

- A new feature adds or changes the requirements of its area, as it adds
  its sections to the manuals, its cases to TESTING.md and its line to
  CHANGELOG.md.
- A change of behaviour changes the requirement first, then the code.
- A fix that brings the code back to a requirement needs no change here; a
  fix that changes what is right does.
- Where the manual, TESTING.md and the code disagreed when an area was
  written, the requirement follows the code unless the code is wrong; each
  difference is listed in [open-issues.md](open-issues.md) and removed from
  there once the manual, TESTING.md or the code is put right.
