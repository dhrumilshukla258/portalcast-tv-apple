import UIKit

/// A page with chips or a button over its list: Up out of the list ends on the intended one and nowhere else, wherever the
/// card is. While the list still scrolls after the last press its card is higher than it will be, and a quick second press
/// - took whatever lay straight above (`goesUp`), or
/// - found nothing, when the card was above the chips and the tabs too: tvOS asks nobody then, and focus stayed (`upFailed`).
@MainActor
protocol ListUnderChips: UIViewController {
    /// The list, and where Up out of it leads; nil while there is none.
    var wayUp: (list: UIView, target: [any UIFocusEnvironment])? { get }
}

extension ListUnderChips {
    /// For `shouldUpdateFocus`.
    func goesUp(_ context: UIFocusUpdateContext) -> Bool {
        guard context.focusHeading.contains(.up), let next = context.nextFocusedItem, let (list, target) = wayUp, !target.isEmpty,
              list.holds(context.previouslyFocusedItem), !list.holds(next), !target.contains(where: { $0.holds(next) }) else { return true }
        leaveList()
        return false
    }

    /// A press found nothing to go to; the tabs hear of it (ShellViewController). From a lower row focus stays: what is
    /// above it is still in the list.
    func upFailed(_ heading: UIFocusHeading) {
        guard heading.contains(.up), let list = wayUp?.list, let window = viewIfLoaded?.window,
              let card = UIFocusSystem.focusSystem(for: window)?.focusedItem as? UIView, list.holds(card),
              Self.isInTopRow(card, of: list) else { return }
        #if DEBUG
        FocusTrace.shared?.note("nothing above \(FocusTrace.name(card))")
        #endif
        leaveList()
    }

    /// Not from within the focus system's own question. The page asks for it, naming the place itself (`leaving`): it holds the
    /// card with focus. Asking for the chip, which does not, had no effect.
    private func leaveList() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let window = self.viewIfLoaded?.window, let system = UIFocusSystem.focusSystem(for: window),
                      let list = self.wayUp?.list, list.holds(system.focusedItem) else { return }
                let scroller = list as? UIScrollView ?? list.subviews.lazy.compactMap { $0 as? UIScrollView }.first
                let top = CGPoint(x: scroller?.contentOffset.x ?? 0, y: -(scroller?.adjustedContentInset.top ?? 0))
                self.moveUp()
                if list.holds(system.focusedItem) {
                    // Not as it lies now: once more with the list at its top, as when nothing scrolls.
                    scroller?.setContentOffset(top, animated: false)
                    window.layoutIfNeeded()
                    self.moveUp()
                } else if let scroller, scroller.contentOffset.y > top.y {
                    // Where the scrolling was going that this has ended.
                    scroller.setContentOffset(top, animated: true)
                }
                #if DEBUG
                FocusTrace.shared?.note("up out of the list: on \(FocusTrace.name(system.focusedItem))")
                #endif
            }
        }
    }

    private func moveUp() {
        LeavingList.page = self
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        LeavingList.page = nil
    }

    /// For `preferredFocusEnvironments`, before anything else: where Up leads, while the page is moving focus there.
    var leaving: [any UIFocusEnvironment]? { LeavingList.page === self ? wayUp?.target : nil }

    /// By the layout, which does not move while the list scrolls. A card can lie in a row that is a list of its own.
    static func isInTopRow(_ card: UIView, of list: UIView) -> Bool {
        var view: UIView? = card
        while let at = view, at !== list {
            if let cell = at as? UICollectionViewCell,
               let cards = sequence(first: cell as UIView, next: \.superview).lazy.compactMap({ $0 as? UICollectionView }).first,
               let path = cards.indexPath(for: cell), let own = cards.layoutAttributesForItem(at: path)?.frame {
                let height = cards.bounds.height
                let above = CGRect(x: 0, y: own.minY - 1 - height, width: max(cards.contentSize.width, cards.bounds.width), height: height)
                let others = cards.collectionViewLayout.layoutAttributesForElements(in: above) ?? []
                if others.contains(where: { $0.representedElementCategory == .cell && $0.frame.maxY <= own.minY }) { return false }
            }
            view = at.superview
        }
        return true
    }
}

/// The page that moves focus out of its list at this moment.
@MainActor
private enum LeavingList {
    static weak var page: UIViewController?
}
