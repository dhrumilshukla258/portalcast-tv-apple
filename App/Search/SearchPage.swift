import PortalCastCore
import UIKit

/// Search: the field, what to look in, and the results; "All" shows a row of each kind (Android:
/// ui/search/SearchScreen.kt).
final class SearchPage: UIViewController, ShellPage, ListUnderChips {
    /// Channels shown under "All"; the Live TV filter has them all.
    private static let fewChannels = 5
    private static let columns = 6

    private enum Part: String { case people, featured, movies, series, live }

    /// One card. Its texts are part of it: a title that got another version is another card.
    private enum Card: Hashable {
        case person(PersonHit)
        case credit(MediaItem)
        case group(isSeries: Bool, key: String, item: MediaItem, label: String?)
        case channel(Channel)
    }

    let model: SearchModel
    /// OK was held on a title: its menu.
    var onHold: ((TitleMenuTarget) -> Void)?
    private let app: AppEnvironment
    private let server: String?
    private let onOpenPerson: (PersonHit) -> Void
    private let field = UITextField()
    private let filters = UIStackView()
    private var filterButtons: [SearchModel.Filter: ActionButton] = [:]
    private let recentTitle = UILabel()
    private let recent = UIStackView()
    private let status = UILabel()
    private let notice = PillLabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.model.submit() }
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var source: ListSource<String, Card>?
    private var parts: [Part] = []
    private var titles: [String: String] = [:]
    private var shownFor: (query: String?, filter: SearchModel.Filter)?
    private var shownRecent: [String] = []
    /// Where focus goes when it comes back to the results; another search or filter starts at its first.
    private var lastFocused: Card?
    private var under: FocusStrip?
    /// From the field, which is wider than the filters, to the one in use and not to the one below its middle.
    private var underField: FocusStrip?
    private var picker: UIViewController?
    private var nowMs = GuideClock.nowMs

    init(app: AppEnvironment, server: String?, onOpen: @escaping (MediaItem) -> Void, onOpenPerson: @escaping (PersonHit) -> Void) {
        self.app = app
        self.server = server
        self.onOpenPerson = onOpenPerson
        model = SearchModel(api: app.portal, defaults: app.defaults)
        super.init(nibName: nil, bundle: nil)
        model.onOpen = onOpen
        model.opener.onOpen = onOpen
        model.onChange = { [weak self] in self?.update() }
        model.opener.onChange = { [weak self] in self?.update() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    /// From Sports: this channel, among Live TV only.
    func findChannel(_ query: String) {
        loadViewIfNeeded()
        model.set(filter: .live, remembers: false)
        model.submit(query)
        field.text = query
    }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        field.font = .app(.bodyLarge)
        field.accessibilityLabel = Copy.Search.field
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.delegate = self
        field.addTarget(self, action: #selector(typed), for: .editingChanged)
        filters.spacing = Layout.points(12)
        for filter in SearchModel.Filter.allCases {
            let button = ActionButton(title: filter.title) { [weak self] in self?.model.set(filter: filter) }
            filterButtons[filter] = button
            filters.addArrangedSubview(button)
        }
        recentTitle.text = Copy.Search.recent
        recentTitle.font = .app(.titleMedium, .medium)
        recentTitle.textColor = UIColor(palette.textMuted)
        recent.spacing = Layout.points(12)
        status.font = .app(.bodyLarge)
        status.numberOfLines = 0
        notice.font = .app(.bodyLarge)
        notice.backgroundColor = UIColor(palette.surface)
        notice.layer.cornerRadius = Layout.points(8)
        notice.clipsToBounds = true
        list.backgroundColor = .clear
        list.contentInsetAdjustmentBehavior = .never
        list.showsVerticalScrollIndicator = false
        list.delegate = self
        list.addGestureRecognizer(HoldRecognizer { [weak self] in
            guard let self, let path = self.list.pathInFocus else { return }
            switch self.source?.itemIdentifier(for: path) {
            case .credit(let item), .group(_, _, let item, _): self.onHold?(TitleMenuTarget(item: item))
            default: break
            }
        })
        for v in [list, field, filters, recentTitle, recent, status, retry, notice] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let page: UIView = view
        let side = Layout.points(40)
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: page.topAnchor, constant: Layout.points(20)),
            field.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: side),
            field.widthAnchor.constraint(equalToConstant: Layout.points(640)),
            field.heightAnchor.constraint(equalToConstant: Layout.points(44)),
            filters.topAnchor.constraint(equalTo: field.bottomAnchor, constant: Layout.points(14)),
            filters.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            list.topAnchor.constraint(equalTo: filters.bottomAnchor, constant: Layout.points(8)),
            list.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            recentTitle.topAnchor.constraint(equalTo: filters.bottomAnchor, constant: Layout.points(20)),
            recentTitle.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            recent.topAnchor.constraint(equalTo: recentTitle.bottomAnchor, constant: Layout.points(16)),
            recent.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            status.topAnchor.constraint(equalTo: filters.bottomAnchor, constant: Layout.points(32)),
            status.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: page.trailingAnchor, constant: -side),
            retry.topAnchor.constraint(equalTo: status.bottomAnchor, constant: Layout.points(16)),
            retry.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            notice.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -Layout.points(24)),
            notice.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Layout.points(24)),
        ])
        let input: UIView = field
        underField = FocusStrip(in: page) { guide in
            [
                guide.topAnchor.constraint(equalTo: input.bottomAnchor, constant: Layout.points(4)),
                guide.heightAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                guide.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            ]
        }
        let edge: UIView = filters
        under = FocusStrip(in: page) { guide in
            [
                guide.topAnchor.constraint(equalTo: edge.bottomAnchor, constant: Layout.points(3)),
                guide.heightAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                guide.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            ]
        }
        makeSource()
        update()
    }

    /// The posters are as high as leaves room for a whole row with its texts.
    private var rowPosterWidth: CGFloat {
        let texts = 28 + 8 + 24 + TextSize.bodyMedium.lineHeight + TextSize.bodySmall.lineHeight + 16
        let room = Double(list.bounds.height) / Design.pointsPerDp - 40 - texts
        return Layout.points(min(max(room / (1.5 * 1.06), 90), 150)).rounded(.down)
    }

    private func makeLayout() -> UICollectionViewLayout {
        let configuration = UICollectionViewCompositionalLayoutConfiguration.ownEdges()
        configuration.interSectionSpacing = Layout.points(8)
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, environment in
            guard let self, self.parts.indices.contains(index) else { return nil }
            return self.section(for: self.parts[index], width: environment.container.contentSize.width)
        }, configuration: configuration)
    }

    private func section(for part: Part, width: CGFloat) -> NSCollectionLayoutSection {
        let isAll = model.state.filter == .all
        let side = Layout.points(44)
        func size(_ width: CGFloat, _ height: CGFloat) -> NSCollectionLayoutSize {
            NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(height))
        }
        /// Cards side by side: one row that goes on sideways, or as many as fit.
        func cards(_ card: CGSize, gap: CGFloat, across: Int) -> NSCollectionLayoutSection {
            let item = NSCollectionLayoutItem(layoutSize: size(card.width, card.height))
            let group: NSCollectionLayoutGroup
            if isAll {
                group = .horizontal(layoutSize: size(card.width, card.height), subitems: [item])
            } else {
                group = .horizontal(layoutSize: size(width - 2 * side, card.height), repeatingSubitem: item, count: across)
                group.interItemSpacing = .fixed(gap)
            }
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = isAll ? gap : Layout.points(24)
            if isAll { section.orthogonalScrollingBehavior = .continuous }
            return section
        }
        let section: NSCollectionLayoutSection
        switch part {
        case .people:
            let face = Layout.points(Design.faceSize)
            let height = face + Layout.points(8 + 2 * TextSize.bodySmall.lineHeight)
            let gap = Layout.points(16)
            section = cards(CGSize(width: face, height: height), gap: gap, across: max(Int((width - 2 * side + gap) / (face + gap)), 1))
        case .featured, .movies, .series:
            let gap = Layout.points(20)
            let poster = isAll ? rowPosterWidth : ((width - 2 * side - gap * CGFloat(Self.columns - 1)) / CGFloat(Self.columns)).rounded(.down)
            section = cards(CGSize(width: poster, height: PosterCell.height(width: poster, hasDetail: true)), gap: gap, across: Self.columns)
        case .live:
            let row = size(width - 2 * side, ChannelCell.height)
            section = NSCollectionLayoutSection(group: .vertical(layoutSize: row, subitems: [NSCollectionLayoutItem(layoutSize: row)]))
            section.interGroupSpacing = Layout.points(8)
        }
        section.contentInsets = NSDirectionalEdgeInsets(top: Layout.points(10), leading: side, bottom: Layout.points(isAll ? 4 : 40), trailing: side)
        if isAll {
            section.boundarySupplementaryItems = [NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(Layout.points(28))),
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top
            )]
        }
        return section
    }

    private func makeSource() {
        let server = server
        let poster = UICollectionView.CellRegistration<PosterCell, (MediaItem, String?)> { cell, _, content in
            cell.show(content.0, server: server, detail: content.1)
            cell.setPictures(shown: true)
        }
        let face = UICollectionView.CellRegistration<FaceCell, PersonHit> { cell, _, person in
            cell.show(person, server: server)
            cell.detail.text = person.line
            cell.setPictures(shown: true)
        }
        let channel = UICollectionView.CellRegistration<ChannelCell, Channel> { [weak self] cell, _, channel in
            cell.show(channel, isFavourite: false, server: server)
            guard let self else { return }
            cell.show(self.model.guide.nowNext(channel.id, at: self.nowMs), at: self.nowMs)
        }
        source = ListSource<String, Card>(collectionView: list) { list, path, card in
            switch card {
            case .person(let person): return list.dequeueConfiguredReusableCell(using: face, for: path, item: person)
            case .credit(let item): return list.dequeueConfiguredReusableCell(using: poster, for: path, item: (item, item.displayYear))
            case .group(_, _, let item, let label): return list.dequeueConfiguredReusableCell(using: poster, for: path, item: (item, label))
            case .channel(let item): return list.dequeueConfiguredReusableCell(using: channel, for: path, item: item)
            }
        }
        let header = UICollectionView.SupplementaryRegistration<RowHeader>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] view, _, path in
            guard let self, self.parts.indices.contains(path.section) else { return }
            view.show(self.titles[self.parts[path.section].rawValue])
        }
        source?.supplementaryViewProvider = { list, _, path in list.dequeueConfiguredReusableSupplementary(using: header, for: path) }
    }

    // MARK: Drawing

    private func update() {
        guard isViewLoaded else { return }
        let state = model.state
        if field.text != state.query, !field.isEditing { field.text = state.query }
        for (filter, button) in filterButtons {
            button.title = state.label(of: filter)
            button.isMain = filter == state.filter
        }
        let hasResults = state.searched != nil && state.error == nil && !state.isEmpty
        let isStart = state.searched == nil && !state.isLoading
        // The one that was pressed keeps the focus until there are results to go to.
        let isWaiting = state.searched == nil && !recent.isHidden && recent.holds(UIFocusSystem.focusSystem(for: view)?.focusedItem)
        showRecent(isStart || isWaiting ? state.recent : [])
        showResults(hasResults ? state : nil)

        let palette = Theme.current.palette
        let nothing: String? = !hasResults ? nil : parts.isEmpty ? Self.emptyText(state.filter) : nil
        if isStart {
            status.text = state.recent.isEmpty ? Copy.Search.start : nil
        } else if isWaiting {
            status.text = nil
        } else if state.searched == nil {
            status.text = Copy.Search.searching
        } else {
            status.text = state.error ?? nothing ?? (hasResults ? nil : "Nothing found for \"\(state.searched ?? "")\".")
        }
        status.isHidden = status.text == nil
        status.textColor = UIColor(state.error == nil ? palette.textMuted : palette.error)
        retry.isHidden = state.error == nil

        let opening = model.opener.state
        notice.text = opening.isOpening ? Copy.Home.opening : opening.error
        notice.textColor = UIColor(opening.error == nil ? palette.text : palette.error)
        notice.isHidden = notice.text == nil
        updatePicker()
        updateStrip()
    }

    private static func emptyText(_ filter: SearchModel.Filter) -> String? {
        switch filter {
        case .all: return nil
        case .movies: return "No movies found."
        case .series: return "No series found."
        case .people: return "No cast found."
        case .live: return "No channels found."
        }
    }

    private func showRecent(_ terms: [String]) {
        recentTitle.isHidden = terms.isEmpty
        recent.isHidden = terms.isEmpty
        guard terms != shownRecent else { return }
        shownRecent = terms
        recent.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for term in terms {
            let button = ActionButton(title: term) { [weak self] in self?.model.submit(term) }
            button.isMain = false
            recent.addArrangedSubview(button)
        }
    }

    private func showResults(_ state: SearchModel.State?) {
        list.isHidden = state == nil
        guard let state else {
            guard !parts.isEmpty else { return }
            parts = []
            source?.show(NSDiffableDataSourceSnapshot<String, Card>())
            return
        }
        var all: [(part: Part, title: String, cards: [Card])] = []
        func add(_ part: Part, _ title: String, _ cards: [Card]) {
            var seen: Set<Card> = []
            let own = cards.filter { seen.insert($0).inserted }
            if !own.isEmpty { all.append((part, title, own)) }
        }
        func addPeople() {
            add(.people, "\(Copy.Home.cast) · \(state.people.count)", state.people.map(Card.person))
            if let f = state.featured, state.filter == .all { add(.featured, "Movies & series with \(f.name)", f.credits.map(Card.credit)) }
        }
        func addTitles(_ part: Part, _ name: String, _ section: SearchModel.Section, isSeries: Bool) {
            add(part, "\(name) · \(section.groups.count)\(section.hasMore ? "+" : "")", section.groups.map {
                Card.group(isSeries: isSeries, key: $0.key, item: $0.display, label: $0.label)
            })
        }
        func addChannels(_ channels: ArraySlice<Channel>) {
            add(.live, "\(HomeTab.live.title) · \(state.channels.count)", channels.map(Card.channel))
        }
        switch state.filter {
        case .all:
            if state.isPeopleFirst { addPeople() }
            addTitles(.movies, HomeTab.movies.title, state.movies, isSeries: false)
            addTitles(.series, HomeTab.series.title, state.series, isSeries: true)
            if !state.isPeopleFirst { addPeople() }
            addChannels(state.channels.prefix(Self.fewChannels))
        case .movies: addTitles(.movies, HomeTab.movies.title, state.movies, isSeries: false)
        case .series: addTitles(.series, HomeTab.series.title, state.series, isSeries: true)
        case .people: addPeople()
        case .live: addChannels(state.channels[...])
        }
        nowMs = GuideClock.nowMs
        parts = all.map { $0.part }
        titles = Dictionary(all.map { ($0.part.rawValue, $0.title) }, uniquingKeysWith: { a, _ in a })
        var snapshot = NSDiffableDataSourceSnapshot<String, Card>()
        for section in all {
            snapshot.appendSections([section.part.rawValue])
            snapshot.appendItems(section.cards)
        }
        source?.show(snapshot)
        // Another search or filter starts at its top; a page more leaves the place.
        if shownFor?.query != state.searched || shownFor?.filter != state.filter {
            list.collectionViewLayout.invalidateLayout()
            list.setContentOffset(.zero, animated: false)
            lastFocused = nil
        }
        shownFor = (state.searched, state.filter)
        for path in list.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) {
            let header = list.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: path) as? RowHeader
            if parts.indices.contains(path.section) { header?.show(titles[parts[path.section].rawValue]) }
        }
        for case let cell as ChannelCell in list.visibleCells {
            if let path = list.indexPath(for: cell), case .channel(let channel)? = source?.itemIdentifier(for: path) {
                cell.show(model.guide.nowNext(channel.id, at: nowMs), at: nowMs)
            }
        }
    }

    private func updatePicker() {
        let versions = model.state.versions ?? model.opener.state.versions
        guard let versions else {
            picker?.dismiss(animated: true)
            picker = nil
            return
        }
        guard picker == nil else { return }
        let isCredit = model.state.versions == nil
        let picker = VersionPicker.controller(
            versions: versions, server: server,
            onPick: { [weak self] in if isCredit { self?.model.opener.pick($0) } else { self?.model.pick($0) } },
            onDismiss: { [weak self] in if isCredit { self?.model.opener.dismissVersions() } else { self?.model.dismissVersions() } }
        )
        self.picker = picker
        present(picker, animated: true)
    }

    // MARK: Focus

    func handleBack() -> Bool { false }

    var entrance: [any UIFocusEnvironment] { [field] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { leaving ?? (parts.isEmpty ? [field] : [list, field]) }

    private var pickedFilter: [any UIFocusEnvironment] { filterButtons[model.state.filter].map { [$0] } ?? [] }

    var wayUp: (list: UIView, target: [any UIFocusEnvironment])? { (list, pickedFilter) }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        super.shouldUpdateFocus(in: context) && goesUp(context)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateStrip()
    }

    /// Up from the first row leads to the filter in use, wherever the card was; Down from any filter
    /// to the results.
    private func updateStrip() {
        let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem
        // On tvOS's white shape with focus, on the page's dark ground without.
        let hint = field.holds(focused) ? UIColor(white: 0, alpha: 0.5) : UIColor(Theme.current.palette.textMuted)
        field.attributedPlaceholder = NSAttributedString(string: Copy.Search.hint, attributes: [.foregroundColor: hint])
        let filter = pickedFilter
        underField?.lead(to: field.holds(focused) ? filter : filters.holds(focused) ? [field] : [])
        if filters.holds(focused) {
            under?.lead(to: !parts.isEmpty ? [list] : !retry.isHidden ? [retry] : recent.isHidden ? [] : [recent])
        } else if let cell = focused as? UICollectionViewCell, let path = list.indexPath(for: cell) {
            let isFirst = path.section == 0 && (model.state.filter == .all || path.item < firstRowCount)
            under?.lead(to: isFirst ? filter : [])
        } else {
            under?.lead(to: recent.holds(focused) || retry.holds(focused) ? filter : [])
        }
    }

    /// How many cards lie in the first row of a grid.
    private var firstRowCount: Int {
        guard let y = list.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame.minY else { return 1 }
        return (0..<list.numberOfItems(inSection: 0)).prefix { list.layoutAttributesForItem(at: IndexPath(item: $0, section: 0))?.frame.minY == y }.count
    }
}

