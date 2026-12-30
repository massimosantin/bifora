import AppKit
import BiforaCore
import UniformTypeIdentifiers

extension ThemeRole {
    /// The name shown in the settings.
    var title: String {
        switch self {
        case .panelBackground: return L("Sfondo")
        case .text: return L("Nomi")
        case .folder: return L("Cartelle")
        case .dimmed: return L("Nascosti e ignorati")
        case .marked: return L("Selezionati")
        case .secret: return L("Segreti")
        case .brokenLink: return L("Link interrotti")
        case .cursor: return L("Cursore")
        case .cursorInactive: return L("Cursore, pannello inattivo")
        case .recent: return L("Modificati da poco")
        case .headerActive: return L("Pannello attivo")
        case .headerInactive: return L("Pannello inattivo")
        case .headerText: return L("Testo del pannello attivo")
        case .locations: return L("Menu dei luoghi")
        case .bookmarks: return L("Segnalibri")
        case .gitStaged: return L("Nello stage")
        case .gitUnstaged: return L("Non nello stage")
        case .gitConflict: return L("In conflitto")
        case .commandBackground: return L("Sfondo della riga di comando")
        case .commandText: return L("Testo della riga di comando")
        case .outputBackground: return L("Sfondo del terminale e dell'output")
        case .outputText: return L("Testo del terminale e dell'output")
        case .outputCommand: return L("Cursore del terminale e comandi")
        case .viewerBackground: return L("Sfondo del visualizzatore")
        case .viewerText: return L("Testo del visualizzatore")
        case .syntaxComment: return L("Commenti")
        case .syntaxString: return L("Stringhe")
        case .syntaxNumber: return L("Numeri")
        case .syntaxKeyword: return L("Parole chiave")
        case .syntaxPreprocessor: return L("Direttive")
        case .syntaxTag: return L("Tag e chiavi")
        case .syntaxAttribute: return L("Attributi")
        case .syntaxHeading: return L("Titoli e sezioni")
        case .syntaxAdded: return L("Righe aggiunte")
        case .syntaxRemoved: return L("Righe tolte")
        }
    }
}

extension AppTheme.HeaderStyle {
    /// The name shown in the settings.
    var title: String {
        switch self {
        case .plain: return L("Normale")
        case .soft: return L("Colori tenui")
        case .full: return L("Colori pieni")
        case .zone: return L("Zona a parte")
        case .attached: return L("Schede unite al percorso")
        case .pathStar: return L("Stella nella barra del percorso")
        }
    }
}

extension ThemeRole.Group {
    var title: String {
        switch self {
        case .panels: return L("Pannelli")
        case .header: return L("Intestazione")
        case .git: return "Git"
        case .commandLine: return L("Riga di comando")
        case .viewer: return L("Visualizzatore")
        case .syntax: return L("Colori del codice")
        }
    }
}

