import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class PeopleTests: XCTestCase {
    private actor Server: HTTPTransport {
        private(set) var asked: [String] = []
        private let isOld: Bool

        init(isOld: Bool = false) { self.isOld = isOld }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            asked.append(request.url)
            func has(_ part: String) -> Bool { request.url.contains(part) }
            func json(_ text: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(text.utf8)) }
            if isOld { return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8)) }
            if has("/api/v2/people/7") {
                let bio = String(repeating: "They grew up by the sea and were on stage at nine. ", count: 20)
                let titles = (1...9).map { n in
                    let poster = DrawnPictures.address(width: 342, height: 513, n)
                    let roles = n == 1 ? #"[{"kind":"actor","role":"The Hero"},{"kind":"director"}]"# : #"[{"kind":"actor","role":"Guest \#(n)"}]"#
                    return #"{"id":"movie_\#(n)","type":"movie","name":"Film \#(n)","year":"20\#(10 + n)","screenshot_uri":"\#(poster)","roles":\#(roles)}"#
                }
                return json(#"{"person":{"id":7,"name":"Ann One","knownFor":"Acting","birthday":"1970-01-01","placeOfBirth":"Leeds","biography":"\#(bio)"},"credits":[\#(titles.joined(separator: ","))]}"#)
            }
            if has("/api/v2/people?") {
                let from = has("page=2") ? 60 : 0
                let people = (from + 1...(from == 0 ? 60 : 75)).map { n in
                    let photo = DrawnPictures.address(width: 342, height: 513, n)
                    return #"{"id":\#(n),"name":"Person \#(n)","knownFor":"Actor","titles":\#(200 - n),"photo":"\#(photo)"}"#
                }
                return json(#"{"data":[\#(people.joined(separator: ","))],"total":75,"counts":{"actor":50,"director":25,"writer":0}}"#)
            }
            return HTTPResponse(status: 404, body: Data("{}".utf8))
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

    func testPeopleComeInPagesAndByRole() async throws {
        let server = Server()
        let model = CastModel(api: makeApp(server).portal, kind: "series")
        try await wait { !model.state.isLoading }
        XCTAssertEqual(model.state.people.count, 60)
        XCTAssertEqual(PeopleRole.shown(model.state.counts), [.all, .actor, .director])
        model.nearsTheEnd()
        model.nearsTheEnd()
        try await wait { !model.state.isLoading }
        XCTAssertEqual(model.state.people.count, 75)
        model.nearsTheEnd()
        XCTAssertFalse(model.state.isLoading, "that was all")
        model.select(.director)
        XCTAssertTrue(model.state.people.isEmpty)
        try await wait { !model.state.isLoading }
        let asked = await server.asked.map { $0.replacingOccurrences(of: "http://tv.example.com", with: "") }
        XCTAssertEqual(asked, [
            "/api/v2/people?role=all&page=1&kind=series", "/api/v2/people?role=all&page=2&kind=series",
            "/api/v2/people?role=director&page=1&kind=series",
        ])
    }

    func testAnOlderServerSaysSo() async throws {
        let model = CastModel(api: makeApp(Server(isOld: true)).portal, kind: nil)
        try await wait { !model.state.isLoading }
        XCTAssertEqual(model.state.error, "This server has no Cast page yet. Update the PortalCast server to get it.")
    }

    func testThePagesOnScreen() async throws {
        let app = makeApp(Server())
        let cast = CastPage(app: app, server: "http://tv.example.com", kind: nil, onOpen: { _ in })
        var window = try makeWindow(showing: cast)
        try await wait { !cast.model.state.people.isEmpty }
        try await Task.sleep(for: .seconds(1))
        // Our own distance from the edges, and not the screen's safe area on top of it.
        func frames(in view: UIView) -> [CGRect] {
            if let cell = view as? PosterCell { return [cell.convert(cell.bounds, to: window)] }
            return view.subviews.flatMap(frames)
        }
        let cards = frames(in: cast.view)
        XCTAssertEqual(cards.map(\.minX).min() ?? 0, Layout.points(56), accuracy: 1)
        XCTAssertEqual(cards.map(\.maxX).max() ?? 0, 1920 - Layout.points(40), accuracy: Layout.points(4))
        try keepPicture(of: window, "cast", in: self)
        window.isHidden = true
        window = try makeWindow(showing: PersonViewController(id: 7, app: app, server: "http://tv.example.com", onOpen: { _ in }))
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "person", in: self)
        window.isHidden = true
    }
}
