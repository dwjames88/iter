import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// For looking at, as the lead's ruling of 11:15Z, 24 Dec asks: the Day pane with a zone under a time ("8:47 PM" over "MST"), at 375 and 402 pt, drawn the way the trip
// screen draws it (no Button around it) and the way Summary's day card draws it (a plain Button around it). The pictures go to build/tc8 for opening; the test asserts
// only that the zone does sit under the time at that width and that the second row starts a gap below it, so a picture is never of a pane that has nothing to show.

@MainActor @Suite("Placement: the Day pane with a zone under a time, drawn", .serialized) struct PlacementDayPaneLookTests {
    private let us = TimelineLines.us
    private let pacific = TimeZone(identifier: "America/Los_Angeles")!

    private func pane(opens: Bool) async throws -> DayPane {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        let costs = try #require(f.models.costsModel(for: id))
        let schedule = try #require(build.dayFacts.first { $0.dayIndex == 0 })
        return DayPane(schedule, costs.days[0], deviceZone: pacific, today: f.models.library.today, onSelectDay: opens ? {} : nil)
    }

    @Test func drawBothFormsAt375And402() async throws {
        var repo = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { repo = repo.deletingLastPathComponent() }
        let folder = repo.appending(path: "build/tc8", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (form, opens) in [("trip", false), ("summary", true)] {
            for width in [375, 402] {
                let drawn = try await pane(opens: opens).environment(\.locale, us).padding(.horizontal, 16)
                let probe = try await CostsSnapshot.frames(drawn, width: CGFloat(width))
                let leave = try #require(probe.frame("pair.Leave.value")), driving = try #require(probe.frame("pair.Driving.value"))
                let stops = try #require(probe.frame("pair.Stops.label"))
                #expect(leave.height > driving.height * 1.4, "\(form) at \(width) pt: the zone is not under the time (Leave \(leave.height) high, Driving \(driving.height))")
                #expect(stops.minY - leave.maxY >= 7.5, "\(form) at \(width) pt: the second row starts \(stops.minY - leave.maxY) pt under the first row's two-line value")
                let arrive = probe.names(withPrefix: "pair.Arrive").first { $0.hasSuffix(".label") }
                let columns = (["pair.Leave.label"] + [arrive].compactMap { $0 } + ["pair.Driving.label", "pair.Distance.label"]).compactMap { probe.frame($0)?.minX }
                let below = ["Stops", "Fuel", "Lodging", "Day total"].compactMap { probe.frame("pair.\($0).label")?.minX }
                #expect(columns.count == 4 && below.count == 4 && zip(columns, below).allSatisfy { abs($0 - $1) < 0.5 }, "\(form) at \(width) pt: the two rows' columns do not line up: \(columns) over \(below)")
                let image = try await Snapshot.image(drawn.frame(width: CGFloat(width), alignment: .topLeading), appearance: .light, size: CGSize(width: CGFloat(width), height: 460))
                try Snapshot.write(image, to: folder.appending(path: "daypane-zone-\(form)-\(width)\(Snapshot.suffix).png"))
            }
        }
    }
}
