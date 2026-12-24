import XCTest
@testable import PortalCastCore

/// The same as Android's ui/theme/StyleTest.kt and ui/discover/ContinueDetailTest.kt.
final class ThemeStyleTests: XCTestCase {
    private let styles = ThemeId.allCases.map(ThemeStyle.of)

    func testEveryThemeHasACompleteStyleOfItsOwn() {
        for (i, s) in styles.enumerated() {
            XCTAssertFalse(styles[(i + 1)...].contains(s))
            XCTAssertTrue(s.cards.tileScale >= 1 && s.cards.posterScale >= 1 && s.cards.wideScale >= 1)
            XCTAssertTrue(s.cards.ring >= 2)
            for shade in [s.hero.shadeAcross, s.hero.shadeDown] {
                XCTAssertEqual(shade.map(\.at), shade.map(\.at).sorted())
                XCTAssertTrue(shade.allSatisfy { (0...1).contains($0.at) && (0...1).contains($0.alpha) })
            }
        }
    }

    /// Classic is the original look: these are the values the screens had before themes drew parts.
    func testClassicIsUnchanged() {
        let s = ThemeStyle.of(.classic)
        let c = s.cards
        XCTAssertEqual([c.tileCorner, c.posterCorner, c.ring], [10, 14, 3])
        XCTAssertEqual([c.tileScale, c.tilePressedScale, c.posterScale, c.wideScale], [1.1, 1.05, 1.08, 1.05])
        XCTAssertNil(c.glow)
        XCTAssertEqual(c.tileBorder, .clear)
        XCTAssertEqual(c.posterBorder, Ink(FixedColor.glassBorder))
        XCTAssertEqual(c.posterFill, Ink(FixedColor.glassFill))
        XCTAssertEqual(c.posterFocusedFill, Ink(FixedColor.glassFillFocused))
        XCTAssertEqual([c.barInset, c.posterBarHeight], [0, 5])
        XCTAssertNil(c.captionWeight)
        XCTAssertNil(c.continuePosterShare)
        XCTAssertTrue(c.ratingBadge)

        XCTAssertFalse(s.header.centred)
        XCTAssertEqual(s.header.trayPadding, 0)
        XCTAssertEqual(s.header.tray, .clear)
        XCTAssertEqual([s.header.tabTop, s.header.tabBottom], [8, 8])
        XCTAssertNil(s.header.logoTint)

        XCTAssertEqual(s.hero.artAlpha, 0.85)
        XCTAssertEqual(s.hero.shadeAcross, [ShadeStop(0, 1), ShadeStop(0.3, 0.7), ShadeStop(0.65, 0.1), ShadeStop(1, 0)])
        XCTAssertEqual(s.hero.shadeDown, [ShadeStop(0, 0.35), ShadeStop(0.25, 0), ShadeStop(0.6, 0.3), ShadeStop(1, 1)])
        XCTAssertFalse(s.hero.kicker)

        XCTAssertEqual(s.sports.rowCorner, 10)
        XCTAssertEqual(s.sports.rule, .clear)
        XCTAssertFalse(s.sports.dayCount)
        XCTAssertFalse(s.sports.actionPill)
        XCTAssertEqual(s.sports.live, Ink(ARGB(0xFFDC2626)))

        XCTAssertNil(s.edge)
        let p = Palette.of(.classic)
        let (text, muted) = (Ink(p.text), Ink(p.textMuted))
        XCTAssertEqual(s.sectionOn, Fill(.white(0.15), text, .white(0.24), text))
        XCTAssertEqual(s.sectionOff, Fill(.clear, text, .white(0.12), text))
        XCTAssertEqual(s.sectionOutlineOn, .white(0.4))
        XCTAssertEqual(s.sectionOutlineOff, .white(0.25))
        XCTAssertEqual(s.sportOn, Fill(Ink(p.primary), Ink(p.onPrimary), Ink(p.primary), Ink(p.onPrimary)))
        XCTAssertEqual(s.sportOff, Fill(Ink(p.surfaceVariant), text, Ink(FixedColor.glassFillFocused), text))
        XCTAssertEqual(s.header.selected, Fill(.clear, text, .white(0.12), text))
        XCTAssertEqual(s.header.other, Fill(.clear, muted, .white(0.12), text))
        XCTAssertEqual(s.header.tabRadius, 10)
        XCTAssertEqual(s.header.underline, Ink(p.primary))
        XCTAssertEqual(c.progress, Ink(p.primary))
        XCTAssertEqual(c.captionRest, muted)
        XCTAssertEqual(c.posterBarTrack, Ink(p.background, 0.7))
        XCTAssertEqual(c.continueBarTrack, .white(0.2))
        XCTAssertEqual(s.hero.barTrack, .white(0.2))
        XCTAssertEqual(s.sports.rowFill, Ink(p.surface, 0.85))
        XCTAssertEqual(s.sports.liveRowFill, Ink(p.surface, 0.85))
        XCTAssertEqual(s.sports.rowFocused, Ink(p.surfaceVariant))

        XCTAssertEqual(s.heading(.medium).weight, .medium)
        XCTAssertEqual(s.heading(.medium).tracking, 0)
    }

    func testTheRemoteAlwaysChangesAFill() {
        for s in styles {
            for f in [s.header.selected, s.header.other, s.sectionOn, s.sectionOff, s.sportOff] {
                XCTAssertNotEqual(f.container, f.focused)
            }
            XCTAssertNotEqual(s.sports.liveRowFill, s.sports.rowFocused)
        }
        // Classic's chosen sport chip shows focus by its ring and size alone, as it always did.
        for id in [ThemeId.minimal, .console] {
            XCTAssertNotEqual(ThemeStyle.of(id).sportOn.container, ThemeStyle.of(id).sportOn.focused)
        }
    }

    /// The art's left edge is inside the screen, so the shade there must be solid.
    func testTheHeroArtHasNoHardEdge() {
        for s in styles { XCTAssertEqual(s.hero.shadeAcross.first, ShadeStop(0, 1)) }
    }

    func testTheOtherThemesDrawThePartsTheirOwnWay() {
        let classic = ThemeStyle.of(.classic)
        for id in [ThemeId.minimal, .console] {
            let s = ThemeStyle.of(id)
            XCTAssertNotEqual(classic.header, s.header)
            XCTAssertNotEqual(classic.cards, s.cards)
            XCTAssertNotEqual(classic.hero, s.hero)
            XCTAssertNotEqual(classic.sports, s.sports)
        }
    }

    func testTheTimeLeftGetsItsOwnLine() {
        XCTAssertEqual(HomeRules.detailLines("S1·Pilot · 23 min left"), ["S1·Pilot", "23 min left"])
        XCTAssertEqual(HomeRules.detailLines("1h 12m left"), ["1h 12m left"])
        XCTAssertEqual(HomeRules.detailLines("S1·Pilot"), ["S1·Pilot"])
    }
}
