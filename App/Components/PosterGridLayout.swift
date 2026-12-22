import UIKit

/// Posters with a line under their title, in columns.
@MainActor
enum PosterGridLayout {
    static func make(columns: Int, gap: Double, side: Double) -> UICollectionViewLayout {
        make(columns: columns, gap: gap, leading: side, trailing: side, rowGap: 20, titleLines: 1)
    }

    /// All in dp.
    static func make(columns: Int, gap: Double, leading: Double, trailing: Double, rowGap: Double, titleLines: Int) -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { _, environment in
            let (gap, leading, trailing) = (Layout.points(gap), Layout.points(leading), Layout.points(trailing))
            let width = max(environment.container.contentSize.width - leading - trailing, CGFloat(columns) * (gap + 1))
            let card = ((width - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
            func size(_ width: CGFloat) -> NSCollectionLayoutSize {
                let height = PosterCell.height(width: card, hasDetail: true, titleLines: titleLines)
                return NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(height))
            }
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: size(width), repeatingSubitem: NSCollectionLayoutItem(layoutSize: size(card)), count: columns
            )
            group.interItemSpacing = .fixed(gap)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = Layout.points(rowGap)
            section.contentInsets = NSDirectionalEdgeInsets(top: Layout.points(12), leading: leading, bottom: Layout.points(32), trailing: trailing)
            return section
        }
    }
}
