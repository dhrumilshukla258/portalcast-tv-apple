import PortalCastCore
import UIKit

extension UIColor {
    convenience init(_ color: ARGB) {
        self.init(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
    }
}

extension UIFont {
    /// A size of the design in points.
    static func app(_ size: TextSize, _ weight: UIFont.Weight = .regular) -> UIFont {
        .systemFont(ofSize: Layout.points(size.rawValue), weight: weight)
    }
}

enum Layout {
    /// The design's dp (and text sizes) in tvOS points.
    static func points(_ dp: Double) -> CGFloat { CGFloat(dp * Design.pointsPerDp) }
}

/// The look in use. Views read their colours from here when they are drawn.
@MainActor
final class Theme {
    static let current = Theme()

    private(set) var id = ThemeId.classic
    private(set) var palette = Palette.of(.classic)

    func use(_ id: ThemeId) {
        self.id = id
        palette = Palette.of(id)
    }
}
