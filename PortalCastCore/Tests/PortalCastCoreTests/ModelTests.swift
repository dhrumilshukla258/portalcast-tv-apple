import Foundation
import XCTest
@testable import PortalCastCore

/// Recorded answers read into the models.
final class ModelTests: XCTestCase {
    func testMoviesPage() throws {
        let page: Paged<MediaItem> = try Fixture.read("movies-page")
        XCTAssertEqual(page.totalItems, 40)
        XCTAssertEqual(page.data.map(\.id), ["55", "56"])
        XCTAssertEqual(page.data[0].displayRating, "★ 7.4 IMDb")
        XCTAssertEqual(page.data[1].displayYear, "2021", "a number is read as text")
        XCTAssertEqual(page.data[1].categoryId, "1")
        XCTAssertNil(page.data[1].overview, "a placeholder is no overview")
        XCTAssertNil(page.data[1].displayRating)
    }

    func testMixedTypesAndUnknownKeys() throws {
        let json = #"[{"id":101,"name":"News One","number":"4","tv_genre_id":7,"odd":{"x":1}},{"id":"102","name":null},5]"#
        let list = try JSONDecoder().decode(ReadableList<Channel>.self, from: Data(json.utf8)).items
        XCTAssertEqual(list.map(\.id), ["101", "102"], "an entry that is no channel is skipped")
        XCTAssertEqual(list[0].number, 4)
        XCTAssertEqual(list[0].groupId, "7")
        XCTAssertEqual(list[1].displayName, "")
    }

    func testProgressRows() throws {
        let rows = try Fixture.read("progress", as: ReadableList<ProgressRecord>.self).items
        XCTAssertEqual(rows.count, 8)
        XCTAssertEqual(rows.last?.progress, 44.5)
        XCTAssertEqual(rows.last?.completed, false)
        // The show once (its episode's row has the same id), the film; not Live TV, not what is done.
        XCTAssertEqual(ProgressRules.continueWatching(rows).map(\.mediaId), ["e1", "m1", "m5"])
    }

    func testContinueEntry() throws {
        let rows = try Fixture.read("progress", as: ReadableList<ProgressRecord>.self).items
        let entries = HomeRules.continueEntries(from: ProgressRules.continueWatching(rows), type: nil)
        XCTAssertEqual(entries.map(\.title), ["The Show", "Film One"])
        XCTAssertEqual(entries[0].detail, "S1·Second · 38 min left")
        XCTAssertEqual(entries[0].target.id, "s1")
        XCTAssertEqual(entries[1].detail, "1h 30m left")
        XCTAssertEqual(HomeRules.continueEntries(from: rows, type: "movie").map(\.isSeries).contains(true), false)
    }

    func testCardLaidOverItsFile() throws {
        let browse: BrowsePage = try Fixture.read("discover-browse")
        let file: Paged<MediaItem> = try Fixture.read("movie-file")
        let merged = try browse.data[0].overlaid(with: file.data[0])
        XCTAssertEqual(merged.id, "55", "the file's id")
        XCTAssertEqual(merged.displayTitle, "The Film", "never the file's name")
        XCTAssertEqual(merged.actors, "A Actor, B Actor", "empty in the file")
        XCTAssertEqual(merged.containerExtension, "mkv")
        XCTAssertEqual(merged.screenshotUri, browse.data[0].screenshotUri)
    }

    func testHomeRowsShowATitleOnce() throws {
        let browse: BrowsePage = try Fixture.read("discover-browse")
        let facets: DiscoverFacets = try Fixture.read("discover-facets")
        let home = HomeAnswer(rows: [.init(key: "top", title: "Top picks for you", data: [browse.data[0]])], genreOrder: ["Drama"])
        let rows = HomeRules.rows(home: home, recommendations: nil, whatsNew: browse, facets: facets)
        XCTAssertEqual(rows.map(\.title), ["Top picks for you", "What's new", "Drama", "Action"])
        XCTAssertEqual(rows[1].items.map(\.id), ["series_77"])
        XCTAssertTrue(rows[2].isVisible, "a genre row keeps its place until it is loaded")
    }

    func testProgressMetaIsWhatEveryClientWrites() throws {
        var item = MediaItem(id: "m1", name: "Inception")
        item.screenshotUri = "/misc/m1.jpg"
        let movie = PlaybackSession.movie(.init(item: item, file: MediaItem(id: "file-77"), category: "12"))
        let meta = try XCTUnwrap(movie.progressMeta(positionMs: 900_000, durationMs: 3_600_000, now: Date(timeIntervalSince1970: 1_700_000_000)))
        let expected = #"""
        {"id":"m1","playbackFileId":"file-77","mediaId":"m1","itemId":"m1","categoryId":"12","type":"movie","title":"Inception",
         "currentTime":900,"duration":3600,"progressPercent":25,"timestamp":1700000000000,"name":"Inception","episodeTitle":"Inception",
         "screenshot_uri":"/misc/m1.jpg","is_series":0,"catalogId":"movie_m1"}
        """#
        XCTAssertEqual(try JSONValue.of(meta), try JSONDecoder().decode(JSONValue.self, from: Data(expected.utf8)))
    }

    func testATitleSPageInWords() throws {
        let json = #"{"ageRating":"PG-13","studios":"One, Two, Three","collection":"The Films","cast":[{"id":1,"name":"Ann","role":"Hero"},{"name":"Bob","role":""}],"directors":[{"id":1,"name":"Ann"}],"writersPeople":[{"id":3,"name":"Cat"}]}"#
        let details = try JSONDecoder().decode(TitleDetails.self, from: Data(json.utf8))
        var item = MediaItem(id: "1", name: "The Film")
        item.description = "About things."
        item.director = "N/A"
        item.country = "US"
        XCTAssertEqual(TitlePageRules.facts(item: item, details: details), "PG-13  ·  One, Two  ·  The Films")
        XCTAssertEqual(TitlePageRules.credits(item: item, details: details), ["Cast: Ann (Hero), Bob", "Country: US"])
        XCTAssertEqual(TitlePageRules.people(of: details).map(\.line), ["Hero", nil, "Director", "Writer"])
        XCTAssertEqual(TitlePageRules.about(item: item, details: details), "About things.\n\nCast: Ann (Hero), Bob\n\nCountry: US\n\nStudio: One, Two, Three")
    }

    func testAPreferenceChangeLeavesOutWhatIsNotSet() throws {
        var change = Preferences()
        change.favorites = ["1", "2"]
        XCTAssertEqual(try JSONValue.of(change), .object(["favorites": .array([.string("1"), .string("2")])]))
    }

    func testUserAgentHoldsNoTvBrowserWord() {
        let name = ApiClient.userAgent(version: "1.0", system: "26.1", model: "SmartTV WebOS")
        XCTAssertEqual(name, "PortalcastTV/1.0 (tvOS 26.1; TV TV)")
    }

    func testThemesAreTheAccounts() {
        XCTAssertEqual(ThemeId.allCases.map(\.rawValue), ["classic", "minimal", "console"])
        XCTAssertEqual(Palette.of(.classic).background.blue, 15.0 / 255)
        // 540 dp less the tabs, times what the hero leaves: the posters fit under their title.
        XCTAssertEqual(Design.homePosterWidth(rowsHeight: (540 - Design.tabBarHeight) * (1 - Design.heroShare)), 118.87, accuracy: 0.01)
    }
}
