import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterStore
@testable import IterFeatures

// RP21, DESIGN 6.1 and R14-8 (wave 2R, B2 item 7): every drive carries its distance in tenths of the region's unit, rounded once by the cost
// core's own arithmetic, a day's is the sum of its drives' and the trip's the sum of the days'. They exist with or without a costs store.

private let sampleNow = ISO8601DateFormatter().date(from: "2026-12-08T01:20:00Z")!

@MainActor
private func sampleModel(attach: Bool) throws -> BuildModel {
    var options = LaunchOptions()
    options.fixedLocation = Coordinate(latitude: 38.5733, longitude: -109.5498)
    options.seedTrip = true
    let container = try AppContainer.sample(options: options, now: { sampleNow }, seed: true)
    let trip = try #require(container.library.trips.values().first { $0.name == SampleLibrary.tripName })
    let model = container.makeBuildModel(tripID: trip.id, distanceUnit: .miles)
    if attach { model.attachCosts(store: InMemoryCostsStore(now: { sampleNow })) }
    return model
}

@MainActor
@Suite("Build: distances in tenths") struct BuildDistanceTenthsTests {
    @Test(arguments: [false, true]) func canyonCountryIs432Point7MilesWithOrWithoutACostsStore(attach: Bool) throws {
        let model = try sampleModel(attach: attach)
        defer { model.close() }
        // SAMPLE-DATA section 4: 5.1 + 96.6 + 136.5 + 16.3 + 27.8 + 41.0 + 91.5 + 17.9; Tue 5.1, Wed 249.4, Thu 68.8, Fri 109.4.
        #expect(model.rows.compactMap(\.drive).map(\.distanceTenths) == [51, 966, 1_365, 163, 278, 410, 915, 179])
        #expect(model.dayHeaders().map(\.distanceTenths) == [51, 2_494, 688, 1_094])
        #expect(model.header?.distanceTenths == 4_327 && model.header?.distanceUnit == .miles)
        // Thursday's drives, 27.8 and 41.0 mi.
        #expect(model.drive(into: "Mesa Arch")?.distanceTenths == 278 && model.drive(into: "Delicate Arch")?.distanceTenths == 410)
        #expect(BuildRow.distanceTenths(of: model.rows) == 4_327)
    }

    @Test func montanaIs501Point2MilesAndDayTwoIs267Point8() async throws {
        let m = try MontanaTrip()
        let model = m.model()
        #expect(await m.load(model))
        #expect(model.rows.compactMap(\.drive).map(\.distanceTenths) == [1_750, 584, 896, 1_053, 729])
        #expect(model.dayHeaders().map(\.distanceTenths) == [2_334, 2_678])
        #expect(model.header?.distanceTenths == 5_012)
        #expect(model.header?.distanceTenths == model.dayHeaders().reduce(0) { $0 + ($1.distanceTenths ?? 0) })
        // The drive into Sandpoint, 105.3 mi; the last day's drives add up to 267.8.
        #expect(model.drive(into: "Sandpoint")?.distanceTenths == 1_053)
    }

    @Test func aKilometerRegionGetsTenthsOfKilometersFromTheSameLegs() async throws {
        let m = try MontanaTrip()
        let model = m.model(unit: .kilometers)
        #expect(await m.load(model))
        // The metres of the fixture to tenths of a kilometre, rounded half up once each.
        #expect(model.rows.compactMap(\.drive).map(\.distanceTenths) == [2_816, 940, 1_442, 1_695, 1_173])
        #expect(model.dayHeaders().map(\.distanceTenths) == [3_756, 4_310] && model.header?.distanceTenths == 8_066)
        #expect(model.header?.distanceUnit == .kilometers)
    }

    @Test func aDriveStillLoadingCarriesItsEstimatesDistance() throws {
        // Never opened: every drive is the scheduler's straight-line estimate, which has metres like any other.
        let m = try MontanaTrip()
        let model = m.model()
        let tenths = model.rows.compactMap(\.drive).map(\.distanceTenths)
        #expect(tenths.count == 5 && tenths.allSatisfy { ($0 ?? 0) > 0 })
        #expect(model.header?.distanceTenths == tenths.compactMap { $0 }.reduce(0, +))
    }
}
