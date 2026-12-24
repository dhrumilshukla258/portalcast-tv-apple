import PortalCastCore
import UIKit

/// A titled row of cards that scrolls sideways. It goes back to the card that had focus last. Cards
/// that are still loading take focus too, or Down would jump over their row.
final class RowView: UIView {
    enum Kind { case wide, posters, faces }

    /// What a row shows.
    struct Content: Equatable {
        var id: String
        var title: String
        var kind: Kind
        var cards: [Card]
    }

    /// nil: the last card, "See all".
    private struct Face { let person: PersonHit? }

    private(set) var content: Content
    var onSelect: ((Card) -> Void)?
    var onFocus: ((Card) -> Void)?
    /// OK was held on a card.
    var onHold: ((Card) -> Void)?
    var onNearEnd: (() -> Void)?

    private let server: String?
    private let title = UILabel()
    private let list: UICollectionView
    private var source: ListSource<Int, Card>?
    private var isNear = false

    init(content: Content, posterWidth: Double, server: String?) {
        self.content = content
        self.server = server
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        list = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        let inset: Double
        switch content.kind {
        case .wide:
            // A poster in a theme: narrower, and the time left on a second line.
            let share = Theme.current.style.cards.continuePosterShare
            let width = share.map { posterWidth * $0 } ?? Design.wideCardWidth
            let text = 10 + TextSize.bodyMedium.lineHeight + TextSize.bodySmall.lineHeight * (share == nil ? 1 : 2)
            layout.itemSize = Self.size(width, (share == nil ? width * 9 / 16 : width * 1.5) + text)
            layout.minimumLineSpacing = Layout.points(Design.cardSpacing)
            inset = Design.wideRowInset
        case .posters:
            let text = 8 + posterWidth * 1.5 * Theme.current.style.cards.posterOverhang + TextSize.bodyMedium.lineHeight
            layout.itemSize = Self.size(posterWidth, posterWidth * 1.5 + text)
            layout.minimumLineSpacing = Layout.points(Design.cardSpacing)
            inset = Design.rowInset
        case .faces:
            layout.itemSize = Self.size(Design.faceSize, Design.faceSize + 8 + TextSize.bodySmall.lineHeight)
            layout.minimumLineSpacing = Layout.points(20)
            inset = Design.rowInset
        }
        let (side, edge) = (Layout.points(Design.sidePadding), Layout.points(inset))
        layout.sectionInset = UIEdgeInsets(top: edge, left: side, bottom: edge, right: side)

        let style = Theme.current.style
        title.font = .app(style.headingLarge ? .titleLarge : .titleMedium, UIFont.Weight(style.heading(.medium).weight))
        title.textColor = UIColor(Theme.current.palette.text)
        list.backgroundColor = .clear
        list.clipsToBounds = false
        list.remembersLastFocusedIndexPath = true
        list.showsHorizontalScrollIndicator = false
        list.contentInsetAdjustmentBehavior = .never
        list.delegate = self
        list.addGestureRecognizer(HoldRecognizer { [weak self] in
            if let self, let path = self.list.pathInFocus, let card = self.card(at: path) { self.onHold?(card) }
        })
        for v in [title, list] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        let titleHeight = Layout.points(Design.rowTitleHeight)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: side),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -side),
            title.bottomAnchor.constraint(equalTo: topAnchor, constant: titleHeight),
            list.topAnchor.constraint(equalTo: topAnchor, constant: titleHeight),
            list.leadingAnchor.constraint(equalTo: leadingAnchor),
            list.trailingAnchor.constraint(equalTo: trailingAnchor),
            list.bottomAnchor.constraint(equalTo: bottomAnchor),
            list.heightAnchor.constraint(equalToConstant: layout.itemSize.height + 2 * edge),
        ])
        makeSource()
        show(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    /// Whole points: a list rounds its own height, and must not end up lower than its cards.
    private static func size(_ width: Double, _ height: Double) -> CGSize {
        CGSize(width: Layout.points(width).rounded(.down), height: Layout.points(height).rounded(.down))
    }

    /// Where focus goes when it comes to this row.
    override var preferredFocusEnvironments: [any UIFocusEnvironment] { [list] }

    private func makeSource() {
        let server = server
        let poster = UICollectionView.CellRegistration<PosterCell, MediaItem> { [weak self] cell, _, item in
            cell.show(item, server: server)
            cell.setPictures(shown: self?.isNear ?? false)
        }
        let wide = UICollectionView.CellRegistration<WideCell, ContinueEntry> { [weak self] cell, _, entry in
            cell.show(entry, server: server)
            cell.setPictures(shown: self?.isNear ?? false)
        }
        let face = UICollectionView.CellRegistration<FaceCell, Face> { [weak self] cell, _, face in
            cell.show(face.person, server: server)
            cell.setPictures(shown: self?.isNear ?? false)
        }
        let end = UICollectionView.CellRegistration<SeeAllCell, Bool> { cell, _, isEmpty in cell.show(isEmpty: isEmpty) }
        let isFaces = content.kind == .faces
        source = ListSource<Int, Card>(collectionView: list) { list, path, card in
            switch card {
            case .watching(let entry): return list.dequeueConfiguredReusableCell(using: wide, for: path, item: entry)
            case .title(let item): return list.dequeueConfiguredReusableCell(using: poster, for: path, item: item)
            case .face(let person): return list.dequeueConfiguredReusableCell(using: face, for: path, item: Face(person: person))
            case .seeAll where isFaces: return list.dequeueConfiguredReusableCell(using: face, for: path, item: Face(person: nil))
            case .seeAll: return list.dequeueConfiguredReusableCell(using: end, for: path, item: false)
            case .empty: return list.dequeueConfiguredReusableCell(using: end, for: path, item: true)
            }
        }
    }

    func show(_ content: Content) {
        self.content = content
        title.setText(content.title, tracking: Theme.current.style.heading(.medium).tracking)
        var snapshot = NSDiffableDataSourceSnapshot<Int, Card>()
        snapshot.appendSections([0])
        snapshot.appendItems(content.cards)
        source?.show(snapshot)
    }

    /// A row far from the one in use lets go of its pictures.
    func setNear(_ near: Bool) {
        guard near != isNear else { return }
        isNear = near
        for case let cell as CardCell in list.visibleCells { cell.setPictures(shown: near) }
    }
}

extension RowView: UICollectionViewDelegate {
    private func card(at path: IndexPath) -> Card? { source?.itemIdentifier(for: path) }

    func collectionView(_ list: UICollectionView, didSelectItemAt path: IndexPath) {
        if let card = card(at: path) { onSelect?(card) }
    }

    func collectionView(_ list: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath) {
        if path.item >= content.cards.count - HomeRules.pageAhead { onNearEnd?() }
    }

    /// The focus engine scrolls just far enough to show the card; here it keeps 40 dp from both edges (Android:
    /// DiscoverHero.kt PadRectHorizontally).
    func scrollViewWillEndDragging(_ view: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard let path = list.pathInFocus, let card = list.layoutAttributesForItem(at: path)?.frame else { return }
        let end = max(list.contentSize.width - list.bounds.width, 0)
        let least = card.maxX + Layout.safeSide - list.bounds.width
        let most = card.minX - Layout.safeSide
        targetContentOffset.pointee.x = min(max(min(max(targetContentOffset.pointee.x, least), most), 0), end)
    }

    func collectionView(
        _ list: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator
    ) {
        if let path = context.nextFocusedIndexPath, let card = card(at: path) { onFocus?(card) }
    }
}
