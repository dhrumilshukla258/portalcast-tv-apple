import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class HomeTests: XCTestCase {
    /// Answers by path, and counts how many row fetches run at one time.
    private actor Server: HTTPTransport {
        private var running = 0
        private(set) var most = 0
        private(set) var asked: [String] = []
        private let answers: [String: String]
        private let held: String?
        private var isReleased = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        /// `held`: a path that answers only after `release`.
        init(_ answers: [String: String], held: String? = nil) {
            self.answers = answers
            self.held = held
        }

        func release() {
            isReleased = true
            waiting.forEach { $0.resume() }
            waiting = []
        }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            asked.append(request.url)
            if let held, request.url.contains(held), !isReleased { await withCheckedContinuation { waiting.append($0) } }
            let isGenre = request.url.contains("genre=")
            if isGenre {
                running += 1
                most = max(most, running)
                try? await Task.sleep(for: .milliseconds(20))
                running -= 1
                return HTTPResponse(status: 200, body: Data(HomeTests.browse(request.url, count: 9).utf8))
            }
            guard let body = answers.first(where: { request.url.contains($0.key) })?.value else {
                return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8))
            }
            return HTTPResponse(status: 200, body: Data(body.utf8))
        }
    }

    /// `count` invented titles, other ones for every address.
    nonisolated private static func browse(_ seed: String, count: Int) -> String {
        let genre = seed.components(separatedBy: "genre=").last?.prefix { $0.isLetter } ?? "x"
        let items = (0..<count).map { #"{"id":"movie_\#(genre)\#($0)","type":"movie","name":"\#(genre) \#($0)","year":"2020","rating_best":"7.\#($0)"}"# }
        return #"{"data":[\#(items.joined(separator: ","))],"total_items":\#(count)}"#
    }

    private static let answers = [
        "/api/v2/home": #"{"rows":[{"key":"top","title":"Top picks for you","data":[{"id":"movie_1","type":"movie","name":"The Film","description":"A film about things.","year":"2019","genres_str":"Drama"},{"id":"movie_2","type":"movie","name":"Other Film"}]}],"genreOrder":["Drama"]}"#,
        "/api/v2/discover/browse": #"{"data":[{"id":"movie_1","type":"movie","name":"The Film"},{"id":"series_3","type":"series","name":"The Show"}],"total_items":2}"#,
        "/api/v2/discover/facets": #"{"genres":[{"value":"Action","count":9},{"value":"Drama","count":5},{"value":"Crime","count":3},{"value":"War","count":2}]}"#,
        "/api/user/progress": #"[{"mediaId":"s1","progress":120,"completed":false,"meta":{"id":"e1","mediaId":"s1","type":"series","title":"The Show","currentTime":120,"duration":2400,"progressPercent":5,"timestamp":5,"episodeTitle":"Pilot","series_number":1,"catalogId":"series_3"}}]"#,
        "/api/v2/people": #"{"data":[{"id":1,"name":"Ann One"},{"id":2,"name":"Bob Two"},{"id":3,"name":"Cat Three"},{"id":4,"name":"Dan Four"}],"total":4}"#,
        "/api/user/hidden": #"{"ids":["movie_2"]}"#,
    ]

    private func makeApp(_ server: Server, defaults: UserDefaults = .standard) -> AppEnvironment {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeServer("http://tv.example.com")
        return AppEnvironment(storage: storage, transport: server, defaults: defaults)
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    func testRowsInOrderAndATitleOnce() async throws {
        let server = Server(Self.answers)
        let model = HomeModel(api: makeApp(server).portal, type: nil)
        model.appear()
        try await wait { !model.state.isLoading && !model.state.watching.isEmpty && model.state.people.count == 4 }
        XCTAssertEqual(model.state.rows.map(\.title), ["Top picks for you", "What's new", "Drama", "Action", "Crime", "War"])
        XCTAssertEqual(model.state.rows[1].items.map(\.id), ["series_3"], "the film is in the row above")
        XCTAssertEqual(model.state.watching.map(\.detail), ["S1·Pilot · 38 min left"])
        XCTAssertEqual(model.state.hidden, ["movie_2"])
    }

    func testGenreRowsLoadTwoAtATimeAndOnce() async throws {
        let server = Server(Self.answers)
        let model = HomeModel(api: makeApp(server).portal, type: nil)
        model.appear()
        try await wait { !model.state.isLoading }
        for _ in 0..<2 { model.state.rows.forEach { model.rowCameNear($0.id) } }
        try await wait { model.state.rows.allSatisfy { $0.isLoaded } }
        let (most, asked) = (await server.most, await server.asked)
        XCTAssertEqual(most, 2)
        XCTAssertEqual(asked.filter { $0.contains("genre=") }.count, 4)
        XCTAssertEqual(model.state.rows[2].items.count, 9)
    }

    func testAnOlderServerAndAnUnreachableOne() async throws {
        var older = Self.answers
        older["/api/v2/home"] = nil
        older["/recommendations"] = #"{"data":[{"id":"movie_9","type":"movie","name":"Nine"}],"basedOnTitle":"The Film"}"#
        let model = HomeModel(api: makeApp(Server(older)).portal, type: nil)
        model.appear()
        try await wait { !model.state.isLoading }
        XCTAssertEqual(model.state.rows.first?.title, "Because you watched The Film")

        let broken = HomeModel(api: makeApp(Server([:])).portal, type: "movie")
        broken.appear()
        try await wait { !broken.state.isLoading }
        XCTAssertEqual(broken.state.error, "Not Found")
    }

    /// A second start shows the last Home before the server has said anything, and then the new one.
    func testTheLastHomeIsShownAtOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("homes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        func start(_ server: Server) -> (AppEnvironment, HomeModel) {
            let app = AppEnvironment(storage: CannedServer.Viewer(), transport: server, saved: folder)
            return (app, HomeModel(api: app.portal, type: nil, homes: app.saved))
        }
        let (app, first) = start(Server(Self.answers))
        first.appear()
        try await wait { !first.state.isLoading && !first.state.watching.isEmpty }
        for _ in 0..<300 {
            if let saved = await app.saved?.read(nil), saved.home != nil, !saved.watching.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        let server = Server(Self.answers, held: "/api/v2/home")
        let (again, second) = start(server)
        second.appear()
        try await wait { !second.state.rows.isEmpty }
        XCTAssertTrue(second.state.isLoading, "the new one is still on its way")
        XCTAssertEqual(second.state.rows.map(\.title), ["Top picks for you", "What's new"])
        XCTAssertEqual(second.state.watching, first.state.watching)
        await server.release()
        try await wait { !second.state.isLoading }
        XCTAssertEqual(second.state.rows.count, 6)
        await again.saved?.clear()
        let gone = await again.saved?.read(nil)
        XCTAssertNil(gone)
    }

    /// The server's answers say that the provider is away: a banner, the provider's titles dimmed, the library's not.
    func testIptvOffline() async throws {
        struct Offline: HTTPTransport {
            let server: Server
            let status: String
            func send(_ request: HTTPRequest) async throws -> HTTPResponse {
                var answer = try await server.send(request)
                answer.headers["x-iptv"] = status
                return answer
            }
        }
        defer { IptvOffline.set(false) }
        var answers = Self.picturedAnswers
        answers["/api/v2/home"] = answers["/api/v2/home"]?.replacingOccurrences(of: #""name":"Night Train""#, with: #""is_local":"1","name":"Night Train""#)
        let storage = CannedServer.Viewer()
        let app = AppEnvironment(storage: storage, transport: Offline(server: Server(answers), status: "offline"), defaults: CannedServer.freshDefaults())
        let shell = ShellViewController(app: app, server: "http://tv.example.com")
        let window = try makeWindow(showing: shell)
        defer { window.isHidden = true }
        try await wait { IptvOffline.isOn }
        try await Task.sleep(for: .seconds(1))
        func all<T: UIView>(_ type: T.Type, in view: UIView) -> [T] { view.subviews.flatMap { ($0 as? T).map { [$0] } ?? all(type, in: $0) } }
        XCTAssertEqual(all(PillLabel.self, in: shell.view).filter { $0.text == Copy.iptvOffline && !$0.isHidden }.count, 1)
        let posters = all(PosterCell.self, in: shell.view)
        func alpha(_ name: String) -> CGFloat? { posters.first { $0.label.text == name }?.contentView.alpha }
        XCTAssertEqual(alpha("The Film") ?? 0, 0.35, accuracy: 0.01)
        XCTAssertEqual(alpha("Night Train"), 1)
        try keepPicture(of: window, "iptv-offline")
        IptvOffline.set(false)
        XCTAssertEqual(alpha("The Film"), 1)
    }

    /// Set on one page, taken over by the next one with the genre's other name; Movies knows no channels.
    func testFiltersGoFromPageToPage() async throws {
        let server = Server(Self.answers)
        let (api, shared) = (makeApp(server).portal, SharedFilter())
        let series = HomeModel(api: api, type: "series", shared: shared)
        series.appear()
        series.apply(DiscoverFilter().with(.genre, "War & Politics").with(.channel, "One"))
        XCTAssertEqual(series.state.filtered?.isLoading, true)
        try await wait { series.state.filtered?.isLoading == false }
        XCTAssertEqual(series.state.filtered?.items.count, 9)
        XCTAssertEqual(series.state.filtered?.total, 9)
        XCTAssertEqual(series.state.filtered?.hasMore, false)

        let movies = HomeModel(api: api, type: "movie", shared: shared)
        movies.appear()
        XCTAssertEqual(movies.state.filtered?.filter.genres, ["War"])
        XCTAssertNil(movies.state.filtered?.filter.network)
        movies.clearFilters()
        XCTAssertNil(movies.state.filtered)
        series.appear()
        XCTAssertNil(series.state.filtered, "cleared there, cleared here")
    }

    func testFiltersOnScreen() async throws {
        let app = makeApp(Server(Self.picturedAnswers))
        app.filters.set(DiscoverFilter(genres: ["Drama"]))
        let page = HomeViewController(app: app, server: nil, tab: .discover) { _ in }
        var window = try makeWindow(showing: page)
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "filtered")
        window.isHidden = true

        let state = FiltersState()
        state.facets.genres = [FacetValue(value: "Drama", count: 1200)]
        state.facets.languages = [FacetValue(value: "hi", count: 40)]
        state.filter = DiscoverFilter(genres: ["Drama"])
        window = try makeWindow(showing: FiltersPanel.controller(state: state, type: nil, onApply: { _ in }, onSource: { _ in }, onClose: {}))
        try await settle(window, within: .seconds(1))
        try keepPicture(of: window, "filters")
        window.isHidden = true
    }

    func testACardThatCannotBeOpenedSaysWhy() async throws {
        let opener = TitleOpener(api: makeApp(Server(Self.answers)).portal)
        var opened: [MediaItem] = []
        opener.onOpen = { opened.append($0) }
        var item = MediaItem(id: "movie_1", name: "The Film")
        item.type = "movie"
        opener.open(item)
        XCTAssertTrue(opener.state.isOpening)
        try await wait { !opener.state.isOpening }
        XCTAssertEqual(opener.state.error, "Couldn't open \"The Film\": Not Found")
        XCTAssertTrue(opened.isEmpty)
    }

    /// The server's rows can be there before Continue Watching, which then goes in above them:
    /// Home still starts at its first row.
    func testContinueWatchingIsFirstAlsoWhenItComesLast() async throws {
        let server = Server(Self.answers, held: "/api/user/progress")
        let app = makeApp(server)
        let page = HomeViewController(app: app, server: nil, tab: .discover) { _ in }
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        func rowInUse() -> String? { (page.preferredFocusEnvironments.first as? RowView)?.content.id }
        try await wait { rowInUse() == "home:top" }
        await server.release()
        try await wait { rowInUse() == "watching" }
    }

    /// Titles as they are on a real server: pictures, ratings, long names.
    private static var picturedAnswers: [String: String] {
        let names = ["The Film", "A Film With a Name Too Long for Its Card", "Night Train", "Harbour", "Seven Winters of the North", "Glass", "Atlas", "The Return"]
        let titles = names.enumerated().map { i, name in
            #"{"id":"movie_\#(i + 10)","type":"movie","name":"\#(name)","network":"Channel \#(i + 1)",\#(i == 0 ? #""network_logo":"\#(DrawnPictures.address(width: 240, height: 96, 3))","# : "")"year":"20\#(i + 10)","genres_str":"Drama, Mystery","rating_best":"\#(9 - i).\#(i)","screenshot_uri":"\#(DrawnPictures.address(width: 342, height: 513, i))","backdrop_path":"\#(DrawnPictures.address(width: 1280, height: 720, i))","description":"Two people look for a third one and find a town that nobody has left in forty years. Then the first snow falls, the road closes, and the town turns out to have been waiting for them all along."}"#
        }.joined(separator: ",")
        var answers = Self.answers
        answers["/api/v2/home"] = #"{"rows":[{"key":"top","title":"Top picks for you","data":[\#(titles)]}],"genreOrder":["Drama"]}"#
        answers["/api/user/progress"] = #"[{"mediaId":"s1","progress":1200,"completed":false,"meta":{"id":"e1","mediaId":"s1","type":"series","title":"The Show","currentTime":1200,"duration":2400,"progressPercent":50,"timestamp":5,"episodeTitle":"Pilot","series_number":1,"catalogId":"series_3","screenshot_uri":"\#(DrawnPictures.address(width: 780, height: 439, 5))"}}]"#
        return answers
    }

    /// The whole page on screen: rows are there, focus starts on Home's tab, a chip narrows.
    func testThePageOnScreen() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test-\(UUID().uuidString)"))
        let shell = ShellViewController(app: makeApp(Server(Self.picturedAnswers), defaults: defaults), server: "http://tv.example.com")
        let window = try makeWindow(showing: UINavigationController(rootViewController: shell))
        defer { window.isHidden = true }
        (window.rootViewController as? UINavigationController)?.isNavigationBarHidden = true
        try await Task.sleep(for: .seconds(1))
        let focused = UIFocusSystem.focusSystem(for: window)?.focusedItem
        XCTAssertEqual((focused as? TabButton)?.accessibilityLabel, "Home")
        try keepPicture(of: window, "home")
        shell.select(.movies)
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "movies")
        XCTAssertEqual(defaults.string(forKey: "lastTab"), "movies")
    }

    /// The same page in the themes with a layout of their own: the same rows, nothing cut or over another.
    func testThePageInTheOtherThemes() async throws {
        defer { Theme.current.use(.classic) }
        for theme in [ThemeId.minimal, .console] {
            Theme.current.use(theme)
            let app = makeApp(Server(Self.picturedAnswers), defaults: CannedServer.freshDefaults())
            let navigation = UINavigationController(rootViewController: ShellViewController(app: app, server: "http://tv.example.com"))
            navigation.isNavigationBarHidden = true
            let window = try makeWindow(showing: navigation)
            defer { window.isHidden = true }
            func cards(_ view: UIView) -> [String] { ((view as? UICollectionViewCell)?.accessibilityLabel).map { [$0] } ?? view.subviews.flatMap(cards) }
            try await wait { cards(window).contains { $0.hasPrefix("The Show") } && cards(window).contains { $0.hasPrefix("The Film") } }
            try await settle(window, within: .seconds(3))
            try keepPicture(of: window, "home-\(theme.rawValue)")
        }
    }
}
