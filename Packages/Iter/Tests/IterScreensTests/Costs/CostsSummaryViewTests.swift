import Foundation
import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The kit's durations and clock times carry no-break spaces, as the system's formats do; a test reads them as plain spaces.
private func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

/// What Summary's closures were asked to do.
@MainActor
private final class SummaryCalls {
    var vehicle = 0
    var bases: [(FuelBasis, String?)] = []
    var prices: [String] = []
    var days: [Int] = []
    var stays: [UUID] = []
}

@MainActor
private func summary(_ sample: CostsPreviewValues.Sample, _ calls: SummaryCalls,
                     basis answer: @escaping (FuelBasis, String?) -> PriceEntryResult = { _, _ in .saved },
                     price: @escaping (String) -> PriceEntryResult = { _ in .saved }) throws -> TripSummaryView {
    let values = try #require(sample.summary)
    return TripSummaryView(values, schedule: sample.schedule, deviceZone: CostsPreviewValues.deviceZone, today: sample.today,
                           onChooseVehicle: { calls.vehicle += 1 },
                           onSetBasis: { basis, text in calls.bases.append((basis, text)); return answer(basis, text) },
                           onCommitPrice: { text in calls.prices.append(text); return price(text) }, onUseAverages: {},
                           onSelectDay: { calls.days.append($0) }, onAddLodgingPrice: { calls.stays.append($0) })
}

/// Summary shows the model's values unchanged, in DESIGN 2.12's order, each input beside what it changes, and sends each tap
/// where 2.12 says. Values come from `CostsPreviewValues` (the app's own model on the samples); expected strings are DESIGN's and
/// SAMPLE-DATA 6's. Each test reads what the body itself draws or calls (`parts`, `sectionTitle`, `footLines`, `vehicleRowAction`,
/// `daysTotals`, `byLegTable`, `panes`, `lodging`, the fields), never only the model.
extension CostsViewTests {
    private var en: Locale { CostsPreviewValues.locale }

