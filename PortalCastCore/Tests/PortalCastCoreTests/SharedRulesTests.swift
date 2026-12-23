import Foundation
import XCTest
@testable import PortalCastCore

/// Runs Fixtures/shared-cases: what goes in and what must come out, taken from the Android app.
/// The files with a test of their own below are the ones the Android and web apps run too,
/// unchanged; the others can be run by them the same way.
final class SharedRulesTests: XCTestCase {
    private struct File<Case: Decodable>: Decodable { let cases: [Case] }

    private struct Case: Decodable {
        let rule: String
        let from: String
        let input: JSONValue
        let output: JSONValue

        enum CodingKeys: String, CodingKey {
            case rule, from
            case input = "in"
            case output = "out"
        }
    }

    private static let areas = [
        "formatting", "episode", "season", "title", "image", "server", "player", "video", "subtitle", "live", "search", "home",
    ]

    func testEveryCase() throws {
        for area in Self.areas {
            let cases = try Fixture.read("shared-cases/\(area)", as: File<Case>.self).cases
            XCTAssertFalse(cases.isEmpty, area)
            for c in cases {
                guard let got = try Self.answer("\(area).\(c.rule)", In(value: c.input)) else {
                    XCTFail("no rule \(area).\(c.rule)")
                    continue
                }
                XCTAssertTrue(Self.isSame(got, c.output), "\(area).\(c.rule)(\(c.input)) is \(got), not \(c.output) [\(c.from)]")
            }
        }
    }

