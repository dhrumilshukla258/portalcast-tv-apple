import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class MovieTests: XCTestCase {
    private struct Server: HTTPTransport {
        var answers: [String: String]

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            guard let body = answers.first(where: { request.url.contains($0.key) })?.value else {
                return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8))
            }
            return HTTPResponse(status: 200, body: Data(body.utf8))
        }
    }

    private static let answers = [
        "/api/v2/movies?": #"{"data":[{"id":"f1","name":"1080p","description":"A film about things.","director":"C Director","container_extension":"mp4"}]}"#,
        "/api/user/progress": #"[{"mediaId":"m1","progress":754,"completed":false,"meta":{}}]"#,
        "/discover/details": #"{"tagline":"It begins.","ageRating":"PG-13","studios":"One Pictures, Two Films, Three","cast":[{"id":7,"name":"Ann One","role":"The Hero"}],"directors":[{"id":8,"name":"C Director"}]}"#,
        "/discover/similar": #"{"data":[{"id":"movie_2","type":"movie","name":"Other Film"},{"id":"movie_m1","type":"movie","name":"The Film"}]}"#,
        "/api/user/list/ids": #"{"ids":[]}"#,
    ]

    private func makeApp(_ answers: [String: String]) -> AppEnvironment {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeServer("http://tv.example.com")
        return AppEnvironment(storage: storage, transport: Server(answers: answers))
    }

    private var item: MediaItem {
        var item = MediaItem(id: "m1", name: "The Film")
        item.type = "movie"
        item.categoryId = "9"
        return item
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    func testThePageAndPlaying() async throws {
        let model = MovieModel(item: item, api: makeApp(Self.answers).portal)
        var played: [(PlaybackSession, Int64?)] = []
        model.onPlay = { played.append(($0, $1)) }
        model.appear()
        try await wait { model.isProgressKnown && model.extras.isInList != nil && !model.extras.similar.isEmpty && model.item.overview != nil }
        XCTAssertEqual(model.resumeMs, 754_000)
        XCTAssertEqual(model.item.displayTitle, "The Film", "never the file's name")
        XCTAssertEqual(model.extras.similar.map(\.id), ["movie_2"], "not the film itself")
        model.play(fromStart: false)
        model.play(fromStart: true)
        try await wait { !played.isEmpty && !model.isStarting }
        XCTAssertEqual(played.count, 1, "one press at a time")
        XCTAssertEqual(played[0].1, 754_000)
        guard case .movie(let movie) = played[0].0 else { return XCTFail("no movie") }
        XCTAssertEqual(movie.file.id, "f1")
        XCTAssertEqual(movie.file.containerExtension, "mp4")
        XCTAssertEqual(movie.category, "9")
    }

    func testOpenedToBePlayedItGoesOnWhereItStoppedOnce() async throws {
        let model = MovieModel(item: item, api: makeApp(Self.answers).portal)
        var places: [Int64?] = []
        model.onPlay = { places.append($1) }
        model.playsAtOnce = true
        model.appear()
        try await wait { !places.isEmpty }
        model.appear() // back from the player
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(places, [754_000])
    }

    func testAFilmWithoutAFileSaysSo() async throws {
        let model = MovieModel(item: item, api: makeApp([:]).portal)
        model.play(fromStart: true)
        try await wait { model.error != nil }
        XCTAssertEqual(model.error, "Not Found")
        XCTAssertFalse(model.isStarting)
    }

    func testMyListGoesBackWhenTheServerSaysNo() async throws {
        let model = MovieModel(item: item, api: makeApp(Self.answers).portal)
        model.appear()
        try await wait { model.extras.isInList == false }
        model.extras.toggleList()
        XCTAssertEqual(model.extras.isInList, true)
        try await wait { model.extras.isInList == false }
        XCTAssertEqual(model.extras.error, "Couldn't update My List")
    }

    func testThePageOnScreen() async throws {
        let page = MovieViewController(item: item, app: makeApp(Self.answers), server: "http://tv.example.com", onOpen: { _ in }, onOpenPerson: { _ in })
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "movie")
        page.present(ReadMoreViewController(title: "The Film", text: String(repeating: "A film about things. ", count: 200)), animated: false)
        try await settle(window, within: .milliseconds(500))
        try keepPicture(of: window, "read-more")
    }
}
