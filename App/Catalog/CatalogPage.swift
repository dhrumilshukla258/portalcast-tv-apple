import PortalCastCore
import UIKit

/// The categories at the left and the picked one's titles in five columns. In a category the list of
/// them makes room; Left from the first column brings it back (Android: ui/movies/CatalogScreen.kt).
final class CatalogPage: UIViewController, ShellPage, ListUnderChips {
    private static let columns = 5
    private static let sideWidth = Layout.points(256)

    let model: CatalogModel
    private let onOpen: (MediaItem) -> Void
    private let onLeave: () -> Void
    private let server: String?
    private let groups: UICollectionView
    private let list = UICollectionView(
        frame: .zero, collectionViewLayout: PosterGridLayout.make(columns: CatalogPage.columns, gap: 20, leading: 16, trailing: 40, top: 16, rowGap: 24, titleLines: 2)
    )
    private var source: ListSource<Int, MediaItem>?
    private let heading = UILabel()
    private let facts = UILabel()
    private let status = UILabel()
    private lazy var sort = ActionButton(title: "") { [weak self] in self?.model.toggleSort() }
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.model.retry() }
    /// The next page did not come: under what is there.
    private let problem = UILabel()
    private lazy var again = ActionButton(title: Copy.retry) { [weak self] in self?.model.retry() }
    private var sideEdge: NSLayoutConstraint?
    private var listEdge: NSLayoutConstraint?
    private var isSideShown = true
    private var between: FocusStrip?
    private var under: FocusStrip?
    private var shown: CatalogModel.State?
    private var lastFocused: MediaItem?

    init(model: CatalogModel, server: String?, onOpen: @escaping (MediaItem) -> Void, onLeave: @escaping () -> Void) {
        self.model = model
        self.server = server
        self.onOpen = onOpen
        self.onLeave = onLeave
        let layout = UICollectionViewFlowLayout()
        let sides = UIEdgeInsets(top: 0, left: Layout.safeSide, bottom: Layout.points(32), right: Layout.points(12))
        layout.minimumLineSpacing = Layout.points(4)
        layout.sectionInset = sides
        layout.itemSize = CGSize(width: Self.sideWidth - sides.left - sides.right, height: SideCell.height)
        groups = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(nibName: nil, bundle: nil)
        model.onChange = { [weak self] in self?.update() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        heading.font = .app(.headlineSmall)
        heading.textColor = UIColor(palette.text)
        heading.text = model.place.title
        facts.font = .app(.bodyMedium)
        facts.textColor = UIColor(palette.textMuted)
        status.font = .app(.bodyLarge)
        status.numberOfLines = 0
        status.textAlignment = .center
        problem.font = .app(.bodyLarge)
        problem.textColor = UIColor(palette.error)
        sort.isMain = false
        groups.register(SideCell.self, forCellWithReuseIdentifier: "group")
        groups.dataSource = self
        for v in [groups, list] {
            v.backgroundColor = .clear
            v.contentInsetAdjustmentBehavior = .never
            v.showsVerticalScrollIndicator = false
            v.delegate = self
        }
        let texts = UIStackView(arrangedSubviews: [heading, facts])
        texts.axis = .vertical
        let header = UIStackView(arrangedSubviews: [texts, sort])
        header.alignment = .bottom
        header.spacing = Layout.points(16)
        let center = UIStackView(arrangedSubviews: [status, retry])
        center.axis = .vertical
        center.alignment = .center
        center.spacing = Layout.points(16)
        for v in [list, groups, header, center, problem, again] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let page: UIView = view
        let side: UIView = groups
        let (top, end) = (Layout.points(32), Layout.safeSide)
        let edge = side.leadingAnchor.constraint(equalTo: page.leadingAnchor)
        sideEdge = edge
        // Without the categories beside them the titles keep the other pages' distance from the edge.
        let room = list.leadingAnchor.constraint(equalTo: side.trailingAnchor)
        listEdge = room
        NSLayoutConstraint.activate([
            edge,
            side.widthAnchor.constraint(equalToConstant: Self.sideWidth),
            side.topAnchor.constraint(equalTo: page.topAnchor, constant: top),
            side.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            header.topAnchor.constraint(equalTo: page.topAnchor, constant: top),
            header.leadingAnchor.constraint(equalTo: list.leadingAnchor, constant: Layout.points(16)),
            header.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -end),
            list.topAnchor.constraint(equalTo: header.bottomAnchor, constant: Layout.points(8)),
            room,
            list.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            center.centerXAnchor.constraint(equalTo: list.centerXAnchor),
            center.centerYAnchor.constraint(equalTo: list.centerYAnchor),
            center.widthAnchor.constraint(lessThanOrEqualTo: list.widthAnchor, multiplier: 0.8),
            again.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -end),
            again.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Layout.points(16)),
            problem.leadingAnchor.constraint(equalTo: list.leadingAnchor, constant: Layout.points(16)),
            problem.trailingAnchor.constraint(lessThanOrEqualTo: again.leadingAnchor, constant: -Layout.points(16)),
            problem.centerYAnchor.constraint(equalTo: again.centerYAnchor),
        ])
        // At the edge of the page while the categories are away.
        between = FocusStrip(in: page) { guide in
            [
                guide.leadingAnchor.constraint(equalTo: side.trailingAnchor),
                guide.widthAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.topAnchor.constraint(equalTo: page.topAnchor),
                guide.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            ]
        }
        under = FocusStrip.below(header, in: page)
        let server = server
        let poster = UICollectionView.CellRegistration<PosterCell, MediaItem> { cell, _, item in
            cell.titleLines = 2
            cell.show(item, server: server, detail: item.displayYear)
            cell.setPictures(shown: true)
        }
        source = ListSource<Int, MediaItem>(collectionView: list) { list, path, item in
            list.dequeueConfiguredReusableCell(using: poster, for: path, item: item)
        }
        update()
    }

    // MARK: Drawing

    private func update() {
        guard isViewLoaded else { return }
        let (state, old) = (model.state, shown)
        shown = state
        let items = state.list.items
        let palette = Theme.current.palette
        let total = state.list.total.flatMap { $0 > 0 ? "\($0) titles" : nil }
        facts.text = [state.group?.displayTitle, total].compactMap { $0 }.joined(separator: "  ·  ")
        sort.title = "Sort: \(state.sort.label)"
        sort.isHidden = state.groups.isEmpty

        let error = state.groupsError ?? (items.isEmpty ? state.error : nil)
        let isLoading = state.isLoadingGroups || state.isLoading || !state.list.hasLoaded
        status.text = error ?? (!items.isEmpty ? nil : isLoading ? Copy.loading : Copy.Catalog.empty)
        status.textColor = UIColor(error == nil ? palette.textMuted : palette.error)
        status.isHidden = status.text == nil
        retry.isHidden = error == nil
        problem.text = items.isEmpty ? nil : state.error
        again.isHidden = problem.text == nil
        list.contentInset.bottom = again.isHidden ? 0 : Layout.points(48)

        if state.groups != old?.groups {
            groups.reloadData()
        } else if state.category != old?.category {
            for path in groups.indexPathsForVisibleItems { fill(groups.cellForItem(at: path), path.item) }
        }
        if state.category != old?.category || state.sort != old?.sort {
            lastFocused = nil
            list.contentOffset = .zero
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, MediaItem>()
        snapshot.appendSections([0])
        snapshot.appendItems(items)
        source?.show(snapshot)
        updateStrips()
        (parent as? ShellViewController)?.pageChanged()
    }

    private func fill(_ cell: UICollectionViewCell?, _ i: Int) {
        guard model.state.groups.indices.contains(i) else { return }
        let group = model.state.groups[i]
        (cell as? SideCell)?.show(group.displayTitle, isPicked: group.id == model.state.category)
    }

    func setSide(shown isShown: Bool) {
        guard isShown != isSideShown else { return }
        isSideShown = isShown
        sideEdge?.constant = isShown ? 0 : -Self.sideWidth
        listEdge?.constant = isShown ? 0 : Layout.points(Design.sidePadding - 16)
        UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
            self.view.layoutIfNeeded()
        }
    }

    // MARK: Focus

    func handleBack() -> Bool {
        onLeave()
        return true
    }

    private var titles: [any UIFocusEnvironment] { !model.state.list.items.isEmpty ? [list] : retry.isHidden ? [] : [retry] }

    var entrance: [any UIFocusEnvironment] {
        if model.state.groups.isEmpty { return retry.isHidden ? [] : [retry] }
        return isSideShown || titles.isEmpty ? [groups] : titles
    }

    var isWaiting: Bool { model.state.groups.isEmpty && model.state.isLoadingGroups }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { leaving ?? entrance }

    var wayUp: (list: UIView, target: [any UIFocusEnvironment])? { (list, [sort]) }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        super.shouldUpdateFocus(in: context) && goesUp(context)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if groups.pathInFocus != nil { setSide(shown: true) }
        if list.pathInFocus != nil { setSide(shown: false) }
        updateStrips()
    }

    private func updateStrips() {
        if groups.pathInFocus != nil {
            between?.lead(to: titles)
            under?.lead(to: [])
        } else if let path = list.pathInFocus {
            between?.lead(to: path.item % Self.columns == 0 ? [groups] : [])
            under?.lead(to: [sort])
        } else {
            between?.lead(to: model.state.list.items.isEmpty && !model.state.groups.isEmpty ? [groups] : [])
            under?.lead(to: titles)
        }
    }
}

extension CatalogPage: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { model.state.groups.count }

    func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = view.dequeueReusableCell(withReuseIdentifier: "group", for: path)
        fill(cell, path.item)
        return cell
    }

    func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) {
        if view === groups {
            model.select(model.state.groups[path.item].id)
        } else if let item = source?.itemIdentifier(for: path) {
            onOpen(model.place.opened(item, in: model.state.category))
        }
    }

    func collectionView(_ view: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath) {
        if view === list, path.item >= model.state.list.items.count - CatalogModel.ahead { model.loadMore() }
    }

    func indexPathForPreferredFocusedView(in view: UICollectionView) -> IndexPath? {
        guard view.numberOfSections > 0, view.numberOfItems(inSection: 0) > 0 else { return nil }
        if view === groups { return IndexPath(item: model.state.groups.firstIndex { $0.id == model.state.category } ?? 0, section: 0) }
        return lastFocused.flatMap { source?.indexPath(for: $0) } ?? IndexPath(item: 0, section: 0)
    }

    func collectionView(_ view: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        if view === list, let path = context.nextFocusedIndexPath, let item = source?.itemIdentifier(for: path) { lastFocused = item }
    }
}