extension SearchPage: UITextFieldDelegate {
    @objc private func typed() { model.set(query: field.text ?? "") }

    /// The keyboard was closed with its Search key.
    func textFieldDidEndEditing(_ field: UITextField, reason: UITextField.DidEndEditingReason) {
        model.set(query: field.text ?? "")
        if reason == .committed { model.submit() }
    }

    func textFieldShouldReturn(_ field: UITextField) -> Bool {
        field.resignFirstResponder()
        return true
    }
}

extension SearchPage: UICollectionViewDelegate {
    func indexPathForPreferredFocusedView(in list: UICollectionView) -> IndexPath? {
        if let lastFocused, let path = source?.indexPath(for: lastFocused) { return path }
        return parts.isEmpty ? nil : IndexPath(item: 0, section: 0)
    }

    func collectionView(_ list: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        if let path = context.nextFocusedIndexPath, let card = source?.itemIdentifier(for: path) { lastFocused = card }
    }

    func collectionView(_ list: UICollectionView, didSelectItemAt path: IndexPath) {
        switch source?.itemIdentifier(for: path) {
        case .person(let person):
            model.remember()
            onOpenPerson(person)
        case .credit(let item): model.open(credit: item)
        case .group(let isSeries, let key, _, _):
            let section = isSeries ? model.state.series : model.state.movies
            if let group = section.groups.first(where: { $0.key == key }) { model.open(group) }
        case .channel(let channel):
            navigationController?.pushViewController(app.makePlayer(for: model.play(channel)), animated: true)
        case nil: break
        }
    }

