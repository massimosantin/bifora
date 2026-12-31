# Viewer and comparison of files

## Purpose

F3 shows the file under the cursor, Shift+F3 compares two files side by
side, Ctrl+Q turns the other panel into a preview that follows the cursor,
and F4 opens files in the user's own editor. Bifora's viewer reads text of
any size, shows any file as bytes and lays out JSON, property lists and
Markdown; it never changes a file. Viewing and editing on a server or in a
container are in [remote.md](remote.md); a file of a Git commit is viewed
as described in `git.md`.

## Concepts

- **Quick Look**: the preview of macOS, which shows pictures, PDFs,
  documents, media and folders.
- **Viewer**: Bifora's own window for a file, with three modes: **Text**,
  **Hex** and **Formatted**.
- **Large file**: a file over 16 MB, which the viewer does not read whole.
- **Comparison**: the window of Compare Files, with two files side by side.
- **Quick view**: the other panel turned into a preview of the file under
  the cursor of the active one.
- **Editor**: the application chosen in Settings → For Developers → Editor
  and Agent to edit files, or, when none is chosen, the application macOS
  uses for plain text.

## Requirements

### Opening a file

- **VIEW-01** F3 (File → View) on a file or folder must open its Quick Look
  preview, and F3 again close it. While it is open, Up, Down, Home, End,
  Page Up and Page Down must keep moving through the list and the preview
  follow the cursor. A file inside an archive is previewed from a copy
  (ARC-14).
- **VIEW-02** With Settings → For Developers → Viewer → "F3 opens files in
  Bifora's viewer" ticked (off unless chosen), F3 must open files in the
  viewer instead, except pictures, PDFs, audio and video, presentations,
  spreadsheets, word-processing documents, RTF, fonts and ePub books, which
  stay in Quick Look.
- **VIEW-03** File → View in Bifora must open the file under the cursor in
  the viewer whatever the setting and whatever the file; on a folder, on
  `..` or in a Git history it gives a beep.
- **VIEW-04** Each file must have one viewer: viewing a file already open
  must bring its window to the front and read the file again. The title of
  the window is the file's name, the subtitle its folder (inside an
  archive, its path there). The size and place of the window are kept for
  the next one.
- **VIEW-05** Esc must close the find bar when it is open, otherwise the
  viewer; F3 and Cmd+W must close the viewer.
- **VIEW-06** The viewer must open in Formatted on a file that can be laid
  out (VIEW-31), in Hex on any other binary file, and in Text on anything
  else; Text and Hex remain a choice. Opened on a line or to follow the end
  of a file, it must open in Text. A file opened in Formatted by the viewer
  itself that cannot be laid out after all must show in Text, without a
  message.

### Text

- **VIEW-10** Text (Cmd+1) must show the file with line numbers and the
  colours of its language, chosen from its name: Swift, C, C++,
  Objective-C, C#, Java, Kotlin, JavaScript, TypeScript, Go, Rust, Python,
  Ruby, PHP, shell scripts, SQL, JSON, YAML, TOML and INI-like
  configuration, XML, HTML, CSS, Markdown, Makefiles, Dockerfiles, patches
  and logs. Markdown is shown as source, with its marks coloured.
- **VIEW-11** The encoding must be chosen by itself (from a byte order mark,
  else UTF-8 when the text is valid UTF-8, else Windows Latin 1) and can be
  changed from a menu that offers Automatic (naming the one found), UTF-8,
  UTF-16 LE, UTF-16 BE, Windows Latin 1 and Mac Roman; the text is shown
  again at once. The menu is available in Text only.
- **VIEW-12** The status line of the viewer must show the number of lines,
  the size, the encoding, the line endings (LF, CRLF, CR, or LF/CRLF when
  mixed) and the language, and say when only part of the file is shown.
- **VIEW-13** Colours, Line numbers and Wrap must be switches at the top of
  the window. A change shows at once in every viewer, and becomes the
  default kept in Settings → For Developers → Viewer (Colours and Line
  numbers on, Wrap off unless changed). Texts of more than about four
  million characters are shown without colours.
