import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// G-A item 3, the Timing module as a person sees it (the lead's rulings of 25 Dec): which rows each kind of stop has, the words they read, where the module stands on a stop's card
// (after This stop and Stay, never on a card from Find, and with no costs store too) and that at the largest text sizes each label is on one whole line with its control under it.
// What the controls do to the day is TripTimingTests'.

@MainActor @Suite("Trip: the Timing module of a stop's card (G-A item 3)", .serialized) struct StopDetailsSectionTests {
    private let us = TimelineLines.us
    typealias Words = TripEditActions.TimingWords

    private func timing(_ kind: StopKind, windows: Int = 5, fixed: LocalTime? = nil, dwell: Int = 0) -> StopTiming {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let options = (0..<windows).map { BuildWindowOption(kind: [.blueMorning, .goldenMorning, .goldenEvening, .blueEvening, .night][$0 % 5], start: day, end: day.addingTimeInterval(2_400)) }
        return StopTiming(kind: kind, zone: .gmt, windows: kind == .light ? options : [], session: .goldenMorning, setUpMinutes: 20, dwellMinutes: dwell, fixedArrival: fixed,
                          planArrival: LocalTime(hour: 17, minute: 6), windowEnd: kind == .light ? day.addingTimeInterval(2_400) : nil, leaveAt: kind == .light ? nil : day)
    }

    // MARK: Rows

    @Test func eachKindOfStopHasItsOwnRows() {
        typealias S = StopDetailsSection
        #expect(S.rows(for: timing(.light)) == [.lightWindow, .setUp, .timeAtStop], "a light stop: window, set-up, time at stop")
        #expect(S.rows(for: timing(.light, windows: 0)) == [.setUp, .timeAtStop], "no window the sun makes, no picker")
        #expect(S.rows(for: timing(.waypoint)) == [.fixedArrival, .timeAtStop], "a waypoint: the switch, off")
        #expect(S.rows(for: timing(.waypoint, fixed: LocalTime(hour: 9, minute: 30))) == [.fixedArrival, .arriveBy, .timeAtStop], "and while it is on, the time")
        #expect(S.rows(for: timing(.lodging, fixed: LocalTime(hour: 21, minute: 0))) == [.fixedArrival, .arriveBy, .timeAtStop])
    }

    @Test func timeAtStopReadsTheKindsOwnDefaultThenDurationsAndAKeptValue() {
        typealias S = StopDetailsSection
        #expect(S.dwellChoices(for: timing(.light)) == [0, 15, 30, 45, 60, 90, 120, 180])
        #expect(S.dwellChoices(for: timing(.waypoint, dwell: 50)) == [0, 15, 30, 45, 50, 60, 90, 120, 180], "a stored value that is none of them stays on the menu")
        #expect(S.dwellName(minutes: 0, kind: .light, locale: us) == "Until the window ends")
        #expect(S.dwellName(minutes: 0, kind: .waypoint, locale: us) == "No set time")
        #expect(S.dwellName(minutes: 0, kind: .lodging, locale: us) == "Overnight")
        for minutes in TripEditActions.dwellMinutes { #expect(S.dwellName(minutes: minutes, kind: .light, locale: us) == TimeText.duration(TimeInterval(minutes) * 60, width: .abbreviated, locale: us), "\(minutes)") }
        #expect(S.minutesText(20, locale: us) == TimeText.duration(1_200, width: .abbreviated, locale: us))
        #expect(Set(TripEditActions.dwellMinutes.map { S.dwellName(minutes: $0, kind: .light, locale: us) }).count == TripEditActions.dwellMinutes.count, "no two read alike")
    }

    @Test func theLineUnderTimeAtStopIsTheWindowsEndOrWhenYouLeaveAndAbsentWhenUnknown() {
        typealias S = StopDetailsSection
        let light = timing(.light), waypoint = timing(.waypoint)
        #expect(S.readOnlyLine(for: light, locale: us)?.hasPrefix("Window ends at ") == true, "\(String(describing: S.readOnlyLine(for: light, locale: us)))")
        #expect(S.readOnlyLine(for: waypoint, locale: us)?.hasPrefix("Leave at ") == true, "\(String(describing: S.readOnlyLine(for: waypoint, locale: us)))")
        var unknown = light; unknown.windowEnd = nil
        var overnight = timing(.lodging); overnight.leaveAt = nil
        #expect(S.readOnlyLine(for: unknown, locale: us) == nil && S.readOnlyLine(for: overnight, locale: us) == nil, "left out when not known")
    }

    @Test func arriveByHoldsATimeOfDayThatNoZoneMoves() {
        for time in [LocalTime(hour: 0, minute: 0), LocalTime(hour: 9, minute: 30), LocalTime(hour: 21, minute: 5), LocalTime(hour: 23, minute: 59)] {
            #expect(StopDetailsSection.localTime(of: StopDetailsSection.date(for: time)) == time, "\(time)")
        }
    }

    // MARK: On the card

    private func canyonCard(_ name: String) async throws -> (f: PanelFixture, stop: BuildStop, probe: LayoutProbe) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let s = try #require(f.models.buildModel(for: id).stops.first { $0.name == name }, "no stop \(name)")
        f.models.openStop(trip: id, stop: s.id)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: f.models, detent: .large, stop: PlaceCardStop(trip: id, stop: s.id)).environment(\.locale, us), width: 402, height: 6_000)
        return (f, s, p)
    }

    @Test func aLightStopsCardHasTheTimingModuleAfterThisStopAndItsThreeRows() async throws {
        let (_, _, p) = try await canyonCard("Delicate Arch")
        let thisStop = try #require(p.frame("card.thisStop")), timing = try #require(p.frame("card.timing"), "\(p.frames.keys.sorted())")
        #expect(thisStop.maxY <= timing.minY + 0.5, "after This stop: \(thisStop), \(timing)")
        #expect(p.frame("timing.lightWindow") != nil && p.frame("timing.setUp") != nil && p.frame("timing.timeAtStop") != nil && p.frame("timing.readOnly") != nil, "\(p.names(withPrefix: "timing."))")
        #expect(p.frame("timing.fixedArrival") == nil && p.frame("timing.arriveBy") == nil, "no arrival to fix at a light stop")
    }

    @Test func aFixedLodgingsCardHasTheSwitchTheTimeAndTheTimeAtStopAfterStay() async throws {
        let (_, _, p) = try await canyonCard("Lodging in Moab")
        let stay = try #require(p.frame("card.stay")), timing = try #require(p.frame("card.timing"), "\(p.frames.keys.sorted())")
        #expect(stay.maxY <= timing.minY + 0.5, "after Stay: \(stay), \(timing)")
        #expect(p.frame("timing.fixedArrival") != nil && p.frame("timing.arriveBy") != nil && p.frame("timing.timeAtStop") != nil, "\(p.names(withPrefix: "timing."))")
        #expect(p.frame("timing.lightWindow") == nil && p.frame("timing.setUp") == nil)
    }

    @Test func aFlexibleWaypointsSwitchIsOffAndHasNoTime() async throws {
        let (_, _, p) = try await canyonCard("Fuel in Hanksville")
        #expect(p.frame("timing.fixedArrival") != nil && p.frame("timing.arriveBy") == nil && p.frame("timing.timeAtStop") != nil, "\(p.names(withPrefix: "timing."))")
    }

    @Test func aPlaceOpenedFromFindHasNoTimingModule() async throws {
        let f = try PanelFixture()
        f.models.openPlace(try #require(f.mesaArch).id)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: f.models, detent: .large).environment(\.locale, us), width: 402, height: 4_000)
        #expect(p.frame("card.actions") != nil && p.frame("card.timing") == nil, "\(p.frames.keys.sorted())")
    }

    // MARK: Large text

    /// At the accessibility sizes a label is one whole line and its control is under it; at the usual size the control is beside it. The label never gets a smaller type.
    @Test(arguments: [DynamicTypeSize.large, .accessibility3]) func aLabelIsOneWholeLineAndAtLargeTextItsControlDropsUnderIt(size: DynamicTypeSize) async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let s = try #require(f.models.buildModel(for: id).stops.first { $0.name == "Delicate Arch" })
        let p = try await CostsSnapshot.frames(StopDetailsSection(models: f.models, tripID: id, stopID: s.id).padding(16).environment(\.locale, us).environment(\.dynamicTypeSize, size), width: 375, height: 1_600)
        for row in ["timing.lightWindow", "timing.setUp", "timing.timeAtStop"] {
            let label = try #require(p.frame(row + ".label"), "\(row): \(p.names(withPrefix: "timing."))"), control = try #require(p.frame(row + ".control"))
            // Nothing runs past the card's edge (the card spans 16 to 359 of 375 pt): found on the iPhone at accessibility3, where a menu's value ran out of the card.
            #expect(control.maxX <= 359.5 && label.maxX <= 359.5, "\(row) at \(size) stays in the card: \(control) \(label)")
            let word = try await CostsSnapshot.frames(Text(row == "timing.lightWindow" ? Words.lightWindow : row == "timing.setUp" ? Words.setUpTime : Words.timeAtStop)
                .font(IterFont.subheadline).fixedSize().iterProbe("w").environment(\.dynamicTypeSize, size), width: 600, height: 200)
            let oneLine = try #require(word.frame("w")).height
            #expect(label.height <= oneLine + 0.5, "\(row) at \(size) is one line: \(label.height) against \(oneLine)")
            if size.isAccessibilitySize {
                #expect(control.minY >= label.maxY - 0.5, "\(row): the control is under the label: \(control) \(label)")
            } else if row != "timing.timeAtStop" {
                #expect(control.minX >= label.maxX && control.minY < label.maxY, "\(row): the control is beside the label: \(control) \(label)")
            } else {
                // Time at stop's menu is the widest control: beside the label where both fit the width, under it where they do not (never a squeezed label).
                #expect(control.minX >= label.maxX || control.minY >= label.maxY - 0.5, "\(row): beside or under the label, never over it: \(control) \(label)")
            }
        }
    }

    /// The read-only line under Time at stop stays inside the card too, wrapping rather than running out of it, at the accessibility sizes.
    @Test func theLineUnderTimeAtStopWrapsInsideTheCardAtTheLargestSizes() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let s = try #require(f.models.buildModel(for: id).stops.first { $0.name == "Delicate Arch" })
        for size in [DynamicTypeSize.accessibility3, .accessibility5] {
            let p = try await CostsSnapshot.frames(StopDetailsSection(models: f.models, tripID: id, stopID: s.id).padding(16).environment(\.locale, us).environment(\.dynamicTypeSize, size), width: 375, height: 2_400)
            let note = try #require(p.frame("timing.readOnly"), "\(p.names(withPrefix: "timing."))")
            #expect(note.maxX <= 359.5, "the line stays in the card at \(size): \(note)")
            let menu = try #require(p.frame("timing.timeAtStop.control")), window = try #require(p.frame("timing.lightWindow.control"))
            #expect(menu.maxX <= 359.5 && window.maxX <= 359.5, "both menus stay in the card at \(size)")
            #if os(iOS)
            // The window menu's label scales with the text, as every other row's does: it is at least one line of body text at this size (the kit's own picker kept a fixed 15 pt label,
            // 14 pt high at accessibility3, and this one is 48).
            let line = try await CostsSnapshot.frames(Text(LightText.name(.goldenEvening)).font(IterFont.body).fixedSize().iterProbe("w").environment(\.dynamicTypeSize, size), width: 600, height: 200)
            #expect(window.height >= (try #require(line.frame("w"))).height - 0.5, "the window menu scales with the text at \(size): \(window.height)")
            #endif
        }
    }
}