    func testAHeldSeekKeySpeedsUp() throws {
        struct Step: Decodable { let name: String, durationMs: Int64, heldMs: Int64, sinceLastMs: Int64, stepMs: Int64 }
        let cases = try Fixture.read("shared-cases/scrub-speed", as: File<Step>.self).cases
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let step = PlayerRules.scrubStepMs(heldMs: c.heldMs, sinceLastMs: c.sinceLastMs, durationMs: c.durationMs)
            XCTAssertEqual(step, c.stepMs, c.name)
        }
    }

    func testVersionLabels() throws {
        struct Label: Decodable { let label: String?, primary: String, chips: [[String]] }
        let cases = try Fixture.read("shared-cases/variant-labels", as: File<Label>.self).cases
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let got = VersionLabel(c.label)
            XCTAssertEqual(got.primary, c.primary)
            XCTAssertEqual(got.chips.map { [$0.text, $0.kind.rawValue] }, c.chips, c.primary)
        }
    }

    func testSeasonNumbers() throws {
        struct Season: Decodable { let name: String, seasonNumber: Int?, number: Int?, result: Int? }
        let cases = try Fixture.read("shared-cases/season-number", as: File<Season>.self).cases
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            var season = MediaItem(id: "s", name: c.name)
            season.seasonNumber = c.seasonNumber
            season.number = c.number
            XCTAssertEqual(EpisodeInfo.realSeasonNumber(of: season), c.result, c.name)
        }
    }

    func testRatings() throws {
        struct Rating: Decodable { let value: String?, label: String? }
        let cases = try Fixture.read("shared-cases/rating-label", as: File<Rating>.self).cases
        XCTAssertFalse(cases.isEmpty)
        for c in cases { XCTAssertEqual(MediaItem.ratingText(c.value), c.label, c.value ?? "null") }
    }

    func testEpisodeOrder() throws {
        struct Listed: Decodable { let name: String, episodeNum: Int? }
        struct Order: Decodable { let name: String, episodes: [Listed], order: [String] }
        let cases = try Fixture.read("shared-cases/episode-order", as: File<Order>.self).cases
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let episodes = c.episodes.map { e in
                var item = MediaItem(id: e.name, name: e.name)
                item.episodeNum = e.episodeNum
                return item
            }
            XCTAssertEqual(EpisodeInfo.sorted(episodes: episodes).map(\.id), c.order, c.name)
        }
    }

    func testAStreamThatStopsIsTriedAgain() throws {
        struct Step: Decodable { let atMs: Int64, `do`: String, status: Int?, pauseMs: Int64?, asksAnew: Bool? }
        struct Story: Decodable { let name: String, steps: [Step] }
        let cases = try Fixture.read("shared-cases/stream-tries", as: File<Story>.self).cases
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            var tries = StreamTries()
            for (i, s) in c.steps.enumerated() {
                let name = "\(c.name), step \(i + 1)"
                switch s.do {
                case "fails": XCTAssertEqual(tries.failed(at: s.atMs, status: s.status), s.pauseMs, name)
                case "plays": tries.plays(at: s.atMs)
                case "refused": XCTAssertEqual(tries.mayAskAnew(at: s.atMs), s.asksAnew, name)
                case "again": tries.startAnew()
                default: XCTFail("unknown step \(s.do)")
                }
            }
        }
    }

    private static func isSame(_ a: JSONValue, _ b: JSONValue) -> Bool {
        switch (a, b) {
        case (.int(let x), .double(let y)), (.double(let y), .int(let x)): return Double(x) == y
        case (.array(let x), .array(let y)): return x.count == y.count && zip(x, y).allSatisfy(isSame)
        default: return a == b
        }
    }

    /// Reads a case's input.
    private struct In {
        let value: JSONValue

        var string: String { value.text ?? "" }
        var int: Int { Self.int(value) ?? 0 }
        var ms: Int64 { Int64(int) }
        var double: Double { value.text.flatMap { Double($0) } ?? 0 }
        var list: [JSONValue] {
            if case .array(let l) = value { return l }
            return []
        }
        var strings: [String] { list.compactMap(\.text) }

        subscript(key: String) -> JSONValue? { value[key] }
        func int(_ key: String) -> Int? { value[key].flatMap(Self.int) }
        func ms(_ key: String) -> Int64 { Int64(int(key) ?? 0) }
        func text(_ key: String) -> String? { value[key]?.text }
        func item() throws -> MediaItem { try value.decoded(as: MediaItem.self) }
        static func int(_ v: JSONValue) -> Int? { v.text.flatMap { Int($0) } }
    }

    private static func out(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
    private static func out(_ i: Int64?) -> JSONValue { i.map { .int($0) } ?? .null }
    private static func out(_ i: Int) -> JSONValue { .int(Int64(i)) }
    private static func out(_ b: Bool) -> JSONValue { .bool(b) }
    private static func out(_ l: [String]) -> JSONValue { .array(l.map { .string($0) }) }

    private static func programmes(_ c: In) -> [Programme] {
        guard case .array(let l)? = c["programmes"] else { return [] }
        return l.map { p in
            let times = In(value: p).list.map { Int64(In.int($0) ?? 0) * 1000 }
            return Programme(startMs: times[0], stopMs: times[1])
        }
    }

    private static func tab(_ c: In, _ key: String) throws -> HomeTab { try XCTUnwrap(HomeTab(rawValue: c.text(key) ?? "")) }

    private static func answer(_ rule: String, _ c: In) throws -> JSONValue? {
        switch rule {
        case "formatting.clock": return out(Formatting.clock(ms: c.ms))
        case "formatting.playerTime": return out(Formatting.playerTime(ms: c.ms))
        case "formatting.resumeFrom": return out(Formatting.resumeFrom(ms: c.ms))
        case "formatting.episodeCode": return out(Formatting.episodeCode(season: c.int("season"), episode: c.int("episode")))
        case "formatting.minutes": return out(Formatting.minutes(c.int))
        case "formatting.metaLine": return out(Formatting.metaLine(try c.item()))
        case "formatting.timeLeft": return out(Formatting.timeLeft(seconds: c.double))
        case "episode.number": return out(EpisodeInfo.number(of: try c.item(), at: c.int("index") ?? 0))
        case "episode.title": return out(EpisodeInfo.title(of: try c.item(), at: c.int("index") ?? 0, series: c.text("series")))
        case "episode.airDate": return out(EpisodeInfo.airDate(of: try c.item(), series: c.text("series")))
        case "season.number": return out(EpisodeInfo.seasonNumber(of: try c.item(), at: c.int("index") ?? 0))
        case "season.label": return out(EpisodeInfo.seasonLabel(of: try c.item(), at: c.int("index") ?? 0))
        case "season.matches": return out(SeasonIds.matches(c.list[0].text, wanted: c.list[1].text))
        case "title.key": return out(TitleKey.key(for: c.string))
        case "title.cleaned": return out(TitleKey.cleaned(c.string))
        case "title.versionLabel": return out(TitleKey.versionLabel(for: c.string))
        case "image.downsized": return out(ImageAddress.downsized(c.text("url"), to: c.text("size") ?? ""))
        case "image.resolved": return out(ImageAddress.resolved(c.text("path"), server: c.text("server")))
        case "server.address": return out(WebAddress.server(from: c.string))
        case "player.nextEpisodeWindow": return out(PlayerRules.nextEpisodeWindowMs(durationMs: c.ms))
        case "player.message": return out(PlayerRules.message(status: c.int("status") ?? 0, isLive: c["live"] == .bool(true)))
        case "player.isSavable": return out(ProgressRules.isSavable(positionMs: c.ms("positionMs"), durationMs: c.ms("durationMs")))
        case "video.label": return out(VideoStats.label(width: In.int(c.list[0]) ?? 0, height: In.int(c.list[1]) ?? 0))
        case "video.codec": return out(VideoStats.codecName(c.string))
        case "video.fps": return out(VideoStats.fps(c.double))
        case "video.describe":
            let fps = c["fps"].map { In(value: $0).double }
            return out(VideoStats.describe(width: c.int("width") ?? 0, height: c.int("height") ?? 0, fps: fps, codec: c.text("codec")))
        case "subtitle.parse":
            return .array(SubtitleCue.parse(c.string).map {
                .object(["startMs": .int($0.startMs), "endMs": .int($0.endMs), "text": .string($0.text)])
            })
        case "subtitle.at":
            let cues = SubtitleCue.parse(c.text("file") ?? "")
            return out(SubtitleCue.at(c.ms("positionMs"), delayMs: c.ms("delayMs"), in: cues)?.text)
        case "subtitle.query":
            let q = SubtitleQuery(c.string)
            var o: [String: JSONValue] = ["title": .string(q.title)]
            if let year = q.year { o["year"] = .string(year) }
            if let season = q.season { o["season"] = out(season) }
            if let episode = q.episode { o["episode"] = out(episode) }
            return .object(o)
        case "live.nowNext":
            let r = LiveRules.nowNext(programmes(c), at: c.ms("nowMs"))
            return .array([out(r.now.map { $0.startMs / 1000 }), out(r.next.map { $0.startMs / 1000 })])
        case "live.upcoming":
            return .array(LiveRules.upcoming(programmes(c), at: c.ms("nowMs"), count: c.int("count") ?? 0).map { .int($0.startMs / 1000) })
        case "live.clock":
            return out(LiveRules.clock(ms: c.ms("ms"), use24h: c["use24h"] == .bool(true), zone: try XCTUnwrap(TimeZone(identifier: "GMT"))))
        case "live.groups":
            let server = c.list.map { g in ChannelGroup(id: In(value: g).strings[0], title: In(value: g).strings[1]) }
            return out(LiveRules.groups(from: server).map(\.displayTitle))
        case "live.prepared":
            return out(LiveRules.prepared(try c.value.decoded(as: [Channel].self)).map(\.displayName))
        case "live.recent":
            let recent = c["recent"].map { In(value: $0).strings } ?? []
            return out(LiveRules.recent(recent, playing: c.text("id") ?? "", max: c.int("max") ?? 0))
        case "search.grouped":
            let items = c.strings.enumerated().map { MediaItem(id: String($0), name: $1) }
            return .array(SearchRules.grouped(items).map { g in
                var o: [String: JSONValue] = [
                    "title": .string(g.title), "versions": .array(g.versions.map { .int(Int64($0.id) ?? -1) }),
                ]
                if let label = g.label { o["label"] = .string(label) }
                return .object(o)
            })
        case "search.recent":
            return out(SearchRules.recent(c["recent"].map { In(value: $0).strings } ?? [], adding: c.text("query") ?? ""))
        case "search.cleanedRecent": return out(SearchRules.cleaned(c.strings))
        case "home.section": return out(try tab(c, "from").section(pressing: try tab(c, "chip")).rawValue)
        case "home.isOn": return out(try tab(c, "from").isOn(try tab(c, "chip")))
        case "home.genres":
            var facets = DiscoverFacets()
            facets.genres = (c["genres"].map { In(value: $0).list } ?? []).map {
                FacetValue(value: In(value: $0).list[0].text ?? "", count: In.int(In(value: $0).list[1]) ?? 0)
            }
            return out(HomeRules.genres(in: facets, preferred: c["preferred"].map { In(value: $0).strings } ?? []))
        default: return nil
        }
    }
}
