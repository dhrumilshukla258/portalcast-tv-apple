import PortalCastCore
import UIKit

/// One card of a row.
enum Card: Hashable {
    case watching(ContinueEntry)
    case title(MediaItem)
    case face(PersonHit)
    case seeAll
    /// Stands in for a card of a row that is still loading.
    case empty(Int)
}

/// A card that grows and gets a ring with focus, with text under it that does not move.
class CardCell: UICollectionViewCell {
    /// For the page that grows out of it.
    static weak var lastFocused: CardCell?

    let card = UIView()
    let label = UILabel()
    /// A smaller line under the title, where there is one.
    let detail = UILabel()
    // What a card looks like; posters and Continue Watching take the theme's (ThemeStyle).
    var focusScale: CGFloat { CGFloat(Design.posterFocusScale) }
    var corner: Double { Design.cardRadius }
    var ring: Double { Design.cardRing }
    var restingBorder: UIColor { UIColor(FixedColor.glassBorder) }
    var restingFill: UIColor { UIColor(FixedColor.glassFill) }
    var focusedFill: UIColor { UIColor(FixedColor.glassFillFocused) }
    var restingText: UIColor { UIColor(Theme.current.palette.textMuted) }
    var glow: Glow? { nil }
    /// Under the card, as `card` itself clips. Its opacity is all that changes.
    private var glowView: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
        card.clipsToBounds = true
        card.layer.cornerRadius = Layout.points(corner)
        card.layer.cornerCurve = .continuous
        detail.font = .app(.bodySmall)
        contentView.addSubview(card)
        contentView.addSubview(label)
        contentView.addSubview(detail)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func prepareForReuse() {
        super.prepareForReuse()
        updateLook()
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if isFocused { Self.lastFocused = self }
        // Above its neighbours while it is larger.
        layer.zPosition = isFocused ? 1 : 0
        UIView.animate(withDuration: Design.focusTime, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
            self.updateLook()
        }
    }

    func updateLook() {
        let palette = Theme.current.palette
        card.backgroundColor = isFocused ? focusedFill : restingFill
        card.layer.borderColor = (isFocused ? UIColor(palette.focus) : restingBorder).cgColor
        card.layer.borderWidth = Layout.points(isFocused ? ring : 1)
        card.transform = isFocused ? CGAffineTransform(scaleX: focusScale, y: focusScale) : .identity
        label.textColor = isFocused ? UIColor(palette.text) : restingText
        detail.textColor = UIColor(palette.textMuted)
        updateGlow()
    }

    /// Made at the first `updateLook`, which the card's own `init` asks for, so never inside an animation.
    private func updateGlow() {
        guard let glow else {
            glowView?.alpha = 0
            return
        }
        if glowView == nil {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.layer.shadowColor = UIColor(glow.color).cgColor
            view.layer.shadowOpacity = 1
            view.layer.shadowOffset = .zero
            view.layer.shadowRadius = Layout.points(glow.radius) / 2
            contentView.insertSubview(view, belowSubview: card)
            glowView = view
            shapeGlow()
        }
        glowView?.alpha = isFocused ? 1 : 0
        glowView?.transform = card.transform
    }

    private func shapeGlow() {
        guard let glowView else { return }
        glowView.bounds = card.bounds
        glowView.center = card.center
        glowView.layer.shadowPath = UIBezierPath(roundedRect: card.bounds, cornerRadius: card.layer.cornerRadius).cgPath
    }

    /// Called after `show`, and when the row comes near or goes far away.
    func setPictures(shown: Bool) {}

    /// Places `card` in untransformed coordinates.
    func placeCard(_ frame: CGRect) {
        card.bounds = CGRect(origin: .zero, size: frame.size)
        card.center = CGPoint(x: frame.midX, y: frame.midY)
        shapeGlow()
    }
}

