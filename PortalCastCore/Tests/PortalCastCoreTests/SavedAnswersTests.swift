import XCTest
@testable import PortalCastCore

final class SavedAnswersTests: XCTestCase {
    private var folder = FileManager.default.temporaryDirectory

    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent("homes-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func homes(_ server: String = Sample.server) -> SavedAnswers {
        let storage = MemoryStorage(server: server, session: Sample.session())
        return SavedAnswers(folder: folder, keeper: SessionKeeper(storage: storage, transport: FakeServer { _ in .json("{}") }, userAgent: "test"))
    }

    func testWhatIsSavedComesBackAndOnlyToItsViewer() async throws {
        var film = MediaItem(id: "movie_1", name: "Film")
        film.isSeries = false
        film.year = "2019"
        let home = HomeAnswer(rows: [.init(key: "top", title: "Top", data: [film])], genreOrder: ["Drama"])
        await homes().change(nil) { $0.home = home }
        await homes().change(nil) { $0.watching = [ProgressRecord(mediaId: "m1", progress: 60)] }
        let read = await homes().read(nil)
        XCTAssertEqual(read?.home, home, "kept when only the other part changed")
        XCTAssertEqual(read?.watching.map(\.mediaId), ["m1"])
        let movies = await homes().read("movie")
        XCTAssertNil(movies)
        let other = await homes("http://192.168.1.11:3000").read(nil)
        XCTAssertNil(other)
    }

    /// Sports after a restart: the last answer is there before the server has said anything. One that is still loading is
    /// not kept, and another server's is not shown.
    func testSportsOutlivesTheApp() async throws {
        func start(_ answer: String, server: String = Sample.server) async -> PortalApi {
            let fake = FakeServer { _ in .json(answer) }
            let client = Sample.client(fake, server: server)
            let keeper = await client.keeper
            return PortalApi(client: client, saved: SavedAnswers(folder: folder, keeper: keeper))
        }
        let first = await start(#"{"guide":true,"leagues":[],"games":[{"id":"g1","title":"Game 1","channels":[{"channelId":"7"}]}]}"#)
        let nothing = await first.knownSports()
        XCTAssertNil(nothing)
        let asked = try await first.sports()

        let second = await start(#"{"loading":true,"games":[]}"#)
        let known = await second.knownSports()
        XCTAssertEqual(known, asked)
        XCTAssertEqual(known?.games.first?.channels, ["7"])
        _ = try await second.sports()
        let still = await second.knownSports()
        XCTAssertEqual(still, asked, "an answer that is still loading takes nothing away")

        let other = await start("{}", server: "http://192.168.1.11:3000").knownSports()
        XCTAssertNil(other)
    }

    func testAnAnswerTooLargeOrOfAnotherViewerIsNotKept() async {
        let store = homes()
        await store.keep(Data(count: SavedAnswers.maxBytes + 1), as: "sports", owner: "1@\(Sample.server)")
        await store.keep(Data("{}".utf8), as: "sports", owner: "2@\(Sample.server)")
        let none = await store.body("sports")
        XCTAssertNil(none)
        await store.keep(Data("{}".utf8), as: "sports", owner: "1@\(Sample.server)")
        let kept = await store.body("sports")
        XCTAssertEqual(kept, Data("{}".utf8))
    }

    func testABrokenFileIsNotUsedAndTheSameIsNotWrittenAgain() async throws {
        await homes().change(nil) { $0.home = HomeAnswer() }
        let file = folder.appendingPathComponent("home-all.json")
        let old = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
        await homes().change(nil) { $0.home = HomeAnswer() }
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date, old)
        try Data("{".utf8).write(to: file)
        let broken = await homes().read(nil)
        XCTAssertNil(broken)
        await homes().clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
