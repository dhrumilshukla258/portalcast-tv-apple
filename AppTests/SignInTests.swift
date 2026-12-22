import PortalCastCore
import SwiftUI
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class SignInTests: XCTestCase {
    /// A server that answers by the end of the path; anything else cannot be reached.
    private struct Server: HTTPTransport {
        var answers: [String: (status: Int, body: String)] = [:]

        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            guard let answer = answers.first(where: { request.url.hasSuffix($0.key) })?.value else {
                throw ApiError.network(reason: "no answer")
            }
            return HTTPResponse(status: answer.status, body: Data(answer.body.utf8))
        }
    }

    private static let code = #"{"deviceCode":"d1","userCode":"ABC-DEF","verificationUrl":"http://tv.example.com/#/verify?code=ABC-DEF"}"#

    private func makeFlow(_ answers: [String: (status: Int, body: String)], server: String? = "http://tv.example.com") -> (SignInFlow, AppEnvironment) {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeServer(server)
        let app = AppEnvironment(storage: storage, transport: Server(answers: answers))
        let account = app.account
        // Asks again after 5 ms instead of 4 s.
        let flow = SignInFlow(account: account, server: server) {
            Pairing(api: account, wait: { _ in try await Task.sleep(for: .milliseconds(5)) })
        }
        return (flow, app)
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<200 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isDone(), "it never came to that")
    }

    func testAServerLeadsToPairing() async {
        let (flow, app) = makeFlow(["/api/v2/provider-key": (401, "{}")], server: nil)
        XCTAssertEqual(flow.screen, .server)
        await flow.connect()
        XCTAssertEqual(flow.server.error, "Enter the server address.")
        flow.server.input = "tv.example.com:3000"
        XCTAssertNil(flow.server.error, "typing takes the error away")
        await flow.connect()
        XCTAssertEqual(flow.screen, .pairing)
        let kept = await app.keeper.state.server
        XCTAssertEqual(kept, "http://tv.example.com:3000")
    }

    func testAnUnreachableServerIsNamed() async {
        let (flow, _) = makeFlow([:], server: nil)
        flow.server.input = "tv.example.com"
        await flow.connect()
        XCTAssertEqual(flow.screen, .server)
        XCTAssertEqual(
            flow.server.error, "Can't reach tv.example.com. Check the address and that the server is running.\n(no answer)"
        )
        XCTAssertFalse(flow.server.isBusy)
    }

    func testTheCodeStaysWhileThePasswordIsTried() async throws {
        let (flow, _) = makeFlow(["/device/code": (200, Self.code), "/device/poll": (200, #"{"status":"pending"}"#)])
        flow.pairing.enter()
        try await wait { if case .showing = flow.pairing.state { return true } else { return false } }
        let shown = flow.pairing.state
        flow.usePassword()
        flow.pairing.leave()
        flow.useCode()
        XCTAssertEqual(flow.pairing.state, shown)
        flow.pairing.enter()
        XCTAssertEqual(flow.screen, .pairing)
        flow.pairing.leave()
    }

    func testAnExpiredCodeWaitsForANewOne() async throws {
        let (flow, _) = makeFlow(["/device/code": (200, Self.code), "/device/poll": (200, #"{"status":"expired"}"#)])
        flow.pairing.enter()
        try await wait { flow.pairing.needsNewCode }
        XCTAssertEqual(flow.pairing.state, .expired)
        flow.pairing.newCode()
        XCTAssertFalse(flow.pairing.needsNewCode)
        flow.pairing.leave()
    }

    func testPassword() async {
        let (flow, app) = makeFlow([
            "/api/auth/login": (200, #"{"accessToken":"a","refreshToken":"r","user":{"id":3,"email":"tv@example.com"}}"#),
        ])
        flow.usePassword()
        await flow.password.signIn()
        XCTAssertEqual(flow.password.error, "Enter your email and password.")
        flow.password.email = "tv@example.com"
        flow.password.password = "invented"
        await flow.password.signIn()
        XCTAssertNil(flow.password.error)
        XCTAssertEqual(flow.password.buttonTitle, "Signed in")
        let user = await app.keeper.state.session?.user.id
        XCTAssertEqual(user, 3)
        await app.account.signOut()
    }

    func testAWrongPassword() async {
        let (flow, _) = makeFlow(["/api/auth/login": (401, #"{"error":"Invalid credentials"}"#)])
        flow.password.email = "tv@example.com"
        flow.password.password = "invented"
        await flow.password.signIn()
        XCTAssertEqual(flow.password.error, "Wrong email or password")
        XCTAssertEqual(flow.password.buttonTitle, "Sign in")
    }

    func testQRCodeIsMade() throws {
        let image = try XCTUnwrap(QRCode.image(of: "http://tv.example.com/#/verify?code=ABC-DEF"))
        XCTAssertGreaterThan(image.width, 20)
        XCTAssertEqual(image.width, image.height)
    }

    /// Each screen is drawn once; the pictures are in the test's result, to look at.
    func testScreensAreDrawn() async throws {
        let (flow, _) = makeFlow(["/device/code": (200, Self.code), "/device/poll": (200, #"{"status":"pending"}"#)])
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: SignInView(flow: flow))
        window.makeKeyAndVisible()
        try await wait { if case .showing = flow.pairing.state { return true } else { return false } }
        try await picture(of: window, "pairing")
        flow.usePassword()
        try await picture(of: window, "password")
        flow.changeServer()
        try await picture(of: window, "server")
        window.isHidden = true
    }

    private func picture(of window: UIWindow, _ name: String) async throws {
        try await Task.sleep(for: .milliseconds(500))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