/// A 2:3 poster with badges and its title under it (Android: ui/discover/DiscoverCards.kt PosterCard).
final class PosterCell: CardCell {
    private let art = RemoteImageView(frame: .zero)
    private let missing = UILabel()
    private let badge = PillLabel()
    private let channel = ChannelBadge(height: 22)
    private var item: MediaItem?
    private var server: String?
    /// A person in a poster's place keeps the plain look in every theme, as on Android.
    private var isPerson = false
    private var look: CardLook { Theme.current.style.cards }
    override var focusScale: CGFloat { isPerson ? super.focusScale : CGFloat(look.posterScale) }
    override var corner: Double { isPerson ? super.corner : look.posterCorner }
    override var ring: Double { isPerson ? super.ring : look.ring }
    override var restingBorder: UIColor { isPerson ? super.restingBorder : UIColor(look.posterBorder) }
    override var restingFill: UIColor { isPerson ? super.restingFill : UIColor(look.posterFill) }
    override var focusedFill: UIColor { isPerson ? super.focusedFill : UIColor(look.posterFocusedFill) }
    override var restingText: UIColor { isPerson ? super.restingText : UIColor(look.captionRest) }
    override var glow: Glow? { isPerson ? nil : look.glow }
    /// The line under the title follows it, however many of these it takes.
    var titleLines = 1 { didSet { label.numberOfLines = titleLines } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        missing.font = .app(.bodyMedium)
        missing.numberOfLines = 4
        missing.textAlignment = .center
        badge.layer.cornerCurve = .continuous
        badge.clipsToBounds = true
        channel.onResize = { [weak self] in self?.setNeedsLayout() }
        NotificationCenter.default.addObserver(self, selector: #selector(updateDimming), name: .iptvChanged, object: nil)
        for v in [missing, art, channel, badge] as [UIView] { card.addSubview(v) }
        dress(isPerson: false)
    }

    private func dress(isPerson: Bool) {
        self.isPerson = isPerson
        card.layer.cornerRadius = Layout.points(corner)
        label.font = .app(.bodyMedium, UIFont.Weight(isPerson ? .regular : look.captionWeight ?? .regular))
        updateLook()
    }

    /// A title that cannot be played now. People are never dimmed.
    @objc private func updateDimming() {
        contentView.alpha = IptvOffline.isOn && item != nil && item?.localBadge == nil ? IptvOffline.dimmed : 1
    }

    /// What a poster of this width takes with its texts.
    static func height(width: CGFloat, hasDetail: Bool, titleLines: Int = 1) -> CGFloat {
        let texts = TextSize.bodyMedium.lineHeight * Double(titleLines) + (hasDetail ? TextSize.bodySmall.lineHeight : 0)
        // A person among them grows as in Classic.
        let scale = CGFloat(max(Theme.current.style.cards.posterScale, Design.posterFocusScale))
        return (width * 1.5 + gap(under: width * 1.5, scale: scale) + Layout.points(texts)).rounded(.up)
    }

    /// Under the poster as large as it gets, so that it never covers its title.
    private static func gap(under height: CGFloat, scale: CGFloat) -> CGFloat { Layout.points(8) + height * (scale - 1) / 2 }

    func show(_ item: MediaItem, server: String?, detail line: String? = nil) {
        self.item = item
        self.server = server
        dress(isPerson: false)
        detail.text = line
        label.text = item.displayTitle
        missing.text = item.displayTitle
        missing.textColor = UIColor(Theme.current.palette.textMuted)
        accessibilityLabel = [item.displayTitle, item.displayYear, item.displayRating].compactMap { $0 }.joined(separator: ", ")
        if let local = item.localBadge {
            badge.attributedText = nil
            badge.text = local
            badge.font = .app(.labelSmall, .bold)
            badge.textColor = .white
            badge.backgroundColor = UIColor(FixedColor.localBadge)
        } else if look.ratingBadge, let rating = item.badgeRating {
            let text = NSMutableAttributedString(string: "★", attributes: [.foregroundColor: UIColor(FixedColor.rating)])
            text.append(NSAttributedString(string: " \(rating)", attributes: [.foregroundColor: UIColor(Theme.current.palette.text)]))
            badge.font = .app(.labelSmall, .semibold)
            badge.attributedText = text
            badge.backgroundColor = UIColor(white: 0, alpha: 0.6)
        }
        badge.isHidden = item.localBadge == nil && (item.badgeRating == nil || !look.ratingBadge)
        updateDimming()
        setNeedsLayout()
    }

    /// A person in a poster's place: photo, name, "Actor · 112".
    func show(person: PersonHit, server: String?) {
        item = nil
        dress(isPerson: true)
        updateDimming()
        label.text = person.name
        missing.text = person.initials
        missing.textColor = UIColor(Theme.current.palette.textMuted)
        detail.text = person.shortLine
        accessibilityLabel = person.name
        badge.isHidden = true
        channel.show(nil, logo: nil)
        let width = contentView.bounds.width
        art.show(ImageAddress.resolved(person.largePhoto, server: server), size: CGSize(width: width, height: width * 1.5))
        setNeedsLayout()
    }

    override func setPictures(shown: Bool) {
        guard let item else { return }
        let width = contentView.bounds.width
        let poster = ImageAddress.downsized(ImageAddress.resolved(item.screenshotUri, server: server), to: ImageAddress.cardPoster)
        art.show(shown ? poster : nil, size: CGSize(width: width, height: width * 1.5))
        channel.show(item.network, logo: shown ? ImageAddress.resolved(item.networkLogo, server: server) : nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        let height = width * 1.5
        placeCard(CGRect(x: 0, y: 0, width: width, height: height))
        art.frame = card.bounds
        missing.frame = card.bounds.insetBy(dx: Layout.points(8), dy: Layout.points(8))
        let edge = Layout.points(6)
        let size = badge.intrinsicContentSize
        badge.frame = CGRect(x: width - size.width - edge, y: edge, width: size.width, height: size.height)
        badge.layer.cornerRadius = item?.localBadge != nil ? Layout.points(6) : size.height / 2
        let own = channel.intrinsicContentSize
        // Up to the rating and not over it.
        let beside = (badge.isHidden ? width : badge.frame.minX) - 2 * edge + (badge.isHidden ? 0 : edge / 2)
        channel.frame = CGRect(x: edge, y: edge, width: min(own.width, beside), height: own.height)
        let line = Layout.points(TextSize.bodyMedium.lineHeight)
        let room = CGSize(width: width, height: line * CGFloat(titleLines))
        let title = titleLines == 1 ? line : min(max(label.sizeThatFits(room).height, line), room.height)
        label.frame = CGRect(x: 0, y: height + Self.gap(under: height, scale: focusScale), width: width, height: title)
        detail.frame = CGRect(x: 0, y: label.frame.maxY, width: width, height: Layout.points(TextSize.bodySmall.lineHeight))
    }
}

/// Continue Watching: a wide picture with a bar, the title and "S1·Pilot · 23 min left". A theme may draw it as a
/// poster instead, the bar inside the art and the time left on a line of its own (CardLook.continuePosterShare).
final class WideCell: CardCell {
    private let art = RemoteImageView(frame: .zero)
    private let track = UIView()
    private let bar = UIView()
    /// The second line under a poster.
    private let left = UILabel()
    private var entry: ContinueEntry?
    private var server: String?

    private var look: CardLook { Theme.current.style.cards }
    private var isPoster: Bool { look.continuePosterShare != nil }
    override var focusScale: CGFloat { CGFloat(look.wideScale) }
    override var corner: Double { look.posterCorner }
    override var ring: Double { look.ring }
    override var restingBorder: UIColor { UIColor(look.posterBorder) }
    override var restingFill: UIColor { UIColor(look.posterFill) }
    override var focusedFill: UIColor { UIColor(look.posterFocusedFill) }
    override var glow: Glow? { look.glow }

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        track.backgroundColor = UIColor(look.continueBarTrack)
        track.layer.cornerRadius = Layout.points(look.barInset > 0 ? 2 : 0)
        track.clipsToBounds = true
        label.font = .app(.bodyMedium, .medium)
        left.font = .app(.bodySmall)
        track.addSubview(bar)
        for v in [art, track] as [UIView] { card.addSubview(v) }
        contentView.addSubview(left)
        updateLook()
    }

    func show(_ entry: ContinueEntry, server: String?) {
        self.entry = entry
        self.server = server
        label.text = entry.title
        let lines = entry.detail.map { isPoster ? HomeRules.detailLines($0) : [$0] } ?? []
        detail.text = lines.first
        left.text = lines.count > 1 ? lines[1] : nil
        accessibilityLabel = [entry.title, entry.detail].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    /// The art's height for its width.
    private func artHeight(_ width: CGFloat) -> CGFloat { isPoster ? width * 3 / 2 : width * 9 / 16 }

    override func setPictures(shown: Bool) {
        guard let entry else { return }
        let wide = ImageAddress.downsized(ImageAddress.resolved(entry.widePath, server: server), to: ImageAddress.wideCard)
        let poster = ImageAddress.downsized(ImageAddress.resolved(entry.target.screenshotUri, server: server), to: ImageAddress.cardPoster)
        let width = isPoster ? contentView.bounds.width : Layout.points(Design.wideCardWidth)
        art.show(shown ? (isPoster ? poster ?? wide : wide ?? poster) : nil, size: CGSize(width: width, height: artHeight(width)))
    }

    override func updateLook() {
        super.updateLook()
        let palette = Theme.current.palette
        bar.backgroundColor = UIColor(look.progress)
        label.textColor = UIColor(palette.text).withAlphaComponent(isFocused ? 1 : 0.9)
        left.textColor = UIColor(palette.textMuted)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        let height = artHeight(width)
        placeCard(CGRect(x: 0, y: 0, width: width, height: height))
        art.frame = card.bounds
        let (thick, inset) = (Layout.points(4), Layout.points(look.barInset))
        track.frame = CGRect(x: inset, y: height - inset - thick, width: width - 2 * inset, height: thick)
        bar.frame = CGRect(x: 0, y: 0, width: track.bounds.width * CGFloat(entry?.progressPercent ?? 0) / 100, height: thick)
        let line = Layout.points(TextSize.bodyMedium.lineHeight)
        let small = Layout.points(TextSize.bodySmall.lineHeight)
        label.frame = CGRect(x: 0, y: height + Layout.points(10), width: width, height: line)
        detail.frame = CGRect(x: 0, y: label.frame.maxY, width: width, height: small)
        left.frame = detail.frame.offsetBy(dx: 0, dy: small)
    }
}

/// A round photo with the name under it; also the last one, "See all".
final class FaceCell: CardCell {
    private let art = RemoteImageView(frame: .zero)
    private let initials = UILabel()
    private let arrow = UIImageView(image: UIImage(systemName: "chevron.right"))
    private var photo: String?

    override var restingBorder: UIColor { .clear }

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        initials.font = .app(.titleLarge)
        initials.textAlignment = .center
        arrow.contentMode = .scaleAspectFit
        label.font = .app(.bodySmall)
        label.textAlignment = .center
        detail.textAlignment = .center
        for v in [initials, arrow, art] as [UIView] { card.addSubview(v) }
        updateLook()
    }

    /// nil: "See all".
    func show(_ person: PersonHit?, server: String?) {
        let palette = Theme.current.palette
        photo = ImageAddress.resolved(person?.photo, server: server)
        initials.text = person?.initials
        initials.textColor = UIColor(palette.textMuted)
        arrow.tintColor = UIColor(palette.text)
        arrow.isHidden = person != nil
        label.text = person?.name ?? Copy.seeAll
        accessibilityLabel = label.text
    }

    override func setPictures(shown: Bool) {
        let side = Layout.points(Design.faceSize)
        art.show(shown ? photo : nil, size: CGSize(width: side, height: side))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = contentView.bounds.width
        placeCard(CGRect(x: 0, y: 0, width: side, height: side))
        card.layer.cornerRadius = side / 2
        card.layer.cornerCurve = .circular
        art.frame = card.bounds
        initials.frame = card.bounds
        arrow.frame = card.bounds.insetBy(dx: side / 3, dy: side / 3)
        label.frame = CGRect(x: 0, y: side + Layout.points(8), width: side, height: Layout.points(TextSize.bodySmall.lineHeight))
        detail.frame = label.frame.offsetBy(dx: 0, dy: label.frame.height)
    }
}

/// The last card of a long row, or one that is still loading.
final class SeeAllCell: CardCell {
    private let arrow = UIImageView(image: UIImage(systemName: "chevron.right"))
    private let text = UILabel()

    override var focusScale: CGFloat { 1.06 }
    override var corner: Double { Theme.current.style.cards.posterCorner }

    override init(frame: CGRect) {
        super.init(frame: frame)
        arrow.contentMode = .scaleAspectFit
        text.text = Copy.seeAll
        text.font = .app(.titleSmall, .medium)
        text.textAlignment = .center
        for v in [arrow, text] as [UIView] { card.addSubview(v) }
        updateLook()
    }

    func show(isEmpty: Bool) {
        arrow.isHidden = isEmpty
        text.isHidden = isEmpty
        accessibilityLabel = isEmpty ? Copy.loading : Copy.seeAll
        let palette = Theme.current.palette
        arrow.tintColor = UIColor(palette.text)
        text.textColor = UIColor(palette.text)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        placeCard(CGRect(x: 0, y: 0, width: width, height: width * 1.5))
        let side = Layout.points(40)
        let line = Layout.points(20)
        let top = (card.bounds.height - side - line) / 2
        arrow.frame = CGRect(x: (width - side) / 2, y: top, width: side, height: side).insetBy(dx: side / 5, dy: side / 5)
        text.frame = CGRect(x: 0, y: top + side, width: width, height: line)
    }
}
