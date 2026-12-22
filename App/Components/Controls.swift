import PortalCastCore
import UIKit

/// Something that takes focus and does one thing on OK.
class FocusControl: UIControl {
    var onSelect: (() -> Void)?
    var onFocus: (() -> Void)?

    override var canBecomeFocused: Bool { isEnabled }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !presses.contains(where: { $0.type == .select }) { super.pressesBegan(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .select }) {
            onSelect?()
        } else {
            super.pressesEnded(presses, with: event)
        }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if isFocused { onFocus?() }
        coordinator.addCoordinatedAnimations({ self.updateLook() })
    }

    /// Draws the control for `isFocused`.
    func updateLook() {}
}

/// A tab: its name or a symbol, with a line under the current one.
final class TabButton: FocusControl {
    private let label = UILabel()
    private let symbol = UIImageView()
    private let line = UIView()

    var isCurrent = false { didSet { updateLook() } }

    init(title: String, symbolName: String? = nil) {
        super.init(frame: .zero)
        accessibilityLabel = title
        isAccessibilityElement = true
        accessibilityTraits = .button
        label.text = symbolName == nil ? title : nil
        if let symbolName {
            symbol.image = UIImage(systemName: symbolName, withConfiguration: UIImage.SymbolConfiguration(pointSize: Layout.points(20)))
        }
        let content: UIView = symbolName == nil ? label : symbol
        layer.cornerRadius = Layout.points(10)
        for v in [content, line] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.points(14)),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.points(14)),
            content.topAnchor.constraint(equalTo: topAnchor, constant: Layout.points(8)),
            line.topAnchor.constraint(equalTo: content.bottomAnchor, constant: Layout.points(4)),
            line.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: Layout.points(2)),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.points(8)),
        ])
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func updateLook() {
        let palette = Theme.current.palette
        let color = UIColor(isCurrent || isFocused ? palette.text : palette.textMuted)
        label.font = .app(.titleMedium, isCurrent ? .semibold : .medium)
        label.textColor = color
        symbol.tintColor = color
        line.backgroundColor = isCurrent ? UIColor(palette.primary) : .clear
        backgroundColor = isFocused ? UIColor(white: 1, alpha: 0.12) : .clear
        layer.borderColor = UIColor(palette.focus).cgColor
        layer.borderWidth = isFocused ? Layout.points(2) : 0
        transform = isFocused ? CGAffineTransform(scaleX: 1.04, y: 1.04) : .identity
    }
}

/// A round-ended chip, lightly filled when it is on.
final class Chip: FocusControl {
    private let label = LineLabel(.titleSmall, .semibold)
    private let isOn: Bool

    init(title: String, isOn: Bool) {
        self.isOn = isOn
        super.init(frame: .zero)
        accessibilityLabel = title
        isAccessibilityElement = true
        accessibilityTraits = isOn ? [.button, .selected] : .button
        label.text = title
        label.keepToWords()
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.points(18)),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.points(18)),
            label.topAnchor.constraint(equalTo: topAnchor, constant: Layout.points(7)),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.points(7)),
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
        label.textColor = UIColor(palette.text)
        backgroundColor = UIColor(white: 1, alpha: isFocused ? (isOn ? 0.24 : 0.12) : (isOn ? 0.15 : 0))
        layer.borderColor = (isFocused ? UIColor(palette.focus) : UIColor(white: 1, alpha: isOn ? 0.4 : 0.25)).cgColor
        layer.borderWidth = Layout.points(isFocused ? 2 : 1)
        transform = isFocused ? CGAffineTransform(scaleX: 1.05, y: 1.05) : .identity
    }
}

/// A plain button in the app's look, for pages made in UIKit.
final class ActionButton: FocusControl {
    private let label = UILabel()

    /// Filled in the main colour; else quieter, as one of several.
    var isMain = true { didSet { updateLook() } }

    var title: String {
        didSet {
            label.text = title
            accessibilityLabel = title
        }
    }

    init(title: String, onSelect: @escaping () -> Void) {
        self.title = title
        super.init(frame: .zero)
        self.onSelect = onSelect
        accessibilityLabel = title
        isAccessibilityElement = true
        accessibilityTraits = .button
        label.text = title
        label.font = .app(.labelLarge, .medium)
        label.keepToWords()
        label.translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = Layout.points(8)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Layout.points(16)),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Layout.points(16)),
            label.topAnchor.constraint(equalTo: topAnchor, constant: Layout.points(10)),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Layout.points(10)),
        ])
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func updateLook() {
        let palette = Theme.current.palette
        label.textColor = isFocused ? UIColor(palette.onPrimary) : .white
        backgroundColor = UIColor(isFocused ? palette.primary : isMain ? palette.primaryIdle : palette.surfaceVariant)
        layer.borderColor = UIColor(palette.focus).cgColor
        layer.borderWidth = isFocused ? Layout.points(2) : 0
        transform = isFocused ? CGAffineTransform(scaleX: 1.05, y: 1.05) : .identity
    }
}

/// Text in lines as high as the design's: a label's own are as high as the font wants, a few points
/// less, and blocks of text come out shorter than on Android.
final class LineLabel: UILabel {
    private let size: TextSize

