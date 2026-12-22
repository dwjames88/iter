import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// What the Costs views draw and do, for each state DESIGN names. These are the kit's: `StatTable`, `InlineValueField` and the captioned,
/// tappable `FactPairs`. The later views add theirs to this suite from their own files (`extension CostsViewTests { … }`); the type is
/// declared here, once.
@MainActor
@Suite struct CostsViewTests {
    private let days = StatTable(columns: StatTableSamples.daysColumns, rows: [], totals: StatTableSamples.daysTotals)

    // MARK: StatTable

    /// DESIGN 4.6: Driving goes first, then Lodging; the name column, Distance, Fuel and Total never go.
    @Test func statTableDropsDrivingThenLodging() {
        let droppable: [Int] = [2, 4]
        #expect(days.droppable == droppable)
        let all: [Int] = [0, 1, 2, 3, 4, 5], noDriving: [Int] = [0, 1, 3, 4, 5], neither: [Int] = [0, 1, 3, 5]
        #expect(days.shown(dropping: 0) == all)
        #expect(days.shown(dropping: 1) == noDriving)
        #expect(days.shown(dropping: 2) == neither)
        #expect(days.shown(dropping: 9) == neither, "nothing else can drop")
    }

    /// A table with no column that can drop keeps them all, and By Leg drops only its Drive column.
    @Test func statTableDropsOnlyWhatIsMarked() {
        let byLeg = StatTable(columns: StatTableSamples.byLegColumns, rows: StatTableSamples.byLeg, totals: StatTableSamples.byLegTotals)
        let all: [Int] = [0, 1, 2, 3], noDrive: [Int] = [0, 1, 3]
        #expect(byLeg.shown(dropping: 0) == all && byLeg.shown(dropping: 1) == noDrive)
        let fixed = StatTable(columns: [StatColumn(title: "A"), StatColumn(title: "B")], rows: [], totals: nil)
        let both: [Int] = [0, 1]
        #expect(fixed.shown(dropping: 3) == both)
    }

    /// A row or a cell missing from the caller's arrays is empty, never a crash.
    @Test func aShortRowReadsAsEmptyCells() {
        let row = StatRow(cells: ["1 · A → B", "10.0 mi"], caption: [nil, nil, nil, "1 gal"])
        #expect(row.cell(1) == "10.0 mi" && row.cell(3) == "")
        #expect(row.captionText(3) == "1 gal" && row.captionText(1) == nil && row.captionText(9) == nil)
        #expect(row.spoken == nil && row.onTap == nil)
    }

    #if os(macOS)
    /// The Mac's 11 pt figures: the six columns of the Days totals need about 300 pt, 230 without Driving, 180 without Lodging too. The
    /// widths below are well clear of each of those, so the test says which form was drawn, not where the edge is.
    @Test func columnsDropAsTheWidthRunsOut() async throws {
        func columns(at width: CGFloat) async throws -> Set<Int> {
            let probe = try await CostsSnapshot.frames(days, width: width)
            return Set((0..<6).filter { probe.frame("stat.t.\($0)") != nil })
        }
        let wide = try await columns(at: 416), narrow = try await columns(at: 260), narrowest = try await columns(at: 200)
        #expect(wide == [0, 1, 2, 3, 4, 5], "at the inspector every column is on show")
        #expect(narrow == [0, 1, 3, 4, 5], "Driving goes first")
        #expect(narrowest == [0, 1, 3, 5], "then Lodging")
    }

    /// The figures sit on one right edge per column, the unpriced leg's dash and the totals row included.
    @Test func figuresShareARightEdge() async throws {
        let table = StatTable(columns: StatTableSamples.byLegColumns, rows: StatTableSamples.byLeg, totals: StatTableSamples.byLegTotals)
        let probe = try await CostsSnapshot.frames(table, width: 416)
        for column in [1, 3] {
            let edges = ((0..<5).map { "stat.\($0).\(column)" } + ["stat.t.\(column)", "stat.h.\(column)"]).compactMap { probe.frame($0)?.maxX }
            #expect(edges.count == 7, "a cell in every row of column \(column)")
            let aligned = edges.allSatisfy { abs($0 - edges[0]) < 0.5 }
            #expect(aligned, "column \(column) right edges \(edges)")
        }
        let first = try #require(probe.frame("stat.0.0")), last = try #require(probe.frame("stat.4.0")), totals = try #require(probe.frame("stat.t.0"))
        #expect(totals.minY > last.maxY && last.minY > first.minY, "rows run down the page, the totals row last")
    }

