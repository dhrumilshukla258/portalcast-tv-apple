import PortalCastCore
import UIKit

/// My List: a chip per section, and its titles in six columns or its channels in a list (Android:
/// ui/mylist/MyListScreen.kt).
final class MyListPage: UIViewController, ShellPage, ListUnderChips {
    private static let columns = 6

    private enum Card: Hashable {
        case title(MediaItem)
        case channel(Channel)
    }

    let model: MyListModel
    private let app: AppEnvironment
    private let server: String?
    private let onHold: (TitleMenuTarget) -> Void
    private let heading = UILabel()
    private let chips = UIStackView()
    private var chipButtons: [MyListModel.Section: PickChip] = [:]
    private let hint = UILabel()
    private let status = UILabel()
    private let notice = PillLabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.model.load() }
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var source: ListSource<Int, Card>?
    private var shownSection: MyListModel.Section?
    private var lastFocused: Card?
    private var under: FocusStrip?
    private var picker: UIViewController?

    init(app: AppEnvironment, server: String?, onOpen: @escaping (MediaItem) -> Void, onHold: @escaping (TitleMenuTarget) -> Void) {
        self.app = app
        self.server = server
        self.onHold = onHold
        model = MyListModel(api: app.portal)
        super.init(nibName: nil, bundle: nil)
        model.opener.onOpen = onOpen
        model.onChange = { [weak self] in self?.update() }
        model.opener.onChange = { [weak self] in self?.update() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        heading.text = HomeTab.mylist.title
        heading.font = .app(.headlineSmall)
        heading.textColor = UIColor(palette.text)
        chips.spacing = Layout.points(10)
        chips.alignment = .center
        chips.addArrangedSubview(heading)
        chips.setCustomSpacing(Layout.points(24), after: heading)
        for section in MyListModel.Section.allCases {
            let chip = PickChip(title: section.title) { [weak self] in self?.model.select(section) }
            chipButtons[section] = chip
            chips.addArrangedSubview(chip)
        }
        hint.font = .app(.bodySmall)
        hint.textColor = UIColor(palette.textMuted)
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
        list.addGestureRecognizer(HoldRecognizer { [weak self] in self?.held() })
        for v in [list, chips, hint, status, retry, notice] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let page: UIView = view
        let side = Layout.points(48)
        NSLayoutConstraint.activate([
            chips.topAnchor.constraint(equalTo: page.topAnchor, constant: Layout.points(20)),
            chips.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: side),
            hint.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Layout.points(8)),
            hint.leadingAnchor.constraint(equalTo: chips.leadingAnchor),
            list.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Layout.points(28)),
            list.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            status.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Layout.points(52)),
            status.leadingAnchor.constraint(equalTo: chips.leadingAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: page.trailingAnchor, constant: -side),
            retry.topAnchor.constraint(equalTo: status.bottomAnchor, constant: Layout.points(16)),
            retry.leadingAnchor.constraint(equalTo: chips.leadingAnchor),
            notice.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -Layout.points(24)),
            notice.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Layout.points(24)),
        ])
        let edge: UIView = chips
        under = FocusStrip(in: page) { guide in
            [
                guide.topAnchor.constraint(equalTo: edge.bottomAnchor, constant: Layout.points(3)),
                guide.heightAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                guide.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            ]
        }
        makeSource()
        NotificationCenter.default.addObserver(forName: .titlesChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.load() }
        }
        update()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.load()
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout(sectionProvider: { [weak self] _, environment in
            let isChannels = self?.model.state.section == .channels
            let (leading, trailing) = (Layout.points(isChannels ? 48 : 56), Layout.points(isChannels ? 48 : 40))
            let width = environment.container.contentSize.width - leading - trailing
            func size(_ width: CGFloat, _ height: CGFloat) -> NSCollectionLayoutSize {
                NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(height))
            }
            let (gap, columns) = (isChannels ? 0 : Layout.points(20), isChannels ? 1 : Self.columns)
            let card = ((width - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
            let height = isChannels ? ChannelCell.height : PosterCell.height(width: card, hasDetail: true, titleLines: 2)
            let item = NSCollectionLayoutItem(layoutSize: size(card, height))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: size(width, height), repeatingSubitem: item, count: columns)
            group.interItemSpacing = .fixed(gap)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = Layout.points(isChannels ? 6 : 24)
            section.contentInsets = NSDirectionalEdgeInsets(top: Layout.points(isChannels ? 12 : 16), leading: leading, bottom: Layout.points(32), trailing: trailing)
            return section
        }, configuration: .ownEdges())
    }

    private func makeSource() {
        let server = server
        let poster = UICollectionView.CellRegistration<PosterCell, MediaItem> { cell, _, item in
            cell.titleLines = 2
            cell.show(item, server: server, detail: item.displayYear)
            cell.setPictures(shown: true)
        }
        let channel = UICollectionView.CellRegistration<ChannelCell, Channel> { cell, _, channel in
            cell.show(channel, isFavourite: true, server: server)
            cell.show((nil, nil), at: 0)
        }
        source = ListSource<Int, Card>(collectionView: list) { list, path, card in
            switch card {
            case .title(let item): return list.dequeueConfiguredReusableCell(using: poster, for: path, item: item)
            case .channel(let item): return list.dequeueConfiguredReusableCell(using: channel, for: path, item: item)
            }
        }
    }

    // MARK: Drawing

    private func update() {
        guard isViewLoaded else { return }
        let state = model.state
        for (section, chip) in chipButtons { chip.isPicked = section == state.section }
        hint.text = state.section.hint

        let cards = state.section == .channels ? (state.channels ?? []).map(Card.channel) : (state.items ?? []).map(Card.title)
        var seen: Set<Card> = []
        var snapshot = NSDiffableDataSourceSnapshot<Int, Card>()
        snapshot.appendSections([0])
        snapshot.appendItems(cards.filter { seen.insert($0).inserted })
        source?.show(snapshot)
        if shownSection != state.section {
            shownSection = state.section
            lastFocused = nil
            list.collectionViewLayout.invalidateLayout()
            list.setContentOffset(.zero, animated: false)
        }

        let palette = Theme.current.palette
        status.text = state.error ?? (!state.hasAnswer ? Copy.loading : state.isEmpty ? state.section.emptyText : nil)
        status.textColor = UIColor(state.error == nil ? palette.textMuted : palette.error)
        status.isHidden = status.text == nil
        retry.isHidden = state.error == nil

        let opening = model.opener.state
        notice.text = opening.isOpening ? Copy.Home.opening : opening.error
        notice.textColor = UIColor(opening.error == nil ? palette.text : palette.error)
        notice.isHidden = notice.text == nil
        updatePicker()
        updateStrip()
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

    // MARK: Focus

    func handleBack() -> Bool { false }

    private var pickedChip: [any UIFocusEnvironment] { chipButtons[model.state.section].map { [$0] } ?? [] }

    var entrance: [any UIFocusEnvironment] { pickedChip }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { leaving ?? (model.state.isEmpty ? pickedChip : [list] + pickedChip) }

    var wayUp: (list: UIView, target: [any UIFocusEnvironment])? { (list, pickedChip) }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        super.shouldUpdateFocus(in: context) && goesUp(context)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateStrip()
    }

    private func updateStrip() {
        let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem
        if chips.holds(focused) {
            under?.lead(to: !model.state.isEmpty ? [list] : retry.isHidden ? [] : [retry])
        } else if let path = list.pathInFocus {
            under?.lead(to: path.item < (model.state.section == .channels ? 1 : Self.columns) ? pickedChip : [])
        } else {
            under?.lead(to: pickedChip)
        }
    }

    private func held() {
        guard let path = list.pathInFocus else { return }
        switch source?.itemIdentifier(for: path) {
        case .title(let item): onHold(TitleMenuTarget(item: item, isWatched: model.state.section == .watched))
        case .channel(let channel): model.unstar(channel)
        case nil: break
        }
    }
}

