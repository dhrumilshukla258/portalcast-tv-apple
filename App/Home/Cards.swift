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
    let card = UIView()
    let label = UILabel()
    /// A smaller line under the title, where there is one.
    let detail = UILabel()
    var focusScale: CGFloat { CGFloat(Design.posterFocusScale) }
    var restingBorder: UIColor { UIColor(FixedColor.glassBorder) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
        card.clipsToBounds = true
        card.layer.cornerRadius = Layout.points(Design.cardRadius)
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
        // Above its neighbours while it is larger.
        layer.zPosition = isFocused ? 1 : 0
        UIView.animate(withDuration: Design.focusTime, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
            self.updateLook()
        }
    }

    func updateLook() {
        let palette = Theme.current.palette
        card.backgroundColor = UIColor(isFocused ? FixedColor.glassFillFocused : FixedColor.glassFill)
        card.layer.borderColor = (isFocused ? UIColor(palette.focus) : restingBorder).cgColor
        card.layer.borderWidth = Layout.points(isFocused ? Design.cardRing : 1)
        card.transform = isFocused ? CGAffineTransform(scaleX: focusScale, y: focusScale) : .identity
        label.textColor = UIColor(isFocused ? palette.text : palette.textMuted)
        detail.textColor = UIColor(palette.textMuted)
    }

    /// Called after `show`, and when the row comes near or goes far away.
    func setPictures(shown: Bool) {}

    /// Places `card` in untransformed coordinates.
    func placeCard(_ frame: CGRect) {
        card.bounds = CGRect(origin: .zero, size: frame.size)
        card.center = CGPoint(x: frame.midX, y: frame.midY)
    }
}

/// A 2:3 poster with badges and its title under it (Android: ui/discover/DiscoverCards.kt PosterCard).
final class PosterCell: CardCell {
    private let art = RemoteImageView(frame: .zero)
    private let missing = UILabel()
    private let badge = PillLabel()
    private let channelGround = UIView()
    private let channelLogo = RemoteImageView(frame: .zero)
    private let channelName = PillLabel()
    private var item: MediaItem?
    private var server: String?
    /// The line under the title follows it, however many of these it takes.
    var titleLines = 1 { didSet { label.numberOfLines = titleLines } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        missing.font = .app(.bodyMedium)
        missing.numberOfLines = 4
        missing.textAlignment = .center
        label.font = .app(.bodyMedium)
        badge.layer.cornerCurve = .continuous
        badge.clipsToBounds = true
        channelGround.backgroundColor = UIColor(white: 0, alpha: 0.6)
        channelGround.layer.cornerRadius = Layout.points(6)
        channelLogo.contentMode = .scaleAspectFit
        channelName.font = .app(.labelSmall, .medium)
        channelName.textColor = .white
        for v in [missing, art, channelGround, channelLogo, channelName, badge] as [UIView] { card.addSubview(v) }
        updateLook()
    }

    /// What a poster of this width takes with its texts.
    static func height(width: CGFloat, hasDetail: Bool, titleLines: Int = 1) -> CGFloat {
        let texts = TextSize.bodyMedium.lineHeight * Double(titleLines) + (hasDetail ? TextSize.bodySmall.lineHeight : 0)
        return (width * 1.5 + gap(under: width * 1.5) + Layout.points(texts)).rounded(.up)
    }

    /// Under the poster as large as it gets, so that it never covers its title.
    private static func gap(under height: CGFloat) -> CGFloat { Layout.points(8) + height * CGFloat(Design.posterFocusScale - 1) / 2 }

