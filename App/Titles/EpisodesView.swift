import PortalCastCore
import UIKit

/// Season tabs over the picked season's episodes. The episode with focus is the top row and shows
/// all of its description (Android: ui/series/SeriesDetailScreen.kt SeasonTabs, EpisodeList).
final class EpisodesView: UIView {
    var onSeason: ((String) -> Void)?
    var onPlay: ((MediaItem) -> Void)?
    var onFocus: ((MediaItem) -> Void)?
    /// Seasons or episodes could not be loaded: once more.
    var onRetry: (() -> Void)?

    /// The page this is part of.
    private var page: any UIFocusEnvironment { superview ?? self }
    private let server: String?
    private let tabs = SeasonTabs(frame: .zero)
    private let list = UITableView(frame: .zero, style: .plain)
    private let status = UILabel()
    private lazy var retry = ActionButton(title: Copy.retry) { [weak self] in self?.onRetry?() }
    private var between: FocusStrip?
    private var tabsHeight: NSLayoutConstraint?

    private var state: SeriesModel.State?
    private var episodes: [MediaItem] = []
    private var focusedRow: Int?
    private var isLeaving = false
    /// Of the rows without focus, as they are asked for all the time.
    private var heights: [Int: CGFloat] = [:]
    private var measuredWidth: CGFloat = 0
    /// Where focus goes when it comes to the list.
    private var wanted: String?

    init(server: String?) {
        self.server = server
        super.init(frame: .zero)
        list.backgroundColor = .clear
        list.register(EpisodeCell.self, forCellReuseIdentifier: "episode")
        list.dataSource = self
        list.delegate = self
        list.contentInsetAdjustmentBehavior = .never
        list.contentInset = UIEdgeInsets(top: Layout.points(6), left: 0, bottom: Layout.points(24), right: 0)
        list.showsVerticalScrollIndicator = false
        tabs.onSelect = { [weak self] in self?.onSeason?($0) }
        status.font = .app(.bodyLarge)
        status.numberOfLines = 0
        status.textAlignment = .center
        let column = UIStackView(arrangedSubviews: [status, retry])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = Layout.points(16)
        for v in [tabs, list, column] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        let height = tabs.heightAnchor.constraint(equalToConstant: 0)
        tabsHeight = height
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: topAnchor),
            tabs.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabs.trailingAnchor.constraint(equalTo: trailingAnchor),
            height,
            list.topAnchor.constraint(equalTo: tabs.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: leadingAnchor),
            list.trailingAnchor.constraint(equalTo: trailingAnchor),
            list.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.centerXAnchor.constraint(equalTo: centerXAnchor),
            column.centerYAnchor.constraint(equalTo: centerYAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.9),
        ])
        let (area, bar) = (self as UIView, tabs)
        between = FocusStrip(in: area) { guide in
            [
                guide.leadingAnchor.constraint(equalTo: area.leadingAnchor),
                guide.trailingAnchor.constraint(equalTo: area.trailingAnchor),
                guide.heightAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            ]
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Content

    func show(_ state: SeriesModel.State, target: String?) {
        self.wanted = target
        guard state != self.state else { return }
        let old = self.state
        self.state = state
        let hasTabs = state.seasons.count > 1
        tabs.isHidden = !hasTabs
        tabsHeight?.constant = hasTabs ? Layout.points(54) : 0
        tabs.show(state.seasons, picked: state.seasonId)

        let palette = Theme.current.palette
        let isEmpty = state.episodes.items.isEmpty
        let error = state.seasonsError ?? (isEmpty ? state.episodesError : nil)
        let isLoading = state.isLoadingSeasons || state.isLoadingEpisodes || (state.seasonId != nil && !state.episodes.hasLoaded)
        let nothing = state.seasons.isEmpty ? Copy.Title.noSeasons : Copy.Title.noEpisodes
        status.isHidden = !isEmpty
        status.text = error ?? (isLoading ? Copy.loading : nothing)
        status.textColor = UIColor(error == nil ? palette.textMuted : palette.error)
        retry.isHidden = error == nil

        if old?.seasonId != state.seasonId { focusedRow = nil }
        if episodes != state.episodes.items {
            // A page that came in can move every row; the one in use is found again by its id.
            let used = focusedRow.flatMap { episodes.indices.contains($0) ? episodes[$0].id : nil }
            episodes = state.episodes.items
            heights = [:]
            focusedRow = used.flatMap { id in episodes.firstIndex { $0.id == id } }
            list.reloadData()
        } else if old?.fractions != state.fractions || old?.continueEpisode != state.continueEpisode {
            // A line that comes or goes changes a row's height.
            heights = [:]
            for case let cell as EpisodeCell in list.visibleCells {
                if let row = list.indexPath(for: cell)?.row { fill(cell, row) }
            }
            if window != nil { list.performBatchUpdates(nil) } else { list.reloadData() }
        }
        updateStrip()
    }

    private func art(of episode: MediaItem) -> String? { ImageAddress.resolved(episode.screenshotUri, server: server) }

    private func facts(of episode: MediaItem, in state: SeriesModel.State) -> String {
        TitlePageRules.episodeLine(
            episode, series: state.series.displayTitle, isResume: episode.id == state.continueEpisode?.id, fraction: state.fractions[episode.id]
        )
    }

    private func fill(_ cell: EpisodeCell, _ row: Int) {
        guard let state, episodes.indices.contains(row) else { return }
        let episode = episodes[row]
        cell.show(
            episode, at: row, series: state.series.displayTitle, facts: facts(of: episode, in: state),
            fraction: state.fractions[episode.id], picture: art(of: episode)
        )
    }

    // MARK: Focus

    /// Where focus lands when it is sent here; not in the list while pages still come in.
    var entrance: [any UIFocusEnvironment] {
        if !episodes.isEmpty, state?.isLoadingEpisodes == false { return [list] }
        if !retry.isHidden { return [retry] }
        return tabs.isHidden ? [] : [tabs]
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { entrance }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateStrip()
    }

    /// The page closes.
    func leave() {
        isLeaving = true
        updateStrip()
    }

    /// Up from the first episode leads to the picked season's tab, Down from any tab to the
    /// episodes. Between the rows themselves nothing is in the way.
    private func updateStrip() {
        if isLeaving {
            between?.lead(to: [])
            return
        }
        let focused = UIFocusSystem.focusSystem(for: self)?.focusedItem as? UIView
        let isInTabs = focused?.isDescendant(of: tabs) ?? false
        if isInTabs {
            between?.lead(to: episodes.isEmpty && retry.isHidden ? [] : entrance)
        } else {
            between?.lead(to: !tabs.isHidden && (focusedRow ?? 0) == 0 ? [tabs] : [])
        }
    }

    // MARK: Rows

    private static let gap = Layout.points(10)

    private func height(of row: Int) -> CGFloat {
        if measuredWidth != list.bounds.width {
            measuredWidth = list.bounds.width
            heights = [:]
        }
        let hasFocus = row == focusedRow
        if !hasFocus, let known = heights[row] { return known }
        guard let state, episodes.indices.contains(row) else { return 0 }
        let height = EpisodeCell.height(
            of: episodes[row], at: row, series: state.series.displayTitle, facts: facts(of: episodes[row], in: state),
            width: measuredWidth, hasFocus: hasFocus,
            hasPicture: art(of: episodes[row]) != nil
        ) + Self.gap
        if !hasFocus { heights[row] = height }
        return height
    }

    /// The row in use at the top, as far as there is enough under it.
    private var pinnedOffset: CGFloat {
        let above = (0..<(focusedRow ?? 0)).reduce(CGFloat(0)) { $0 + height(of: $1) }
        let all = episodes.indices.reduce(CGFloat(0)) { $0 + height(of: $1) }
        let end = all + list.contentInset.bottom - list.bounds.height
        return max(min(above - list.contentInset.top, end), -list.contentInset.top)
    }
}

