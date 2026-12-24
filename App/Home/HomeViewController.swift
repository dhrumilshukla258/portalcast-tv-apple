import PortalCastCore
import UIKit

/// A page under the tabs.
@MainActor
protocol ShellPage: UIViewController {
    /// Back was used for something inside the page.
    func handleBack() -> Bool
    /// Focus comes from the tabs: where it lands. Empty when there is nothing to focus.
    var entrance: [any UIFocusEnvironment] { get }
    /// Still loading what focus belongs on; it tells the shell when that is there.
    var isWaiting: Bool { get }
}

extension ShellPage {
    var isWaiting: Bool { false }
}

/// Home, Movies or Series: chips, the hero, and rows of which the one in use sits right under it
/// (Android: ui/discover/DiscoverScreen.kt).
final class HomeViewController: UIViewController, ShellPage, ListUnderChips {
    private let model: HomeModel
    // Not `tab`: UIViewController has one of its own since tvOS 18.
    private let homeTab: HomeTab
    private let server: String?
    private let backdrop = HeroBackdrop(frame: .zero)
    private let chips = UIStackView()
    private let info = HeroInfo(frame: .zero)
    /// Shows the rows through a window as high as one of them.
    private let window = UIView()
    private let column = UIStackView()
    private var columnTop: NSLayoutConstraint?
    /// Under the hero, in the themes that have it.
    private let edge = EdgeLine.themed()
    private let status = UIStackView()
    private let statusText = UILabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.model.reload() }
    private let notice = PillLabel()
    private var above: FocusStrip?
    private var below: FocusStrip?
    private var underChips: FocusStrip?
    private var toFilters: FocusStrip?
    private var rows: [RowView] = []
    /// The row in use, at the top of the window; the first one until the viewer goes into the rows.
    private var current = 0
    private var hasBeenInRows = false
    private var hero: Hero?
    /// A row opened with "See all"; the filtered titles lie over it.
    private var rowGrid: TitleGrid?
    private var gridRow: String?
    private var filterGrid: TitleGrid?
    private var grid: TitleGrid? { filterGrid ?? rowGrid }
    private lazy var filtersButton = ActionButton(title: Copy.Home.filters) { [weak self] in self?.openFilters() }
    private let filtersState = FiltersState()
    private var filtersPanel: UIViewController?
    private var wanted: [any UIFocusEnvironment]?
    private var picker: UIViewController?

    private var onOpen: ((MediaItem) -> Void)?
    var onChip: ((HomeTab) -> Void)?
    var onOpenPerson: ((PersonHit) -> Void)?
    var onOpenCast: (() -> Void)?
    var onOpenCatalog: ((CatalogPlace) -> Void)?
    /// OK was held on a title: its menu.
    var onHold: ((TitleMenuTarget) -> Void)?

    init(app: AppEnvironment, server: String?, tab: HomeTab, onOpen: @escaping (MediaItem) -> Void) {
        homeTab = tab
        self.server = server
        model = HomeModel(api: app.portal, type: tab == .movies ? "movie" : tab == .series ? "series" : nil, shared: app.filters, homes: app.saved)
        super.init(nibName: nil, bundle: nil)
        self.onOpen = onOpen
        model.opener.onOpen = onOpen
        model.opener.onChange = { [weak self] in self?.update() }
        model.onChange = { [weak self] in self?.update() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let side = Layout.points(Design.sidePadding)
        chips.spacing = Layout.points(10)
        for section in HomeTab.sections {
            let chip = Chip(title: section.title, isOn: homeTab.isOn(section))
            chip.onSelect = { [weak self] in self?.onChip?(section) }
            chips.addArrangedSubview(chip)
        }
        window.clipsToBounds = true
        column.axis = .vertical
        column.spacing = Layout.points(Design.rowSpacing)
        statusText.font = .app(.bodyLarge)
        statusText.textAlignment = .center
        statusText.numberOfLines = 0
        status.axis = .vertical
        status.alignment = .center
        status.spacing = Layout.points(16)
        status.addArrangedSubview(statusText)
        status.addArrangedSubview(retry)
        notice.font = .app(.bodyLarge)
        notice.backgroundColor = UIColor(Theme.current.palette.surface)
        notice.layer.cornerRadius = Layout.points(8)
        notice.clipsToBounds = true
        notice.isHidden = true

        window.addSubview(column)
        for v in [backdrop, chips, filtersButton, info, window, status, notice] { view.addSubview(v) }
        for v in [backdrop, chips, filtersButton, info, window, column, status, notice] { v.translatesAutoresizingMaskIntoConstraints = false }
        if let edge {
            view.insertSubview(edge, belowSubview: notice)
            NSLayoutConstraint.activate([
                edge.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                edge.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                edge.bottomAnchor.constraint(equalTo: window.topAnchor),
            ])
        }
        let top = column.topAnchor.constraint(equalTo: window.topAnchor)
        columnTop = top
        let page: UIView = view
        NSLayoutConstraint.activate([
            backdrop.topAnchor.constraint(equalTo: page.topAnchor),
            backdrop.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            backdrop.widthAnchor.constraint(equalTo: page.widthAnchor, multiplier: 0.72),
            backdrop.heightAnchor.constraint(equalTo: page.heightAnchor, multiplier: 0.68),
            chips.topAnchor.constraint(equalTo: page.topAnchor, constant: Layout.points(14)),
            chips.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: side),
            filtersButton.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -side),
            filtersButton.centerYAnchor.constraint(equalTo: chips.centerYAnchor),
            window.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            window.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            window.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            window.heightAnchor.constraint(equalTo: page.heightAnchor, multiplier: 1 - Design.heroShare),
            info.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: side),
            info.widthAnchor.constraint(equalToConstant: Layout.points(620)),
            info.topAnchor.constraint(equalTo: chips.bottomAnchor),
            info.bottomAnchor.constraint(equalTo: window.topAnchor, constant: -Layout.points(8)),
            top,
            column.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: window.trailingAnchor),
            status.centerXAnchor.constraint(equalTo: page.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: page.centerYAnchor),
            status.widthAnchor.constraint(lessThanOrEqualTo: page.widthAnchor, multiplier: 0.7),
            notice.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -Layout.points(24)),
            notice.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Layout.points(24)),
        ])
        func strip(_ edge: @escaping (UILayoutGuide) -> NSLayoutConstraint) -> FocusStrip {
            FocusStrip(in: page) { guide in
                [
                    guide.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                    guide.trailingAnchor.constraint(equalTo: page.trailingAnchor),
                    guide.heightAnchor.constraint(equalToConstant: Layout.points(4)),
                    edge(guide),
                ]
            }
        }
        let window = window
        let chips = chips
        above = strip { $0.topAnchor.constraint(equalTo: window.topAnchor) }
        below = strip { $0.bottomAnchor.constraint(equalTo: window.bottomAnchor) }
        underChips = strip { $0.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Layout.points(8)) }
        toFilters = FocusStrip.between(chips, filtersButton, in: page)
        NotificationCenter.default.addObserver(forName: .titlesChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.titlesChanged() }
        }
        update()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.appear()
    }

    /// Back on screen, the pictures let go of in `viewDidDisappear` come again. Not earlier: the
    /// page has no window yet in `viewWillAppear`, and counts as far away.
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        updateNear()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        rows.forEach { $0.setNear(false) }
    }

    // MARK: Content

    private func contents() -> [RowView.Content] {
        let state = model.state
        var all: [RowView.Content] = []
        if !state.watching.isEmpty {
            all.append(.init(id: "watching", title: Copy.Home.continueWatching, kind: .wide, cards: state.watching.map(Card.watching)))
        }
        var titles = state.visibleRows.map { row in
            RowView.Content(id: row.id, title: row.title, kind: .posters, cards: Self.cards(of: row, hidden: state.hidden))
        }
        if state.people.count >= HomeRules.castMin {
            let cast = RowView.Content(id: "cast", title: Copy.Home.cast, kind: .faces, cards: state.people.map(Card.face) + [.seeAll])
            titles.insert(cast, at: min(HomeRules.castAfterRows, titles.count))
        }
        return all + titles
    }

    private static func cards(of row: HomeRow, hidden: Set<String>) -> [Card] {
        if !row.isLoaded { return (0..<7).map(Card.empty) }
        let shown = row.items.filter { !hidden.contains(HomeRules.key(of: $0)) }
        return shown.map(Card.title) + (row.items.count >= HomeRules.seeAllFrom ? [.seeAll] : [])
    }

    private func update() {
        guard isViewLoaded else { return }
        let state = model.state
        let palette = Theme.current.palette
        let next = contents()
        // While a reload has nothing yet, what is there stays.
        if !(state.isLoading && next.isEmpty && !rows.isEmpty) { show(next) }

        let filters = state.filtered?.filter
        let count = filters?.activeCount ?? 0
        filtersButton.title = count > 0 ? "\(Copy.Home.filters) · \(count)" : Copy.Home.filters
        filtersButton.isMain = count > 0
        if filtersState.facets != state.facets { filtersState.facets = state.facets }
        let set = filters ?? DiscoverFilter(type: model.type)
        if filtersState.filter != set { filtersState.filter = set }
        updateFilterGrid()

        status.isHidden = !rows.isEmpty || grid != nil
        statusText.text = state.isLoading ? Copy.loading : state.error ?? state.hint ?? Copy.Home.nothingYet
        statusText.textColor = UIColor(state.error != nil && !state.isLoading ? palette.error : palette.textMuted)
        retry.isHidden = state.isLoading || state.error == nil

        let opening = model.opener.state
        notice.text = opening.isOpening ? Copy.Home.opening : opening.error
        notice.textColor = UIColor(opening.error == nil ? palette.text : palette.error)
        notice.isHidden = notice.text == nil

        if hero == nil || (grid == nil && !isFocusInRows) { show(fallbackHero) }
        if let gridRow, let row = state.rows.first(where: { $0.id == gridRow }) {
            rowGrid?.show(row.items.filter { !state.hidden.contains(HomeRules.key(of: $0)) })
        }
        #if DEBUG
        if !state.isLoading, !rows.isEmpty { Measures.homeIsShown { [weak self] in self?.filtersButton.accessibilityValue = $0 } }
        #endif
        updatePicker()
        updateNear()
        updateStrips()
    }

    /// Keeps the views of rows that stay, so that focus and place in them stay too.
    private func show(_ contents: [RowView.Content]) {
        // The rows come in any order, Continue Watching sometimes last though it is the first row:
        // only a row the viewer chose stays in use when others come in above it.
        let inUse = hasBeenInRows && rows.indices.contains(current) ? rows[current].content.id : nil
        var old = Dictionary(rows.map { ($0.content.id, $0) }, uniquingKeysWith: { a, _ in a })
        let width = Design.homePosterWidth(
            rowsHeight: Double(rowsHeight) / Design.pointsPerDp, overhang: Theme.current.style.cards.posterOverhang
        )
        rows = contents.map { content in
            if let row = old.removeValue(forKey: content.id), row.content.kind == content.kind {
                if row.content != content { row.show(content) }
                return row
            }
            return makeRow(content, posterWidth: width)
        }
        old.values.forEach { $0.removeFromSuperview() }
        for (i, row) in rows.enumerated() where !(column.arrangedSubviews.indices.contains(i) && column.arrangedSubviews[i] === row) {
            column.insertArrangedSubview(row, at: i)
        }
        current = inUse.flatMap { id in rows.firstIndex { $0.content.id == id } } ?? min(current, max(rows.count - 1, 0))
        pin(animated: false)
    }

    /// The page may not have its size yet when it is first filled.
    private var rowsHeight: CGFloat {
        let height = view.bounds.height > 0 ? view.bounds.height : Layout.points(540 - Design.tabBarHeight)
        return height * CGFloat(1 - Design.heroShare)
    }

    private func makeRow(_ content: RowView.Content, posterWidth: Double) -> RowView {
        let row = RowView(content: content, posterWidth: posterWidth, server: server)
        row.onSelect = { [weak self, weak row] card in
            guard let self, let row else { return }
            self.select(card, in: row)
        }
        row.onFocus = { [weak self, weak row] card in
            guard let self, let row else { return }
            self.focused(card, in: row)
        }
        row.onHold = { [weak self] card in
            switch card {
            case .watching(let entry): self?.onHold?(TitleMenuTarget(item: entry.target, continueCard: entry.id))
            case .title(let item): self?.onHold?(TitleMenuTarget(item: item))
            case .face, .seeAll, .empty: break
            }
        }
        row.onNearEnd = { [weak self, weak row] in
            guard let self, let row else { return }
            self.model.rowNearsItsEnd(row.content.id)
        }
        return row
    }

    private func select(_ card: Card, in row: RowView) {
        switch card {
        // Its page has Resume, so nothing is looked up first.
        case .watching(let entry): onOpen?(entry.target)
        case .title(let item): model.opener.open(item)
        case .face(let person): onOpenPerson?(person)
        case .seeAll:
            if row.content.kind == .faces { onOpenCast?() } else { openGrid(of: row.content.id) }
        case .empty: break
        }
    }

    // MARK: Hero

    private var fallbackHero: Hero? {
        if let entry = model.state.watching.first { return Hero(entry) }
        return model.state.visibleRows.first { !$0.items.isEmpty }?.items.first.map { Hero($0) }
    }

    private func show(_ hero: Hero?) {
        guard hero != self.hero else { return }
        self.hero = hero
        info.show(hero, server: server)
        view.layoutIfNeeded()
        backdrop.show(ImageAddress.downsized(ImageAddress.resolved(hero?.item.heroArtPath, server: server), to: ImageAddress.hero))
    }

    // MARK: Focus

    private var isFocusInRows: Bool {
        guard let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView else { return false }
        return focused.isDescendant(of: window)
    }

    private func focused(_ card: Card, in row: RowView) {
        hasBeenInRows = true
        switch card {
        case .watching(let entry): show(Hero(entry))
        case .title(let item): show(Hero(item))
        case .face, .seeAll, .empty: break
        }
        guard let i = rows.firstIndex(where: { $0 === row }), i != current else { return }
        current = i
        pin(animated: true)
        updateNear()
    }

    /// The row in use goes to the top of the window.
    private func pin(animated: Bool) {
        view.layoutIfNeeded()
        let top = rows.indices.contains(current) ? rows[current].frame.minY : 0
        guard columnTop?.constant != -top else { return }
        columnTop?.constant = -top
        guard animated else { return view.layoutIfNeeded() }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
            self.view.layoutIfNeeded()
        }
    }

    /// Loads the rows that come next, and keeps pictures only around the one in use.
    private func updateNear() {
        for (i, row) in rows.enumerated() {
            row.setNear(viewIfLoaded?.window != nil && abs(i - current) <= 2)
            if i <= current + 2 { model.rowCameNear(row.content.id) }
        }
    }

    /// Of its grids only: the rows have strips of their own.
    var wayUp: (list: UIView, target: [any UIFocusEnvironment])? { grid.map { ($0, Array(chips.arrangedSubviews.prefix(1))) } }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        super.shouldUpdateFocus(in: context) && goesUp(context)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        wanted = nil
        updateStrips()
    }

    /// Up and Down between chips, rows and tabs: the next row lies outside what is seen, so the
    /// focus engine would not find it.
    private func updateStrips() {
        let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem
        toFilters?.lead(to: chips.holds(focused) ? [filtersButton] : filtersButton.isFocused ? Array(chips.arrangedSubviews.suffix(1)) : [])
        guard grid == nil else {
            for strip in [above, below, underChips] { strip?.lead(to: []) }
            // Up from the first titles goes to the chips: the strip lies on that way too.
            if let grid { underChips?.lead(to: isFocusIn(grid) ? Array(chips.arrangedSubviews.prefix(1)) : grid.isEmpty ? [] : [grid]) }
            return
        }
        if isFocusInRows {
            above?.lead(to: current > 0 ? [rows[current - 1]] : Array(chips.arrangedSubviews.prefix(1)))
            below?.lead(to: current + 1 < rows.count ? [rows[current + 1]] : [])
            underChips?.lead(to: [])
        } else {
            above?.lead(to: [])
            below?.lead(to: [])
            underChips?.lead(to: rows.indices.contains(current) ? [rows[current]] : retry.isHidden ? [] : [retry])
        }
    }

    var entrance: [any UIFocusEnvironment] { [chips] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let leaving { return leaving }
        if let wanted { return wanted }
        if let grid { return grid.isEmpty ? [filtersButton] : [grid] }
        if rows.indices.contains(current) { return [rows[current]] }
        return retry.isHidden ? [chips] : [retry]
    }

    /// After a chip changed the section, the same chip has the focus.
    func focus(chip: HomeTab) {
        loadViewIfNeeded()
        guard let i = HomeTab.sections.firstIndex(of: chip) else { return }
        wanted = [chips.arrangedSubviews[i]]
    }

    /// Back from the categories: on the button they were opened from.
    func focusFilters() { wanted = [filtersButton] }

    // MARK: See all, versions, Back

    private func openGrid(of id: String) {
        guard let row = model.state.rows.first(where: { $0.id == id }) else { return }
        let grid = makeGrid(title: row.title) { [weak self] in self?.model.rowNearsItsEnd(id) }
        rowGrid = grid
        gridRow = id
        updateGrids()
        grid.show(row.items.filter { !model.state.hidden.contains(HomeRules.key(of: $0)) })
        view.layoutIfNeeded()
        moveFocus(to: [grid])
    }

    private func makeGrid(title: String, onNearEnd: @escaping () -> Void) -> TitleGrid {
        let grid = TitleGrid(title: title, server: server)
        grid.onSelect = { [weak self] in self?.model.opener.open($0) }
        grid.onFocus = { [weak self] in self?.show(Hero($0)) }
        grid.onHold = { [weak self] in self?.onHold?(TitleMenuTarget(item: $0)) }
        grid.onNearEnd = onNearEnd
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(grid, belowSubview: notice)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Layout.points(4)),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        return grid
    }

    /// The rows and the hero's words make room for a grid.
    private func updateGrids() {
        rowGrid?.isHidden = filterGrid != nil
        info.alpha = grid == nil ? 1 : 0
        window.isHidden = grid != nil
        edge?.isHidden = grid != nil
    }

    func handleBack() -> Bool {
        if filterGrid != nil {
            model.clearFilters()
            return true
        }
        guard let rowGrid else { return false }
        rowGrid.removeFromSuperview()
        self.rowGrid = nil
        gridRow = nil
        updateGrids()
        // The row goes back to its last card, "See all".
        moveFocus(to: underGrids)
        return true
    }

    private var underGrids: [any UIFocusEnvironment] {
        if let grid { return [grid] }
        return rows.indices.contains(current) ? [rows[current]] : [chips]
    }

    private func isFocusIn(_ grid: TitleGrid) -> Bool { grid.holds(UIFocusSystem.focusSystem(for: view)?.focusedItem) }

    // MARK: Filters

    private func updateFilterGrid() {
        guard let filtered = model.state.filtered else {
            guard let old = filterGrid else { return }
            let hadFocus = isFocusIn(old)
            old.removeFromSuperview()
            filterGrid = nil
            updateGrids()
            if hadFocus { moveFocus(to: underGrids) }
            return
        }
        let grid = filterGrid ?? makeGrid(title: "") { [weak self] in self?.model.filteredNearsItsEnd() }
        if filterGrid == nil {
            filterGrid = grid
            updateGrids()
            view.layoutIfNeeded()
        }
        grid.show(filtered, hidden: model.state.hidden)
    }

    private func openFilters() {
        guard filtersPanel == nil, presentedViewController == nil else { return }
        let panel = FiltersPanel.controller(
            state: filtersState, type: model.type, onApply: { [weak self] in self?.model.apply($0) },
            onSource: { [weak self] in self?.leaveFilters(for: $0) }, onClose: { [weak self] in self?.closeFilters() }
        )
        filtersPanel = panel
        present(panel, animated: true)
    }

    /// The filters stay set; focus is on their button again.
    private func closeFilters() {
        guard let panel = filtersPanel else { return }
        filtersPanel = nil
        wanted = [filtersButton]
        panel.dismiss(animated: true) { [weak self] in
            guard let self else { return }
            self.moveFocus(to: [self.filtersButton])
        }
    }

    private func leaveFilters(for place: CatalogPlace) {
        guard let panel = filtersPanel else { return }
        filtersPanel = nil
        panel.dismiss(animated: false) { [weak self] in self?.onOpenCatalog?(place) }
    }

    private func moveFocus(to targets: [any UIFocusEnvironment]) {
        wanted = targets
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        updateStrips()
    }

    private func updatePicker() {
        guard let versions = model.opener.state.versions else {
            picker?.dismiss(animated: true)
            picker = nil
            return
        }
        guard picker == nil else { return }
        let picker = VersionPicker.controller(
            versions: versions, server: server, onPick: { [weak self] in self?.model.opener.pick($0) },
            onDismiss: { [weak self] in self?.model.opener.dismissVersions() }
        )
        self.picker = picker
        present(picker, animated: true)
    }
}
