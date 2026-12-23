import PortalCastCore
import UIKit

/// Live TV: groups, the picked one's channels with what is on, and the channel in use at the right
/// (Android: ui/live/LiveScreen.kt).
final class LivePage: UIViewController, ShellPage {
    let model: LiveModel
    private let app: AppEnvironment
    private let server: String?
    private let groups: UICollectionView
    let list: UICollectionView
    private let heading = UILabel()
    private let note = UILabel()
    private let details = ChannelDetails(frame: .zero)
    private let status = UILabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.model.load(fresh: true) }
    private var between: FocusStrip?
    private var shown = LiveModel.State()
    private var hasLoaded = false
    private var following: Task<Void, Never>?
    private var clock: Task<Void, Never>?
    private var refreshing: Task<Void, Never>?
    private var returning: (any NSObjectProtocol)?
    private var nowMs = GuideClock.nowMs

    init(app: AppEnvironment, server: String?) {
        self.app = app
        self.server = server
        model = LiveModel(api: app.portal)
        groups = Self.makeList(gap: 4, insets: UIEdgeInsets(top: 0, left: Layout.safeSide, bottom: Layout.points(32), right: Layout.points(8)))
        list = Self.makeList(
            gap: 6, insets: UIEdgeInsets(top: Layout.points(4), left: Layout.points(8), bottom: Layout.points(32), right: Layout.points(12))
        )
        super.init(nibName: nil, bundle: nil)
        model.onChange = { [weak self] in self?.update() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    /// Rows of one height: where each one is follows from its number, and nothing off screen is
    /// laid out.
    private static func makeList(gap: Double, insets: UIEdgeInsets) -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = Layout.points(gap)
        layout.sectionInset = insets
        layout.estimatedItemSize = .zero
        let list = UICollectionView(frame: .zero, collectionViewLayout: layout)
        list.backgroundColor = .clear
        list.contentInsetAdjustmentBehavior = .never
        list.showsVerticalScrollIndicator = false
        return list
    }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        groups.register(SideCell.self, forCellWithReuseIdentifier: "group")
        list.register(ChannelCell.self, forCellWithReuseIdentifier: "channel")
        for v in [groups, list] {
            v.dataSource = self
            v.delegate = self
        }
        heading.font = .app(.headlineSmall)
        heading.textColor = UIColor(palette.text)
        note.font = .app(.bodyMedium)
        note.textAlignment = .right
        note.setContentHuggingPriority(.required, for: .horizontal)
        note.setContentCompressionResistancePriority(.required, for: .horizontal)
        status.font = .app(.bodyLarge)
        status.numberOfLines = 0
        status.textAlignment = .center
        let top = UIStackView(arrangedSubviews: [heading, note])
        top.alignment = .center
        top.spacing = Layout.points(12)
        let problem = UIStackView(arrangedSubviews: [status, retry])
        problem.axis = .vertical
        problem.alignment = .center
        problem.spacing = Layout.points(16)
        for v in [groups, top, list, details, problem] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let page: UIView = view
        let (under, side) = (Layout.points(32), Layout.points(16))
        NSLayoutConstraint.activate([
            groups.topAnchor.constraint(equalTo: page.topAnchor, constant: under),
            groups.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            groups.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            groups.widthAnchor.constraint(equalToConstant: Layout.points(230)),
            details.topAnchor.constraint(equalTo: page.topAnchor, constant: under),
            details.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -Layout.safeSide),
            details.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Layout.points(24)),
            details.widthAnchor.constraint(equalToConstant: Layout.points(276)),
            top.topAnchor.constraint(equalTo: page.topAnchor, constant: under),
            top.leadingAnchor.constraint(equalTo: groups.trailingAnchor, constant: side),
            top.trailingAnchor.constraint(equalTo: details.leadingAnchor, constant: -side),
            top.heightAnchor.constraint(equalToConstant: Layout.points(32)),
            list.topAnchor.constraint(equalTo: top.bottomAnchor, constant: Layout.points(8)),
            list.leadingAnchor.constraint(equalTo: groups.trailingAnchor),
            list.trailingAnchor.constraint(equalTo: details.leadingAnchor),
            list.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            problem.centerXAnchor.constraint(equalTo: list.centerXAnchor),
            problem.centerYAnchor.constraint(equalTo: list.centerYAnchor),
            problem.widthAnchor.constraint(lessThanOrEqualTo: list.widthAnchor, multiplier: 0.9),
        ])
        let border: UIView = groups
        between = FocusStrip(in: page) { guide in
            [
                guide.trailingAnchor.constraint(equalTo: border.trailingAnchor),
                guide.widthAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.topAnchor.constraint(equalTo: page.topAnchor),
                guide.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            ]
        }
        list.addGestureRecognizer(HoldRecognizer { [weak self] in
            if let self, let channel = self.focusedChannel { self.model.toggleFavourite(channel) }
        })
        model.load()
        update()
    }

    /// One size for all, set here: asked per row, every list would cost 10,000 calls.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        for (list, height) in [(groups, SideCell.height), (list, ChannelCell.height)] {
            guard let layout = list.collectionViewLayout as? UICollectionViewFlowLayout else { continue }
            let width = max((list.bounds.width - layout.sectionInset.left - layout.sectionInset.right).rounded(.down), 1)
            if layout.itemSize != CGSize(width: width, height: height) { layout.itemSize = CGSize(width: width, height: height) }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.refresh()
        if returning == nil {
            returning = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.refresh() }
            }
        }
        // It can appear twice without having gone.
        clock?.cancel()
        refreshing?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshTimes()
                try? await Task.sleep(for: LiveModel.clockEvery)
            }
        }
        refreshing = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: LiveModel.clockEvery)
                guard !Task.isCancelled else { return }
                await self?.model.refreshGuideIfOld()
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        clock?.cancel()
        refreshing?.cancel()
        if let returning { NotificationCenter.default.removeObserver(returning) }
        returning = nil
    }

    // MARK: Drawing

    private func update() {
        guard isViewLoaded else { return }
        let (state, old) = (model.state, shown)
        shown = state
        heading.text = state.group?.displayTitle ?? HomeTab.live.title
        let palette = Theme.current.palette
        let isReady = !state.isLoading && state.error == nil
        note.text = state.notice ?? (isReady ? "\(model.visible.count) channels" : nil)
        note.textColor = UIColor(state.notice == nil ? palette.textMuted : palette.error)

        let error = model.channels.isEmpty ? state.error : nil
        let isEmpty = model.visible.isEmpty
        status.isHidden = !isEmpty
        status.text = error ?? (state.isLoading && model.channels.isEmpty ? Copy.loading : model.emptyText)
        status.textColor = UIColor(error == nil ? palette.textMuted : palette.error)
        retry.isHidden = error == nil

        if state.groups != old.groups {
            groups.reloadData()
        } else if state.groupId != old.groupId {
            for path in groups.indexPathsForVisibleItems { fillGroup(groups.cellForItem(at: path), path.item) }
        }
        if state.listVersion != old.listVersion {
            showList(isNew: state.groupId != old.groupId || !hasLoaded)
        } else if state.guideVersion != old.guideVersion || state.favourites != old.favourites {
            refreshRows()
        }
        followFocus(settles: false)
        updateStrip()
        (parent as? ShellViewController)?.pageChanged()
    }

    /// Another group starts at the channel in use, two rows from the top as on Android.
    private func showList(isNew: Bool) {
        list.reloadData()
        guard isNew, !model.visible.isEmpty else { return }
        hasLoaded = true
        view.layoutIfNeeded()
        let row = max((model.visible.firstIndex { $0.id == model.lastFocused } ?? 0) - 2, 0)
        let end = max(list.contentSize.height - list.bounds.height, 0)
        let y = CGFloat(row) * (ChannelCell.height + Layout.points(6))
        list.contentOffset = CGPoint(x: 0, y: min(y, end))
    }

    private func refreshTimes() {
        nowMs = GuideClock.nowMs
        refreshRows()
        followFocus(settles: false)
    }

    /// Only the rows on screen; the others are filled when they come.
    private func refreshRows() {
        for path in list.indexPathsForVisibleItems {
            guard let cell = list.cellForItem(at: path) as? ChannelCell, model.visible.indices.contains(path.item) else { continue }
            let channel = model.visible[path.item]
            cell.set(isFavourite: model.state.favourites.contains(channel.id))
            cell.show(model.guide.nowNext(channel.id, at: nowMs), at: nowMs)
        }
    }

    private func fillGroup(_ cell: UICollectionViewCell?, _ i: Int) {
        guard model.state.groups.indices.contains(i) else { return }
        let group = model.state.groups[i]
        (cell as? SideCell)?.show(group.displayTitle, isPicked: group.id == model.state.groupId)
    }

    private var focusedChannel: Channel? {
        guard let path = list.pathInFocus, model.visible.indices.contains(path.item) else { return nil }
        return model.visible[path.item]
    }

    /// The panel shows the last channel that had focus.
    private func followFocus(settles: Bool) {
        following?.cancel()
        guard let id = model.lastFocused else { return }
        following = Task { [weak self] in
            if settles { try? await Task.sleep(for: ChannelDetails.settles) }
            guard !Task.isCancelled, let self, let channel = self.focusedChannel ?? self.model.visible.first(where: { $0.id == id }) else { return }
            let state = self.model.state
            self.details.show(
                channel, group: state.groups.first { $0.id == channel.groupId }?.displayTitle, isFavourite: state.favourites.contains(channel.id),
                programmes: self.model.guide[channel.id], at: self.nowMs, server: self.server
            )
        }
    }

    // MARK: Focus

    func handleBack() -> Bool { false }

    var entrance: [any UIFocusEnvironment] { model.visible.isEmpty ? (retry.isHidden ? [groups] : [retry]) : [list] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { entrance }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateStrip()
    }

    /// Left from any channel to the picked group, Right from any group to the channel in use.
    private func updateStrip() {
        let isInGroups = UIFocusSystem.focusSystem(for: view)?.focusedItem is SideCell
        between?.lead(to: isInGroups ? (model.visible.isEmpty && retry.isHidden ? [] : entrance) : [groups])
    }
}

