import UIKit

/// Posters with two lines of text in columns.
@MainActor
enum PosterGridLayout {
    /// `gap` and `side` in dp.
    static func make(columns: Int, gap: Double, side: Double) -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { _, environment in
            let (gap, side) = (Layout.points(gap), Layout.points(side))
            let width = environment.container.contentSize.width - 2 * side
            let card = ((width - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
            func size(_ width: CGFloat) -> NSCollectionLayoutSize {
                NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(PosterCell.height(width: card, hasDetail: true)))
            }
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: size(width), repeatingSubitem: NSCollectionLayoutItem(layoutSize: size(card)), count: columns
            )
            group.interItemSpacing = .fixed(gap)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = Layout.points(20)
            section.contentInsets = NSDirectionalEdgeInsets(top: Layout.points(12), leading: side, bottom: Layout.points(32), trailing: side)
            return section
        }
    }
}
