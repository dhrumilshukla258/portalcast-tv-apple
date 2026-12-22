import PortalCastCore
import UIKit

/// How the guide's times are written here.
enum GuideClock {
    @MainActor static let uses24h = !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")

    static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}

/// A logo in its place, or the name's first letter (Android: ui/live/ChannelRow.kt ChannelLogo).
final class ChannelLogo: UIView {
    private let picture = RemoteImageView(frame: .zero)
    private let letter = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(FixedColor.glassFill)
        layer.cornerRadius = Layout.points(8)
        clipsToBounds = true
        picture.contentMode = .scaleAspectFit
        letter.font = .app(.titleMedium, .medium)
        letter.textColor = UIColor(Theme.current.palette.textMuted)
        letter.textAlignment = .center
        addSubview(letter)
        addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    /// `delay`: in a list, so that rows flying by load nothing.
    func show(_ url: String?, name: String, size: CGSize, delay: Duration = .zero) {
        letter.text = name.first { !$0.isWhitespace }.map { $0.uppercased() }
        letter.isHidden = false
        picture.show(url, size: size, delay: delay) { [weak self] hasPicture in self?.letter.isHidden = hasPicture }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        letter.frame = bounds
        picture.frame = bounds.insetBy(dx: Layout.points(2), dy: Layout.points(2))
    }
}

/// A thin bar: how far a programme is.
final class ProgressLine: UIView {
    private let bar = UIView()
    var fraction = 0.0 { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 1, alpha: 0.25)
        layer.cornerRadius = Layout.points(2)
        clipsToBounds = true
        bar.backgroundColor = UIColor(Theme.current.palette.primary)
        addSubview(bar)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        bar.frame = CGRect(x: 0, y: 0, width: bounds.width * CGFloat(min(max(fraction, 0), 1)), height: bounds.height)
    }
}

/// One channel: number, logo, name, what is on now with its bar, and what comes next. There are
/// thousands of them, so everything is placed by hand and nothing is measured twice (Android:
/// ui/live/ChannelRow.kt).
final class ChannelCell: UICollectionViewCell {
    static let height = Layout.points(72)
    private static let logoSize = CGSize(width: Layout.points(60), height: Layout.points(40))

    private let number = UILabel()
    private let logo = ChannelLogo(frame: .zero)
    private let name = UILabel()
    private let heart = UIImageView(image: UIImage(systemName: "heart.fill"))
    private let now = UILabel()
    private let bar = ProgressLine(frame: .zero)
    private let nextProgramme = UILabel()
    private var nameWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        let palette = Theme.current.palette
        contentView.layer.cornerRadius = Layout.points(12)
        number.font = .app(.labelLarge, .medium)
        number.textColor = UIColor(palette.textMuted)
        number.textAlignment = .right
        name.font = .app(.titleMedium, .semibold)
        name.textColor = UIColor(palette.text)
        now.font = .app(.bodySmall)
        now.textColor = UIColor(palette.text).withAlphaComponent(0.85)
        nextProgramme.font = .app(.bodySmall)
        nextProgramme.textColor = UIColor(palette.textMuted)
        heart.tintColor = UIColor(palette.error)
        heart.contentMode = .scaleAspectFit
        for v in [number, logo, name, heart, now, bar, nextProgramme] as [UIView] { contentView.addSubview(v) }
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    static func name(of channel: Channel) -> String { channel.displayName.isEmpty ? "Channel \(channel.id)" : channel.displayName }

    func show(_ channel: Channel, isFavourite: Bool, server: String?) {
        number.text = channel.number.map(String.init)
        name.text = Self.name(of: channel)
        nameWidth = name.intrinsicContentSize.width
        logo.show(ImageAddress.resolved(channel.artwork, server: server), name: name.text ?? "", size: Self.logoSize, delay: .milliseconds(120))
        accessibilityLabel = name.text
        set(isFavourite: isFavourite)
    }

    func set(isFavourite: Bool) {
        heart.isHidden = !isFavourite
        setNeedsLayout()
    }

