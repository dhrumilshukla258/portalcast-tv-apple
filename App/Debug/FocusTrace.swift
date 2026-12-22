#if DEBUG
import PortalCastCore
import UIKit

/// What the focus system does, for a focus test to print: each move, each move that failed, and what pages note. Only with
/// canned answers. Not part of a release build.
@MainActor
final class FocusTrace: NSObject {
    static let shared = ProcessInfo.processInfo.arguments.contains(CannedServer.launchArgument) ? FocusTrace() : nil

    /// Gets everything since `restart`.
    var onChange: ((String) -> Void)?
    private var lines: [String] = []
    private var began = ContinuousClock.now

    private override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(moved), name: UIFocusSystem.didUpdateNotification, object: nil)
        center.addObserver(self, selector: #selector(failed), name: UIFocusSystem.movementDidFailNotification, object: nil)
    }

    func restart(_ line: String) {
        lines = []
        began = .now
        note(line)
    }

    func note(_ line: String) {
        let ms = Int((ContinuousClock.now - began) / .milliseconds(1))
        lines.append("\(ms) ms \(line)")
        if lines.count > 40 { lines.removeFirst() }
        onChange?(lines.joined(separator: " | "))
    }

    @objc private func moved(_ notification: Notification) { note("moved: \(Self.words(notification))") }
    @objc private func failed(_ notification: Notification) { note("failed: \(Self.words(notification))") }

    private static func words(_ notification: Notification) -> String {
        guard let context = notification.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext else { return "?" }
        return "\(name(context.previouslyFocusedItem)) -> \(name(context.nextFocusedItem))"
    }

    static func name(_ item: (any UIFocusItem)?) -> String {
        guard let item else { return "nothing" }
        guard let view = item as? UIView else { return "\(type(of: item))" }
        var facts = "\(type(of: view)) \(view.accessibilityLabel ?? "")"
        if view.window == nil { facts += " (in no window)" }
        if sequence(first: view, next: \.superview).contains(where: { $0.isHidden || $0.alpha == 0 }) { facts += " (hidden)" }
        return facts
    }
}
#endif
