import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// Trip Settings', This stop's and the Stay module's references (`Design/snapshots/redesign/costs/`), Mac only through the suite's trait: 37 images, each showing something its
/// neighbour does not. Trip Settings at 440 and, where a row wraps or moves under its name, 375
/// (the Mac shows nothing at 402 that 440 and 375 do not); a stop's road section and the Stay module at 440, and at 375 where a
/// row can wrap; dark where a colour could fail. Each is made by the app's own models on the Montana sample (`CostsSettingsSample`).
/// Trip Settings and its levels are drawn as their forms, whole and unscrolled (`costsWholeForm`); Cancel and Done are the sheet's
/// toolbar, which an offscreen window does not draw.
extension CostsReferenceTests {
    // MARK: Trip Settings

    @Test func tripSettingsMontana() async throws {
        let page = costsSettingsPage(CostsSettingsSample.montanaLoop().settings())
        try await CostsSnapshot.assertMatches(page, name: "trip-settings-montana", widths: [PanelSize.inspector, 375])
        try await CostsSnapshot.assertMatches(page, name: "trip-settings-montana", variants: [.dark])
        let clock24 = costsSettingsPage(CostsSettingsSample.montanaLoop(locale: PanelVariant.clock24.locale).settings())
        try await CostsSnapshot.assertMatches(clock24, name: "trip-settings-montana", variants: [.clock24])
    }

    @Test func tripSettingsNoVehicle() async throws {
        try await CostsSnapshot.assertMatches(costsSettingsPage(CostsSettingsSample.noVehicle().settings()), name: "trip-settings-no-vehicle")
    }

    /// Regional averages off, with the last price offered.
    @Test func tripSettingsOff() async throws {
        try await CostsSnapshot.assertMatches(costsSettingsPage(CostsSettingsSample.off().settings()), name: "trip-settings-off")
    }

    /// Every row away from its default, his $3.199 typed for Regular with Use Averages (beside at 440, under at 375) and the grade note.
    @Test func tripSettingsPremium() async throws {
        try await CostsSnapshot.assertMatches(costsSettingsPage(CostsSettingsSample.premium().settings()), name: "trip-settings-premium",
                                              widths: [PanelSize.inspector, 375])
    }

    @Test func tripSettingsElectric() async throws {
        try await CostsSnapshot.assertMatches(costsSettingsPage(CostsSettingsSample.electric().settings()), name: "trip-settings-electric")
    }

    @Test func tripSettingsPlugInHybrid() async throws {
        try await CostsSnapshot.assertMatches(costsSettingsPage(CostsSettingsSample.plugInHybrid().settings()), name: "trip-settings-phev")
    }

    /// The price, the Custom figure and the budget refused, each with the model's sentence in its own row; the warning colour in both looks.
    @Test func tripSettingsRefused() async throws {
        let model = CostsSettingsSample.premium().settings()
        let page = costsSettingsPage(model, refused: .refusing(in: model))
        try await CostsSnapshot.assertMatches(page, name: "trip-settings-refused", variants: [.light, .dark])
    }

    /// Days cut to 1: the sentence saying what moves, under Days.
    @Test func tripSettingsShorter() async throws {
        let model = CostsSettingsSample.montanaLoop().settings()
        model.setDayCount(1)
        try await CostsSnapshot.assertMatches(costsSettingsPage(model), name: "trip-settings-shorter")
    }

    /// The Vehicle row's level: the Garage's rows with the trip's vehicle checked, each with its Edit Vehicle button, Add Vehicle under them.
    @Test func tripSettingsVehicles() async throws {
        let v = CostsSettingsSample.twoVehicles().settings().values
        let chooser = VehicleChooser(rows: v.vehicleRows, chosen: v.vehicleID, onChoose: { _ in }, onAddVehicle: {}, onEditVehicle: { _ in })
        try await CostsSnapshot.assertMatches(costsWholeForm(chooser), name: "trip-settings-vehicles")
    }

    /// The Start place row's level: None first, the trip's places and the saved places, Great Falls checked, then Current Location and
    /// Search….
    @Test func tripSettingsStartPlaces() async throws {
        let v = CostsSettingsSample.montanaLoop().settings().values
        let chooser = StartPlaceChooser(places: v.startPlaces, chosen: v.startPlaceID, onChoose: { _ in }, useCurrentLocation: { nil },
                                        searchStartPlace: { nil })
        try await CostsSnapshot.assertMatches(costsWholeForm(chooser), name: "trip-settings-start-places")
    }

    /// "Different start on a day", pushed: Day 1 "Trip default" with its switch off, Day 2 its own 7:00 AM with its switch on.
    @Test func tripSettingsDayStarts() async throws {
        try await CostsSnapshot.assertMatches(costsWholeForm(DayStartsPage(model: CostsSettingsSample.premium().settings())),
                                              name: "trip-settings-day-starts")
    }

