import PortalCastCore
import UIKit

/// What the hero tells about the card in focus.
struct Hero: Equatable {
    var item: MediaItem
    /// Continue Watching: how far, and "S1·Pilot · 23 min left".
    var percent: Int?
    var detail: String?

    init(_ item: MediaItem) { self.item = item }

    init(_ entry: ContinueEntry) {
        item = entry.target
        percent = entry.progressPercent
        detail = entry.detail
    }
}

/// The large picture at the top right, faded into the page (Android: ui/discover/DiscoverHero.kt).
final class HeroBackdrop: UIView {
    private let art = RemoteImageView(frame: .zero)
    private let across = CAGradientLayer()
    private let down = CAGradientLayer()
    private var waiting: Task<Void, Never>?
    private var hasPicture = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.alpha = 0.85
        art.frame = bounds
        art.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(art)
        let ground = UIColor(Theme.current.palette.background)
        func colors(_ alphas: [CGFloat]) -> [CGColor] { alphas.map { ground.withAlphaComponent($0).cgColor } }
        across.colors = colors([1, 0.7, 0.1, 0])
        across.locations = [0, 0.3, 0.65, 1]
        across.startPoint = CGPoint(x: 0, y: 0.5)
        across.endPoint = CGPoint(x: 1, y: 0.5)
        down.colors = colors([0.35, 0, 0.3, 1])
        down.locations = [0, 0.25, 0.6, 1]
        layer.addSublayer(across)
        layer.addSublayer(down)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        across.frame = bounds
        down.frame = bounds
        CATransaction.commit()
    }

    /// The first picture at once, another one after focus rested on its card. A title without one
    /// leaves the last.
    func show(_ url: String?) {
        waiting?.cancel()
        guard let url else { return }
        let size = bounds.size
        waiting = Task { [weak self, hasPicture] in
            if hasPicture { try? await Task.sleep(for: Design.heroImageDelay) }
            guard !Task.isCancelled, let self else { return }
            self.hasPicture = true
            self.art.show(url, size: size, fade: Design.heroFade)
        }
    }
}

/// Title, facts, how far in, and the overview, at the bottom left of the hero.
final class HeroInfo: UIView {
    private let title = UILabel()
    private let meta = UILabel()
    private let progress = UIStackView()
    private let track = UIView()
    private let bar = UIView()
    private let detail = UILabel()
    private let overview = UILabel()
    private var barWidth: NSLayoutConstraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let palette = Theme.current.palette
        title.font = .app(.headlineLarge, .bold)
        title.textColor = UIColor(palette.text)
        meta.font = .app(.titleSmall, .medium)
        meta.textColor = UIColor(palette.textMuted)
        detail.font = .app(.titleSmall, .medium)
        detail.textColor = UIColor(palette.text)
        overview.font = .app(.bodyMedium)
        overview.textColor = UIColor(palette.text).withAlphaComponent(0.85)
        track.backgroundColor = UIColor(white: 1, alpha: 0.2)
        track.layer.cornerRadius = Layout.points(2)
        track.clipsToBounds = true
        bar.backgroundColor = UIColor(palette.primary)
        bar.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(bar)
        progress.spacing = Layout.points(12)
        progress.alignment = .center
        progress.addArrangedSubview(track)
        progress.addArrangedSubview(detail)

        let column = UIStackView(arrangedSubviews: [title, meta, progress, overview])
        column.axis = .vertical
        column.alignment = .leading
        column.setCustomSpacing(Layout.points(6), after: title)
        column.setCustomSpacing(Layout.points(10), after: meta)
        column.setCustomSpacing(Layout.points(10), after: progress)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
            track.widthAnchor.constraint(equalToConstant: Layout.points(220)),
            track.heightAnchor.constraint(equalToConstant: Layout.points(4)),
            bar.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            bar.topAnchor.constraint(equalTo: track.topAnchor),
            bar.bottomAnchor.constraint(equalTo: track.bottomAnchor),
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ hero: Hero?) {
        isHidden = hero == nil
        guard let hero else { return }
        title.text = hero.item.displayTitle.isEmpty ? Copy.untitled : hero.item.displayTitle
        let facts = Formatting.metaLine(hero.item)
        meta.text = facts
        meta.isHidden = facts.isEmpty
        progress.isHidden = hero.percent == nil
        detail.text = hero.detail
        barWidth?.isActive = false
        barWidth = bar.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: max(CGFloat(hero.percent ?? 0) / 100, 0.0001))
        barWidth?.isActive = true
        // Always the same number of lines, so that nothing above moves with the length.
        let lines = hero.percent == nil ? 3 : 2
        overview.numberOfLines = lines
        overview.text = (hero.item.overview ?? "") + String(repeating: "\n", count: lines - 1)
    }
}
