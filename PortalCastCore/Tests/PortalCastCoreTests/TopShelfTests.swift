import XCTest
@testable import PortalCastShelf
@testable import PortalCastCore

final class TopShelfTests: XCTestCase {
    private var folder = FileManager.default.temporaryDirectory
    private var file: TopShelfFile { TopShelfFile(folder: folder.appendingPathComponent("Library/Caches")) }
    private let owner = "1@\(Sample.server)"

    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// The higher `at`, the later it was watched.
    private func row(_ id: String, at: Int64, isSeries: Bool = false, picture: String? = nil) -> ProgressRecord {
        var meta = ProgressMeta()
        meta.mediaId = id
        meta.type = isSeries ? "series" : "movie"
        meta.title = "Title \(id)"
        meta.currentTime = 600
        meta.duration = 2400
        meta.progressPercent = 25
        meta.timestamp = at
        meta.catalogId = (isSeries ? "series_" : "movie_") + id
        meta.screenshotUri = "/poster-\(id).jpg"
        var row = ProgressRecord(mediaId: id, progress: 600, meta: meta)
        row.backdropPath = picture
        return row
    }

    private func shelf(_ rows: [ProgressRecord], hidden: Set<String> = []) -> TopShelf {
        TopShelfRules.shelf(from: rows, hidden: hidden, owner: owner, server: Sample.server)
    }

    // MARK: What is on it

    func testTheNewestFirstWithPictureAndPlace() {
        let made = shelf([
            row("1", at: 1), row("2", at: 3, isSeries: true, picture: "https://image.tmdb.org/t/p/original/b.jpg"), row("3", at: 2),
        ])
        XCTAssertEqual(made.heading, "Continue Watching")
        XCTAssertEqual(made.titles.map(\.address.catalogId), ["series_2", "movie_3", "movie_1"])
        XCTAssertEqual(made.titles[0].name, "Title 2")
        XCTAssertEqual(made.titles[0].picture, "https://image.tmdb.org/t/p/w780/b.jpg")
        XCTAssertEqual(made.titles[1].picture, Sample.server + "/api/images/poster-3.jpg", "the poster without a wide one")
        XCTAssertEqual(made.titles[0].progress, 0.25)
        XCTAssertFalse(made.titles[0].address.plays)
    }

    func testHiddenAndFinishedTitlesAreNotOnItAndItIsShort() {
        var finished = row("2", at: 50)
        finished.completed = true
        let many = (1...20).map { $0 == 2 ? finished : row("\($0)", at: Int64($0)) }
        let made = shelf(many, hidden: ["movie_20"])
        XCTAssertEqual(made.titles.map(\.address.id), (10...19).reversed().map(String.init))
        XCTAssertEqual(made.titles.count, TopShelfRules.limit)
        XCTAssertEqual(shelf([row("a/b?c", at: 1)]).titles, [], "an id that fits in no address")
    }

    // MARK: The file

    func testItIsWrittenOnceAndOnlyForWhoIsSignedIn() async throws {
        let keeper = TopShelfKeeper(file: file)
        let first = shelf([row("1", at: 1)])
        let early = await keeper.keep(first)
        XCTAssertFalse(early, "nobody is signed in")
        _ = await keeper.viewer(owner)
        let written = await keeper.keep(first)
        XCTAssertTrue(written)
        XCTAssertEqual(file.read(), first)
        let again = await keeper.keep(first)
        XCTAssertFalse(again)
        let emptied = await keeper.keep(shelf([]))
        XCTAssertTrue(emptied)
        XCTAssertNil(file.read())
    }

    func testSignOutAndAnotherViewerOrServerEmptyIt() async {
        for next in [nil, "2@\(Sample.server)", "1@http://192.168.1.11:3000"] {
            let keeper = TopShelfKeeper(file: file)
            _ = await keeper.viewer(owner)
            _ = await keeper.keep(shelf([row("1", at: 1)]))
            let same = await keeper.viewer(owner)
            XCTAssertFalse(same)
            XCTAssertNotNil(file.read())
            let emptied = await keeper.viewer(next)
            XCTAssertTrue(emptied)
            XCTAssertNil(file.read())
            let late = await keeper.keep(shelf([row("1", at: 1)]))
            XCTAssertFalse(late, "an answer that came after they left")
            XCTAssertNil(file.read())
        }
    }