    /// The hairline above the totals row spans the table in every form, the narrowest included: from the name column's leading edge to the
    /// last figure column's trailing edge.
    @Test func theTotalsRuleSpansTheTableInEveryForm() async throws {
        for width in [416.0, 260.0, 200.0] {
            let probe = try await CostsSnapshot.frames(days, width: width)
            let rule = try #require(probe.frame("stat.rule"), "no rule at \(width)")
            let last = try #require(probe.frame("stat.t.5"))
            #expect(rule.height > 0 && rule.width >= last.maxX - rule.minX - 0.5, "rule \(rule) against the last column \(last) at \(width)")
            #expect(rule.minX < 0.5, "from the leading edge: \(rule)")
        }
    }

    /// DESIGN 4.6: a row that can be tapped is 44 [28] high, and its name sits on the same line as every one of its figures, the two-line
    /// Fuel cell (the figure over "5.5 gal at $3.098") included: the name is not centred in a cell taller than the figure's.
    @Test func aTappableRowIsATargetWithItsNameOnTheLineOfEveryFigure() async throws {
        let rows = StatTableSamples.byLeg.map { StatRow(cells: $0.cells, caption: $0.caption, onTap: {}) }
        let table = StatTable(columns: StatTableSamples.byLegColumns, rows: rows, totals: StatTableSamples.byLegTotals)
        let probe = try await CostsSnapshot.frames(table, width: 416)
        let name = try #require(probe.frame("stat.0.0")), distance = try #require(probe.frame("stat.0.1"))
        #expect(name.height >= IterSize.hitTargetPlatform - 0.5 && distance.height >= IterSize.hitTargetPlatform - 0.5, "name \(name) distance \(distance)")
        let nameText = try #require(probe.frame("stat.0.0.text")), distanceText = try #require(probe.frame("stat.0.1.text"))
        let fuelText = try #require(probe.frame("stat.0.3.text"))
        #expect(abs(nameText.minY - distanceText.minY) < 0.5, "name \(nameText) distance \(distanceText)")
        #expect(abs(nameText.minY - fuelText.minY) < 0.5, "name \(nameText) and the two-line Fuel cell's figure \(fuelText) are on one line")
        let plain = try await CostsSnapshot.frames(StatTable(columns: StatTableSamples.byLegColumns, rows: StatTableSamples.byLeg,
                                                             totals: StatTableSamples.byLegTotals), width: 416)
        let plainName = try #require(plain.frame("stat.0.0"))
        #expect(plainName.height < IterSize.hitTargetPlatform, "a row nobody taps is not stretched: \(plainName)")
    }
    #endif

    // MARK: InlineValueField: the editing rules (`Draft`, which the view calls on every way out of the field)

    /// What is typed is sent once, and only when it differs from what is on show; and after it is taken the field shows the value on show again.
    @Test func typedTextIsSentOnceAndOnlyWhenItDiffers() {
        var draft = InlineValueField.Draft()
        #expect(draft.text(shown: "$3.098") == "$3.098", "nothing typed: the value on show")
        #expect(draft.take(shown: "$3.098") == nil, "tapping in and out sends nothing")
        draft.typed = "3.199"
        #expect(draft.text(shown: "$3.098") == "3.199")
        #expect(draft.take(shown: "$3.098") == "3.199")
        #expect(draft.typed == nil && draft.text(shown: "$3.098") == "$3.098", "taken: the value on show is what the field shows")
        #expect(draft.take(shown: "$3.098") == nil, "once")
        draft.typed = "$3.098"
        #expect(draft.take(shown: "$3.098") == nil, "typing the value that is on show sends nothing")
        var empty = InlineValueField.Draft()
        empty.typed = "3.1"
        #expect(empty.take(shown: "") == "3.1")
    }

    /// DESIGN 4.6: a value the caller refuses keeps the old one on show. Sending takes the text away; the caller's `value.text` is what the
    /// field shows next, so a refusal leaves the old text and an acceptance shows the new one, with no frame of the typed text in between.
    @Test func aRefusedEntryLeavesTheOldValueOnShow() {
        var draft = InlineValueField.Draft()
        draft.typed = "21"
        #expect(draft.take(shown: "$3.098") == "21")
        #expect(draft.text(shown: "$3.098") == "$3.098", "refused: value.text did not change")
        draft.typed = "3.5"
        #expect(draft.take(shown: "$3.098") == "3.5")
        #expect(draft.text(shown: "$3.500") == "$3.500", "accepted: value.text is the new one")
    }

