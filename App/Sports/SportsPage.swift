import PortalCastCore
import SwiftUI
import UIKit

/// Sports: games of the viewer's leagues by day, a chip per sport (Android: ui/sports/SportsScreen.kt).
final class SportsPage: UIViewController, ShellPage, ListUnderChips {
    let model: SportsModel
    private let app: AppEnvironment
    private let heading = UILabel()
    private let count = UILabel()
    private let credit = UILabel()
    private let chips = ChipBar(frame: .zero)
    private let status = UILabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.model.load() }
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: SportsPage.makeLayout())
    private var source: ListSource<Date, SportsGame>?
    private var days: [SportsRules.Day] = []
    private var shown: SportsModel.State?
    private var lastFocused: SportsGame?
    private var under: FocusStrip?
    private var picker: UIViewController?

    init(app: AppEnvironment, onFind: @escaping (String) -> Void) {
        self.app = app
        model = SportsModel(api: app.portal)
        super.init(nibName: nil, bundle: nil)
        model.onFind = onFind
        model.onPlay = { [weak self] session in self?.navigationController?.pushViewController(app.makePlayer(for: session), animated: true) }
        model.onChange = { [weak self] in self?.update() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        let style = Theme.current.style
        let type = style.heading(.regular)
        heading.font = .app(style.headingLarge ? .headlineMedium : .headlineSmall, UIFont.Weight(type.weight))
        heading.textColor = UIColor(palette.text)
        heading.setText(HomeTab.sports.title, tracking: type.tracking)
        chips.look = .sport
        count.font = .app(.bodyMedium)
        count.textColor = UIColor(palette.textMuted)
        credit.font = .app(.bodySmall)
        credit.textColor = UIColor(palette.textMuted)
        status.font = .app(.bodyLarge)
        status.numberOfLines = 0
        list.backgroundColor = .clear
        list.contentInsetAdjustmentBehavior = .never
        list.showsVerticalScrollIndicator = false
        list.delegate = self
        for v in [list, heading, count, credit, chips, status, retry] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let page: UIView = view
        let side = Layout.points(48)
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: page.topAnchor, constant: Layout.points(24)),
            heading.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: side),
            count.leadingAnchor.constraint(equalTo: heading.trailingAnchor, constant: Layout.points(12)),
            count.lastBaselineAnchor.constraint(equalTo: heading.lastBaselineAnchor),
            credit.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -side),
            credit.lastBaselineAnchor.constraint(equalTo: heading.lastBaselineAnchor),
            chips.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: Layout.points(4)),
            chips.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: side - Layout.points(6)),
            chips.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -side),
            chips.heightAnchor.constraint(equalToConstant: Layout.points(60)),
            list.topAnchor.constraint(equalTo: chips.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            status.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Layout.points(24)),
            status.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: page.trailingAnchor, constant: -side),
            retry.topAnchor.constraint(equalTo: status.bottomAnchor, constant: Layout.points(16)),
            retry.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
        ])
        let edge: UIView = chips
        under = FocusStrip(in: page) { guide in
            [
                guide.bottomAnchor.constraint(equalTo: edge.bottomAnchor),
                guide.heightAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                guide.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            ]
        }
        makeSource()
        update()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.load()
    }

    /// Rows of one height under their day.
    private static func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout(sectionProvider: { _, _ in
            let row = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(GameCell.height))
            let section = NSCollectionLayoutSection(group: .vertical(layoutSize: row, subitems: [NSCollectionLayoutItem(layoutSize: row)]))
            let side = Layout.points(48)
            section.interGroupSpacing = Layout.points(10)
            section.contentInsets = NSDirectionalEdgeInsets(top: Layout.points(12), leading: side, bottom: Layout.points(12), trailing: side)
            section.boundarySupplementaryItems = [NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(Layout.points(28))),
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top
            )]
            return section
        }, configuration: .ownEdges())
    }

    private func makeSource() {
        let row = UICollectionView.CellRegistration<GameCell, SportsGame> { [weak self] cell, _, game in self?.fill(cell, game) }
        source = ListSource<Date, SportsGame>(collectionView: list) { list, path, game in
            list.dequeueConfiguredReusableCell(using: row, for: path, item: game)
        }
        let header = UICollectionView.SupplementaryRegistration<DayHeader>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] view, _, path in
            guard let self, self.days.indices.contains(path.section) else { return }
            view.show(self.days[path.section])
        }
        source?.supplementaryViewProvider = { list, _, path in list.dequeueConfiguredReusableSupplementary(using: header, for: path) }
    }

    private func fill(_ cell: GameCell, _ game: SportsGame) {
        cell.show(game, time: SportsRules.timeLabel(game, use24h: GuideClock.uses24h), channels: SportsRules.channels(of: game, in: model.channels))
    }

    // MARK: Drawing

    private func update() {
        guard isViewLoaded else { return }
        let state = model.state
        let old = shown
        shown = state
        let palette = Theme.current.palette
        if let schedule = state.schedule {
            showChips(schedule, state)
            days = SportsRules.days(schedule.games, sport: state.sport)
            credit.text = "Schedule: \(schedule.source)" + (schedule.hasGuide ? " and your TV guide" : "")
            count.text = SportsRules.countLabel(days.reduce(0) { $0 + $1.games.count })
        }
        if state.schedule != old?.schedule || state.sport != old?.sport { showDays(isNew: state.sport != old?.sport) }
        if state.channelsVersion != old?.channelsVersion {
            for case let cell as GameCell in list.visibleCells {
                if let path = list.indexPath(for: cell), let game = source?.itemIdentifier(for: path) { fill(cell, game) }
            }
        }
        let hasSchedule = state.schedule != nil
        chips.isHidden = !hasSchedule
        if let error = state.error {
            status.text = error
        } else if !hasSchedule {
            status.text = "Loading the schedule…"
        } else {
            status.text = !days.isEmpty ? nil : state.schedule?.isLoading == true
                ? "Fetching the schedule…" : "No games in the next \(SportsRules.days) days for your leagues. Choose sports to add more."
        }
        status.isHidden = status.text == nil
        status.textColor = UIColor(state.error == nil ? palette.textMuted : palette.error)
        retry.isHidden = state.error == nil
        updatePicker()
        updateStrip()
        (parent as? ShellViewController)?.pageChanged()
    }

    private func showChips(_ schedule: SportsSchedule, _ state: SportsModel.State) {
        let sports = SportsRules.sports(in: schedule)
        var all: [ChipBar.Entry] = [.init(title: "Choose sports", symbolName: "gearshape.fill", isPicked: false) { [weak self] in self?.chooseLeagues() }]
        if sports.count > 1 {
            all.append(.init(title: "All", isPicked: state.sport == nil) { [weak self] in self?.model.select(sport: nil) })
            all += sports.map { sport in .init(title: sport, isPicked: state.sport == sport) { [weak self] in self?.model.select(sport: sport) } }
        }
        chips.show(all)
    }

    private func showDays(isNew: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<Date, SportsGame>()
        var seen: Set<SportsGame> = []
        for day in days {
            snapshot.appendSections([day.date])
            snapshot.appendItems(day.games.filter { seen.insert($0).inserted })
        }
        source?.show(snapshot)
        guard isNew else { return }
        lastFocused = nil
        list.setContentOffset(.zero, animated: false)
    }

    private func updatePicker() {
        guard let game = model.state.picking else {
            picker?.dismiss(animated: true)
            picker = nil
            return
        }
        guard picker == nil else { return }
        let own = SportsRules.channels(of: game, in: model.channels)
        let page = UIHostingController(rootView: GameChannels(
            title: game.title, channels: own, onPick: { [weak self] in self?.model.play($0, of: own) },
            onDismiss: { [weak self] in self?.model.dismissPicking() }
        ))
        page.modalPresentationStyle = .overFullScreen
        page.modalTransitionStyle = .crossDissolve
        page.view.backgroundColor = .clear
        picker = page
        present(page, animated: true)
    }

    private func chooseLeagues() {
        let leagues = LeaguesModel(api: app.portal)
        let page = UIHostingController(rootView: LeaguesView(model: leagues) { [weak self] in self?.dismiss(animated: true) })
        page.modalPresentationStyle = .fullScreen
        leagues.onSaved = { [weak self] in
            self?.dismiss(animated: true)
            self?.model.leaguesChanged()
        }
        present(page, animated: true)
    }

    // MARK: Focus

    func handleBack() -> Bool { false }

    var entrance: [any UIFocusEnvironment] { !retry.isHidden ? [retry] : model.state.schedule == nil ? [] : [chips] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { leaving ?? (days.isEmpty ? entrance : [list] + entrance) }

    var wayUp: (list: UIView, target: [any UIFocusEnvironment])? { (list, chips.preferredFocusEnvironments) }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        super.shouldUpdateFocus(in: context) && goesUp(context)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateStrip()
    }

    private func updateStrip() {
        if chips.holds(UIFocusSystem.focusSystem(for: view)?.focusedItem) {
            under?.lead(to: days.isEmpty ? [] : [list])
        } else {
            let isFirst = list.pathInFocus.map { $0.section == 0 && $0.item == 0 } ?? false
            under?.lead(to: isFirst ? [chips] : [])
        }
    }
}