    func show(_ programmes: (now: Programme?, next: Programme?), at nowMs: Int64) {
        now.text = programmes.now.map(LiveRules.title)
        now.isHidden = programmes.now == nil
        bar.isHidden = programmes.now == nil
        bar.fraction = programmes.now?.progress(at: nowMs) ?? 0
        nextProgramme.text = programmes.next.map { LiveRules.nextLine(of: $0, use24h: GuideClock.uses24h) }
        nextProgramme.isHidden = programmes.next == nil
        accessibilityValue = [now.text, nextProgramme.text].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let edge = Layout.points(10)
        let height = bounds.height
        number.frame = CGRect(x: edge, y: 0, width: Layout.points(44), height: height)
        logo.frame = CGRect(origin: CGPoint(x: number.frame.maxX + edge, y: (height - Self.logoSize.height) / 2), size: Self.logoSize)
        let left = logo.frame.maxX + Layout.points(12)
        let width = bounds.width - left - edge
        let (nameHeight, line) = (Layout.points(24), Layout.points(16))
        var block = nameHeight
        if !now.isHidden { block += Layout.points(2) + line }
        if !nextProgramme.isHidden { block += Layout.points(3) + line }
        var y = (height - block) / 2
        let heartSpace = heart.isHidden ? 0 : Layout.points(20)
        let nameShown = min(nameWidth, width - heartSpace)
        name.frame = CGRect(x: left, y: y, width: nameShown, height: nameHeight)
        heart.frame = CGRect(x: left + nameShown + Layout.points(6), y: y + Layout.points(5), width: Layout.points(14), height: Layout.points(14))
        y += nameHeight
        if !now.isHidden {
            y += Layout.points(2)
            let barWidth = Layout.points(56)
            now.frame = CGRect(x: left, y: y, width: width - barWidth - Layout.points(8), height: line)
            bar.frame = CGRect(x: left + width - barWidth, y: y + (line - Layout.points(4)) / 2, width: barWidth, height: Layout.points(4))
            y += line
        }
        if !nextProgramme.isHidden { nextProgramme.frame = CGRect(x: left, y: y + Layout.points(3), width: width, height: line) }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateLook()
    }

    private func updateLook() {
        let focus = Theme.current.palette.focus
        contentView.backgroundColor = UIColor(isFocused ? FixedColor.glassFillFocused : FixedColor.glassFill)
        contentView.layer.borderColor = UIColor(isFocused ? focus : FixedColor.glassBorder).cgColor
        contentView.layer.borderWidth = Layout.points(isFocused ? 3 : 1)
    }
}

/// One entry of a list at the side: Live TV's groups, later categories (Android:
/// ui/components/Panels.kt SideListItem).
final class SideCell: UICollectionViewCell {
    static let height = Layout.points(44)
    private let label = UILabel()
    private var isPicked = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        contentView.layer.cornerRadius = Layout.points(8)
        label.font = .app(.bodyLarge)
        contentView.addSubview(label)
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ title: String, isPicked: Bool) {
        label.text = title.isEmpty ? Copy.untitled : title
        accessibilityLabel = label.text
        accessibilityTraits = isPicked ? [.button, .selected] : .button
        self.isPicked = isPicked
        updateLook()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: Layout.points(14), dy: 0)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        updateLook()
    }

    private func updateLook() {
        let palette = Theme.current.palette
        label.textColor = UIColor(isFocused ? palette.text : isPicked ? palette.primary : palette.textMuted)
        contentView.backgroundColor = isFocused
            ? UIColor(palette.surfaceVariant) : isPicked ? UIColor(palette.primary).withAlphaComponent(0.18) : .clear
        contentView.layer.borderColor = UIColor(palette.focus).cgColor
        contentView.layer.borderWidth = isFocused ? Layout.points(2) : 0
        contentView.transform = isFocused ? CGAffineTransform(scaleX: 1.03, y: 1.03) : .identity
    }
}
