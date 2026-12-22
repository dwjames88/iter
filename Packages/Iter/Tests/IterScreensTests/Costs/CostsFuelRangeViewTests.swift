import IterCosts
import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// Trip Settings' page with the range row's and the Route section's two host inputs, drawn whole and unscrolled as `costsSettingsPage` draws it.
@MainActor
func fuelRangePage(_ model: TripSettingsModel, showsRoute: Bool = false, opensVehicle: Bool = true) -> some View {
    costsWholeForm(TripSettingsPage(model: model, onEditVehicle: opensVehicle ? { _ in } : nil, showsRoute: showsRoute))
}

/// The fuel range check's and the Route section's views (DESIGN 2.13, 6.7, R12-1), measured through `iterProbe` frames on the app's own
/// models (the offscreen accessibility tree cannot be read here, so nothing is pressed; what only a run shows is for the hosted tests).
/// Every target is held against `IterSize.hitTargetPlatform`, the platform's own minimum, so the same assertion holds 44 pt on iOS.
extension CostsViewTests {
    private func fuelProbe(_ view: some View) async throws -> LayoutProbe {
        try await CostsSnapshot.frames(view.environment(\.locale, CostsSettingsSample.english), width: PanelSize.inspector, height: 2_400)
    }

    private func expectOrder(_ probe: LayoutProbe, _ names: [String], sourceLocation: SourceLocation = #_sourceLocation) throws {
        let frames = try names.map { try #require(probe.frame($0), "\($0) was not built", sourceLocation: sourceLocation) }
        for (index, pair) in zip(frames, frames.dropFirst()).enumerated() {
            #expect(pair.0.minY < pair.1.minY, "\(names[index]) is not above \(names[index + 1])", sourceLocation: sourceLocation)
        }
    }

    private func expectNone(_ probe: LayoutProbe, _ names: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        for name in names { #expect(probe.frame(name) == nil, "\(name) was built", sourceLocation: sourceLocation) }
    }

    private func expectTarget(_ probe: LayoutProbe, _ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let frame = try #require(probe.frame(name), "\(name) was not built", sourceLocation: sourceLocation)
        #expect(frame.height >= IterSize.hitTargetPlatform - 0.5, "\(name) \(frame)", sourceLocation: sourceLocation)
    }

    /// 2.13's order in Vehicle and fuel, which now comes before Each day: Economy, then the Fuel range check's switch, its Reserve and its
    /// foot, then Fuel grade. No Route section unless the host shows it, and no "Needs" row for a car with its tank. A stored 17% is the same
    /// rows, reading "17%".
    @Test func theFuelRangeRowsSitAfterEconomy() async throws {
        let model = CostsSettingsSample.fuelRangeOn().settings()
        #expect(model.values.fuelRange?.reserveText == "15%")
        let p = try await fuelProbe(fuelRangePage(model))
        try expectOrder(p, ["settings.economy", "settings.fuelRange", "settings.reserve", "settings.fuelRangeFoot", "settings.grade",
                            "settings.yourPrice", "settings.dayStart"])
        expectNone(p, ["settings.fuelRangeNeeds", "settings.avoidTolls", "settings.avoidHighways", "settings.routeFoot"])
        try expectTarget(p, "settings.fuelRange")
        try expectTarget(p, "settings.reserve")
        let odd = CostsSettingsSample.fuelRangeOn(reserve: 17).settings()
        #expect(odd.values.fuelRange?.reserveText == "17%")
        let q = try await fuelProbe(fuelRangePage(odd))
        try expectOrder(q, ["settings.fuelRange", "settings.reserve", "settings.fuelRangeFoot"])
    }

    /// Off: the switch alone. No vehicle: no row at all, as Economy and Fuel grade.
    @Test func offIsTheSwitchAloneAndNoVehicleHasNoRow() async throws {
        let off = try await fuelProbe(fuelRangePage(CostsSettingsSample.montanaLoop().settings()))
        try expectOrder(off, ["settings.economy", "settings.fuelRange", "settings.grade"])
        expectNone(off, ["settings.reserve", "settings.fuelRangeNeeds", "settings.fuelRangeFoot"])
        let none = try await fuelProbe(fuelRangePage(CostsSettingsSample.noVehicle().settings()))
        #expect(none.frame("settings.vehicle") != nil)
        expectNone(none, ["settings.fuelRange", "settings.reserve", "settings.fuelRangeNeeds", "settings.fuelRangeFoot"])
    }

    /// R16-2: a stored reserve outside 0 to 50 is not set, so the page draws the switch alone, as for off, with no Reserve and no
    /// foot; the check behind it is off too (the model's test). The screen and the check never disagree.
    @Test(arguments: [51, 60, -1]) func aStoredReserveOutside0To50ShowsOff(_ stored: Int) async throws {
        let model = CostsSettingsSample.fuelRangeOn(reserve: stored).settings()
        #expect(model.values.fuelRange?.isOn == false && model.values.fuelRange?.reserveText == nil)
        let p = try await fuelProbe(fuelRangePage(model))
        try expectOrder(p, ["settings.economy", "settings.fuelRange", "settings.grade"])
        expectNone(p, ["settings.reserve", "settings.fuelRangeNeeds", "settings.fuelRangeFoot"])
    }

    /// 6.7: the Camry as the catalogue gives it has no tank size, so the row reads "Needs the vehicle's tank size" in place of the Reserve
    /// and opens that vehicle's form; it is a target. With no forms from the host it only says so.
    @Test func withNoTankTheRowOpensTheVehicle() async throws {
        let model = CostsSettingsSample.fuelRangeNeedsTank().settings()
        let row = try #require(model.values.fuelRange)
        #expect(row.needs == "Needs the vehicle's tank size" && row.vehicleID == model.values.vehicleID)
        let p = try await fuelProbe(fuelRangePage(model))
        try expectOrder(p, ["settings.fuelRange", "settings.fuelRangeNeeds", "settings.fuelRangeFoot", "settings.grade"])
        expectNone(p, ["settings.reserve"])
        try expectTarget(p, "settings.fuelRangeNeeds")
        let bare = try await fuelProbe(fuelRangePage(model, opensVehicle: false))
        #expect(bare.frame("settings.fuelRangeNeeds") != nil)
    }

    /// A missing economy: "Needs the vehicle's economy" in the Reserve's place, a target that opens the vehicle, as the tank's row does.
    @Test func withNoEconomyTheRowOpensTheVehicle() async throws {
        let model = CostsSettingsSample.fuelRangeNeedsEconomy().settings()
        #expect(model.values.fuelRange?.needs == "Needs the vehicle's economy")
        let p = try await fuelProbe(fuelRangePage(model))
        try expectOrder(p, ["settings.fuelRange", "settings.fuelRangeNeeds", "settings.fuelRangeFoot", "settings.grade"])
        expectNone(p, ["settings.reserve"])
        try expectTarget(p, "settings.fuelRangeNeeds")
    }

    /// An electric vehicle: the Reserve and a full charge, and nothing gas-shaped (no Economy, no Fuel grade); with no range, "Needs the
    /// vehicle's range".
    @Test func anElectricVehicleIsCheckedOnItsRange() async throws {
        let model = CostsSettingsSample.fuelRangeElectric().settings()
        #expect(model.values.fuelRange?.foot == "Assumes a full charge when the trip starts and at each Charge stop.")
        let p = try await fuelProbe(fuelRangePage(model))
        try expectOrder(p, ["settings.vehicle", "settings.fuelRange", "settings.reserve", "settings.fuelRangeFoot", "settings.yourPrice"])
        expectNone(p, ["settings.economy", "settings.grade", "settings.fuelRangeNeeds"])
        #expect(CostsSettingsSample.fuelRangeElectric(rangeMiles: nil).settings().values.fuelRange?.needs == "Needs the vehicle's range")
    }

    /// R12-1: the Route section only where the host says its routing uses it, under Each day (2.13) and before Lodging, its foot under its
    /// two switches, each a target.
    @Test func theRouteSectionShowsOnlyWhenTheHostSaysSo() async throws {
        let model = CostsSettingsSample.montanaLoop().settings()
        let shown = try await fuelProbe(fuelRangePage(model, showsRoute: true))
        try expectOrder(shown, ["settings.vehicle", "settings.drivingLimit", "settings.avoidTolls", "settings.avoidHighways", "settings.routeFoot",
                                "settings.budget"])
        try expectTarget(shown, "settings.avoidTolls")
        try expectTarget(shown, "settings.avoidHighways")
        let hidden = try await fuelProbe(fuelRangePage(model))
        expectNone(hidden, ["settings.avoidTolls", "settings.avoidHighways", "settings.routeFoot"])
        #expect(!model.values.avoidTolls && !model.values.avoidHighways)
    }

    /// A Garage page pushed from Trip Settings closes back to the page that pushed it: the chooser (depth 1) after Add Vehicle's picker pages
    /// and form, the sheet's own page (depth 0) after the range row's vehicle form, and nothing when Back already went below it.
    @Test func aGaragePageClosesBackToThePageThatPushedIt() {
        #expect(TripSettingsForm.pops(pathCount: 2, returnDepth: 1) == 1)
        #expect(TripSettingsForm.pops(pathCount: 6, returnDepth: 1) == 5)
        #expect(TripSettingsForm.pops(pathCount: 1, returnDepth: 0) == 1)
        #expect(TripSettingsForm.pops(pathCount: 0, returnDepth: 1) == 0)
    }

    /// The Day pane's warning comes from the cost model as a value with its figures, and the pane hands it to the one ordering
    /// (`forDay(…, fuelRange: costs.fuelRangeFlags)`; with `[]` there this test fails). Montana day 2 with no Fuel stop: "Over 4 h of
    /// driving", then "No fuel stop for 501.2 mi · range about 429 mi", a warning with no line, spoken with its units in words, then "Arrives
    /// after 12:00 PM", though the schedule gave its two flags the other way round; day 1 has none. A warning moves nothing: no pair of the
    /// day differs from the same day unchecked.
    @Test func theDayPaneShowsTheModelsWarningInItsPlace() {
        func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ") }
        let sample = CostsPreviewValues.fuelRange, english = CostsPreviewValues.locale
        #expect(sample.days[0].fuelRangeFlags.isEmpty)
        #expect(sample.days[1].fuelRangeFlags == [.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)])
        let day2 = sample.pane(1).values(locale: english)
        #expect(day2.flags.map { plain($0.title) }
                == ["Over 4 h of driving", "No fuel stop for 501.2 mi · range about 429 mi", "Arrives after 12:00 PM"])
        #expect(day2.flags.count == 3 && day2.flags[1].spoken == "No fuel stop for 501.2 miles, range about 429 miles")
        #expect(day2.flags.count == 3 && day2.flags[1].role == .warning && day2.flags[1].detail == nil)
        // Two stretches running out on one day are two lines, in trip order, never merged (R14-2): a measured one and a bound (the core's
        // aMeasuredAndABoundedStretchRunOutOnOneDay figures, an electric vehicle's, so they name a charging stop, R15-4), the bound printed whole.
        var two = sample.days[1]
        two.fuelRangeFlags = [.noFuelStop(.measured(tenths: 1053), range: 50, unit: .miles, refill: .charge),
                              .noFuelStop(.atLeast(whole: 58), range: 50, unit: .miles, refill: .charge)]
        let twice = CostsFormat.dayPane(sample.schedule[1], two, deviceZone: CostsPreviewValues.deviceZone, today: sample.today, locale: english)
        #expect(twice.flags.map { plain($0.title) } == ["Over 4 h of driving", "No charging stop for 105.3 mi · range about 50 mi",
                                                        "No charging stop for at least 58 mi · range about 50 mi", "Arrives after 12:00 PM"])
        #expect(twice.flags.count == 4 && twice.flags[2].spoken == "No charging stop for at least 58 miles, range about 50 miles")
        // A stretch the bound cannot settle: the day's one Drives estimated note says so, last, in words and spoken.
        var unsettled = sample.days[1]
        unsettled.drivesEstimated = true
        unsettled.fuelRangeFlags = [.drivesEstimated(fuelRangeNotChecked: true)]
        let noted = CostsFormat.dayPane(sample.schedule[1], unsettled, deviceZone: CostsPreviewValues.deviceZone, today: sample.today, locale: english)
        #expect(noted.flags.map { plain($0.title) } == ["Over 4 h of driving", "Arrives after 12:00 PM", "Drives estimated · fuel range not checked"])
        #expect(noted.flags.last?.spoken == "Drives estimated, fuel range not checked" && noted.flags.last?.role == nil, "a note has no symbol")
        #expect(sample.pane(0).values(locale: english).flags.isEmpty)
        let unchecked = CostsPreviewValues.montana.pane(1).values(locale: english)
        #expect(day2.facts == unchecked.facts, "the same pairs as the day with no check")
        #expect(CostsPreviewValues.fuelRangeSample(tankGallons: 15.7).days[1].fuelRangeFlags
                == [.noFuelStop(.measured(tenths: 5012), range: 427, unit: .miles, refill: .fuel)])
    }
}
