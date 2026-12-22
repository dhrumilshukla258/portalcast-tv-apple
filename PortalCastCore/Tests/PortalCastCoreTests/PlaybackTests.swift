import Foundation
import XCTest
@testable import PortalCastCore

/// The Android app's DefaultProgressReporterTest and DefaultStreamResolverTest.
final class PlaybackTests: XCTestCase {
    private let hour: Int64 = 3_600_000

    private actor Rows {
        var saved: [ProgressRecord] = []
        var stored: [ProgressRecord] = []
        func save(_ r: ProgressRecord) { saved.append(r) }
        func store(_ rows: [ProgressRecord]) { stored = rows }
        var ids: [String] { saved.map(\.mediaId) }
        var positions: [Double] { saved.map(\.progress) }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var seconds = 1_000.0
        func pass(_ s: Double) { lock.withLock { seconds += s } }
        var now: Date { lock.withLock { Date(timeIntervalSince1970: seconds) } }
    }

    private let rows = Rows()
    private let clock = Clock()

    private func reporter() -> WatchReporter {
        let (rows, clock) = (rows, clock)
        return WatchReporter(save: { await rows.save($0) }, read: { await rows.stored }, timing: ProgressTiming(now: { clock.now }))
    }

    private var movie: PlaybackSession {
        var item = MediaItem(id: "m1", name: "Inception")
        item.categoryId = "12"
        return .movie(.init(item: item, file: MediaItem(id: "file-77"), category: "12"))
    }

    private var episode: PlaybackSession {
        var third = MediaItem(id: "e3", name: "Secrets")
        third.seriesNumber = 2
        third.episodeNum = 3
        var fourth = MediaItem(id: "e4", name: "Lies")
        fourth.episodeNum = 4
        var file = MediaItem(id: "ef-5")
        file.containerExtension = "mkv"
        return .episode(.init(
            series: MediaItem(id: "s9", name: "Dark"), seasonId: "sea2", episode: third, file: file,
            siblings: [third, fourth], category: "44", seasonNumber: 2
        ))
    }

    func testSavesEvery30SecondsAndNotWhilePaused() async {
        let r = reporter()
        await r.playing(movie, positionMs: 5_000, durationMs: hour)
        clock.pass(10)
        await r.playing(movie, positionMs: 15_000, durationMs: hour)
        _ = await r.outbox.stored()
        var saved = await rows.positions
        XCTAssertEqual(saved, [])
        clock.pass(20)
        await r.playing(movie, positionMs: 35_000, durationMs: hour)
        clock.pass(30)
        await r.playing(movie, positionMs: 36_000, durationMs: hour)
        _ = await r.outbox.stored()
        saved = await rows.positions
        XCTAssertEqual(saved, [35], "it hardly moved")
        clock.pass(30)
        await r.playing(movie, positionMs: 66_000, durationMs: hour)
        _ = await r.outbox.stored()
        saved = await rows.positions
        XCTAssertEqual(saved, [35, 66])
    }

    func testLeavingSavesAtOnceAndStartsThe30SecondsAgain() async {
        let r = reporter()
        await r.playing(movie, positionMs: 3_000, durationMs: hour)
        clock.pass(25)
        await r.flush(movie, positionMs: 28_000, durationMs: hour)
        clock.pass(10)
        await r.playing(movie, positionMs: 38_000, durationMs: hour)
        let saved = await rows.positions
        XCTAssertEqual(saved, [28])
        await r.flush(movie, positionMs: 2_000, durationMs: hour)
        await r.flush(movie, positionMs: hour * 95 / 100, durationMs: hour)
        let after = await rows.positions
        XCTAssertEqual(after, [28], "too early and too late are no positions")
    }

    func testAnEpisodeHasTwoRowsAndLiveNone() async {
        let r = reporter()
        await r.flush(episode, positionMs: 600_000, durationMs: 2_400_000)
        await r.completed(episode, durationMs: 2_400_000)
        await r.flush(.live(Channel(id: "1"), list: []), positionMs: 600_000, durationMs: hour)
        let saved = await rows.saved
        XCTAssertEqual(saved.map(\.mediaId), ["ef-5", "s9", "ef-5", "s9"])
        XCTAssertEqual(saved.map(\.completed), [false, false, true, false], "the show goes on")
        XCTAssertEqual(saved[0].meta, saved[1].meta)
        XCTAssertEqual(saved[0].meta.episodeCardId, "e3", "its own id beside the file's")
        XCTAssertEqual(saved[3].meta.ended, true)
        XCTAssertEqual(saved[0].meta.seriesNumber, 2)
        XCTAssertEqual(saved[2].progress, 2400)
    }