    func show(_ item: MediaItem, server: String?, detail line: String? = nil) {
        self.item = item
        self.server = server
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
        } else if let rating = item.badgeRating {
            let text = NSMutableAttributedString(string: "★", attributes: [.foregroundColor: UIColor(FixedColor.rating)])
            text.append(NSAttributedString(string: " \(rating)", attributes: [.foregroundColor: UIColor(Theme.current.palette.text)]))
            badge.font = .app(.labelSmall, .semibold)
            badge.attributedText = text
            badge.backgroundColor = UIColor(white: 0, alpha: 0.6)
        }
        badge.isHidden = item.localBadge == nil && item.badgeRating == nil
        channelName.text = item.network
        setNeedsLayout()
    }

    /// A person in a poster's place: photo, name, "Actor · 112".
    func show(person: PersonHit, server: String?) {
        item = nil
        label.text = person.name
        missing.text = person.initials
        missing.textColor = UIColor(Theme.current.palette.textMuted)
        detail.text = person.shortLine
        accessibilityLabel = person.name
        for v in [badge, channelGround, channelName] as [UIView] { v.isHidden = true }
        channelLogo.show(nil, size: .zero)
        let width = contentView.bounds.width
        art.show(ImageAddress.resolved(person.largePhoto, server: server), size: CGSize(width: width, height: width * 1.5))
        setNeedsLayout()
    }

    override func setPictures(shown: Bool) {
        guard let item else { return }
        let width = contentView.bounds.width
        let poster = ImageAddress.downsized(ImageAddress.resolved(item.screenshotUri, server: server), to: ImageAddress.cardPoster)
        art.show(shown ? poster : nil, size: CGSize(width: width, height: width * 1.5))
        let logo = shown && item.network != nil ? ImageAddress.resolved(item.networkLogo, server: server) : nil
        channelGround.isHidden = item.network == nil
        channelName.isHidden = item.network == nil
        channelLogo.show(logo, size: CGSize(width: Layout.points(66), height: Layout.points(22))) { [weak self] hasLogo in
            self?.channelName.isHidden = hasLogo || self?.item?.network == nil
            self?.setNeedsLayout()
        }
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
        if channelName.isHidden, let logo = channelLogo.image {
            let height = Layout.points(22)
            let width = min(height * logo.size.width / max(logo.size.height, 1), height * 3)
            channelLogo.frame = CGRect(x: edge * 2, y: edge + Layout.points(3), width: width, height: height)
            channelGround.frame = channelLogo.frame.insetBy(dx: -edge, dy: -Layout.points(3))
        } else {
            let size = channelName.intrinsicContentSize
            channelName.frame = CGRect(x: edge, y: edge, width: min(size.width, width - 2 * edge), height: size.height)
            channelGround.frame = channelName.frame
        }
        let line = Layout.points(TextSize.bodyMedium.lineHeight)
        let room = CGSize(width: width, height: line * CGFloat(titleLines))
        let title = titleLines == 1 ? line : min(max(label.sizeThatFits(room).height, line), room.height)
        label.frame = CGRect(x: 0, y: height + Self.gap(under: height), width: width, height: title)
        detail.frame = CGRect(x: 0, y: label.frame.maxY, width: width, height: Layout.points(TextSize.bodySmall.lineHeight))
    }
}

/// Continue Watching: a wide picture with a bar, the title and "S1·Pilot · 23 min left".
final class WideCell: CardCell {
    private let art = RemoteImageView(frame: .zero)
    private let track = UIView()
    private let bar = UIView()
    private var entry: ContinueEntry?
    private var server: String?

    override var focusScale: CGFloat { CGFloat(Design.wideFocusScale) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        track.backgroundColor = UIColor(white: 1, alpha: 0.2)
        label.font = .app(.bodyMedium, .medium)
        for v in [art, track, bar] as [UIView] { card.addSubview(v) }
        updateLook()
    }

    func show(_ entry: ContinueEntry, server: String?) {
        self.entry = entry
        self.server = server
        label.text = entry.title
        detail.text = entry.detail
        accessibilityLabel = [entry.title, entry.detail].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    override func setPictures(shown: Bool) {
        guard let entry else { return }
        let wide = ImageAddress.downsized(ImageAddress.resolved(entry.widePath, server: server), to: ImageAddress.wideCard)
        let poster = ImageAddress.downsized(ImageAddress.resolved(entry.target.screenshotUri, server: server), to: ImageAddress.cardPoster)
        let width = Layout.points(Design.wideCardWidth)
        art.show(shown ? wide ?? poster : nil, size: CGSize(width: width, height: width * 9 / 16))
    }

    override func updateLook() {
        super.updateLook()
        let palette = Theme.current.palette
        bar.backgroundColor = UIColor(palette.primary)
        label.textColor = UIColor(palette.text).withAlphaComponent(isFocused ? 1 : 0.9)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        let height = width * 9 / 16
        placeCard(CGRect(x: 0, y: 0, width: width, height: height))
        art.frame = card.bounds
        let thick = Layout.points(4)
        track.frame = CGRect(x: 0, y: height - thick, width: width, height: thick)
        bar.frame = CGRect(x: 0, y: height - thick, width: width * CGFloat(entry?.progressPercent ?? 0) / 100, height: thick)
        let line = Layout.points(TextSize.bodyMedium.lineHeight)
        label.frame = CGRect(x: 0, y: height + Layout.points(10), width: width, height: line)
        detail.frame = CGRect(x: 0, y: label.frame.maxY, width: width, height: Layout.points(TextSize.bodySmall.lineHeight))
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
