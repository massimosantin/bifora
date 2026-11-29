import Foundation
import Testing
@testable import BiforaCore

@Suite struct ThemesTests {
    @Test func readsAndWritesColours() throws {
        let navy = try #require(ThemeColor.components("#000080"))
        #expect(navy.red == 0 && navy.green == 0 && abs(navy.blue - 128.0 / 255) < 0.0001 && navy.alpha == 1)
        let half = try #require(ThemeColor.components("#FF000080"))
        #expect(half.red == 1 && abs(half.alpha - 128.0 / 255) < 0.0001)
        #expect(ThemeColor.components("#abc")?.blue == 0xCC / 255.0)
        #expect(ThemeColor.components("blue") == nil && ThemeColor.components("#12345") == nil)
        #expect(ThemeColor.hex(red: 1, green: 0.5, blue: 0) == "#FF8000")
        #expect(ThemeColor.hex(red: 0, green: 0, blue: 0, alpha: 0.5) == "#00000080")
        #expect(ThemeColor(light: "#FFFFFF", dark: nil).value(dark: true) == nil)
    }

    @Test func readyMadeThemes() {
        #expect(Theme.builtIn.map(\.id) == ["system", "classic", "solarized", "contrast"])
        #expect(Theme.system.colors.isEmpty && Theme.system.files.isEmpty)
        for theme in Theme.builtIn {
            #expect(theme.isBuiltIn)
            for (role, color) in theme.colors {
                #expect(ThemeRole(rawValue: role) != nil)
                #expect(color.light.map { ThemeColor.components($0) != nil } ?? true)
                #expect(color.dark.map { ThemeColor.components($0) != nil } ?? true)
            }
        }
        // Every role but the system theme's has a colour in the others.
        for theme in [Theme.classic, Theme.solarized, Theme.contrast] {
            #expect(ThemeRole.allCases.allSatisfy { theme.color($0) != nil })
        }
        #expect(ThemeRole(.keyword) == .syntaxKeyword && ThemeRole.syntaxKeyword.group == .syntax)
        #expect(ThemeRole.cursor.group == .panels && ThemeRole.gitConflict.group == .git)
    }

    @Test func coloursNamesByKind() {
        let theme = Theme.classic
        #expect(theme.fileColor(forName: "photos.ZIP", isDirectory: false) == ThemeColor("#FF55FF"))
        #expect(theme.fileColor(forName: "build.sh", isDirectory: false) == ThemeColor("#55FF55"))
        #expect(theme.fileColor(forName: "Makefile", isDirectory: false) == ThemeColor("#55FF55"))
        #expect(theme.fileColor(forName: "notes.txt", isDirectory: false) == nil)
        #expect(theme.fileColor(forName: "backup.zip", isDirectory: true) == nil)
        #expect(Theme.system.fileColor(forName: "a.zip", isDirectory: false) == nil)
    }

    @Test func keepsAndImportsThemes() throws {
        var mine = Theme.classic
        mine.id = "mine"
        mine.name = "Mine"
        mine.setColor(ThemeColor(light: "#112233", dark: nil), for: .text)
        mine.setColor(ThemeColor(light: nil, dark: nil), for: .folder)
        #expect(mine.color(.folder) == nil && !mine.isBuiltIn)
        let data = try ThemeLibrary.encode([mine])
        #expect(ThemeLibrary.decode(data) == [mine])
        #expect(ThemeLibrary.decode(Data("nonsense".utf8)) == [])

        let file = Data("""
            {"id": "classic", "name": " ", "files": [{"patterns": "*.md", "color": {"light": "#00F"}}, {"patterns": " ", "color": {}}],
             "colors": {"text": {"light": "#000000", "dark": "pink"}, "sparkles": {"light": "#FFFFFF"}, "marked": {"light": "x"}}}
            """.utf8)
        let imported = try #require(ThemeLibrary.importTheme(file, newID: "new"))
        #expect(imported.id == "new" && imported.name == L("Tema importato"))
        #expect(imported.colors == ["text": ThemeColor(light: "#000000", dark: nil)])
        #expect(imported.files.count == 1 && imported.fileColor(forName: "README.md", isDirectory: false) != nil)
        #expect(ThemeLibrary.importTheme(Data("[]".utf8), newID: "x") == nil)
        #expect(ThemeLibrary.importTheme(try ThemeLibrary.encode([mine]), newID: "y")?.name == "Mine")

        #expect(ThemeLibrary.uniqueName("Mine", among: [mine]) == "Mine 2")
        #expect(ThemeLibrary.uniqueName("Other", among: [mine]) == "Other")
    }
}