    /// Esc, and a value that arrives from outside while somebody types (Use Averages, a price typed on a stop's card): what was typed is
    /// dropped and nothing is sent when focus then goes. Esc changes nothing but the text, so it cannot be the thing that commits. (That the
    /// view calls `cancel` on Esc and on a changed `value.text` is for a hand check: a unit test cannot press a key in a field.)
    @Test func cancelDropsWhatWasTypedAndSendsNothing() {
        var draft = InlineValueField.Draft()
        draft.typed = "99"
        draft.cancel()
        #expect(draft.text(shown: "$3.098") == "$3.098")
        #expect(draft.take(shown: "$3.098") == nil)
    }

    /// Clearing the text is an entry like any other: the model decides (it will say the price is unreadable), the field does not.
    @Test func clearingTheTextIsSentAsTheEmptyString() {
        var draft = InlineValueField.Draft()
        draft.typed = ""
        #expect(draft.take(shown: "$3.199") == "")
    }

    /// The field keeps its own focus unless it is given one ("Add Price" on a drive row focuses the Costs bar's Your price). A unit test can
    /// prove the default and the call form; that setting the binding focuses the field and selects its text needs a window and a run.
    @Test func theFieldKeepsItsOwnFocusUnlessGivenOne() {
        let own = InlineValueField(InlineValueFieldSamples.empty, onCommit: { _ in })
        #expect(own.focus == nil)
    }

    // MARK: Targets, on every platform