extension LivePage: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        view === groups ? model.state.groups.count : model.visible.count
    }

    func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        if view === groups {
            let cell = view.dequeueReusableCell(withReuseIdentifier: "group", for: path)
            fillGroup(cell, path.item)
            return cell
        }
        let cell = view.dequeueReusableCell(withReuseIdentifier: "channel", for: path)
        if let cell = cell as? ChannelCell, model.visible.indices.contains(path.item) {
            let channel = model.visible[path.item]
            cell.show(channel, isFavourite: model.state.favourites.contains(channel.id), server: server)
            cell.show(model.guide.nowNext(channel.id, at: nowMs), at: nowMs)
        }
        return cell
    }

    func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) {
        if view === groups {
            model.select(group: model.state.groups[path.item].id)
        } else {
            let session = model.play(model.visible[path.item])
            navigationController?.pushViewController(app.makePlayer(for: session), animated: true)
        }
    }

    func indexPathForPreferredFocusedView(in view: UICollectionView) -> IndexPath? {
        let i = view === groups
            ? model.state.groups.firstIndex { $0.id == model.state.groupId } : model.visible.firstIndex { $0.id == model.lastFocused }
        guard view.numberOfItems(inSection: 0) > 0 else { return nil }
        return IndexPath(item: i ?? 0, section: 0)
    }

    func collectionView(_ view: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        guard view === list, let i = context.nextFocusedIndexPath?.item, model.visible.indices.contains(i) else { return }
        model.lastFocused = model.visible[i].id
        followFocus(settles: true)
    }
}
