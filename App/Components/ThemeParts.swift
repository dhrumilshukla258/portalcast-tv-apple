import PortalCastCore
import UIKit

/// Console's line of light (Android: ui/theme/Style.kt themeEdge).
final class EdgeLine: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    /// nil where the theme has none. It takes the width it is given; its height is its own.
    static func themed() -> EdgeLine? {
        let style = Theme.current.style
        guard let edge = style.edge, let light = style.edgeLight else { return nil }
        let line = EdgeLine()
        let (from, to) = (UIColor(edge), UIColor(light))
        if let gradient = line.layer as? CAGradientLayer {
            gradient.colors = [from.withAlphaComponent(0), from, to, to.withAlphaComponent(0)].map(\.cgColor)
            gradient.locations = [0, 0.34, 0.55, 1]
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
        }
        line.isUserInteractionEnabled = false
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: Layout.points(1.5)).isActive = true
        return line
    }
}

/// A ground with round ends.
final class PillView: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}

extension UILabel {
    /// Letters set apart by `tracking` sp; 0: plain text. Font and colour are set before.
    func setText(_ value: String?, tracking: Double) {
        guard tracking != 0, let value else {
            text = value
            return
        }
        let line = NSMutableParagraphStyle()
        line.lineBreakMode = lineBreakMode
        line.alignment = textAlignment
        attributedText = NSAttributedString(string: value, attributes: [
            .kern: Layout.points(tracking), .font: font as Any, .foregroundColor: textColor as Any, .paragraphStyle: line,
        ])
    }
}