extension SportsPage: UICollectionViewDelegate {
    func collectionView(_ list: UICollectionView, didSelectItemAt path: IndexPath) {
        if let game = source?.itemIdentifier(for: path) { model.open(game) }
    }

    func indexPathForPreferredFocusedView(in list: UICollectionView) -> IndexPath? {
        if let lastFocused, let path = source?.indexPath(for: lastFocused) { return path }
        return days.isEmpty ? nil : IndexPath(item: 0, section: 0)
    }

    func collectionView(_ list: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        if let path = context.nextFocusedIndexPath, let game = source?.itemIdentifier(for: path) { lastFocused = game }
    }
}

/// A day over its games; a theme may add how many there are and a hairline under it.
private final class DayHeader: UICollectionReusableView {
    private let day = UILabel()
    private let count = UILabel()
    private let rule = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let palette = Theme.current.palette
        let style = Theme.current.style
        day.font = .app(.titleLarge, UIFont.Weight(style.heading(.semibold).weight))
        day.textColor = UIColor(palette.text)
        count.font = .app(.bodySmall)
        count.textColor = UIColor(palette.textMuted)
        count.isHidden = !style.sports.dayCount
        rule.backgroundColor = UIColor(style.sports.rule)
        for v in [day, count, rule] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            day.leadingAnchor.constraint(equalTo: leadingAnchor),
            day.centerYAnchor.constraint(equalTo: centerYAnchor),
            count.leadingAnchor.constraint(equalTo: day.trailingAnchor, constant: Layout.points(10)),
            count.lastBaselineAnchor.constraint(equalTo: day.lastBaselineAnchor),
            rule.leadingAnchor.constraint(equalTo: leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor),
            rule.bottomAnchor.constraint(equalTo: bottomAnchor),
            rule.heightAnchor.constraint(equalToConstant: Layout.points(1)),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ games: SportsRules.Day) {
        day.setText(games.label, tracking: Theme.current.style.heading(.semibold).tracking)
        count.text = SportsRules.gameCount(games.games.count)
    }
}