    /// DESIGN 4.6 and A1: every control of the kit is a target of 44 [28], on the Mac now and on the iOS simulator later (no `#if`; the
    /// layout checks below stay the Mac's, because their widths are the Mac's type sizes): a tappable pair, the caption button, the field's
    /// box, Use Averages, the suggestion, and a StatTable row that can be tapped.
    @Test func everyControlOfTheKitIsATarget() async throws {
        let minimum = IterSize.hitTargetPlatform - 0.5
        let facts = [FactPairs.Fact(CostsWords.fuel, "–", caption: CostsWords.chooseVehicle, captionIsAction: true),
                     FactPairs.Fact(CostsWords.lodging, "$189.00"), FactPairs.Fact(CostsWords.total, "$189.00")]
        let pairs = try await CostsSnapshot.frames(FactPairs(facts, columns: 3, onCaption: { _ in }, onTap: { _ in }), width: 416)
        for probe in ["pair.Fuel", "pair.Lodging", "pair.Total", "pair.Fuel.caption"] {
            let frame = try #require(pairs.frame(probe), "\(probe) drawn")
            #expect(frame.height >= minimum, "\(probe) \(frame)")
        }
        let field = try await CostsSnapshot.frames(InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }, onUseAverages: {}), width: 416)
        for probe in ["field.box", "field.useAverages"] {
            let frame = try #require(field.frame(probe), "\(probe) drawn")
            #expect(frame.height >= minimum, "\(probe) \(frame)")
        }
        let suggested = try await CostsSnapshot.frames(InlineValueField(InlineValueFieldSamples.suggested, onCommit: { _ in }, onUseSuggestion: {}),
                                                       width: 416)
        let suggestion = try #require(suggested.frame("field.suggestion"))
        #expect(suggestion.height >= minimum, "suggestion \(suggestion)")
        let rows = StatTableSamples.byLeg.map { StatRow(cells: $0.cells, caption: $0.caption, onTap: {}) }
        let table = try await CostsSnapshot.frames(StatTable(columns: StatTableSamples.byLegColumns, rows: rows, totals: StatTableSamples.byLegTotals),
                                                   width: 416)
        let row = try #require(table.frame("stat.0.0"))
        #expect(row.height >= minimum, "a tappable row \(row)")
    }

    #if os(macOS)
    // MARK: InlineValueField: what is drawn

    /// DESIGN 4.6: at least 44 [28] high; the message is drawn only when the entry was refused.
    @Test func theFieldIsATargetTallAndShowsItsMessageOnlyWhenRefused() async throws {
        let ok = try await CostsSnapshot.frames(InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }), width: 416)
        let box = try #require(ok.frame("field.box"))
        #expect(box.height >= IterSize.hitTargetPlatform - 0.5, "box \(box)")
        #expect(ok.frame("field.error") == nil)
        let refused = try await CostsSnapshot.frames(InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }, errorMessage: InlineValueFieldSamples.refused), width: 416)
        let message = try #require(refused.frame("field.error"))
        #expect(message.minY >= box.maxY - 0.5, "the message is under the field")
    }

    /// The box holds the widest price ("$20.000") and is the same width empty, with a price, and with the widest: nothing clips and nothing
    /// jumps when the first digit goes in.
    @Test func theBoxIsTheSameWidthWhateverItHolds() async throws {
        var widths: [CGFloat] = []
        for value in [InlineValueFieldSamples.empty, InlineValueFieldSamples.typed, InlineValueFieldSamples.widest] {
            let probe = try await CostsSnapshot.frames(InlineValueField(value, onCommit: { _ in }), width: 416)
            let box = try #require(probe.frame("field.box"))
            widths.append(box.width)
        }
        let same = widths.allSatisfy { abs($0 - widths[0]) < 0.5 }
        #expect(same, "box widths \(widths)")
        #expect(widths[0] > IterSize.hitTargetPlatform + 2 * IterSpace.sm, "wider than a bare target: it holds seven characters")
    }

    /// The box does not shrink or wrap when the row is narrower than the entry (a large text size on a phone is the same case): the label and
    /// the unit give way, the box keeps the width of what it can hold.
    @Test func theBoxDoesNotShrinkInANarrowRow() async throws {
        let value = InlineValueFieldSamples.typed
        let wideProbe = try await CostsSnapshot.frames(InlineValueField(value, onCommit: { _ in }), width: 416)
        let narrowProbe = try await CostsSnapshot.frames(InlineValueField(value, onCommit: { _ in }), width: 150)
        let wide = try #require(wideProbe.frame("field.box")), narrow = try #require(narrowProbe.frame("field.box"))
        #expect(abs(narrow.width - wide.width) < 0.5, "box \(narrow) against \(wide)")
        #expect(abs(narrow.height - wide.height) < 0.5, "and it does not grow a line taller")
    }

    /// Use Averages sits beside the field where the row has the room, and under it where it has not.
    @Test func useAveragesWrapsUnderTheFieldWhenTheRowIsTooNarrow() async throws {
        let field = InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }, onUseAverages: {})
        let wide = try await CostsSnapshot.frames(field, width: 416)
        let wideBox = try #require(wide.frame("field.box")), wideButton = try #require(wide.frame("field.useAverages"))
        #expect(wideButton.minX >= wideBox.maxX && wideButton.midY >= wideBox.minY && wideButton.midY <= wideBox.maxY, "beside: \(wideButton) \(wideBox)")
        #expect(wideButton.height >= IterSize.hitTargetPlatform - 0.5, "Use Averages is a target: \(wideButton)")
        let narrow = try await CostsSnapshot.frames(field, width: 200)
        let narrowBox = try #require(narrow.frame("field.box")), narrowButton = try #require(narrow.frame("field.useAverages"))
        #expect(narrowButton.minY >= narrowBox.maxY - 0.5, "under: \(narrowButton) \(narrowBox)")
    }

    /// The suggestion offered where no average serves is a target of its own, not a footnote-high link.
    @Test func theSuggestionIsATarget() async throws {
        let field = InlineValueField(InlineValueFieldSamples.suggested, onCommit: { _ in }, onUseSuggestion: {})
        let probe = try await CostsSnapshot.frames(field, width: 416)
        let suggestion = try #require(probe.frame("field.suggestion"))
        #expect(suggestion.height >= IterSize.hitTargetPlatform - 0.5, "suggestion \(suggestion)")
        let unanswered = try await CostsSnapshot.frames(InlineValueField(InlineValueFieldSamples.suggested, onCommit: { _ in }), width: 416)
        #expect(unanswered.frame("field.suggestion") == nil, "offered only where somebody answers it")
    }

    // MARK: FactPairs: tappable, and a caption that is a button

    private typealias Fact = FactPairs.Fact

    /// "Choose Vehicle" is the first thing the owner taps in the sample trip: a target of 44 [28], below its pair, the pair's own tap not under it.
    @Test func theCaptionButtonIsATarget() async throws {
        let fuel = Fact(CostsWords.fuel, "–", caption: CostsWords.chooseVehicle, captionIsAction: true)
        let probe = try await CostsSnapshot.frames(FactPairs([fuel, Fact(CostsWords.lodging, "–"), Fact(CostsWords.total, "–")], columns: 3,
                                                             onCaption: { _ in }, onTap: { _ in }), width: 416)
        let button = try #require(probe.frame("pair.Fuel.caption")), pair = try #require(probe.frame("pair.Fuel"))
        #expect(button.height >= IterSize.hitTargetPlatform - 0.5, "Choose Vehicle \(button)")
        #expect(button.minY >= pair.maxY - 0.5, "the button is beside the pair's readout, not inside it: \(button) \(pair)")
    }

    /// DESIGN 2.5: Fuel, Lodging and Total each push Summary. A tappable pair is its whole readout, the gap between label and value
    /// included: three equal columns, each 44 [28] high at least, as wide as its column and not as wide as its text.
    @Test func aTappablePairIsItsWholeColumn() async throws {
        let facts = [Fact(CostsWords.fuel, "$48.64", caption: "15.7 gal"), Fact(CostsWords.lodging, "$189.00"), Fact(CostsWords.total, "$237.64")]
        let probe = try await CostsSnapshot.frames(FactPairs(facts, columns: 3, onTap: { _ in }), width: 416)
        let frames = try facts.map { try #require(probe.frame("pair.\($0.id)")) }
        let column = (416 - 2 * 8) / 3.0
        for frame in frames {
            #expect(abs(frame.width - column) < 0.5, "a pair is its column: \(frame)")
            #expect(frame.height >= IterSize.hitTargetPlatform - 0.5)
        }
        #expect(abs(frames[1].minX - frames[0].maxX - 8) < 0.5 && abs(frames[2].minX - frames[1].maxX - 8) < 0.5, "columns 8 apart: \(frames)")
        let plain = try await CostsSnapshot.frames(FactPairs(facts, columns: 3), width: 416)
        #expect(plain.frame("pair.Fuel") == nil, "an untapped pair is not a button")
    }

    /// DESIGN 2.3's header: Days opens Summary, Dates, Driving and Distance do not. In one row of mixed pairs every label sits on one line and
    /// every value on another, tappable or not: the 44 [28] of a tappable pair is the row's height and its hit area, never an offset of its
    /// text against its neighbours'. On iOS that row is 44 high and the plain pairs are 37, text at the top of both; on the Mac a plain pair is
    /// already 28, so the first row cannot move and reads 0.01. The second row has a captioned tappable pair, taller than its plain
    /// neighbours on the Mac too, so a grid that centred its cells would show.
    @Test func aMixedRowKeepsEveryLabelAndEveryValueOnOneLine() async throws {
        let header = [Fact("Dates", "Dec 8 – 11", isTappable: false), Fact(CostsWords.stops, "3"), Fact(CostsWords.driving, "9 h 55 min", isTappable: false),
                      Fact(CostsWords.distance, "43.0 mi", isTappable: false)]
        let bar = [Fact(CostsWords.fuel, "$48.64", caption: "15.7 gal"), Fact(CostsWords.lodging, "–", isTappable: false), Fact(CostsWords.total, "$237.64", isTappable: false)]
        for facts in [header, bar] {
            let probe = try await CostsSnapshot.frames(FactPairs(facts, columns: facts.count, onTap: { _ in }), width: 416)
            let labels = try facts.map { try #require(probe.frame("pair.\($0.id).label")) }
            let values = try facts.map { try #require(probe.frame("pair.\($0.id).value")) }
            for index in 1..<facts.count {
                #expect(abs(labels[index].minY - labels[0].minY) < 0.01, "label \(facts[index].id) \(labels[index]) against \(labels[0])")
                #expect(abs(values[index].minY - values[0].minY) < 0.01, "value \(facts[index].id) \(values[index]) against \(values[0])")
            }
            let tappable = facts.filter { $0.isTappable }.map { $0.id }, buttons = facts.filter { probe.frame("pair.\($0.id)") != nil }.map { $0.id }
            #expect(buttons == tappable, "only the tappable pairs are buttons: \(buttons)")
            for id in tappable {
                let frame = try #require(probe.frame("pair.\(id)"))
                #expect(frame.height >= IterSize.hitTargetPlatform - 0.5, "\(id) \(frame)")
            }
        }
    }
    #endif
}
