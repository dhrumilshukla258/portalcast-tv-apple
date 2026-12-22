import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

@MainActor
final class TitleTransitionTests: XCTestCase {
    private final class Title: UIViewController, TitlePage {}

    func testThePageStartsOnItsCard() {
        let screen = CGSize(width: 1920, height: 1080)
        let card = CGRect(x: 100, y: 700, width: 240, height: 360)
        let origin = TitleTransitions.Origin(card: card, in: screen)
        let small = CGRect(x: -960, y: -540, width: 1920, height: 1080).applying(origin.transform(in: screen)).offsetBy(dx: 960, dy: 540)
        XCTAssertEqual(small.width, 240, accuracy: 0.01)
        // Its middle lies as far across it as the card's lies across the screen: what grows in place is the card's middle.
        XCTAssertEqual(small.minX + small.width * origin.x, card.midX, accuracy: 0.01)
        XCTAssertEqual(small.minY + small.height * origin.y, card.midY, accuracy: 0.01)
        XCTAssertEqual(TitleTransitions.Origin(card: .zero, in: screen), TitleTransitions.Origin())
    }

    func testATitleOpensAndClosesAndLeavesNothingBehind() async throws { try await openAndClose(reducesMotion: false) }

    func testWithReduceMotionItOnlyFades() async throws { try await openAndClose(reducesMotion: true) }

    private func openAndClose(reducesMotion: Bool) async throws {
        let transitions = TitleTransitions(reducesMotion: { reducesMotion })
        let (first, title) = (UIViewController(), Title())
        let navigation = UINavigationController(rootViewController: first)
        navigation.isNavigationBarHidden = true
        navigation.delegate = transitions
        let window = try makeWindow(showing: navigation)
        defer { window.isHidden = true }
        XCTAssertNil(transitions.navigationController(navigation, animationControllerFor: .push, from: first, to: UIViewController()))
        try await Task.sleep(for: .milliseconds(100))
        navigation.pushViewController(title, animated: true)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNotNil(title.transitionCoordinator, "on its way")
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertNotNil(title.view.window)
        XCTAssertEqual(title.view.transform, .identity)
        XCTAssertEqual(title.view.alpha, 1)
        navigation.popViewController(animated: true)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotNil(first.view.window, "there from the start, for the focus")
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertNil(title.view.window)
        XCTAssertNotNil(first.view.window)
    }
}
