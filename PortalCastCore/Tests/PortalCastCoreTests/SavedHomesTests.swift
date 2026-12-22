import XCTest
@testable import PortalCastCore

final class SavedHomesTests: XCTestCase {
    private var folder = FileManager.default.temporaryDirectory

    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent("homes-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func homes(_ server: String = Sample.server) -> SavedHomes {
        let storage = MemoryStorage(server: server, session: Sample.session())
        return SavedHomes(folder: folder, keeper: SessionKeeper(storage: storage, transport: FakeServer { _ in .json("{}") }, userAgent: "test"))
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
