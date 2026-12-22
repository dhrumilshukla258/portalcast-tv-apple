import UIKit

/// The data source of every list of cards. A card that comes on screen can ask for the next page, which
/// changes the list while UIKit is still putting the last change in: UIKit ends the app for that. Here
/// the newest one waits until the one under way is in.
final class ListSource<Section: Hashable & Sendable, Card: Hashable & Sendable>: UICollectionViewDiffableDataSource<Section, Card> {
    private var isShowing = false
    private var waiting: NSDiffableDataSourceSnapshot<Section, Card>?

    /// Not animated: focus would wait for it.
    func show(_ snapshot: NSDiffableDataSourceSnapshot<Section, Card>) {
        waiting = snapshot
        if isShowing { return }
        isShowing = true
        while let next = waiting {
            waiting = nil
            apply(next, animatingDifferences: false)
        }
        isShowing = false
    }
}