extension EpisodesView: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ list: UITableView, numberOfRowsInSection section: Int) -> Int { episodes.count }

    func tableView(_ list: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = list.dequeueReusableCell(withIdentifier: "episode", for: path)
        if let cell = cell as? EpisodeCell { fill(cell, path.row) }
        return cell
    }

    func tableView(_ list: UITableView, heightForRowAt path: IndexPath) -> CGFloat { height(of: path.row) }

    func tableView(_ list: UITableView, didSelectRowAt path: IndexPath) {
        list.deselectRow(at: path, animated: false)
        onPlay?(episodes[path.row])
    }

    func indexPathForPreferredFocusedView(in list: UITableView) -> IndexPath? {
        episodes.isEmpty ? nil : IndexPath(row: episodes.firstIndex { $0.id == wanted } ?? 0, section: 0)
    }

    func tableView(_ list: UITableView, didUpdateFocusIn context: UITableViewFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        guard let row = context.nextFocusedIndexPath?.row, episodes.indices.contains(row) else {
            // The row that had it closes again, when focus only went elsewhere on this page. When the page
            // itself goes, the table is left alone: it takes focus back to its row during an update, and
            // focus stayed behind on a page that was gone.
            guard page.holds(context.nextFocusedItem) else { return }
            focusedRow = nil
            coordinator.addCoordinatedAnimations({ list.performBatchUpdates(nil) })
            return
        }
        focusedRow = row
        wanted = episodes[row].id
        onFocus?(episodes[row])
        coordinator.addCoordinatedAnimations({
            list.performBatchUpdates(nil)
            list.contentOffset.y = self.pinnedOffset
        })
        updateStrip()
    }

    /// The focus engine scrolls too, just far enough to show the row: it is told the same place.
    func scrollViewWillEndDragging(_ view: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        if focusedRow != nil { targetContentOffset.pointee.y = pinnedOffset }
    }
}

