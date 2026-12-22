import UIKit

/// A page that grows out of the card it was opened from.
@MainActor
protocol TitlePage: UIViewController {}

extension MovieViewController: TitlePage {}
extension SeriesViewController: TitlePage {}

/// A title's page grows out of its card and shrinks back into it, over the page below, which stays as it
/// is. Only size and opacity move; with Reduce Motion only opacity. Other pages come as tvOS does it (Android:
/// ui/nav/TitleTransitions.kt, ui/components/CardOrigin.kt).
///
/// Never tvOS's own change for a title: when a series' page closed with it, focus was nowhere for a moment. Here the page
/// below is on screen from the start of the change, and focus has somewhere to go.
@MainActor
final class TitleTransitions: NSObject, UINavigationControllerDelegate {
    /// The card: its middle as parts of the screen, and its width over the screen's.
    struct Origin: Equatable {
        var x = 0.5
        var y = 0.5
        /// Not from a card: from just under full size, in the middle.
        var scale = 0.92

        init() {}

        init(card: CGRect, in size: CGSize) {
            guard size.width > 0, size.height > 0, card.width > 0 else { return }
            x = min(max(card.midX / size.width, 0), 1)
            y = min(max(card.midY / size.height, 0), 1)
            scale = min(max(card.width / size.width, 0.08), 1)
        }

        /// The page as small as the card, over it.
        func transform(in size: CGSize) -> CGAffineTransform {
            CGAffineTransform(translationX: (x - 0.5) * size.width * (1 - scale), y: (y - 0.5) * size.height * (1 - scale))
                .scaledBy(x: scale, y: scale)
        }
    }

    private let reducesMotion: @MainActor () -> Bool

    /// `reducesMotion`: another answer in tests.
    init(reducesMotion: @escaping @MainActor () -> Bool = { UIAccessibility.isReduceMotionEnabled }) {
        self.reducesMotion = reducesMotion
        super.init()
    }

    /// Where each open title came from.
    private let origins = NSMapTable<UIViewController, Kept>.weakToStrongObjects()
    private final class Kept: NSObject {
        let origin: Origin
        init(_ origin: Origin) { self.origin = origin }
    }

    func navigationController(
        _ navigation: UINavigationController, animationControllerFor operation: UINavigationController.Operation,
        from old: UIViewController, to new: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        switch operation {
        case .push where new is any TitlePage:
            let origin = Self.origin(in: old.view)
            origins.setObject(Kept(origin), forKey: new)
            return Growing(origin: reducesMotion() ? nil : origin, isOpening: true)
        case .pop where old is any TitlePage:
            let origin = origins.object(forKey: old)?.origin ?? Origin()
            return Growing(origin: reducesMotion() ? nil : origin, isOpening: false)
        default:
            return nil
        }
    }

    /// The card with focus; else, after a choice of versions, the one that had it last.
    private static func origin(in page: UIView) -> Origin {
        guard let window = page.window else { return Origin() }
        let focused = UIFocusSystem.focusSystem(for: window)?.focusedItem
        let card = (focused as? CardCell) ?? CardCell.lastFocused.flatMap { $0.window === window && $0.isDescendant(of: page) ? $0 : nil }
        if let card { return Origin(card: card.card.convert(card.card.bounds, to: window), in: window.bounds.size) }
        // Made in SwiftUI: no view of its own.
        guard let focused, page.holds(focused) else { return Origin() }
        var environment = focused.parentFocusEnvironment
        while let e = environment {
            if let space = e.focusItemContainer?.coordinateSpace {
                return Origin(card: space.convert(focused.frame, to: window), in: window.bounds.size)
            }
            environment = e.parentFocusEnvironment
        }
        return Origin()
    }

    /// Times and curves of the web and Android apps.
    private final class Growing: NSObject, UIViewControllerAnimatedTransitioning {
        /// nil: it only fades.
        private let origin: Origin?
        private let isOpening: Bool

        init(origin: Origin?, isOpening: Bool) {
            self.origin = origin
            self.isOpening = isOpening
        }

        func transitionDuration(using context: (any UIViewControllerContextTransitioning)?) -> TimeInterval { isOpening ? 0.38 : 0.26 }

        func animateTransition(using context: any UIViewControllerContextTransitioning) {
            guard let new = context.viewController(forKey: .to),
                  let newView = context.view(forKey: .to), let oldView = context.view(forKey: .from) else {
                return context.completeTransition(!context.transitionWasCancelled)
            }
            let area = context.containerView
            newView.frame = context.finalFrame(for: new)
            let small = origin?.transform(in: area.bounds.size) ?? .identity
            let duration = transitionDuration(using: context)
            let page = isOpening ? newView : oldView
            if isOpening {
                area.addSubview(newView)
                newView.layoutIfNeeded()
                newView.transform = small
                newView.alpha = 0
            } else {
                area.insertSubview(newView, belowSubview: oldView)
                newView.layoutIfNeeded()
            }
            let curve = isOpening
                ? UICubicTimingParameters(controlPoint1: CGPoint(x: 0.05, y: 0.7), controlPoint2: CGPoint(x: 0.1, y: 1))
                : UICubicTimingParameters(controlPoint1: CGPoint(x: 0.3, y: 0), controlPoint2: CGPoint(x: 0.8, y: 0.15))
            let sizing = UIViewPropertyAnimator(duration: duration, timingParameters: curve)
            sizing.addAnimations { [isOpening] in
                page.transform = isOpening ? .identity : small
                if !isOpening { page.alpha = 0 }
            }
            sizing.addCompletion { _ in
                page.transform = .identity
                page.alpha = 1
                context.completeTransition(!context.transitionWasCancelled)
            }
            if isOpening {
                let fading = UIViewPropertyAnimator(duration: duration / 2, curve: .easeInOut) { page.alpha = 1 }
                fading.startAnimation()
            }
            sizing.startAnimation()
        }
    }
}
