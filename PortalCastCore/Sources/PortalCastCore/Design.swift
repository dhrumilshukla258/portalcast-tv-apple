import Foundation

/// A colour as 0xAARRGGBB, as the Android app writes it.
public struct ARGB: Equatable, Sendable {
    public let value: UInt32

    public init(_ value: UInt32) { self.value = value }

    public var alpha: Double { Double((value >> 24) & 0xFF) / 255 }
    public var red: Double { Double((value >> 16) & 0xFF) / 255 }
    public var green: Double { Double((value >> 8) & 0xFF) / 255 }
    public var blue: Double { Double(value & 0xFF) / 255 }
}

/// The looks a viewer can pick, saved with the account (Android: ui/theme/Theme.kt).
public enum ThemeId: String, CaseIterable, Sendable {
    case classic, minimal, console

    public var label: String {
        switch self {
        case .classic: return "Classic"
        case .minimal: return "Minimal"
        case .console: return "Console"
        }
    }

    public var description: String {
        switch self {
        case .classic: return "Navy and blue, the original look."
        case .minimal: return "Black and white, Apple TV style."
        case .console: return "Midnight blue with an ice-blue focus ring."
        }
    }
}

public struct Palette: Equatable, Sendable {
    public let background, surface, surfaceVariant, primary, onPrimary, primaryIdle, secondary: ARGB
    public let text, textMuted, error, focus, glassScrim, panelTop, panelMid: ARGB

    init(
        background: UInt32, surface: UInt32, surfaceVariant: UInt32, primary: UInt32, onPrimary: UInt32,
        primaryIdle: UInt32, secondary: UInt32, text: UInt32, textMuted: UInt32, error: UInt32, focus: UInt32,
        glassScrim: UInt32, panelTop: UInt32, panelMid: UInt32
    ) {
        self.background = ARGB(background)
        self.surface = ARGB(surface)
        self.surfaceVariant = ARGB(surfaceVariant)
        self.primary = ARGB(primary)
        self.onPrimary = ARGB(onPrimary)
        self.primaryIdle = ARGB(primaryIdle)
        self.secondary = ARGB(secondary)
        self.text = ARGB(text)
        self.textMuted = ARGB(textMuted)
        self.error = ARGB(error)
        self.focus = ARGB(focus)
        self.glassScrim = ARGB(glassScrim)
        self.panelTop = ARGB(panelTop)
        self.panelMid = ARGB(panelMid)
    }

    public static func of(_ theme: ThemeId) -> Palette {
        switch theme {
        case .classic: return classic
        case .minimal: return minimal
        case .console: return console
        }
    }

    private static let classic = Palette(
        background: 0xFF05080F, surface: 0xFF121A2B, surfaceVariant: 0xFF1E293B, primary: 0xFF38BDF8,
        onPrimary: 0xFF082F49, primaryIdle: 0xFF0369A1, secondary: 0xFFA78BFA, text: 0xFFF1F5F9,
        textMuted: 0xFF94A3B8, error: 0xFFF87171, focus: 0xFFFFFFFF, glassScrim: 0xB30A0F1C,
        panelTop: 0xFF111A2D, panelMid: 0xFF0A1120
    )
    private static let minimal = Palette(
        background: 0xFF000000, surface: 0xFF1C1C1E, surfaceVariant: 0xFF2C2C2E, primary: 0xFFF5F5F7,
        onPrimary: 0xFF000000, primaryIdle: 0xFF3A3A3C, secondary: 0xFF8E8E93, text: 0xFFFFFFFF,
        textMuted: 0xFFA1A1A6, error: 0xFFFF453A, focus: 0xFFFFFFFF, glassScrim: 0xB3000000,
        panelTop: 0xFF1C1C1E, panelMid: 0xFF0E0E0F
    )
    private static let console = Palette(
        background: 0xFF071121, surface: 0xFF101C30, surfaceVariant: 0xFF14243C, primary: 0xFF90CAFF,
        onPrimary: 0xFF08172B, primaryIdle: 0xFF203452, secondary: 0xFFB4DDFF, text: 0xFFF4F7FF,
        textMuted: 0xFFAFBED4, error: 0xFFF87171, focus: 0xFFB4DDFF, glassScrim: 0xB3071121,
        panelTop: 0xFF14243C, panelMid: 0xFF0B1729
    )
}

/// Colours that are the same in every theme.
public enum FixedColor {
    public static let rating = ARGB(0xFFFBBF24)
    public static let glassFill = ARGB(0x14FFFFFF)
    public static let glassFillFocused = ARGB(0x2EFFFFFF)
    public static let glassBorder = ARGB(0x1AFFFFFF)
    public static let localBadge = ARGB(0xE60EA5E9)
    public static let live = ARGB(0xFFDC2626)
    public static let offlineBanner = ARGB(0xE6B45309)
}

/// Text sizes in Android's sp (Material 3, which the Android app uses unchanged).
public enum TextSize: Double, Sendable {
    case displaySmall = 36
    case headlineLarge = 32
    case headlineMedium = 28
    case headlineSmall = 24
    case titleLarge = 22
    case bodyLarge = 16
    case bodyMedium = 14
    case bodySmall = 12
    case labelSmall = 11

    public static let titleMedium = TextSize.bodyLarge
    public static let titleSmall = TextSize.bodyMedium
    public static let labelLarge = TextSize.bodyMedium
    public static let labelMedium = TextSize.bodySmall

    /// The height of one line, in the same unit.
    public var lineHeight: Double {
        switch self {
        case .displaySmall: return 44
        case .headlineLarge: return 40
        case .headlineMedium: return 36
        case .headlineSmall: return 32
        case .titleLarge: return 28
        case .bodyLarge: return 24
        case .bodyMedium: return 20
        case .bodySmall, .labelSmall: return 16
        }
    }
}

/// Sizes and times, in Android's dp. An Android TV screen is 960 x 540 dp and a tvOS screen
/// 1920 x 1080 points, so one dp is two points.
public enum Design {
    public static let pointsPerDp = 2.0

    public static let sidePadding = 48.0
    public static let tabBarHeight = 72.0
    /// The hero's share of the screen under the tabs; the rows get the rest.
    public static let heroShare = 0.42
    public static let rowTitleHeight = 34.0
    public static let rowSpacing = 6.0
    public static let cardSpacing = 16.0
    public static let cardRadius = 14.0
    public static let cardRing = 3.0
    public static let posterFocusScale = 1.08
    public static let wideCardWidth = 300.0
    public static let wideFocusScale = 1.05
    public static let faceSize = 104.0
    /// Room above and below the cards of a row, for the focused one to grow into.
    public static let rowInset = 8.0
    public static let wideRowInset = 12.0

    public static let tabSwitchDelay: Duration = .milliseconds(350)
    public static let exitBackWindow: Duration = .seconds(2)
    public static let heroImageDelay: Duration = .milliseconds(400)
    public static let heroFade = 0.25
    public static let focusTime = 0.12

    /// The widest poster whose row (title, cards, the line under them) fits the rows' height
    /// (Android: ui/components/PosterFit.kt, ui/discover/DiscoverScreen.kt homePosterWidth).
    public static func homePosterWidth(rowsHeight: Double, overhang: Double = ThemeStyle.of(.classic).cards.posterOverhang) -> Double {
        let chrome = rowTitleHeight + 2 * rowInset + 8 + TextSize.bodyMedium.lineHeight + 8
        return min(max((rowsHeight - chrome) / (1.5 * (1 + overhang)), 96), 150)
    }
}
