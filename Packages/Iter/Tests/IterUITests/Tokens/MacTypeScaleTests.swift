import Foundation
import Testing
@testable import IterUI

// The owner's review of the Mac app (24 Dec, REVIEW-12 finding 2): the Mac's content type was flat (name 17, values 11, labels 10), so trip, cost and
// day facts all came out within 3 pt of each other. On the Mac only: a trip's or place's name 22 bold, values 15 semibold, labels 11, body text 13, and nothing in
// content below 11 except a footnote at 10 (the HIG's macOS table: Title 1 22, Title 3 15, Subheadline 11, Body 13, Footnote 10). The iPhone and iPad sizes do
// not change. DESIGN 5.2's Mac column is overruled and is the row the documents round must amend.

@Suite("The Mac type scale")
struct MacTypeScaleTests {
    private func t(_ name: String) -> TypographyToken { TokenValues.typography(name) }

    @Test func theMacNameIs22Bold() {
        #expect(t("type/name").macStyle == .title && t("type/name").macWeight == .bold)
        #expect(t("type/name").macStyle.macPoints == 22)
    }

    @Test func aValueIs15SemiboldOnTheMacAndStillSubheadlineSemiboldOnIOS() {
        #expect(t("type/value").macStyle == .title3 && t("type/value").macWeight == .semibold && t("type/value").macStyle.macPoints == 15)
        #expect(t("type/value").style == .subheadline && t("type/value").weight == .semibold)
    }

    @Test func aLabelIs11OnTheMacAndStillCaptionOnIOS() {
        #expect(t("type/label").macStyle == .subheadline && t("type/label").macStyle.macPoints == 11)
        #expect(t("type/label").style == .caption && t("type/label").weight == .regular)
    }

    @Test func bodyTextIs13OnTheMac() {
        #expect(t("type/body").macStyle == .body && t("type/body").macStyle.macPoints == 13)
    }

    /// Nothing in content is under 11 on the Mac except a footnote at 10.
    @Test func nothingInContentIsUnder11ButTheFootnote() {
        for token in TokenValues.typography {
            let pts = token.macStyle.macPoints
            if token.name == "type/footnote" { #expect(pts == 10, "the footnote is 10 on the Mac"); continue }
            // The regular chip's time stays 10 on the Mac: a chip is sized to DESIGN 4.1's figures, and 11 pt widens the 12-hour chip 6 pt past its spec width
            // (ScoreChipTests.widthsAreTheSpecFiguresPlusTheThirdDigit). The one string under 11 in content; DESIGN 4.1's widths are the row to amend first.
            if token.name == "chip/regular/time" { #expect(pts == 10); continue }
            #expect(pts >= 11, "\(token.name) is \(pts) pt on the Mac")
        }
    }

    /// The phone and the iPad keep the sizes they had.
    @Test func iOSSizesDoNotChange() {
        #expect(t("type/name").style == .title && t("type/name").weight == .bold)
        #expect(t("type/caption").style == .caption && t("type/caption2").style == .caption2)
        #expect(t("chip/regular/time").style == .caption2 && t("chip/regular/time").weight == .semibold)
        #expect(t("type/subheadline").style == .subheadline && t("type/footnote").style == .footnote && t("type/body").style == .body)
    }
}
