import UIKit

extension UICollectionViewCompositionalLayoutConfiguration {
    /// Pages keep their own distance from the edges of the screen; by itself the layout adds tvOS's safe area to it.
    static func ownEdges() -> UICollectionViewCompositionalLayoutConfiguration {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.contentInsetsReference = .none
        return configuration
    }
}

/// Posters with a line under their title, in columns.
@MainActor
enum PosterGridLayout {
    /// All in dp.
    static func make(
        columns: Int, gap: Double, leading: Double, trailing: Double, top: Double = 12, rowGap: Double = 20, titleLines: Int = 1
    ) -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout(sectionProvider: { _, environment in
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
            section.contentInsets = NSDirectionalEdgeInsets(top: Layout.points(top), leading: leading, bottom: Layout.points(32), trailing: trailing)
            return section
        }, configuration: .ownEdges())
    }
}
