import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class CatalogTests: XCTestCase {
    private actor Server: HTTPTransport {
        private(set) var asked: [String] = []

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            asked.append(request.url)
            func has(_ part: String) -> Bool { request.url.contains(part) }
            if has("-groups") {
                let groups = (1...20).map { #"{"id":"\#($0)","title":"Category \#($0)"}"# }
                let text = #"{"data":[{"id":"*","title":"All"},{"id":"local","title":"My Library"},\#(groups.joined(separator: ","))]}"#
                return HTTPResponse(status: 200, body: Data(text.utf8))
            }
            let from = has("page=2") ? 15 : 1
            let titles = (from..<(from == 1 ? 15 : 21)).map { n in
                #"{"id":"\#(n)","name":"Title \#(n)\#(n % 3 == 0 ? " with a name too long for one line" : "")","year":"2020","screenshot_uri":"\#(DrawnPictures.address(width: 342, height: 513, n))"}"#
            }
            return HTTPResponse(status: 200, body: Data(#"{"data":[\#(titles.joined(separator: ","))],"total_items":20}"#.utf8))
        }
    }

    private func makeModel(_ server: Server, _ place: CatalogPlace) -> CatalogModel {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeServer("http://tv.example.com")
        return CatalogModel(api: AppEnvironment(storage: storage, transport: server).portal, place: place)
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    func testCategoriesPagesAndOrder() async throws {
        let server = Server()
        let model = makeModel(server, CatalogPlace(shelf: .movies, isLibrary: false))
        try await wait { model.state.list.hasLoaded }
        XCTAssertEqual(model.state.groups.count, 21, "without My library")
        XCTAssertEqual(model.state.list.items.count, 14)
        model.loadMore()
        model.loadMore()
        try await wait { !model.state.isLoading }
        XCTAssertEqual(model.state.list.items.count, 20)
        XCTAssertTrue(model.state.list.isAtEnd)
        model.select("3")
        try await wait { model.state.list.hasLoaded }
        model.toggleSort()
        try await wait { model.state.list.hasLoaded }
        let asked = await server.asked.filter { !$0.contains("-groups") }.map { URLComponents(string: $0)?.queryItems ?? [] }
        func values(_ name: String) -> [String] { asked.map { items in items.first { $0.name == name }?.value ?? "" } }
        XCTAssertEqual(values("category"), ["*", "*", "3", "3"])
        XCTAssertEqual(values("page"), ["1", "2", "1", "1"])
        XCTAssertEqual(values("sort"), ["latest", "latest", "latest", "alphabetic"])
    }

    func testThePageOnScreen() async throws {
        let model = makeModel(Server(), CatalogPlace(shelf: .series, isLibrary: false))
        let page = CatalogPage(model: model, server: "http://tv.example.com", onOpen: { _ in }, onLeave: {})
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await wait { model.state.list.hasLoaded }
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "categories", in: self)
        // In a category the list of them makes room: what the page does when a title gets the focus.
        page.setSide(shown: false)
        try await Task.sleep(for: .milliseconds(600))
        func posters(in view: UIView) -> [PosterCell] { view.isHidden ? [] : (view as? PosterCell).map { [$0] } ?? view.subviews.flatMap(posters) }
        func place(_ cell: PosterCell) -> CGPoint { cell.convert(cell.bounds.origin, to: window) }
        let first = try XCTUnwrap(posters(in: window).min { (place($0).y, place($0).x) < (place($1).y, place($1).x) })
        XCTAssertEqual(place(first).x, Layout.points(Design.sidePadding), accuracy: 1)
        try keepPicture(of: window, "categories-open", in: self)
    }
}