    /// The app was closed between the end of the session and the next start.
    func testWhatAnEarlierRunLeftOfSomebodyElseGoes() async {
        file.setViewer(to: owner)
        file.write(shelf([row("1", at: 1)]))
        XCTAssertNotNil(file.read())
        let emptied = await TopShelfKeeper(file: file).viewer(nil)
        XCTAssertTrue(emptied)
        XCTAssertNil(file.read())
    }

    /// As if deleting had failed: the mark alone hides it.
    func testAShelfThatCannotBeTakenAwayIsNotShown() {
        file.setViewer(to: owner)
        file.write(shelf([row("1", at: 1)]))
        for next in [nil, "2@\(Sample.server)"] {
            file.setViewer(to: next)
            XCTAssertNotNil(file.stored(), "it is still there")
            XCTAssertNil(file.read())
        }
        file.setViewer(to: owner)
        XCTAssertNotNil(file.read())
    }

    // MARK: Addresses

    func testAnAddressComesBackAsItWas() throws {
        for id in ["12", "LF12", "a-b_c.d:e=+"] {
            let address = try XCTUnwrap(TitleAddress(kind: .series, id: id))
            XCTAssertEqual(TitleAddress(try XCTUnwrap(address.url)), address)
            let playing = try XCTUnwrap(address.playing)
            XCTAssertTrue(playing.plays)
            XCTAssertEqual(TitleAddress(try XCTUnwrap(playing.url)), playing)
        }
        XCTAssertEqual(TitleAddress(kind: .movie, id: "12")?.url?.absoluteString, "portalcast://open/movie/12")
    }

    func testOnlyKnownAddressesAreTaken() throws {
        let long = String(repeating: "1", count: 129)
        let wrong = [
            "https://open/movie/12", "portalcast://delete/movie/12", "portalcast://open/person/12", "portalcast://open/movie/",
            "portalcast://open/movie", "portalcast://open/movie/12/3", "portalcast://open//movie/12", "portalcast://open/movie/12?x=1",
            "portalcast://open/movie/12#x", "portalcast://me@open/movie/12", "portalcast://open:80/movie/12",
            "portalcast://open/movie/1%2F2", "portalcast://open/movie/%2e%2e", "portalcast:open/movie/12",
            "portalcast://open/movie/\(long)",
        ]
        for text in wrong { XCTAssertNil(TitleAddress(try XCTUnwrap(URL(string: text), text)), text) }
    }

    // MARK: Opening

    func testATitleIsOpenedAsContinueWatchingHasItElseFromTheCatalog() async throws {
        let rows = String(decoding: try JSONEncoder().encode([row("7", at: 1, isSeries: true)]), as: UTF8.self)
        let fake = FakeServer { request in
            if request.url.contains("/api/user/progress") { return .json(rows) }
            if request.url.contains("variants?id=movie_8") { return .json(#"{"variants":[{"id":"movie_8","type":"movie","name":"Eight"}]}"#) }
            if request.url.contains("/variants") { return .json(#"{"variants":[]}"#) }
            if request.url.contains("/api/v2/movies") { return .json(#"{"data":[{"id":"8","name":"1080p"}]}"#) }
            return .json("{}", status: 404)
        }
        let api = PortalApi(client: Sample.client(fake))
        let watched = try await api.title(at: XCTUnwrap(TitleAddress(kind: .series, id: "7")))
        XCTAssertEqual(watched.displayTitle, "Title 7")
        XCTAssertEqual(watched.isSeries, true)
        let other = try await api.title(at: XCTUnwrap(TitleAddress(kind: .movie, id: "8")))
        XCTAssertEqual(other.displayTitle, "Eight")
        // The same number as a movie is another title.
        let gone = try XCTUnwrap(TitleAddress(kind: .movie, id: "7"))
        let error = await apiError { _ = try await api.title(at: gone) }
        XCTAssertEqual(error, .malformed("This title is no longer there."))
    }
}
