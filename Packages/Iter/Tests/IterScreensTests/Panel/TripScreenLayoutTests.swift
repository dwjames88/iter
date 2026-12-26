import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// The trip screen's header pairs, measured: the frames its parts report (`iterProbe`) when `TripView` itself is laid out at a width. What is
// asserted is what was built, in points, not a picture: a value is on one line when its frame is one line high, the pairs are on four equal columns
// when four distinct left edges are a column and a gap apart.

/// What the trip screen's layout tests lay out: `TripView` itself, `width` wide, and the frames its parts report.
@MainActor enum TripScreenFrames {
    /// `startTrip`: a host that hosts Go is supplying Start Trip's action (no window does today), so the header draws the button where its day rule offers it.
    static func probe(_ f: PanelFixture, _ trip: UUID, width: CGFloat, startTrip: Bool = false) async throws -> LayoutProbe {
        let noop: @MainActor () -> Void = {}
        let action: (@MainActor () -> Void)? = startTrip ? noop : nil
        return try await CostsSnapshot.frames(TripView(models: f.models, tripID: trip).environment(\.locale, TimelineLines.us).environment(\.panelStartTrip, action), width: width, height: 3_000)
    }

    /// The same, for a window's models that are not the fixture's own (a live container's).
    static func probe(models: PanelModels, _ trip: UUID, width: CGFloat) async throws -> LayoutProbe {
        try await CostsSnapshot.frames(TripView(models: models, tripID: trip).environment(\.locale, TimelineLines.us), width: width, height: 3_000)
    }

    /// Canyon Country, settled: its rows, drives and forecasts in.
    static func canyon(_ f: PanelFixture) async throws -> UUID {
        #expect(await f.settleTrip())
        return try #require(f.canyonCountry).id
    }
}

@MainActor @Suite("Trip screen: the header's pairs, measured", .serialized) struct TripHeaderPairsTests {
    /// The fixtures' trips have a cost model, so the second pair is Days.
    private let labels = ["Dates", "Days", "Driving", "Distance"]
    /// The Mac's inspector (300 and 440), the two phones, and the width of a wide sheet.
    private let widths: [CGFloat] = [300, 375, 402, 440]

    private func probe(_ f: PanelFixture, _ trip: UUID, width: CGFloat) async throws -> LayoutProbe { try await TripScreenFrames.probe(f, trip, width: width) }
    private func canyon(_ f: PanelFixture) async throws -> UUID { try await TripScreenFrames.canyon(f) }

    // MARK: The header's four pairs (DESIGN 546)

    /// For a trip at a width: no value wraps, shortens or shrinks; the four sit in one row of four equal columns when each value (and label) fits a
    /// column of that width on one line, else in two rows of two.
    private func checkHeader(_ f: PanelFixture, trip: UUID, name: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        // Natural sizes: the same header laid out wide enough for every value to sit on one line in one row.
        let wide = try await probe(f, trip, width: 2_400)
        let valueFrames = try labels.map { try #require(wide.frame("header.pair.\($0).value"), "no value for \($0) at 2400", sourceLocation: sourceLocation) }
        let labelFrames = try labels.map { try #require(wide.frame("header.pair.\($0).label"), sourceLocation: sourceLocation) }
        let natural = (valueFrames + labelFrames).map(\.width).max() ?? 0
        let oneLine = valueFrames.map(\.height).min() ?? 0
        #expect(oneLine > 0 && Set(valueFrames.map { $0.minY.rounded() }).count == 1, "\(name): at 2400 the four values are not one row", sourceLocation: sourceLocation)

        for width in widths {
            let content = width - PanelMetrics.margin * 2
            let needed = natural * 4 + 8 * 3
            // Within a point of the edge the two ways of measuring can disagree: no claim there.
            guard abs(content - needed) > 1 else { continue }
            let p = try await probe(f, trip, width: width)
            let values = try labels.map { try #require(p.frame("header.pair.\($0).value"), "\(name) at \(width): no value for \($0)", sourceLocation: sourceLocation) }
            let wrapped = zip(labels, values).filter { $0.1.height > oneLine * 1.5 }.map(\.0)
            #expect(wrapped.isEmpty, "\(name) at \(width): \(wrapped) wrap onto more than one line", sourceLocation: sourceLocation)
            let columns = Set(values.map { $0.minX.rounded() }).sorted(), rows = Set(values.map { $0.minY.rounded() })
            if content >= needed {
                #expect(rows.count == 1 && columns.count == 4, "\(name) at \(width): every value fits a quarter of \(content) pt, so the pairs are one row; got \(columns.count) columns in \(rows.count) rows", sourceLocation: sourceLocation)
                let pitch = (content - 24) / 4 + 8
                #expect(zip(columns, columns.dropFirst()).allSatisfy { abs(($1 - $0) - pitch) < 1 }, "\(name) at \(width): the columns are not equal (\(columns), a column and a gap is \(pitch))", sourceLocation: sourceLocation)
            } else {
                #expect(rows.count == 2 && columns.count == 2, "\(name) at \(width): a value does not fit a quarter of \(content) pt, so two rows of two; got \(columns.count) columns in \(rows.count) rows", sourceLocation: sourceLocation)
                let pitch = (content - 8) / 2 + 8
                #expect(zip(columns, columns.dropFirst()).allSatisfy { abs(($1 - $0) - pitch) < 1 }, "\(name) at \(width): the two columns are not equal (\(columns), a column and a gap is \(pitch))", sourceLocation: sourceLocation)
            }
        }
    }

    @Test func montanasPairsNeverWrapAValue() async throws {
        let f = try PanelFixture()
        let opened = try #require(await TimelineLive.montana(f))
        try await checkHeader(f, trip: opened.id, name: "Montana")
        // "Jun 12 – 13, 2027" does not fit a quarter of a phone's or the inspector's width: two rows of two there, at the two narrowest widths for sure.
        let narrow = try await probe(f, opened.id, width: 300)
        let dates = try #require(narrow.frame("header.pair.Dates.value")), driving = try #require(narrow.frame("header.pair.Driving.value"))
        #expect(dates.minX == driving.minX && dates.minY < driving.minY, "Dates and Driving share a column, Driving a row below Dates: \(dates) \(driving)")
        let phone = try await probe(f, opened.id, width: 375)
        let phoneDates = try #require(phone.frame("header.pair.Dates.value")), phoneDays = try #require(phone.frame("header.pair.Days.value"))
        #expect(phoneDates.minY == phoneDays.minY && phoneDates.minX < phoneDays.minX, "Dates and Days share the first row at 375: \(phoneDates) \(phoneDays)")
    }

    @Test func canyonCountrysPairsStayOneRowWhereTheyFit() async throws {
        let f = try PanelFixture()
        try await checkHeader(f, trip: try await canyon(f), name: "Canyon Country")
    }
}