- **VIEW-14** Cmd+= and Cmd+− must make the text one point larger or
  smaller, from 8 to 32 points (a beep beyond), and Cmd+0 bring back the
  usual 12 points. The size is shared by the viewer, the comparison and the
  quick view, and is also set in Settings → Appearance (`appearance.md`).
- **VIEW-15** Cmd+R must read the file again.

### Large files

- **VIEW-20** Texts up to 16 MB must be read whole. A larger text whose
  lines end with a single byte (UTF-8, Latin encodings) must open at once
  and be shown a line at a time, scrolling smoothly to its end, without
  colours or wrapping; lines longer than 4,000 characters are cut there.
  The status line says "large file: shown a line at a time". A larger text
  in UTF-16 shows its first 16 MB, and the status line says so.
- **VIEW-21** Hex must read only the rows on the screen, so that a file of
  any size opens at once.

### Hex and Formatted

- **VIEW-30** Hex (Cmd+2) must show any file as rows of 16 bytes: the
  offset in hexadecimal (eight digits at least), the bytes in hexadecimal
  with a wider gap after the eighth, and the same bytes as characters, with
  a dot for those that cannot be printed.
- **VIEW-31** Formatted (Cmd+3) must be offered for JSON (by its name, or a
  text starting with `{` or `[`), property lists (XML or binary) and
  Markdown, and be dimmed for other files. JSON must be laid out one value
  per line with indentation, keys in their order and empty containers
  kept; a text that is not valid JSON goes back to Text, with a message
  when Formatted was chosen by hand. JSON over 16 MB is not laid out. A
  property list, binary ones too, must be shown as XML; in Text, a binary
  one shows its bytes. In Formatted the content must keep a margin from the
  edges of the window, wider than in Text.
- **VIEW-32** Formatted Markdown must read as a document: headings, bold,
  italic, inline code, struck text, links (VIEW-34), pictures (VIEW-33),
  numbered and nested lists, quotes, code blocks, rules and tables with
  their header, in the colours of the theme. A line break inside a
  paragraph reads as a space, and paragraphs wrap whatever Wrap says;
  Colours, Line numbers and Wrap are dimmed there.
- **VIEW-33** A picture of a Markdown document that is a file on this Mac
  (written as Markdown or as an HTML `img`, its path from the folder of the
  document) must be drawn in its place: no wider than the view when the
  document was laid out, nor than the `width` the HTML asks for. A picture
  that is not there, or that is on the network, shows its description as a
  link to it: nothing is fetched from the network.
- **VIEW-34** A click on a link of a Markdown document must follow it. To a
  heading of the document (`#its-name`: the heading in lower case, hyphens
  for its spaces, no punctuation): the view moves there. To another file:
  a viewer of its own, on the heading the link names; a picture or a
  document that reads better in its application opens there. To a folder:
  the active panel shows it. Any other link (web, mail) is the system's
  to open. A link to a file that is not there only beeps. The quick view
  follows links in the same way.

### Finding and moving

- **VIEW-40** In Text and Formatted, Cmd+F must open the find bar; Cmd+G and
  Shift+Cmd+G find the next and the previous match.
- **VIEW-41** In a large file shown a line at a time and in Hex, Cmd+F must
  ask for a text and look for it in the bytes of the file from the row
  selected, ignoring the capitals of plain letters and going back to the
  top once; the row found is selected, and a text not found is said in the
  status line with a beep. Cmd+G finds the next one.
- **VIEW-42** Cmd+L must ask for a line number, from 1 to the last line, and
  select that line and bring it into view (in a large file still being
  read, as soon as its lines are known). In Hex it must ask for an offset
  in hexadecimal (with or without `0x`) and go to its row.
- **VIEW-43** F4 in the viewer must open the file in the editor at the line
  being read: the selected line, else the first one on the screen. In Hex
  and Formatted the file opens without a line.
- **VIEW-44** A right click on the text must move the cursor there and
  offer: Open in Editor at This Line, Copy Path and Line (`path:line`), Go
  to Line…, Find…; in Hex and Formatted, Open in Editor and Copy Path take
  the place of the first two.

### Following a file

- **VIEW-50** Follow, a switch at the top of the viewer, must show what is
  added at the end of the file within a second and scroll to it, as
  `tail -f` does, large files included. A file replaced (a log rotated) or
  made shorter must be read again from the start.
