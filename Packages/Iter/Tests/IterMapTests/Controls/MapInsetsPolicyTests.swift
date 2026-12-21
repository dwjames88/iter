import Foundation
import IterFeatures
import Testing
@testable import IterMap

/// The two inset sets of DESIGN.md 3.7, worked out from the surfaces over the map.
@Suite struct MapInsetsPolicyTests {
    typealias P = MapInsetsPolicy

    // MARK: Mac

    @Test func theMacMarkIsTheSurfacesAndTheFramingIsThatLessSixteenAndTheControlColumn() {
        let insets = P.mac(.init(toolbarHeight: 52, sidebarWidth: 300, cardWidth: 0, inspectorWidth: 440))
        #expect(insets.mark == MapEdgeInsets(top: 52, leading: 300, bottom: 0, trailing: 440))
        #expect(insets.framing == MapEdgeInsets(top: 68, leading: 316, bottom: 16, trailing: 440 + 16 + 48))
    }

    @Test func aFloatingCardPushesTheMarkRightOfItTwelvePointsBeyond() {
        let insets = P.mac(.init(toolbarHeight: 52, sidebarWidth: 300, cardWidth: 360, inspectorWidth: 0))
        #expect(insets.mark.leading == 300 + 360 + 12)
        #expect(insets.framing.leading == 300 + 360 + 12 + 16)
    }

    @Test func aMapUnderAToolbarAlreadyHasTheToolbarInItsSafeAreaSoOnlyTheRestIsAdded() {
        // Measured on the Mac: a 32 pt title bar is already in the map view's safeAreaInsets, and additionalSafeAreaInsets adds to it.
        let system = MapEdgeInsets(top: 32)
        let plain = P.mac(.init(toolbarHeight: 0), systemSafeArea: system)
        #expect(plain.mark == .zero, "nothing on top of the safe area, nothing added")
        #expect(plain.framing.top == 32 + 16, "the camera still frames below the title bar")
        let taller = P.mac(.init(toolbarHeight: 52), systemSafeArea: system)
        #expect(taller.mark.top == 20 && taller.framing.top == 52 + 16)
    }

    @Test func aSidebarThatIsAlreadyInTheSafeAreaIsNotAddedTwice() {
        let system = MapEdgeInsets(top: 32, leading: 300)
        let insets = P.mac(.init(toolbarHeight: 32, sidebarWidth: 300, cardWidth: 360), systemSafeArea: system)
        #expect(insets.mark.leading == 372, "the card and its gap, on top of the sidebar the system already counts")
        #expect(insets.framing.leading == 300 + 372 + 16)
    }

    @Test func aSurfaceSmallerThanTheSafeAreaNeverMakesANegativeInset() {
        let insets = P.mac(.init(toolbarHeight: 10, sidebarWidth: 0, inspectorWidth: 0), systemSafeArea: MapEdgeInsets(top: 32, leading: 12, bottom: 4, trailing: 8))
        #expect(insets.mark == .zero)
    }

    @Test func theMacControlColumnIsThirtySixPlusTwelve() {
        #expect(P.controlColumn(cell: MapControlMetrics.macCell) == 48)
        #expect(P.controlColumn(cell: MapControlMetrics.touchCell) == 56)
    }

    // MARK: iPhone

    @Test func theMarkSitsTenPointsAboveTheSheetsLowestRestingPosition() {
        // The ink is wanted at the sheet's top (94 on Home, 194 in Go) plus 10: 104 and 204. MapKit pads the ink 8 inside the margin it
        // is given (`markInkPadding`, measured on three runtimes), so the margins are 96 and 196.
        let home = P.phone(.init(lowestRestingDetent: 84, sheetInset: 10, currentTop: 94))
        #expect(home.mark == MapEdgeInsets(top: 0, leading: 0, bottom: 96, trailing: 0))
        let go = P.phone(.init(lowestRestingDetent: 184, sheetInset: 10, currentTop: 194))
        #expect(go.mark.bottom == 196)
        #expect(home.mark.bottom + P.markInkPadding == 84 + 10 + P.markGapAboveSheet, "the ink, not the margin, is 10 above the sheet")
    }

    @Test func theHomeIndicatorsSafeAreaIsAlreadyInTheMapsMargins() {
        // Measured: 104 set on a map with a 34 pt bottom safe area was a margin of 138, so only 62 is added (the 8 of the ink's padding
        // is MapKit's own).
        let home = P.phone(.init(lowestRestingDetent: 84, sheetInset: 10, currentTop: 94), systemSafeArea: MapEdgeInsets(top: 59, bottom: 34))
        #expect(home.mark.bottom == 62)
        #expect(home.mark.bottom + 34 + P.markInkPadding == 104, "the margin UIKit ends up with, and the ink's padding, are the distance 3.7 asks for")
        let tiny = P.phone(.init(lowestRestingDetent: 0, sheetInset: 0, currentTop: 0), systemSafeArea: MapEdgeInsets(bottom: 34))
        #expect(tiny.mark.bottom == 0, "never a negative margin")
    }

    @Test func theMarkDoesNotFollowTheSheetUpButTheFramingDoes() {
        let low = P.phone(.init(lowestRestingDetent: 84, sheetInset: 10, currentTop: 94))
        let raised = P.phone(.init(lowestRestingDetent: 84, sheetInset: 10, currentTop: 420))
        #expect(low.mark == raised.mark, "the mark changes only when the root or the text size does")
        #expect(raised.framing.bottom == 420 + 16 && low.framing.bottom == 94 + 16)
    }

    @Test func thePhoneFramingKeepsOffTheStatusBarTheEdgesAndTheControlColumn() {
        let insets = P.phone(.init(lowestRestingDetent: 84, sheetInset: 10, currentTop: 94), systemSafeArea: MapEdgeInsets(top: 59, bottom: 34))
        #expect(insets.framing.top == 59 + 16 && insets.framing.leading == 16 && insets.framing.trailing == 16 + 56)
    }

    // MARK: iPad

    @Test func theIPadMarkIsTheSidebarAndTheInspectorWhenTheyShow() {
        let insets = P.pad(sidebarWidth: 320, inspectorWidth: 380)
        #expect(insets.mark == MapEdgeInsets(top: 0, leading: 320, bottom: 0, trailing: 380))
        #expect(insets.framing == MapEdgeInsets(top: 16, leading: 336, bottom: 16, trailing: 380 + 16 + 56))
        #expect(P.pad(sidebarWidth: 0, inspectorWidth: 0).mark == .zero)
    }
}
