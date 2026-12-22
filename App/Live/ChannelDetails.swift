import PortalCastCore
import UIKit

/// The channel in use, at the right: what is on and what follows. It takes no focus (Android:
/// ui/live/ChannelDetails.kt).
final class ChannelDetails: UIView {
    /// The panel follows once focus rests on a channel for this long.
    static let settles: Duration = .milliseconds(150)
    private static let logoSize = CGSize(width: Layout.points(150), height: Layout.points(90))

    private let logo = ChannelLogo(frame: .zero)
    private let name = UILabel()
    private let facts = UILabel()
    private let heart = UIImageView(image: UIImage(systemName: "heart.fill"))
    private let nowTitle = UILabel()
    private let nowName = UILabel()
    private let nowTime = UILabel()
    private let bar = ProgressLine(frame: .zero)
    private let nextTitle = UILabel()
    private let upcoming = UIStackView()
    private let hint = UILabel()
    private let column = UIStackView()
    private var shownLogo: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let palette = Theme.current.palette
        backgroundColor = UIColor(FixedColor.glassFill)
        layer.cornerRadius = Layout.points(16)
        layer.borderColor = UIColor(FixedColor.glassBorder).cgColor
        layer.borderWidth = Layout.points(1)
        func set(_ label: UILabel, _ size: TextSize, _ weight: UIFont.Weight, _ color: ARGB, lines: Int = 1) {
            label.font = .app(size, weight)
            label.textColor = UIColor(color)
            label.numberOfLines = lines
        }
        set(name, .titleLarge, .semibold, palette.text, lines: 2)
        set(facts, .bodyMedium, .regular, palette.textMuted)
        set(nowTitle, .labelMedium, .medium, palette.primary)
        set(nowName, .titleMedium, .medium, palette.text, lines: 2)
        set(nowTime, .bodySmall, .regular, palette.textMuted, lines: 0)
        set(nextTitle, .labelMedium, .medium, palette.primary)
        set(hint, .bodySmall, .regular, palette.textMuted, lines: 0)
        nowTitle.text = "NOW"
        nextTitle.text = "NEXT"
        hint.text = Copy.Live.pickChannel
        heart.tintColor = UIColor(palette.error)
        heart.contentMode = .scaleAspectFit
        upcoming.axis = .vertical
        upcoming.spacing = Layout.points(6)
        let line = UIStackView(arrangedSubviews: [facts, heart])
        line.spacing = Layout.points(8)
        line.alignment = .center
        column.axis = .vertical
        column.alignment = .leading
        for v in [logo, name, line, nowTitle, nowName, nowTime, bar, nextTitle, upcoming] as [UIView] { column.addArrangedSubview(v) }
        for (view, space) in [(logo, 14), (name, 4), (line, 18), (nowTitle, 2), (nowTime, 6), (bar, 16), (nextTitle, 6)] as [(UIView, Double)] {
            column.setCustomSpacing(Layout.points(space), after: view)
        }
        for v in [column, hint] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        let edge = Layout.points(20)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: edge),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: edge),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -edge),
            hint.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -edge),
            logo.widthAnchor.constraint(equalToConstant: Self.logoSize.width),
            logo.heightAnchor.constraint(equalToConstant: Self.logoSize.height),
            heart.widthAnchor.constraint(equalToConstant: Layout.points(16)),
            heart.heightAnchor.constraint(equalToConstant: Layout.points(16)),
            bar.widthAnchor.constraint(equalTo: column.widthAnchor),
            bar.heightAnchor.constraint(equalToConstant: Layout.points(4)),
            upcoming.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        column.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ channel: Channel, group: String?, isFavourite: Bool, programmes: [Programme], at nowMs: Int64, server: String?) {
        column.isHidden = false
        hint.text = Copy.Live.keys
        let title = ChannelCell.name(of: channel)
        name.text = title
        let address = ImageAddress.resolved(channel.artwork, server: server)
        if address != shownLogo || address == nil { logo.show(address, name: title, size: Self.logoSize) }
        shownLogo = address
        facts.text = [channel.number.map { "Ch \($0)" }, group.flatMap { $0.isEmpty ? nil : $0 }].compactMap { $0 }.joined(separator: "  ·  ")
        heart.isHidden = !isFavourite

        let current = LiveRules.nowNext(programmes, at: nowMs).now
        for v in [nowTitle, nowName, bar] as [UIView] { v.isHidden = current == nil }
        nowName.text = current.map(LiveRules.title)
        bar.fraction = current?.progress(at: nowMs) ?? 0
        nowTime.isHidden = current == nil && !programmes.isEmpty
        nowTime.text = current.map { LiveRules.timeRange(of: $0, use24h: GuideClock.uses24h) } ?? Copy.Live.noGuide

        let following = LiveRules.upcoming(programmes, at: nowMs)
        nextTitle.isHidden = following.isEmpty
        upcoming.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for p in following { upcoming.addArrangedSubview(row(of: p)) }
    }

    private func row(of p: Programme) -> UIView {
        let palette = Theme.current.palette
        func label(_ text: String, _ color: ARGB) -> UILabel {
            let label = UILabel()
            label.font = .app(.bodySmall)
            label.textColor = UIColor(color)
            label.text = text
            return label
        }
        let time = label(LiveRules.clock(ms: p.startMs, use24h: GuideClock.uses24h), palette.textMuted)
        time.widthAnchor.constraint(equalToConstant: Layout.points(GuideClock.uses24h ? 48 : 64)).isActive = true
        return UIStackView(arrangedSubviews: [time, label(LiveRules.title(of: p), palette.text)])
    }
}
