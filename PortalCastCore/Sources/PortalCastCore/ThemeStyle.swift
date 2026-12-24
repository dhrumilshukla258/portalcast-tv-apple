// What a theme draws differently besides its colours (Android: ui/theme/Style.kt, same fields and values).
// Only looks: every theme has the same views, focus order and words to focus. Sizes are in dp.
// Classic's values are the app's original look.

/// A colour with its own opacity, so that a share of one is exact.
public struct Ink: Equatable, Sendable {
    public let color: ARGB
    public let alpha: Double

    init(_ color: ARGB, _ alpha: Double? = nil) {
        self.color = color
        self.alpha = alpha ?? color.alpha
    }

    static let clear = Ink(ARGB(0x00000000))
    static func white(_ alpha: Double = 1) -> Ink { Ink(ARGB(0xFFFFFFFF), alpha) }
}

public enum ThemeWeight: Equatable, Sendable { case regular, medium, semibold, bold }

/// A chip's or a tab's colours: at rest and with the remote on it.
public struct Fill: Equatable, Sendable {
    public let container, content, focused, focusedContent: Ink

    init(_ container: Ink, _ content: Ink, _ focused: Ink, _ focusedContent: Ink) {
        self.container = container
        self.content = content
        self.focused = focused
        self.focusedContent = focusedContent
    }
}

/// The top navigation.
public struct HeaderLook: Equatable, Sendable {
    /// Tabs in the middle of the bar, not next to the logo.
    public let centred: Bool
    /// A soft pill behind all the tabs, and its inner room.
    public let tray: Ink
    public let trayPadding: Double
    /// nil: round ends.
    public let tabRadius: Double?
    /// Room above and below a tab's words and underline.
    public let tabTop, tabBottom: Double
    /// The line under the current tab.
    public let underline: Ink
    public let selected, other: Fill
    /// The logo in one colour; nil: its own colours.
    public let logoTint: Ink?
}

public struct Glow: Equatable, Sendable {
    public let color: Ink
    public let radius: Double
}

/// The posters and Continue Watching.
public struct CardLook: Equatable, Sendable {
    /// Android's grids and lists. Here every poster is drawn with the `poster` values.
    public let tileCorner, tileScale, tilePressedScale: Double
    public let tileBorder: Ink
    /// Posters and Continue Watching.
    public let posterCorner, posterScale: Double
    public let posterBorder, posterFill, posterFocusedFill: Ink
    public let wideScale: Double
    /// Both kinds.
    public let ring: Double
    public let glow: Glow?
    public let captionRest: Ink
    /// nil: the text's own weight.
    public let captionWeight: ThemeWeight?
    public let ratingBadge: Bool
    public let progress: Ink
    /// Room between the progress bar and the art's edges; 0: flush along the bottom.
    public let barInset: Double
    public let posterBarHeight: Double
    public let posterBarTrack, continueBarTrack: Ink
    /// Continue Watching as a poster this share of Home's poster width; nil: a 16:9 card.
    public let continuePosterShare: Double?

    /// How far a focused Home poster grows past each edge, as a share of its size.
    public var posterOverhang: Double { (posterScale - 1) / 2 }
}

/// A point of a shade: where, and how much of the page colour.
public struct ShadeStop: Equatable, Sendable {
    public let at, alpha: Double

    init(_ at: Double, _ alpha: Double) {
        self.at = at
        self.alpha = alpha
    }
}

/// Home's hero.
public struct HeroLook: Equatable, Sendable {
    public let artAlpha: Double
    public let shadeAcross, shadeDown: [ShadeStop]
    public let titleWeight: ThemeWeight
    /// In sp; nil: as the font is.
    public let titleTracking: Double?
    /// "Continue Watching" over the title of what is resumed.
    public let kicker: Bool
    public let barTrack: Ink
}

/// The sports schedule.
public struct SportsLook: Equatable, Sendable {
    public let rowCorner: Double
    public let rowFill, liveRowFill: Ink
    /// The row the remote is on.
    public let rowFocused: Ink
    /// A hairline under a day's heading and under each game that is not live.
    public let rule: Ink
    public let dayCount: Bool
    /// The channel (or "Find channel") on a pill.
    public let actionPill: Bool
    public let live: Ink
    /// At most half the badge's height.
    public let liveCorner: Double
}

