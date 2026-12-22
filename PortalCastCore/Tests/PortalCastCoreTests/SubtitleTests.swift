import Foundation
import XCTest
@testable import PortalCastCore

final class SubtitleTests: XCTestCase {
    private func results(_ json: String) throws -> [SubtitleResult] {
        try JSONDecoder().decode(SubtitleSearchAnswer.self, from: Data(#"{"success":true,"results":\#(json)}"#.utf8)).results
    }

    private func three() throws -> [SubtitleResult] {
        try results(#"[{"fileId":1,"releaseName":"A"},{"downloadId":"os:2","source":"opensubtitles"},{"downloadId":"subdl:x","source":"subdl","kept":2,"keptDelayMs":500,"language":"en","exactMatch":true,"downloadCount":120}]"#)
    }

    func testAResultInWords() throws {
        let all = try three()
        XCTAssertEqual(all.map(\.id), ["os:1", "os:2", "subdl:x"], "an older server has only the file's number")
        XCTAssertNil(all[0].sharedDelayMs)
        XCTAssertEqual(all[2].sharedDelayMs, 500)
        XCTAssertEqual(
            SubtitleRules.detail(of: all[2], isLoading: false, hasFailed: false), "SubDL  ·  Kept on by 2 viewers  ·  EN  ·  exact match  ·  120↓"
        )
        XCTAssertEqual(SubtitleRules.detail(of: all[0], isLoading: true, hasFailed: true), "Loading…  ·  OpenSubtitles")
        XCTAssertEqual(SubtitleRules.detail(of: all[0], isLoading: false, hasFailed: true), "Didn't load  ·  OpenSubtitles")
    }

    func testBestMatchTriesOtherSourcesOnceOneFailed() throws {
        let all = try three()
        XCTAssertEqual(SubtitleRules.bestMatchOrder(all, failed: []).map(\.id), ["os:1", "os:2", "subdl:x"])
        XCTAssertEqual(SubtitleRules.bestMatchOrder(all, failed: ["os:1"]).map(\.id), ["subdl:x", "os:2"])
        XCTAssertEqual(SubtitleRules.bestMatchOrder(all, failed: ["subdl:x"]).map(\.id), ["os:1", "os:2"])
    }

    func testWhatAFailedPickSays() throws {
        let all = try three()
        func text(_ id: String, _ isShowing: Bool, _ failed: Set<String>) -> String {
            SubtitleRules.failure(of: id, isShowing: isShowing, results: all, failed: failed)
        }
        XCTAssertEqual(text("os:1", false, ["os:1"]), "OpenSubtitles didn't send that file. Try one from SubDL.")
        XCTAssertEqual(text("os:1", true, ["os:1"]), "OpenSubtitles didn't send that file. Your current subtitles stay on.")
        XCTAssertEqual(text("os:1", false, ["os:1", "subdl:x"]), "OpenSubtitles didn't send that file. Try another one.")
        XCTAssertEqual(text("subdl:x", false, ["subdl:x"]), "That subtitle didn't load. Try another one.")
    }

    func testTiming() {
        XCTAssertEqual(SubtitleRules.delayLabel(0), "In sync")
        XCTAssertEqual(SubtitleRules.delayLabel(500), "Later by 0.50 s")
        XCTAssertEqual(SubtitleRules.delayLabel(-1_250), "Earlier by 1.25 s")
        XCTAssertEqual(SubtitleRules.clamped(delayMs: 90_000), 60_000)
        XCTAssertEqual(SubtitleRules.keptAfterMs(durationMs: 7_200_000), 1_800_000)
        XCTAssertEqual(SubtitleRules.keptAfterMs(durationMs: 600_000), 180_000)
        XCTAssertEqual(SubtitleRules.keptAfterMs(durationMs: 0), 600_000)
    }

    func testSearchTextLanguageAndToken() {
        var film = MediaItem(id: "1", name: "Heat")
        film.year = "1995"
        XCTAssertEqual(SubtitleRules.query(for: .movie(.init(item: film, file: film, category: nil))), "Heat (1995)")
        let episode = MediaItem(id: "e2", name: "Episode 2. Lies")
        let session = PlaybackSession.episode(.init(
            series: MediaItem(id: "s", name: "Dark"), seasonId: "x", episode: episode, file: episode, siblings: [episode], category: nil, seasonNumber: 1
        ))
        XCTAssertEqual(SubtitleRules.query(for: session), "Dark S01E02")
        XCTAssertEqual(SubtitleRules.language(after: "en"), "hi")
        XCTAssertEqual(SubtitleRules.language(after: "ur"), "en")
        XCTAssertEqual(SubtitleRules.token(of: "http://a.example/api/proxy?x=1&t=abc"), "abc")
        XCTAssertNil(SubtitleRules.token(of: "http://a.example/api/proxy"))
        XCTAssertTrue(SubtitleRules.isLibraryFile("http://a.example/api/local/stream?t=1"))
        XCTAssertTrue(SubtitleRules.isLibraryFile("http://jelly.example/v.mp4?lib=1&t=1"))
        XCTAssertFalse(SubtitleRules.isLibraryFile("http://a.example/api/proxy?lib=12&t=1"))
    }

    func testAudioTracksInWords() {
        XCTAssertEqual(AudioTrackRules.label(name: "English", at: 0, channels: 6, codec: "ac-3"), "English  ·  5.1  ·  Dolby Digital")
        XCTAssertEqual(AudioTrackRules.label(name: "", at: 1, channels: 2, codec: "aac "), "Track 2  ·  Stereo  ·  AAC")
        XCTAssertEqual(AudioTrackRules.label(name: nil, at: 0, channels: nil, codec: "lpcm"), "Track 1")
        XCTAssertEqual(AudioTrackRules.label(name: "Hindi", at: 0, channels: 3, codec: nil), "Hindi  ·  3 ch")
    }
}