    func testWhereToGoOn() async {
        let r = reporter()
        await rows.store([ProgressRecord(mediaId: "s9", progress: 999), ProgressRecord(mediaId: "m1", progress: 2)])
        var at = await r.resumeMs(for: episode)
        XCTAssertNil(at, "the series' row can be another episode's")
        at = await r.resumeMs(for: movie)
        XCTAssertNil(at)

        var meta = ProgressMeta()
        meta.catalogId = "movie_m1"
        await rows.store([ProgressRecord(mediaId: "old-file", progress: 120.5, meta: meta)])
        at = await r.resumeMs(for: movie)
        XCTAssertEqual(at, 120_500, "found by the title it names")
        await r.flush(movie, positionMs: 130_000, durationMs: hour)
        let ids = await rows.ids
        XCTAssertEqual(ids, ["m1", "old-file"], "and kept in step")
    }

    func testWhatThePlayerSays() {
        XCTAssertEqual(episode.label, "Dark - Secrets")
        XCTAssertEqual(episode.subtitle, "Season 2 · E3 · Secrets")
        guard case .episode(let e) = episode else { return XCTFail("no episode") }
        XCTAssertEqual(e.nextTitle, "E4 · Lies")
        XCTAssertEqual(PlayerRules.scrubLabel(toMs: 60_000, fromMs: 90_000), "1:00  ·  −0:30")
        XCTAssertEqual(PlayerRules.remainingLabel(positionMs: 0, durationMs: 3_723_000), "-1:02:03  ·  1:02:03")
    }

