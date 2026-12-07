import Foundation
import IterFeatures
import Testing
@testable import IterMap

/// What the controls show for the session's state (DESIGN.md 3.5).
@Suite struct MapControlStateTests {
    @Test func theLocationSymbolIsTheStateAndIsAlwaysAMonochromeSymbol() {
        #expect(MapControlState.locationSymbol(.off) == "location")
        #expect(MapControlState.locationSymbol(.follow) == "location.fill")
        #expect(MapControlState.locationSymbol(.followWithHeading) == "location.north.line.fill")
    }

    @Test func theLocationWordsNameTheStateAndWhatATapDoesNext() {
        #expect(MapControlState.locationLabel(.off) == "Show My Location")
        #expect(MapControlState.locationHint(.off, supportsHeading: true) == "Follows your location")
        #expect(MapControlState.locationHint(.follow, supportsHeading: true).contains("heading"))
        // The Mac has no heading follow: Follow is followed by Off.
        #expect(MapControlState.locationHint(.follow, supportsHeading: false) == "Stops following")
        #expect(MapControlState.locationHint(.followWithHeading, supportsHeading: true) == "Stops following")
    }

    @Test func theTiltCellSaysWhatATapDoes() {
        #expect(MapControlState.pitchCellText(pitch: 0) == "3D" && MapControlState.pitchLabel(pitch: 0) == "Switch to 3D Map")
        #expect(MapControlState.pitchCellText(pitch: 55) == "2D" && MapControlState.pitchLabel(pitch: 55) == "Switch to 2D Map")
        #expect(MapControlState.pitchCellText(pitch: 0.5) == "3D", "a pitch under a degree is flat")
    }

    @Test func theCompassIsThereOnlyWhileTheMapIsNotPointingNorth() {
        #expect(!MapControlState.compassIsVisible(heading: 0))
        #expect(!MapControlState.compassIsVisible(heading: 0.3))
        #expect(!MapControlState.compassIsVisible(heading: 359.8))
        #expect(!MapControlState.compassIsVisible(heading: -0.2))
        #expect(!MapControlState.compassIsVisible(heading: 360))
        #expect(MapControlState.compassIsVisible(heading: 1))
        #expect(MapControlState.compassIsVisible(heading: 90))
        #expect(MapControlState.compassIsVisible(heading: 358.9))
        #expect(MapControlState.compassIsVisible(heading: -45))
    }

    @Test func theNeedleTurnsAgainstTheMapAndTheValueIsAWholeBearing() {
        #expect(MapControlState.needleDegrees(heading: 35) == -35)
        #expect(MapControlState.compassValue(heading: 35.4) == "35 degrees")
        #expect(MapControlState.compassValue(heading: -90) == "270 degrees")
        #expect(MapControlState.compassValue(heading: 359.7) == "0 degrees")
    }

    @Test func theSizesAreThoseOfTheTable() {
        #expect(MapControlMetrics.macCell == 36 && MapControlMetrics.touchCell == 44)
        #expect(MapControlMetrics.macCell >= 28, "a Mac hit target is never under 28")
        #expect(MapControlMetrics.pitch3D == 55)
        #expect(MapControlMetrics.trailingGap == 12 && MapControlMetrics.macTopGap == 12 && MapControlMetrics.touchTopGap == 8)
    }
}
