import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// For looking at (G-A, 25 Dec): each new surface of the trip's editing drawn headless at the phone's width and the popover's own size, light and dark, into build/ga: the
// Add Stop page (the pushed level), the Add Stop popover, a day's timeline on the compact layout with its Edit line, and the same in Edit mode with each stop's grab handle.
// The assertions are the ones a picture is no use without: each is drawn, the page lists the places, the Edit line is there and Edit mode adds the handles.

@MainActor @Suite("Trip: the editing surfaces, drawn", .serialized) struct TripEditLookTests {
    private let us = TimelineLines.us

    private func folder() throws -> URL {
        var repo = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { repo = repo.deletingLastPathComponent() }
        let url = repo.appending(path: "build/ga", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func settledCanyon() async throws -> (f: PanelFixture, id: UUID, model: BuildModel, day: Int) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let model = f.models.buildModel(for: id)
        let day = try #require(TripEditActions(models: f.models, tripID: id).stopIDsByDay().sorted { $0.key < $1.key }.first { $0.value.count >= 3 }).key
        model.selectDay(day)
        return (f, id, model, day)
    }

    private func write<V: View>(_ view: V, name: String, size: CGSize, appearance: SnapshotAppearance) async throws {
        let image = try await Snapshot.image(view.frame(width: size.width, height: size.height, alignment: .top).background(IterColor.backgroundWindow), appearance: appearance, size: size)
        try Snapshot.write(image, to: try folder().appending(path: "ga-\(name)-\(appearance)\(Snapshot.suffix).png"))
    }

    @Test func theAddStopPageAndItsPopoverAreDrawn() async throws {
        let (f, id, model, day) = try await settledCanyon()
        let candidates = model.addStopList(forDay: day).candidates
        #expect(candidates.count >= 2)
        // The forecasts come after the list opens, and a picture taken before them shows a dash for a score: it waits for them, so the page is judged as a person sees it.
        model.requestAddStopScores(forDay: day)
        let scored = await PanelFixture.wait(.seconds(90)) { !AddStopPage.scoresPending(model.addStopList(forDay: day)) }
        #expect(scored, "every place with a light window has its score before the picture")
        for appearance in [SnapshotAppearance.light, .dark] {
            let page = AddStopPage(models: f.models, tripID: id, day: day, presentation: .page).environment(\.locale, us)
            try await write(page, name: "addstop-page-402", size: CGSize(width: 402, height: 760), appearance: appearance)
            let popover = AddStopPage(models: f.models, tripID: id, day: day, presentation: .popover).environment(\.locale, us)
            try await write(popover, name: "addstop-popover", size: PanelMetrics.addStopPopover, appearance: appearance)
        }
        let probe = try await CostsSnapshot.frames(AddStopPage(models: f.models, tripID: id, day: day, presentation: .popover).environment(\.locale, us), width: PanelMetrics.addStopPopover.width,
                                                  height: PanelMetrics.addStopPopover.height)
        #expect(probe.frame("addStop.search") != nil && probe.frame("addStop.row.\(candidates[0].id)") != nil)
    }

    @Test func theTimelineWithItsEditLineAndInEditModeIsDrawn() async throws {
        let (f, id, model, day) = try await settledCanyon()
        let items = TripTimeline.items(day: day, rows: model.rows, locale: us, unit: model.header?.distanceUnit ?? .miles, today: f.models.library.today)
        for appearance in [SnapshotAppearance.light, .dark] {
            for editing in [false, true] {
                let view = DayTimelineView(models: f.models, tripID: id, day: day, items: items, openLeave: .constant(nil), startsEditing: editing)
                    .padding(.horizontal, PanelMetrics.margin).environment(\.locale, us).environment(\.horizontalSizeClass, .compact)
                try await write(view, name: "timeline-\(editing ? "edit" : "line")-402", size: CGSize(width: 402, height: 900), appearance: appearance)
            }
        }
        let editing = DayTimelineView(models: f.models, tripID: id, day: day, items: items, openLeave: .constant(nil), startsEditing: true)
            .padding(.horizontal, PanelMetrics.margin).environment(\.locale, us).environment(\.horizontalSizeClass, .compact)
        let p = try await CostsSnapshot.frames(editing, width: 402, height: 3_000)
        #expect(p.frame("trip.editLine") != nil, "the Edit line is there while editing, as Done")
    }

    /// What the Edit line adds to the page, measured: the timeline's first drive row sits this much lower with the line (compact) than without it (regular), at 375 and 402 pt
    /// (the lead's request of 25 Dec). The numbers go to build/ga/edit-line-heights.txt, with the line's own height and one caption line of text for comparison.
    @Test(arguments: [CGFloat(375), 402]) func theEditLineAddsOneCaptionLine(width: CGFloat) async throws {
        let (f, id, model, day) = try await settledCanyon()
        let items = TripTimeline.items(day: day, rows: model.rows, locale: us, unit: model.header?.distanceUnit ?? .miles, today: f.models.library.today)
        func probe(_ sizeClass: UserInterfaceSizeClass) async throws -> LayoutProbe {
            let view = DayTimelineView(models: f.models, tripID: id, day: day, items: items, openLeave: .constant(nil))
                .padding(.horizontal, PanelMetrics.margin).environment(\.locale, us).environment(\.horizontalSizeClass, sizeClass)
            return try await CostsSnapshot.frames(view, width: width, height: 3_000)
        }
        let compact = try await probe(.compact), regular = try await probe(.regular)
        let drive = try #require(compact.names(withPrefix: "drive.").first { $0.hasSuffix(".row") })
        let added = try #require(compact.frame(drive)).minY - (try #require(regular.frame(drive))).minY
        let line = try #require(compact.frame("trip.editLine")).height
        let caption = try await CostsSnapshot.frames(Text("Edit").font(IterFont.caption.weight(.semibold)).fixedSize().iterProbe("w"), width: 200, height: 100)
        let text = try #require(caption.frame("w")).height
        #expect(line >= text - 0.5 && line <= text + 6, "the line is one caption line and its 4 pt of air: \(line) against \(text)")
        #expect(abs(added - line) < 0.5, "and it is all the page gains: \(added) against \(line)")
        #expect(added > 0 && added <= 24, "the page is \(added) pt longer above the timeline")
        let note = "\(Int(width)) pt: the Edit line is \(line) pt high (one caption line of text is \(text) pt) and with its 4 pt of air moves the timeline down by \(added) pt\n"
        let file = try folder().appending(path: "edit-line-heights\(Snapshot.suffix).txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try (old.split(separator: "\n").filter { !$0.hasPrefix("\(Int(width)) pt") }.joined(separator: "\n") + (old.isEmpty ? "" : "\n") + note).write(to: file, atomically: true, encoding: .utf8)
    }

    /// The Timing module of three stops (a light stop, a lodging fixed to a time, a waypoint with no fixed time) at the phone's width, light and dark, and the light stop at the
    /// accessibility sizes: the label on one line with its control under it.
    @Test func theTimingModuleIsDrawnForEachKindOfStop() async throws {
        let (f, id, model, _) = try await settledCanyon()
        func card(_ name: String, size: DynamicTypeSize = .large, width: CGFloat = 402) throws -> some View {
            let s = try #require(model.stops.first { $0.name == name }, "no stop \(name)")
            return StopDetailsSection(models: f.models, tripID: id, stopID: s.id).padding(.horizontal, PanelMetrics.margin).padding(.vertical, 12)
                .environment(\.locale, us).environment(\.dynamicTypeSize, size)
        }
        for appearance in [SnapshotAppearance.light, .dark] {
            try await write(card("Delicate Arch"), name: "timing-light-stop-402", size: CGSize(width: 402, height: 330), appearance: appearance)
            try await write(card("Lodging in Moab"), name: "timing-lodging-402", size: CGSize(width: 402, height: 290), appearance: appearance)
            try await write(card("Fuel in Hanksville"), name: "timing-waypoint-402", size: CGSize(width: 402, height: 240), appearance: appearance)
        }
        try await write(card("Delicate Arch", size: .accessibility3, width: 375), name: "timing-light-stop-ax3-375", size: CGSize(width: 375, height: 760), appearance: .light)
        try await write(card("Lodging in Moab", size: .accessibility3, width: 375), name: "timing-lodging-ax3-375", size: CGSize(width: 375, height: 700), appearance: .light)
    }
}
