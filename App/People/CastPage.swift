import PortalCastCore
import UIKit

/// Everyone of the catalog, most popular first, a page of 60 at a time (Android:
/// ui/people/PeopleScreen.kt PeopleViewModel).
@MainActor
final class CastModel {
    struct State: Equatable {
        var role = PeopleRole.all
        var people: [PersonHit] = []
        var total = 0
        var pages = 0
        var isLoading = true
        var error: String?
        var counts: [String: Int] = [:]
    }

    /// This many before the end the next page is asked for.
    static let ahead = 14

    private(set) var state = State() {
        didSet { if state != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?

    private let api: PortalApi
    private let kind: String?
    private var request = 0

    /// `kind`: "movie" for people of films, "series" of series, nil everyone.
    init(api: PortalApi, kind: String?) {
        self.api = api
        self.kind = kind
        load(page: 1)
    }

    func select(_ role: PeopleRole) {
        guard role != state.role else { return }
        state = State(role: role, counts: state.counts)
        load(page: 1)
    }

    func retry() { load(page: state.pages + 1) }

    func nearsTheEnd() {
        if !state.isLoading, state.error == nil, state.people.count < state.total { load(page: state.pages + 1) }
    }

    private func load(page: Int) {
        request += 1
        let (current, role) = (request, state.role)
        state.isLoading = true
        state.error = nil
        Task {
            do {
                let answer = try await api.people(role: role.rawValue, page: page, kind: kind)
                guard current == request else { return }
                var next = state
                var seen = Set(next.people.map(\.id))
                next.people += answer.data.filter { seen.insert($0.id).inserted }
                next.total = answer.data.isEmpty ? next.people.count : answer.total
                next.pages = page
                next.isLoading = false
                if let counts = answer.counts { next.counts = counts }
                state = next
            } catch {
                guard current == request else { return }
                var next = state
                next.isLoading = false
                next.error = Copy.Home.castMessage(for: error.asApiError)
                state = next
            }
        }
    }
}

/// Cast: photos in seven columns, a chip per role. It belongs to Home: its chips Movies and Series lead
/// there (Android: ui/people/PeopleScreen.kt).
final class CastPage: UIViewController, ShellPage, ListUnderChips {
    private static let columns = 7

    let model: CastModel
    var onChip: ((HomeTab) -> Void)?
    /// Back: to the page it was opened from.
    var onLeave: (() -> Void)?
    private let server: String?
    private let onOpen: (Int) -> Void
    private let sections = UIStackView()
    private let divider = UIView()
    private let roles = ChipBar(frame: .zero)
    private let count = UILabel()
    private let status = UILabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.model.retry() }
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: PosterGridLayout.make(columns: CastPage.columns, gap: 18, leading: 56, trailing: 40))
    private var source: ListSource<Int, PersonHit>?
    private var shownRole: PeopleRole?
    private var lastFocused: PersonHit?
    private var under: FocusStrip?

