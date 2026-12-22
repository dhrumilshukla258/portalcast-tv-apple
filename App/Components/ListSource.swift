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
            // Often only "the next page is on its way" changed, told while a card is being shown.
            if isShown(next) { continue }
            apply(next, animatingDifferences: false)
        }
        isShowing = false
    }

    /// Cards are compared whole, so equal ones look the same.
    private func isShown(_ other: NSDiffableDataSourceSnapshot<Section, Card>) -> Bool {
        let now = snapshot()
        return now.sectionIdentifiers == other.sectionIdentifiers
            && now.sectionIdentifiers.allSatisfy { now.itemIdentifiers(inSection: $0) == other.itemIdentifiers(inSection: $0) }
    }
}
