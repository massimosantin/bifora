# Remote locations: servers, containers, pods

## Purpose

A panel can show a folder that is not on this Mac: on a server reached with
SSH, in a running Docker or Podman container, in a container of a
Kubernetes pod, or the ConfigMaps and Secrets of a namespace. The user works
there with the same keys as on this Mac (constitution, principle 2), with
the credentials and tools already configured (principle 4). This area also
covers the window of saved servers, the Kubernetes tools and the protection
of production contexts. The terminal and the command line on these places
are in `terminal.md`.

## Concepts

- **Remote location**: a folder of one of these places, with an address:
  - `sftp://user@host:port/path` for a server;
  - `docker://container/path` for a container of Docker or Podman;
  - `k8s://pod/path` for a container of a pod, with its context, namespace
    and container kept with the address and shown as
    `k8s://context/namespace/pod/container:path`;
  - the ConfigMaps and Secrets of a namespace, shown as
    `k8s://context/namespace (ConfigMap, Secret):path`.
- **Connection**: what reaches a place. One is kept per server and shared by
  everything done there.
- **Transport**: how the files of a server are reached: SFTP, or the
  server's shell when it offers no SFTP.
- **Saved server**: a server kept by the user under a name.
- **Context**: an entry of the user's Kubernetes configuration.
- **Production context**: a context whose name matches the patterns of
  Settings → Containers.

## Requirements

### Reaching a server

- **REM-01** Connect to SFTP Server (Ctrl+Cmd+K) must open the SFTP Servers
  window (REM-30). An address can be typed there as `user@server`,
  `user@server:/path`, `server:folder` (under the home folder),
  `sftp://user@server:port/path`, or a host of `~/.ssh/config`.
- **REM-02** Servers must be reached with the system's `ssh`, so that the
  user's keys, ssh agent and `~/.ssh/config` work as in the terminal. One
  master connection per server must be kept for a while after the last use
  and shared by everything done there, so that credentials are asked once.
- **REM-03** A server seen for the first time must have its key shown and
  confirmed before connecting. A passphrase or a password must be asked in
  Bifora's own dialog; a password may be kept in the Keychain on request
  and is tried first the next time. Cancel leaves the panel where it was.
- **REM-04** A panel on a server must show its folder with names (spaces,
  quotes, `*`, `[1]` included), sizes and dates; the header shows the
  address, the dropdown the server, the tab the folder. With no folder
  given, the home folder of the user on the server.
- **REM-05** A tab left on a remote location must connect again at the next
  launch, asking for what it needs.

### Servers with no SFTP

- **REM-10** A server that lets `ssh` in but offers no SFTP must be worked on
  through its shell instead, found on connecting, with the same address and
  keys and nothing to install. The status line of the panel must say so.
- **REM-11** Through the shell, listings come from `ls`, files travel through
  the ssh connection with their permissions and dates, and folders, renames
  and deletions use `mkdir`, `mv` and `rm`. The server needs a POSIX `sh`,
  whatever the user's login shell; what the login shell prints on starting
  must not reach the user or the files.
- **REM-12** Dates must be right whatever the time zone of the server, to the
  minute for recent files and to the day for older ones.

### Working on a remote location

- **REM-20** F3 and Return on a remote file must copy it to this Mac and show
  it in the viewer, or open it in its application. Return on an archive
  enters a copy of it; `..` goes back to the remote folder and the copy is
  deleted.
- **REM-21** F4 must open a copy of the file in the user's editor and send
  each save back, about a second later, saying so in the status line; a
  failed upload shows an error and is tried again at the next save.
- **REM-22** F5 and F6 must copy and move both ways between this Mac and the
  remote location, file by file, with the progress naming each file. Every
  clash must be asked about before anything is copied (OPS-10). A file
  cannot replace a folder nor a folder a file: those are left out and named
  at the end. A move removes from the source only what was copied, and the
  folders it emptied. A link to a folder of this Mac among the targets is
  sent as the folder; links inside a folder are not sent. A move of such a
  link removes the link, once all was sent, and never the files it leads to.
- **REM-23** Between two folders of the same server a move must be a rename;
  between two servers the files pass through this Mac.
- **REM-24** F7, Shift+F6 and F8 must make a folder, rename and delete there.
  Delete asks first and says that there is no Trash. A rename onto a name
  that is taken must be refused, not moved inside a folder of that name.
- **REM-25** Commands that need files on this Mac (packing, checksums, Git,
  Search in Files and others) must be dimmed while the active panel is on a
  remote location.
- **REM-26** Icons of remote items must follow their kind (a folder looks
  like a folder) without asking this Mac's disk.

### Saved servers

- **REM-30** The SFTP Servers window must list the saved servers by group,
  then those used lately and the hosts of `~/.ssh/config`; Connect opens the
  one chosen in the active panel, In the Other Panel in the other one.
- **REM-31** A saved server must keep a name, a group, the server, user,
  port, start folder, an SSH key of its own (used only for it), notes, and
  its password in the Keychain, which the editor shows without reading it
  and can forget or replace. Wrong values (a server with a space, a port
  out of range, a relative folder) must be refused before saving.
