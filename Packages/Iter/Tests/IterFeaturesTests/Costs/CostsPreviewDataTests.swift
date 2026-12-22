import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
@testable import IterFeatures

/// The two samples against SAMPLE-DATA sections 4 and 6 and DESIGN's worked examples, through the cost core as TC3a's model will feed it
/// (the trip's costing vehicle, the stays from the store's fields, each leg's state from where it leaves).
@MainActor
@Suite struct CostsPreviewDataTests {
    let montana = CostsPreviewData.montana()
    var lodge: UUID { montana.stopIDs[1] }
    var libby: UUID { montana.stopIDs[2] }

    func costInputs(_ basis: TripCostBasis, seed: CostsSeed, averages: [RegionalAverage] = [], stopPrices: [StopPrice] = [],
                tripPrice: (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date)? = nil, now: Date) throws -> TripCostInputs {
        let fields = seed.trips[basis.trip.id] ?? .empty
        let vehicle = seed.vehicles.first { $0.isDefault }.map { fields.costingVehicle($0.vehicle) }
        let states = try basis.legStarts.map { start in
            try start.flatMap { try StateOutlines.stateCode(latitude: $0.latitude, longitude: $0.longitude) }
        }
        let stays = seed.stops.filter { $0.value.role == .lodging }
        return TripCostInputs(layout: basis.layout, trip: basis.trip, vehicle: vehicle, legStates: states, stopPrices: stopPrices,
                              tripPrice: tripPrice, averages: averages, now: now, nights: stays.compactMapValues { $0.stayNights },
                              cents: stays.compactMapValues { $0.stayTotalCents })
    }

    func montanaInputs(seed: CostsSeed? = nil, stopPrices: [StopPrice] = [],
                       tripPrice: (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date)? = nil) throws -> TripCostInputs {
        try costInputs(montana.basis, seed: seed ?? montana.seed, averages: [montana.seededAverage], stopPrices: stopPrices, tripPrice: tripPrice,
                   now: montana.now)
    }

    @Test func montanaReadsAsSampleDataSix() throws {
        let inputs = try montanaInputs()
        let summary = inputs.summary
        #expect(summary.legs.map { $0.tenthsOfMiles } == [1750, 584, 896, 1053, 729] as [Int?])
        #expect(summary.legs.map { $0.energyTenths } == [55, 18, 28, 33, 23] as [Int?])
        #expect(summary.legs.map { $0.fuelCents } == [1704, 558, 867, 1022, 713] as [Int?])
        #expect(summary.days.map { $0.tenthsOfMiles } == [2334, 2678] as [Int?])
        #expect(summary.days.map { $0.fuelCents } == [2262, 2602] as [Int?])
        #expect(summary.days.map { $0.totalCents } == [21_162, 2602] as [Int?])
        #expect(summary.totals.tenthsOfMiles == 5012)
        #expect(summary.totals.energyTenths == 157)
        #expect(summary.totals.fuelCents == 4864)
        #expect(summary.totals.lodgingCents == 18_900)
        #expect(summary.totals.totalCents == 23_764)
        #expect(inputs.calendarNights == 1)
        #expect(inputs.daysWithoutStay.isEmpty)
        // Every leg on the seeded EIA week, unmarked at the sample's clock.
        #expect(inputs.prices.allSatisfy { $0.source == .regional(montana.seededAverage, isStale: false) })
        #expect(CostsText.money(cents: summary.totals.fuelCents, locale: Locale(identifier: "en_US")) == "$48.64")
    }

    /// The sample Camry is EPA's record 45724 as the vehicle picker would make it ("Camry LE/SE": "Camry" alone is the V6).
    @Test func theSampleCamryIsTheCataloguesRecord() async throws {
        let entries = try await EPACatalog().trims(year: 2023, make: "Toyota", model: "Camry LE/SE")
        let entry = try #require(entries.first(where: { $0.epaID == 45724 }))
        let camry = try #require(montana.seed.vehicles.first?.vehicle)
        #expect(camry == entry.vehicle(id: camry.id))
        #expect(camry.name == "2023 Toyota Camry LE/SE")
    }

    @Test func aTypedPriceAndTheMixedState() throws {
        // His $3.199 for the trip: the sum of the five rounded legs, $50.23, not 15.7 × $3.199 (DESIGN 6.1).
        let typed = try montanaInputs(tripPrice: (milli: 3199, grade: .regular, setAt: montana.typedAt)).summary
        #expect(typed.legs.map { $0.fuelCents } == [1759, 576, 896, 1056, 736] as [Int?])
        #expect(typed.totals.fuelCents == 5023)
        // Frame 20: Libby's $3.199 prices legs 4 and 5; the EIA week the rest.
        let libbyPrice = StopPrice(stopID: libby, name: "Libby", milli: 3199, grade: .regular, setAt: montana.typedAt)
        let mixed = try montanaInputs(stopPrices: [libbyPrice]).summary
        #expect(mixed.days.map { $0.fuelCents } == [2262, 2659] as [Int?])
        #expect(mixed.totals.fuelCents == 4921)
        #expect(mixed.totals.totalCents == 23_821)
    }

    @Test func aStayPastTheTripIsDesignsWorkedExample() throws {
        var seed = montana.seed
        seed.stops[lodge]?.stayNights = 3
        seed.stops[lodge]?.stayTotalCents = 56_700
        let inputs = try montanaInputs(seed: seed)
        #expect(inputs.calendarNights == 2)
        #expect(inputs.summary.totals.lodgingCents == 37_800)
        #expect(inputs.summary.totals.totalCents == 42_664)
        #expect(inputs.summary.days.map { $0.totalCents } == [21_162, 21_502] as [Int?])
        #expect(inputs.outside[lodge]?.nights == 1)
        #expect(inputs.outside[lodge]?.cents == 18_900)
    }

