# Appearance: themes, colours, fonts

## Purpose

How Bifora looks: light or dark, the colours of its parts and of names by
kind, and the fonts of the panels, the command line and the viewer. Four
themes come ready; the user can make, change, share and remove themes of
their own. Everything is chosen in Settings → Appearance and applies at
once.

## Concepts

- **Appearance**: light or dark, for Bifora alone or as the system is.
- **Part**: a place of the interface that takes a colour (the background of
  the panels, the names, the cursor, the bar above a panel, the Git letters,
  the command line, the viewer, the colours of code…).
- **Theme**: a colour for each part, one for the light appearance and one for
  the dark, plus the rules of name colours. A part a theme gives no colour
  to takes the one macOS uses there.
- **Ready-made theme**: one of the four that come with Bifora; it cannot be
  changed. **Own theme**: one made by the user.
- **Name rule**: patterns of names (as in Select Group, PAN-33) with a light
  and a dark colour; files whose name matches are written in that colour.

## Requirements

### Settings → Appearance

- **LOOK-01** Settings → Appearance must have four pages, chosen at the top:
  Theme, Colours, Name Colours and Fonts. Each must show a small preview of a
  panel drawn with what is chosen, and none must be taller than about 600
  points. The page chosen last must come back the next time.
- **LOOK-02** Every change must apply at once to the main window and to the
  preview, without reopening anything. Windows already open with text in
  them, such as the viewer, take the new theme the next time they open.
- **LOOK-03** The appearance, the theme in use, the own themes and the fonts
  must be kept across launches.
- **LOOK-04** The Theme page must also hold the choice of marking the files
  of the cloud on their icons ([panels.md](panels.md), PAN-18 and PAN-19).

### Light and dark

- **LOOK-10** Appearance (Theme page) must offer As the System, Light and
  Dark, for Bifora alone, whatever the rest of the Mac uses.
- **LOOK-11** In both appearances, and with every ready-made theme, every
  part of the window must stay readable.

### Themes

- **LOOK-20** A theme must give a light and a dark colour to these parts,
  shown in these groups:

  | Group | Parts |
  |---|---|
  | Panels | background, names, folders, hidden and ignored, selected, secrets, broken links, cursor, cursor of the inactive panel, changed lately |
  | Header | bar of the active panel, bar of the inactive panel, text of the active panel's bar, locations menu, bookmarks |
  | Git | staged, not staged, in conflict |
  | Command line | background and text of the command line, background and text of the terminal and of the output, cursor of the terminal and commands in the output |
  | Viewer | background, text |
  | Code colours | comments, strings, numbers, keywords, directives, tags and keys, attributes, headings and sections, lines added, lines removed |

- **LOOK-21** Four themes must come ready:
  - **System**: no colours of its own; the panels look as before themes:
    names in the text colour, hidden and ignored ones grey, selected red,
    secrets purple, the cursor and the bar in the accent colour of macOS,
    the locations dropdown indigo and the star yellow.
  - **Classic Blue**, as on the commanders of DOS: blue background, cyan
    names, white folders, selected yellow, archives magenta, scripts green,
    pictures yellow; the bar of the active panel cyan, of the other dark
    blue; the command line black. The same in light and dark.
  - **Solarized**, with its light and its dark palette.
  - **High Contrast**: black on white, or white on black, with strong
    colours.
- **LOOK-22** A ready-made theme must never change: the first colour or rule
  the user changes on one must make a copy of their own, named
  "<theme> (custom)", put it in use with the change, and leave the
  ready-made theme as it was. Ready-made themes cannot be renamed or
  deleted.
- **LOOK-23** Duplicate must make a copy of the theme shown, named
  "<theme> (copy)", and put it in use.
- **LOOK-24** An own theme must be renamable (Rename…) and deletable
  (Delete…, after a question); deleting the theme in use goes back to
  System.
- **LOOK-25** A theme made, imported or duplicated must get a name no other
  theme has: "name 2", "name 3"… when the name is taken.