- **REM-32** New, Edit (Save on a server used lately or a host of
  `~/.ssh/config`), Duplicate and Delete must manage them. Deleting a saved
  server leaves its password in the Keychain until Forget. Delete (and
  Backspace) must also take a server used lately or a host of
  `~/.ssh/config` off the list, and off the locations dropdown, without
  touching the file; the host must still open by its name.
- **REM-33** The locations dropdown and the Dock menu must list the saved
  servers by name.

### Containers

- **REM-40** Settings → Containers must turn on or off, separately, the
  containers of Docker and Podman (on unless turned off) and the pods of
  Kubernetes (off unless turned on). What is off must not appear in the
  dropdown, in Go or in the Dock menu.
- **REM-41** With Docker on and `docker` or `podman` installed, the dropdown
  must list the running containers with their image, and Go → Open Docker
  Container must choose one and a folder (empty: its working folder).
  Docker not answering is said, with the reason. A stopped container is not
  started: Bifora says it is not running.
- **REM-42** A container needs `ls`, `mkdir`, `mv` and `rm`; images with no
  shell tools cannot be browsed. BusyBox images work as others.

### Kubernetes pods

- **REM-50** With Kubernetes on, the dropdown must have a section headed by
  the current context with the running pods of every namespace,
  `namespace/pod`, one item per container of a pod with more than one; Go →
  Open a Kubernetes Pod must choose any context, a running pod, a container
  and a folder.
- **REM-51** Bifora must use the `kubectl` of this Mac and the user's
  Kubernetes configuration, found as the login shell finds them, so that
  contexts, credentials and the plugins of the clouds work as in the
  terminal.
- **REM-52** The files of a pod's container must be worked on as those of a
  Docker container (REM-20 to REM-24), through `kubectl exec`; files travel
  with their dates and permissions without needing `tar` in the container.
  A pod that is not running is refused with its phase.

### Production

- **REM-60** Settings → Containers must hold the patterns of production
  contexts (`*` and `?`, separated by `;`, `*prod*` unless changed).
- **REM-61** A panel on a pod of a production context must show its header
  in red.
- **REM-62** Every write there must ask first, naming the context: copy or
  move into the pod, move out of it, new folder, rename, delete, and F4
  before the file opens. Answering no must leave everything as it was.

### Kubernetes tools

- **REM-70** Commands → Kubernetes must appear only with Kubernetes on.
- **REM-71** Container Log must show the log of a container in the viewer,
  the last lines and then each new one as it comes, until the viewer closes
  or Bifora quits. Previous Container Log must show the log of the run before
  the last restart. Away from a pod, both must let the user choose any
  container of any pod of the current context, running or not.
- **REM-72** ConfigMaps and Secrets must show a namespace (the active pod's,
  or one chosen) as read-only folders, `configmaps` and `secrets`, a folder
  per object and a file per key holding its value, a Secret's decoded.
  Writing there must be refused with a message; the status line says Read
  only; no commands run there.
- **REM-73** Render with Kustomize must show in the viewer the manifests a
  kustomization builds; Render with Helm the same for a chart, when helm is
  installed, and say so when it is not.
- **REM-74** Compare with the Cluster must show in the viewer the
  differences between the marked manifests (or a kustomization) and the
  current context, or say there are none.
- **REM-75** Apply to the Cluster must ask first, naming the context, ask
  again on a production context, and show the output of the apply with its
  exit code.
- **REM-76** Port-forward must forward a port of this Mac to one of the pod
  (`8080:80`, or one number for both) until stopped; the running ones must
  be listed in the Kubernetes menu and in the Dock menu, each with a way to
  stop it, and stop when Bifora quits. One that fails to start says why.

## Limits

- Progress over SFTP is file by file, not within a file.
- F4 sends saves back only while Bifora is open, and replaces the remote file
  without checking whether someone else changed it meanwhile.
- Servers are reached with the system's `ssh`: keyboard-interactive logins
  other than a password and a passphrase are not supported.
- Through the shell, a name with a line break cannot be copied.
- ConfigMaps and Secrets cannot be changed from Bifora.

## Acceptance

- Manual cases: 12l SF-01 to SF-13, 12l2 DK-01 to DK-08, 12l5 K-01 to
  K-12.
- Automated tests: SFTP, Servers without SFTP, Saved servers, Terminal on
  servers, Kubernetes and Kubernetes tools in TESTING.md, including tests on
  a private `sshd` started by the test (with SFTP, without, and with SFTP
  only) and, when a test cluster is given, on a real pod.
- Not covered: the move of a link to a folder (REM-22).
- Not covered by a scripted case: REM-03 with a password, REM-05, the
  window of REM-50 used with the mouse, REM-73 with Helm.

## In Bifora

Addresses are `RemoteLocation` and the operations a place offers are the
`RemoteFileSystem` protocol (BiforaCore). Its implementations are
`SFTPConnection` (with the shell transport in `SSHShell.swift`),
`DockerConnection`, `KubernetesConnection` and `KubeConfigDataConnection`;
kubectl's commands are `KubeCommands`. Connections, passwords and the
Keychain are in `RemoteSessions.swift`; the panel's remote work in
`MainWindowController+Remote.swift`; saved servers in `SavedServers.swift`
and `ServersWindow.swift`; the cluster, Settings → Containers and the
production guard in `Kubernetes.swift`; the Kubernetes tools in
`MainWindowController+Kubernetes.swift`.
