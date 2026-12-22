import Foundation
import XCTest
@testable import PortalCastCore

final class ApiTests: XCTestCase {
    func testCallsCarryTokenAndName() async throws {
        let fake = FakeServer { _ in .json(#"{"rows":[],"genreOrder":["Drama"]}"#) }
        let home = try await PortalApi(client: Sample.client(fake)).home(type: "movie")
        XCTAssertEqual(home.genreOrder, ["Drama"])
        let request = await fake.requests[0]
        XCTAssertEqual(request.url, Sample.server + "/api/v2/home?type=movie")
        XCTAssertEqual(request.headers["Authorization"], "Bearer " + Sample.token(endsIn: 3600))
        XCTAssertEqual(request.headers["User-Agent"], "test")
    }

    func testARefusedTokenIsRenewedOnceForAllCallers() async throws {
        let fresh = Sample.token(endsIn: 3600, name: "fresh")
        let fake = FakeServer { request in
            if request.url.hasSuffix("/api/auth/refresh") { return .json(#"{"accessToken":"\#(fresh)","refreshToken":"refresh-1"}"#) }
            guard request.headers["Authorization"] == "Bearer \(fresh)" else { return .json(#"{"error":"Unauthorized"}"#, status: 401) }
            return .json("[]")
        }
        let client = Sample.client(fake)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<6 { group.addTask { try await client.send("GET", "/api/v2/thing\(i)") } }
            try await group.waitForAll()
        }
        let refreshes = await fake.asked("/api/auth/refresh").count
        XCTAssertEqual(refreshes, 1)
        let kept = await client.keeper.state.session?.accessToken
        XCTAssertEqual(kept, fresh)
    }

    func testATokenAboutToEndIsRenewedFirst() async throws {
        let fake = FakeServer { $0.url.contains("refresh") ? .json(#"{"accessToken":"new"}"#) : .json("{}") }
        let client = Sample.client(fake, session: Sample.session(token: Sample.token(endsIn: 299)))
        try await client.send("GET", "/api/v2/expiry")
        let used = await fake.asked("/expiry").map { $0.headers["Authorization"] }
        XCTAssertEqual(used, ["Bearer new"])
        let session = await client.keeper.state.session
        XCTAssertEqual(session?.refreshToken, "refresh-1", "kept when the answer has none")
    }

    func testARefusedRefreshSignsOutAndAnUnreachableServerDoesNot() async throws {
        let fake = FakeServer { _ in .json(#"{"error":"Unauthorized"}"#, status: 401) }
        let client = Sample.client(fake)
        let refused = await apiError { try await client.send("GET", "/api/v2/expiry") }
        XCTAssertEqual(refused, .unauthorized("Unauthorized"))
        var state = await client.keeper.state
        XCTAssertEqual(state, SessionState(server: Sample.server, session: nil), "the server stays")

        let other = FakeServer { request in
            if request.url.contains("refresh") { throw ApiError.network(reason: "timed out") }
            return .json("{}", status: 401)
        }
        let second = Sample.client(other)
        _ = await apiError { try await second.send("GET", "/api/v2/expiry") }
        state = await second.keeper.state
        XCTAssertNotNil(state.session)
    }

    func testErrors() async throws {
        let fake = FakeServer { _ in .json("", status: 302) }
        let client = Sample.client(fake)
        let cold = await apiError { try await client.send("GET", "/api/v2/channels") }
        XCTAssertEqual(cold, .coldCache)
        XCTAssertEqual(cold?.panelMessage, "Your server's library hasn't been synced yet. Ask the admin to refresh it.")

        let body = try Fixture.data("provider-unavailable")
        await fake.set { _ in HTTPResponse(status: 503, body: body) }
        let down = await apiError { try await client.send("GET", "/api/v2/movie-link") }
        XCTAssertEqual(down?.isProviderUnavailable, true)
        XCTAssertEqual(down?.userMessage, "The IPTV provider is not answering right now. Try again in a minute.")

        await fake.set { _ in .json("", status: 500) }
        let broken = await apiError { try await client.send("GET", "/api/v2/movies") }
        XCTAssertEqual(broken?.userMessage, "Server error (500)")

        await fake.set { _ in .json("not json") }
        let odd = await apiError { let _: BrowsePage = try await client.get("/api/v2/discover/browse") }
        XCTAssertEqual(odd, .malformed(Copy.Errors.unreadable))
    }

    func testAnswerVersions() {
        var v = AnswerVersions()
        func pinned(_ path: String, _ query: Query = []) -> String? { v.pinned(query, path: path).first { $0.name == "v" }?.value }
        func answer(_ catalog: String?, _ home: String?, at second: Int) -> HTTPResponse {
            var h = ["Date": "Tue, 22 Dec 2026 10:15:0\(second) GMT"]
            h["X-Catalog-Version"] = catalog
            h["X-Home-Version"] = home
            return HTTPResponse(status: 200, headers: h)
        }
        v.read(answer("c1", "h1", at: 2), path: "/api/user/progress")
        XCTAssertEqual(pinned("/api/v2/discover/browse", [("genre", "Drama")]), "c1")
        XCTAssertEqual(pinned("/api/v2/people/42"), "c1")
        XCTAssertEqual(pinned("/api/v2/home"), "h1")
        XCTAssertEqual(pinned("/api/v2/discover/recommendations"), "h1")
        XCTAssertNil(pinned("/api/user/progress"))
        XCTAssertNil(pinned("/api/v2/movies", [("movieId", "123")]), "a title's own answer holds play links")
        XCTAssertNil(pinned("/api/v2/series", [("episodeId", "7")]))
        XCTAssertEqual(pinned("/api/v2/movies", [("movieId", "0")]), "c1")
        XCTAssertEqual(pinned("/api/v2/discover/facets", [("v", "old")]), "old")
        v.read(answer("c0", "h0", at: 1), path: "/api/v2/home")
        XCTAssertEqual(v.catalog, "c1", "an answer kept from before says nothing")
        v.read(answer(nil, nil, at: 3), path: "/api/v2/health")
        XCTAssertNil(v.catalog)
    }

    func testAnswersAreKeptForTheirViewer() async throws {
        let fake = FakeServer { _ in .json(#"{"rows":[]}"#) }
        let client = Sample.client(fake)
        let api = PortalApi(client: client)
        async let a = api.home(type: nil)
        async let b = api.home(type: nil)
        _ = try await (a, b)
        _ = try await api.home(type: nil)
        var asked = await fake.asked("/home").count
        XCTAssertEqual(asked, 1, "asked at the same time and again: one request")
        await client.keeper.signIn(accessToken: Sample.token(endsIn: 3600), refreshToken: "r2", user: User(id: 2))
        _ = try await api.home(type: nil)
        asked = await fake.asked("/home").count
        XCTAssertEqual(asked, 2, "someone else never sees them")
    }

    func testACardOpensUnderAllWhenItsCategoryIsGone() async throws {
        let file = try Fixture.data("movie-file")
        let fake = FakeServer { request in
            request.url.contains("category=*") ? HTTPResponse(status: 200, body: file) : .json(#"{"data":[]}"#)
        }
        let browse: BrowsePage = try Fixture.read("discover-browse")
        let item = try await PortalApi(client: Sample.client(fake)).open(browse.data[0])
        XCTAssertEqual(item.catalogId, "movie_55")
        XCTAssertEqual(item.categoryId, "*")
        XCTAssertEqual(item.displayTitle, "The Film")
        let urls = await fake.requests.map(\.url)
        XCTAssertEqual(urls, [
            Sample.server + "/api/v2/movies?category=9&pageAtaTime=1&movieId=55",
            Sample.server + "/api/v2/movies?category=*&pageAtaTime=1&movieId=55",
        ])
    }

    func testChannelsComeInTvOrder() async throws {
        let body = try Fixture.data("channels")
        let fake = FakeServer { _ in HTTPResponse(status: 200, body: body) }
        let channels = try await PortalApi(client: Sample.client(fake)).channels()
        XCTAssertEqual(channels.map(\.displayName), ["News One", "World News"])
    }
}

final class PairingTests: XCTestCase {
    private func run(_ polls: [String]) async throws -> (states: [PairingState], client: ApiClient) {
        let code = try Fixture.data("device-code")
        let left = Polls(polls)
        let fake = FakeServer { request in
            if request.url.hasSuffix("/device/code") { return HTTPResponse(status: 200, body: code) }
            return try left.next()
        }
        let client = Sample.client(fake, session: nil)
        var states: [PairingState] = []
        for await state in Pairing(api: AccountApi(client: client), wait: { _ in }).states() { states.append(state) }
        return (states, client)
    }

    private final class Polls: @unchecked Sendable {
        private let lock = NSLock()
        private var left: [String]
        init(_ left: [String]) { self.left = left }
        func next() throws -> HTTPResponse {
            try lock.withLock {
                if left.isEmpty { throw ApiError.network(reason: "asked once too often") }
                return .json(left.removeFirst())
            }
        }
    }

    func testApproved() async throws {
        let yes = String(decoding: try Fixture.data("device-poll-authorized"), as: UTF8.self)
        let (states, client) = try await run([#"{"status":"pending"}"#, yes])
        XCTAssertEqual(states.count, 3)
        XCTAssertEqual(states.first, .loading)
        XCTAssertEqual(states.last, .authorized)
        let session = await client.keeper.state.session
        XCTAssertEqual(session?.accessToken, "access-paired")
        XCTAssertEqual(session?.user.displayName, "Paired")
    }

    func testExpiredAndFailed() async throws {
        let expired = try await run([#"{"status":"expired"}"#]).states
        XCTAssertEqual(expired.last, .expired)
        let odd = try await run([#"{"status":"later"}"#]).states
        XCTAssertEqual(odd.last, .failed("Unexpected reply from the server (later)."))
        let lost = try await run([]).states
        XCTAssertEqual(lost.last, .failed(Copy.Errors.network))
    }

    func testAnotherServerEndsTheSession() async throws {
        let fake = FakeServer { _ in .json("{}", status: 401) }
        let client = Sample.client(fake)
        try await AccountApi(client: client).connect(to: "tv.example.com:3000/")
        let state = await client.keeper.state
        XCTAssertEqual(state, SessionState(server: "http://tv.example.com:3000", session: nil))
        let bad = await apiError { try await AccountApi(client: client).connect(to: " ") }
        XCTAssertEqual(bad, .noServer)
    }
}
