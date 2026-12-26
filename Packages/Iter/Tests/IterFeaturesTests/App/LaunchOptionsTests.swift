import Foundation
import Testing
import IterModel
import IterGoActivity
@testable import IterFeatures

/// The redesign's launch switches (BUILD-PLAN.md): parsed, defaulted, and never read from anything but the arguments.
@Suite("Launch switches") struct LaunchOptionsTests {
    private func parse(_ pairs: String...) -> LaunchOptions { LaunchOptions(arguments: ["Iter"] + pairs) }

    @Test func noSwitchesChangeNothing() {
        let o = parse()
        #expect(o.shell == .new && o.panel == nil && o.sheetDetent == nil && o.goSample == nil)
        #expect(o.inspector == nil && o.clock == nil && o.findQuery == nil && o.fixedNow == nil)
        #expect(o == LaunchOptions(arguments: ["Iter"]))
    }

    /// The new interface is the default (the operator's word, 26 Dec: "Push what you have live"); the old one is one launch switch away, `-IterShell old`.
    /// A value this build does not know, and a switch with no value, are the default: the same rule as every other switch.
    @Test func theShellSwitch() {
        #expect(parse().shell == .new, "no switch: the new interface")
        #expect(LaunchOptions().shell == .new, "the memberwise default is the same default as the parsed one")
        #expect(parse("-IterShell", "new").shell == .new)
        #expect(parse("-IterShell", "NEW").shell == .new)
        #expect(parse("-IterShell", "old").shell == .old)
        #expect(parse("-IterShell", "OLD").shell == .old)
        #expect(parse("-IterShell", "both").shell == .new, "an unrecognised value is the default, which is the new interface")
        #expect(parse("-IterShell").shell == .new, "a switch with no value is the default")
    }

    @Test func thePanelSwitchTakesTheNineStates() {
        for (text, state) in [("home", PanelState.home), ("suggest", .suggest), ("results", .results), ("place", .place), ("trip", .trip), ("go", .go),
                              ("garage", .garage), ("vehicle", .vehicle), ("summary", .summary)] {
            #expect(parse("-IterPanel", text).panel == state)
        }
        #expect(parse("-IterPanel", "Trip").panel == .trip)
        #expect(parse("-IterPanel", "suggestions").panel == nil)
        #expect(PanelState.allCases.count == 9, "the six panel states and the three road-trip levels (garage, vehicle, summary)")
    }

    @Test func theSheetDetentTakesNewNamesAndTheRigsOldOnes() {
        #expect(parse("-IterSheetDetent", "small").sheetDetent == .small)
        #expect(parse("-IterSheetDetent", "medium").sheetDetent == .medium)
        #expect(parse("-IterSheetDetent", "large").sheetDetent == .large)
        #expect(parse("-IterSheetDetent", "peek").sheetDetent == .small)
        #expect(parse("-IterSheetDetent", "half").sheetDetent == .medium)
        #expect(parse("-IterSheetDetent", "full").sheetDetent == .large)
        #expect(parse("-IterSheetDetent", "tall").sheetDetent == nil)
    }

    @Test func theGoSampleSwitchKeepsTheCaseNameAndEveryGoSampleIsAName() {
        #expect(parse("-IterGoSample", "leaveSoon").goSample == "leaveSoon")
        #expect(parse("-IterGoSample", "leaveSoon").goSample.flatMap(GoSample.init(rawValue:)) == .leaveSoon)
        for sample in GoSample.allCases { #expect(parse("-IterGoSample", sample.rawValue).goSample == sample.rawValue) }
        #expect(parse("-IterGoSample", "").goSample == nil)
    }

    @Test func theInspectorSwitchIsYesNoOrAbsent() {
        #expect(parse("-IterInspector", "YES").inspector == true)
        #expect(parse("-IterInspector", "yes").inspector == true)
        #expect(parse("-IterInspector", "NO").inspector == false)
        #expect(parse("-IterInspector", "maybe").inspector == nil)
        #expect(parse().inspector == nil)
    }

    @Test func theClockSwitchIs12Or24() {
        #expect(parse("-IterClock", "12").clock == .twelveHour)
        #expect(parse("-IterClock", "24").clock == .twentyFourHour)
        #expect(parse("-IterClock", "13").clock == nil)
        #expect(parse("-IterClock", "24h").clock == nil)
    }

    @Test func theFindQuerySwitchKeepsTheWholeQuery() {
        #expect(parse("-IterFindQuery", "viewpoints near Canyonlands").findQuery == "viewpoints near Canyonlands")
        #expect(parse("-IterFindQuery", "").findQuery == nil)
    }

    @Test func theClockIsFixedOnlyInMemoryAndAcceptsAnOffset() {
        let iso = "2026-12-07T18:20:00-07:00"
        let expected = Date(timeIntervalSince1970: 1_796_692_800)   // 2026-12-08T01:20:00Z
        #expect(parse("-IterInMemoryStore", "YES", "-IterNow", iso).fixedNow == expected)
        #expect(parse("-IterInMemoryStore", "YES", "-IterNow", "2026-12-08T01:20:00Z").fixedNow == expected)
        #expect(parse("-IterNow", iso).fixedNow == nil, "never moves a real library's day")
        #expect(parse("-IterInMemoryStore", "YES", "-IterNow", "tomorrow").fixedNow == nil)
    }

    @Test func theSampleLaunchOfBuildPlanParsesAsOne() {
        let o = LaunchOptions(arguments: ("Iter -IterInMemoryStore YES -IterSampleDataEnabled YES -IterNow 2026-12-07T18:20:00-07:00 "
            + "-IterLocation 38.5733,-109.5498 -IterSeedTrip YES -IterShell new -IterPanel place -IterFindSelect saved "
            + "-IterSheetDetent large -IterInspector YES -IterClock 24").split(separator: " ").map(String.init))
        #expect(o.inMemoryStore && o.sampleData && o.seedTrip)
        #expect(o.fixedLocation == Coordinate(latitude: 38.5733, longitude: -109.5498))
        #expect(o.shell == .new && o.panel == .place && o.sheetDetent == .large && o.inspector == true)
        #expect(o.clock == .twentyFourHour && o.fixedNow != nil)
    }

    @Test func theRigsExistingSwitchesStillParseTheSameWay() {
        let o = parse("-IterInMemoryStore", "YES", "-IterSection", "trip", "-IterStorePath", "/tmp/x.store", "-IterLocation", "38.5,-109.5")
        #expect(o.inMemoryStore && o.section == "trip" && o.storePath == "/tmp/x.store")
        #expect(o.fixedLocation == Coordinate(latitude: 38.5, longitude: -109.5))
        // Switches the shells read for themselves stay in `arguments` only.
        #expect(parse("-IterTab", "go", "-IterGoSampleRun", "YES").arguments.contains("-IterGoSampleRun"))
        #expect(parse("-IterGoSampleRun", "YES").goSample == nil, "the older run switch is not the new sample switch")
    }

    @Test func seededRecentsNeedTheSampleClock() {
        #expect(parse("-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterNow", "2026-12-08T01:20:00Z").seedsSampleRecents)
        #expect(!parse("-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES").seedsSampleRecents)
        #expect(!parse("-IterInMemoryStore", "YES", "-IterNow", "2026-12-08T01:20:00Z").seedsSampleRecents)
    }
}
