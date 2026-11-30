# Open issues

Differences found while writing the specification, between what it
requires and what the manual, TESTING.md or the code say. Each is removed
from here once put right. The requirements follow the code unless the code
is the one that is wrong (section 1).

## 1. To decide

- **Return in the list of Synchronize Folders.** SYNC-26 and the case 12b
  Y-09 say Return shows the row in both panels, and the list handles Return
  that way; but Return is also the key of the Synchronize… button, which
  macOS serves first, so Return synchronises whenever there is something to
  synchronise and shows the row only while the button is dimmed. The manual
  now describes this. Either the button gives up Return (and the
  requirement stands) or the requirement changes. Not tried in the app.
- **Settings → Git off inside a repository.** With the Git state turned off,
  a folder in a repository is treated as outside one, so Create
  Repository… may be offered there (GIT). Not checked.

## 2. Minor

- Comments in the code place What Takes Space, Clean Up Build Folders and
  Search in Files under Commands, and Make Symbolic Link and Make Executable
  under File: the menu bar has them in Tools.
