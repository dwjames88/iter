import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterModel
@testable import IterScreens

#if os(macOS)
/// The Mac's references of the trip, drawn as the content column draws it (DESIGN 1.4, REVIEW-12 section C): a day is `DayPage` and a trip with no days to show is the overview, both at the
/// column's 380 pt, on the column's surface (`panelInspectorSurface`: the window's ground, opaque system fills). They are the scenes of the 300 pt `k5-trip-*` pictures the sidebar column used to hold (the phone's pictures are as they were):
/// `m3-day1-380`, `m3-day4-380`, `m3-empty-380`, `m3-notfound-380`, `m3-drives-loading-380`. The road day's two (`m3-roadday-380`, `m3-roadday-costs-380`) are in `TripTimelineReferenceTests`.
@MainActor @Suite("Column references", .serialized, .timeLimit(.minutes(8))) struct ColumnReferenceTests {
    private let column = CGSize(width: 380, height: 1500)

    private func onTheColumnsSurface(_ view: some View) -> some View { view.panelInspectorSurface() }

    /// Days 1 and 4 of Canyon Country, each as its page.
    @Test func m3TheFirstAndTheLastDay() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry?.id)
        for day in [0, 3] {
            f.models.buildModel(for: id).selectDay(day)
            try await PanelSnapshot.assertMatches(onTheColumnsSurface(DayPage(models: f.models, tripID: id)), name: "m3-day\(day + 1)-380", size: column)
        }
    }

    /// A trip with no stops opens at its overview, which says so and offers Add Stop (a trip with no days has none in the sidebar to choose).
    @Test func m3ATripWithNoStops() async throws {
        let f = try PanelFixture()
        let recon = try #require(f.models.library.trips.first { $0.name == "Moab Recon" }, "no Moab Recon")
        let model = f.models.buildModel(for: recon.id)
        model.open()
        #expect(await PanelFixture.wait { model.header != nil })
        try await PanelSnapshot.assertMatches(onTheColumnsSurface(TripOverviewPage(models: f.models, tripID: recon.id, onSelectDay: { _ in })),
                                              name: "m3-empty-380", size: CGSize(width: 380, height: PanelSize.height(.large, width: 380)))
    }

    /// A trip that is not in the library (deleted while its page was open) says so in words, not with a skeleton that never resolves.
    @Test func m3ATripThatIsNotInTheLibrary() async throws {
        let f = try PanelFixture()
        try await PanelSnapshot.assertMatches(onTheColumnsSurface(TripOverviewPage(models: f.models, tripID: UUID(), onSelectDay: { _ in })),
                                              name: "m3-notfound-380", size: CGSize(width: 380, height: PanelSize.height(.large, width: 380)))
    }

    /// Every drive is being worked out (the router never answers): Leave and Park read "–:––", Drive says so and keeps its height, Walk in and Set up keep their times; the Day pane's
    /// Driving and Distance read "–" (DESIGN 2.5 States).
    @Test func m3WhileEveryDriveIsBeingWorkedOut() async throws {
        let f = try PanelFixture()
        let model = try #require(f.stallDrives())
        model.open()
        #expect(await PanelFixture.wait(.seconds(30)) { !model.rows.isEmpty && model.isLoadingDrives })
        model.selectDay(2)
        let id = try #require(f.canyonCountry?.id)
        try await PanelSnapshot.assertMatches(onTheColumnsSurface(DayPage(models: f.models, tripID: id)), name: "m3-drives-loading-380", size: column)
    }

    /// The overview of a trip with no stops draws the empty state, one with stops does not.
    @Test func theEmptyStateIsOnTheOverviewOfATripWithNoStopsOnly() async throws {
        let f = try PanelFixture()
        let recon = try #require(f.models.library.trips.first { $0.name == "Moab Recon" }, "no Moab Recon")
        let model = f.models.buildModel(for: recon.id)
        model.open()
        #expect(await PanelFixture.wait { model.header != nil })
        let empty = try await CostsSnapshot.frames(TripOverviewPage(models: f.models, tripID: recon.id, onSelectDay: { _ in }), width: 380, height: 900)
        let notice = try #require(empty.frame("trip.empty"), "No stops yet and Add Stop under the trip's name: \(empty.frames.keys.sorted())")
        let name = try #require(empty.frame("overview.name"))
        #expect(notice.minY >= name.maxY, "under the name: \(notice) \(name)")
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry?.id)
        let full = try await CostsSnapshot.frames(TripOverviewPage(models: f.models, tripID: id, onSelectDay: { _ in }), width: 380, height: 900)
        #expect(full.frame("trip.empty") == nil && full.frame("overview.name") != nil)
    }
}
#endif
