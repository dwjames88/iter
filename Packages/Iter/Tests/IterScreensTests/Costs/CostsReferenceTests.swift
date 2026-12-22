import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

// The Costs references are drawn on the Mac only, until the iOS ones are recorded: the iOS run of this target would otherwise look for
// `…-ios.png` files nobody has recorded. The suite's trait reads this, so every extension of the suite is gated with it.
#if os(macOS)
let costsReferencesDrawn = true
#else
let costsReferencesDrawn = false
#endif

/// The Costs references, drawn on the Mac and compared with `Design/snapshots/redesign/costs/` (see `CostsSnapshot`): 440 pt, the
/// inspector, and 402 and 375 only where wrapping or dropping columns can show there (the captioned pairs, By Leg); the dark ones at 440. Recording is `ITER_COSTS_SNAPSHOT_RECORD=1` with this suite's filter
/// and nothing wider. These are the kit's: `FactPairs` with captions and taps, `StatTable`, `InlineValueField`. The later views add
/// theirs from their own files (`extension CostsReferenceTests { … }`); the suite is declared here, once.
/// A host that owns the focus the field is given, as the Costs bar's view owns Your price's.
private struct FocusedFromOutside: View {
    @FocusState private var focused: Bool
    var value: PriceFieldValue

    var body: some View {
        InlineValueField(value, onCommit: { _ in }, onUseAverages: {}, focus: $focused).frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
@Suite(.serialized, .enabled(if: costsReferencesDrawn, "The Costs references are Mac-only until the iOS ones are recorded"))
struct CostsReferenceTests {
    private typealias Fact = FactPairs.Fact

    private func heading(_ text: String) -> some View {
        Text(text).font(IterFont.footnote).foregroundStyle(IterText.secondary)
    }

    // MARK: FactPairs with captions and taps

    /// DESIGN 2.5 in the kit's own words: the Costs bar's three pairs with captions, with no vehicle (Choose Vehicle is the caption of Fuel,
    /// a button) and with a leg unpriced, and the Day pane's two rows of four. Built here by hand; the real mapping is the Costs bar's. Each row is
    /// one real sample's figures: Montana; Canyon Country with no vehicle; Montana with its last leg unpriced (its drives routed, so its
    /// Total "–" carries no "drives estimated"); Montana's day 2.
    private func captioned(tappable: Bool = false) -> some View {
        let tap: ((String) -> Void)? = tappable ? { _ in } : nil
        let none = Fact(CostsWords.fuel, "–", caption: CostsWords.chooseVehicle, captionIsAction: true)
        return VStack(alignment: .leading, spacing: IterSpace.lg) {
            heading("Costs bar")
            FactPairs([Fact(CostsWords.fuel, "$48.64", caption: "15.7 gal"), Fact(CostsWords.lodging, "$189.00", caption: "1 night"),
                       Fact(CostsWords.total, "$237.64")], columns: 3, onTap: tap)
            heading("No vehicle, nothing priced")
            FactPairs([none, Fact(CostsWords.lodging, "–", caption: "2 nights · 2 unpriced"), Fact(CostsWords.total, "–")],
                      columns: 3, onCaption: { _ in }, onTap: tap)
            heading("A leg with no price")
            FactPairs([Fact(CostsWords.fuel, "–", caption: "15.7 gal · 4 of 5 legs priced"), Fact(CostsWords.lodging, "$189.00", caption: "1 night"),
                       Fact(CostsWords.total, "–")], columns: 3, onTap: tap)
            heading("Day pane")
            FactPairs([Fact(CostsWords.leave, "8:00 AM"), Fact(CostsWords.arriveAbout, "12:18 PM PDT"), Fact(CostsWords.driving, "5 h 3 min"),
                       Fact(CostsWords.distance, "267.8 mi"), Fact(CostsWords.stops, "3", caption: "1 skipped"), Fact(CostsWords.fuel, "$26.02", caption: "8.4 gal"),
                       Fact(CostsWords.lodging, "–"), Fact(CostsWords.dayTotal, "$26.02")], columns: 4, onTap: tap)
        }
    }

    @Test func kitFactPairsCaptioned() async throws {
        try await CostsSnapshot.assertMatches(captioned(), name: "kit-fact-pairs-captioned", widths: CostsSnapshot.widths)
        try await CostsSnapshot.assertMatches(captioned(), name: "kit-fact-pairs-captioned", variants: [.dark])
    }

    /// From `accessibility1` the pairs stack as rows: the caption under its value, the button under it. The Mac does not scale text, but
    /// the layout reads the size from the environment, so it can be drawn here.
    @Test func kitFactPairsCaptionedStacked() async throws {
        try await CostsSnapshot.assertMatches(captioned().environment(\.dynamicTypeSize, .accessibility1), name: "kit-fact-pairs-captioned-stacked")
    }

    /// The tappable form (the Costs bar's pairs push Summary). At rest it must look exactly like the plain one; the pressed look is the
    /// system's plain button, which a render does not show.
    @Test func kitFactPairsTappable() async throws {
        try await CostsSnapshot.assertMatches(captioned(tappable: true), name: "kit-fact-pairs-tappable")
    }

    /// The same, drawn as if every pair had keyboard focus: the kit's ring (3 pt, 2 pt clear of the pair), not clipped by the host.
    @Test func kitFactPairsTappableFocused() async throws {
        try await CostsSnapshot.assertMatches(captioned(tappable: true).environment(\.iterShowsFocusRing, true), name: "kit-fact-pairs-tappable-focused")
    }

    /// DESIGN 2.3's trip header: Days opens Summary, Dates, Driving and Distance do not. One row holding both kinds, on ONE sample whose
    /// figures agree with each other: Montana (SAMPLE-DATA 6), its dates and days from the sample, its driving and distance from the
    /// trip-cost model on it, "Jun 12 – 13 · 2 · 10 h 17 min · 501.2 mi".
    private func header(tappable: Bool) -> some View {
        let tap: ((String) -> Void)? = tappable ? { _ in } : nil
        let montana = CostsPreviewValues.montana, locale = CostsPreviewValues.locale, totals = montana.summary!.totals
        let dates = TimeText.dateRange(from: montana.schedule.first!.date, to: montana.schedule.last!.date, today: montana.today, locale: locale)
        return FactPairs([Fact("Dates", dates, isTappable: false), Fact("Days", montana.days.count.formatted(.number.locale(locale))),
                          Fact(CostsWords.driving, totals.driving, isTappable: false), Fact(CostsWords.distance, totals.distance, isTappable: false)],
                         columns: 4, onTap: tap)
    }

    /// A row of tappable and plain pairs: every label on one line and every value on one line, tappable or not.
    @Test func kitFactPairsMixed() async throws {
        try await CostsSnapshot.assertMatches(header(tappable: true), name: "kit-fact-pairs-mixed")
    }

    /// On the Mac, where a plain pair is already 28 high. (On iOS a tappable pair is 44 where a plain one is 37, and from `accessibility1` a
    /// tappable row is a target where a plain one is a line: by design, and not rendered here.)
    @Test func aTappablePairLooksAtRestLikeAPlainOne() async throws {
        try await CostsSnapshot.assertIdentical(captioned(), captioned(tappable: true))
        try await CostsSnapshot.assertIdentical(header(tappable: false), header(tappable: true))
    }

    // MARK: StatTable

    private var daysTotals: StatTable { StatTable(columns: StatTableSamples.daysColumns, rows: [], totals: StatTableSamples.daysTotals) }
    private var byLeg: StatTable {
        StatTable(columns: StatTableSamples.byLegColumns, rows: StatTableSamples.byLeg, totals: StatTableSamples.byLegTotals)
    }

    @Test func statTableTotals() async throws {
        try await CostsSnapshot.assertMatches(daysTotals, name: "stat-table-totals")
    }

    /// Where the Mac's small figures start to run out of room: Driving gone at 260 pt, Lodging too at 200. One table to an image: a 0.5 pt rule
    /// at a half-point offset can vanish in the offscreen render (1x backing), and a second table below the first lands on one.
    @Test func statTableTotalsNarrow() async throws {
        try await CostsSnapshot.assertMatches(daysTotals.frame(width: 260, alignment: .leading), name: "stat-table-totals-at-260")
        try await CostsSnapshot.assertMatches(daysTotals.frame(width: 200, alignment: .leading), name: "stat-table-totals-at-200")
    }

    @Test func statTableByLeg() async throws {
        try await CostsSnapshot.assertMatches(byLeg, name: "stat-table-by-leg", widths: CostsSnapshot.widths)
        try await CostsSnapshot.assertMatches(byLeg, name: "stat-table-by-leg", variants: [.dark])
    }

    /// From `accessibility1` each row stacks as pairs, the unpriced leg's "–" and "no price" among them.
    @Test func statTableByLegStacked() async throws {
        try await CostsSnapshot.assertMatches(byLeg.environment(\.dynamicTypeSize, .accessibility1), name: "stat-table-by-leg-stacked")
    }

    /// Rows that can be tapped are 44 [28] high with the name level with its figures (no DESIGN screen taps one yet).
    @Test func statTableByLegTappable() async throws {
        let rows = StatTableSamples.byLeg.map { StatRow(cells: $0.cells, caption: $0.caption, onTap: {}) }
        let table = StatTable(columns: StatTableSamples.byLegColumns, rows: rows, totals: StatTableSamples.byLegTotals)
        try await CostsSnapshot.assertMatches(table, name: "stat-table-by-leg-tappable")
    }

    // MARK: InlineValueField

    private func field(_ value: PriceFieldValue, averages: Bool = false, error: String? = nil, suggestion: Bool = false) -> some View {
        let noop: () -> Void = {}
        return InlineValueField(value, onCommit: { _ in }, onUseAverages: averages ? noop : nil, errorMessage: error, onUseSuggestion: suggestion ? noop : nil)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @Test func inlineFieldEmpty() async throws {
        try await CostsSnapshot.assertMatches(field(InlineValueFieldSamples.empty), name: "inline-field-empty")
        try await CostsSnapshot.assertMatches(field(InlineValueFieldSamples.empty), name: "inline-field-empty", variants: [.dark])
    }

    @Test func inlineFieldTyped() async throws {
        try await CostsSnapshot.assertMatches(field(InlineValueFieldSamples.typed, averages: true), name: "inline-field-typed")
        try await CostsSnapshot.assertMatches(field(InlineValueFieldSamples.typed, averages: true), name: "inline-field-typed", variants: [.dark])
    }

    /// What the image shows: the STORED price ("$3.199", entered Jun 11) kept on show after a refused entry, under the model's sentence;
    /// DESIGN 4.6 leaves the old value after a refusal and the field drops the refused text.
    @Test func inlineFieldInvalid() async throws {
        let invalid = field(InlineValueFieldSamples.typed, averages: true, error: InlineValueFieldSamples.refused)
        try await CostsSnapshot.assertMatches(invalid, name: "inline-field-invalid")
        try await CostsSnapshot.assertMatches(invalid, name: "inline-field-invalid", variants: [.dark])
    }

    /// Where the row is too narrow for Use Averages beside the field: under it, at the field's leading edge. (On the Mac 375 pt is wide enough
    /// for both, so the narrow row is made here.)
    @Test func inlineFieldUnder() async throws {
        try await CostsSnapshot.assertMatches(field(InlineValueFieldSamples.typed, averages: true).frame(width: 240, alignment: .leading), name: "inline-field-under")
    }

    /// The kit's focus ring, drawn as if the field had focus (a render cannot focus anything).
    @Test func inlineFieldFocused() async throws {
        try await CostsSnapshot.assertMatches(field(InlineValueFieldSamples.empty).environment(\.iterShowsFocusRing, true), name: "inline-field-focused")
    }

    /// The suggestion offered when no average serves, and the grade note.
    @Test func inlineFieldNotes() async throws {
        let notes = VStack(alignment: .leading, spacing: IterSpace.lg) {
            field(InlineValueFieldSamples.suggested, suggestion: true)
            field(InlineValueFieldSamples.otherGrade, averages: true)
        }
        try await CostsSnapshot.assertMatches(notes, name: "inline-field-notes")
    }

    /// The highest price the field takes, "$20.000", and a plug-in hybrid's electricity price: the box neither clips nor changes width.
    @Test func inlineFieldWidest() async throws {
        let widest = VStack(alignment: .leading, spacing: IterSpace.lg) {
            field(InlineValueFieldSamples.widest, averages: true)
            field(InlineValueFieldSamples.electricity)
        }
        try await CostsSnapshot.assertMatches(widest, name: "inline-field-widest")
    }

    /// A field given the caller's focus looks at rest exactly like one with its own. (A render cannot focus anything: that setting the binding
    /// focuses the field and selects its text is a hand check.)
    @Test func aFieldGivenTheCallersFocusLooksAtRestLikeItsOwn() async throws {
        try await CostsSnapshot.assertIdentical(field(InlineValueFieldSamples.typed, averages: true), FocusedFromOutside(value: InlineValueFieldSamples.typed))
    }

    /// Increase Contrast: the system's higher-contrast value of the hairline token.
    @Test func inlineFieldIncreasedContrast() async throws {
        try await CostsSnapshot.assertMatches(field(InlineValueFieldSamples.typed, averages: true).environment(\.iterContrastOverride, .increased),
                                              name: "inline-field-contrast")
    }

    /// Where Summary hosts it: on a module, whose own fill is close to the field's.
    @Test func inlineFieldInACard() async throws {
        let card = IterUI.ModuleCard {
            VStack(alignment: .leading, spacing: IterSpace.md) {
                field(InlineValueFieldSamples.empty)
                field(InlineValueFieldSamples.typed, averages: true)
            }
        }
        try await CostsSnapshot.assertMatches(card, name: "inline-field-in-card")
        try await CostsSnapshot.assertMatches(card, name: "inline-field-in-card", variants: [.dark])
    }
}