public struct ThemeStyle: Equatable, Sendable {
    public let header: HeaderLook
    public let cards: CardLook
    public let hero: HeroLook
    public let sports: SportsLook
    /// Home's Movies and Series chips, chosen and not.
    public let sectionOn, sectionOff: Fill
    public let sectionOutlineOn, sectionOutlineOff: Ink
    /// The Sports tab's sport chips.
    public let sportOn, sportOff: Fill
    /// Section headings: nil weight is the text as it is.
    public let headingWeight: ThemeWeight?
    public let headingTracking: Double?
    public let headingLarge: Bool
    /// A line of light under the header and the hero; nil: none.
    public let edge, edgeLight: Ink?

    /// A heading's weight and letter spacing (sp) in this theme.
    public func heading(_ base: ThemeWeight) -> (weight: ThemeWeight, tracking: Double) {
        guard let headingWeight else { return (base, 0) }
        return (headingWeight, headingTracking ?? 0)
    }

    public static func of(_ theme: ThemeId) -> ThemeStyle {
        switch theme {
        case .classic: return classic
        case .minimal: return minimal
        case .console: return console
        }
    }

    private static let classic: ThemeStyle = {
        let p = Palette.of(.classic)
        let row = Ink(p.surface, 0.85)
        return ThemeStyle(
            header: HeaderLook(
                centred: false, tray: .clear, trayPadding: 0, tabRadius: 10, tabTop: 8, tabBottom: 8,
                underline: Ink(p.primary),
                selected: Fill(.clear, Ink(p.text), .white(0.12), Ink(p.text)),
                other: Fill(.clear, Ink(p.textMuted), .white(0.12), Ink(p.text)),
                logoTint: nil
            ),
            cards: CardLook(
                tileCorner: 10, tileScale: 1.1, tilePressedScale: 1.05, tileBorder: .clear,
                posterCorner: Design.cardRadius, posterScale: Design.posterFocusScale,
                posterBorder: Ink(FixedColor.glassBorder), posterFill: Ink(FixedColor.glassFill),
                posterFocusedFill: Ink(FixedColor.glassFillFocused),
                wideScale: Design.wideFocusScale, ring: Design.cardRing, glow: nil,
                captionRest: Ink(p.textMuted), captionWeight: nil, ratingBadge: true, progress: Ink(p.primary),
                barInset: 0, posterBarHeight: 5, posterBarTrack: Ink(p.background, 0.7), continueBarTrack: .white(0.2),
                continuePosterShare: nil
            ),
            hero: HeroLook(
                artAlpha: 0.85,
                shadeAcross: [ShadeStop(0, 1), ShadeStop(0.3, 0.7), ShadeStop(0.65, 0.1), ShadeStop(1, 0)],
                shadeDown: [ShadeStop(0, 0.35), ShadeStop(0.25, 0), ShadeStop(0.6, 0.3), ShadeStop(1, 1)],
                titleWeight: .bold, titleTracking: nil, kicker: false, barTrack: .white(0.2)
            ),
            sports: SportsLook(
                rowCorner: 10, rowFill: row, liveRowFill: row, rowFocused: Ink(p.surfaceVariant), rule: .clear,
                dayCount: false, actionPill: false, live: Ink(FixedColor.live), liveCorner: 4
            ),
            sectionOn: Fill(.white(0.15), Ink(p.text), .white(0.24), Ink(p.text)),
            sectionOff: Fill(.clear, Ink(p.text), .white(0.12), Ink(p.text)),
            sectionOutlineOn: .white(0.4),
            sectionOutlineOff: .white(0.25),
            sportOn: Fill(Ink(p.primary), Ink(p.onPrimary), Ink(p.primary), Ink(p.onPrimary)),
            sportOff: Fill(Ink(p.surfaceVariant), Ink(p.text), Ink(FixedColor.glassFillFocused), Ink(p.text)),
            headingWeight: nil, headingTracking: nil, headingLarge: false,
            edge: nil, edgeLight: nil
        )
    }()

