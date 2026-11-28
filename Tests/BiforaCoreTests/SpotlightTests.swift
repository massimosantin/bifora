import Foundation
import Testing
@testable import BiforaCore

@Suite struct SpotlightTests {
    private let folder = URL(fileURLWithPath: "/Users/me/docs")

    @Test func makesTheQuery() throws {
        var criteria = SearchCriteria(directory: folder, name: "report")
        #expect(try SpotlightSearch.query(criteria) == #"kMDItemFSName == "*report*"cd"#)
        criteria.name = "*.pdf; budget?.xlsx"
        #expect(try SpotlightSearch.query(criteria) == #"(kMDItemFSName == "*.pdf"cd || kMDItemFSName == "budget?.xlsx"cd)"#)
        criteria = SearchCriteria(directory: folder, text: #"say "hi""#, caseSensitive: true, minimumSize: 1000)
        #expect(try SpotlightSearch.query(criteria) == #"kMDItemTextContent == "*say \"hi\"*" && kMDItemFSSize >= 1000"#)
        criteria = SearchCriteria(directory: folder, name: "a", modifiedFrom: Date(timeIntervalSince1970: 0))
        #expect(try SpotlightSearch.query(criteria) == #"kMDItemFSName == "*a*"cd && kMDItemFSContentChangeDate >= $time.iso(1970-01-01T00:00:00Z)"#)
        #expect(throws: SpotlightSearch.QueryError.nothingToFind) { try SpotlightSearch.query(SearchCriteria(directory: folder)) }
        #expect(try SpotlightSearch.arguments(SearchCriteria(directory: folder, name: "x"), wholeMac: false).prefix(2) == ["-onlyin", "/Users/me/docs"])
        #expect(try SpotlightSearch.arguments(SearchCriteria(directory: folder, name: "x"), wholeMac: true).count == 1)
    }

    @Test func keepsWhatTheFormWants() {
        let criteria = SearchCriteria(directory: folder, name: "x", includeSubfolders: false)
        #expect(SpotlightSearch.keeps("/Users/me/docs/x.txt", criteria: criteria, wholeMac: false))
        #expect(!SpotlightSearch.keeps("/Users/me/docs/sub/x.txt", criteria: criteria, wholeMac: false))
        #expect(!SpotlightSearch.keeps("/Users/me/docs/.hidden/x.txt", criteria: criteria, wholeMac: false))
        #expect(SpotlightSearch.keeps("/elsewhere/x.txt", criteria: criteria, wholeMac: true))
    }
}