/// Season 1, Season 2, …: the picked one is filled; the row fades where it goes on.
final class SeasonTabs: UIView, UIScrollViewDelegate {
    var onSelect: ((String) -> Void)?

    private let scroller = UIScrollView()
    private let row = UIStackView()
    private let fade = CAGradientLayer()
    private var ids: [String] = []
    private var picked: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        row.spacing = Layout.points(10)
        row.translatesAutoresizingMaskIntoConstraints = false
        scroller.showsHorizontalScrollIndicator = false
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.delegate = self
        scroller.addSubview(row)
        addSubview(scroller)
        let side = Layout.points(8)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor, constant: side),
            row.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor, constant: -side),
            row.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor, constant: Layout.points(4)),
            row.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor),
        ])
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer.mask = fade
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ seasons: [MediaItem], picked: String?) {
        self.picked = picked
        if seasons.map(\.id) != ids {
            ids = seasons.map(\.id)
            row.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for (i, season) in seasons.enumerated() {
                let button = ActionButton(title: EpisodeInfo.seasonLabel(of: season, at: i)) { [weak self] in self?.onSelect?(season.id) }
                row.addArrangedSubview(button)
            }
        }
        for (i, view) in row.arrangedSubviews.enumerated() { (view as? ActionButton)?.isMain = ids[i] == picked }
        setNeedsLayout()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        let i = ids.firstIndex { $0 == picked } ?? 0
        return row.arrangedSubviews.indices.contains(i) ? [row.arrangedSubviews[i]] : []
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroller.frame = bounds
        updateFade()
    }

    func scrollViewDidScroll(_ view: UIScrollView) { updateFade() }

    private func updateFade() {
        guard bounds.width > 0 else { return }
        let share = Double(Layout.points(56) / bounds.width)
        let goesLeft = scroller.contentOffset.x > 1
        let goesRight = scroller.contentOffset.x + scroller.bounds.width < scroller.contentSize.width - 1
        let (full, none) = (UIColor.black.cgColor, UIColor.clear.cgColor)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        fade.locations = [0, NSNumber(value: share), NSNumber(value: 1 - share), 1]
        fade.colors = [goesLeft ? none : full, full, full, goesRight ? none : full]
        CATransaction.commit()
    }
}

/// Number, still, title, facts and description; one line of text when the portal has no more
/// (Android: SeriesDetailScreen.kt EpisodeRow).
final class EpisodeCell: UITableViewCell {
    private let ground = UIView()
    private let number = LineLabel(.titleMedium, .medium)
    private let picture = RemoteImageView(frame: .zero)
    private let track = UIView()
    private let bar = UIView()
    private let title = UILabel()
    private let facts = UILabel()
    private let overview = UILabel()
    private var hasPicture = false
    private var fraction = 0.0