extension MyListPage: UICollectionViewDelegate {
    func collectionView(_ list: UICollectionView, didSelectItemAt path: IndexPath) {
        switch source?.itemIdentifier(for: path) {
        case .title(let item): model.opener.open(item)
        case .channel(let channel):
            navigationController?.pushViewController(app.makePlayer(for: model.play(channel)), animated: true)
        case nil: break
        }
    }

    func indexPathForPreferredFocusedView(in list: UICollectionView) -> IndexPath? {
        if let lastFocused, let path = source?.indexPath(for: lastFocused) { return path }
        return model.state.isEmpty ? nil : IndexPath(item: 0, section: 0)
    }

    func collectionView(_ list: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        if let path = context.nextFocusedIndexPath, let card = source?.itemIdentifier(for: path) { lastFocused = card }
    }
}

/// One of several; the picked one is filled.
final class PickChip: FocusControl {
    /// Of the picked one: white with dark text, or the theme's main colour. `sport`: the Sports tab's, drawn as the
    /// theme says (ThemeStyle.sportOn).
    enum Look { case white, main, sport }

    let title: String
    private let look: Look
    private let label = LineLabel(.labelLarge, .medium)
    private let symbol = UIImageView()

    var isPicked = false {
        didSet {
            accessibilityTraits = isPicked ? [.button, .selected] : .button
            updateLook()
        }
    }

    /// `symbolName`: a picture before the words, in their colour.
    init(title: String, symbolName: String? = nil, look: Look = .white, onSelect: @escaping () -> Void) {
        self.title = title
        self.look = look
        super.init(frame: .zero)
        self.onSelect = onSelect
        accessibilityLabel = title
        isAccessibilityElement = true
        accessibilityTraits = .button
        label.text = title
        label.keepToWords()
        let content = UIStackView(arrangedSubviews: [label])
        content.spacing = Layout.points(8)
        content.alignment = .center
        if let symbolName {
            symbol.image = UIImage(systemName: symbolName, withConfiguration: UIImage.SymbolConfiguration(pointSize: Layout.points(14), weight: .medium))
            symbol.keepToWords()
            content.insertArrangedSubview(symbol, at: 0)
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.points(16)),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.points(16)),
            content.topAnchor.constraint(equalTo: topAnchor, constant: Layout.points(8)),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.points(8)),
        ])
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    override func updateLook() {
        let palette = Theme.current.palette
        if look == .sport {
            let style = Theme.current.style
            let fill = isPicked ? style.sportOn : style.sportOff
            label.textColor = UIColor(isFocused ? fill.focusedContent : fill.content)
            backgroundColor = UIColor(isFocused ? fill.focused : fill.container)
        } else {
            let filled: (ground: UIColor, text: ARGB) = look == .white ? (.white, palette.background) : (UIColor(palette.primary), palette.onPrimary)
            label.textColor = UIColor(isPicked ? filled.text : palette.text)
            backgroundColor = isPicked ? filled.ground : UIColor(isFocused ? FixedColor.glassFillFocused : palette.surfaceVariant)
        }
        symbol.tintColor = label.textColor
        layer.borderColor = UIColor(palette.focus).cgColor
        layer.borderWidth = isFocused ? Layout.points(2) : 0
        transform = isFocused ? CGAffineTransform(scaleX: 1.05, y: 1.05) : .identity
    }
}