    func collectionView(_ list: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath) {
        guard parts.indices.contains(path.section), path.item >= list.numberOfItems(inSection: path.section) - HomeRules.pageAhead else { return }
        switch parts[path.section] {
        case .movies: model.loadMore(series: false)
        case .series: model.loadMore(series: true)
        case .people, .featured, .live: break
        }
    }

    /// Under "All" the row in use goes to the top, its heading too: the texts under the posters would lie
    /// below the screen.
    func scrollViewWillEndDragging(_ view: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard view === list, model.state.filter == .all, let cell = UIFocusSystem.focusSystem(for: list)?.focusedItem as? UICollectionViewCell,
              let path = list.indexPath(for: cell), parts.indices.contains(path.section), parts[path.section] != .live,
              let header = list.layoutAttributesForSupplementaryElement(
                  ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: path.section)
              ) else { return }
        let end = max(list.contentSize.height - list.bounds.height, 0)
        targetContentOffset.pointee.y = min(header.frame.minY, end)
    }
}

/// A row's heading in a list.
final class RowHeader: UICollectionReusableView {
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        // A theme with headings of its own draws them as large as Android's.
        let style = Theme.current.style
        label.font = .app(style.headingWeight == nil ? .titleMedium : .titleLarge, UIFont.Weight(style.heading(.medium).weight))
        label.textColor = UIColor(Theme.current.palette.text)
        addSubview(label)
    }

    func show(_ title: String?) { label.setText(title, tracking: Theme.current.style.heading(.medium).tracking) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
    }
}