    private static let pictureSize = CGSize(width: Layout.points(130), height: Layout.points(130 * 9 / 16))
    private static let titleFont = UIFont.app(.titleSmall, .semibold)
    private static let smallFont = UIFont.app(.bodySmall)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        focusStyle = .custom
        isAccessibilityElement = true
        accessibilityTraits = .button
        let palette = Theme.current.palette
        ground.layer.cornerRadius = Layout.points(12)
        number.textAlignment = .center
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = Layout.points(6)
        picture.backgroundColor = UIColor(FixedColor.glassFill)
        track.backgroundColor = UIColor(white: 1, alpha: 0.25)
        track.layer.cornerRadius = Layout.points(2)
        track.clipsToBounds = true
        bar.backgroundColor = UIColor(palette.primary)
        track.addSubview(bar)
        title.font = Self.titleFont
        title.textColor = UIColor(palette.text)
        for label in [facts, overview] {
            label.font = Self.smallFont
            label.textColor = UIColor(palette.textMuted)
        }
        contentView.addSubview(ground)
        for v in [number, picture, track, title, facts, overview] as [UIView] { ground.addSubview(v) }
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ episode: MediaItem, at index: Int, series: String, facts line: String, fraction: Double?, picture address: String?) {
        number.text = String(EpisodeInfo.number(of: episode, at: index))
        title.text = EpisodeInfo.title(of: episode, at: index, series: series)
        facts.text = line
        overview.text = Self.overview(of: episode)
        hasPicture = address != nil
        self.fraction = fraction ?? 0
        picture.isHidden = !hasPicture
        picture.show(ImageAddress.downsized(address, to: ImageAddress.cardPoster), size: Self.pictureSize)
        accessibilityLabel = title.text
        accessibilityValue = facts.text
        setNeedsLayout()
    }

    private static func overview(of episode: MediaItem) -> String {
        (episode.overview ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        coordinator.addCoordinatedAnimations({
            self.updateLook()
            self.setNeedsLayout()
            self.layoutIfNeeded()
        })
    }

    private func updateLook() {
        let palette = Theme.current.palette
        number.textColor = UIColor(isFocused ? palette.text : palette.textMuted)
        ground.backgroundColor = isFocused ? UIColor(FixedColor.glassFillFocused) : .clear
        ground.layer.borderColor = UIColor(palette.focus).cgColor
        ground.layer.borderWidth = isFocused ? Layout.points(2) : 0
        title.numberOfLines = isFocused ? 2 : 1
        overview.numberOfLines = isFocused ? 0 : 2
    }

    // MARK: Measures

    private struct Measures {
        var title: CGFloat
        /// With the space over it; 0 without any.
        var facts: CGFloat
        var overview: CGFloat
        var text: CGFloat
        var row: CGFloat
    }

    private static let side = Layout.points(8)

    /// In the ground, whose own edge is `side`.
    private static func textLeft(hasPicture: Bool) -> CGFloat {
        Layout.points(10 + 36 + 14) + (hasPicture ? Layout.points(6) + pictureSize.width : 0)
    }

    private static func textHeight(_ text: String, _ font: UIFont, _ width: CGFloat, lines: Int) -> CGFloat {
        if text.isEmpty { return 0 }
        let size = CGSize(width: width, height: .greatestFiniteMagnitude)
        let all = (text as NSString).boundingRect(with: size, options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height
        return ceil(lines == 0 ? all : min(all, font.lineHeight * CGFloat(lines)))
    }

    private static func measure(
        title: String, facts: String, overview: String, width: CGFloat, hasFocus: Bool, hasPicture: Bool
    ) -> Measures {
        let textWidth = max(width - 2 * side - textLeft(hasPicture: hasPicture) - Layout.points(10), 1)
        let titleHeight = textHeight(title, titleFont, textWidth, lines: hasFocus ? 2 : 1)
        let overviewHeight = textHeight(overview, smallFont, textWidth, lines: hasFocus ? 0 : 2)
        let under = overviewHeight > 0 ? Layout.points(3) + overviewHeight : 0
        let factsHeight = facts.isEmpty ? 0 : Layout.points(1) + ceil(smallFont.lineHeight)
        let text = titleHeight + factsHeight + under
        let edge = Layout.points(!hasPicture && overviewHeight == 0 ? 4 : 8)
        let row = max(text, hasPicture ? pictureSize.height : 0) + 2 * edge
        return Measures(title: titleHeight, facts: factsHeight, overview: overviewHeight, text: text, row: row)
    }

    static func height(
        of episode: MediaItem, at index: Int, series: String, facts: String, width: CGFloat, hasFocus: Bool, hasPicture: Bool
    ) -> CGFloat {
        let title = EpisodeInfo.title(of: episode, at: index, series: series)
        return measure(
            title: title, facts: facts, overview: overview(of: episode), width: width, hasFocus: hasFocus, hasPicture: hasPicture
        ).row
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let m = Self.measure(
            title: title.text ?? "", facts: facts.text ?? "", overview: overview.text ?? "", width: bounds.width, hasFocus: isFocused, hasPicture: hasPicture
        )
        ground.frame = CGRect(x: Self.side, y: 0, width: bounds.width - 2 * Self.side, height: m.row)
        let numberHeight = number.intrinsicContentSize.height
        number.frame = CGRect(x: Layout.points(10), y: (m.row - numberHeight) / 2, width: Layout.points(36), height: numberHeight)
        let corner = CGPoint(x: number.frame.maxX + Layout.points(6), y: (m.row - Self.pictureSize.height) / 2)
        picture.frame = CGRect(origin: corner, size: Self.pictureSize)
        track.isHidden = !hasPicture || fraction <= 0
        track.frame = CGRect(
            x: picture.frame.minX + Layout.points(5), y: picture.frame.maxY - Layout.points(9),
            width: picture.frame.width - Layout.points(10), height: Layout.points(4)
        )
        bar.frame = CGRect(x: 0, y: 0, width: track.frame.width * CGFloat(min(max(fraction, 0), 1)), height: track.frame.height)
        let left = Self.textLeft(hasPicture: hasPicture)
        let width = ground.bounds.width - left - Layout.points(10)
        let top = (m.row - m.text) / 2
        title.frame = CGRect(x: left, y: top, width: width, height: m.title)
        let line = ceil(Self.smallFont.lineHeight)
        facts.frame = CGRect(x: left, y: title.frame.maxY + Layout.points(1), width: width, height: line)
        overview.frame = CGRect(x: left, y: title.frame.maxY + m.facts + Layout.points(3), width: width, height: m.overview)
    }
}
