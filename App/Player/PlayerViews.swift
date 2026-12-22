import PortalCastCore
import UIKit

/// The seek bar: with focus thicker and with a large handle; held, it says where it is going
/// (Android: ui/player/PlayerScreen.kt ProgressBar).
final class SeekBar: UIView {
    private let track = UIView()
    private let loaded = UIView()
    private let played = UIView()
    private let knob = UIView()
    private let bubble = PillLabel()

    var fraction = 0.0 { didSet { setNeedsLayout() } }
    var buffered = 0.0 { didSet { setNeedsLayout() } }
    var isActive = false { didSet { setNeedsLayout() } }
    /// "1:10:00  ·  +0:30" while a key is held.
    var destination: String? { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let palette = Theme.current.palette
        track.backgroundColor = UIColor(white: 1, alpha: 0.22)
        track.clipsToBounds = true
        loaded.backgroundColor = UIColor(white: 1, alpha: 0.35)
        played.backgroundColor = UIColor(palette.primary)
        knob.backgroundColor = .white
        knob.layer.borderColor = UIColor(palette.focus).cgColor
        bubble.font = .app(.titleSmall, .semibold)
        bubble.textColor = UIColor(palette.text)
        bubble.backgroundColor = UIColor(white: 0, alpha: 0.75)
        bubble.layer.cornerRadius = Layout.points(8)
        bubble.clipsToBounds = true
        track.addSubview(loaded)
        track.addSubview(played)
        for v in [track, knob, bubble] as [UIView] { addSubview(v) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: Layout.points(20)) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let thick = Layout.points(destination != nil ? 8 : isActive ? 6 : 3)
        let x = width * CGFloat(min(max(fraction, 0), 1))
        track.frame = CGRect(x: 0, y: (bounds.height - thick) / 2, width: width, height: thick)
        track.layer.cornerRadius = thick / 2
        loaded.frame = CGRect(x: 0, y: 0, width: width * CGFloat(min(max(buffered, 0), 1)), height: thick)
        played.frame = CGRect(x: 0, y: 0, width: x, height: thick)
        let side = Layout.points(destination != nil ? 22 : isActive ? 20 : 10)
        knob.frame = CGRect(x: max(x - side / 2, 0), y: (bounds.height - side) / 2, width: side, height: side)
        knob.layer.cornerRadius = side / 2
        knob.layer.borderWidth = isActive || destination != nil ? Layout.points(3) : 0
        bubble.isHidden = destination == nil
        bubble.text = destination
        let size = bubble.intrinsicContentSize
        bubble.frame = CGRect(
            x: min(max(x - size.width / 2, 0), max(width - size.width, 0)), y: -Layout.points(34), width: size.width, height: size.height
        )
    }
}

/// A round button of the control row; its name stands above it while it has focus.
final class PlayerButton: FocusControl {
    private let circle = UIView()
    private let symbol = UIImageView()
    private let name = UILabel()
    private let line = UIView()

    /// Something is on: a line under the button.
    var isOn = false { didSet { line.isHidden = !isOn } }