    func testAPlayLinkIsAskedOnceAndAgainWhenRefused() async throws {
        let fake = FakeServer { _ in .json(#"{"js":{"cmd":"/api/proxy?t=abc"}}"#) }
        let resolver = StreamResolver(api: PortalApi(client: Sample.client(fake)))
        let stream = try await resolver.resolve(episode)
        XCTAssertEqual(stream, ResolvedStream(url: Sample.server + "/api/proxy?t=abc", isHls: false, container: "mkv"))
        XCTAssertEqual(StreamFormat.isForSystemPlayer(stream), false)
        _ = try await resolver.resolve(episode)
        var urls = await fake.requests.map(\.url)
        XCTAssertEqual(urls, [
            Sample.server + "/api/v2/movie-link?id=ef-5&series=2&title=Dark%20-%20Secrets&category=44&itemId=e3&itemType=episode",
        ])
        await fake.set { _ in .json(#"{"js":{"cmd":"/api/proxy?t=def&m3u8=1"}}"#) }
        let again = try await resolver.resolve(episode, fresh: true)
        XCTAssertTrue(again.isHls)
        urls = await fake.requests.map(\.url)
        XCTAssertEqual(urls.count, 2)
    }

    /// "a" and "b" are two starts of the server; the addresses of the first die with it.
    @Sendable private static func channels(ofStart start: String) -> HTTPResponse {
        .json(#"[{"id":"1","name":"One","number":1,"cmd":"/live.m3u8?t=\#(start)1"},{"id":"2","name":"Two","number":2,"cmd":"/live.m3u8?t=\#(start)2"}]"#)
    }

    func testServerRestartedChannelPressedNewLinkPlays() async throws {
        let fake = FakeServer { _ in Self.channels(ofStart: "a") }
        let api = PortalApi(client: Sample.client(fake))
        let resolver = StreamResolver(api: api)
        func addresses(_ channels: [Channel]) async throws -> [String] {
            var all: [String] = []
            for channel in channels { all.append(try await resolver.resolve(.live(channel, list: channels)).url) }
            return all
        }
        // What Live TV, Search, Sports and the player's own list hold.
        let old = try await api.channels()
        var urls = try await addresses(old)
        XCTAssertEqual(urls, [Sample.server + "/live.m3u8?t=a1", Sample.server + "/live.m3u8?t=a2"])
        await fake.set { _ in Self.channels(ofStart: "b") }
        // One is refused, so the player asks for the list anew.
        _ = try await api.channels(fresh: true)
        urls = try await addresses(old)
        XCTAssertEqual(urls, [Sample.server + "/live.m3u8?t=b1", Sample.server + "/live.m3u8?t=b2"], "the others need no refusal of their own")
        let asked = await fake.asked("/channels").count
        XCTAssertEqual(asked, 2)
    }

    func testAListThatCannotBeHadLeavesTheLastOne() async throws {
        let fake = FakeServer { _ in Self.channels(ofStart: "a") }
        let api = PortalApi(client: Sample.client(fake))
        let old = try await api.channels()
        await fake.set { _ in throw ApiError.network(reason: "no answer") }
        let failure = await apiError { _ = try await api.channels(fresh: true) }
        XCTAssertEqual(failure, .network(reason: "no answer"))
        let kept = try await api.channels()
        XCTAssertEqual(kept, old)
    }

    func testAnOldListIsCheckedWithTheServer() async throws {
        let fake = FakeServer { $0.url.contains("/groups") ? .json("[]") : Self.channels(ofStart: "a") }
        let clock = Clock()
        let api = PortalApi(client: Sample.client(fake), cache: AnswerCache(now: { clock.now }))
        var isOther = await api.renewChannels()
        XCTAssertFalse(isOther, "nothing was read yet")
        _ = try await api.channels()
        _ = try await api.groups()
        await fake.set { $0.url.contains("/groups") ? .json("[]") : Self.channels(ofStart: "b") }
        clock.pass(599)
        isOther = await api.renewChannels()
        XCTAssertFalse(isOther)
        clock.pass(1)
        isOther = await api.renewChannels()
        XCTAssertTrue(isOther)
        let now = try await api.channels()
        XCTAssertEqual(now.map(\.cmd), ["/live.m3u8?t=b1", "/live.m3u8?t=b2"])
        await fake.set { _ in throw ApiError.network(reason: "no answer") }
        clock.pass(600)
        isOther = await api.renewChannels()
        XCTAssertFalse(isOther, "no answer changes nothing")
    }

    func testARefusedAddressIsAskedForOncePerMinuteOfPlaying() {
        var tries = StreamTries()
        XCTAssertTrue(tries.mayAskAnew())
        tries.opened()
        tries.played(ms: 59_000)
        XCTAssertFalse(tries.mayAskAnew(), "it opened, but is refused each time")
        tries.opened()
        tries.played(ms: 59_000)
        XCTAssertFalse(tries.mayAskAnew(), "each opening counts its own minute")
        tries.played(ms: 1_000)
        XCTAssertTrue(tries.mayAskAnew())
    }

    func testALiveStreamThatEndsIsOpenedAgainWithAGrowingPause() {
        var tries = StreamTries()
        var pauses: [Int64] = []
        for _ in 0..<7 {
            tries.opened()
            pauses.append(tries.reopenPauseMs())
        }
        XCTAssertEqual(pauses, [1_000, 2_000, 4_000, 8_000, 16_000, 30_000, 30_000])
        tries.played(ms: 60_000)
        XCTAssertEqual(tries.reopenPauseMs(), 1_000)
    }

    func testAServerThatIsNotReachedIsTriedForHalfAMinute() {
        let away = PlayerFailure(kind: .network)
        let pauses = (1...10).compactMap { PlayerRules.retryAfterMs(away, failures: $0) }
        XCTAssertEqual(pauses, [0, 1_000, 2_000, 3_000, 4_000, 5_000, 5_000, 5_000, 5_000, 5_000])
        XCTAssertNil(PlayerRules.retryAfterMs(away, failures: 11))
        XCTAssertNil(PlayerRules.retryAfterMs(PlayerFailure(kind: .unsupported), failures: 1))
        XCTAssertNil(PlayerRules.retryAfterMs(PlayerFailure(kind: .refused, status: 401), failures: 1))
        XCTAssertEqual(PlayerRules.retryAfterMs(PlayerFailure(kind: .refused, status: 503), failures: 3), 4_000)
    }

    func testFailuresAreReadFromAppleSErrors() {
        func read(_ domain: String, _ code: Int, _ status: Int? = nil, _ comment: String? = nil) -> PlayerFailure {
            PlayerFailure.read(domain: domain, code: code, text: "words", logStatus: status, logComment: comment)
        }
        var refused = PlayerFailure(kind: .refused, status: 403, detail: "words")
        refused.source = "CoreMediaErrorDomain -12660"
        XCTAssertEqual(read("CoreMediaErrorDomain", -12660), refused)
        XCTAssertEqual(read("AVFoundationErrorDomain", -11800, -12938).status, 404)
        XCTAssertEqual(read("AVFoundationErrorDomain", -11800, -12645, "HTTP 502: Bad Gateway").status, 502)
        XCTAssertEqual(read("NSURLErrorDomain", -1001).message(isLive: false), "Network error while streaming")
        XCTAssertEqual(read("AVFoundationErrorDomain", -11828).message(isLive: false, container: "mkv"),
                       "This Apple TV app can't play this file format yet (MKV).")
        XCTAssertEqual(read("AVFoundationErrorDomain", -11829).message(isLive: true), "The stream could not be parsed")
        XCTAssertEqual(read("AVFoundationErrorDomain", -11800).message(isLive: true), "words")
        XCTAssertEqual(read("CoreMediaErrorDomain", -12660).message(isLive: true), "Stream authorization expired (HTTP 403)")
    }

    func testAChannelPlaysItsOwnAddress() async throws {
        let fake = FakeServer { _ in .json("{}") }
        let resolver = StreamResolver(api: PortalApi(client: Sample.client(fake)))
        let stream = try await resolver.resolve(.live(Channel(id: "1", cmd: "/live.m3u8?t=x"), list: []))
        XCTAssertEqual(stream, ResolvedStream(url: Sample.server + "/live.m3u8?t=x", isHls: true, container: nil))
        let direct = StreamResolver(api: PortalApi(client: Sample.client(fake)), wantsDirectLive: { true })
        let asked = try await direct.resolve(.live(Channel(id: "1", cmd: "/live.m3u8?t=x&proxy=1&id=1"), list: []))
        XCTAssertEqual(asked.url, Sample.server + "/live.m3u8?t=x&proxy=0&id=1")
        let none = await apiError { _ = try await resolver.resolve(.live(Channel(id: "1"), list: [])) }
        XCTAssertEqual(none, .malformed("Channel has no stream URL"))
    }
}
