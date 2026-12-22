import PortalCastCore
import UIKit
import XCTest
@testable import PortalCast

/// What can be told of a page without looking at it: no button is wider than its words need, and nothing to read or press
/// lies outside the safe area at the left or right. Called for every picture (`keepPicture`). What is made in SwiftUI has no
/// views of its own and is not seen here.
@MainActor
enum LayoutCheck {
    static func problems(in window: UIWindow) -> [String] {
        window.layoutIfNeeded()
        var found: [String] = []
        look(at: window, in: window, scrolls: false, &found)
        return found
    }

    private static func look(at view: UIView, in window: UIWindow, scrolls: Bool, _ found: inout [String]) {
        if view.isHidden || view.alpha < 0.01 { return }
        // Where it is without the size it has with focus.
        let place = view.superview?.convert(
            CGRect(x: view.center.x - view.bounds.width / 2, y: view.center.y - view.bounds.height / 2, width: view.bounds.width, height: view.bounds.height),
            to: window
        ) ?? view.frame
        let isButton = view is ActionButton || view is PickChip || view is Chip || view is TabButton
        if isButton, let spare = spareWidth(in: view) { found.append("\(name(view)) is \(Int(spare)) wider than it needs") }
        let hasWords = (view as? UILabel)?.text?.isEmpty == false
        let isOnScreen = place.maxX > 1 && place.minX < window.bounds.width - 1 && place.maxY > 1 && place.minY < window.bounds.height - 1
        if isButton || hasWords || view is UICollectionViewCell || view is UITableViewCell, isOnScreen, !scrolls {
            if place.minX < Layout.safeSide - 1 { found.append("\(name(view)) starts at \(Int(place.minX))") }
            if place.maxX > window.bounds.width - Layout.safeSide + 1 { found.append("\(name(view)) ends at \(Int(place.maxX))") }
        }
        // A row that goes on sideways passes the edges on purpose.
        let goesOn = (view as? UIScrollView).map { $0.contentSize.width > $0.bounds.width + 1 } ?? false
        for child in view.subviews { look(at: child, in: window, scrolls: scrolls || goesOn, &found) }
    }

    /// The words and the symbol of a button are held at its edges, so one of them is wider than itself when the button is.
    /// Asked of them, as the button's own fitting size counts a width that was forced on it.
    private static func spareWidth(in button: UIView) -> CGFloat? {
        var spare: CGFloat = 0
        func look(at view: UIView) {
            if view.isHidden { return }
            if view is UILabel || view is UIImageView { spare += max(view.bounds.width - view.intrinsicContentSize.width, 0) }
            view.subviews.forEach(look)
        }
        button.subviews.forEach(look)
        return spare > 4 ? spare : nil
    }

    private static func name(_ view: UIView) -> String {
        "\(type(of: view)) \"\((view as? UILabel)?.text ?? view.accessibilityLabel ?? "")\""
    }
}

@MainActor
final class LayoutCheckTests: XCTestCase {
    func testItSeesAStretchedButtonAndATextAtTheEdge() throws {
        let page = UIViewController()
        let button = ActionButton(title: "Sort") {}
        let label = UILabel()
        label.text = "At the edge"
        for v in [button, label] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            page.view.addSubview(v)
        }
        let width = button.widthAnchor.constraint(equalToConstant: 900)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: page.view.leadingAnchor, constant: 100),
            button.topAnchor.constraint(equalTo: page.view.topAnchor, constant: 100), width,
            label.leadingAnchor.constraint(equalTo: page.view.leadingAnchor, constant: 33),
            label.topAnchor.constraint(equalTo: page.view.topAnchor, constant: 300),
        ])
        let window = try makeWindow(showing: page)
        defer { window.isHidden = true }
        XCTAssertEqual(LayoutCheck.problems(in: window).count, 2, "\(LayoutCheck.problems(in: window))")
        width.isActive = false
        label.isHidden = true
        XCTAssertEqual(LayoutCheck.problems(in: window), [])
    }
}