/// Settings → Appearance, in four pages chosen at the top: the theme,
/// its colours, the colours of names by kind, the fonts.
final class AppearanceSettingsViewController: PagedSettingsViewController {
    init() {
        super.init(key: "appearanceSettingsPage", pages: [
            (L("Tema"), AppearanceThemePage()),
            (L("Colori"), AppearanceColorsPage()),
            (L("Colori dei nomi"), AppearanceNamesPage()),
            (L("Font"), AppearanceFontsPage()),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    #if DEBUG
    private func page<T>(_ type: T.Type) -> T? { pages.lazy.compactMap { $0.controller as? T }.first }

    var debugText: String {
        let theme = AppTheme.shared.current
        return "theme \(theme.name) (\(theme.isBuiltIn ? "built-in" : "own")); mode \(AppTheme.shared.mode.rawValue); "
            + "rules \(theme.files.map(\.patterns)); panel font \(AppTheme.shared.panelFontFamily ?? "system") \(Int(AppTheme.shared.panelFontSize)) pt; "
            + "page \(selectedPage); height \(Int(preferredContentSize.height))"
    }

    func debugDuplicate() { page(AppearanceThemePage.self)?.debugDuplicate() }
    func debugSetColor(_ spec: String) { page(AppearanceColorsPage.self)?.debugSetColor(spec) }
    func debugAddRule() { page(AppearanceNamesPage.self)?.debugAddRule() }
    #endif
}

/// What the pages of Appearance share: the theme a change goes to, the
/// wells, the lists and the preview.
class AppearancePage: SettingsSectionViewController {
    let preview = ThemePreviewView()
    /// Which theme the page shows, and what changing it does.
    let themeNote = NSTextField(wrappingLabelWithString: "")
    /// The theme the lists were built for.
    private var builtFor: String?

    var editing: Theme { AppTheme.shared.current }

    /// The theme a change goes to: the one in use, or, when it is a
    /// ready-made one, a copy of it made now and put in use.
    func editable() -> Theme {
        let theme = editing
        guard theme.isBuiltIn else { return theme }
        let copy = AppTheme.shared.duplicate(theme, name: L("%@ (personalizzato)", theme.name))
        AppTheme.shared.select(copy.id)
        builtFor = copy.id
        return copy
    }

    func makePreview(height: CGFloat) -> ThemePreviewView {
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.widthAnchor.constraint(equalToConstant: 420).isActive = true
        preview.heightAnchor.constraint(equalToConstant: height).isActive = true
        return preview
    }

    func listen() {
        themeNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        themeNote.textColor = .secondaryLabelColor
        themeNote.preferredMaxLayoutWidth = 420
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged(_:)), name: AppTheme.didChange, object: nil)
        builtFor = editing.id
        refresh(rebuild: true)
    }

    @objc private func themeChanged(_ notification: Notification) {
        // Lists are made again only for another theme: a well being used
        // must stay where it is.
        let other = builtFor != editing.id
        builtFor = editing.id
        refresh(rebuild: other)
    }

    /// Fills the page; `rebuild` when the theme is another one.
    func refresh(rebuild: Bool) {
        let theme = editing
        themeNote.stringValue = theme.isBuiltIn
            ? L("Tema «%@», già pronto: cambiando un colore o una regola, Bifora ne fa una copia tua e la usa.", theme.name)
            : L("Tema «%@», tuo: i cambiamenti restano qui.", theme.name)
        preview.needsDisplay = true
    }

    /// A list with what it is for above it.
    func explained(_ text: String, _ views: NSView...) -> NSStackView {
        let stack = NSStackView(views: [note(text)] + views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        (stack.views[0] as? NSTextField)?.preferredMaxLayoutWidth = 420
        return stack
    }

    /// The heads of a list: what each row is, then the two wells.
    func columns(_ first: String, width: CGFloat) -> NSStackView {
        func head(_ text: String, _ width: CGFloat) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
            label.textColor = .secondaryLabelColor
            label.widthAnchor.constraint(equalToConstant: width).isActive = true
            return label
        }
        let row = NSStackView(views: [head(first, width), head(L("Chiaro"), 38), head(L("Scuro"), 38)])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 0)
        return row
    }

    func scrolling(_ stack: NSStackView, height: CGFloat) -> NSScrollView {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = false
        let flipped = FlippedView()
        flipped.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        flipped.addSubview(stack)
        scroll.documentView = flipped
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: 420),
            scroll.heightAnchor.constraint(equalToConstant: height),
            flipped.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: flipped.topAnchor),
            stack.leadingAnchor.constraint(equalTo: flipped.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: flipped.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: flipped.bottomAnchor),
        ])
        return scroll
    }

    /// The colour a well shows: the theme's, or what macOS uses there.
    static func shown(_ role: ThemeRole, _ hex: String?, dark: Bool) -> NSColor {
        if let hex, let color = AppTheme.color(hex) { return color }
        var resolved = AppTheme.fallback(role)
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            resolved = AppTheme.fallback(role).usingColorSpace(.sRGB) ?? resolved
        }
        return resolved
    }

    func well(_ color: NSColor, action: Selector, tag: Int) -> NSColorWell {
        let well = NSColorWell(style: .minimal)
        well.color = color
        well.supportsAlpha = true
        well.target = self
        well.action = action
        well.tag = tag
        well.widthAnchor.constraint(equalToConstant: 38).isActive = true
        well.heightAnchor.constraint(equalToConstant: 20).isActive = true
        return well
    }

    func hex(of well: NSColorWell) -> String? {
        guard let color = well.color.usingColorSpace(.sRGB) else { return nil }
        return ThemeColor.hex(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent, alpha: color.alphaComponent)
    }
}

// MARK: - Theme

