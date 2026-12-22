import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class IntroTests: XCTestCase {
    func testTheAppIsBuiltOnceTheLogoIsStill() async throws {
        XCTAssertNotNil(Bundle.main.url(forResource: "IntroTone", withExtension: "wav"))
        let app = AppEnvironment(storage: CannedServer.Viewer(), transport: CannedServer(), defaults: CannedServer.freshDefaults())
        let root = RootViewController(app: app, hasIntro: true)
        let window = try makeWindow(showing: root)
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(650))
        XCTAssertNil(root.part, "nothing is built while the logo moves")
        try keepPicture(of: window, "intro-moving", in: self)
        for _ in 0..<200 where root.part == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(root.part, .home)
        XCTAssertTrue(root.children.contains { $0 is IntroViewController }, "still over it")
        try keepPicture(of: window, "intro-still", in: self)
        for _ in 0..<200 where root.children.contains(where: { $0 is IntroViewController }) { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(root.children.contains { $0 is IntroViewController })
        try await Task.sleep(for: .milliseconds(300))
        let focused = UIFocusSystem.focusSystem(for: window)?.focusedItem
        XCTAssertEqual((focused as? TabButton)?.accessibilityLabel, "Home")
    }

    func testAKeySkipsIt() async throws {
        let intro = IntroViewController()
        var told: [String] = []
        intro.onStill = { told.append("still") }
        intro.onEnd = { told.append("end") }
        let window = try makeWindow(showing: intro)
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(told, [])
        intro.view.pressesBegan([], with: nil)
        XCTAssertEqual(told, ["still", "end"])
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual(told, ["still", "end"], "once each")
    }
}
