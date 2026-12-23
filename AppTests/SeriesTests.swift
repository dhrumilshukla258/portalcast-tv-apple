import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class SeriesTests: XCTestCase {
    /// Two seasons, newest first as portals send them; season 2 has 20 episodes on two pages.
    private struct Server: HTTPTransport {
        var progress = "[]"
        var hasSeasons = true

        private static func episode(_ n: Int, season: Int) -> String {
            var fields = [#""id":"s\#(season)e\#(n)""#, #""name":"Episode \#(n). Part \#(n)""#, #""time":"45""#]
            if n % 3 != 0 { fields.append(#""screenshot_uri":"\#(DrawnPictures.address(width: 342, height: 192, n))""#) }
            if n % 2 != 0 {
                fields.append(#""description":"They find the door of day \#(n), and behind it a room that is larger than the house. Nobody remembers who built it, and the lights are on. In the morning the door is a wall again, and the room is the only thing they talk about for a week.""#)
            }
            return "{" + fields.joined(separator: ",") + "}"
        }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            let url = request.url
            func has(_ part: String) -> Bool { url.contains(part) }
            let body: String
            if has("/api/v2/movies?") {
                let id = String(url.components(separatedBy: "episodeId=").last?.prefix { $0 != "&" } ?? "")
                body = #"{"data":[{"id":"file-\#(id)","container_extension":"mp4"}]}"#
            } else if has("/api/v2/series?"), has("seasonId=") {
                let season = has("seasonId=s2") ? 2 : 1
                let numbers = season == 1 ? 1...3 : has("page=2") ? 1...6 : 7...20
                let episodes = numbers.reversed().map { Self.episode($0, season: season) }
                body = #"{"data":[\#(episodes.joined(separator: ","))],"total_items":\#(season == 1 ? 3 : 20)}"#
            } else if has("/api/v2/series?") {
                guard hasSeasons else { return HTTPResponse(status: 500, body: Data(#"{"error":"Portal is down"}"#.utf8)) }
                body = #"{"data":[{"id":"s2","name":"Season 2"},{"id":"s1","name":"Season 1"}]}"#
            } else if has("/api/user/progress") {
                body = progress
            } else if has("/discover/details") {
                body = #"{"tagline":"A house with one door more.","ageRating":"TV-14","studios":"One Pictures","cast":[{"id":7,"name":"Ann One","role":"The Owner"},{"id":8,"name":"Bob Two","role":"The Guest"}]}"#
            } else if has("/discover/similar") {
                let titles = (1...8).map { n in
                    #"{"id":"movie_\#(n)","type":"movie","name":"Other \#(n)","screenshot_uri":"\#(DrawnPictures.address(width: 342, height: 513, n))"}"#
                }
                body = #"{"data":[\#(titles.joined(separator: ","))]}"#
            } else if has("/api/user/list/ids") {
                body = #"{"ids":["series_9"]}"#
            } else {
                return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8))
            }
            return HTTPResponse(status: 200, body: Data(body.utf8))
        }
    }

    private static let watching =
        #"[{"mediaId":"9","progress":754,"completed":false,"meta":{"id":"file-s2e5","mediaId":"9","itemId":"s2e5","playbackFileId":"file-s2e5","seasonId":"s2","type":"series","title":"The House","currentTime":754,"duration":2700,"progressPercent":28,"timestamp":5,"episodeTitle":"Episode 5. Part 5","catalogId":"series_9"}},{"mediaId":"file-s2e4","progress":2700,"completed":true,"meta":{"id":"file-s2e4","itemId":"s2e4","mediaId":"9","type":"series","title":"The House","currentTime":2700,"duration":2700,"progressPercent":100}}]"#

    private var item: MediaItem {
        var item = MediaItem(id: "9", name: "The House")
        item.type = "series"
        item.isSeries = true
        item.catalogId = "series_9"
        item.categoryId = "4"
        item.year = "2021"
        item.description = "A family moves into a house that has one door more each morning. Behind every one of them lives somebody who has been waiting for them."
        item.backdropPath = DrawnPictures.address(width: 1280, height: 720, 3)
        return item
    }

    private func makeApp(_ server: Server) -> AppEnvironment {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeServer("http://tv.example.com")
        return AppEnvironment(storage: storage, transport: server)
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    private func isSettled(_ model: SeriesModel) -> Bool {
        model.state.isProgressKnown && model.state.episodes.hasLoaded && !model.state.isLoadingEpisodes
    }

    func testANewShowStartsAtItsFirstEpisode() async throws {
        let app = makeApp(Server())
        let model = SeriesModel(item: item, api: app.portal, reporter: app.watched)
        var played: [(PlaybackSession, Int64?)] = []
        model.onPlay = { played.append(($0, $1)) }
        model.appear()
        try await wait { isSettled(model) }
        XCTAssertEqual(model.state.seasons.map(\.id), ["s1", "s2"], "oldest first")
        XCTAssertEqual(model.state.episodes.items.map(\.id), ["s1e1", "s1e2", "s1e3"])
        XCTAssertEqual(model.focusPlace, .episode("s1e1"))
        XCTAssertNil(model.state.resumeTitle)

        model.pick(season: "s2")
        try await wait { isSettled(model) && model.state.episodes.items.count == 20 }
        XCTAssertEqual(model.state.episodes.items.first?.id, "s2e1", "all pages, in order")

        model.play(model.state.episodes.items[1])
        try await wait { !played.isEmpty }
        guard case .episode(let episode) = played[0].0 else { return XCTFail("no episode") }
        XCTAssertEqual(episode.file.id, "file-s2e2")
        XCTAssertEqual(episode.next?.id, "s2e3")
        XCTAssertEqual(episode.seasonNumber, 2)
        XCTAssertEqual(episode.episode.seriesNumber, 2, "movie-link needs it")
        XCTAssertNil(played[0].1)
    }

    func testAShowBeingWatchedOpensAtItsEpisode() async throws {
        let app = makeApp(Server(progress: Self.watching))
        let model = SeriesModel(item: item, api: app.portal, reporter: app.watched)
        var played: [(PlaybackSession, Int64?)] = []
        model.onPlay = { played.append(($0, $1)) }
        model.appear()
        try await wait { isSettled(model) && model.state.continueEpisode != nil }
        XCTAssertEqual(model.state.seasonId, "s2")
        XCTAssertEqual(model.focusPlace, .episode("s2e5"))
        XCTAssertEqual(model.state.resumeTitle, "Resume S2E5 · 12:34")
        XCTAssertEqual(model.state.fractions["s2e4"], 1)
        // Resume works from another season too.
        model.pick(season: "s1")
        try await wait { isSettled(model) }
        XCTAssertNil(model.state.continueEpisode)
        model.resume()
        try await wait { !played.isEmpty }
        guard case .episode(let episode) = played[0].0 else { return XCTFail("no episode") }
        XCTAssertEqual(episode.file.id, "file-s2e5")
        XCTAssertEqual(episode.seasonId, "s2")
        XCTAssertEqual(played[0].1, 754_000)
    }

    /// Finished on a device that went off before it could look on: this page does.
    func testOpenedToBePlayedItGoesOnWithItsEpisodeOnce() async throws {
        let app = makeApp(Server(progress: Self.watching))
        let model = SeriesModel(item: item, api: app.portal, reporter: app.watched)
        var played: [(PlaybackSession, Int64?)] = []
        model.onPlay = { played.append(($0, $1)) }
        model.playsAtOnce = true
        model.appear()
        try await wait { !played.isEmpty }
        model.appear() // back from the player
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(played.count, 1)
        XCTAssertEqual(played.first?.1, 754_000)
        guard case .episode(let episode)? = played.first?.0 else { return XCTFail("no episode") }
        XCTAssertEqual(episode.episode.id, "s2e5")
        XCTAssertEqual(episode.siblings.count, 20, "the whole season, for the next episode")
    }

    func testAFinishedEpisodeLeadsToTheNext() async throws {
        let ended = Self.watching
            .replacingOccurrences(of: #""progress":754,"#, with: #""progress":2700,"#)
            .replacingOccurrences(of: #""currentTime":754,"#, with: #""ended":true,"episodeCardId":"s2e5","currentTime":2700,"#)
        let app = makeApp(Server(progress: ended))
        let model = SeriesModel(item: item, api: app.portal, reporter: app.watched)
        var played: [(PlaybackSession, Int64?)] = []
        model.onPlay = { played.append(($0, $1)) }
        model.appear()
        try await wait { isSettled(model) && model.state.continueEpisode != nil }
        XCTAssertEqual(model.focusPlace, .episode("s2e6"))
        XCTAssertEqual(model.state.resumeTitle, "Resume S2E6")
        XCTAssertEqual(model.state.fractions["s2e5"], 1)
        model.resume()
        try await wait { !played.isEmpty }
        guard case .episode(let episode) = played[0].0 else { return XCTFail("no episode") }
        XCTAssertEqual(episode.file.id, "file-s2e6", "its file is looked up")
        XCTAssertNil(played[0].1, "from its file's own place")
    }

    func testAShowWatchedToItsEndSaysSo() async throws {
        let ended = Self.watching
            .replacingOccurrences(of: #""progress":754,"#, with: #""progress":2700,"#)
            .replacingOccurrences(of: "s2e5", with: "s2e20")
            .replacingOccurrences(of: "Episode 5. Part 5", with: "Episode 20. Part 20")
            .replacingOccurrences(of: #""currentTime":754,"#, with: #""ended":true,"episodeCardId":"s2e20","currentTime":2700,"#)
        let app = makeApp(Server(progress: ended))
        let model = SeriesModel(item: item, api: app.portal, reporter: app.watched)
        model.appear()
        try await wait { model.state.nextNotice != nil }
        XCTAssertEqual(model.state.nextNotice, "You've watched every episode.")
        XCTAssertNil(model.state.resumeTitle)
    }

    func testSeasonsThatCannotBeLoaded() async throws {
        let app = makeApp(Server(hasSeasons: false))
        let model = SeriesModel(item: item, api: app.portal, reporter: app.watched)
        model.appear()
        try await wait { model.state.seasonsError != nil }
        XCTAssertEqual(model.state.seasonsError, "Portal is down")
        XCTAssertEqual(model.focusPlace, .retry)
    }

    func testThePageOnScreen() async throws {
        let page = SeriesViewController(
            item: item, app: makeApp(Server(progress: Self.watching)), server: "http://tv.example.com", onOpen: { _ in }, onOpenPerson: { _ in }
        )
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(2))
        try keepPicture(of: window, "series")
        let focused = UIFocusSystem.focusSystem(for: window)?.focusedItem as? EpisodeCell
        XCTAssertEqual(focused?.accessibilityLabel, "Part 5")
    }
}
