import PortalCastCore
import UIKit

/// The TV channel a title airs on: its logo on a dark ground, or its name while there is none
/// (Android: ui/discover/ChannelBadge.kt).
final class ChannelBadge: UIView {
    private let picture = RemoteImageView(frame: .zero)
    private let name = UILabel()
    private let logoHeight: CGFloat
    /// For a card that places it by hand.
    var onResize: (() -> Void)?
    private let inset = CGSize(width: Layout.points(6), height: Layout.points(3))

    /// The logo's height in dp.
    init(height: Double) {
        logoHeight = Layout.points(height)
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0, alpha: 0.6)
        layer.cornerRadius = Layout.points(6)
        clipsToBounds = true
        picture.contentMode = .scaleAspectFit
        name.font = .app(.labelSmall, .medium)
        name.textColor = .white
        addSubview(name)
        addSubview(picture)
        isHidden = true
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            setContentHuggingPriority(.required, for: axis)
            setContentCompressionResistancePriority(.defaultHigh + 1, for: axis)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    /// `logo`: a whole address. Without a channel it is hidden.
    func show(_ channel: String?, logo: String?) {
        isHidden = channel == nil
        name.text = channel
        picture.show(channel == nil ? nil : logo, size: CGSize(width: logoHeight * 3, height: logoHeight)) { [weak self] _ in self?.resize() }
        resize()
    }

    private func resize() {
        name.isHidden = picture.image != nil
        invalidateIntrinsicContentSize()
        setNeedsLayout()
        onResize?()
    }

    override var intrinsicContentSize: CGSize {
        let inner: CGSize
        if let logo = picture.image {
            inner = CGSize(width: min(logoHeight * logo.size.width / max(logo.size.height, 1), logoHeight * 3), height: logoHeight)
        } else {
            inner = name.intrinsicContentSize
        }
        return CGSize(width: (inner.width + 2 * inset.width).rounded(.up), height: (inner.height + 2 * inset.height).rounded(.up))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = bounds.insetBy(dx: inset.width, dy: inset.height)
        name.frame = picture.frame
    }
}