    /// 2.12 acceptance 2, the Montana sample, in the order the level draws it.
    @Test func summaryMontanaStrings() throws {
        let view = try summary(CostsPreviewValues.montana, SummaryCalls()), values = view.values, block = view.vehicleAndPrice
        #expect(view.parts == [.vehicleAndPrice, .days, .byLeg, .lodging, .foot])
        #expect(TripSummaryView.Part.allCases.map { TripSummaryView.sectionTitle($0) } == ["Vehicle and Price", "Days", "By Leg", "Lodging", nil])
        #expect(values.vehicleRow == "2023 Toyota Camry LE/SE · 32 mpg combined" && !values.showsChooseVehicle)
        #expect(values.vehicleRowLines == ["2023 Toyota Camry LE/SE", "32 mpg combined"], "R12-9: the name over the basis where it cannot be one line")
        #expect(values.economy.map(\.segmentTitle) == ["Combined 32", "Highway 39", "Custom"] && block.selected == .combined)
        #expect(block.priceField(nil).value == values.yourPrice && values.yourPrice.text == nil, "Your price empty")
        #expect(values.sources.map(\.title) == ["EIA Rocky Mountain average · $3.098"] && values.sources.map(\.detail) == ["week of Jun 7 · legs 1–5"])
        let panes = view.panes.map { $0.values(locale: en) }
        #expect(panes.map(\.title) == ["Day 1 · Sat, Jun 12", "Day 2 · Sun, Jun 13"])
        #expect(panes.map { pane in [2, 3, 5, 6, 7].map { plain(pane.facts[$0].value) } }
                == [["5 h 14 min", "233.4 mi", "$22.62", "$189.00", "$211.62"], ["5 h 3 min", "267.8 mi", "$26.02", "–", "$26.02"]])
        let totals = try #require(view.daysTotals.totals)
        #expect(totals.cells.map(plain) == ["Trip", "501.2 mi", "10 h 17 min", "$48.64", "$189.00", "$237.64"])
    }

    /// The operator's test: every figure traced to what it is made of on the same screen. The Days totals row is the trip's (the
    /// Costs bar's Fuel, Lodging, Total); By Leg's totals row is the Days row's Distance, Driving and Fuel; Lodging's total is the Costs
    /// bar's Lodging. The view only places them: each cell is the value's text, in every state, a dash where the model has one.
    @Test func summaryTotalsAreTheTripsInEveryState() throws {
        let samples = [CostsPreviewValues.montana, CostsPreviewValues.mixed, CostsPreviewValues.noVehicle, CostsPreviewValues.partlyPriced,
                       CostsPreviewValues.drivesLoading, CostsPreviewValues.finding, CostsPreviewValues.regionalOff, CostsPreviewValues.typed,
                       CostsPreviewValues.customTyped, CostsPreviewValues.electric, CostsPreviewValues.pastTrip, CostsPreviewValues.unpricedStay]
        for sample in samples {
            let view = try summary(sample, SummaryCalls()), bar = try #require(sample.bar)
            let days = try #require(view.daysTotals.totals).cells, legs = try #require(view.byLegTable(locale: en).totals).cells
            #expect(days.count == 6 && days[2] == view.values.totals.driving)
            #expect(Array(days[3...]) == [bar.fuel.value, bar.lodging.value, bar.total.value])
            #expect(legs[1] == days[1] && legs[2] == days[2] && legs[3] == days[3], "By Leg's totals are the Days totals")
            #expect(view.lodging.total == bar.lodging.value && view.lodging.totalSpoken == view.values.lodgingTotalSpoken)
        }
        let past = try summary(CostsPreviewValues.pastTrip, SummaryCalls())
        #expect(try #require(past.daysTotals.totals).cells[3...] == ["$48.64", "$378.00", "$426.64"], "2.12 worked example")
        let loading = try summary(CostsPreviewValues.drivesLoading, SummaryCalls())
        #expect(try #require(loading.daysTotals.totals).cells.map(plain) == ["Trip", "–", "–", "–", "$189.00", "–"], "2.12 States: a drive loading")
    }

    /// "lodging only": with no vehicle the trip's Total under the Days is its Lodging and says so, spoken with
    /// it; each Day pane's total carries the same, a day with a dash none; with a vehicle, or a partly priced trip, no such caption.
    @Test func summarysTotalOfLodgingAloneSaysSo() throws {
        let none = try summary(CostsPreviewValues.noVehicle, SummaryCalls()), totals = try #require(none.daysTotals.totals)
        #expect(totals.cells[5] == "$189.00" && totals.captionText(5) == CostsWords.lodgingOnly && totals.captionText(5) == "lodging only")
        #expect(totals.spoken == none.values.totals.spoken && totals.spoken?.hasSuffix("Total 189 dollars, lodging only") == true)
        let panes = none.panes.map { $0.values(locale: en).facts[7] }
        #expect(panes.map(\.caption) == ["lodging only", nil] && panes.map(\.value) == ["$189.00", "–"])
        for sample in [CostsPreviewValues.montana, CostsPreviewValues.partlyPriced] {
            #expect(try summary(sample, SummaryCalls()).daysTotals.totals?.captionText(5) == nil)
        }
    }

    /// R13-1: a sum of driving time is the model's text, "52 h 10 min" at any size, in both totals rows; a single leg's Drive is the duration.
    @Test func theTotalsDrivingIsTheModelsSum() throws {
        let long = CostsPreviewValues.montanaSample(basis: { $0.driving = DrivingMinutes(perLeg: [225, 89, 97, 121, 85], perDay: [314, 303], trip: 3_130) })
        let view = try summary(long, SummaryCalls())
        #expect(plain(try #require(view.daysTotals.totals).cells[2]) == "52 h 10 min")
        #expect(plain(try #require(view.byLegTable(locale: en).totals).cells[2]) == "52 h 10 min")
        #expect(plain(view.byLegTable(locale: en).rows[0].cells[2]) == "3 h 45 min")
    }

    /// By Leg: each row is the leg's value, field for field; its sentence is the model's; an unpriced leg reads "–" with "no price",
    /// and the totals over it "–"; a leg whose drive is loading reads "–" under "–".
    @Test func byLegRowsAreTheLegsValues() throws {
        let view = try summary(CostsPreviewValues.partlyPriced, SummaryCalls()), table = view.byLegTable(locale: en)
        #expect(table.columns.map(\.title) == ["Leg", "Distance", "Drive", "Fuel"] && table.droppable == [2])
        #expect(table.rows.count == 5 && table.rows.map(\.spoken) == view.values.legs.map { $0.spoken as String? })
        #expect(table.rows[0].cells.map(plain) == ["1 · Great Falls → Logan Pass", "175.0 mi", "3 h 45 min", "$17.04"])
        #expect(table.rows[0].captionText(3) == "5.5 gal at $3.098")
        #expect(table.rows[4].cells[3] == "–" && table.rows[4].captionText(3) == "no price")
        let totals = try #require(table.totals)
        #expect(totals.cells[3] == "–" && totals.captionText(3) == "15.7 gal" && totals.spoken == view.values.legTotals.spoken)
        let loading = try summary(CostsPreviewValues.drivesLoading, SummaryCalls()).byLegTable(locale: en)
        #expect(loading.rows[3].cells[2] == "–" && loading.rows[3].cells[3] == "–")
        #expect(CostsWords.legCount(5, locale: en) == "5 legs" && CostsWords.legCount(1, locale: en) == "1 leg")
    }

    /// The Days totals row: no name over its first column, "Trip" beside its figures, Driving dropping first and then Lodging (4.6);
    /// six cells always, a dash where the model has none.
    @Test func theDaysTotalsRowIsOneRowNamedTrip() throws {
        let table = try summary(CostsPreviewValues.montana, SummaryCalls()).daysTotals
        #expect(table.rows.isEmpty && table.columns.map(\.title) == ["", "Distance", "Driving", "Fuel", "Lodging", "Total"])
        #expect(table.droppable == [2, 4])
        #expect(table.totals?.spoken == CostsPreviewValues.montana.summary?.totals.spoken)
    }

    /// 2.12: the Vehicle row calls the host's choice of this trip's vehicle, with a vehicle and as Choose Vehicle without one; it is the
    /// row's one action; the host opens the trip's vehicle chooser, and the view names no destination. VoiceOver: "Vehicle", the vehicle in
    /// words, then what the row does.
    @Test func theVehicleRowCallsTheHostsVehicleChoice() throws {
        let calls = SummaryCalls()
        let none = try summary(CostsPreviewValues.noVehicle, calls)
        #expect(none.values.vehicleRow == "Choose Vehicle" && none.values.vehicleRowLines.isEmpty && none.values.showsChooseVehicle)
        #expect(none.values.economy.isEmpty)
        none.vehicleAndPrice.vehicleRowAction()
        try summary(CostsPreviewValues.montana, calls).vehicleAndPrice.vehicleRowAction()
        #expect(calls.vehicle == 2 && calls.bases.isEmpty && calls.days.isEmpty)
        #expect(try summary(CostsPreviewValues.montana, calls).values.vehicleRowSpoken == "2023 Toyota Camry LE/SE, 32 miles per gallon combined")
        #expect(CostsWords.opensVehicles == "Opens the vehicles to choose from", "Trip Settings' Vehicle row's hint: one destination, one hint")
    }

    /// A segment chosen goes to the model as that basis with no figure. Custom with no figure is refused there, and then the
    /// field shows the sentence and takes the figure; a figure typed goes as Custom with its text, and a refusal's sentence is kept for
    /// the field's row.
    @Test func economyChoicesGoToTheModel() throws {
        let calls = SummaryCalls(), refusal = "Enter mpg from 1.0 to 200.0"
        let view = try summary(CostsPreviewValues.montana, calls, basis: { basis, text in
            basis == .custom && (text == nil || text == "250") ? .invalid(refusal) : .saved
        })
        let block = view.vehicleAndPrice
        #expect(block.choose(.highway) == nil)
        let asked = block.choose(.custom)
        #expect(asked?.message == refusal && asked?.value == view.values.customEconomy,
                "Custom with no figure: the Custom field says why, held against its value, and takes the figure")
        #expect(block.commitCustom("27.5") == nil && block.commitCustom("250")?.message == refusal)
        #expect(calls.bases.map { $0.0 } == [.highway, .custom, .custom, .custom] && calls.bases.map { $0.1 } == [nil, nil, "27.5", "250"])
    }

    /// The control shows Custom only while he gives it its first figure; that ends when a figure is taken, when the field
    /// is left with nothing taken, or when the model's basis changes, and the control shows the model's basis again.
    @Test func theEconomyChoiceReturnsToTheModelsBasis() {
        var choice = EconomyChoice()
        #expect(choice.shown(model: .combined) == .combined)
        choice.chose(.custom, refused: true)
        #expect(choice.asked && choice.shown(model: .combined) == .custom, "Custom asked for, refused for want of a figure")
        choice.settle()
        #expect(!choice.asked && choice.shown(model: .combined) == .combined, "settled: the model's basis again")
        choice.chose(.custom, refused: false)
        #expect(!choice.asked && choice.shown(model: .custom) == .custom, "Custom taken with a stored figure: nothing asked")
        choice.chose(.custom, refused: true)
        choice.chose(.highway, refused: false)
        #expect(!choice.asked && choice.shown(model: .highway) == .highway)
    }

    /// Custom just chosen with no figure shows the sentence as a prompt (no warning); only a figure he commits
    /// and the model refuses shows it as the warning. Each shows while the field's value is the one it was given against.
    @Test func theCustomFieldPromptsBeforeItWarns() throws {
        let block = try summary(CostsPreviewValues.montana, SummaryCalls(), basis: { _, _ in .invalid("Enter mpg from 1.0 to 200.0") }).vehicleAndPrice
        let sentence = try #require(block.choose(.custom))
        let prompted = try #require(block.customField(prompt: sentence, refusal: nil))
        #expect(prompted.guidance == "Enter mpg from 1.0 to 200.0" && prompted.errorMessage == nil, "a prompt, not a warning")
        let refused = try #require(block.customField(prompt: nil, refusal: try #require(block.commitCustom("250"))))
        #expect(refused.errorMessage == "Enter mpg from 1.0 to 200.0" && refused.guidance == nil, "the warning, after a refused commit")
        let other = try #require(CostsPreviewValues.customTyped.summary?.customEconomy)
        let stale = try #require(block.customField(prompt: FieldRefusal(.invalid("Enter mpg from 1.0 to 200.0"), for: other), refusal: nil))
        #expect(stale.guidance == nil, "held for another value: not shown")
    }

    /// The Custom field shows while Custom is the basis or asked for, never with no choice (no vehicle, electric).
    @Test func theCustomFieldShowsWhileCustomIsInPlay() throws {
        var asked = EconomyChoice()
        asked.chose(.custom, refused: true)
        let montana = try summary(CostsPreviewValues.montana, SummaryCalls()).vehicleAndPrice
        #expect(!montana.showsCustomField(EconomyChoice()) && montana.showsCustomField(asked))
        let custom = try summary(CostsPreviewValues.customTyped, SummaryCalls())
        #expect(custom.vehicleAndPrice.showsCustomField(EconomyChoice()) && custom.vehicleAndPrice.selected == .custom)
        #expect(custom.values.vehicleRow == "Test PHEV · 27.5 mpg custom" && custom.values.customEconomy?.text == "27.5")
        #expect(custom.values.phevNote == "Costed on gas only.")
        #expect(custom.vehicleAndPrice.customField(prompt: nil, refusal: nil)?.value == custom.values.customEconomy)
        for sample in [CostsPreviewValues.noVehicle, CostsPreviewValues.electric] {
            #expect(try !summary(sample, SummaryCalls()).vehicleAndPrice.showsCustomField(asked))
        }
    }

    /// Your price: the model's field, his text to `setYourPrice`, a refusal's sentence back while its value stands; the field keeps its
    /// own focus (nothing outside Summary focuses it, and the Costs bar's binding is the bar's alone); while it has focus, the model's
    /// "Replaces the regional average on 5 legs".
    @Test func yourPriceGoesToTheModel() throws {
        let calls = SummaryCalls(), refusal = "Enter a price from $0.500 to $20.000"
        let view = try summary(CostsPreviewValues.typed, calls, price: { $0 == "35" ? .invalid(refusal) : .saved })
        let refused = view.vehicleAndPrice.commitPrice("35")
        #expect(view.vehicleAndPrice.commitPrice("3.199") == nil && refused?.message == refusal)
        #expect(calls.prices == ["35", "3.199"])
        let field = view.vehicleAndPrice.priceField(refused)
        #expect(field.value.text == "$3.199" && field.value.showsUseAverages && field.errorMessage == refusal && field.focus == nil)
        let other = try #require(CostsPreviewValues.montana.summary?.yourPrice)
        #expect(view.vehicleAndPrice.priceField(FieldRefusal(.invalid(refusal), for: other)).errorMessage == nil, "held for another value: not shown")
        let averaged = try summary(CostsPreviewValues.montana, SummaryCalls()).vehicleAndPrice.priceField(nil).value
        #expect(InlineValueField.focusCaption(averaged, focused: true) == "Replaces the regional average on 5 legs"
                && InlineValueField.focusCaption(averaged, focused: false) == nil, "the model's caption, drawn by the kit while focused")
    }

    /// 2.12: an electric vehicle has Your price per kWh only: no Economy, no source, no off line; its formula is the kWh one.
    @Test func electricHasYourPricePerKWhOnly() throws {
        let view = try summary(CostsPreviewValues.electric, SummaryCalls())
        var asked = EconomyChoice()
        asked.chose(.custom, refused: true)
        #expect(view.values.economy.isEmpty && view.values.sources.isEmpty && view.values.yourPrice.unit == "per kWh")
        #expect(view.values.regionalOff == nil && !view.vehicleAndPrice.showsCustomField(asked))
        #expect(view.values.customEconomy == nil && view.vehicleAndPrice.customField(prompt: nil, refusal: nil) == nil, "no Custom figure to give")
        #expect(view.footLines.first?.hasPrefix("Fuel = each leg's kWh × that leg's price") == true)
    }

    /// 2.12: one tap on a Day pane selects that day; each pane is Summary's (one button).
    @Test func eachDayPaneSelectsItsDay() throws {
        let calls = SummaryCalls(), panes = try summary(CostsPreviewValues.montana, calls).panes
        #expect(panes.count == 2 && panes.allSatisfy { $0.onSelectDay != nil })
        for pane in panes { pane.onSelectDay?() }
        #expect(calls.days == [0, 1])
    }

    /// 2.12 Lodging (frame 17): each stay's line and, apart, its amount, which stands in the Total's column; a stay past the trip with
    /// its note; an unpriced one offers Add Price for that stay, and a priced one none.
    @Test func lodgingRowsAndAddPrice() throws {
        let calls = SummaryCalls()
        let past = try summary(CostsPreviewValues.pastTrip, calls).lodging
        #expect(past.rows.map(\.line) == ["Lodge at Whitefish Lake · 2 nights"] && past.rows.map(\.amount) == ["$378.00"])
        #expect(past.rows.map(\.note) == ["2 of 3 nights in this trip"] && past.total == "$378.00" && past.addPrice(for: past.rows[0]) == nil)
        let unpriced = try summary(CostsPreviewValues.unpricedStay, calls).lodging
        #expect(unpriced.rows.map(\.amount) == ["–"] && unpriced.total == "–", "the model's dash; spoken \"no price\"")
        let add = try #require(unpriced.addPrice(for: unpriced.rows[0]))
        add()
        #expect(calls.stays == [unpriced.rows[0].stopID])
    }

    /// 2.12 States: an empty trip keeps Vehicle and Price only; a trip with no vehicle has no formula, so no foot.
    @Test func anEmptyTripKeepsVehicleAndPriceOnly() throws {
        #expect(try summary(CostsPreviewValues.emptyTrip, SummaryCalls()).parts == [.vehicleAndPrice])
        #expect(try summary(CostsPreviewValues.noVehicle, SummaryCalls()).parts == [.vehicleAndPrice, .days, .byLeg, .lodging])
    }

    /// The foot as drawn: DESIGN 2.12's corrected formula (R13-8), then the two credits.
    @Test func theFootIsTheFormulaThenTheCredits() throws {
        let foot = try summary(CostsPreviewValues.montana, SummaryCalls()).footLines
        #expect(foot == ["Fuel = each leg's gallons × that leg's price, rounded to the cent. Gallons = the leg's distance ÷ 32 mpg, rounded to a tenth. "
                         + "Days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'.",
                         "Source: U.S. Energy Information Administration, published Tue, Jun 8",
                         "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."])
    }

    /// The Mac's ↑ and ↓ move between the Day panes and stop at either end.
    @Test func arrowKeysMoveBetweenDays() {
        #expect(TripSummaryView.day(from: 0, by: 1, in: [0, 1, 2]) == 1)
        #expect(TripSummaryView.day(from: 2, by: 1, in: [0, 1, 2]) == 2)
        #expect(TripSummaryView.day(from: 0, by: -1, in: [0, 1, 2]) == 0)
        #expect(TripSummaryView.day(from: nil, by: 1, in: [0, 1, 2]) == nil)
    }

    // MARK: Laid out (any platform: these run on the iOS simulator as they are)

    /// 2.12: By Leg is closed until opened.
    @Test func byLegIsClosedUntilOpened() async throws {
        let closed = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView(), width: 440)
        let open = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView(byLegOpen: true), width: 440)
        let shut = try #require(closed.frame("summary.byLeg")), shown = try #require(open.frame("summary.byLeg"))
        #expect(shown.height > shut.height + 100, "the table drawn only open: \(shut) closed, \(shown) open")
    }

    /// Every control of Summary is a target of at least 44 [28]: the Vehicle row, the Economy row, By Leg's whole row, each Day pane, and
    /// Lodging's Add Price (only on the unpriced stay). The Economy control keeps the system's own size, at least A1's 28 [20] (R1).
    @Test func everySummaryTargetIsAtLeastTheMinimum() async throws {
        let minimum = IterSize.hitTargetPlatform - 0.5
        let montana = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView(), width: 375)
        for probe in ["summary.vehicle", "summary.economyRow", "summary.byLegRow", "dayPane.button"] {
            let frame = try #require(montana.frame(probe), "\(probe) drawn")
            #expect(frame.height >= minimum, "\(probe) \(frame)")
        }
        // R1 (RULINGS-REVIEW-9): the system's control inside its row, at least A1's minimum; its height reported as measured.
        let control = try #require(montana.frame("summary.economy.segments") ?? montana.frame("summary.economy.menu"), "the Economy control drawn")
        #if os(macOS)
        let least: CGFloat = 20
        #else
        let least: CGFloat = 28
        #endif
        print("measured: Summary's Economy control \(control.height) pt high, its row \(montana.frame("summary.economyRow")?.height ?? -1)")
        #expect(control.height >= least - 0.5, "the Economy control \(control)")
        #expect(montana.frame("lodging.addPrice") == nil)
        let unpriced = try await CostsSnapshot.frames(CostsPreviewValues.unpricedStay.summaryView(), width: 375)
        let add = try #require(unpriced.frame("lodging.addPrice"))
        #expect(add.height >= minimum && add.width >= minimum, "Add Price \(add)")
    }

    /// Frame 17: each stay's amount stands in the Total's column, its right edge on the Total's.
    @Test func aStaysAmountStandsOverTheTotal() async throws {
        let frames = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView(), width: 375)
        let amount = try #require(frames.frame("lodging.amount")), total = try #require(frames.frame("lodging.total"))
        #expect(abs(amount.maxX - total.maxX) < 0.5 && amount.minY < total.minY, "\(amount) over \(total)")
    }

    /// R4 (RULINGS-REVIEW-9): an unpriced stay reads the design's sentence, "Lodge at Whitefish Lake · 1 night · no price" (2.12, R11-4), and
    /// draws no amount, so no dash; a priced stay keeps its amount in the Total's column.
    @Test func anUnpricedStayReadsTheSentenceAndDrawsNoAmount() async throws {
        let unpriced = try await CostsSnapshot.frames(CostsPreviewValues.unpricedStay.summaryView(), width: 375)
        #expect(unpriced.frame("lodging.amount") == nil, "no amount, so no dash")
        #expect(unpriced.frame("lodging.sentence") != nil, "the sentence drawn")
        #expect(CostsPreviewValues.unpricedStay.summary?.lodging.first?.title == "Lodge at Whitefish Lake · 1 night · no price")
        let priced = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView(), width: 375)
        #expect(priced.frame("lodging.amount") != nil && priced.frame("lodging.sentence") == nil)
    }

    /// R1 (RULINGS-REVIEW-9): Summary's Economy is the system's three segments where they fit and the labelled menu where they do not
    /// (220 wide). On the phone (a 375 pt phone at the standard text size: Summary 343 wide inside the panel's margins) the system's control
    /// fills its row; on the Mac it keeps its own ideal width (330 measured, not asserted) at the row's leading edge (the lead's ruling on
    /// the measurement). The Mac is measured at Summary 375 wide: NOT the 375 reference's width (the harness gives that view 351, a row of
    /// 327, under the control's 330, so that reference draws the menu); the Mac has no 343 surface.
    @Test func summarysEconomyIsSegmentsWhereTheyFitElseAMenu() async throws {
        let narrow = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView(), width: 220)
        #expect(narrow.frame("summary.economy.menu") != nil && narrow.frame("summary.economy.segments") == nil, "a menu at 220")
        #if os(macOS)
        let fitting: CGFloat = 375
        #else
        let fitting: CGFloat = 343
        #endif
        let phone = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView(), width: fitting)
        let segments = try #require(phone.frame("summary.economy.segments"), "segments at \(fitting)")
        let row = try #require(phone.frame("summary.economyRow"))
        print("measured: Summary's Economy at \(fitting): segments \(segments.width) x \(segments.height) at x \(segments.minX), its row \(row.width) x \(row.height) at x \(row.minX)")
        #expect(phone.frame("summary.economy.menu") == nil, "segments, not the menu, at \(fitting)")
        #if os(iOS)
        #expect(abs(segments.width - row.width) < 0.5, "full width at \(fitting): \(segments) in \(row)")
        #else
        #expect(segments.width <= row.width + 0.5 && segments.height <= row.height + 0.5, "the system's own size inside the row: \(segments) in \(row)")
        #expect(abs(segments.minX - row.minX) < 0.5, "at the row's leading edge: \(segments) in \(row)")
        #endif
    }

    /// R6 (RULINGS-REVIEW-9): the Vehicle row's label beside its value at the standard sizes and over it from accessibility1. A layout
    /// switch, measured on any platform (the Mac reads the size, though it does not scale its text).
    @Test func summarysVehicleLabelGoesOverItsValueAtAccessibilitySizes() async throws {
        let sizes: [(DynamicTypeSize, stacked: Bool)] = [(.large, false), (.accessibility1, true)]
        for (size, stacked) in sizes {
            let frames = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView().environment(\.dynamicTypeSize, size), width: 343, height: 6_000)
            let label = try #require(frames.frame("summary.vehicleLabel"), "\(size)"), value = try #require(frames.frame("summary.vehicleValue"), "\(size)")
            if stacked {
                #expect(label.maxY <= value.minY + 0.5, "\(size): \(label) over \(value)")
            } else {
                #expect(label.minY < value.maxY && value.minY < label.maxY, "\(size): \(label) beside \(value)")
            }
        }
    }

    /// R6 (RULINGS-REVIEW-9): a stay's amount beside its line at the standard sizes and under it from accessibility1, in the Total's column
    /// either way. A layout switch, measured on any platform.
    @Test func aStaysAmountGoesUnderItsLineAtAccessibilitySizes() async throws {
        let sizes: [(DynamicTypeSize, stacked: Bool)] = [(.large, false), (.accessibility1, true)]
        for (size, stacked) in sizes {
            let frames = try await CostsSnapshot.frames(CostsPreviewValues.montana.summaryView().environment(\.dynamicTypeSize, size), width: 343, height: 6_000)
            let line = try #require(frames.frame("lodging.line"), "\(size)"), amount = try #require(frames.frame("lodging.amount"), "\(size)")
            let total = try #require(frames.frame("lodging.total"), "\(size)")
            #expect(abs(amount.maxX - total.maxX) < 0.5, "\(size): the amount in the Total's column, \(amount) against \(total)")
            if stacked {
                #expect(line.maxY <= amount.minY + 0.5, "\(size): \(line) over \(amount)")
            } else {
                #expect(line.minY < amount.maxY && amount.minY < line.maxY, "\(size): \(line) beside \(amount)")
            }
        }
    }
}