- **LOOK-26** The Theme page must offer how the locations dropdown and the
  bookmark star are told from the tabs, for every theme:
  - **Plain**: the controls of macOS, next to the tabs.
  - **Soft colours**, unless another is chosen: each on a light wash of its
    colour, with the border and the text made from it.
  - **Full colours**: each on its colour, the text black or white, whichever
    reads better.
  - **Separate area**: both on a background of their own, closed by a line.
  - **Tabs joined to the path**: both plain; the selected tab has the colours
    of the path bar and joins it.
  - **Star in the path bar**: the star at the end of the path bar, in the
    colour of its text, and a line between the dropdown and the tabs. The
    quick view, which covers the path bar, covers the star too.

### Colours

- **LOOK-30** The Colours page must list the parts by group (LOOK-20), each
  with a well for the Light appearance and one for the Dark; clicking a well
  chooses its colour, and the panels and the preview follow at once.
- **LOOK-31** ↺ beside a part must give it back the colour macOS uses there.

### Name colours

- **LOOK-40** The Name Colours page must list the rules of the theme, each
  with its patterns (typed in a field and confirmed with Return), a light
  and a dark colour, and − to remove it. Without rules, names take the
  colour of names.
- **LOOK-41** A file must take the colour of the first rule its name
  matches. Folders must never be coloured by a rule; selected, hidden and
  secret files keep their own colours.
- **LOOK-42** Add Rule must add a rule with a colour that reads well on the
  theme's background.
- **LOOK-43** Classic Blue and Solarized must come with rules for archives,
  scripts and pictures.

### Fonts

- **LOOK-50** The Fonts page must choose, for the panels, the command line
  and the viewer, a font family (the system's, or any installed; only
  fixed-width families for the command line and the viewer) and a size.
- **LOOK-51** The rows of the panels must grow and shrink with their font.
  The command line and the command output must use the font of the command
  line.
- **LOOK-52** The size of the viewer must be the one that Cmd+= and Cmd+−
  change in the viewer (`viewer.md`); a viewer opened afterwards
  uses the family chosen.

### Sharing themes

- **LOOK-60** Export… must write the theme shown to a JSON file; Import…
  must read one and add it as an own theme.
- **LOOK-61** An imported theme must get an identity of its own, so that it
  never replaces a theme already there, and a free name (LOOK-25). A file
  holding a list of themes gives its first one. Parts Bifora does not know
  and colours it cannot read must be left out; a file that holds no theme
  must be refused with a message.
- **LOOK-62** Colours must be written as `#RRGGBB`, or `#RRGGBBAA` when not
  opaque, and read also as `#RGB`; anything else is not a colour.

## Limits

- One theme for the whole app: the two panels cannot have different ones.
- Names are coloured by their name only, not by content or type, and
  folders never.
- Menus, dialogs and the other parts drawn by macOS follow the appearance
  but not the theme.
- A viewer already open keeps its colours until it is opened again.

## Acceptance

- Manual cases: 12l4 TH-01 to TH-13; 16 (robustness) RB-06 for LOOK-11.
- LOOK-04: 4 V-13.
- Automated tests: Themes in TESTING.md (colours read and written, the
  ready-made themes, the role of each kind of code, the first matching rule
  and folders never, own themes kept as JSON, import, free names).
- Not covered: LOOK-02 for the windows already open, LOOK-24 (rename and
  delete are in TH-04 but not scripted), LOOK-31 and LOOK-42 by hand only
  (TH-04, TH-07).

## In Bifora

The theme in use, the own themes, the appearance and the fonts are
`AppTheme` in `Appearance.swift`, kept in the preferences of the app.
Themes, their parts and rules are `Theme`, `ThemeRole`, `ThemeColor`,
`FileColorRule` and `ThemeLibrary` (export and import) in `Themes.swift`
(BiforaCore). The settings are `AppearanceSettingsViewController` with its
pages `AppearanceThemePage`, `AppearanceColorsPage`, `AppearanceNamesPage`
and `AppearanceFontsPage` in `AppearanceSettings.swift`.
