import Observation
import PortalCastCore
import SwiftUI
import UIKit

extension UIColor {
    convenience init(_ color: ARGB) {
        self.init(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
    }
}

extension Color {
    init(_ color: ARGB) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

extension UIColor {
    convenience init(_ ink: Ink) {
        self.init(red: ink.color.red, green: ink.color.green, blue: ink.color.blue, alpha: ink.alpha)
    }
}

extension UIFont.Weight {
    init(_ weight: ThemeWeight) {
        switch weight {
        case .regular: self = .regular
        case .medium: self = .medium
        case .semibold: self = .semibold
        case .bold: self = .bold
        }
    }
}

extension UIFont {
    /// A size of the design in points.
    static func app(_ size: TextSize, _ weight: UIFont.Weight = .regular) -> UIFont {
        .systemFont(ofSize: Layout.points(size.rawValue), weight: weight)
    }
}

extension Font {
    static func app(_ size: TextSize, _ weight: Font.Weight = .regular) -> Font {
        .system(size: Layout.points(size.rawValue), weight: weight)
    }
}

enum Layout {
    /// The design's dp (and text sizes) in tvOS points.
    static func points(_ dp: Double) -> CGFloat { CGFloat(dp * Design.pointsPerDp) }
    /// Nothing to read or press lies closer to the left or right edge: some TVs cut the picture's edges off.
    static let safeSide = points(40)
}

/// The look in use. SwiftUI views follow a change by themselves; UIKit ones read it when drawn.
@MainActor
@Observable
final class Theme {
    static let current = Theme()

    private(set) var id = ThemeId.classic
    private(set) var palette = Palette.of(.classic)
    private(set) var style = ThemeStyle.of(.classic)

    func use(_ id: ThemeId) {
        self.id = id
        palette = Palette.of(id)
        style = ThemeStyle.of(id)
    }
}
