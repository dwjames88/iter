import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// The lead's finding of 24 Dec, 21:35Z, from the candidate's re-recorded k5 roadday references (Montana day 2 in a 300 pt panel on the Mac, with the larger type):
// in the Day pane's pairs "12:18 PM PDT" broke as "12:18P" over "M PDT", the label "Arrive about" was clipped to "Arrive abo…", "267.8 mi" broke to "267.8" over "mi"
// and "5 h 3 min" to "5 h" over "3 min". The rule (DESIGN 4.6 and the lead's rulings): a pair's label is drawn whole on one line; a value is drawn whole on one line, except that
// a time's zone may drop to a line of its own, never the time's "PM" with it; a caption is never broken inside a word nor between a number and its unit. Where a column cannot
// hold that, the pairs take fewer columns, and where two cannot, they stack. The type is never made smaller.
//
// Each form is laid out at the widths of the Mac's inspector (300 as its narrowest, 340, the 440 it opens at, and 560 as its widest) with Montana day 2's own values, and
// every pair is held to the rule from the frames it reports: the header's pairs, the trip screen's Day pane and Costs bar, and the Day pane as Summary's card draws it.

@MainActor @Suite("Placement: the pairs keep every word whole at the Mac's widths", .serialized) struct PlacementPairsWholeTests {
    /// The widths the lead's table names (24 Dec, 23:23Z): the Day pane's reference (286), the narrowest panel (300), 340, the two phones (375, 402), the Costs tests' inspector
    /// pane (416), the inspector's ideal (440) and its widest (560).
    private static let widths: [CGFloat] = [286, 300, 340, 375, 402, 416, 440, 560]
    private let us = TimelineLines.us

    /// A trailing zone: an all-capitals token of two to five letters (not AM or PM) after a time. This is the test's own reading of the rule, not the kit's.
    private static func zoneSplit(_ text: String) -> (head: String, zone: String?) {
        guard let space = text.lastIndex(of: " ") else { return (text, nil) }
        let tail = String(text[text.index(after: space)...]), head = String(text[..<space])
        let letters = tail.count >= 2 && tail.count <= 5 && tail.allSatisfy { $0.isASCII && $0.isUppercase }
        guard letters, tail != "AM", tail != "PM", head.contains(":") else { return (text, nil) }
        return (head, tail)
    }

    private var cache: [String: CGSize] = [:]
    private mutating func natural(_ text: String, _ font: Font, key: String) async throws -> CGSize {
        if let hit = cache[key + text] { return hit }
        let p = try await CostsSnapshot.frames(Text(text).font(font).fixedSize().iterProbe("w"), width: 4_000, height: 200)
        let size = try #require(p.frame("w")).size
        cache[key + text] = size
        return size
    }

    private struct PairSet {
        var name: String
        var prefix: String
        var facts: [FactPairs.Fact]
    }