- **VIEW-51** Follow must be dimmed in Formatted, and choosing Formatted
  turns it off; it stops when the viewer closes.

### Quick view

- **VIEW-60** View → Quick View in the Other Panel (Ctrl+Q, also in the
  right-click menu of a row) must cover the other panel with a preview of
  the item under the cursor of the active one, which follows the cursor as
  it moves; the menu items are ticked while it is on, and both panels keep
  their widths.
- **VIEW-61** The quick view must show the item's name, its folder and size,
  then: for text, its first megabyte with line numbers and colours as the
  viewer's settings say (colours up to half a megabyte), saying "first MB
  shown" when the file is longer; for anything else, folders included,
  Quick Look.
- **VIEW-62** For an item inside an archive, on a remote location or in a
  Git history, the quick view must say that it shows files of this Mac and
  that F3 opens the file; with no item under the cursor (`..`), or a file
  that is gone, it says so.
- **VIEW-63** Ctrl+Q again, Tab to the other panel or a click in it must end
  the quick view and show that panel's list again, as it was.
- **VIEW-64** A file that can be laid out must show so in the quick view:
  JSON and property lists (binary ones too) as VIEW-31 says, Markdown as
  VIEW-32 says, RTF texts and SVG pictures through Quick Look. Text and
  Formatted at the top must choose between this and the file as it is
  written; the choice is kept, and does not take the keys from the list. A
  binary property list has no text to choose. JSON that is not valid, and
  JSON, property lists and Markdown over 1 MB, show as text (a binary
  property list that long through Quick Look), without the choice.
- **VIEW-65** A change of the viewer's settings or of the theme must show in
  the quick view at once.

### Comparing two files

- **VIEW-70** File → Compare Files (Shift+F3) must compare the two files
  marked in the active panel; with none or another number marked, the file
  under the cursor with the file of the same name in the other panel, or
  else with the file under the other panel's cursor. The file of the left
  panel goes on the left. When there is nothing to compare, a message must
  say what to choose. Files inside archives are compared from copies.
  Compare Files is dimmed when either panel is on a remote location
  (REM-25).
- **VIEW-71** Text files must be shown side by side with line numbers beside
  the real lines only: lines that only one file has face a gap on the
  other side, in red where removed and green where added; changed lines
  are yellow, with the changed words marked. Both sides scroll together;
  colours follow the viewer's setting.
- **VIEW-72** Cmd+Down and Cmd+Up, and the arrow buttons, must go to the next
  and the previous block of differences, the subtitle saying "Difference n
  of m" (a beep when there is none). The status line counts the lines
  changed, added and removed, and the blocks.
- **VIEW-73** Ignore whitespace must leave out changes of spaces only. When
  the texts are the same, the status line must say which of these holds:
  the files are the same; only the line endings differ (naming them); the
  text is the same, whitespace aside; the bytes differ (encoding, byte
  order mark or end of file).
- **VIEW-74** Files over 16 MB and binary files must be compared byte by
  byte: the window says why, then whether they are the same, or the first
  byte where they differ (in decimal and hexadecimal) and, when they
  differ, both sizes.
- **VIEW-75** Cmd+R (or Reload) must read both files again; Cmd+F, Cmd+G and
  Shift+Cmd+G find in the side with the keyboard; Cmd+=, Cmd+− and Cmd+0
  size the text; Cmd+W closes. F4 must open the side with the keyboard in
  the editor at the line of its cursor, or from a gap at the nearest line
  above. A right click on a side must offer Open This Side in Editor, Next
  and Previous Difference, and Swap Sides, which opens the comparison again
  with the sides exchanged.
- **VIEW-76** The comparison must never change the files.

### Editing in the user's editor

- **VIEW-80** F4 (File → Edit) must open the marked files, folders left out,
  or the file under the cursor, in the editor; several files open together.
  On a folder, on `..`, inside an archive or in a Git history, F4 gives a
  beep. On a remote location F4 edits a copy (REM-21).
- **VIEW-81** Settings → For Developers → Editor and Agent must list the
  system's text editor (with its name), then the known editors installed
  on this Mac with their icons, then Other Application…, which accepts any
  application. Without a choice, F4 uses the application macOS uses for
  plain text (TextEdit unless changed).
