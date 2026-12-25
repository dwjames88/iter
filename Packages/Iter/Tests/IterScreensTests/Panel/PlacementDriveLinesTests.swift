import Foundation
import SwiftUI
import Testing
import IterCosts
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// TC8 item 3: a drive's lines are a row of their own after the drive row (DESIGN 4.4, R19-11): the leg's fuel first, then "Enters PDT (−1 h)". The zone
// line is the timeline's (TripTimeline composes it); the fuel lines are the cost model's, drawn by `DriveFuelLines`. The leg's spoken sentence carries
// neither, so a drive is never read twice (a screen passes `fuel:` to the sentence OR draws the lines, never both).

@MainActor @Suite("Placement: a drive's lines (item 3)", .serialized) struct PlacementDriveLinesTests {
    private let us = TimelineLines.us

    /// The probe names of the zone lines on screen, by drive index.
    private func zoneLines(_ p: LayoutProbe) -> [String] { p.names(withPrefix: "drive.").filter { $0.hasSuffix(".zone") } }

    @Test func montanasDriveIntoSandpointCarriesItsZoneLineAndNoOtherDriveDoes() async throws {
        // No vehicle: no fuel lines (DESIGN 4.4), but the clock the drive enters is a fact of the drive: "with or without a vehicle".
        let f = try PanelFixture()
        let opened = try #require(await TimelineLive.montana(f, day: 1))
        let p = try await TripScreenFrames.probe(f, opened.id, width: 402)
        #expect(zoneLines(p) == ["drive.3.zone"], "the fourth drive of the trip, Libby to Sandpoint: \(p.frames.keys.sorted())")
        #expect(p.frame("drive.lines") == nil, "no vehicle, no fuel lines")
        let row = try #require(p.frame("drive.3.row")), lines = try #require(p.frame("drive.3.linesRow")), zone = try #require(p.frame("drive.3.zone"))
        #expect(lines.minY >= row.minY && zone.minY >= row.minY && zone.maxY <= lines.maxY + 0.5, "row \(row), lines \(lines), zone \(zone)")
    }

    @Test func aDriveWithNoLinesHasNoLinesRow() async throws {
        let f = try PanelFixture()
        let opened = try #require(await TimelineLive.montana(f, day: 1))
        let p = try await TripScreenFrames.probe(f, opened.id, width: 402)
        let rows = p.names(withPrefix: "drive.").filter { $0.hasSuffix(".linesRow") }
        #expect(rows == ["drive.3.linesRow"], "\(rows)")
    }

    @Test func withAVehicleTheFuelLinesComeBeforeTheZoneLine() async throws {
        let f = try PanelFixture()
        let store = try #require(f.container.costsStore)
        store.saveVehicle(Vehicle(name: "Camry", kind: .gas, fuelGrade: .regular, combinedMPG: 32), makeDefault: true, actionName: "Add Vehicle", undoManager: nil)
        let opened = try #require(await TimelineLive.montana(f, day: 1))
        let costs = try #require(f.models.costsModel(for: opened.id))
        costs.refresh()
        let p = try await TripScreenFrames.probe(f, opened.id, width: 402)
        let fuel = try #require(p.frame("drive.3.fuel"), "\(p.frames.keys.sorted())"), zone = try #require(p.frame("drive.3.zone"))
        #expect(fuel.maxY <= zone.minY + 0.5, "the fuel lines, then the zone line: fuel \(fuel), zone \(zone)")
        // Every drive of the day has its fuel lines (a vehicle, no price: "3.3 gal · no price" with Add Price), the same row holds the zone line for one.
        let fuels = p.names(withPrefix: "drive.").filter { $0.hasSuffix(".fuel") }
        #expect(fuels == ["drive.2.fuel", "drive.3.fuel", "drive.4.fuel"], "\(fuels)")
        #expect(zoneLines(p) == ["drive.3.zone"])
    }

    @Test func canyonThursdayHasNoLinesRowAndItsDrivesReadAsAcceptance10() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        build.selectDay(2)
        let p = try await TripScreenFrames.probe(f, id, width: 402)
        #expect(p.names(withPrefix: "drive.").filter { $0.hasSuffix(".linesRow") }.isEmpty, "no vehicle and no clock change: no lines row: \(p.frames.keys.sorted())")
        let text = TimelineLines.lines(TripTimeline.items(day: 2, rows: build.rows, locale: us))
        #expect(text.contains("38 min · 27.8 mi · Estimated") && text.contains("57 min · 41.0 mi · Estimated"), "\(text)")
    }

    @Test func theLegsSentenceNeverCarriesTheFuel() async throws {
        // The screen draws the lines, so the spoken sentence of the leave and its drive has no fuel in it (the lines are read as their own elements).
        let f = try PanelFixture()
        let store = try #require(f.container.costsStore)
        store.saveVehicle(Vehicle(name: "Camry", kind: .gas, fuelGrade: .regular, combinedMPG: 32), makeDefault: true, actionName: "Add Vehicle", undoManager: nil)
        let opened = try #require(await TimelineLive.montana(f, day: 1))
        for item in TripTimeline.items(day: 1, rows: opened.model.rows, locale: us) {
            guard case .leave(let leave) = item.kind else { continue }
            let spoken = TimelineLines.plain(leave.spoken).lowercased()
            #expect(!spoken.contains("gallon") && !spoken.contains("fuel") && !spoken.contains("$"), "\(leave.spoken)")
        }
    }

    @Test func everyDriveRowsIndexIsItsPlaceInTheCostModelsFuelValues() async throws {
        let f = try PanelFixture()
        let opened = try #require(await TimelineLive.montana(f, day: 1))
        let costs = try #require(f.models.costsModel(for: opened.id))
        let indexes = (0..<2).flatMap { TripTimeline.items(day: $0, rows: opened.model.rows, locale: us) }.compactMap { item -> Int? in
            if case .drive(let d) = item.kind { d.index } else { nil }
        }
        #expect(indexes.sorted() == Array(costs.driveFuel.indices), "every drive once: \(indexes) against \(costs.driveFuel.count) fuel values")
    }
}
