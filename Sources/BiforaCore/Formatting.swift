import Foundation

/// How dates are written in the file lists.
public enum DateStyle: String, CaseIterable, Sendable {
    /// The order and separators of the system region.
    case system
    case dayMonthYear   // 31/12/2026 23:59
    case monthDayYear   // 12/31/2026 11:59 PM
    case iso            // 2026-12-31 23:59
    case dotted         // 31.12.2026 23:59
    /// A pattern typed by the user.
    case custom

    /// The date pattern of a fixed style; nil for `system` and `custom`.
    public var pattern: String? {
        switch self {
        case .system, .custom: return nil
        case .dayMonthYear: return "dd/MM/yyyy HH:mm"
        case .monthDayYear: return "MM/dd/yyyy h:mm a"
        case .iso: return "yyyy-MM-dd HH:mm"
        case .dotted: return "dd.MM.yyyy HH:mm"
        }
    }
}

/// Which characters separate thousands and decimals.
public enum NumberStyle: String, CaseIterable, Sendable {
    /// Those of the system region.
    case system
    case pointComma       // 1.234,56
    case commaPoint       // 1,234.56
    case spaceComma       // 1 234,56
    case apostrophePoint  // 1'234.56

    public func separators(locale: Locale = .current) -> (grouping: String, decimal: String) {
        switch self {
        case .system: return (locale.groupingSeparator ?? "", locale.decimalSeparator ?? ".")
        case .pointComma: return (".", ",")
        case .commaPoint: return (",", ".")
        case .spaceComma: return ("\u{00A0}", ",")
        case .apostrophePoint: return ("'", ".")
        }
    }
}

/// How file sizes are shown.
public enum SizeStyle: String, CaseIterable, Sendable {
    /// Rounded with a unit: 1,2 MB.
    case abbreviated
    /// The exact number of bytes: 1.234.567.
    case bytes
}

/// The formats chosen in the settings, independent of the language.
public struct FormatSettings: Equatable, Sendable {
    public var dateStyle: DateStyle
    public var customDatePattern: String
    public var numberStyle: NumberStyle
    public var sizeStyle: SizeStyle

    public init(
        dateStyle: DateStyle = .dayMonthYear, customDatePattern: String = "dd/MM/yyyy HH:mm",
        numberStyle: NumberStyle = .system, sizeStyle: SizeStyle = .abbreviated
    ) {
        self.dateStyle = dateStyle
        self.customDatePattern = customDatePattern
        self.numberStyle = numberStyle
        self.sizeStyle = sizeStyle
    }
}

/// Writes dates, numbers and sizes according to some `FormatSettings`.
public struct FileFormatter: @unchecked Sendable {
    public let settings: FormatSettings
    public let locale: Locale
    private let dateFormatter: DateFormatter
    private let grouping: String
    private let decimal: String

    public init(_ settings: FormatSettings = FormatSettings(), locale: Locale = .current, timeZone: TimeZone = .current) {
        self.settings = settings
        self.locale = locale
        (grouping, decimal) = settings.numberStyle.separators(locale: locale)

        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        switch settings.dateStyle {
        case .system:
            // The region decides order and separators; the year stays whole.
            formatter.setLocalizedDateFormatFromTemplate("ddMMyyyyjjmm")
        case .custom:
            let pattern = settings.customDatePattern.trimmingCharacters(in: .whitespaces)
            formatter.dateFormat = pattern.isEmpty ? DateStyle.dayMonthYear.pattern : pattern
        default:
            formatter.dateFormat = settings.dateStyle.pattern
        }
        dateFormatter = formatter
    }

    public func date(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    /// A whole number with thousands separated: 1.234.567.
    public func number(_ value: Int64) -> String {
        let digits = String(value.magnitude)
        var groups: [Substring] = []
        var rest = Substring(digits)
        while rest.count > 3 {
            groups.insert(rest.suffix(3), at: 0)
            rest = rest.dropLast(3)
        }
        groups.insert(rest, at: 0)
        return (value < 0 ? "-" : "") + groups.joined(separator: grouping)
    }

    /// A number with at most `maxDecimals` decimals, without trailing zeros.
    public func decimalNumber(_ value: Double, maxDecimals: Int) -> String {
        guard maxDecimals > 0 else { return number(Int64(value.rounded())) }
        var scale = 1.0
        for _ in 0..<maxDecimals { scale *= 10 }
        let scaled = Int64((value * scale).rounded())
        let whole = number(scaled / Int64(scale))
        var fraction = String((scaled % Int64(scale)).magnitude)
        fraction = String(repeating: "0", count: maxDecimals - fraction.count) + fraction
        while fraction.hasSuffix("0") { fraction.removeLast() }
        return fraction.isEmpty ? whole : whole + decimal + fraction
    }

    /// A size for a sentence, always with its unit: "1,2 MB", "1.234.567 byte".
    public func size(_ bytes: Int64) -> String {
        switch settings.sizeStyle {
        case .abbreviated: return abbreviated(bytes)
        case .bytes: return bytes == 1 ? L("1 byte") : L("%@ byte", number(bytes))
        }
    }

    /// A size for the Size column, where exact byte counts need no unit.
    public func columnSize(_ bytes: Int64) -> String {
        settings.sizeStyle == .bytes ? number(bytes) : abbreviated(bytes)
    }

    /// A rounded size whatever the size style: for amounts, such as the
    /// free space of a disk, that nobody wants to read byte by byte.
    /// Decimal units as the Finder uses them: whole kilobytes, one decimal
    /// for megabytes, two from gigabytes up.
    public func abbreviated(_ bytes: Int64) -> String {
        if bytes < 1000 { return bytes == 1 ? L("1 byte") : L("%@ byte", number(bytes)) }
        let units: [(name: String, decimals: Int)] = [("KB", 0), ("MB", 1), ("GB", 2), ("TB", 2), ("PB", 2)]
        var value = Double(bytes) / 1000
        var index = 0
        func rounded(_ value: Double, _ decimals: Int) -> Double {
            var scale = 1.0
            for _ in 0..<decimals { scale *= 10 }
            return (value * scale).rounded() / scale
        }
        // 999.999 bytes round to 1000 KB, which reads better as 1 MB.
        while index < units.count - 1, rounded(value, units[index].decimals) >= 1000 {
            value /= 1000
            index += 1
        }
        return decimalNumber(value, maxDecimals: units[index].decimals) + " " + units[index].name
    }
}