    init(title: String, symbolName: String, onSelect: @escaping () -> Void) {
        super.init(frame: .zero)
        self.onSelect = onSelect
        isAccessibilityElement = true
        accessibilityTraits = .button
        name.font = .app(.labelMedium, .medium)
        name.textAlignment = .center
        symbol.contentMode = .center
        circle.layer.cornerRadius = Layout.points(20)
        circle.addSubview(symbol)
        line.backgroundColor = UIColor(Theme.current.palette.primary)
        line.layer.cornerRadius = Layout.points(1.5)
        line.isHidden = true
        addSubview(line)
        addSubview(circle)
        addSubview(name)
        show(title: title, symbolName: symbolName)
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(title: String, symbolName: String) {
        accessibilityLabel = title
        name.text = title
        symbol.image = UIImage(systemName: symbolName, withConfiguration: UIImage.SymbolConfiguration(pointSize: Layout.points(18)))
        setNeedsLayout()
    }

    override var intrinsicContentSize: CGSize { CGSize(width: Layout.points(64), height: Layout.points(76)) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Layout.points(40)
        let nameSize = name.intrinsicContentSize
        // Wider than its place when it has to be.
        name.frame = CGRect(x: (bounds.width - nameSize.width) / 2, y: 0, width: nameSize.width, height: Layout.points(24))
        circle.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        circle.center = CGPoint(x: bounds.midX, y: bounds.height - Layout.points(8) - side / 2)
        line.frame = CGRect(x: bounds.midX - Layout.points(9), y: bounds.height - Layout.points(3), width: Layout.points(18), height: Layout.points(3))
        symbol.frame = circle.bounds
    }

    override func updateLook() {
        let palette = Theme.current.palette
        name.isHidden = !isFocused
        name.textColor = UIColor(palette.text)
        symbol.tintColor = UIColor(isFocused ? palette.onPrimary : palette.text)
        circle.backgroundColor = isFocused ? UIColor(palette.primary) : .clear
        circle.layer.borderColor = UIColor(palette.focus).cgColor
        circle.layer.borderWidth = isFocused ? Layout.points(2) : 0
        circle.transform = isFocused ? CGAffineTransform(scaleX: 1.12, y: 1.12) : .identity
    }
}

/// A subtitle line the app draws (Android: ui/player/SubtitlePanel.kt SubtitleLine).
final class SubtitleLine: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.6)
        layer.cornerRadius = Layout.points(6)
        label.font = .app(.headlineSmall)
        label.textColor = .white
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.points(14)),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.points(14)),
            label.topAnchor.constraint(equalTo: topAnchor, constant: Layout.points(6)),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.points(6)),
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ text: String?) {
        label.text = text
        isHidden = text == nil
    }
}

/// Channel number and name at the top left, what is on and what comes next (Android:
/// PlayerScreen.kt LiveBanner).
final class LiveBanner: UIView {
    private let number = UILabel()
    private let name = UILabel()
    private let facts = UILabel()
    private let hint = UILabel()
    private let now = UILabel()
    private let bar = ProgressLine(frame: .zero)
    private let nextProgramme = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let palette = Theme.current.palette
        backgroundColor = UIColor(palette.background).withAlphaComponent(0.85)
        layer.cornerRadius = Layout.points(12)
        number.font = .app(.headlineLarge, .bold)
        number.textColor = UIColor(palette.primary)
        number.setContentHuggingPriority(.required, for: .horizontal)
        name.font = .app(.headlineSmall, .semibold)
        name.textColor = UIColor(palette.text)
        facts.font = .app(.labelLarge, .medium)
        facts.textColor = UIColor(palette.textMuted)
        hint.font = .app(.bodyMedium)
        hint.textColor = UIColor(palette.secondary)
        hint.text = Copy.Player.switching
        let top = UIStackView(arrangedSubviews: [number, name])
        top.spacing = Layout.points(16)
        top.alignment = .center
        now.font = .app(.bodyLarge)
        now.textColor = UIColor(palette.text)
        nextProgramme.font = .app(.bodyMedium)
        nextProgramme.textColor = UIColor(palette.textMuted)
        let column = UIStackView(arrangedSubviews: [top, facts, hint, now, bar, nextProgramme])
        column.axis = .vertical
        column.setCustomSpacing(Layout.points(8), after: hint)
        column.setCustomSpacing(Layout.points(6), after: now)
        column.setCustomSpacing(Layout.points(6), after: bar)
        bar.heightAnchor.constraint(equalToConstant: Layout.points(3)).isActive = true
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.points(24)),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.points(24)),
            column.topAnchor.constraint(equalTo: topAnchor, constant: Layout.points(16)),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.points(16)),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func show(_ channel: Channel, isPending: Bool, picture: String?, programmes: (now: Programme?, next: Programme?), at nowMs: Int64) {
        now.text = programmes.now?.name
        now.isHidden = programmes.now == nil
        bar.isHidden = programmes.now == nil
        bar.fraction = programmes.now?.progress(at: nowMs) ?? 0
        nextProgramme.text = programmes.next.map { "Next: \($0.name ?? "")" }
        nextProgramme.isHidden = programmes.next == nil
        number.text = channel.number.map(String.init)
        number.isHidden = channel.number == nil
        name.text = channel.displayName
        facts.text = picture
        facts.isHidden = picture == nil || isPending
        hint.isHidden = !isPending
    }
}
