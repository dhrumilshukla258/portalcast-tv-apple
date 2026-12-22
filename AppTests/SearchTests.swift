import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class SearchTests: XCTestCase {
    private actor Server: HTTPTransport {
        private(set) var saved: [String] = []
        private(set) var asked: [String] = []
        private let isDown: Bool

        init(isDown: Bool = false) { self.isDown = isDown }

        private static func titles(_ range: ClosedRange<Int>, _ type: String) -> String {
            range.map { n in
                // Every third is another version of the one before.
                let name = n % 3 == 0 ? "Night \(n - 1) Tamil 4K" : "Night \(n)"
                let poster = DrawnPictures.address(width: 342, height: 513, n)
                return #"{"id":"\#(type)\#(n)","name":"\#(name)","year":"20\#(10 + n % 10)","rating_best":"7.\#(n % 10)","screenshot_uri":"\#(poster)"}"#
            }.joined(separator: ",")
        }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            asked.append(request.url)
            func has(_ part: String) -> Bool { request.url.contains(part) }
            func json(_ text: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(text.utf8)) }
            if request.method == "PUT", let body = request.body {
                saved.append(String(decoding: body, as: UTF8.self))
                return json("{}")
            }
            if has("/api/user/profile") { return json(#"{"id":1,"email":"tv@example.com","preferences":{"recentSearches":["harbour","ha","Glass"]}}"#) }
            if isDown { return HTTPResponse(status: 500, body: Data(#"{"error":"Search is down"}"#.utf8)) }
            if has("/api/v2/movies?") {
                return json(has("page=2") ? #"{"data":[\#(Self.titles(15...20, "m"))],"total_items":20}"# : #"{"data":[\#(Self.titles(1...14, "m"))],"total_items":20}"#)
            }
            if has("/api/v2/series?") { return json(#"{"data":[\#(Self.titles(1...4, "s"))],"total_items":4}"#) }
            if has("/api/v2/search/people") {
                let credits = has("q=ann") ? #","featured":{"id":7,"name":"Ann Night","credits":[{"id":"movie_9","type":"movie","name":"Glass"}]}"# : ""
                return json(#"{"people":[{"id":7,"name":"Ann Night","knownFor":"Actor","titles":12},{"id":8,"name":"Bob Night","titles":1}]\#(credits)}"#)
            }
            if has("/api/v2/channels") { return json(#"[{"id":"1","name":"Night News","number":5},{"id":"2","name":"Sport One","number":6}]"#) }
            return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8))
        }
    }

    private func makeApp(_ server: Server, _ defaults: UserDefaults) -> AppEnvironment {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeServer("http://tv.example.com")
        return AppEnvironment(storage: storage, transport: server, defaults: defaults)
    }

    private func makeDefaults() throws -> UserDefaults { try XCTUnwrap(UserDefaults(suiteName: "test-\(UUID().uuidString)")) }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    func testTypingSearchesOnceItRestsAndVersionsAreOneResult() async throws {
        let (server, defaults) = (Server(), try makeDefaults())
        let model = SearchModel(api: makeApp(server, defaults).portal, defaults: defaults, pause: .milliseconds(30))
        for query in ["n", "ni", "nig", "night"] { model.set(query: query) }
        try await wait { model.state.searched == "night" && !model.state.isLoading }
        let searches = await server.asked.filter { $0.contains("/api/v2/movies?") }
        XCTAssertEqual(searches.count, 1, "\(searches)")
        XCTAssertEqual(model.state.movies.groups.count, 10, "14 results, four of them versions of another")
        XCTAssertEqual(model.state.movies.groups[1].label, "2 versions")
        XCTAssertEqual(model.state.label(of: .movies), "Movies (10+)")
        XCTAssertEqual(model.state.channels.map(\.id), ["1"])
        XCTAssertFalse(model.state.isPeopleFirst)
        XCTAssertEqual(model.state.recent, ["harbour", "Glass"], "typing alone is not remembered")

        model.loadMore(series: false)
        model.loadMore(series: false)
        try await wait { !model.state.movies.isLoadingMore }
        XCTAssertFalse(model.state.movies.hasMore)
        XCTAssertEqual(model.state.movies.groups.count, 14)

        var opened: [MediaItem] = []
        model.onOpen = { opened.append($0) }
        model.open(model.state.movies.groups[0])
        XCTAssertEqual(opened.map(\.id), ["m1"])
        XCTAssertEqual(model.state.recent, ["night", "harbour", "Glass"])
        model.open(model.state.movies.groups[1])
        XCTAssertEqual(model.state.versions?.count, 2)
        XCTAssertEqual(model.state.versions?.last?.variantLabel?.contains("Tamil"), true)
        model.pick(try XCTUnwrap(model.state.versions?.last))
        XCTAssertEqual(opened.last?.id, "m3")
        try await Task.sleep(for: .milliseconds(100))
        let saved = await server.saved
        XCTAssertEqual(saved.count, 1, "the same query is saved once")
        XCTAssertTrue(saved.first?.contains(#"["night","harbour","Glass"]"#) == true, "\(saved)")

        model.set(query: "n")
        XCTAssertNil(model.state.searched, "too short: the recent ones are back")
        XCTAssertTrue(model.state.movies.groups.isEmpty)
    }

    func testAPersonLeadsWhenTheQueryNamesOne() async throws {
        let defaults = try makeDefaults()
        let model = SearchModel(api: makeApp(Server(), defaults).portal, defaults: defaults, pause: .zero)
        model.set(filter: .live, remembers: false)
        model.set(filter: .people)
        model.submit("ann")
        try await wait { model.state.searched == "ann" }
        XCTAssertEqual(model.state.featured?.name, "Ann Night")
        XCTAssertTrue(model.state.isPeopleFirst)
        XCTAssertEqual(SearchModel(api: makeApp(Server(), defaults).portal, defaults: defaults).state.filter, .people, "for the next visit")
    }

    func testAServerThatFails() async throws {
        let defaults = try makeDefaults()
        let model = SearchModel(api: makeApp(Server(isDown: true), defaults).portal, defaults: defaults, pause: .zero)
        model.submit("night")
        try await wait { model.state.error != nil }
        XCTAssertEqual(model.state.error, "Search is down")
    }

    func testThePageOnScreen() async throws {
        let defaults = try makeDefaults()
        let page = SearchPage(app: makeApp(Server(), defaults), server: "http://tv.example.com", onOpen: { _ in }, onOpenPerson: { _ in })
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await wait { !page.model.state.recent.isEmpty }
        try keepPicture(of: window, "search-start", in: self)
        page.model.submit("night")
        try await wait { page.model.state.searched == "night" }
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "search-all", in: self)
        page.model.set(filter: .movies)
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "search-movies", in: self)
        page.model.set(filter: .people)
        try await Task.sleep(for: .milliseconds(500))
        try keepPicture(of: window, "search-cast", in: self)
    }
}
