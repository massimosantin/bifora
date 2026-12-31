# Constitution

The principles below hold for every area of Bifora. A requirement that
contradicts one of them is wrong, or the principle has to be changed first,
on purpose and here.

## 1. Two panels, keyboard first

Bifora is an orthodox file manager: two panels side by side, one active,
the other the usual destination of what the active one does. Every common
action has a key, and the keys follow the tradition of orthodox file
managers where macOS leaves them free (F3 view, F4 edit, F5 copy, F6 move,
F7 new folder, F8 delete, Tab to the other panel), adapted to the
conventions of the Mac where they clash (Cmd for the menu commands, the
Trash for deleting). The mouse works everywhere, but is never required.

## 2. The same keys everywhere

A folder of this Mac, an archive, a folder of an SFTP server, of a Docker
container or of a Kubernetes pod is shown and handled in the same way: the
same panel, the same keys, the same questions before overwriting. Where a
place cannot do something (an archive cannot be changed, a ConfigMap cannot
be written), the command is dimmed or refused with a message that says why,
never silently ignored.

## 3. No surprises

- Deleting goes to the Trash unless the user asks for a permanent delete,
  and a place with no Trash says so before deleting.
- Nothing is overwritten without a question, which shows both sides.
- Writing into a place marked as production asks first, naming it.
- What is only for specialists (developers, containers, Kubernetes) is
  turned on in Settings, or stays out of the way until used: someone who
  does not need it does not see it.
- A change of behaviour that users would notice is said in CHANGELOG.md and
  in the release notes.

## 4. The user's own tools and configuration

Bifora uses what is already on the Mac and configured by the user rather
than its own copy: `zsh` with the user's files, `ssh` and `~/.ssh/config`,
`git`, `docker` or `podman`, `kubectl` and `~/.kube/config`, the editor and
the terminal chosen in Settings. It finds them as the user's login shell
does, so that what works in the terminal works in Bifora.

## 5. Credentials stay where the system keeps them

Passwords go to the macOS Keychain, never to a file. Private keys are used
where they are, never copied; passphrases are asked each time unless the
user's own ssh agent keeps them. Passwords typed for an archive or a server
are passed to the tool that needs them and kept only in memory, for the
session.

## 6. Long work does not hold the window

An operation that may take time shows its progress after a moment, can be
cancelled, and, where it is safe, can be sent to the background while the
user goes on working. Quitting with work in progress asks first. Processes
Bifora starts (shells, port-forwards, followed logs) end when Bifora quits.

## 7. Native and light

Bifora is a native macOS app. A third-party component is added only when it
does what macOS does not, is under a permissive licence compatible with the
MIT License of Bifora, and its notice is shipped with the app
(THIRD-PARTY-NOTICES.md, Help → Acknowledgements). Today they are Sparkle
(updates) and SwiftTerm (the terminal).

## 8. Two languages

Every text the user sees exists in Italian and English, and the app follows
the language chosen in Settings. The manuals exist in both languages. No
text ships untranslated.

## 9. A core that can be tested

What Bifora knows about files, archives, servers, Git, clusters and the
rest lives apart from the windows, and is covered by automated tests,
including tests against real servers and real tools where they can be
started locally. The windows are checked by scripted runs of the app and by
the manual cases of TESTING.md.

## 10. Documentation is part of the feature

A feature is finished when, besides its code and its tests, it has its
requirements here, its sections in both manuals (and their PDFs), its cases
in TESTING.md, its place in the README and its line in CHANGELOG.md.

## 11. Nothing leaves the Mac unasked

Bifora sends no telemetry. It reaches the network only for what the user
asks (a server, a cluster, a container registry through the user's tools)
and for update checks the user allowed. Before files that may hold secrets
are copied as context, sent to a server, packed or staged in Git, it names
them and asks.
