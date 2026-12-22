import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class SportsPageTests: XCTestCase {
    private actor Server: HTTPTransport {
        private(set) var sent: [String] = []
        private var asks = 0
        private let isOld: Bool

        init(isOld: Bool = false) { self.isOld = isOld }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            func has(_ part: String) -> Bool { request.url.contains(part) }
            func json(_ text: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(text.utf8)) }
            if request.method == "PUT" {
                sent.append(String(decoding: request.body ?? Data(), as: UTF8.self))
                return json("{}")
            }
            if has("/api/v2/sports/leagues") {
                let leagues = ["Football", "Cricket"].flatMap { sport in (1...6).map { #"{"id":"\#(sport)\#($0)","name":"\#(sport) League \#($0)","sport":"\#(sport)"}"# } }
                return json(#"{"leagues":[\#(leagues.joined(separator: ","))],"chosen":["Football1"],"max":2}"#)
            }
            if has("/api/v2/sports"), !isOld {
                asks += 1
                if asks == 1 { return json(#"{"loading":true,"games":[],"leagues":[]}"#) }
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                let games = (0..<12).map { n in
                    let channels = n == 0 ? #"[{"channelId":"1"}]"# : n == 1 ? #"[{"channelId":"1"},{"channelId":"2"}]"# : "[]"
                    let start = n == 5 ? "null" : String(now + Int64(n) * 5 * 3_600_000)
                    return #"{"id":"g\#(n)","sport":"\#(n % 3 == 2 ? "Cricket" : "Football")","competition":"League One","venue":"Leeds, England","date":"2026-12-24","start":\#(start),"title":"Town \#(n) - City \#(n)","live":\#(n == 1),"broadcast":["Sky Two (UK)"],"channels":\#(channels)}"#
                }
                return json(#"{"guide":true,"leagues":[{"id":"f","name":"League One","sport":"Football"}],"games":[\#(games.joined(separator: ","))]}"#)
            }
            if has("/api/v2/channels") { return json(#"[{"id":"1","name":"Sport One","number":1},{"id":"2","name":"Sport Two","number":2}]"#) }
            return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8))
        }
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

    func testAGameLeadsToItsChannelOrToSearch() async throws {
        let model = SportsModel(api: makeApp(Server()).portal, pause: .zero)
        var played: [PlaybackSession] = []
        var searched: [String] = []
        model.onPlay = { played.append($0) }
        model.onFind = { searched.append($0) }
        model.load()
        // The first answer says that the server is still fetching.
        try await wait { model.state.schedule?.games.count == 12 && !model.channels.isEmpty }
        let games = try XCTUnwrap(model.state.schedule?.games)
        model.open(games[0])
        guard case .live(let channel, let list)? = played.first else { return XCTFail("no channel") }
        XCTAssertEqual(channel.id, "1")
        XCTAssertEqual(list.count, 1)
        model.open(games[1])
        XCTAssertEqual(model.state.picking?.id, "g1")
        XCTAssertEqual(played.count, 1)
        model.dismissPicking()
        model.open(games[2])
        XCTAssertEqual(searched, ["Sky Two"])
    }

    func testLeaguesUpToTheLimitAreSaved() async throws {
        let server = Server()
        let model = LeaguesModel(api: makeApp(server).portal)
        var isSaved = false
        model.onSaved = { isSaved = true }
        try await wait { !model.isLoading }
        XCTAssertEqual(model.bySport.map(\.sport), ["Football", "Cricket"])
        model.toggle("Cricket1")
        model.toggle("Cricket2")
        XCTAssertEqual(model.chosen, ["Football1", "Cricket1"], "two are the limit here")
        model.toggle("Football1")
        model.save()
        try await wait { isSaved }
        let sent = await server.sent
        XCTAssertEqual(sent, [#"{"sportsLeagues":["Cricket1"]}"#])
    }

    func testAnOlderServerSaysSo() async throws {
        let model = SportsModel(api: makeApp(Server(isOld: true)).portal, pause: .zero)
        model.load()
        try await wait { model.state.error != nil }
        XCTAssertEqual(model.state.error, "This server has no Sports page yet. Update the PortalCast server to get it.")
    }

    func testThePageOnScreen() async throws {
        let server = Server()
        let app = makeApp(server)
        // The first ask is answered with "still fetching".
        _ = try await app.portal.sports(fresh: true)
        let page = SportsPage(app: app, onFind: { _ in })
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await wait { page.model.state.schedule?.games.isEmpty == false && !page.model.channels.isEmpty }
        try await Task.sleep(for: .milliseconds(500))
        try keepPicture(of: window, "sports", in: self)
    }
}
