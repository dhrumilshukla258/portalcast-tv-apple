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
        // The film was stored last, by the server's clock.
        XCTAssertEqual(ShowProgress.continueRows(rows).map(\.mediaId), ["m1", "e1", "m5"])
    }

    func testContinueEntry() throws {
        let rows = try Fixture.read("progress", as: ReadableList<ProgressRecord>.self).items
        let entries = HomeRules.continueEntries(from: ShowProgress.continueRows(rows), type: nil)
        XCTAssertEqual(entries.map(\.title), ["Film One", "The Show"])
        XCTAssertEqual(entries[1].detail, "S1·Second · 38 min left")
        XCTAssertEqual(entries[1].target.id, "s1")
        XCTAssertEqual(entries[0].detail, "1h 30m left")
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

    func testASeriesInWords() throws {
        let details = try JSONDecoder().decode(TitleDetails.self, from: Data(#"{"studios":"One","cast":[{"name":"Ann","role":"Hero"}]}"#.utf8))
        var item = MediaItem(id: "1", name: "The Show")
        item.year = "2019"
        item.director = "Cat"
        XCTAssertEqual(TitlePageRules.seriesMeta(item, seasons: 1, episodes: 12), "2019  ·  1 season  ·  12 episodes")
        XCTAssertEqual(TitlePageRules.seriesMeta(item, seasons: 0, episodes: nil), "2019")
        XCTAssertEqual(TitlePageRules.seriesCredits(item: item, details: details), ["Created by: Cat", "Cast: Ann (Hero)"])
        XCTAssertEqual(TitlePageRules.seriesAbout(item: item, details: details), "Created by: Cat\n\nCast: Ann (Hero)\n\nStudio: One")
        var episode = MediaItem(id: "e", name: "Episode 1. Lies")
        episode.runtime = 45
        XCTAssertEqual(
            TitlePageRules.episodeLine(episode, series: "The Show", isResume: true, fraction: 0.95), "▶ Continue watching  ·  45m  ·  Watched"
        )
        XCTAssertEqual(TitlePageRules.episodeLine(episode, series: "The Show", isResume: false, fraction: 0.5), "45m")
    }

    func testPagesArePutTogetherOnce() {
        func page(_ ids: ClosedRange<Int>, total: Int?) -> Paged<MediaItem> {
            Paged(data: ids.map { MediaItem(id: "\($0)", name: "Episode \($0)") }, totalItems: total)
        }
        var items = PagedItems()
        XCTAssertFalse(items.hasLoaded)
        items.append(page(4...6, total: 6)) { EpisodeInfo.sorted(episodes: $0) }
        XCTAssertFalse(items.isAtEnd)
        XCTAssertEqual(items.nextPage, 2)
        items.append(page(1...4, total: 6)) { EpisodeInfo.sorted(episodes: $0) }
        XCTAssertEqual(items.items.map(\.id), ["1", "2", "3", "4", "5", "6"])
        XCTAssertTrue(items.isAtEnd)
        var unknown = PagedItems()
        unknown.append(page(1...3, total: nil))
        XCTAssertFalse(unknown.isAtEnd)
        unknown.append(page(1...3, total: nil))
        XCTAssertTrue(unknown.isAtEnd, "a page with nothing new is the last")
    }

    func testSubtitleAccountsInWords() throws {
        func read(_ json: String) throws -> SubtitleAccounts { try JSONDecoder().decode(SubtitleAccounts.self, from: Data(json.utf8)) }
        let old = try read(#"{"linked":false}"#)
        XCTAssertEqual(SubtitleAccounts.openSubtitlesLine(nil), "Loading…")
        XCTAssertEqual(SubtitleAccounts.openSubtitlesLine(old), "OpenSubtitles: not signed in")
        XCTAssertEqual(old.openSubtitlesKeyLine, "No API key yet: add one (free at opensubtitles.com/consumers)")
        XCTAssertEqual(SubtitleAccounts.subdlLine(old), "SubDL: no API key")
        let own = try read(#"{"linked":true,"username":"me","hasOwnApiKey":true,"serverHasApiKey":true,"subdl":{"serverHasApiKey":true}}"#)
        XCTAssertEqual(own.openSubtitlesKeyLine, "Using your own API key")
        XCTAssertEqual(SubtitleAccounts.subdlLine(own), "SubDL: using the server's API key")
    }

    func testAPersonInWords() throws {
        let json = #"{"person":{"id":7,"name":"Ann One","knownFor":"Acting","birthday":"1970-01-01","placeOfBirth":"Leeds","deathday":""},"credits":[{"id":"movie_1","type":"movie","name":"Film","year":"2019","roles":[{"kind":"actor","role":"The Hero"},{"kind":"director","role":null}]},{"id":"movie_2","name":"Old"}]}"#
        let page = try JSONDecoder().decode(PersonPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.facts, ["Known for Acting", "Born 1970-01-01, Leeds", "2 titles here"])
        XCTAssertEqual(page.credits.map(\.line), ["2019 · The Hero · Director", ""])
        XCTAssertEqual(page.credits[0].item.displayTitle, "Film")
        XCTAssertEqual(PeopleRole.shown([:]), PeopleRole.allCases, "all, before they are counted")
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