/// One game: its time or LIVE, who plays and where, and the channel, or "Find channel".
final class GameCell: UICollectionViewCell {
    static let height = Layout.points(68)

    private let time = UILabel()
    private let live = PillLabel()
    private let title = LineLabel(.titleMedium, .semibold)
    private let facts = LineLabel(.bodySmall)
    private let channel = LineLabel(.titleSmall, .medium)
    private let broadcast = LineLabel(.bodySmall)
    /// Under the channel, in the themes that put it on a pill.
    private let pill = PillView()
    private let rule = UIView()
    private var isLive = false
    private var look: SportsLook { Theme.current.style.sports }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        let palette = Theme.current.palette
        contentView.layer.cornerRadius = Layout.points(look.rowCorner)
        time.font = .app(.titleMedium, .medium)
        live.text = "LIVE"
        live.font = .app(.labelSmall, .bold)
        live.textColor = .white
        live.backgroundColor = UIColor(look.live)
        live.clipsToBounds = true
        title.textColor = UIColor(palette.text)
        facts.textColor = UIColor(palette.textMuted)
        broadcast.textColor = UIColor(palette.textMuted)
        for label in [channel, broadcast] { label.textAlignment = .right }
        pill.isHidden = !look.actionPill
        rule.backgroundColor = UIColor(look.rule)
        for v in [time, live, title, facts, pill, channel, broadcast, rule] as [UIView] { contentView.addSubview(v) }
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ game: SportsGame, time text: String, channels: [Channel]) {
        let palette = Theme.current.palette
        time.text = text
        time.textColor = UIColor(game.startMs == nil ? palette.textMuted : palette.text)
        live.isHidden = !game.isLive
        isLive = game.isLive
        title.text = game.title
        facts.text = SportsRules.facts(of: game)
        if let first = channels.first {
            channel.text = "▶ \(first.displayName)" + (channels.count > 1 ? "  +\(channels.count - 1)" : "")
            channel.textColor = UIColor(look.actionPill ? palette.background : palette.primary)
            pill.backgroundColor = UIColor(palette.text)
            broadcast.text = nil
        } else {
            channel.text = "Find channel"
            channel.textColor = UIColor(palette.text)
            pill.backgroundColor = UIColor(FixedColor.glassFillFocused)
            broadcast.text = game.broadcast.joined(separator: ", ")
        }
        accessibilityLabel = game.title
        accessibilityValue = [game.isLive ? "Live" : text, facts.text ?? "", channel.text ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        updateLook()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let (edge, height) = (Layout.points(20), bounds.height)
        let (line, small) = (Layout.points(24), Layout.points(16))
        let timeWidth = Layout.points(120)
        let size = live.intrinsicContentSize
        let timeTop = (height - line - (live.isHidden ? 0 : Layout.points(2) + size.height)) / 2
        time.frame = CGRect(x: edge, y: timeTop, width: timeWidth, height: line)
        live.frame = CGRect(x: edge, y: time.frame.maxY + Layout.points(2), width: size.width, height: size.height)
        live.layer.cornerRadius = min(Layout.points(look.liveCorner), size.height / 2)
        let rightWidth = min(Layout.points(360), bounds.width * 0.4)
        let right = bounds.width - edge - rightWidth
        let left = edge + timeWidth
        func pair(_ first: UILabel, _ second: UILabel, x: CGFloat, width: CGFloat) {
            let hasSecond = !(second.text ?? "").isEmpty
            let top = (height - line - (hasSecond ? small : 0)) / 2
            first.frame = CGRect(x: x, y: top, width: width, height: line)
            second.frame = CGRect(x: x, y: top + line, width: width, height: small)
        }
        pair(title, facts, x: left, width: right - Layout.points(16) - left)
        // The broadcasters stand over "Find channel".
        let hasBroadcast = !(broadcast.text ?? "").isEmpty
        let slot = look.actionPill ? Layout.points(28) : line
        let top = (height - slot - (hasBroadcast ? small : 0)) / 2
        broadcast.frame = CGRect(x: right, y: top, width: rightWidth, height: small)
        let y = top + (hasBroadcast ? small : 0)
        if look.actionPill {
            let pad = Layout.points(12)
            let width = min(channel.intrinsicContentSize.width, rightWidth - 2 * pad)
            channel.frame = CGRect(x: bounds.width - edge - pad - width, y: y, width: width, height: slot)
            pill.frame = channel.frame.insetBy(dx: -pad, dy: 0)
        } else {
            channel.frame = CGRect(x: right, y: y, width: rightWidth, height: line)
        }
        let hair = Layout.points(1)
        rule.frame = CGRect(x: 0, y: height - hair, width: bounds.width, height: hair)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateLook()
    }

    private func updateLook() {
        let palette = Theme.current.palette
        contentView.backgroundColor = UIColor(isFocused ? look.rowFocused : isLive ? look.liveRowFill : look.rowFill)
        rule.isHidden = isLive
        contentView.layer.borderColor = UIColor(palette.focus).cgColor
        contentView.layer.borderWidth = isFocused ? Layout.points(2) : 0
    }
}