    /// The standalone chooser (Summary's Vehicle row, the Costs bar's Choose Vehicle): two vehicles, the trip's marked, and an empty Garage.
    @Test func tripVehicleChooser() async throws {
        let sample = CostsSettingsSample.twoVehicles()
        let chooser = TripVehicleChooser(costs: sample.costs, garage: sample.garage(), makePicker: { nil }, makeForm: { _ in nil })
        try await CostsSnapshot.assertMatches(costsWholeForm(chooser), name: "trip-vehicle-chooser")
        let empty = CostsSettingsSample.noVehicle()
        try await CostsSnapshot.assertMatches(TripVehicleChooser(costs: empty.costs, garage: empty.garage(), makePicker: { nil },
                                                                 makeForm: { _ in nil }),
                                              name: "trip-vehicle-chooser-empty")
    }

    // MARK: A stop's road section (2.4, 2a)

    /// Frame "A road place's card": Libby, a Fuel stop, Price here empty.
    @Test func stopLibby() async throws {
        try await CostsSnapshot.assertMatches(costsStopCard(CostsSettingsSample.montanaLoop().road(.libby)), name: "stop-libby",
                                              variants: [.light, .dark])
    }

    @Test func stopLibbyTyped() async throws {
        try await CostsSnapshot.assertMatches(costsStopCard(CostsSettingsSample.libbyTyped().road(.libby)), name: "stop-libby-typed",
                                              widths: [PanelSize.inspector, 375])
    }

    @Test func stopLibbyRefused() async throws {
        let model = CostsSettingsSample.montanaLoop().road(.libby)
        try await CostsSnapshot.assertMatches(costsStopCard(model, refused: model.setPriceHere("35").message), name: "stop-libby-refused")
    }

    @Test func stopLibbyNoVehicle() async throws {
        try await CostsSnapshot.assertMatches(costsStopCard(CostsSettingsSample.noVehicle().road(.libby)), name: "stop-libby-no-vehicle")
    }

    /// The switch on: the only evidence that it follows the model.
    @Test func stopLibbySkipped() async throws {
        try await CostsSnapshot.assertMatches(costsStopCard(CostsSettingsSample.libbySkipped().road(.libby)), name: "stop-libby-skipped")
    }

    /// A Charge stop on the electric trip, which it refills: Kind reads Charge with its symbol, and there is no Price here,
    /// no Choose Vehicle and no line under Kind.
    @Test func stopLibbyChargeElectric() async throws {
        try await CostsSnapshot.assertMatches(costsStopCard(CostsSettingsSample.electric(libby: .charge).road(.libby)),
                                              name: "stop-libby-charge-electric")
    }

    /// A Charge stop on a trip with no vehicle, which never takes a price: no Price here, and Choose Vehicle alone under Kind.
    @Test func stopLibbyChargeNoVehicle() async throws {
        try await CostsSnapshot.assertMatches(costsStopCard(CostsSettingsSample.noVehicle(libby: .charge).road(.libby)),
                                              name: "stop-libby-charge-no-vehicle")
    }

    /// A Fuel stop on the electric trip, which it does not refill: Kind reads Fuel, no Price here, and under Kind the model's one line
    /// "Does not count as a refill for this trip's vehicle" in secondary text, at 440 and where it may wrap, 375.
    @Test func stopLibbyNotARefill() async throws {
        try await CostsSnapshot.assertMatches(costsStopCard(CostsSettingsSample.electric().road(.libby)), name: "stop-libby-not-a-refill",
                                              widths: [PanelSize.inspector, 375])
    }

    /// Not a Fuel stop: the three distances wrapping whole at 375, Kind and Skip.
    @Test func stopSandpoint() async throws {
        try await CostsSnapshot.assertMatches(costsStopCard(CostsSettingsSample.montanaLoop().road(.sandpoint)), name: "stop-sandpoint",
                                              widths: [375])
    }

    // MARK: The Stay module (2.4, 2b)

    /// Frame "The Stay module": booked, priced evenly, with its link (and Open), notes and Place ID.
    @Test func stayWhitefish() async throws {
        let stay = StayModule(model: CostsSettingsSample.stay(totalCents: 18_900, booked: true).stay(), onMoreFromAppleMaps: {})
        try await CostsSnapshot.assertMatches(stay, name: "stay-whitefish", variants: [.light, .dark])
    }

    @Test func stayOverBudget() async throws {
        let stay = StayModule(model: CostsSettingsSample.stay(totalCents: 21_200, budgetCents: 20_000).stay(), onMoreFromAppleMaps: {})
        try await CostsSnapshot.assertMatches(stay, name: "stay-over-budget")
    }

    /// Three nights from Sat, Jun 12 on the two-day trip: over the budget for the whole stay, and past the trip's end.
    @Test func stayOverBudgetThreeNights() async throws {
        let stay = StayModule(model: CostsSettingsSample.stay(nights: 3, totalCents: 63_600, budgetCents: 20_000).stay(), onMoreFromAppleMaps: {})
        try await CostsSnapshot.assertMatches(stay, name: "stay-over-budget-nights", widths: [PanelSize.inspector, 375])
    }

    @Test func stayUneven() async throws {
        let stay = StayModule(model: CostsSettingsSample.stay(nights: 3, totalCents: 50_000).stay(), onMoreFromAppleMaps: {})
        try await CostsSnapshot.assertMatches(stay, name: "stay-uneven")
    }

    @Test func stayUnpriced() async throws {
        let stay = StayModule(model: CostsSettingsSample.stay(totalCents: nil).stay(), onMoreFromAppleMaps: {})
        try await CostsSnapshot.assertMatches(stay, name: "stay-unpriced")
    }
}
