import PortalCastCore
import UIKit

/// Every title of a row, or those that pass the filters, as posters in columns; the first one takes the focus.
final class TitleGrid: UIView {
    /// Android's fixed poster of its grids.
    private static let posterWidth = 118.0

    var onSelect: ((MediaItem) -> Void)?
    var onFocus: ((MediaItem) -> Void)?
    var onHold: ((MediaItem) -> Void)?
    var onNearEnd: (() -> Void)?

    private let title = UILabel()
    private let status = UILabel()
    private let list: UICollectionView
    private var source: ListSource<Int, MediaItem>?

    init(title text: String, server: String?) {
        let layout = UICollectionViewFlowLayout()
        let (side, width) = (Layout.points(Design.sidePadding), Self.posterWidth)
        let under = 8 + width * 1.5 * Theme.current.style.cards.posterOverhang + TextSize.bodyMedium.lineHeight
        layout.itemSize = CGSize(width: Layout.points(width), height: Layout.points(width * 1.5 + under))
        layout.minimumInteritemSpacing = Layout.points(16)
        layout.minimumLineSpacing = Layout.points(20)
        layout.sectionInset = UIEdgeInsets(top: Layout.points(12), left: side, bottom: Layout.points(32), right: side)
        list = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        title.text = text
        title.font = .app(.titleMedium, .medium)
        title.textColor = UIColor(Theme.current.palette.text)
        list.backgroundColor = .clear
        list.remembersLastFocusedIndexPath = true
        list.contentInsetAdjustmentBehavior = .never
        list.delegate = self
        list.addGestureRecognizer(HoldRecognizer { [weak self] in
            if let self, let path = self.list.pathInFocus, let item = self.source?.itemIdentifier(for: path) { self.onHold?(item) }
        })
        status.font = .app(.bodyLarge)
        status.numberOfLines = 0
        for v in [title, list, status] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: topAnchor, constant: Layout.points(8)),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: side),
            list.topAnchor.constraint(equalTo: title.bottomAnchor, constant: Layout.points(8)),
            list.leadingAnchor.constraint(equalTo: leadingAnchor),
            list.trailingAnchor.constraint(equalTo: trailingAnchor),
            list.bottomAnchor.constraint(equalTo: bottomAnchor),
            status.topAnchor.constraint(equalTo: title.bottomAnchor, constant: side),
            status.leadingAnchor.constraint(equalTo: leadingAnchor, constant: side),
            status.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -side),
        ])
        let poster = UICollectionView.CellRegistration<PosterCell, MediaItem> { cell, _, item in
            cell.show(item, server: server)
            cell.setPictures(shown: true)
        }
        source = ListSource<Int, MediaItem>(collectionView: list) { list, path, item in
            list.dequeueConfiguredReusableCell(using: poster, for: path, item: item)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { [list] }

    func show(_ items: [MediaItem]) {
        var snapshot = NSDiffableDataSourceSnapshot<Int, MediaItem>()
        snapshot.appendSections([0])
        snapshot.appendItems(items)
        source?.show(snapshot)
    }

    var isEmpty: Bool { source?.snapshot().numberOfItems ?? 0 == 0 }

    func show(_ filtered: HomeModel.Filtered, hidden: Set<String>) {
        let palette = Theme.current.palette
        title.textColor = UIColor(palette.textMuted)
        let isError = filtered.error != nil
        title.text = filtered.filter.line(total: filtered.isLoading || isError ? nil : filtered.total)
        status.text = filtered.isLoading ? Copy.loading : filtered.error ?? (filtered.items.isEmpty ? Copy.Home.noMatch : nil)
        status.textColor = UIColor(isError ? palette.error : palette.textMuted)
        if filtered.isLoading { list.contentOffset = .zero }
        show(filtered.items.filter { !hidden.contains(HomeRules.key(of: $0)) })
    }
}

extension TitleGrid: UICollectionViewDelegate {
    func collectionView(_ list: UICollectionView, didSelectItemAt path: IndexPath) {
        if let item = source?.itemIdentifier(for: path) { onSelect?(item) }
    }

    func collectionView(_ list: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath) {
        if path.item >= list.numberOfItems(inSection: 0) - HomeRules.pageAhead { onNearEnd?() }
    }

    func collectionView(
        _ list: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator
    ) {
        if let path = context.nextFocusedIndexPath, let item = source?.itemIdentifier(for: path) { onFocus?(item) }
    }
}