    /// Holds every pair of `form` to the rule, from the frames in `p`. Returns how many columns the pairs drew (distinct leading edges of the values).
    @discardableResult
    private mutating func check(_ p: LayoutProbe, _ form: PairSet, width: CGFloat, content: CGFloat? = nil) async throws -> Int {
        let value = IterFont.value.monospacedDigit(), label = IterFont.label, caption = IterFont.footnote
        let oneLine = try await natural("0", value, key: "v").height
        var edges: Set<CGFloat> = []
        for fact in form.facts {
            let tag = "\(form.name) at \(Int(width)) pt, \(fact.label)"
            guard let l = p.frame("\(form.prefix)pair.\(fact.id).label"), let v = p.frame("\(form.prefix)pair.\(fact.id).value") else {
                Issue.record("\(tag): the pair reports no frame (\(p.names(withPrefix: form.prefix + "pair.").prefix(4)))")
                continue
            }
            edges.insert(v.minX.rounded())
            let wholeLabel = try await natural(fact.label, label, key: "l").width
            #expect(l.width >= wholeLabel - 0.5, "\(tag): the label \"\(fact.label)\" is cut: \(l.width) pt of \(wholeLabel)")
            let (head, zone) = Self.zoneSplit(fact.value)
            let wholeHead = try await natural(head, value, key: "v").width
            #expect(v.width >= wholeHead - 0.5, "\(tag): \"\(fact.value)\" is broken inside a word: the value is \(v.width) pt wide and needs \(wholeHead)")
            let lines = Int((v.height / oneLine).rounded())
            #expect(lines == 1 || (zone != nil && lines == 2), "\(tag): \"\(fact.value)\" takes \(lines) lines (only a zone may drop to its own)")
            if let text = fact.caption, !fact.captionIsAction, let c = p.frame("\(form.prefix)pairCaption.\(fact.id)") {
                // The widest run of the caption between plain spaces, a number and its unit being one run ("1 unpriced").
                let joined = text.replacingOccurrences(of: #"(\d) (?=\p{L})"#, with: "$1\u{00A0}", options: .regularExpression)
                var widest: CGFloat = 0
                for atom in joined.split(separator: " ").map(String.init) { widest = max(widest, try await natural(atom, caption, key: "c").width) }
                #expect(c.width >= widest - 0.5, "\(tag): the caption \"\(text)\" is broken inside a word: \(c.width) pt of \(widest)")
            }
        }
        // A caption never parts a number from its unit: its words, a number joined to its unit, laid out at the column's width are as wide and as high as the drawn line. (Where the
        // width the pairs are given is known, and there is more than one column.)
        if let content, edges.count >= 2 {
            let column = (content - 8 * CGFloat(edges.count - 1)) / CGFloat(edges.count)
            for fact in form.facts {
                guard let text = fact.caption, !fact.captionIsAction, let drawn = p.frame("\(form.prefix)pairCaption.\(fact.id)") else { continue }
                let joined = text.replacingOccurrences(of: #"(\d) (?=\p{L})"#, with: "$1\u{00A0}", options: .regularExpression)
                let oracle = try await CostsSnapshot.frames(Text(joined).font(caption).fixedSize(horizontal: false, vertical: true).iterProbe("o").frame(width: column, alignment: .topLeading),
                                                            width: column + 40, height: 200)
                let o = try #require(oracle.frame("o"))
                #expect(abs(o.width - drawn.width) < 0.75 && abs(o.height - drawn.height) < 0.75,
                        "\(form.name) at \(Int(width)) pt, \(fact.label): \"\(text)\" is drawn \(drawn.size) where its words, a number joined to its unit, take \(o.size) in a column of \(column) pt")
            }
        }
        return edges.count
    }

    private func montana() async throws -> (models: PanelModels, id: UUID, build: BuildModel, costs: TripCostsModel, forms: [PairSet]) {
        let (models, id, build, costs) = try await TimelineLive.montanaSeeded(day: 1)
        let header = try #require(build.header), costsHeader = try #require(costs.header), bar = try #require(costs.bar)
        let day = try #require(TripView.dayPane(day: 1, build: build, costs: costs, deviceZone: PanelFixture.denver, today: models.library.today, locale: us)).values(locale: us)
        let forms = [
            PairSet(name: "the header", prefix: "header.",
                 facts: TripView.headerFacts(header, costsHeader: costsHeader, isLoadingDrives: false, today: models.library.today, locale: us, opensSummary: true)),
            PairSet(name: "the Day pane", prefix: "day.", facts: day.facts),
            PairSet(name: "the Costs bar", prefix: "", facts: [bar.fuel, bar.lodging, bar.total].map(CostsFormat.fact)),
        ]
        return (models, id, build, costs, forms)
    }

    /// Montana day 2 on the trip screen: the header, the Costs bar and the Day pane, as the Mac's inspector lays them out.
    @Test func theTripScreensPairsKeepTheirWordsWhole() async throws {
        var me = self
        let m = try await montana()
        var columns: [String: [CGFloat: Int]] = [:]
        for width in Self.widths {
            let p = try await TripScreenFrames.probe(models: m.models, m.id, width: width)
            for form in m.forms {
                columns[form.name, default: [:]][width] = try await me.check(p, form, width: width, content: width - 2 * PanelMetrics.margin)
            }
        }
        // Where the four columns do fit (both phones, the inspector's own 440 and its widest 560), the Day pane keeps them: the rule takes columns away only where a word would break.
        let day = try #require(columns["the Day pane"])
        for width in [CGFloat(375), 402, 416, 440, 560] { #expect(day[width] == 4, "the Day pane is four columns at \(Int(width)) pt; got \(day[width] ?? 0)") }
        for width in [CGFloat(286), 300] { #expect((day[width] ?? 4) < 4, "at \(Int(width)) pt four columns cannot hold \"12:18 PM\" whole; got \(day[width] ?? 0) columns") }
    }

    /// The Day pane as Summary's card draws it: inside a button, at the width of a card in a sheet of the same size.
    @Test func summarysDayCardKeepsItsWordsWhole() async throws {
        var me = self
        let m = try await montana()
        let schedule = try #require(m.build.dayFacts.first { $0.dayIndex == 1 })
        for width in Self.widths {
            let pane = DayPane(schedule, m.costs.days[1], deviceZone: PanelFixture.denver, today: m.models.library.today, onSelectDay: {})
            let p = try await CostsSnapshot.frames(pane.environment(\.locale, us).padding(.horizontal, 16), width: width)
            try await me.check(p, PairSet(name: "Summary's day card", prefix: "", facts: pane.values(locale: us).facts), width: width)
        }
    }

    /// The Costs bar of a trip with no vehicle and an unpriced stay, as the candidate's `k5-trip-roadday-costs` shows it: Fuel's caption is the Choose Vehicle button and
    /// Lodging's reads "1 night · 1 unpriced", which broke as "1 night · 1" over "unpriced" at 300 pt.
    @Test func theBarWithNoVehicleKeepsItsWordsWhole() async throws {
        var me = self
        let sample = CostsPreviewValues.noVehicle
        let bar = try #require(sample.bar)
        let facts = [bar.fuel, bar.lodging, bar.total].map(CostsFormat.fact)
        for width in Self.widths {
            let p = try await CostsSnapshot.frames(sample.costsBar().environment(\.locale, us).padding(.horizontal, 16), width: width)
            try await me.check(p, PairSet(name: "the no-vehicle bar", prefix: "", facts: facts), width: width, content: width - 32)
        }
    }

    /// The kit's own samples (the facts of the Costs references' `captioned`, plain spaces as the kit writes them), tappable and not: the Costs bar, with no vehicle and nothing
    /// priced, with a leg unpriced, and the Day pane, each in a pairs row of its own at every width. At 375, 402 and 440 the time itself split as "12:18" over "PM PDT".
    @Test func theKitsOwnSamplesKeepTheirWordsWhole() async throws {
        var me = self
        typealias Fact = FactPairs.Fact
        let sets: [(name: String, columns: Int, facts: [Fact], action: Bool)] = [
            ("Costs bar", 3, [Fact("Fuel", "$48.64", caption: "15.7 gal"), Fact("Lodging", "$189.00", caption: "1 night"), Fact("Total", "$237.64")], false),
            ("no vehicle, nothing priced", 3, [Fact("Fuel", "–", caption: "Choose Vehicle", captionIsAction: true), Fact("Lodging", "–", caption: "2 nights · 2 unpriced"), Fact("Total", "–")], true),
            ("a leg with no price", 3, [Fact("Fuel", "–", caption: "15.7 gal · 4 of 5 legs priced"), Fact("Lodging", "$189.00", caption: "1 night"), Fact("Total", "–")], false),
            ("Day pane", 4, [Fact("Leave", "8:00 AM"), Fact("Arrive about", "12:18 PM PDT"), Fact("Driving", "5 h 3 min"), Fact("Distance", "267.8 mi"),
                             Fact("Stops", "3", caption: "1 skipped"), Fact("Fuel", "$26.02", caption: "8.4 gal"), Fact("Lodging", "–"), Fact("Day total", "$26.02")], false),
        ]
        for tappable in [false, true] {
            for set in sets {
                for width in Self.widths {
                    let tap: ((String) -> Void)? = tappable ? { _ in } : nil
                    let view = FactPairs(set.facts, columns: set.columns, onCaption: set.action ? { _ in } : nil, onTap: tap).padding(.horizontal, 16)
                    let p = try await CostsSnapshot.frames(view.environment(\.locale, us), width: width)
                    try await me.check(p, PairSet(name: "the kit's \(set.name)\(tappable ? " (tappable)" : "")", prefix: "", facts: set.facts), width: width, content: width - 32)
                }
            }
        }
    }
}
