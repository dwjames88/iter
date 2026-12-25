import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

#if os(macOS)
// For looking at, with the Mac's window shot not possible (the screen is locked): the trip and a lodge's stop card as the Mac inspector draws them, offscreen, at the
// inspector's ideal 440 and widest 560 pt, light and dark: the Mac type scale, the system's accent, the opaque ground and boxes, the selected day without its outline, and
// the stop card's Remove from Trip. Not the window: no toolbar, no sidebar, no map behind it. The pictures go to build/fix-blue/mac-offscreen.

@MainActor @Suite("Placement: the Mac inspector, drawn offscreen", .serialized) struct PlacementMacInspectorLookTests {
    private let us = TimelineLines.us

    /// The inspector's surface: the shared place the Mac's host reads (`panelInspectorSurface`), around the page being drawn.
    private func inspector<V: View>(_ content: V) -> some View { content.environment(\.locale, us).panelInspectorSurface() }

    private func folder() throws -> URL {
        var repo = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { repo = repo.deletingLastPathComponent() }
        let url = repo.appending(path: "build/fix-blue/mac-offscreen", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test(arguments: [CGFloat(300), 440, 560]) func theTripAndTheStopCardAtTheInspectorsWidths(width: CGFloat) async throws {
        let out = try folder()
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let lodge = try #require(m.build.stops.first { $0.name == "Lodge at Whitefish Lake" })
        m.models.openStop(trip: m.id, stop: lodge.id)
        for appearance in [SnapshotAppearance.light, .dark] {
            let trip = inspector(TripView(models: m.models, tripID: m.id)).frame(width: width, alignment: .topLeading).fixedSize(horizontal: false, vertical: true)
            let tripProbe = try await CostsSnapshot.frames(trip, width: width, height: 3_200)
            #expect(tripProbe.frame("header.startTrip") == nil, "the Mac inspector draws no Start Trip")
            let tripHeight = min(max(tripProbe.frames.values.map(\.maxY).max() ?? 1_600, 900), 3_000)
            let image = try await Snapshot.image(trip.frame(width: width, height: tripHeight, alignment: .topLeading), appearance: appearance, size: CGSize(width: width, height: tripHeight))
            try Snapshot.write(image, to: out.appending(path: "trip-day2-\(appearance)-\(Int(width)).png"))

            let card = inspector(PlaceCardView(models: m.models, detent: .large, stop: PlaceCardStop(trip: m.id, stop: lodge.id))).frame(width: width, alignment: .topLeading)
            let cardProbe = try await CostsSnapshot.frames(card, width: width, height: 6_000)
            let remove = try #require(cardProbe.frame("card.removeFromTrip"), "\(cardProbe.frames.keys.sorted())")
            let cardHeight = min(remove.maxY + 60, 5_800)
            let cardImage = try await Snapshot.image(card.frame(width: width, height: cardHeight, alignment: .topLeading), appearance: appearance, size: CGSize(width: width, height: cardHeight))
            try Snapshot.write(cardImage, to: out.appending(path: "stop-lodge-\(appearance)-\(Int(width)).png"))
        }
    }

    /// Montana's second day, the Day pane alone, at the narrowest width a panel is drawn at (300) and the inspector's own (440), as the pictures the pairs' rule is judged by.
    @Test(arguments: [CGFloat(300), 440]) func theDayPaneAtTheInspectorsWidths(width: CGFloat) async throws {
        let out = try folder()
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let pane = try #require(TripView.dayPane(day: 1, build: m.build, costs: m.costs, deviceZone: PanelFixture.denver, today: m.models.library.today, locale: us))
        for appearance in [SnapshotAppearance.light, .dark] {
            let drawn = inspector(pane).padding(.horizontal, PanelMetrics.margin).frame(width: width, alignment: .topLeading)
            let probe = try await CostsSnapshot.frames(drawn, width: width, height: 1_500)
            let height = ((probe.frames.values.map(\.maxY).max() ?? 400) + 16).rounded(.up)
            let image = try await Snapshot.image(drawn.fixedSize(horizontal: false, vertical: true).frame(width: width, height: height, alignment: .topLeading), appearance: appearance,
                                                 size: CGSize(width: width, height: height))
            try Snapshot.write(image, to: out.appending(path: "daypane-montana-\(appearance)-\(Int(width)).png"))
        }
    }

    /// The Costs bar with no vehicle and an unpriced stay, at 300 and 440 pt.
    @Test(arguments: [CGFloat(300), 440]) func theNoVehicleBarAtTheInspectorsWidths(width: CGFloat) async throws {
        let out = try folder()
        for appearance in [SnapshotAppearance.light, .dark] {
            let drawn = inspector(CostsPreviewValues.noVehicle.costsBar()).padding(.horizontal, PanelMetrics.margin).frame(width: width, alignment: .topLeading)
            let probe = try await CostsSnapshot.frames(drawn, width: width, height: 800)
            let height = ((probe.frames.values.map(\.maxY).max() ?? 300) + 16).rounded(.up)
            let image = try await Snapshot.image(drawn.fixedSize(horizontal: false, vertical: true).frame(width: width, height: height, alignment: .topLeading), appearance: appearance,
                                                 size: CGSize(width: width, height: height))
            try Snapshot.write(image, to: out.appending(path: "bar-novehicle-\(appearance)-\(Int(width)).png"))
        }
    }
}
#endif