    /// Apple TV: words on soft pills, a white one under the remote; plain posters that lift.
    private static let minimal: ThemeStyle = {
        let p = Palette.of(.minimal)
        let black = Ink(ARGB(0xFF000000))
        let on = Fill(.white(0.15), Ink(p.text), .white(), black)
        let off = Fill(.clear, Ink(p.textMuted), .white(), black)
        let hairline = Ink.white(0.08)
        let track = Ink.white(0.25)
        return ThemeStyle(
            header: HeaderLook(
                centred: true, tray: .white(0.06), trayPadding: 4, tabRadius: nil, tabTop: 11, tabBottom: 5,
                underline: .clear, selected: on, other: off, logoTint: .white()
            ),
            cards: CardLook(
                tileCorner: 12, tileScale: 1.08, tilePressedScale: 1.03, tileBorder: .clear,
                posterCorner: 12, posterScale: 1.08, posterBorder: .clear,
                posterFill: Ink(p.surface), posterFocusedFill: Ink(p.surface),
                wideScale: 1.08, ring: 2, glow: nil,
                captionRest: Ink(p.text, 0.85), captionWeight: .medium, ratingBadge: false, progress: Ink(p.primary),
                barInset: 8, posterBarHeight: 4, posterBarTrack: track, continueBarTrack: track,
                continuePosterShare: 0.79
            ),
            hero: HeroLook(
                artAlpha: 1,
                shadeAcross: [ShadeStop(0, 1), ShadeStop(0.35, 0.45), ShadeStop(0.65, 0.05), ShadeStop(1, 0)],
                shadeDown: [ShadeStop(0, 0.35), ShadeStop(0.25, 0), ShadeStop(0.6, 0.35), ShadeStop(1, 1)],
                titleWeight: .bold, titleTracking: -0.5, kicker: true, barTrack: track
            ),
            sports: SportsLook(
                rowCorner: 16, rowFill: .clear, liveRowFill: Ink(p.surface), rowFocused: Ink(p.primaryIdle), rule: hairline,
                dayCount: true, actionPill: true, live: Ink(p.error), liveCorner: 50
            ),
            sectionOn: on, sectionOff: off, sectionOutlineOn: .clear, sectionOutlineOff: .clear,
            sportOn: on, sportOff: off,
            headingWeight: .semibold, headingTracking: -0.2, headingLarge: true,
            edge: nil, edgeLight: nil
        )
    }()

    /// PS5-like: the current choice a light pill, an ice ring with a blue glow, a horizon of light.
    private static let console: ThemeStyle = {
        let p = Palette.of(.console)
        let ink = Ink(p.onPrimary)
        let pill = Ink(ARGB(0xFFE9F0FC))
        // Under the remote a light pill turns blue, and an empty one gets a blue wash.
        let wash = Ink(p.primary, 0.3)
        let tabOn = Fill(pill, ink, Ink(p.primary), ink)
        let tabOff = Fill(.clear, Ink(p.textMuted), wash, Ink(p.text))
        let chipOn = Fill(Ink(p.text), Ink(p.background), Ink(p.primary), Ink(p.background))
        let chipOff = Fill(.clear, Ink(p.textMuted), wash, Ink(p.text))
        let line = Ink(ARGB(0x29B1CFFA))  // --color-line
        let track = Ink(ARGB(0xFF40516A))  // --console-track
        let wave = Ink(ARGB(0xFF397CFF))  // --console-wave
        return ThemeStyle(
            header: HeaderLook(
                centred: true, tray: .clear, trayPadding: 0, tabRadius: nil, tabTop: 11, tabBottom: 5,
                underline: .clear, selected: tabOn, other: tabOff, logoTint: .white()
            ),
            cards: CardLook(
                tileCorner: 8, tileScale: 1.05, tilePressedScale: 1, tileBorder: line,
                posterCorner: 8, posterScale: 1.05, posterBorder: line,
                posterFill: Ink(p.surface), posterFocusedFill: Ink(p.surface),
                wideScale: 1.05, ring: 2, glow: Glow(color: wave, radius: 12),
                captionRest: Ink(p.text, 0.85), captionWeight: .medium, ratingBadge: false, progress: Ink(p.focus),
                barInset: 8, posterBarHeight: 4, posterBarTrack: track, continueBarTrack: track,
                continuePosterShare: 0.79
            ),
            hero: HeroLook(
                artAlpha: 0.95,
                shadeAcross: [ShadeStop(0, 1), ShadeStop(0.3, 0.68), ShadeStop(0.73, 0), ShadeStop(1, 0)],
                shadeDown: [ShadeStop(0, 0.3), ShadeStop(0.25, 0), ShadeStop(0.6, 0.3), ShadeStop(1, 1)],
                titleWeight: .medium, titleTracking: -1, kicker: true, barTrack: track
            ),
            sports: SportsLook(
                rowCorner: 12, rowFill: .clear, liveRowFill: Ink(p.surfaceVariant), rowFocused: Ink(p.primaryIdle), rule: line,
                dayCount: true, actionPill: true, live: Ink(FixedColor.live), liveCorner: 50
            ),
            sectionOn: chipOn, sectionOff: chipOff, sectionOutlineOn: .clear, sectionOutlineOff: .clear,
            sportOn: chipOn, sportOff: chipOff,
            headingWeight: .medium, headingTracking: -0.3, headingLarge: false,
            edge: wave, edgeLight: Ink(p.focus)
        )
    }()
}
