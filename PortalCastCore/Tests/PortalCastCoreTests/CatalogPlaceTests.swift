import XCTest
@testable import PortalCastCore

final class CatalogPlaceTests: XCTestCase {
    func testMyLibraryIsNotAmongTheProvidersCategories() {
        let groups = [("*", "All"), ("1", "Drama"), ("local", "NAS"), ("9", " my library ")].map { ChannelGroup(id: $0.0, title: $0.1) }
        XCTAssertEqual(CatalogPlace(shelf: .movies, isLibrary: false).shown(groups).map(\.id), ["*", "1"])
        XCTAssertEqual(CatalogPlace(shelf: .movies, isLibrary: true).shown(groups).map(\.id), ["local"])
        XCTAssertEqual(CatalogPlace(shelf: .movies, isLibrary: true).shown([]).map(\.displayTitle), ["My library"])
        XCTAssertEqual(CatalogPlace(shelf: .series, isLibrary: false).shown([]).map(\.displayTitle), ["All"])
    }

    func testWhatAPageOffers() {
        XCTAssertEqual(CatalogPlace.sources(for: nil).map(\.title), [
            "My library · Movies", "My library · Series", "IPTV categories · Movies", "IPTV categories · Series",
        ])
        XCTAssertEqual(CatalogPlace.sources(for: "series").map(\.title), ["My library · Series", "IPTV categories · Series"])
    }

    func testATitleTakesTheCategoryItWasFoundIn() throws {
        let bare = try JSONDecoder().decode(MediaItem.self, from: Data(#"{"id":"5","name":"Show"}"#.utf8))
        let place = CatalogPlace(shelf: .series, isLibrary: false)
        XCTAssertEqual(place.opened(bare, in: "12").categoryId, "12")
        XCTAssertNil(place.opened(bare, in: "*").categoryId)
        XCTAssertEqual(place.opened(bare, in: "12").isSeries, true)
        var own = bare
        own.categoryId = "3"
        XCTAssertEqual(place.opened(own, in: "12").categoryId, "3")
    }
}
