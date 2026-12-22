import PortalCastCore
import UIKit

/// A page under the tabs.
@MainActor
protocol ShellPage: UIViewController {
    /// Back was used for something inside the page.
    func handleBack() -> Bool
    /// Focus comes from the tabs: where it lands. Empty when there is nothing to focus.
    var entrance: [any UIFocusEnvironment] { get }
}

/// Home, Movies or Series: chips, the hero, and rows of which the one in use sits right under it
/// (Android: ui/discover/DiscoverScreen.kt).
final class HomeViewController: UIViewController, ShellPage {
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
    private let status = UIStackView()
    private let statusText = UILabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.model.reload() }
    private let notice = PillLabel()
    private var above: FocusStrip?
    private var below: FocusStrip?
    private var underChips: FocusStrip?
    private var rows: [RowView] = []
    /// The row in use, at the top of the window; the first one until the viewer goes into the rows.
    private var current = 0
    private var hasBeenInRows = false
    private var hero: Hero?
    private var grid: TitleGrid?
    private var gridRow: String?
    private var wanted: [any UIFocusEnvironment]?
    private var picker: UIViewController?

    private var onOpen: ((MediaItem) -> Void)?
    var onChip: ((HomeTab) -> Void)?
    var onOpenPerson: ((PersonHit) -> Void)?
    var onOpenCast: (() -> Void)?
    /// OK was held on a title: its menu.
    var onHold: ((TitleMenuTarget) -> Void)?

    init(app: AppEnvironment, server: String?, tab: HomeTab, onOpen: @escaping (MediaItem) -> Void) {
        homeTab = tab
        self.server = server
        model = HomeModel(api: app.portal, type: tab == .movies ? "movie" : tab == .series ? "series" : nil)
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
        for v in [backdrop, chips, info, window, status, notice] { view.addSubview(v) }
        for v in [backdrop, chips, info, window, column, status, notice] { v.translatesAutoresizingMaskIntoConstraints = false }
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

        status.isHidden = !rows.isEmpty
        statusText.text = state.isLoading ? Copy.loading : state.error ?? state.hint ?? Copy.Home.nothingYet
        statusText.textColor = UIColor(state.error != nil && !state.isLoading ? palette.error : palette.textMuted)
        retry.isHidden = state.isLoading || state.error == nil

        let opening = model.opener.state
        notice.text = opening.isOpening ? Copy.Home.opening : opening.error
        notice.textColor = UIColor(opening.error == nil ? palette.text : palette.error)
        notice.isHidden = notice.text == nil

        if hero == nil || !isFocusInRows { show(fallbackHero) }
        if let gridRow, let row = state.rows.first(where: { $0.id == gridRow }) {
            grid?.show(row.items.filter { !state.hidden.contains(HomeRules.key(of: $0)) })
        }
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
        let width = Design.homePosterWidth(rowsHeight: Double(rowsHeight) / Design.pointsPerDp)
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
        info.show(hero)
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

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        wanted = nil
        updateStrips()
    }

    /// Up and Down between chips, rows and tabs: the next row lies outside what is seen, so the
    /// focus engine would not find it.
    private func updateStrips() {
        guard grid == nil else {
            for strip in [above, below, underChips] { strip?.lead(to: []) }
            if let grid, !isFocusInRows { underChips?.lead(to: [grid]) }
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
        if let wanted { return wanted }
        if let grid { return [grid] }
        if rows.indices.contains(current) { return [rows[current]] }
        return retry.isHidden ? [chips] : [retry]
    }

    /// After a chip changed the section, the same chip has the focus.
    func focus(chip: HomeTab) {
        loadViewIfNeeded()
        guard let i = HomeTab.sections.firstIndex(of: chip) else { return }
        wanted = [chips.arrangedSubviews[i]]
    }

    // MARK: See all, versions, Back

    private func openGrid(of id: String) {
        guard let row = model.state.rows.first(where: { $0.id == id }) else { return }
        let grid = TitleGrid(title: row.title, server: server)
        grid.onSelect = { [weak self] in self?.model.opener.open($0) }
        grid.onFocus = { [weak self] in self?.show(Hero($0)) }
        grid.onHold = { [weak self] in self?.onHold?(TitleMenuTarget(item: $0)) }
        grid.onNearEnd = { [weak self] in self?.model.rowNearsItsEnd(id) }
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(grid, belowSubview: notice)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Layout.points(4)),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        self.grid = grid
        gridRow = id
        info.alpha = 0
        window.isHidden = true
        grid.show(row.items.filter { !model.state.hidden.contains(HomeRules.key(of: $0)) })
        view.layoutIfNeeded()
        moveFocus(to: [grid])
    }

    func handleBack() -> Bool {
        guard let grid else { return false }
        grid.removeFromSuperview()
        self.grid = nil
        gridRow = nil
        info.alpha = 1
        window.isHidden = false
        // The row goes back to its last card, "See all".
        moveFocus(to: rows.indices.contains(current) ? [rows[current]] : [chips])
        return true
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
