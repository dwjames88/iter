import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// The lead's follow-on of 24 Dec, 23:50Z: the pairs rule (FactPairs takes fewer columns, or stacks, where a word would break) was made for the Mac's larger type; the iPhone's type did not
// change, so the right result there is that NOTHING moved: every row draws as many columns as it was asked for at 375 and 402 pt, with the phone's own fonts and 16 pt margins. A row
// that takes fewer columns or stacks on the phone where it did not before fails here, and the line it prints says which. (It runs on the Mac too, with the Mac's fonts, as a reading.)

@MainActor @Suite("Placement: the pairs on the phone keep the columns they were asked for", .serialized) struct PlacementPairsPhoneTests {
    private static let widths: [CGFloat] = [375, 402]
    private let us = TimelineLines.us

    /// How many columns a pairs row drew: the labels level with the first label's top (one where the pairs are stacked, a row to each).
    private func columns(_ p: LayoutProbe, prefix: String, facts: [FactPairs.Fact]) -> Int {
        let labels = facts.compactMap { p.frame("\(prefix)pair.\($0.id).label") }
        guard let first = labels.first else { return 0 }
        return labels.prefix { abs($0.minY - first.minY) < 0.5 }.count
    }

    private func report(_ name: String, _ width: CGFloat, drawn: Int, asked: Int) {
        print("PAIRS-PHONE \(name) at \(Int(width)) pt: \(drawn) columns drawn, \(asked) asked\(drawn == asked ? "" : "  <== CHANGED")")
    }

    /// Montana day 2 on the trip screen: the Costs bar asks for three columns and the Day pane four; the header takes four or two by its own measure, never the stacked form.
    @Test func theTripScreenOnThePhone() async throws {
        let (models, id, build, costs) = try await TimelineLive.montanaSeeded(day: 1)
        let bar = try #require(costs.bar), header = try #require(build.header), costsHeader = try #require(costs.header)
        let day = try #require(TripView.dayPane(day: 1, build: build, costs: costs, deviceZone: PanelFixture.denver, today: models.library.today, locale: us)).values(locale: us)
        let barFacts = [bar.fuel, bar.lodging, bar.total].map(CostsFormat.fact)
        let headerFacts = TripView.headerFacts(header, costsHeader: costsHeader, isLoadingDrives: false, today: models.library.today, locale: us, opensSummary: true)
        for width in Self.widths {
            let p = try await TripScreenFrames.probe(models: models, id, width: width)
            let b = columns(p, prefix: "", facts: barFacts), d = columns(p, prefix: "day.", facts: day.facts), h = columns(p, prefix: "header.", facts: headerFacts)
            report("the Costs bar", width, drawn: b, asked: 3)
            report("the Day pane", width, drawn: d, asked: 4)
            print("PAIRS-PHONE the header at \(Int(width)) pt: \(h) columns drawn (four, or two by two by the header's own measure)")
            #expect(b == 3, "the Costs bar at \(Int(width)) pt draws \(b) columns where it asks for 3")
            #expect(d == 4, "the Day pane at \(Int(width)) pt draws \(d) columns where it asks for 4")
            #expect(h == 4 || h == 2, "the header at \(Int(width)) pt draws \(h) columns")
        }
    }

    /// Summary's day card, the bar with no vehicle, and the kit's own captioned samples.
    @Test func summarysCardTheBarAndTheKitsSamplesOnThePhone() async throws {
        let (models, _, build, costs) = try await TimelineLive.montanaSeeded(day: 1)
        let schedule = try #require(build.dayFacts.first { $0.dayIndex == 1 })
        let sample = CostsPreviewValues.noVehicle
        let bar = try #require(sample.bar)
        let barFacts = [bar.fuel, bar.lodging, bar.total].map(CostsFormat.fact)
        typealias Fact = FactPairs.Fact
        let kit: [(name: String, columns: Int, facts: [Fact], action: Bool)] = [
            ("the kit's Costs bar", 3, [Fact("Fuel", "$48.64", caption: "15.7 gal"), Fact("Lodging", "$189.00", caption: "1 night"), Fact("Total", "$237.64")], false),
            ("the kit's no-vehicle bar", 3, [Fact("Fuel", "–", caption: "Choose Vehicle", captionIsAction: true), Fact("Lodging", "–", caption: "2 nights · 2 unpriced"), Fact("Total", "–")], true),
            ("the kit's unpriced leg", 3, [Fact("Fuel", "–", caption: "15.7 gal · 4 of 5 legs priced"), Fact("Lodging", "$189.00", caption: "1 night"), Fact("Total", "–")], false),
            ("the kit's Day pane", 4, [Fact("Leave", "8:00 AM"), Fact("Arrive about", "12:18 PM PDT"), Fact("Driving", "5 h 3 min"), Fact("Distance", "267.8 mi"),
                                       Fact("Stops", "3", caption: "1 skipped"), Fact("Fuel", "$26.02", caption: "8.4 gal"), Fact("Lodging", "–"), Fact("Day total", "$26.02")], false),
        ]
        for width in Self.widths {
            let pane = DayPane(schedule, costs.days[1], deviceZone: PanelFixture.denver, today: models.library.today, onSelectDay: {})
            let card = try await CostsSnapshot.frames(pane.environment(\.locale, us).padding(.horizontal, 16), width: width)
            let c = columns(card, prefix: "", facts: pane.values(locale: us).facts)
            report("Summary's day card", width, drawn: c, asked: 4)
            #expect(c == 4, "Summary's day card at \(Int(width)) pt draws \(c) columns where it asks for 4")

            let b = try await CostsSnapshot.frames(sample.costsBar().environment(\.locale, us).padding(.horizontal, 16), width: width)
            let n = columns(b, prefix: "", facts: barFacts)
            report("the bar with no vehicle", width, drawn: n, asked: 3)
            #expect(n == 3, "the bar with no vehicle at \(Int(width)) pt draws \(n) columns where it asks for 3")

            for set in kit {
                for tappable in [false, true] {
                    let tap: ((String) -> Void)? = tappable ? { _ in } : nil
                    let view = FactPairs(set.facts, columns: set.columns, onCaption: set.action ? { _ in } : nil, onTap: tap).padding(.horizontal, 16)
                    let p = try await CostsSnapshot.frames(view.environment(\.locale, us), width: width)
                    let k = columns(p, prefix: "", facts: set.facts)
                    report("\(set.name)\(tappable ? " (tappable)" : "")", width, drawn: k, asked: set.columns)
                    #expect(k == set.columns, "\(set.name)\(tappable ? " (tappable)" : "") at \(Int(width)) pt draws \(k) columns where it asks for \(set.columns)")
                }
            }
        }
    }
}