/// Light or dark, the theme in use and what can be done with themes.
final class AppearanceThemePage: AppearancePage {
    private let modePopup = NSPopUpButton()
    private let themePopup = NSPopUpButton()
    private let duplicateButton = NSButton()
    private let renameButton = NSButton()
    private let deleteButton = NSButton()
    private let importButton = NSButton()
    private let exportButton = NSButton()
    private let cloudBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let headerPopup = NSPopUpButton()

    override func loadView() {
        for mode in AppTheme.Mode.allCases {
            modePopup.addItem(withTitle: [.system: L("Come il sistema"), .light: L("Chiaro"), .dark: L("Scuro")][mode] ?? "")
        }
        modePopup.target = self
        modePopup.action = #selector(modeChosen(_:))
        themePopup.target = self
        themePopup.action = #selector(themeChosen(_:))
        for (button, title, action) in [
            (duplicateButton, L("Duplica"), #selector(duplicateTheme(_:))),
            (renameButton, L("Rinomina…"), #selector(renameTheme(_:))),
            (deleteButton, L("Elimina…"), #selector(deleteTheme(_:))),
            (importButton, L("Importa…"), #selector(importTheme(_:))),
            (exportButton, L("Esporta…"), #selector(exportTheme(_:))),
        ] {
            button.title = title
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.target = self
            button.action = action
        }
        let buttons = NSStackView(views: [duplicateButton, renameButton, deleteButton, importButton, exportButton])
        buttons.spacing = 6
        addRow(L("Aspetto:"), modePopup)
        addRow(L("Tema:"), themePopup)
        addRow(nil, buttons)
        addRow(nil, themeNote)
        addRow(L("Anteprima:"), makePreview(height: 190))
        for style in AppTheme.HeaderStyle.allCases { headerPopup.addItem(withTitle: style.title) }
        headerPopup.toolTip = L("Come si distinguono dalle schede il menu dei luoghi e la stella dei segnalibri. I loro colori si scelgono nella pagina Colori.")
        headerPopup.target = self
        headerPopup.action = #selector(headerStyleChosen(_:))
        addRow(L("Intestazione:"), headerPopup)
        cloudBox.title = L("Segna sulle icone i file solo nel cloud e quelli su questo Mac")
        cloudBox.toolTip = L("Nelle cartelle di iCloud Drive, OneDrive e degli altri servizi: una nuvoletta o una spunta.")
        cloudBox.target = self
        cloudBox.action = #selector(cloudChanged(_:))
        addRow(L("Cloud:"), cloudBox)
        finishLayout()
        listen()
    }

    @objc private func headerStyleChosen(_ sender: NSPopUpButton) {
        AppTheme.shared.headerStyle = AppTheme.HeaderStyle.allCases[max(0, sender.indexOfSelectedItem)]
    }

    @objc private func cloudChanged(_ sender: Any?) {
        Preferences.shared.showsCloudState = cloudBox.state == .on
    }

    override func refresh(rebuild: Bool) {
        super.refresh(rebuild: rebuild)
        let theme = AppTheme.shared
        headerPopup.selectItem(at: AppTheme.HeaderStyle.allCases.firstIndex(of: theme.headerStyle) ?? 0)
        cloudBox.state = Preferences.shared.showsCloudState ? .on : .off
        modePopup.selectItem(at: AppTheme.Mode.allCases.firstIndex(of: theme.mode) ?? 0)
        themePopup.removeAllItems()
        for (index, item) in theme.allThemes.enumerated() {
            if index == Theme.builtIn.count { themePopup.menu?.addItem(.separator()) }
            themePopup.addItem(withTitle: item.name)
            themePopup.lastItem?.representedObject = item.id
        }
        if let item = themePopup.itemArray.first(where: { $0.representedObject as? String == theme.current.id }) {
            themePopup.select(item)
        }
        renameButton.isEnabled = !theme.current.isBuiltIn
        deleteButton.isEnabled = !theme.current.isBuiltIn
    }

    @objc private func modeChosen(_ sender: NSPopUpButton) {
        AppTheme.shared.mode = AppTheme.Mode.allCases[max(0, sender.indexOfSelectedItem)]
    }

    @objc private func themeChosen(_ sender: NSPopUpButton) {
        guard let id = sender.selectedItem?.representedObject as? String else { return }
        AppTheme.shared.select(id)
    }

    @objc private func duplicateTheme(_ sender: Any?) {
        let copy = AppTheme.shared.duplicate(editing)
        AppTheme.shared.select(copy.id)
    }

    @objc private func renameTheme(_ sender: Any?) {
        var theme = editing
        guard !theme.isBuiltIn,
              let name = Prompt.text(title: L("Rinomina il tema"), message: L("Nuovo nome:"), defaultValue: theme.name, okTitle: L("Rinomina"))?
                .trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
        theme.name = ThemeLibrary.uniqueName(name, among: AppTheme.shared.allThemes.filter { $0.id != theme.id })
        AppTheme.shared.save(theme)
    }

    @objc private func deleteTheme(_ sender: Any?) {
        let theme = editing
        guard !theme.isBuiltIn,
              Prompt.confirm(title: L("Eliminare il tema «%@»?", theme.name), message: L("Bifora torna al tema Sistema."),
                             okTitle: L("Elimina"), destructive: true, scriptable: true) else { return }
        AppTheme.shared.delete(theme.id)
    }

    @objc private func importTheme(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = L("Un tema di Bifora, esportato in un file JSON.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url),
              var theme = ThemeLibrary.importTheme(data, newID: UUID().uuidString) else {
            Prompt.inform(title: L("Non è un tema"), message: L("«%@» non contiene un tema di Bifora.", url.lastPathComponent))
            return
        }
        theme.name = ThemeLibrary.uniqueName(theme.name, among: AppTheme.shared.allThemes)
        AppTheme.shared.save(theme)
        AppTheme.shared.select(theme.id)
    }

    @objc private func exportTheme(_ sender: Any?) {
        let theme = editing
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = theme.name + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try encoder.encode(theme).write(to: url, options: .atomic)
        } catch {
            Prompt.error(error)
        }
    }

    #if DEBUG
    func debugDuplicate() { duplicateTheme(nil) }
    #endif
}

// MARK: - Colours

/// The colour of each part of Bifora, light and dark.
final class AppearanceColorsPage: AppearancePage {
    private let colorsStack = NSStackView()

    override func loadView() {
        addRow(nil, themeNote)
        addRow(L("Anteprima:"), makePreview(height: 150))
        addRow(L("Colori:"), explained(L("Il colore di ogni parte di Bifora, per l'aspetto chiaro e per quello scuro. ↺ torna al colore di macOS."),
                                       columns(L("Parte"), width: 220), scrolling(colorsStack, height: 260)))
        finishLayout()
        listen()
    }

    override func refresh(rebuild: Bool) {
        super.refresh(rebuild: rebuild)
        if rebuild { rebuildColors() }
    }

    private func rebuildColors() {
        colorsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for group in ThemeRole.Group.allCases {
            let header = NSTextField(labelWithString: group.title)
            header.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            colorsStack.addArrangedSubview(header)
            for (index, role) in ThemeRole.allCases.enumerated() where role.group == group {
                let value = editing.color(role)
                let label = NSTextField(labelWithString: role.title)
                label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
                label.widthAnchor.constraint(equalToConstant: 220).isActive = true
                let light = well(Self.shown(role, value?.light, dark: false), action: #selector(colorEdited(_:)), tag: index * 2)
                let dark = well(Self.shown(role, value?.dark, dark: true), action: #selector(colorEdited(_:)), tag: index * 2 + 1)
                let reset = NSButton(title: "↺", target: self, action: #selector(colorReset(_:)))
                reset.bezelStyle = .inline
                reset.tag = index
                reset.isEnabled = value != nil
                reset.toolTip = L("Torna al colore di macOS")
                let row = NSStackView(views: [label, light, dark, reset])
                row.spacing = 8
                colorsStack.addArrangedSubview(row)
            }
        }
    }

    @objc private func colorEdited(_ sender: NSColorWell) {
        var theme = editable()
        let role = ThemeRole.allCases[sender.tag / 2]
        var color = theme.color(role) ?? ThemeColor(light: nil, dark: nil)
        if sender.tag % 2 == 0 { color.light = hex(of: sender) } else { color.dark = hex(of: sender) }
        theme.setColor(color, for: role)
        AppTheme.shared.save(theme)
    }

    @objc private func colorReset(_ sender: NSButton) {
        var theme = editable()
        theme.setColor(nil, for: ThemeRole.allCases[sender.tag])
        AppTheme.shared.save(theme)
        rebuildColors()
    }

    #if DEBUG
    /// Sets a colour as a well would: `text=#112233` (light), `text.dark=#445566`.
    func debugSetColor(_ spec: String) {
        let parts = spec.split(separator: "=").map(String.init)
        guard parts.count == 2 else { return }
        let key = parts[0].split(separator: ".").map(String.init)
        guard let role = ThemeRole(rawValue: key[0]), let index = ThemeRole.allCases.firstIndex(of: role) else { return }
        let well = NSColorWell()
        well.color = AppTheme.color(parts[1]) ?? .black
        well.tag = index * 2 + (key.count > 1 && key[1] == "dark" ? 1 : 0)
        colorEdited(well)
    }
    #endif
}

// MARK: - Name colours

/// Rules that give names a colour by their patterns.
final class AppearanceNamesPage: AppearancePage {
    private let rulesStack = NSStackView()
    private let addRuleButton = NSButton()

    override func loadView() {
        addRuleButton.title = L("Aggiungi regola")
        addRuleButton.bezelStyle = .rounded
        addRuleButton.controlSize = .small
        addRuleButton.target = self
        addRuleButton.action = #selector(addRule(_:))
        addRow(nil, themeNote)
        addRow(L("Anteprima:"), makePreview(height: 150))
        addRow(L("Regole:"), explained(L("I file il cui nome corrisponde a un modello (come *.zip;*.7z) sono scritti nel suo colore; vale la prima regola che corrisponde."),
                                       columns(L("Modelli"), width: 236), scrolling(rulesStack, height: 180), addRuleButton))
        finishLayout()
        listen()
    }

    override func refresh(rebuild: Bool) {
        super.refresh(rebuild: rebuild)
        if rebuild { rebuildRules() }
    }

    private func rebuildRules() {
        rulesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if editing.files.isEmpty {
            let none = NSTextField(labelWithString: L("Nessuna regola: i nomi hanno il colore dei nomi."))
            none.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            none.textColor = .secondaryLabelColor
            rulesStack.addArrangedSubview(none)
        }
        for (index, rule) in editing.files.enumerated() {
            let field = NSTextField(string: rule.patterns)
            field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            field.placeholderString = "*.zip;*.7z"
            field.tag = index
            field.target = self
            field.action = #selector(patternsEdited(_:))
            field.widthAnchor.constraint(equalToConstant: 236).isActive = true
            field.toolTip = rule.patterns
            let light = well(Self.shown(.text, rule.color.light, dark: false), action: #selector(ruleColorEdited(_:)), tag: index * 2)
            let dark = well(Self.shown(.text, rule.color.dark, dark: true), action: #selector(ruleColorEdited(_:)), tag: index * 2 + 1)
            let remove = NSButton(title: "−", target: self, action: #selector(removeRule(_:)))
            remove.bezelStyle = .inline
            remove.tag = index
            remove.toolTip = L("Togli la regola")
            let row = NSStackView(views: [field, light, dark, remove])
            row.spacing = 8
            rulesStack.addArrangedSubview(row)
        }
    }

    /// A colour that reads well on the background of the theme: blue on a
    /// light one, orange on a dark one.
    static func newRuleColor(on theme: Theme) -> ThemeColor {
        func pick(_ hex: String?, dark: Bool) -> String {
            let isDark = hex.flatMap(ThemeColor.components).map { 0.299 * $0.red + 0.587 * $0.green + 0.114 * $0.blue < 0.5 } ?? dark
            return isDark ? "#FFAA55" : "#0066CC"
        }
        let background = theme.color(.panelBackground)
        return ThemeColor(light: pick(background?.light, dark: false), dark: pick(background?.dark, dark: true))
    }

    @objc private func addRule(_ sender: Any?) {
        var theme = editable()
        theme.files.append(FileColorRule(patterns: "*.md", color: Self.newRuleColor(on: theme)))
        AppTheme.shared.save(theme)
        rebuildRules()
    }

    @objc private func removeRule(_ sender: NSButton) {
        removeRule(at: sender.tag)
    }

    private func removeRule(at index: Int) {
        var theme = editable()
        guard theme.files.indices.contains(index) else { return }
        theme.files.remove(at: index)
        AppTheme.shared.save(theme)
        rebuildRules()
    }

    @objc private func patternsEdited(_ sender: NSTextField) {
        let text = sender.stringValue.trimmingCharacters(in: .whitespaces)
        guard text != editing.files[safe: sender.tag]?.patterns else { return }
        var theme = editable()
        guard theme.files.indices.contains(sender.tag) else { return }
        guard !text.isEmpty else { return removeRule(at: sender.tag) }
        theme.files[sender.tag].patterns = text
        AppTheme.shared.save(theme)
    }

    @objc private func ruleColorEdited(_ sender: NSColorWell) {
        var theme = editable()
        let index = sender.tag / 2
        guard theme.files.indices.contains(index) else { return }
        if sender.tag % 2 == 0 { theme.files[index].color.light = hex(of: sender) } else { theme.files[index].color.dark = hex(of: sender) }
        AppTheme.shared.save(theme)
    }

    #if DEBUG
    func debugAddRule() { addRule(nil) }
    #endif
}

// MARK: - Fonts

/// The fonts of the panels, of the command line and of the viewer.
final class AppearanceFontsPage: AppearancePage {
    private let panelFontPopup = NSPopUpButton()
    private let panelSizePopup = NSPopUpButton()
    private let consoleFontPopup = NSPopUpButton()
    private let consoleSizePopup = NSPopUpButton()
    private let viewerFontPopup = NSPopUpButton()
    private let viewerSizePopup = NSPopUpButton()

    override func loadView() {
        for popup in [panelFontPopup, panelSizePopup, consoleFontPopup, consoleSizePopup, viewerFontPopup, viewerSizePopup] {
            popup.target = self
            popup.action = #selector(fontChosen(_:))
        }
        fill(panelFontPopup, AppTheme.families, system: L("Font di sistema"))
        fill(consoleFontPopup, AppTheme.fixedWidthFamilies, system: L("Font di sistema a larghezza fissa"))
        fill(viewerFontPopup, AppTheme.fixedWidthFamilies, system: L("Font di sistema a larghezza fissa"))
        for (popup, sizes) in [(panelSizePopup, AppTheme.fontSizes), (consoleSizePopup, AppTheme.fontSizes),
                               (viewerSizePopup, Preferences.viewerFontSizes)] {
            for size in Int(sizes.lowerBound)...Int(sizes.upperBound) {
                popup.addItem(withTitle: "\(size) pt")
                popup.lastItem?.tag = size
            }
        }
        addRow(L("Pannelli:"), NSStackView(views: [panelFontPopup, panelSizePopup]))
        addRow(L("Riga di comando:"), NSStackView(views: [consoleFontPopup, consoleSizePopup]))
        addRow(L("Visualizzatore:"), NSStackView(views: [viewerFontPopup, viewerSizePopup]))
        addRow(nil, note(L("Le righe dei pannelli crescono e calano con il loro font. Nel visualizzatore la dimensione si cambia anche con ⌘+ e ⌘−.")))
        addRow(L("Anteprima:"), makePreview(height: 190))
        finishLayout()
        listen()
    }

    private func fill(_ popup: NSPopUpButton, _ families: [String], system: String) {
        popup.addItem(withTitle: system)
        popup.menu?.addItem(.separator())
        for family in families {
            popup.addItem(withTitle: family)
            popup.lastItem?.representedObject = family
        }
    }

    private func select(_ popup: NSPopUpButton, _ family: String?) {
        if let family, let item = popup.itemArray.first(where: { $0.representedObject as? String == family }) {
            popup.select(item)
        } else {
            popup.selectItem(at: 0)
        }
    }

    override func refresh(rebuild: Bool) {
        super.refresh(rebuild: rebuild)
        let theme = AppTheme.shared
        select(panelFontPopup, theme.panelFontFamily)
        select(consoleFontPopup, theme.consoleFontFamily)
        select(viewerFontPopup, theme.viewerFontFamily)
        panelSizePopup.selectItem(withTag: Int(theme.panelFontSize))
        consoleSizePopup.selectItem(withTag: Int(theme.consoleFontSize))
        viewerSizePopup.selectItem(withTag: Int(Preferences.shared.viewerFontSize))
    }

    @objc private func fontChosen(_ sender: NSPopUpButton) {
        let theme = AppTheme.shared
        switch sender {
        case panelFontPopup: theme.panelFontFamily = sender.selectedItem?.representedObject as? String
        case consoleFontPopup: theme.consoleFontFamily = sender.selectedItem?.representedObject as? String
        case viewerFontPopup: theme.viewerFontFamily = sender.selectedItem?.representedObject as? String
        case panelSizePopup: theme.panelFontSize = CGFloat(sender.selectedTag())
        case consoleSizePopup: theme.consoleFontSize = CGFloat(sender.selectedTag())
        case viewerSizePopup: Preferences.shared.viewerFontSize = CGFloat(sender.selectedTag())
        default: break
        }
        preview.needsDisplay = true
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// A document view whose stack starts at the top.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A small panel drawn with the theme in use: the bar, a few rows (a
/// folder, the cursor, a selected file, a hidden one, a secret, one coloured
/// by its kind, git letters), the command line and a line of code.
final class ThemePreviewView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let theme = AppTheme.shared
        let font = theme.panelFont()
        let rowHeight = theme.rowHeight
        theme.color(.panelBackground).setFill()
        bounds.fill()

        // The bar of the active panel.
        let bar = NSRect(x: 0, y: 0, width: bounds.width, height: 22)
        theme.color(.headerActive).setFill()
        bar.fill()
        draw("~/projects/bifora", at: NSPoint(x: 8, y: 4), font: .systemFont(ofSize: 12, weight: .semibold), color: theme.color(.headerText))
        draw("main ●2", at: NSPoint(x: bounds.width - 70, y: 4), font: .monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
             color: theme.color(.headerText))

        let rows: [(String, NSColor, String?, NSColor?)] = [
            ("Sources", theme.color(.folder), nil, nil),
            ("README.md", theme.fileColor(forName: "README.md", isDirectory: false) ?? theme.color(.text), "M", theme.color(.gitUnstaged)),
            ("Package.swift", theme.color(.marked), "A", theme.color(.gitStaged)),
            (".gitignore", theme.color(.dimmed), nil, nil),
            (".env", theme.color(.secret), "?", theme.color(.gitUnstaged)),
            ("release.zip", theme.fileColor(forName: "release.zip", isDirectory: false) ?? theme.color(.text), "U", theme.color(.gitConflict)),
            ("build.sh", theme.fileColor(forName: "build.sh", isDirectory: false) ?? theme.color(.text), nil, nil),
        ]
        var y = bar.maxY + 2
        for (index, row) in rows.enumerated() {
            let rect = NSRect(x: 0, y: y, width: bounds.width, height: rowHeight)
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 0.5), xRadius: 3, yRadius: 3)
            if index == 1 {
                theme.color(.cursor).setFill()
                shape.fill()
                (theme.color(.cursor).usingColorSpace(.sRGB)?.withAlphaComponent(1) ?? .controlAccentColor).setStroke()
                shape.stroke()
            } else if index == 6 {
                theme.color(.recent).setFill()
                shape.fill()
            }
            let textY = y + (rowHeight - font.ascender + font.descender) / 2 - 1
            draw(row.0, at: NSPoint(x: 10, y: textY), font: font, color: row.1)
            if let letter = row.2, let color = row.3 {
                draw(letter, at: NSPoint(x: 170, y: textY), font: .monospacedSystemFont(ofSize: 11, weight: .semibold), color: color)
            }
            y += rowHeight
            if y > bounds.height - 44 { break }
        }

        // The command line and a line of code.
        let command = NSRect(x: 0, y: bounds.height - 42, width: bounds.width, height: 20)
        let commandBackground = theme.current.color(.commandBackground) != nil ? theme.color(.commandBackground) : NSColor.textBackgroundColor
        commandBackground.setFill()
        command.fill()
        draw("~/projects/bifora ❯ git status", at: NSPoint(x: 8, y: command.minY + 3), font: theme.consoleFont(), color: theme.color(.commandText))
        let code = NSRect(x: 0, y: bounds.height - 22, width: bounds.width, height: 22)
        theme.color(.viewerBackground).setFill()
        code.fill()
        let line = NSMutableAttributedString()
        let codeFont = theme.viewerFont(size: 12)
        for (text, color) in [("let", theme.color(.syntaxKeyword)), (" size = ", theme.color(.viewerText)), ("42", theme.color(.syntaxNumber)),
                              (" ", theme.color(.viewerText)), ("// ", theme.color(.syntaxComment)), ("\"points\"", theme.color(.syntaxString))] {
            line.append(NSAttributedString(string: text, attributes: [.font: codeFont, .foregroundColor: color]))
        }
        line.draw(at: NSPoint(x: 8, y: code.minY + 3))
        NSColor.separatorColor.setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    private func draw(_ text: String, at point: NSPoint, font: NSFont, color: NSColor) {
        (text as NSString).draw(at: point, withAttributes: [.font: font, .foregroundColor: color])
    }
}
