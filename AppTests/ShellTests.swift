import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class ShellTests: XCTestCase {
    private struct Silent: HTTPTransport {
        func send(_ request: HTTPRequest) async throws -> HTTPResponse { throw ApiError.network(reason: "no network in tests") }
    }

    private let session = Session(
        accessToken: "a", refreshToken: "r", refreshIssuedAt: Date(timeIntervalSince1970: 1_800_000_000),
        user: User(id: 1, email: "tv@example.com")
    )

    func testTheSessionDecidesWhatIsShown() {
        XCTAssertEqual(RootViewController.Part(SessionState(server: nil, session: nil)), .signIn)
        XCTAssertEqual(RootViewController.Part(SessionState(server: "http://tv.example.com", session: nil)), .signIn)
        XCTAssertEqual(RootViewController.Part(SessionState(server: "http://tv.example.com", session: session)), .home)
    }

    func testAFreshInstallAsksForTheServer() async throws {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        let root = RootViewController(app: AppEnvironment(storage: storage, transport: Silent()))
        root.loadViewIfNeeded()
        for _ in 0..<100 where root.part == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(root.part, .signIn)
        XCTAssertEqual(root.signIn?.screen, .server)
    }

    /// Another theme draws the same tabs, and Home made anew from Settings has focus on its button.
    func testAThemeSwitchKeepsFocus() async throws {
        defer { Theme.current.use(.classic) }
        for theme in ThemeId.allCases {
            Theme.current.use(theme)
            let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
            let app = AppEnvironment(storage: storage, transport: Silent(), defaults: CannedServer.freshDefaults())
            let shell = ShellViewController(app: app, server: "http://tv.example.com", fromSettings: true)
            let navigation = UINavigationController(rootViewController: shell)
            navigation.isNavigationBarHidden = true
            let window = try makeWindow(showing: navigation)
            defer { window.isHidden = true }
            func focused() -> String? { (UIFocusSystem.focusSystem(for: window)?.focusedItem as? TabButton)?.accessibilityLabel }
            for _ in 0..<250 where focused() != "Settings" { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(focused(), "Settings", theme.rawValue)
            func tabs(_ view: UIView) -> [String] { (view as? TabButton).map { [$0.accessibilityLabel ?? ""] } ?? view.subviews.flatMap(tabs) }
            XCTAssertEqual(tabs(shell.view), HomeTab.top.map(\.title) + ["Settings"], theme.rawValue)
            try await settle(window, within: .seconds(3))
            try keepPicture(of: window, "tabs-\(theme.rawValue)")
        }
    }

    func testTheSessionSurvivesInTheKeychain() throws {
        let storage = KeychainSessionStorage(service: "test-\(UUID().uuidString)", suite: "test-\(UUID().uuidString)")
        storage.writeSession(session)
        defer { storage.writeSession(nil) }
        // An unsigned simulator build has no Keychain of its own.
        try XCTSkipIf(storage.readSession() == nil && !Self.hasKeychain, "no Keychain in an unsigned build")
        XCTAssertEqual(storage.readSession(), session)
        var renewed = session
        renewed.accessToken = "b"
        storage.writeSession(renewed)
        XCTAssertEqual(storage.readSession(), renewed)
        storage.writeSession(nil)
        XCTAssertNil(storage.readSession())
    }

    private static var hasKeychain: Bool {
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "test-none"]
        return SecItemCopyMatching(query as CFDictionary, nil) != errSecMissingEntitlement
    }

    func testColoursAndSizes() {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(FixedColor.glassFill).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        XCTAssertEqual(alpha, 20.0 / 255, accuracy: 0.001)
        XCTAssertEqual(red, 1, accuracy: 0.001)
        XCTAssertEqual(UIFont.app(.bodyMedium).pointSize, 28)
    }
}
