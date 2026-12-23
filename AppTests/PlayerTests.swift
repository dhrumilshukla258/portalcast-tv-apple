import AVFoundation
import AVKit
import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class PlayerTests: XCTestCase {
    /// Plays nothing: remembers what it was told, and says what a test wants.
    private final class FakeEngine: PlayerEngine {
        let view = UIView()
        var onEvent: ((PlayerEvent) -> Void)?
        var positionMs: Int64 = 0
        var durationMs: Int64 = 0
        var bufferedMs: Int64 = 0
        var loads: [(url: String, startMs: Int64?)] = []
        var seeks: [Int64] = []
        var textTracks = [EngineTrack(id: "0", label: "English", isSelected: false), EngineTrack(id: "1", label: "French", isSelected: true)]
        var audioTracks = [EngineTrack(id: "0", label: "English  ·  5.1  ·  Dolby Digital", isSelected: true)]
        var texts: [String?] = []
        var isStopped = false
        /// Whether the last stream was opened to play at once.
        var plays = false

        func load(_ stream: ResolvedStream, startMs: Int64?, plays: Bool) {
            loads.append((stream.url, startMs))
            self.plays = plays
            positionMs = 0
            bufferedMs = 0
            isStopped = false
        }
        func play() { onEvent?(.playing) }
        func pause() { onEvent?(.paused) }
        func seek(toMs: Int64) {
            seeks.append(toMs)
            positionMs = toMs
        }
        /// As the real one: nothing of the stream is left.
        func stop() {
            isStopped = true
            positionMs = 0
            bufferedMs = 0
        }
        func selectText(_ id: String?) {
            texts.append(id)
            textTracks = textTracks.map { EngineTrack(id: $0.id, label: $0.label, isSelected: $0.id == id) }
        }
        func selectAudio(_ id: String) {}

        /// It opened and plays.
        func open(durationMs: Int64) {
            self.durationMs = durationMs
            positionMs = loads.last?.startMs ?? 0
            onEvent?(.ready)
            onEvent?(plays ? .playing : .paused)
        }
    }

    private actor Server: HTTPTransport {
        private(set) var saved: [String] = []
        private var links = 0
        private var hasLinks: Bool

        init(hasLinks: Bool = true) { self.hasLinks = hasLinks }

        func giveLinks() { hasLinks = true }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            let body: String
            if request.method == "PUT", let sent = request.body {
                saved.append(String(decoding: sent, as: UTF8.self))
                body = "{}"
            } else if request.url.contains("/movie-link"), !hasLinks {
                return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8))
            } else if request.url.contains("/movie-link") {
                links += 1
                body = #"{"js":{"cmd":"/api/proxy?t=\#(links)"}}"#
            } else if request.url.contains("/api/media/info") {
                body = #"{"external":[{"label":"English","url":"/api/local/sub?f=1"}]}"#
            } else if request.url.contains("/api/local/sub") {
                body = "1\n00:00:01,000 --> 00:00:02,000\nHello\n"
            } else if request.url.contains("/subtitles/search") {
                body = #"{"results":[{"downloadId":"os:1","releaseName":"The.Film.2019.1080p","language":"en"},{"downloadId":"gestdown:2","source":"gestdown","releaseName":"The.Film.2019.WEB","kept":3,"keptDelayMs":500}]}"#
            } else if request.url.contains("/subtitles/download?id=gestdown") {
                body = "WEBVTT\n\n00:00:10.000 --> 00:00:12.000\nWho opened the door?\n"
            } else if request.url.contains("/subtitles/download") {
                return HTTPResponse(status: 502, body: Data(#"{"error":"No"}"#.utf8))
            } else if request.url.contains("/subtitles/kept"), let sent = request.body {
                saved.append(String(decoding: sent, as: UTF8.self))
                body = "{}"
            } else if request.url.contains("/api/v2/channels") {
                body = #"[{"id":"1","name":"One","number":1,"cmd":"/live.m3u8?t=new1"},{"id":"2","name":"Two","number":2,"cmd":"/live.m3u8?t=new2"}]"#
            } else if request.url.contains("/api/user/progress") {
                body = #"[{"mediaId":"m1","progress":120,"completed":false,"meta":{}}]"#
            } else if request.url.contains("episodeId=e2") {
                body = #"{"data":[{"id":"f2","container_extension":"mp4"}]}"#
            } else {
                body = "{}"
            }
            return HTTPResponse(status: 200, body: Data(body.utf8))
        }
    }

    /// Moves only when the player waits, or a test plays on.
    @MainActor
    private final class Clock {
        var ms: Int64 = 0
        func pass(_ time: Duration) { ms += time.components.seconds * 1000 + time.components.attoseconds / 1_000_000_000_000_000 }
    }

    private struct Rig {
        let clock: Clock
        let engine: FakeEngine
        let model: PlayerModel
        let server: Server

        @MainActor
        func play(seconds: Int) {
            for _ in 0..<seconds {
                clock.ms += 1000
                model.tick()
            }
        }
    }

    private func makeApp(_ server: Server) -> AppEnvironment {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeServer("http://tv.example.com")
        return AppEnvironment(storage: storage, transport: server)
    }

    private func rig(_ session: PlaybackSession, server: Server = Server(), defaults: UserDefaults? = nil) -> Rig {
        let memory = SubtitleMemory(defaults ?? UserDefaults(suiteName: "test-\(UUID().uuidString)") ?? .standard)
        let api = makeApp(server).portal
        let engine = FakeEngine()
        let clock = Clock()
        let model = PlayerModel(
            session: session, engine: engine, api: api, resolver: StreamResolver(api: api), reporter: WatchReporter(api: api),
            memory: memory, wait: { time in await clock.pass(time) }, clock: { clock.ms }
        )
        return Rig(clock: clock, engine: engine, model: model, server: server)
    }

    private func movie(_ container: String = "mp4") -> PlaybackSession {
        var file = MediaItem(id: "f1")
        file.containerExtension = container
        return .movie(.init(item: MediaItem(id: "m1", name: "The Film"), file: file, category: nil))
    }

    private func episode() -> PlaybackSession {
        let (one, two) = (MediaItem(id: "e1", name: "Episode 1. First"), MediaItem(id: "e2", name: "Episode 2. Second"))
        return .episode(.init(
            series: MediaItem(id: "s1", name: "The Show"), seasonId: "sea1", episode: one, file: MediaItem(id: "f1"),
            siblings: [one, two], category: nil, seasonNumber: 1
        ))
    }

    private let channels = [Channel(id: "1", name: "One", cmd: "/live.m3u8?t=1"), Channel(id: "2", name: "Two", cmd: "/live.m3u8?t=2")]

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    func testAMovieGoesOnWhereItWasAndStartsOverWhenAsked() async throws {
        let first = rig(movie())
        first.model.start(resumeMs: nil)
        try await wait { first.engine.loads.count == 1 }
        XCTAssertEqual(first.engine.loads[0].startMs, 120_000)
        XCTAssertEqual(first.engine.loads[0].url, "http://tv.example.com/api/proxy?t=1")
        first.model.leave()
        XCTAssertTrue(first.engine.isStopped)

        let second = rig(movie())
        second.model.start(resumeMs: 0)
        try await wait { second.engine.loads.count == 1 }
        XCTAssertEqual(second.engine.loads[0].startMs, 0)
        second.model.leave()
    }

    func testARefusedAddressIsAskedForAnewOnce() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 3_600_000)
        r.engine.positionMs = 500_000
        r.model.tick()
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 403)))
        XCTAssertTrue(r.model.state.isReauthorizing)
        try await wait { r.engine.loads.count == 2 }
        XCTAssertEqual(r.engine.loads[1].url, "http://tv.example.com/api/proxy?t=2")
        XCTAssertEqual(r.engine.loads[1].startMs, 500_000)
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 403)))
        XCTAssertEqual(r.model.state.error, "Stream authorization expired (HTTP 403)")
        r.model.leave()
    }

    func testATryBeforeItOpensKeepsThePlace() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: nil)
        try await wait { r.engine.loads.count == 1 }
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 502)))
        try await wait { r.engine.loads.count == 2 }
        XCTAssertEqual(r.engine.loads[1].startMs, 120_000)
        r.model.leave()
    }

    func testATitleTheServerCannotStartIsGivenUpSooner() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        for n in 1...6 {
            try await wait { r.engine.loads.count == n }
            r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 500)))
        }
        XCTAssertEqual(r.clock.ms, 18_000)
        XCTAssertEqual(r.model.state.error, "Your provider couldn't start this stream (error 500). Try again later.")
        r.model.leave()
    }

    func testAMissingTitleIsTriedFourTimesMore() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        for n in 1...5 {
            try await wait { r.engine.loads.count == n }
            r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 404)))
        }
        XCTAssertEqual(r.model.state.error, "This title isn't available from your provider right now.")
        r.model.leave()
    }

    func testAFormatItCannotOpenIsNamed() async throws {
        let r = rig(movie("mkv"))
        r.model.start(resumeMs: 0)
        try await wait { r.model.state.error != nil }
        XCTAssertEqual(r.model.state.error, "This Apple TV app can't play this file format yet (MKV).")
        XCTAssertTrue(r.engine.loads.isEmpty)
        r.model.leave()
    }

    func testChannelsAreTunedOnceTheKeysRest() async throws {
        let r = rig(.live(channels[0], list: channels))
        r.model.start(resumeMs: nil)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 0)
        r.model.stepChannel(by: -1)
        XCTAssertEqual(r.model.state.pendingChannel?.id, "2", "round at the end")
        try await wait { r.engine.loads.count == 2 }
        XCTAssertEqual(r.engine.loads[1].url, "http://tv.example.com/live.m3u8?t=2")
        XCTAssertNil(r.model.state.pendingChannel)
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 401)))
        try await wait { r.engine.loads.count == 3 }
        XCTAssertEqual(r.engine.loads[2].url, "http://tv.example.com/live.m3u8?t=new2")
        r.model.leave()
    }

    func testServerRestartedChannelPressedNewLinkPlays() async throws {
        let r = rig(.live(channels[0], list: channels))
        r.model.start(resumeMs: nil)
        try await wait { r.engine.loads.count == 1 }
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 401)))
        try await wait { r.engine.loads.count == 2 }
        XCTAssertEqual(r.engine.loads[1].url, "http://tv.example.com/live.m3u8?t=new1")
        XCTAssertNil(r.model.state.error)
        r.engine.open(durationMs: 0)
        r.model.stepChannel(by: 1)
        try await wait { r.engine.loads.count == 3 }
        XCTAssertEqual(r.engine.loads[2].url, "http://tv.example.com/live.m3u8?t=new2", "without a refusal of its own")
        r.model.leave()
    }

    func testAServerThatIsAwayForAMomentIsWaitedFor() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 3_600_000)
        r.engine.positionMs = 500_000
        r.model.tick()
        for n in 2...8 {
            r.engine.onEvent?(.failed(PlayerFailure(kind: .network)))
            try await wait { r.engine.loads.count == n }
        }
        XCTAssertEqual(r.engine.loads[7].startMs, 500_000)
        XCTAssertNil(r.model.state.error)
        r.engine.onEvent?(.failed(PlayerFailure(kind: .network)))
        XCTAssertEqual(r.model.state.error, "Network error while streaming")
        r.model.leave()
    }

    func testAPausedStreamThatGetsANewAddressStaysPaused() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        XCTAssertTrue(r.engine.plays)
        r.engine.open(durationMs: 3_600_000)
        r.model.pause()
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 401)))
        try await wait { r.engine.loads.count == 2 }
        XCTAssertFalse(r.engine.plays)
        r.model.play()
        // Steady for a minute, then it stopped by itself.
        r.engine.onEvent?(.ready)
        r.play(seconds: 61)
        r.engine.onEvent?(.paused)
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 401)))
        try await wait { r.engine.loads.count == 3 }
        XCTAssertTrue(r.engine.plays)
        r.model.leave()
    }

    func testAStreamThatOpensAndIsRefusedEachTimeIsAskedForOnce() async throws {
        let r = rig(.live(channels[0], list: channels))
        r.model.start(resumeMs: nil)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 0)
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 403)))
        try await wait { r.engine.loads.count == 2 }
        r.engine.open(durationMs: 0)
        r.engine.onEvent?(.failed(PlayerFailure(kind: .refused, status: 403)))
        XCTAssertEqual(r.model.state.error, "Stream authorization expired (HTTP 403)")
        r.model.leave()
    }

    func testALiveStreamThatEndsIsOpenedAgainAndSaysSo() async throws {
        let r = rig(.live(channels[0], list: channels))
        r.model.start(resumeMs: nil)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 0)
        r.engine.onEvent?(.ended)
        XCTAssertTrue(r.model.state.isReopening)
        XCTAssertTrue(r.model.state.isBusy)
        try await wait { r.engine.loads.count == 2 }
        r.engine.open(durationMs: 0)
        XCTAssertFalse(r.model.state.isReopening)
        r.model.leave()
    }

    func testALiveStreamThatEndsAtOnceEachTimeIsGivenUp() async throws {
        let r = rig(.live(channels[0], list: channels))
        r.model.start(resumeMs: nil)
        for n in 1...8 {
            try await wait { r.engine.loads.count == n }
            r.engine.open(durationMs: 0)
            r.engine.onEvent?(.ended)
        }
        XCTAssertEqual(r.clock.ms, 58_000)
        XCTAssertEqual(r.model.state.error, "This channel keeps stopping. Try again later.")
        r.model.retry()
        try await wait { r.engine.loads.count == 9 }
        XCTAssertNil(r.model.state.error)
        r.model.leave()
    }

    func testAStreamThatOpensAndFailsEachTimeIsGivenUp() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        for n in 1...8 {
            try await wait { r.engine.loads.count == n }
            r.engine.open(durationMs: 3_600_000)
            r.engine.onEvent?(.failed(PlayerFailure(kind: .network)))
        }
        XCTAssertEqual(r.model.state.error, "Network error while streaming")
        r.model.leave()
    }

    func testAStreamThatSendsNothingIsOpenedAgain() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 3_600_000)
        r.engine.positionMs = 500_000
        r.engine.onEvent?(.waiting)
        r.play(seconds: 20)
        XCTAssertEqual(r.model.state.status, .buffering)
        r.play(seconds: 11)
        XCTAssertTrue(r.model.state.isRetrying)
        try await wait { r.engine.loads.count == 2 }
        XCTAssertEqual(r.engine.loads[1].startMs, 500_000)
        // Little comes, but it comes.
        r.engine.open(durationMs: 3_600_000)
        r.engine.onEvent?(.waiting)
        for _ in 0..<6 {
            r.play(seconds: 20)
            r.engine.bufferedMs += 1_000
        }
        XCTAssertEqual(r.engine.loads.count, 2)
        // Paused is not stalled.
        r.engine.open(durationMs: 3_600_000)
        r.model.pause()
        r.play(seconds: 60)
        XCTAssertEqual(r.engine.loads.count, 2)
        r.model.leave()
    }

    func testAFilmThatGetsFurtherEachTimeGoesOn() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        for n in 1...20 {
            try await wait { r.engine.loads.count == n }
            r.engine.open(durationMs: 3_600_000)
            r.engine.positionMs += 3_000
            r.engine.onEvent?(.failed(PlayerFailure(kind: .network)))
        }
        XCTAssertNil(r.model.state.error)
        try await wait { r.engine.loads.count == 21 }
        XCTAssertEqual(r.engine.loads[20].startMs, 60_000)
        r.model.leave()
    }

    func testASlowOpeningIsNotSilenceAndASeekBackIsMovement() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.play(seconds: 40)
        XCTAssertEqual(r.engine.loads.count, 1)
        XCTAssertFalse(r.model.state.isRetrying)
        r.play(seconds: 6)
        try await wait { r.engine.loads.count == 2 }
        r.engine.open(durationMs: 3_600_000)
        r.engine.bufferedMs = 900_000
        r.engine.onEvent?(.waiting)
        r.play(seconds: 20)
        // Back: loaded from there, so less far.
        r.engine.bufferedMs = 100_000
        r.play(seconds: 20)
        XCTAssertEqual(r.engine.loads.count, 2)
        r.play(seconds: 11)
        try await wait { r.engine.loads.count == 3 }
        r.model.leave()
    }

    func testOKDoesNotPauseAChannelThatLoadsAndTriesAtOnce() async throws {
        let r = rig(.live(channels[0], list: channels))
        r.model.start(resumeMs: nil)
        try await wait { r.engine.loads.count == 1 }
        XCTAssertTrue(r.engine.plays)
        r.model.togglePlay()
        r.engine.onEvent?(.failed(PlayerFailure(kind: .network)))
        XCTAssertTrue(r.model.state.isRetrying)
        r.model.togglePlay()
        XCTAssertFalse(r.model.state.isRetrying, "it is tried now")
        try await wait { r.engine.loads.count == 2 }
        XCTAssertTrue(r.engine.plays)
        r.engine.open(durationMs: 0)
        r.engine.onEvent?(.waiting)
        r.model.togglePlay()
        XCTAssertEqual(r.model.state.status, .paused, "while buffering it pauses, as ever")
        r.model.leave()
    }

    func testPauseAndANewPlaceCountWhileAFilmIsWaitedFor() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 3_600_000)
        r.engine.positionMs = 500_000
        // Before the engine opens it again nothing else runs here.
        r.engine.onEvent?(.failed(PlayerFailure(kind: .network)))
        XCTAssertTrue(r.model.state.isRetrying)
        r.model.togglePause()
        r.model.seek(byMs: 10_000)
        XCTAssertEqual(r.model.state.positionMs, 510_000)
        try await wait { r.engine.loads.count == 2 }
        XCTAssertEqual(r.engine.loads[1].startMs, 510_000)
        XCTAssertFalse(r.engine.plays)
        // Also while the engine is opening it.
        r.model.seek(byMs: 10_000)
        r.engine.open(durationMs: 3_600_000)
        XCTAssertEqual(r.engine.seeks, [520_000])
        // Another failure does not start it.
        r.engine.onEvent?(.failed(PlayerFailure(kind: .network)))
        try await wait { r.engine.loads.count == 3 }
        XCTAssertEqual(r.engine.loads[2].startMs, 520_000)
        XCTAssertFalse(r.engine.plays)
        r.model.leave()
    }

    func testTheNextEpisodeDoesNotStartAfterThePlayerClosed() async throws {
        let r = rig(episode())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.model.playNextEpisode()
        r.model.leave()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(r.engine.loads.count, 1)
        XCTAssertTrue(r.engine.isStopped)
    }

    func testWoundBackToTheBeginningItStartsThereAgain() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 500_000)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 3_600_000)
        r.engine.positionMs = 5_000
        r.model.seek(byMs: -10_000)
        r.engine.onEvent?(.failed(PlayerFailure(kind: .unreadable)))
        XCTAssertNotNil(r.model.state.error)
        r.model.retry()
        try await wait { r.engine.loads.count == 2 }
        XCTAssertEqual(r.engine.loads[1].startMs, 0)
        r.model.leave()
    }

    func testRetryKeepsTheStartThatWasAskedFor() async throws {
        let r = rig(movie(), server: Server(hasLinks: false))
        r.model.start(resumeMs: 0)
        try await wait { r.model.state.error != nil }
        await r.server.giveLinks()
        r.model.retry()
        try await wait { r.engine.loads.count == 1 }
        XCTAssertEqual(r.engine.loads[0].startMs, 0, "from the beginning, not the saved place")
        r.model.leave()
    }

    func testTheNextEpisodeIsOfferedAndFollows() async throws {
        let r = rig(episode())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 1_320_000)
        r.engine.positionMs = 1_250_000
        r.model.tick()
        XCTAssertFalse(r.model.state.offersNextEpisode)
        r.engine.positionMs = 1_260_000
        r.model.tick()
        XCTAssertTrue(r.model.state.offersNextEpisode)
        r.engine.onEvent?(.ended)
        try await wait { r.engine.loads.count == 2 }
        XCTAssertEqual(r.model.state.session.subtitle, "Season 1 · E2 · Second")
        XCTAssertFalse(r.model.state.offersNextEpisode)
        r.model.leave()
    }

    func testHoldingAKeySeeksOnce() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 7_200_000)
        for _ in 0..<5 {
            r.model.scrub(forward: true)
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(r.engine.seeks.isEmpty)
        let target = try XCTUnwrap(r.model.state.scrubMs)
        XCTAssertGreaterThan(target, 1_000)
        r.model.endScrub()
        XCTAssertEqual(r.engine.seeks, [target])
        XCTAssertNil(r.model.state.scrubMs)
        r.model.leave()
    }

    // MARK: Subtitles

    func testBestMatchLoadsTheFirstThatWorksAndItIsRemembered() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test-\(UUID().uuidString)"))
        let r = rig(movie(), defaults: defaults)
        var line: String?
        r.model.subtitles.onLine = { line = $0 }
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 720_000)
        let subtitles = r.model.subtitles
        subtitles.open()
        XCTAssertEqual(subtitles.state.panel?.activeLabel, "French (built-in)")
        XCTAssertEqual(subtitles.state.panel?.query, "The Film")
        subtitles.findBest()
        XCTAssertEqual(subtitles.state.panel?.isFinding, true)
        try await wait { subtitles.state.panel?.isFinding == false }
        XCTAssertTrue(subtitles.state.isExternal)
        XCTAssertEqual(subtitles.state.panel?.failed, ["os:1"])
        XCTAssertEqual(subtitles.state.panel?.active, "gestdown:2")
        XCTAssertEqual(r.engine.texts, [nil], "the built-in one goes")
        XCTAssertEqual(subtitles.state.delayMs, 500, "the timing of those who kept it")
        r.engine.positionMs = 10_400
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(line)
        r.engine.positionMs = 10_600
        try await wait { line == "Who opened the door?" }

        // A quarter of the title is three minutes here. The model's own clock ticks a few times too.
        for _ in 0..<165 { r.model.tick() }
        var kept = await r.server.saved.filter { $0.contains("gestdown") }
        XCTAssertEqual(kept.count, 0)
        for _ in 0..<20 { r.model.tick() }
        try await Task.sleep(for: .milliseconds(100))
        kept = await r.server.saved.filter { $0.contains("gestdown") }
        XCTAssertEqual(kept.count, 1, "told once")
        r.model.leave()

        let again = rig(movie(), defaults: defaults)
        again.model.start(resumeMs: 0)
        try await wait { again.model.subtitles.state.isExternal }
        XCTAssertEqual(again.model.subtitles.state.delayMs, 500)
        again.model.subtitles.turnOff()
        again.model.leave()
        let third = rig(movie(), defaults: defaults)
        third.model.start(resumeMs: 0)
        try await wait { third.engine.loads.count == 1 }
        XCTAssertFalse(third.model.subtitles.state.isExternal, "off stays off")
        third.model.leave()
    }

    func testAFileBesideTheVideoKeepsItsCheckMark() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        let subtitles = r.model.subtitles
        subtitles.streamUrl = "http://tv.example.com/api/local/stream?t=1"
        subtitles.open()
        try await wait { subtitles.state.panel?.files.count == 1 }
        subtitles.pick(try XCTUnwrap(subtitles.state.panel?.files.first))
        try await wait { subtitles.state.isExternal }
        XCTAssertEqual(subtitles.state.panel?.activeLabel, "File · English")
        subtitles.close()
        subtitles.open()
        XCTAssertEqual(subtitles.state.panel?.activeLabel, "File · English", "also when it opens again")
        r.model.leave()
    }

    func testAPickThatFailsSaysSo() async throws {
        let r = rig(movie())
        r.model.start(resumeMs: 0)
        try await wait { r.engine.loads.count == 1 }
        let subtitles = r.model.subtitles
        subtitles.open()
        subtitles.searchOnline()
        try await wait { subtitles.state.panel?.results?.count == 2 && subtitles.state.panel?.isSearching == false }
        let first = try XCTUnwrap(subtitles.state.panel?.results?.first)
        subtitles.pick(first)
        try await wait { subtitles.state.panel?.message != nil }
        XCTAssertEqual(subtitles.state.panel?.message, "OpenSubtitles didn't send that file. Try one from Gestdown.")
        XCTAssertFalse(subtitles.state.isExternal)
        r.model.leave()
    }

    // MARK: On screen

    func testTheControlsOnScreen() async throws {
        let r = rig(movie())
        let window = try makeWindow(showing: PlayerViewController(model: r.model, resumeMs: 0))
        defer { window.isHidden = true }
        try await wait { r.engine.loads.count == 1 }
        r.engine.open(durationMs: 5_400_000)
        r.engine.positionMs = 1_500_000
        r.engine.bufferedMs = 2_000_000
        r.engine.onEvent?(.picture(PictureFacts(width: 1920, height: 1080, fps: 24, codec: "H.264")))
        try await settle(window, within: .milliseconds(500))
        try keepPicture(of: window, "player-controls")
        r.model.subtitles.open()
        r.model.subtitles.findBest()
        try await wait { r.model.subtitles.state.isExternal }
        r.engine.positionMs = 11_000
        try await settle(window, within: .seconds(1))
        try keepPicture(of: window, "player-subtitles")
        r.model.subtitles.close()
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "player-subtitle-line")
        r.model.leave()
    }

    /// With the real engine, whose view is in a window here: what it asks of the window has to exist.
    func testAProblemOnScreenHasTheFocus() async throws {
        let player = makeApp(Server(hasLinks: false)).makePlayer(for: movie(), resumeMs: 0)
        let pages = UINavigationController(rootViewController: UIViewController())
        pages.isNavigationBarHidden = true
        let window = try makeWindow(showing: pages)
        defer { window.isHidden = true }
        print("The window has a display manager: \(window.responds(to: #selector(getter: UIWindow.avDisplayManager)))")
        pages.pushViewController(player, animated: true)
        try await Task.sleep(for: .seconds(2))
        try keepPicture(of: window, "player-problem")
        XCTAssertEqual((UIFocusSystem.focusSystem(for: window)?.focusedItem as? ActionButton)?.title, "Try again")
    }

    // MARK: Apple's player with real, small films

    func testAppleSPlayerOpensSeeksAndEnds() async throws {
        for codec in [AVVideoCodecType.h264, .hevc] {
            let film = try await TestFilm.make(codec: codec, seconds: 3)
            defer { try? FileManager.default.removeItem(at: film) }
            let engine = SystemPlayerEngine(userAgent: "test")
            let page = UIViewController()
            let window = try makeWindow(showing: page)
            defer { window.isHidden = true }
            engine.view.frame = page.view.bounds
            page.view.addSubview(engine.view)
            var events: [PlayerEvent] = []
            engine.onEvent = { events.append($0) }
            engine.load(ResolvedStream(url: film.absoluteString, isHls: false, container: "mp4"), startMs: 1_000, plays: true)
            try await wait { events.contains(.playing) }
            XCTAssertEqual(Double(engine.durationMs), 3_000, accuracy: 150, codec.rawValue)
            XCTAssertGreaterThanOrEqual(engine.positionMs, 900, "it starts where it was told")
            try await wait { events.contains { if case .picture = $0 { return true } else { return false } } }
            guard case .picture(let facts)? = events.first(where: { if case .picture = $0 { return true } else { return false } }) else { return }
            XCTAssertEqual(facts.width, 320)
            XCTAssertEqual(facts.codec, codec == .hevc ? "HEVC" : "H.264")
            engine.seek(toMs: 2_700)
            for _ in 0..<500 where !events.contains(.ended) { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(events.contains(.ended), codec.rawValue)
            engine.stop()
        }
    }

    func testAppleSPlayerSaysWhatIsNoFilm() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data("this is no film".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let engine = SystemPlayerEngine(userAgent: "test")
        var failure: PlayerFailure?
        engine.onEvent = { if case .failed(let f) = $0 { failure = f } }
        engine.load(ResolvedStream(url: file.absoluteString, isHls: false, container: "mp4"), startMs: nil, plays: true)
        try await wait { failure != nil }
        XCTAssertTrue(failure?.kind == .unsupported || failure?.kind == .unreadable, "\(String(describing: failure))")
        engine.stop()
    }
}

/// A film of plain colours, made on the spot.
enum TestFilm {
    static func make(codec: AVVideoCodecType, seconds: Int) async throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        let (width, height, fps) = (320, 180, 25)
        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<(seconds * fps) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let buffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, Int32(frame * 3 % 256), CVPixelBufferGetBytesPerRow(buffer) * height)
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
        return file
    }
}
