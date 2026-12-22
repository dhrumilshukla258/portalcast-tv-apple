import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class SettingsTests: XCTestCase {
    private actor Server: HTTPTransport {
        private(set) var sent: [String] = []
        private let isOld: Bool

        init(isOld: Bool = false) { self.isOld = isOld }

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            func json(_ text: String, _ status: Int = 200) -> HTTPResponse { HTTPResponse(status: status, body: Data(text.utf8)) }
            if request.method != "GET" {
                sent.append(request.method + " " + request.url.replacingOccurrences(of: "http://tv.example.com", with: "")
                    + " " + String(decoding: request.body ?? Data(), as: UTF8.self))
                return request.url.contains("subdl") ? json(#"{"error":"That key does not work"}"#, 400) : json("{}")
            }
            if request.url.contains("/api/user/opensubtitles"), !isOld {
                return json(#"{"linked":true,"username":"viewer","hasOwnApiKey":false,"serverHasApiKey":true,"subdl":{"hasOwnApiKey":true}}"#)
            }
            return json(#"{"error":"Not Found"}"#, 404)
        }
    }

    private func makeApp(_ server: Server) throws -> AppEnvironment {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeServer("http://tv.example.com")
        return AppEnvironment(storage: storage, transport: server, defaults: try XCTUnwrap(UserDefaults(suiteName: "test-\(UUID().uuidString)")))
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<300 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    override func tearDown() async throws { Theme.current.use(.classic) }

    func testSubtitleAccounts() async throws {
        let server = Server()
        let model = SettingsModel(app: try makeApp(server))
        try await wait { model.accounts != nil }
        XCTAssertEqual(SubtitleAccounts.openSubtitlesLine(model.accounts), "OpenSubtitles: signed in as viewer")
        XCTAssertEqual(SubtitleAccounts.subdlLine(model.accounts), "SubDL: using your own API key")
        model.saveOpenSubtitles()
        XCTAssertEqual(model.message, "Enter your OpenSubtitles login or API key.")
        model.userName = " viewer "
        model.password = "invented"
        model.saveOpenSubtitles()
        model.removeOpenSubtitles()
        try await wait { !model.isBusy }
        XCTAssertEqual(model.message, "OpenSubtitles saved.")
        XCTAssertEqual(model.password, "", "not kept once it is sent")
        model.subdlKey = "invented"
        model.saveSubdl()
        try await wait { !model.isBusy }
        XCTAssertEqual(model.message, "That key does not work")
        XCTAssertEqual(model.subdlKey, "invented", "to be corrected")
        let sent = await server.sent
        XCTAssertEqual(sent.count, 2, "one at a time: \(sent.count)")
        XCTAssertTrue(sent[0].hasPrefix("PUT /api/user/opensubtitles"))
        XCTAssertFalse(sent[0].contains("apiKey"), "what is not given is not sent")
    }

    func testAnOlderServerSaysSo() async throws {
        let model = SettingsModel(app: try makeApp(Server(isOld: true)))
        try await wait { model.hasNoAccounts }
    }

    func testDirectLiveStreamsAreRememberedAndUsed() async throws {
        let app = try makeApp(Server())
        let session = PlaybackSession.live(Channel(id: "1", cmd: "/live.m3u8?t=x&proxy=1"), list: [])
        let relayed = try await app.streams.resolve(session)
        XCTAssertTrue(relayed.url.hasSuffix("proxy=1"))
        SettingsModel(app: app).toggleDirectLive()
        XCTAssertTrue(SettingsModel(app: app).isDirectLive)
        let direct = try await app.streams.resolve(session)
        XCTAssertTrue(direct.url.hasSuffix("proxy=0"), direct.url)
    }

    func testAThemeIsShownAtOnceAndSaved() async throws {
        let server = Server()
        let app = try makeApp(server)
        let page = SettingsViewController(app: app, server: "http://tv.example.com", onNewTheme: {})
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        try keepPicture(of: window, "settings", in: self)
        app.choose(.console)
        XCTAssertEqual(Theme.current.id, .console)
        try await Task.sleep(for: .milliseconds(500))
        try keepPicture(of: window, "settings-console", in: self)
        let sent = await server.sent
        XCTAssertEqual(sent, [#"PUT /api/user/preferences {"theme":"console"}"#])
        XCTAssertEqual(app.defaults.string(forKey: "theme"), "console", "for the next start")
    }
}
