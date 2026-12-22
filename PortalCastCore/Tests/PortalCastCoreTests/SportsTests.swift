import Foundation
import XCTest
@testable import PortalCastCore

final class SportsTests: XCTestCase {
    private let gmt = TimeZone(identifier: "GMT")!
    private let english = Locale(identifier: "en_GB")
    /// 2026-12-22, 12:00.
    private let now = Date(timeIntervalSince1970: 1_797_940_800)
    private var noon: Int64 { Int64(now.timeIntervalSince1970) * 1000 }
    private let hour: Int64 = 3_600_000

    func testGamesByDayLiveOnesFirst() {
        let games = [
            SportsGame(id: "a", sport: "Football", startMs: noon + hour, title: "A"),
            SportsGame(id: "b", sport: "Cricket", startMs: noon - hour, title: "B", isLive: true),
            SportsGame(id: "c", sport: "Football", date: "2026-12-24", title: "C"),
            SportsGame(id: "d", sport: "Football", startMs: noon + 13 * hour, title: "D"),
            SportsGame(id: "e", sport: "Football", date: "soon", title: "E"),
        ]
        let days = SportsRules.days(games, sport: nil, now: now, zone: gmt, locale: english)
        XCTAssertEqual(days.map(\.label), ["Today", "Tomorrow", "Thu 24 Dec"])
        XCTAssertEqual(days.map { $0.games.map(\.id) }, [["b", "a"], ["d"], ["c"]], "a game without any day is left out")
        XCTAssertEqual(SportsRules.days(games, sport: "Cricket", now: now, zone: gmt, locale: english).flatMap(\.games).map(\.id), ["b"])
        // The same moment is another day further east.
        let east = SportsRules.days(games, sport: "Cricket", now: now, zone: TimeZone(secondsFromGMT: 14 * 3600)!, locale: english)
        XCTAssertEqual(east.map(\.label), ["Today"])
        XCTAssertEqual(SportsRules.timeLabel(games[0], use24h: true, zone: gmt), "13:00")
        XCTAssertEqual(SportsRules.timeLabel(games[0], use24h: false, zone: gmt), "1:00 PM")
        XCTAssertEqual(SportsRules.timeLabel(games[2], use24h: true, zone: gmt), "Time TBC")
        XCTAssertEqual(SportsRules.countLabel(1), "1 game in the next 30 days")
    }

    func testAScheduleAsTheServerSendsIt() throws {
        let json = #"{"source":{"name":"sporting-events.org"},"loading":false,"guide":true,"leagues":[{"id":"nba","name":"NBA","sport":"Basketball"}],"games":[{"id":"1","competition":"League One","venue":"Leeds","sport":"Football","start":1797944400000,"title":"One - Two","broadcast":["Sky Two (UK)","B"],"live":true,"channels":[{"channelId":"9","programme":"x"},{"channelId":"7"},{"channelId":"9"}]},{"id":"2","sport":"Football","start":null,"broadcast":null}]}"#
        let schedule = try JSONDecoder().decode(SportsSchedule.self, from: Data(json.utf8))
        XCTAssertTrue(schedule.hasGuide)
        XCTAssertEqual(SportsRules.sports(in: schedule), ["Basketball", "Football"], "a chosen league's sport also without a game")
        let game = schedule.games[0]
        XCTAssertEqual(SportsRules.facts(of: game), "League One · Leeds")
        XCTAssertEqual(SportsRules.findQuery(for: game), "Sky Two")
        XCTAssertEqual(SportsRules.channels(of: game, in: ["9": Channel(id: "9"), "8": Channel(id: "8")]).map(\.id), ["9"])
        XCTAssertNil(schedule.games[1].startMs)
        XCTAssertEqual(try JSONDecoder().decode(SportsSchedule.self, from: Data("{}".utf8)).source, SportsSchedule.usualSource)
        XCTAssertEqual(
            SportsRules.message(for: .http(status: 404, message: "Not Found", code: nil)),
            "This server has no Sports page yet. Update the PortalCast server to get it."
        )
    }
}
