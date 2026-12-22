import XCTest
@testable import PortalCastCore

final class FilterKindTests: XCTestCase {
    func testWhatIsSetInWords() {
        var filter = DiscoverFilter()
        XCTAssertNil(filter.value(of: .genre))
        filter.cycle(genre: "Drama")
        filter.cycle(genre: "Horror")
        filter.cycle(genre: "Horror")
        filter = filter.with(.language, "hi").with(.imdb, "7")
        XCTAssertEqual(filter.value(of: .genre), "Drama, not Horror")
        XCTAssertEqual(filter.activeCount, 4)
        XCTAssertEqual(filter.with(.genre, nil).activeCount, 2)
        XCTAssertEqual(FilterKind.imdb.display("7"), "7+")
    }

    /// The same cases as the web and Android apps.
    func testTheLineOverFilteredTitles() throws {
        struct Cases: Decodable {
            struct Case: Decodable {
                let genres, notGenres: [String]?
                let language, country, channel, mood, imdb: String?
                let total: Int?
                let line: String
            }
            let cases: [Case]
        }
        let cases = try Fixture.read("shared-cases/filter-line", as: Cases.self).cases
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            var filter = DiscoverFilter(genres: c.genres ?? [])
            filter.notGenres = c.notGenres ?? []
            let all: [(FilterKind, String?)] = [
                (.language, c.language), (.country, c.country), (.channel, c.channel), (.mood, c.mood), (.imdb, c.imdb),
            ]
            for (kind, value) in all { filter = filter.with(kind, value) }
            XCTAssertEqual(filter.line(total: c.total), c.line)
        }
    }

    func testLanguagesByName() {
        XCTAssertEqual(["hi", "cn", "XX", "Klingon"].map(FilterKind.language.display), ["Hindi", "Cantonese", "No language", "Klingon"])
    }

    func testChoicesWithoutEmptyOnesAndDoubles() {
        var facets = DiscoverFacets()
        facets.genres = ["Drama", "", "uncategorized", "Drama", "War"].map { FacetValue(value: $0) }
        XCTAssertEqual(FilterKind.genre.options(in: facets).map(\.value), ["Drama", "War"])
        XCTAssertTrue(FilterKind.mood.options(in: facets).isEmpty)
    }
}
