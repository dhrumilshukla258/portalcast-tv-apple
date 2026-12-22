import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class FetchAheadTests: XCTestCase {
    /// Notes what is asked, and how many at a time.
    private actor Server: HTTPTransport {
        private(set) var asked: [String] = []
        private(set) var most = 0
        private var running = 0

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            asked.append(URLComponents(string: request.url)?.path ?? "")
            running += 1
            most = max(most, running)
            try? await Task.sleep(for: .milliseconds(20))
            running -= 1
            let isSports = request.url.contains("/sports")
            let body = isSports ? #"{"guide":true,"leagues":[],"games":[]}"# : request.url.contains("/epg") ? "{}" : "[]"
            return HTTPResponse(status: 200, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
        }
    }

    private func makeApi(_ server: Server) -> PortalApi { AppEnvironment(storage: CannedServer.Viewer(), transport: server).portal }

    func testOneAfterAnotherAndSportsIsKept() async throws {
        let server = Server()
        let (api, ahead) = (makeApi(server), FetchAhead())
        let before = await api.knownSports()
        XCTAssertNil(before)
        ahead.start(api, after: .milliseconds(10))
        for _ in 0..<300 {
            if await api.knownSports() != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let (asked, most) = (await server.asked, await server.most)
        XCTAssertEqual(asked, ["/api/v2/channels", "/api/v2/groups", "/api/v2/epg/window", "/api/v2/sports"])
        XCTAssertEqual(most, 1)
        let known = await api.knownSports()
        XCTAssertNotNil(known)
    }

    func testNothingOnceTheAppIsLeft() async throws {
        let server = Server()
        let ahead = FetchAhead()
        ahead.start(makeApi(server), after: .milliseconds(100))
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        try await Task.sleep(for: .milliseconds(300))
        let asked = await server.asked
        XCTAssertEqual(asked, [])
    }
}