- **VIEW-82** When a file is opened at a line (from the viewer, the
  comparison or Search in Files), the editors that
  accept a line must open it there: Visual Studio Code (and Insiders),
  VSCodium, Cursor, Windsurf, Zed, Sublime Text, Xcode, TextMate, BBEdit,
  the JetBrains IDEs and Android Studio. Other editors, and any editor when
  telling it the line fails, open the file.
- **VIEW-83** Option+F4 (File → Open Folder in Editor) must open as a project
  the folder under the cursor, else the top of the repository the panel is
  in, else the folder shown. With the system's text editor, which does not
  open folders, a message must say to choose an editor.

## Limits

- The viewer only reads: files are changed in the editor.
- The colours come from a simple scanner, not a parser: regular
  expressions in JavaScript and nested string interpolation can confuse
  them.
- A large file is shown without colours or wrapping, with long lines cut;
  a large UTF-16 file shows its first 16 MB.
- The comparison works line by line up to 16 MB a file; larger and binary
  files are compared byte by byte only, and nothing can be copied from one
  side to the other.
- The quick view shows only files of this Mac, and at most their first
  megabyte of text.
- Changes made in the editor to a file opened from an archive stay in its
  temporary copy (see [archives.md](archives.md)).

## Acceptance

- Manual cases of section 12c of TESTING.md: VW-01 to VW-15; of 12f: E-00
  to E-06; of 12w: QV-01 to QV-10; the right-click menus of the viewer and
  the comparison: RM-09 (12t).
  - VIEW-02: VW-01; VIEW-31: VW-02, VW-03; VIEW-32 to VIEW-34: VW-04; VIEW-30: VW-05;
    VIEW-20, VIEW-41, VIEW-42: VW-06; VIEW-13, VIEW-14, VIEW-11: VW-07;
    VIEW-50: VW-08; VIEW-05: VW-09; VIEW-04 inside an archive: VW-10.
  - VIEW-70 to VIEW-74: VW-11 to VW-15; VIEW-75: E-05, RM-09.
  - VIEW-80 to VIEW-83: E-01 to E-06; VIEW-43: E-04.
  - VIEW-60 to VIEW-65: QV-01 to QV-10.
- Automated tests: Viewer and comparison of files (text told from binary,
  encodings, line endings, the index of the lines of a large file,
  languages and colours, JSON and property lists laid out, Markdown,
  hexadecimal rows, two texts lined up, the first differing byte) and
  Editors (how each kind of editor opens a file at a line) in TESTING.md.
- Not covered by a case: VIEW-01 (Quick Look moving with the cursor),
  VIEW-03 on a folder, VIEW-06 for a binary property list, VIEW-12 beyond
  VW-01, VIEW-15, VIEW-21 on a large file, VIEW-41 in Hex, VIEW-42 in Hex,
  VIEW-44 in Hex and Formatted, VIEW-51, VIEW-76.

## In Bifora

The viewer is `ViewerWindowController` in `ViewerWindow.swift`, with its
text views, `LineNumberGutter`, `SourceStyle` and `FileReader` in
`TextViews.swift`, and Markdown laid out by `MarkdownStyle` in
`MarkdownView.swift`. The comparison is `CompareWindowController` in
`CompareWindow.swift`; the quick view `QuickViewView` and
`toggleQuickView` in `QuickView.swift`. F3, View in Bifora, Compare Files,
F4 and Option+F4 start in `MainWindowController.swift`; editors are opened
by `EditorLauncher.swift`, and the settings are `DeveloperViewerSettings`
and `DeveloperToolsSettings` in `DeveloperSettings.swift`. In BiforaCore:
`TextSniffer`, `TextEncoding` and `TextLines` (`TextDecoding.swift`),
`LineIndex`, `SyntaxLanguage` and `SyntaxHighlighter`
(`SyntaxHighlighter.swift`), `FormattedKind`, `PrettyFormat` and `HexDump`
(`PrettyFormat.swift`), `MarkdownDocument` (`Markdown.swift`), `LineDiff`
and `FileBytes` (`TextDiff.swift`), and `Editor` (`Editors.swift`). The
tests are `ViewerTests.swift` and `MarkdownTests.swift`.
