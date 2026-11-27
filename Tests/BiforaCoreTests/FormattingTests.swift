import Foundation
import Testing
@testable import BiforaCore

@Suite struct LocalizationTests {
    @Test func picksTheLanguage() {
        #expect(Localization.resolve(preference: "it", preferredLanguages: ["en-US"]) == "it")
        #expect(Localization.resolve(preference: "en", preferredLanguages: ["it-IT"]) == "en")
        #expect(Localization.resolve(preference: "system", preferredLanguages: ["it-IT", "en-US"]) == "it")
        #expect(Localization.resolve(preference: nil, preferredLanguages: ["de-DE", "en-GB", "it"]) == "en")
        #expect(Localization.resolve(preference: "system", preferredLanguages: ["fr-FR", "de"]) == "en")
        #expect(Localization.resolve(preference: "klingon", preferredLanguages: ["it_IT"]) == "it")
        #expect(Localization.resolve(preference: nil, preferredLanguages: []) == "en")
    }

    @Test func untranslatedTextShowsAsWritten() {
        #expect(L("Testo che nessuno ha tradotto") == "Testo che nessuno ha tradotto")
        #expect(L("%@ di %d", "uno", 3) == "uno di 3")
    }

    /// Every text the code shows must have an English translation, and the
    /// translation must take the same arguments.
    @Test func everyTextIsTranslatedIntoEnglish() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let stringsURL = root.appendingPathComponent("Resources/en.lproj/Localizable.strings")
        let english = try #require(NSDictionary(contentsOf: stringsURL) as? [String: String])

        let call = try NSRegularExpression(pattern: #"\bL\(\s*"((?:[^"\\]|\\.)*)""#)
        let specifier = try NSRegularExpression(pattern: #"%(?:\d+\$)?[@d]"#)
        func specifiers(_ text: String) -> [String] {
            specifier.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .map { String(text[Range($0.range, in: text)!]).replacingOccurrences(
                    of: #"\d+\$"#, with: "", options: .regularExpression) }
                .sorted()
        }

        var keys = Set<String>()
        let sources = root.appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in call.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let literal = String(text[Range(match.range(at: 1), in: text)!])
                keys.insert(literal
                    .replacingOccurrences(of: "\\\"", with: "\"")
                    .replacingOccurrences(of: "\\n", with: "\n")
                    .replacingOccurrences(of: "\\\\", with: "\\"))
            }
        }
        #expect(keys.count > 100)
        let missing = keys.filter { english[$0] == nil }.sorted()
        #expect(missing.isEmpty, "Senza traduzione inglese: \(missing)")
        let mismatched = keys.filter { key in
            english[key].map { specifiers($0) != specifiers(key) } ?? false
        }.sorted()
        #expect(mismatched.isEmpty, "Argomenti diversi nella traduzione: \(mismatched)")
        let unused = english.keys.filter { !keys.contains($0) }.sorted()
        #expect(unused.isEmpty, "Traduzioni che nessuno usa: \(unused)")
    }
}

@Suite struct FileFormatterTests {
    private let italy = Locale(identifier: "it_IT")
    private let usa = Locale(identifier: "en_US")
    private let utc = TimeZone(identifier: "UTC")!
    private var sample: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 59))!
    }

    private func formatter(_ settings: FormatSettings, _ locale: Locale? = nil) -> FileFormatter {
        FileFormatter(settings, locale: locale ?? italy, timeZone: utc)
    }

    @Test func writesDatesInEachStyle() {
        func date(_ style: DateStyle, _ locale: Locale? = nil, custom: String = "") -> String {
            formatter(FormatSettings(dateStyle: style, customDatePattern: custom), locale).date(sample)
        }
        #expect(date(.dayMonthYear) == "31/12/2026 23:59")
        #expect(date(.iso) == "2026-12-31 23:59")
        #expect(date(.dotted) == "31.12.2026 23:59")
        #expect(date(.monthDayYear, usa) == "12/31/2026 11:59 PM")
        #expect(date(.custom, custom: "yyyy/MM/dd") == "2026/12/31")
        #expect(date(.custom, custom: "  ") == "31/12/2026 23:59")
        // The system style follows the region, with a four-digit year.
        #expect(date(.system).hasPrefix("31/12/2026"))
        #expect(date(.system, usa).hasPrefix("12/31/2026"))
    }

    @Test func separatesThousands() {
        func number(_ style: NumberStyle, _ value: Int64, _ locale: Locale? = nil) -> String {
            formatter(FormatSettings(numberStyle: style), locale).number(value)
        }
        #expect(number(.pointComma, 1_234_567) == "1.234.567")
        #expect(number(.commaPoint, 1_234_567) == "1,234,567")
        #expect(number(.apostrophePoint, 1_234_567) == "1'234'567")
        #expect(number(.spaceComma, 1_234_567) == "1\u{00A0}234\u{00A0}567")
        #expect(number(.pointComma, 999) == "999")
        #expect(number(.pointComma, 1000) == "1.000")
        #expect(number(.pointComma, 0) == "0")
        #expect(number(.pointComma, -12_345) == "-12.345")
        #expect(number(.system, 1_234_567, usa) == "1,234,567")
        #expect(number(.system, 1_234_567, italy) == "1.234.567")
    }

    @Test func abbreviatesSizesLikeTheFinder() {
        let comma = formatter(FormatSettings(numberStyle: .pointComma))
        #expect(comma.size(0) == "0 byte")
        #expect(comma.size(1) == "1 byte")
        #expect(comma.size(999) == "999 byte")
        #expect(comma.size(1000) == "1 KB")
        #expect(comma.size(1499) == "1 KB")
        #expect(comma.size(1500) == "2 KB")
        #expect(comma.size(999_499) == "999 KB")
        #expect(comma.size(999_500) == "1 MB")
        #expect(comma.size(1_250_000) == "1,3 MB")
        #expect(comma.size(1_200_000) == "1,2 MB")
        #expect(comma.size(227_810_000_000) == "227,81 GB")
        #expect(comma.size(2_000_000_000_000) == "2 TB")
        #expect(comma.columnSize(1_200_000) == "1,2 MB")
        #expect(formatter(FormatSettings(numberStyle: .commaPoint)).size(1_200_000) == "1.2 MB")
    }

    @Test func showsExactBytesWhenAsked() {
        let exact = formatter(FormatSettings(numberStyle: .pointComma, sizeStyle: .bytes))
        #expect(exact.columnSize(1_234_567) == "1.234.567")
        #expect(exact.size(1_234_567) == "1.234.567 byte")
        #expect(exact.size(1) == "1 byte")
        #expect(exact.columnSize(0) == "0")
        // Free space stays readable whatever the style.
        #expect(exact.abbreviated(227_810_000_000) == "227,81 GB")
    }
}
