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
        XCTAssertEqual(filter.label, "Drama + not Horror · hi")
        XCTAssertEqual(filter.activeCount, 4)
        XCTAssertEqual(filter.with(.genre, nil).activeCount, 2)
        XCTAssertEqual(FilterKind.imdb.display("7"), "7+")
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