    init(_ size: TextSize, _ weight: UIFont.Weight = .regular) {
        self.size = size
        super.init(frame: .zero)
        font = .app(size, weight)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    private var lineHeight: CGFloat { Layout.points(size.lineHeight) }

    /// As high as this many lines, whatever the text is; then it starts at the top.
    private var fixedLines: Int?

    override var intrinsicContentSize: CGSize {
        let own = super.intrinsicContentSize
        guard let lines = fixedLines ?? (numberOfLines == 1 ? 1 : nil) else { return own }
        return CGSize(width: own.width, height: lineHeight * CGFloat(lines))
    }

    override func drawText(in rect: CGRect) {
        guard let fixedLines else { return super.drawText(in: rect) }
        var used = textRect(forBounds: rect, limitedToNumberOfLines: fixedLines)
        used.origin = rect.origin
        used.size.width = rect.width
        super.drawText(in: used)
    }

    /// Always as high as `lines` lines, however long the text is.
    func show(_ text: String, lines: Int) {
        numberOfLines = lines
        fixedLines = lines
        invalidateIntrinsicContentSize()
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.lineBreakMode = .byTruncatingTail
        attributedText = NSAttributedString(
            string: text, attributes: [.paragraphStyle: style, .font: font as Any, .foregroundColor: textColor as Any]
        )
    }
}

/// Text on a small filled ground.
final class PillLabel: UILabel {
    /// Around the text.
    var padding = UIEdgeInsets(top: Layout.points(3), left: Layout.points(7), bottom: Layout.points(3), right: Layout.points(7)) {
        didSet { invalidateIntrinsicContentSize() }
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: padding)) }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + padding.left + padding.right, height: size.height + padding.top + padding.bottom)
    }
}

extension UIView {
    /// The label of a button: the button is as wide as its words, also beside something that would leave it more room.
    func keepToWords() {
        setContentHuggingPriority(UILayoutPriority(999), for: .horizontal)
        setContentCompressionResistancePriority(UILayoutPriority(999), for: .horizontal)
    }
}

extension UIFocusEnvironment {
    /// `item` is this or lies in it. Asked upwards, as items made in SwiftUI are no views.
    @MainActor
    func holds(_ item: (any UIFocusEnvironment)?) -> Bool {
        var environment = item
        while let e = environment {
            if e === self { return true }
            environment = e.parentFocusEnvironment
        }
        return false
    }
}

extension UIViewController {
    /// For `shouldUpdateFocus`: Up out of `list` ends on `target` and nowhere else. While the list still scrolls after the
    /// last press its card is not yet where the strip above the list expects it, and a quick second press took whatever
    /// lay straight above.
    func goesUp(_ context: UIFocusUpdateContext, from list: UIView, to target: [any UIFocusEnvironment]) -> Bool {
        guard context.focusHeading.contains(.up), let next = context.nextFocusedItem, let first = target.first,
              list.holds(context.previouslyFocusedItem), !list.holds(next), !target.contains(where: { $0.holds(next) }) else { return true }
        // Not from within the question itself.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let window = self.viewIfLoaded?.window else { return }
                UIFocusSystem.focusSystem(for: window)?.requestFocusUpdate(to: first)
            }
        }
        return false
    }
}

/// OK held down.
final class HoldRecognizer: UILongPressGestureRecognizer {
    private let onHold: () -> Void

    init(_ onHold: @escaping () -> Void) {
        self.onHold = onHold
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(changed))
        allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
    }

    @objc private func changed() { if state == .began { onHold() } }
}

extension UICollectionView {
    /// Where the card is that has focus.
    var pathInFocus: IndexPath? {
        (UIFocusSystem.focusSystem(for: self)?.focusedItem as? UICollectionViewCell).flatMap { indexPath(for: $0) }
    }
}

/// A strip across the page that leads focus to a place of our choosing.
@MainActor
final class FocusStrip {
    private let guide = UIFocusGuide()

    init(in view: UIView, constraints: (UILayoutGuide) -> [NSLayoutConstraint]) {
        view.addLayoutGuide(guide)
        NSLayoutConstraint.activate(constraints(guide))
        guide.isEnabled = false
    }

    /// Right under `edge`, over the whole width of `page`.
    static func below(_ edge: UIView, in page: UIView) -> FocusStrip {
        FocusStrip(in: page) { guide in
            [
                guide.topAnchor.constraint(equalTo: edge.bottomAnchor, constant: Layout.points(3)),
                guide.heightAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                guide.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            ]
        }
    }

    /// Fills the gap between two things of one row, for Left and Right.
    static func between(_ left: UIView, _ right: UIView, in page: UIView) -> FocusStrip {
        FocusStrip(in: page) { guide in
            [
                guide.leadingAnchor.constraint(equalTo: left.trailingAnchor, constant: Layout.points(4)),
                guide.trailingAnchor.constraint(equalTo: right.leadingAnchor, constant: -Layout.points(4)),
                guide.centerYAnchor.constraint(equalTo: right.centerYAnchor),
                guide.heightAnchor.constraint(equalTo: right.heightAnchor),
            ]
        }
    }

    /// No target, no strip.
    func lead(to targets: [any UIFocusEnvironment]) {
        guide.preferredFocusEnvironments = targets
        guide.isEnabled = !targets.isEmpty
    }
}
