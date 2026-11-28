import Testing
@testable import BiforaCore

@Suite struct QuickFilterTests {
    @Test func looksAnywhereOrByPattern() {
        #expect(QuickFilter.matches("Forecast.swift", filter: "cast"))
        #expect(QuickFilter.matches("Forecast.swift", filter: "FORE"))
        #expect(QuickFilter.matches("Città.txt", filter: "citta"))
        #expect(!QuickFilter.matches("Station.swift", filter: "cast"))
        #expect(QuickFilter.matches("anything", filter: "  "))
        #expect(QuickFilter.matches("main.swift", filter: "*.swift"))
        #expect(!QuickFilter.matches("main.ts", filter: "*.swift"))
        #expect(QuickFilter.matches("main.ts", filter: "*.swift; *.ts"))
        #expect(QuickFilter.matches("a1.txt", filter: "a?.txt"))
    }
}