    @Test func montanasStoredFieldsAndScheduleFacts() throws {
        let states = try montana.legStarts.map { try $0.flatMap { try StateOutlines.stateCode(latitude: $0.latitude, longitude: $0.longitude) } }
        #expect(states == ["MT", "MT", "MT", "MT", "ID"] as [String?])
        #expect(TripCostInputs.drives(montana.layout).map { $0.drivenOnDay } == [0, 0, 1, 1, 1] as [Int])
        #expect(montana.stopIDs.map { montana.stopNames[$0] }
                == ["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Sandpoint", "Spokane"] as [String?])
        #expect(montana.stopIDs.map { montana.seed.stops[$0]?.role } == [.sight, .lodging, .fuel, .waypoint, .rest] as [StopRole?])
        #expect(montana.trip.stops.map { $0.kind } == montana.stopIDs.compactMap { montana.seed.stops[$0]?.role?.stopKind })
        #expect(montana.seed.stops[lodge]?.stayConfirmation == "WF-2231")
        #expect(montana.seed.vehicles.count == 1)
        #expect(montana.seed.vehicles.first?.isDefault == true)
        #expect(montana.seed.vehicles.first?.vehicle.epaID == 45724)
        #expect(montana.now == CostsPreviewData.montanaNow)
        #expect(montana.schedule.map { $0.stops } == [2, 3] as [Int])
        #expect(montana.schedule.map { $0.skipped } == [0, 1] as [Int])
        #expect(montana.schedule[1].routeFrom == "Lodge at Whitefish Lake")
        #expect(montana.schedule[1].routeTo == "Spokane")
        #expect(montana.schedule[1].arriveZone?.identifier == "America/Los_Angeles")
        // 8:00 AM MDT to 12:18 PM PDT is 5 h 18 min of clock time: 303 min of driving and Libby's 15 min stop.
        #expect(montana.schedule[1].arrive?.timeIntervalSince(montana.schedule[1].leave ?? .distantPast) == 19_080)
        #expect(montana.driving.perDay.compactMap { $0 }.reduce(0, +) == montana.driving.trip)
        #expect(montana.driving.perLeg.compactMap { $0 }.reduce(0, +) == montana.driving.trip)
    }

    /// Each sample's Driving pairs are the sum of its drive rows as the timeline shows them (DESIGN 6.1; `BuildRowFactory`): a drive
    /// with a leave-by is its clock minutes, one without is its seconds rounded.
    @Test func drivingMinutesAreTheLayoutsDriveRows() {
        for basis in [montana.basis, CostsPreviewData.canyonCountryCosts().basis] {
            let shown = TripCostInputs.drives(basis.layout).map { drive in
                drive.leg.map { leg in
                    drive.leaveBy.map { BuildClock.minutes(from: $0, to: $0.addingTimeInterval(leg.seconds)) } ?? Int((leg.seconds / 60).rounded())
                }
            }
            #expect(shown == basis.driving.perLeg)
            #expect(basis.driving.perDay.compactMap { $0 }.reduce(0, +) == basis.driving.trip)
        }
    }

    @Test func theMoneyBoundIsWhereTheCoreStopsCounting() throws {
        var seed = montana.seed
        seed.stops[lodge]?.stayTotalCents = MoneyInput.parse("10000000000", locale: Locale(identifier: "en_US"))
        #expect(try montanaInputs(seed: seed).summary.totals.lodgingCents == 1_000_000_000_000)
        // One cent more is a stay the core counts as unpriced, which is why the field refuses it.
        seed.stops[lodge]?.stayTotalCents = 1_000_000_000_001
        let over = try montanaInputs(seed: seed).summary.totals
        #expect(over.lodgingCents == 0)
        #expect(over.unpricedNights == 1)
    }

    @Test func canyonCountryIsTheSamplesCostState() throws {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let inputs = try costInputs(canyon.basis, seed: .empty, now: canyon.now)
        let en = Locale(identifier: "en_US")
        #expect(inputs.vehicle == nil)
        #expect(CostsText.daysValue(days: inputs.dayCount, nights: inputs.calendarNights) == "4 · 3 nights")
        #expect(CostsText.lodgingCaption(nights: inputs.nightsWithAStay, unpriced: inputs.summary.totals.unpricedNights) == "2 nights · 2 unpriced")
        #expect(inputs.daysWithoutStay == [2] as [Int])
        #expect(inputs.summary.totals.fuelCents == nil)
        #expect(inputs.summary.days.map { $0.tenthsOfMiles } == [51, 2494, 688, 1094] as [Int?])
        #expect(CostsText.distance(miles: inputs.summary.totals.tenthsOfMiles, kilometers: nil, unit: .miles, locale: en) == "432.7 mi")
        #expect(TripCostInputs.drives(canyon.basis.layout).allSatisfy { $0.leg?.isEstimate == true })
        #expect(canyon.basis.driving.perDay.compactMap { $0 }.reduce(0, +) == canyon.basis.driving.trip)
        #expect(canyon.thursday.routeFrom == "Lodging in Moab")
        #expect(canyon.thursday.routeTo == "Delicate Arch")
        #expect(canyon.thursday.date == LocalDay(year: 2026, month: 12, day: 10))
    }
}
