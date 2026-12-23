import Foundation
import SwiftUI
import Testing
import IterCosts
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// DESIGN 2.5 acceptance 11, through the app's own seed: `-IterSeedTrip montana` in a sample, in-memory container writes the trip and the fixture's costs (the Camry as the
// default vehicle, the lodge's night, Kootenai Falls' Skip) and the sample router answers its five drives. The trip screen is laid out over it; the costs the model reads
// are the fixture's, and what the screen hands the views is what these tests read.

@MainActor @Suite("Placement: Montana through the container's seed (acceptance 11)", .serialized) struct PlacementMontanaTests {
    private let us = TimelineLines.us

    /// Text as it reads: the clock and the units are joined by no-break spaces.
    private func plain(_ text: String?) -> String? { text.map(TimelineLines.plain) }

    private func montana(day: Int = 1) async throws -> (models: PanelModels, id: UUID, build: BuildModel, costs: TripCostsModel) {
        let container = try AppContainer.live(
            options: LaunchOptions(arguments: ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "montana", "-IterLocation", "47.50024,-111.30081",
                                               "-IterNow", "2027-06-12T07:30:00-06:00"]),
            bundleID: "com.dwjames.iter.render", environment: [:])
        guard case .seeded(let id, let withCosts) = MontanaSample.seedIfRequested(container), withCosts else {
            Issue.record("the Montana seed did not write the trip and its costs")
            throw CancellationError()
        }
        let models = PanelModels(container: container, navigator: AppNavigator(), deviceZone: PanelFixture.denver)
        let build = models.buildModel(for: id)
        build.selectDay(day)
        build.open()
        var turns = 0
        while (build.rows.isEmpty || build.isLoadingDrives) && turns < 400_000 { await Task.yield(); turns += 1 }
        #expect(!build.rows.isEmpty && !build.isLoadingDrives, "the five drives are answered")
        let costs = try #require(models.costsModel(for: id))
        return (models, id, build, costs)
    }

    @Test func theHeaderAndBarReadAsAcceptance11() async throws {
        let (models, id, build, costs) = try await montana()
        let header = try #require(build.header), costsHeader = try #require(costs.header)
        let facts = TripView.headerFacts(header, costsHeader: costsHeader, isLoadingDrives: false, today: models.library.today, locale: us, opensSummary: false)
        #expect(facts.map(\.label) == ["Dates", "Days", "Driving", "Distance"], "\(facts)")
        #expect(plain(facts[1].value) == "2 · 1 night" && plain(facts[2].value) == "10 h 17 min" && plain(facts[3].value) == "501.2 mi", "\(facts)")
        let bar = try #require(costs.bar)
        #expect(plain(bar.fuel.value) == "$48.64" && plain(bar.fuel.caption) == "15.7 gal", "\(bar.fuel)")
        #expect(plain(bar.lodging.value) == "$189.00" && plain(bar.lodging.caption) == "1 night", "\(bar.lodging)")
        #expect(plain(bar.total.value) == "$237.64" && bar.total.caption == nil, "\(bar.total)")
        let gas = try #require(bar.gasLine, "the gas price line names its one source")
        #expect("\(gas)".contains("EIA Rocky Mountain average, week of Jun 7"), "\(gas)")
        let p = try await TripScreenFrames.probe(models: models, id, width: 402)
        #expect(p.frame("trip.costsBar") != nil && p.frame("header.pair.Days.value") != nil, "\(p.frames.keys.sorted())")
    }

    @Test func sundaysPaneCarriesItsFuelAndTheDriveIntoSandpointItsLines() async throws {
        let (models, id, build, costs) = try await montana()
        let v = try #require(TripView.dayPane(day: 1, build: build, costs: costs, deviceZone: PanelFixture.denver, today: models.library.today, locale: us)).values(locale: us)
        func fact(_ label: String) -> FactPairs.Fact? { v.facts.first { $0.label == label } }
        #expect(plain(fact("Fuel")?.value) == "$26.02" && plain(fact("Fuel")?.caption) == "8.4 gal", "\(v.facts)")
        #expect(plain(fact("Lodging")?.value) == "–" && plain(fact("Day total")?.value) == "$26.02", "\(v.facts)")
        #expect(plain(fact("Arrive about")?.value) == "12:18 PM PDT" && plain(fact("Leave")?.value) == "8:00 AM", "\(v.facts)")
        // The drive into Sandpoint: its fuel line, then the clock it enters.
        let sandpoint = costs.driveFuel[3]
        #expect(plain(sandpoint.fuelLine) == "3.3 gal · $10.22 at $3.098", "\(sandpoint)")
        let items = TripTimeline.items(day: 1, rows: build.rows, locale: us)
        let drive = try #require(items.compactMap { item -> TimelineItem.Drive? in if case .drive(let d) = item.kind, d.index == 3 { d } else { nil } }.first)
        #expect(drive.lines.map(TimelineLines.plain) == ["Enters PDT (\u{2212}1 h)"])
        let p = try await TripScreenFrames.probe(models: models, id, width: 402)
        let fuel = try #require(p.frame("drive.3.fuel")), zone = try #require(p.frame("drive.3.zone"))
        #expect(fuel.maxY <= zone.minY + 0.5, "the fuel line over the zone line: \(fuel) \(zone)")
    }

    @Test func theSameTripWithNoVehicleKeepsTheZoneLineAndLosesTheFuelLine() async throws {
        let (models, id, _, costs) = try await montana()
        let store = try #require(models.container.costsStore)
        for vehicle in store.vehicles { store.deleteVehicle(id: vehicle.vehicle.id, actionName: "Delete Vehicle", undoManager: nil) }
        costs.refresh()
        let p = try await TripScreenFrames.probe(models: models, id, width: 402)
        #expect(p.frame("drive.3.zone") != nil, "with or without a vehicle: \(p.frames.keys.sorted())")
        #expect(p.names(withPrefix: "drive.").filter { $0.hasSuffix(".fuel") }.isEmpty && p.frame("drive.lines") == nil, "no vehicle, no fuel lines")
    }
}