    init(app: AppEnvironment, server: String?, kind: String?, onOpen: @escaping (Int) -> Void) {
        self.server = server
        self.onOpen = onOpen
        model = CastModel(api: app.portal, kind: kind)
        super.init(nibName: nil, bundle: nil)
        model.onChange = { [weak self] in self?.update() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        sections.spacing = Layout.points(10)
        for section in HomeTab.sections {
            let chip = Chip(title: section.title, isOn: HomeTab.people.isOn(section))
            chip.onSelect = { [weak self] in self?.onChip?(section) }
            sections.addArrangedSubview(chip)
        }
        divider.backgroundColor = UIColor(FixedColor.glassBorder)
        count.font = .app(.bodyMedium)
        count.textColor = UIColor(palette.textMuted)
        count.setContentHuggingPriority(.required, for: .horizontal)
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        status.font = .app(.bodyLarge)
        status.numberOfLines = 0
        list.backgroundColor = .clear
        list.contentInsetAdjustmentBehavior = .never
        list.showsVerticalScrollIndicator = false
        list.delegate = self
        for v in [list, sections, divider, roles, count, status, retry] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let page: UIView = view
        let side = Layout.points(48)
        NSLayoutConstraint.activate([
            sections.topAnchor.constraint(equalTo: page.topAnchor, constant: Layout.points(14)),
            sections.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: side),
            divider.leadingAnchor.constraint(equalTo: sections.trailingAnchor, constant: Layout.points(16)),
            divider.centerYAnchor.constraint(equalTo: sections.centerYAnchor),
            divider.widthAnchor.constraint(equalToConstant: Layout.points(1)),
            divider.heightAnchor.constraint(equalToConstant: Layout.points(28)),
            roles.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: Layout.points(10)),
            roles.centerYAnchor.constraint(equalTo: sections.centerYAnchor),
            roles.heightAnchor.constraint(equalToConstant: Layout.points(48)),
            // Right after the last role.
            count.leadingAnchor.constraint(equalTo: roles.trailingAnchor, constant: Layout.points(12)),
            count.trailingAnchor.constraint(lessThanOrEqualTo: page.trailingAnchor, constant: -Layout.points(32)),
            count.centerYAnchor.constraint(equalTo: sections.centerYAnchor),
            list.topAnchor.constraint(equalTo: sections.bottomAnchor, constant: Layout.points(10)),
            list.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            status.topAnchor.constraint(equalTo: sections.bottomAnchor, constant: Layout.points(32)),
            status.leadingAnchor.constraint(equalTo: sections.leadingAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: page.trailingAnchor, constant: -side),
            retry.topAnchor.constraint(equalTo: status.bottomAnchor, constant: Layout.points(16)),
            retry.leadingAnchor.constraint(equalTo: sections.leadingAnchor),
        ])
        under = FocusStrip.below(sections, in: page)
        let server = server
        let photo = UICollectionView.CellRegistration<PosterCell, PersonHit> { cell, _, person in cell.show(person: person, server: server) }
        source = ListSource<Int, PersonHit>(collectionView: list) { list, path, person in
            list.dequeueConfiguredReusableCell(using: photo, for: path, item: person)
        }
        update()
    }

    private func update() {
        guard isViewLoaded else { return }
        let state = model.state
        roles.show(PeopleRole.shown(state.counts).map { role in
            .init(title: role.title, isPicked: role == state.role) { [weak self] in self?.model.select(role) }
        })
        count.text = state.total > 0 ? state.total.formatted() : nil
        var snapshot = NSDiffableDataSourceSnapshot<Int, PersonHit>()
        snapshot.appendSections([0])
        snapshot.appendItems(state.people)
        source?.show(snapshot)
        if shownRole != state.role {
            shownRole = state.role
            lastFocused = nil
            list.setContentOffset(.zero, animated: false)
        }
        let palette = Theme.current.palette
        let isEmpty = state.people.isEmpty
        status.text = !isEmpty ? nil : state.error ?? (state.isLoading ? Copy.loading : Copy.Home.castNoneYet)
        status.textColor = UIColor(state.error == nil ? palette.textMuted : palette.error)
        status.isHidden = status.text == nil
        retry.isHidden = !isEmpty || state.isLoading
        updateStrip()
        (parent as? ShellViewController)?.pageChanged()
    }

    // MARK: Focus

    func handleBack() -> Bool {
        guard let onLeave else { return false }
        onLeave()
        return true
    }

    var entrance: [any UIFocusEnvironment] { [sections] }
    var isWaiting: Bool { model.state.people.isEmpty && model.state.isLoading }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let leaving { return leaving }
        return !model.state.people.isEmpty ? [list] : retry.isHidden ? [roles, sections] : [retry]
    }

    var wayUp: (list: UIView, target: [any UIFocusEnvironment])? { (list, roles.preferredFocusEnvironments) }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        super.shouldUpdateFocus(in: context) && goesUp(context)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateStrip()
    }

    private func updateStrip() {
        let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem
        if sections.holds(focused) || roles.holds(focused) {
            under?.lead(to: !model.state.people.isEmpty ? [list] : retry.isHidden ? [] : [retry])
        } else {
            under?.lead(to: list.pathInFocus.map { $0.item < Self.columns } ?? true ? [roles] : [])
        }
    }
}

extension CastPage: UICollectionViewDelegate {
    func collectionView(_ list: UICollectionView, didSelectItemAt path: IndexPath) {
        if let person = source?.itemIdentifier(for: path) { onOpen(person.id) }
    }

    func collectionView(_ list: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath) {
        if path.item >= model.state.people.count - CastModel.ahead { model.nearsTheEnd() }
    }

    func indexPathForPreferredFocusedView(in list: UICollectionView) -> IndexPath? {
        if let lastFocused, let path = source?.indexPath(for: lastFocused) { return path }
        return model.state.people.isEmpty ? nil : IndexPath(item: 0, section: 0)
    }

    func collectionView(_ list: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        if let path = context.nextFocusedIndexPath, let person = source?.itemIdentifier(for: path) { lastFocused = person }
    }
}
