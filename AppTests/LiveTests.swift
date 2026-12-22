import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class LiveTests: XCTestCase {
    /// As many channels as asked for, in five groups, each with a guide of four programmes.
    private actor Server: HTTPTransport {
        private var channels: Data
        private var hasGroups = true
        private var hasAccount = true
        private let guide: Data
        private let savesPreferences: Bool
        private(set) var saved: [String] = []

        init(channels count: Int, savesPreferences: Bool = true) {
            let now = Int(Date().timeIntervalSince1970)
            let list = (1...count).map { n in
                let logo = n % 4 == 0 ? "" : #","logo":"\#(DrawnPictures.address(width: 120, height: 80, n))""#
                return #"{"id":"c\#(n)","name":"Channel \#(n) World Service","number":\#(n),"tv_genre_id":"g\#(n % 5)","cmd":"/live.m3u8?t=\#(n)"\#(logo)}"#
            }
            channels = Data("[\(list.joined(separator: ","))]".utf8)
            let shows = (1...count).filter { $0 % 7 != 0 }.map { n in
                let programmes = (0..<4).map { i in
                    #"{"start_timestamp":"\#(now - 1200 + i * 1800)","stop_timestamp":"\#(now + 600 + i * 1800)","name":"Programme \#(i) of \#(n)","descr":"A text nobody reads here."}"#
                }
                return #""c\#(n)":[\#(programmes.joined(separator: ","))]"#
            }
            guide = Data(#"{"timestamp":"\#(now)","data":{\#(shows.joined(separator: ","))}}"#.utf8)
            self.savesPreferences = savesPreferences
        }

        /// Started again: other addresses. What it cannot answer yet fails.
        func restart(hasGroups: Bool, hasAccount: Bool) {
            channels = Data(String(decoding: channels, as: UTF8.self).replacingOccurrences(of: "m3u8?t=", with: "m3u8?t=new").utf8)
            (self.hasGroups, self.hasAccount) = (hasGroups, hasAccount)
        }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            func has(_ part: String) -> Bool { request.url.contains(part) }
            func json(_ text: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(text.utf8)) }
            if request.method == "PUT", let body = request.body {
                saved.append(String(decoding: body, as: UTF8.self))
                guard savesPreferences else { return HTTPResponse(status: 500, body: Data(#"{"error":"Disk full"}"#.utf8)) }
                return json(#"{"success":true}"#)
            }
            if has("/api/v2/channels") { return HTTPResponse(status: 200, body: channels) }
            if has("/api/v2/epg/window") { return HTTPResponse(status: 200, headers: ["Content-Type": "application/json"], body: guide) }
            if (has("/api/v2/groups") && !hasGroups) || (has("/api/user/profile") && !hasAccount) { return HTTPResponse(status: 503) }
            if has("/api/v2/groups") { return json("[" + (0..<5).map { #"{"id":"g\#($0)","title":"Group \#($0)"}"# }.joined(separator: ",") + "]") }
            if has("/api/v2/provider-key") { return json(#"{"providerKey":"p1"}"#) }
            if has("/api/user/profile") {
                return json(#"{"id":1,"email":"tv@example.com","preferences":{"favorites":["c3","c8"],"recentChannels":["c9","c2"],"lastSelectedTvChannel":{"p1":"c12"}}}"#)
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
        for _ in 0..<1_000 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    func testGroupsFavouritesAndRecent() async throws {
        let server = Server(channels: 20)
        let model = LiveModel(api: makeApp(server).portal)
        model.load()
        try await wait { !model.state.isLoading && !model.guide.isEmpty }
        XCTAssertEqual(model.state.groups.prefix(4).map(\.displayTitle), ["Recent", "Favourites", "All", "Group 0"])
        XCTAssertEqual(model.visible.count, 20)
        XCTAssertEqual(model.lastFocused, "c12", "the account's last channel")
        model.select(group: "g1")
        XCTAssertEqual(model.visible.map(\.id), ["c1", "c6", "c11", "c16"])
        model.select(group: ChannelGroup.recentId)
        XCTAssertEqual(model.visible.map(\.id), ["c9", "c2"])
        guard case .live(let channel, let list) = model.play(model.visible[1]) else { return XCTFail("no channel") }
        XCTAssertEqual(channel.id, "c2")
        XCTAssertEqual(list.map(\.id), ["c9", "c2"])
        try await wait { model.visible.map(\.id) == ["c2", "c9"] }
        let saved = await server.saved
        XCTAssertTrue(saved.last?.contains(#""lastSelectedTvGroup":{"p1":"g2"}"#) == true, "\(saved)")

        model.select(group: ChannelGroup.favouritesId)
        model.toggleFavourite(model.visible[0])
        XCTAssertEqual(model.visible.map(\.id), ["c8"], "at once")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(model.visible.map(\.id), ["c8"])
    }

    func testTheNewListIsTakenOverWhenThePageShowsAgain() async throws {
        let server = Server(channels: 20)
        let api = makeApp(server).portal
        let model = LiveModel(api: api)
        model.load()
        try await wait { !model.state.isLoading }
        XCTAssertEqual(model.visible[0].cmd, "/live.m3u8?t=1")
        let version = model.state.listVersion
        await server.restart(hasGroups: false, hasAccount: false)
        _ = try await api.channels(fresh: true)
        _ = try? await api.groups(fresh: true)
        _ = try? await api.preferences(fresh: true)
        model.refresh()
        try await wait { model.visible[0].cmd == "/live.m3u8?t=new1" }
        XCTAssertEqual(model.state.listVersion, version, "nothing is drawn again for other addresses")
        XCTAssertEqual(model.state.groups.count, 8, "what cannot be read stays")
        XCTAssertEqual(model.state.favourites, ["c3", "c8"])
    }

    func testGroupsThatCouldNotBeReadComeWhenThePageShowsAgain() async throws {
        let server = Server(channels: 20)
        await server.restart(hasGroups: false, hasAccount: true)
        let model = LiveModel(api: makeApp(server).portal)
        model.load()
        try await wait { !model.state.isLoading }
        XCTAssertEqual(model.state.groups.count, 3)
        await server.restart(hasGroups: true, hasAccount: true)
        model.refresh()
        try await wait { model.state.groups.count == 8 }
    }

    func testAFavouriteThatIsNotSavedGoesBack() async throws {
        let model = LiveModel(api: makeApp(Server(channels: 20, savesPreferences: false)).portal)
        model.load()
        try await wait { !model.state.isLoading }
        model.toggleFavourite(model.visible[0])
        XCTAssertTrue(model.state.favourites.contains("c1"))
        try await wait { model.state.notice != nil }
        XCTAssertEqual(model.state.favourites, ["c3", "c8"])
        XCTAssertEqual(model.state.notice, "Couldn't update favourites: Disk full")
    }

    func testTwoStarsInARowBothStay() async throws {
        let model = LiveModel(api: makeApp(Server(channels: 20)).portal)
        model.load()
        try await wait { !model.state.isLoading }
        model.toggleFavourite(model.visible[0])
        model.toggleFavourite(model.visible[1])
        XCTAssertEqual(model.state.favourites, ["c1", "c2", "c3", "c8"])
        // The first answer, which has only the first star, takes nothing back.
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(10))
            XCTAssertTrue(model.state.favourites.isSuperset(of: ["c2"]))
        }
    }

    /// 10,000 channels: how long they take to come, how many cells are made, and what one step of
    /// the list costs. 60 frames a second leave 16.7 ms for everything.
    func testTenThousandChannelsScroll() async throws {
        let app = makeApp(Server(channels: 10_000))
        let before = Measures.megabytes
        let page = LivePage(app: app, server: "http://tv.example.com")
        let clock = ContinuousClock()
        let start = clock.now
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await wait { page.model.visible.count == 10_000 && !page.model.guide.isEmpty }
        let loaded = clock.now - start
        page.list.layoutIfNeeded()
        try await Task.sleep(for: .seconds(1))
        let open = Measures.megabytes
        print("MEASURED Live TV, 10,000 channels with guide: open after \(loaded), \(open) MB, of them \(((open - before) * 10).rounded() / 10) MB for it")
        try keepPicture(of: window, "live", in: self)

        var cells = Set<ObjectIdentifier>()
        var steps: [Duration] = []
        let row = ChannelCell.height + Layout.points(6)
        func step(to y: CGFloat) {
            let began = clock.now
            page.list.contentOffset = CGPoint(x: 0, y: y)
            page.list.layoutIfNeeded()
            CATransaction.flush()
            steps.append(clock.now - began)
            page.list.visibleCells.forEach { cells.insert(ObjectIdentifier($0)) }
        }
        // Row by row as the remote does it, then in large jumps to the end.
        for i in 0..<300 {
            step(to: CGFloat(i) * row)
            if i % 30 == 0 { try await Task.sleep(for: .milliseconds(5)) }
        }
        let slow = steps.sorted()
        steps = []
        for i in 1...100 { step(to: CGFloat(i) * 97 * row) }
        let jumps = steps.sorted()
        let mean = slow.reduce(.zero, +) / slow.count
        print("Live TV, 10,000 channels: loaded \(loaded); a row: mean \(mean), 95 % \(slow[slow.count * 95 / 100]), worst \(slow[slow.count - 1])")
        print("  a jump of 97 rows: median \(jumps[50]), worst \(jumps[99]); cells made: \(cells.count), on screen \(page.list.visibleCells.count)")
        XCTAssertLessThan(cells.count, 40, "cells are used again")
        XCTAssertLessThan(page.list.visibleCells.count, 15)
        XCTAssertLessThan(mean, .milliseconds(8))
        XCTAssertLessThan(jumps[50], .milliseconds(16))
        page.list.layoutIfNeeded()
        try keepPicture(of: window, "live-far-down", in: self)
    }
}
