import PortalCastCore
import PortalCastShelf
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class TopShelfTests: XCTestCase {
    private struct Viewer: SessionStorage {
        var isSignedIn = true
        func readServer() -> String? { "http://tv.example.com" }
        func writeServer(_ server: String?) {}
        func readSession() -> Session? {
            guard isSignedIn else { return nil }
            return Session(accessToken: "a", refreshToken: "r", refreshIssuedAt: Date(), user: User(id: 1, email: "tv@example.com"))
        }
        func writeSession(_ session: Session?) {}
    }

    private struct Server: HTTPTransport {
        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            let answers = [
                "/api/user/progress": #"[{"mediaId":"m1","progress":600,"completed":false,"meta":{"mediaId":"m1","type":"movie","title":"The Film","currentTime":600,"duration":3600,"progressPercent":16,"timestamp":2,"catalogId":"movie_m1"}},{"mediaId":"m2","progress":600,"completed":false,"meta":{"mediaId":"m2","type":"movie","title":"Not This","currentTime":600,"duration":3600,"timestamp":1,"catalogId":"movie_m2"}}]"#,
                "/api/user/hidden": #"{"ids":["movie_m2"]}"#,
                "/discover/variants": #"{"variants":[]}"#,
                "/api/v2/movies?": #"{"data":[{"id":"f1","name":"1080p"}]}"#,
            ]
            guard let body = answers.first(where: { request.url.contains($0.key) })?.value else {
                return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8))
            }
            return HTTPResponse(status: 200, body: Data(body.utf8))
        }
    }

    private func makeApp(isSignedIn: Bool = true, topShelf: TopShelfFile? = nil) throws -> AppEnvironment {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test-\(UUID().uuidString)"))
        return AppEnvironment(storage: Viewer(isSignedIn: isSignedIn), transport: Server(), defaults: defaults, topShelf: topShelf)
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    private func navigation(of root: RootViewController) -> UINavigationController? {
        root.children.lazy.compactMap { $0 as? UINavigationController }.first
    }

    func testAPressedTitleOpensAlsoAtAStartAndInPlaceOfWhatIsOpen() async throws {
        let root = RootViewController(app: try makeApp())
        let film = try XCTUnwrap(TitleAddress(kind: .movie, id: "m1"))
        root.open(film) // before anything is on screen, as at a start
        let window = try makeWindow(showing: root)
        defer { window.isHidden = true }
        try await wait { self.navigation(of: root)?.topViewController is MovieViewController }
        let first = navigation(of: root)?.topViewController
        root.open(film)
        try await wait {
            let top = self.navigation(of: root)?.topViewController
            return top is MovieViewController && top !== first
        }
        XCTAssertEqual(navigation(of: root)?.viewControllers.count, 2, "Home is right under it")
        root.open(try XCTUnwrap(TitleAddress(kind: .movie, id: "gone")))
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(navigation(of: root)?.topViewController is ShellViewController)
    }

    func testSignedOutAPressLeadsToSigningInAndNoFurther() async throws {
        let root = RootViewController(app: try makeApp(isSignedIn: false))
        root.open(try XCTUnwrap(TitleAddress(kind: .movie, id: "m1")))
        root.loadViewIfNeeded()
        try await wait { root.part == .signIn }
        XCTAssertNotNil(root.signIn)
        XCTAssertNil(navigation(of: root))
    }

    func testTheShelfIsWrittenAndEmptiedAtSignOut() async throws {
        // Handed in: a build without a signature may have no shared container.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-\(UUID().uuidString)")
        let file = TopShelfFile(folder: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = try makeApp(topShelf: file)
        app.sessionChanged(await app.keeper.state)
        app.topShelf?.refresh()
        try await wait { file.read() != nil }
        XCTAssertEqual(file.read()?.titles.map(\.name), ["The Film"], "not the hidden one")
        await app.signOut()
        XCTAssertNil(file.read())
    }
}
