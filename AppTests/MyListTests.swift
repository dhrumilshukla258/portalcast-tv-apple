import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class MyListTests: XCTestCase {
    private actor Server: HTTPTransport {
        private(set) var changes: [String] = []
        private let isDown: Bool

        init(isDown: Bool = false) { self.isDown = isDown }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            func has(_ part: String) -> Bool { request.url.contains(part) }
            func json(_ text: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(text.utf8)) }
            func cards(_ name: String, _ count: Int) -> HTTPResponse {
                let all = (1...count).map { n in
                    let poster = DrawnPictures.address(width: 342, height: 513, n + name.count)
                    return #"{"id":"movie_\#(name)\#(n)","type":"movie","name":"\#(name) \#(n)","year":"20\#(10 + n)","rating_best":"8.\#(n % 10)","screenshot_uri":"\#(poster)"}"#
                }
                return json(#"{"data":[\#(all.joined(separator: ","))]}"#)
            }
            if request.method != "GET" {
                changes.append(request.method + " " + request.url.replacingOccurrences(of: "http://tv.example.com", with: ""))
                return isDown ? HTTPResponse(status: 500, body: Data("{}".utf8)) : json("{}")
            }
            if isDown { return HTTPResponse(status: 500, body: Data(#"{"error":"Down"}"#.utf8)) }
            if has("/api/user/list/ids") { return json(#"{"ids":["movie_Saved1"]}"#) }
            if has("/api/user/list") { return cards("Saved", 8) }
            if has("/api/user/watched") { return cards("Seen", 3) }
            if has("/api/user/hidden/cards") { return json(#"{"data":[]}"#) }
            if has("/api/user/hidden") { return json(#"{"ids":["movie_Seen1"]}"#) }
            if has("/api/user/profile") { return json(#"{"id":1,"email":"tv@example.com","preferences":{"favorites":["2"]}}"#) }
            if has("/api/v2/channels") { return json(#"[{"id":"1","name":"News","number":1},{"id":"2","name":"Sport","number":2}]"#) }
            if has("/api/user/progress") {
                return json(#"[{"mediaId":"m1","progress":600,"completed":false,"meta":{"id":"m1","mediaId":"m1","itemId":"m1","type":"movie","title":"Film","duration":6000}}]"#)
            }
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

    func testSectionsAndAStarTakenBack() async throws {
        let server = Server()
        let model = MyListModel(api: makeApp(server).portal)
        model.load()
        try await wait { model.state.hasAnswer }
        XCTAssertEqual(model.state.items?.count, 8)
        model.select(.hidden)
        XCTAssertFalse(model.state.hasAnswer, "never the last section's titles")
        try await wait { model.state.hasAnswer }
        XCTAssertTrue(model.state.isEmpty)
        model.select(.channels)
        try await wait { model.state.hasAnswer }
        XCTAssertEqual(model.state.channels?.map(\.id), ["2"])
        model.unstar(Channel(id: "2"))
        XCTAssertTrue(model.state.isEmpty)
        try await Task.sleep(for: .milliseconds(100))
        let changes = await server.changes
        XCTAssertEqual(changes, ["PUT /api/user/preferences"])
    }

    @MainActor
    private final class Count { var value = 0 }

    func testWhatTheTitleMenuDoes() async throws {
        let server = Server()
        let app = makeApp(server)
        func menu(_ target: TitleMenuTarget) -> TitleMenuModel {
            TitleMenuModel(target, api: app.portal, reporter: app.watched, reading: .zero)
        }
        let told = Count()
        let watching = NotificationCenter.default.addObserver(forName: .titlesChanged, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { told.value += 1 }
        }
        defer { NotificationCenter.default.removeObserver(watching) }

        var item = MediaItem(id: "movie_Saved1", name: "Saved 1")
        item.type = "movie"
        let saved = menu(TitleMenuTarget(item: item))
        XCTAssertEqual(saved.actions, [.watched, .hidden, .cancel], "My List comes once it is known")
        try await wait { saved.isInList != nil }
        XCTAssertEqual(saved.actions.map { saved.label(of: $0) }, ["Remove from My List", "Mark as watched", "Not interested", "Cancel"])
        var isClosed = false
        saved.onClose = { isClosed = true }
        saved.press(.list)
        saved.press(.watched)
        try await wait { isClosed }
        XCTAssertEqual(saved.message, "Removed from My List")
        XCTAssertEqual(told.value, 1)

        item.id = "movie_Seen1"
        let seen = menu(TitleMenuTarget(item: item, isWatched: true))
        try await wait { seen.isHidden }
        XCTAssertEqual(seen.label(of: .watched), "Not watched")
        XCTAssertEqual(seen.label(of: .hidden), "Show on Home again")
        seen.press(.hidden)
        try await wait { told.value == 2 }

        let card = menu(TitleMenuTarget(item: item, continueCard: "m1"))
        XCTAssertTrue(card.actions.contains(.remove))
        card.press(.remove)
        try await wait { told.value == 3 }
        let changes = await server.changes
        XCTAssertEqual(changes, ["DELETE /api/user/list/movie_Saved1", "DELETE /api/user/hidden/movie_Seen1", "DELETE /api/user/progress/m1"])
    }

    func testAMenuThatFailsStays() async throws {
        let app = makeApp(Server(isDown: true))
        let model = TitleMenuModel(
            TitleMenuTarget(item: MediaItem(id: "movie_1", name: "Film")), api: app.portal, reporter: app.watched, reading: .zero
        )
        var isClosed = false
        model.onClose = { isClosed = true }
        model.press(.watched)
        try await wait { model.message != nil && !model.isBusy }
        XCTAssertEqual(model.message, "Couldn't do that. Try again.")
        XCTAssertFalse(isClosed)
    }

    /// Two quick presses up from the second row: at the second one the list still scrolls, and the card of the first row is above
    /// everything Up could lead to.
    func testUpFromACardAboveTheChipsEndsOnThePickedOne() async throws {
        let page = MyListPage(app: makeApp(Server()), server: "http://tv.example.com", onOpen: { _ in }, onHold: { _ in })
        // The titles first: focus goes into the list by itself then, as a card cannot be asked for from outside.
        page.loadViewIfNeeded()
        page.model.load()
        try await wait { page.model.state.hasAnswer }
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await settle(window, within: .seconds(1))
        let list = try XCTUnwrap(page.wayUp?.list as? UICollectionView)
        let system = try XCTUnwrap(UIFocusSystem.focusSystem(for: window))
        /// Waits; when it does not come, says what the focus system thinks.
        func expect(_ what: String, _ isTrue: () -> Bool) async throws {
            for _ in 0..<300 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
            if isTrue() { return }
            let chip = try XCTUnwrap(page.wayUp?.target.first as? PickChip)
            XCTFail("""
                \(what): it never came to that. Focus is on \(String(describing: system.focusedItem)); the window is key: \(window.isKeyWindow); \
                the list is at \(list.contentOffset); "\(chip.title)" can have focus: \(chip.canBecomeFocused), \
                is at \(chip.convert(chip.bounds, to: window)), \(UIFocusDebugger.checkFocusability(for: chip))
                """)
        }
        func cell(_ item: Int) throws -> UICollectionViewCell { try XCTUnwrap(list.cellForItem(at: IndexPath(item: item, section: 0))) }
        XCTAssertEqual(try (0..<8).map { MyListPage.isInTopRow(try cell($0), of: list) }, [true, true, true, true, true, true, false, false])

        if !list.holds(system.focusedItem) {
            system.requestFocusUpdate(to: page)
            system.updateFocusIfNeeded()
        }
        try await expect("focus in the list") { list.holds(system.focusedItem) }
        let card = try XCTUnwrap(system.focusedItem as? UICollectionViewCell, "focus is on \(String(describing: system.focusedItem))")
        XCTAssertTrue(MyListPage.isInTopRow(card, of: list))
        page.upFailed(.left)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(system.focusedItem === card, "only Up leads out")

        list.setContentOffset(CGPoint(x: 0, y: card.frame.maxY - 60), animated: false)
        XCTAssertLessThan(card.convert(card.bounds, to: window).minY, 0, "above the chips, as while the list scrolls")
        XCTAssertTrue(MyListPage.isInTopRow(card, of: list), "wherever it is on screen")
        page.upFailed(.up)
        try await expect("up to the picked chip") { (system.focusedItem as? PickChip)?.isPicked == true }
        try await expect("the list back at its top") { list.contentOffset.y <= 0 }
    }

    func testThePageOnScreen() async throws {
        let page = MyListPage(app: makeApp(Server()), server: "http://tv.example.com", onOpen: { _ in }, onHold: { _ in })
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await wait { page.model.state.hasAnswer }
        try await settle(window, within: .seconds(1))
        try keepPicture(of: window, "my-list")
        page.model.select(.hidden)
        try await Task.sleep(for: .milliseconds(500))
        try keepPicture(of: window, "my-list-empty")
    }
}
