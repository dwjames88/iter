import Foundation
import IterCosts
import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The kit writes "8:00 AM" with a narrow no-break space and "5 h 3 min" with no-break spaces, as the system's formats do; a test reads
/// them as plain spaces.
private func plainSpaces(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

/// What each of the bar's closures was asked to do.
@MainActor
private final class BarCalls {
    var summary = 0
    var vehicle = 0
    var prices: [String] = []
    var lastPrice = 0
}

@MainActor
private func bar(_ values: CostsBarValues, _ calls: BarCalls, refusal: FieldRefusal? = nil, answer: PriceEntryResult = .saved) -> CostsBar {
    CostsBar(values, onOpenSummary: { calls.summary += 1 }, onChooseVehicle: { calls.vehicle += 1 },
             onCommitPrice: { calls.prices.append($0); return answer }, onUseAverages: {},
             onUseLastPrice: { calls.lastPrice += 1; return answer }, refusal: refusal)
}

/// The Costs bar, the Day pane and a drive row's fuel lines show the model's values unchanged, in DESIGN 2.5's order, and send
/// each tap where 2.5 says. Values come from `CostsPreviewValues` (the app's own model on the samples); expected strings are DESIGN's
/// and SAMPLE-DATA 6's.
extension CostsViewTests {
    // MARK: The Costs bar

    /// 2.5 acceptance 11: "$48.64" ("15.7 gal"), "$189.00" ("1 night"), "$237.64", the Gas price line naming the EIA week, Your price empty.
    @Test func costsBarShowsItsValues() throws {
        let sample = CostsPreviewValues.montana, values = try #require(sample.bar), bar = sample.costsBar()
        let facts = bar.pairGrid.facts
        #expect(facts.map(\.label) == ["Fuel", "Lodging", "Total"] && bar.pairGrid.columns == 3)
        #expect(facts.map(\.value) == ["$48.64", "$189.00", "$237.64"])
        #expect(facts.map(\.caption) == ["15.7 gal", "1 night", nil] as [String?])
        #expect(!facts[0].captionIsAction, "with a vehicle there is no Choose Vehicle")
        #expect(values.gasLine?.label == "Gas price" && values.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        let field = try #require(bar.priceField)
        #expect(field.value == values.yourPrice && field.value.text == nil && field.value.prompt == "Add" && field.value.label == "Your price")
    }

    /// No figure is formatted in the view: each pair drawn is the model's pair, field for field, in every state.
    @Test func aPairIsTheModelsPairUnchanged() throws {
        for sample in [CostsPreviewValues.montana, CostsPreviewValues.sample, CostsPreviewValues.partlyPriced, CostsPreviewValues.electric,
                       CostsPreviewValues.drivesLoading] {
            let values = try #require(sample.bar)
            let facts = sample.costsBar().pairGrid.facts
            try #require(facts.count == 3)
            for (fact, pair) in zip(facts, [values.fuel, values.lodging, values.total]) {
                #expect(fact.label == pair.label && fact.value == pair.value && fact.caption == pair.caption, "\(pair.label)")
                #expect(fact.captionIsAction == pair.captionIsAction && fact.spoken == pair.spoken && fact.isTappable, "\(pair.label)")
            }
        }
    }

    /// 2.5: with no vehicle Fuel's caption is Choose Vehicle, which calls the host's vehicle choice; tapping a pair pushes Summary. The two never cross.
    @Test func chooseVehicleNeverOpensSummary() throws {
        let calls = BarCalls()
        let grid = bar(try #require(CostsPreviewValues.sample.bar), calls).pairGrid
        #expect(grid.facts[0].caption == CostsWords.chooseVehicle && grid.facts[0].captionIsAction)
        grid.onCaption?(grid.facts[0].id)
        #expect(calls.vehicle == 1 && calls.summary == 0, "Choose Vehicle calls the vehicle choice and nothing else")
        for fact in grid.facts { grid.onTap?(fact.id) }
        #expect(calls.summary == 3 && calls.vehicle == 1, "each pair opens Summary, never the vehicle choice")
    }

    /// 2.5: the sample trip (no vehicle) has no Your price (frame 10), and with no vehicle Total is Lodging; an electric vehicle has Your
    /// price alone, per kWh. The bar draws a field exactly when the model gives one.
    @Test func yourPriceIsTheModelsAndNeedsAVehicle() throws {
        #expect(CostsPreviewValues.sample.costsBar().priceField == nil && CostsPreviewValues.noVehicle.costsBar().priceField == nil)
        let none = try #require(CostsPreviewValues.noVehicle.bar)
        #expect(none.fuel.value == "–" && none.lodging.value == "$189.00" && none.total.value == "$189.00", "Total = Lodging")
        let electric = try #require(CostsPreviewValues.electric.bar)
        let field = try #require(CostsPreviewValues.electric.costsBar().priceField)
        #expect(electric.gasLine == nil && field.value.text == "$0.160" && field.value.unit == "per kWh")
        #expect(field.value.spokenLabel == "Electricity price" && field.value.label == "Your price", "R18-12: spoken, never shown")
    }

    /// With no vehicle, a Total that is its Lodging and has a figure says so, "lodging only", drawn and spoken
    /// as the value carries it (the bar's Total and a Day pane's); a dash carries none, and neither does a partly priced trip's "–".
    @Test func aTotalOfLodgingAloneSaysSo() throws {
        let none = CostsPreviewValues.noVehicle, total = try #require(none.costsBar().pairGrid.facts.last)
        #expect(total.value == "$189.00" && total.caption == CostsWords.lodgingOnly && total.caption == "lodging only")
        #expect(total.spoken == "Total, 189 dollars, lodging only")
        let days = [0, 1].map { none.pane($0).values(locale: CostsPreviewValues.locale).facts[7] }
        #expect(days[0].value == "$189.00" && days[0].caption == "lodging only" && days[0].spoken == "Day total, 189 dollars, lodging only")
        #expect(days[1].value == "–" && days[1].caption == nil && days[1].spoken == "Day total, no data", "a dash carries no caption")
        for sample in [CostsPreviewValues.montana, CostsPreviewValues.partlyPriced, CostsPreviewValues.sample] {
            #expect(sample.costsBar().pairGrid.facts.last?.caption != CostsWords.lodgingOnly)
        }
        #expect(CostsPreviewValues.sample.costsBar().pairGrid.facts.last?.caption == nil, "no vehicle and a dash: no caption, no \"drives estimated\"")
    }

    /// A refused entry (4.6): its sentence shows while the value on show is the one refused against; a taken entry, or a new value from
    /// elsewhere, leaves none.
    @Test func aRefusalShowsUntilTheValueChanges() throws {
        let montana = try #require(CostsPreviewValues.montana.bar?.yourPrice), typed = try #require(CostsPreviewValues.typed.bar?.yourPrice)
        let message = CostsPreviewValues.priceRefusal
        let refusal = try #require(FieldRefusal(.invalid(message), for: montana))
        #expect(FieldRefusal.message(refusal, showingWith: montana) == message)
        #expect(FieldRefusal.message(refusal, showingWith: typed) == nil, "a new value from elsewhere: the sentence goes")
        #expect(FieldRefusal(.saved, for: montana) == nil, "a taken entry leaves none")
        #expect(FieldRefusal.message(nil, showingWith: montana) == nil)
    }

    /// The path of a typed price: the field's text goes to the model; the bar's field carries the refusal it holds for that value, and
    /// none for another.
    @Test func aTypedPriceGoesToTheModelAndItsRefusalToTheField() throws {
        let calls = BarCalls(), values = try #require(CostsPreviewValues.montana.bar), price = try #require(values.yourPrice)
        let message = CostsPreviewValues.priceRefusal
        try #require(bar(values, calls, answer: .invalid(message)).priceField).onCommit("21")
        #expect(calls.prices == ["21"])
        let refused = try #require(bar(values, calls, refusal: FieldRefusal(.invalid(message), for: price)).priceField)
        #expect(refused.errorMessage == message)
        let typed = try #require(CostsPreviewValues.typed.bar?.yourPrice)
        let stale = try #require(bar(values, calls, refusal: FieldRefusal(.invalid(message), for: typed)).priceField)
        #expect(stale.errorMessage == nil)
    }

    /// "Use $3.098 (last used)" (4.6): offered only where the host answers it, and the answer is the model's `useLastPrice`.
    @Test func theLastPriceIsOfferedOnlyWithItsAction() throws {
        let calls = BarCalls(), values = try #require(CostsPreviewValues.regionalOff.bar)
        #expect(values.yourPrice?.suggestion == "Use $3.098 (last used)")
        let field = try #require(bar(values, calls).priceField)
        let use = try #require(field.onUseSuggestion)
        use()
        #expect(calls.lastPrice == 1 && calls.prices.isEmpty)
        let none = try #require(CostsBar(values, onOpenSummary: {}, onChooseVehicle: {}, onCommitPrice: { _ in .saved }, onUseAverages: {}).priceField)
        #expect(none.onUseSuggestion == nil)
    }

    /// A drive row's Add Price focuses Your price: the bar hands the host's focus to its field. That the field
    /// then takes keyboard focus needs a window: a hosted check.
    @Test func theBarHandsItsFocusToItsField() throws {
        let values = try #require(CostsPreviewValues.montana.bar)
        let focus = FocusState<Bool>()
        let focused = CostsBar(values, priceFocus: focus.projectedValue, onOpenSummary: {}, onChooseVehicle: {}, onCommitPrice: { _ in .saved },
                               onUseAverages: {})
        #expect(focused.priceField?.focus != nil)
        #expect(CostsPreviewValues.montana.costsBar().priceField?.focus == nil)
    }

    /// While Your price has focus, it says what a typed price replaces; never at rest, never with nothing to say.
    @Test func theFocusCaptionShowsOnlyWhileFocused() throws {
        let price = try #require(CostsPreviewValues.montana.bar?.yourPrice)
        #expect(price.focusCaption == "Replaces the regional average on 5 legs")
        #expect(InlineValueField.focusCaption(price, focused: true) == price.focusCaption)
        #expect(InlineValueField.focusCaption(price, focused: false) == nil)
        let typed = try #require(CostsPreviewValues.typed.bar?.yourPrice)
        #expect(typed.focusCaption == nil && InlineValueField.focusCaption(typed, focused: true) == nil, "no leg on an average")
    }

    /// The field's resting edge is a control's edge, never `separator/default`, which is a hairline between contents and
    /// too faint to be a control's only boundary; refused, the warning colour; under Increase Contrast, `text/secondary`. (Which token the
    /// control's edge is, `route/inactive` until `control/edge` lands, is the kit's one constant, not pinned here.)
    @Test func aFieldsRestingEdgeIsAControlsEdgeNotASeparator() {
        let resting = CostsKit.edge(refused: false, increasedContrast: false)
        #expect(resting != IterTone.separator && resting.token != "separator/default")
        #expect(resting != IterTone.warning && resting != IterTone.secondary, "at rest, neither the refused edge nor the high-contrast one")
        #expect(CostsKit.edge(refused: true, increasedContrast: false) == IterTone.warning)
        #expect(CostsKit.edge(refused: true, increasedContrast: true) == IterTone.warning)
        #expect(CostsKit.edge(refused: false, increasedContrast: true) == IterTone.secondary)
    }

    /// 6.6, frame 20: only the bar's "Gas prices  2 sources" opens Summary; a line naming one source, and a Day pane's count, open nothing.
    @Test func onlyTheBarsCountOfSourcesOpensSummary() throws {
        let mixed = try #require(CostsPreviewValues.mixed.bar?.gasLine)
        #expect(mixed.label == "Gas prices" && mixed.value == "2 sources")
        #expect(GasPriceLine(mixed, onOpenSummary: {}).opensSummary)
        #expect(!GasPriceLine(mixed).opensSummary, "with nobody to open it, it is a line")
        #expect(GasPriceLine(mixed).spoken == "Gas prices, 2 sources")
        let one = try #require(CostsPreviewValues.montana.bar?.gasLine)
        #expect(!GasPriceLine(one, onOpenSummary: {}).opensSummary)
        let day = try #require(CostsPreviewValues.mixed.days[1].gasLine)
        #expect(day.value == "2 sources" && !GasPriceLine(day, onOpenSummary: {}).opensSummary, "a Day pane's count opens nothing")
    }

    // MARK: The Day pane

    /// 2.5 acceptance 11, the device on Mountain time: day 2 of the Montana sample (frame 15).
    @Test func dayPaneMontanaDay2() {
        let pane = CostsPreviewValues.montana.pane(1).values(locale: CostsPreviewValues.locale)
        #expect(pane.title == "Day 2 · Sun, Jun 13")
        #expect(pane.route == "Lodge at Whitefish Lake → Spokane")
        #expect(pane.facts.map(\.label) == ["Leave", "Arrive about", "Driving", "Distance", "Stops", "Fuel", "Lodging", "Day total"])
        #expect(pane.facts.map { plainSpaces($0.value) } == ["8:00 AM", "12:18 PM PDT", "5 h 3 min", "267.8 mi", "3", "$26.02", "–", "$26.02"])
        #expect(pane.facts.map(\.caption) == [nil, nil, nil, nil, "1 skipped", "8.4 gal", nil, nil] as [String?])
        #expect(pane.gasLine == nil && pane.flags.isEmpty, "one source for the whole trip, named by the bar; the last day's night is no flag")
    }

    /// SAMPLE-DATA 6, day 1's pane: the lodge's night priced, the arrival in the device's own zone so no abbreviation.
    @Test func dayPaneMontanaDay1() {
        let pane = CostsPreviewValues.montana.pane(0).values(locale: CostsPreviewValues.locale)
        #expect(pane.title == "Day 1 · Sat, Jun 12" && pane.route == "Great Falls → Lodge at Whitefish Lake")
        #expect(pane.facts.map { plainSpaces($0.value) } == ["8:00 AM", "3:14 PM", "5 h 14 min", "233.4 mi", "2", "$22.62", "$189.00", "$211.62"])
        #expect(pane.facts.map(\.caption) == [nil, nil, nil, nil, nil, "7.3 gal", nil, nil] as [String?])
    }

    /// 6.1: the zone follows a time only where its clock differs from the device's at that instant, offsets compared, not names.
    @Test func aZoneIsShownOnlyWhereTheDevicesClockDiffers() throws {
        let montana = CostsPreviewValues.montana
        func pane(device: String) throws -> DayPaneValues {
            let zone = try #require(TimeZone(identifier: device))
            return CostsFormat.dayPane(montana.schedule[1], montana.days[1], deviceZone: zone, today: montana.today, locale: CostsPreviewValues.locale)
        }
        let pacific = try pane(device: "America/Los_Angeles")
        #expect(plainSpaces(pacific.facts[0].value) == "8:00 AM MDT" && plainSpaces(pacific.facts[1].value) == "12:18 PM")
        let phoenix = try pane(device: "America/Phoenix")
        #expect(plainSpaces(phoenix.facts[1].value) == "12:18 PM", "Phoenix keeps Pacific's offset in June: no zone, though the names differ")
    }

    /// 6.1 Time inside a day: a time on another date than its pane's carries the short weekday, before any zone.
    @Test func aTimeOnAnotherDateCarriesItsWeekday() throws {
        let montana = CostsPreviewValues.montana, sunday = montana.schedule[1].date
        func arrival(at zone: String) throws -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: zone))
            let date = try #require(calendar.date(from: DateComponents(year: sunday.year, month: sunday.month, day: sunday.day, hour: 0, minute: 30)))
            var saturday = montana.schedule[0]
            saturday.arrive = date
            saturday.arriveZone = calendar.timeZone
            let pane = CostsFormat.dayPane(saturday, montana.days[0], deviceZone: CostsPreviewValues.deviceZone, today: montana.today,
                                           locale: CostsPreviewValues.locale)
            return plainSpaces(pane.facts[1].value)
        }
        #expect(try arrival(at: "America/Denver") == "12:30 AM Sun", "on Saturday's pane, not Saturday morning")
        #expect(try arrival(at: "America/Los_Angeles") == "12:30 AM Sun PDT")
        #expect(plainSpaces(CostsPreviewValues.montana.pane(0).values(locale: CostsPreviewValues.locale).facts[1].value) == "3:14 PM",
                "a time on the pane's own day has no day word")
    }

    /// The operator's sentence: each day's distance and timing are on its pane. Every sample day reads its Leave, Arrive, Driving and
    /// Distance, and Distance is the model's text.
    @Test func everySampleDayShowsItsDistanceAndTiming() {
        let days: [(CostsPreviewValues.Sample, Int, [String])] = [
            (CostsPreviewValues.montana, 0, ["8:00 AM", "3:14 PM", "5 h 14 min", "233.4 mi"]),
            (CostsPreviewValues.montana, 1, ["8:00 AM", "12:18 PM PDT", "5 h 3 min", "267.8 mi"]),
            (CostsPreviewValues.sample, 2, ["6:08 AM", "2:54 PM", "1 h 35 min", "68.8 mi"]),
        ]
        for (sample, index, expected) in days {
            let pane = sample.pane(index).values(locale: CostsPreviewValues.locale)
            #expect(pane.facts.prefix(4).map { plainSpaces($0.value) } == expected, "day \(index + 1)")
            #expect(pane.facts[3].value == sample.days[index].distance, "day \(index + 1): the model's distance")
        }
        #expect(CostsPreviewValues.sample.pane(2).values(locale: CostsPreviewValues.locale).facts[1].label == "Arrive", "a Park row: not about")
    }

    /// R13-1: a day's Driving is a sum of driving time, so the pane shows the model's text for it, hours and minutes at any size, and says
    /// the model's sentence; it formats no sum of its own.
    @Test func theDaysDrivingIsTheModelsSum() {
        let montana = CostsPreviewValues.montana, en = CostsPreviewValues.locale
        var costs = montana.days[1]
        #expect(plainSpaces(costs.driving) == "5 h 3 min" && costs.drivingSpoken == "5 hours 3 minutes")
        costs.driving = "52\u{00A0}h 10\u{00A0}min"
        costs.drivingSpoken = "52 hours 10 minutes"
        let pane = CostsFormat.dayPane(montana.schedule[1], costs, deviceZone: CostsPreviewValues.deviceZone, today: montana.today, locale: en)
        #expect(pane.facts[2].value == costs.driving && pane.facts[2].spoken == "Driving, 52 hours 10 minutes")
    }

    /// 2.5 States, a drive loading: the day's Driving, Distance, Fuel and total "–", said "no data"; the bar's Fuel and Total "–".
    @Test func aDriveLoadingLeavesItsDayUnknown() throws {
        let sample = CostsPreviewValues.drivesLoading, pane = sample.pane(1).values(locale: CostsPreviewValues.locale)
        #expect([2, 3, 5, 7].map { pane.facts[$0].value } == ["–", "–", "–", "–"])
        #expect(pane.facts[2].spoken == "Driving, no data" && pane.facts[3].spoken == "Distance, no data")
        let first = sample.pane(0).values(locale: CostsPreviewValues.locale)
        #expect(first.facts[3].value == "233.4 mi" && first.facts[5].value == "$22.62", "the other day is whole")
        let bar = try #require(sample.bar)
        #expect(bar.fuel.value == "–" && bar.total.value == "–")
    }

    /// 2.5 Flags: exactly what `DayPaneFlag.forDay` returns for the schedule's and the costs' flags together, given here out of order:
    /// dangers first, the warnings in the order of the day, "No place to stay", then "Drives estimated" with no symbol.
    @Test func dayPaneShowsTheOrderedFlags() throws {
        let gallery = CostsPreviewValues.everyFlag(), pane = gallery.pane(1).values(locale: CostsPreviewValues.locale)
        let facts = try #require(gallery.schedule.first)
        #expect(pane.flags.count == DayPaneFlag.forDay(facts, gallery.days[1], fuelRange: []).count, "nothing appended or dropped")
        #expect(pane.flags.map(\.role) == [.danger, .danger, .warning, .warning, .warning, .warning, nil] as [StatusLabel.Role?])
        #expect(pane.flags.map { plainSpaces($0.title) } == ["Does not fit", "No rest", "Leaves before 8:00 AM", "Over 8 h of driving",
                                                             "Arrives after 10:00 PM", "No place to stay", "Drives estimated"])
        #expect(pane.flags.map { $0.detail.map(plainSpaces) } == [nil, "Arrives 7:10 AM, after the 6:40 AM leave-by", nil, nil, nil, nil, nil])
        let thursday = CostsPreviewValues.sample.pane(2).values(locale: CostsPreviewValues.locale)
        #expect(thursday.flags == [DayPaneValues.Flag(role: .warning, title: "No place to stay", detail: nil, spoken: "No place to stay"),
                                   DayPaneValues.Flag(role: nil, title: "Drives estimated", detail: nil, spoken: "Drives estimated")],
                "2.5 acceptance 10")
    }

    /// The gallery's made-up day: its own title and route, the model's figures on its own trip, and each flag
    /// true of the figure the pane draws beside it. Nothing in it is a sample's, so a change to Montana or Canyon Country cannot move it.
    @Test func theGallerysFlagsAreTrueOfItsOwnFigures() throws {
        let gallery = CostsPreviewValues.everyFlag(), facts = try #require(gallery.schedule.first), costs = gallery.days[1]
        let pane = gallery.pane(1).values(locale: CostsPreviewValues.locale)
        #expect(pane.title == "Day 2 · Tue, Apr 11" && pane.route == "Example Lodge → Example Springs")
        #expect(pane.facts.map { plainSpaces($0.value) } == ["6:40 AM", "10:25 PM", "9 h 5 min", "515.3 mi", "3", "$56.75", "–", "$56.75"])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = CostsPreviewValues.deviceZone
        func minutes(_ date: Date?) throws -> Int {
            let parts = calendar.dateComponents([.hour, .minute], from: try #require(date))
            return try #require(parts.hour) * 60 + #require(parts.minute)
        }
        for flag in facts.flags {
            switch flag {
            case .leavesBeforeDayStart(let start): #expect(try minutes(facts.leave) < start.hour * 60 + start.minute, "Leave is before it")
            case .overDrivingLimit(let limit): #expect((costs.drivingMinutes ?? 0) > limit, "Driving is over it")
            case .arrivesAfterLatest(let latest): #expect(try minutes(facts.arrive) > latest.hour * 60 + latest.minute, "Arrive is after it")
            case .noRest(let rest):
                #expect(rest.against == .leaveBy && rest.againstAt == facts.leave && rest.freedAt > rest.againstAt, "freed after the Leave shown")
            case .doesNotFit: break
            default: Issue.record("Not one of the scheduler's kinds: \(flag)")
            }
        }
        #expect(costs.noPlaceToStay && costs.lodging.value == CostsText.unknown && costs.drivesEstimated)
    }

    /// Each kind's words, composed with the pane's own formatters: its title, its one line, its sentence.
    @Test func eachFlagKindHasItsWords() {
        let montana = CostsPreviewValues.montana, sunday = montana.schedule[1].date
        func words(_ flag: DayPaneFlag, _ locale: Locale = CostsPreviewValues.locale) -> DayPaneValues.Flag {
            CostsFormat.flag(flag, deviceZone: CostsPreviewValues.deviceZone, paneDay: sunday, today: montana.today, locale: locale)
        }
        func plain(_ flag: DayPaneValues.Flag) -> [String?] { [plainSpaces(flag.title), flag.detail.map(plainSpaces), plainSpaces(flag.spoken)] }
        #expect(plain(words(.doesNotFit)) == ["Does not fit", nil, "Does not fit"])
        #expect(plain(words(.leavesBeforeDayStart(LocalTime(hour: 8, minute: 0)))) == ["Leaves before 8:00 AM", nil, "Leaves before 8:00 AM"])
        #expect(plain(words(.overDrivingLimit(minutes: 480))) == ["Over 8 h of driving", nil, "Over 8 hours of driving"])
        #expect(plain(words(.overDrivingLimit(minutes: 600))) == ["Over 10 h of driving", nil, "Over 10 hours of driving"])
        #expect(plain(words(.noFuelStop(.measured(tenths: 3_124), range: 290, unit: .miles, refill: .fuel)))
                == ["No fuel stop for 312.4 mi · range about 290 mi", nil, "No fuel stop for 312.4 miles, range about 290 miles"])
        #expect(plain(words(.noFuelStop(.atLeast(whole: 312), range: 290, unit: .miles, refill: .fuel)))
                == ["No fuel stop for at least 312 mi · range about 290 mi", nil, "No fuel stop for at least 312 miles, range about 290 miles"],
                "a bound in whole miles, never tenths")
        #expect(plain(words(.arrivesAfterLatest(LocalTime(hour: 22, minute: 0)))) == ["Arrives after 10:00 PM", nil, "Arrives after 10:00 PM"])
        #expect(plain(words(.noPlaceToStay)) == ["No place to stay", nil, "No place to stay"])
        #expect(plain(words(.drivesEstimated(fuelRangeNotChecked: false))) == ["Drives estimated", nil, "Drives estimated"])
        #expect(plain(words(.drivesEstimated(fuelRangeNotChecked: true)))
                == ["Drives estimated · fuel range not checked", nil, "Drives estimated, fuel range not checked"])
        #expect(words(.drivesEstimated(fuelRangeNotChecked: false)).role == nil && words(.doesNotFit).role == .danger
                && words(.noPlaceToStay).role == .warning)
    }

    /// R10-10's example on Sunday's pane: a time on Saturday carries its weekday (6.1 Time inside a day), from the pane's own clock; and
    /// the day-start form, which the gallery cannot show beside "Leaves before" (`CostsPreviewValues.everyFlag`).
    @Test func noRestsLineNamesItsTwoInstantsAgainstThePanesDay() throws {
        let montana = CostsPreviewValues.montana, sunday = montana.schedule[1].date, zone = CostsPreviewValues.deviceZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func saturday(_ hour: Int, _ minute: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: sunday.year, month: sunday.month, day: sunday.day - 1, hour: hour, minute: minute)))
        }
        let rest = DayPaneFlag.NoRest(freedAt: try saturday(23, 10), freed: .departure, against: .leaveBy, againstAt: try saturday(22, 18), zone: zone)
        let flag = CostsFormat.flag(.noRest(rest), deviceZone: zone, paneDay: sunday, today: montana.today, locale: CostsPreviewValues.locale)
        #expect(flag.title == "No rest" && flag.detail.map(plainSpaces) == "Leaves 11:10 PM Sat, after the 10:18 PM Sat leave-by")
        #expect(flag.role == .danger && plainSpaces(flag.spoken) == "No rest, Leaves 11:10 PM Sat, after the 10:18 PM Sat leave-by")
        let halfPast = try #require(calendar.date(from: DateComponents(year: sunday.year, month: sunday.month, day: sunday.day, hour: 0, minute: 30)))
        let mixed = DayPaneFlag.NoRest(freedAt: halfPast, freed: .arrival, against: .leaveBy, againstAt: try saturday(23, 50), zone: zone)
        let one = CostsFormat.flag(.noRest(mixed), deviceZone: zone, paneDay: sunday, today: montana.today, locale: CostsPreviewValues.locale)
        #expect(one.detail.map(plainSpaces) == "Arrives 12:30 AM, after the 11:50 PM Sat leave-by", "6.1: each time's weekday is decided on its own")
        func onSunday(_ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: sunday.year, month: sunday.month, day: sunday.day, hour: hour, minute: 0)))
        }
        let late = DayPaneFlag.NoRest(freedAt: try onSunday(9), freed: .arrival, against: .dayStart, againstAt: try onSunday(8), zone: zone)
        let start = CostsFormat.flag(.noRest(late), deviceZone: zone, paneDay: sunday, today: montana.today, locale: CostsPreviewValues.locale)
        #expect(start.detail.map(plainSpaces) == "Arrives 9:00 AM, after the 8:00 AM day start")
        #expect(plainSpaces(start.spoken) == "No rest, Arrives 9:00 AM, after the 8:00 AM day start")
    }

    /// One pane, one clock: on a 24-hour clock the flags' times read as Leave and Arrive do.
    @Test func aTwentyFourHourClockReadsTheSameInFlagsAndPairs() throws {
        let clock24 = Locale(identifier: "en_US@hours=h23")
        let pane = CostsPreviewValues.everyFlag().pane(1).values(locale: clock24)
        #expect(plainSpaces(pane.facts[0].value) == "06:40" && plainSpaces(pane.facts[1].value) == "22:25")
        #expect(pane.flags.map { plainSpaces($0.title) }.contains("Leaves before 08:00"))
        #expect(pane.flags.map { plainSpaces($0.title) }.contains("Arrives after 22:00"))
        #expect(pane.flags[1].detail.map(plainSpaces) == "Arrives 07:10, after the 06:40 leave-by")
    }

    /// The route line: where the day leaves from to its last stop; the last stop alone where nothing is left from; none with no stops.
    @Test func theRouteLineNamesWhereTheDayRunsFromAndTo() {
        let montana = CostsPreviewValues.montana
        var facts = montana.schedule[0]
        func route() -> String? {
            CostsFormat.dayPane(facts, montana.days[0], deviceZone: CostsPreviewValues.deviceZone, today: montana.today, locale: CostsPreviewValues.locale).route
        }
        #expect(route() == "Great Falls → Lodge at Whitefish Lake")
        facts.routeFrom = nil
        #expect(route() == "Lodge at Whitefish Lake")
        facts.routeTo = nil
        #expect(route() == nil)
    }

    /// 2.5 States: a time or a duration still to come is "–", and VoiceOver says "no data", never "dash".
    @Test func anUnknownFigureIsADashSpokenAsNoData() {
        let montana = CostsPreviewValues.montana
        var facts = montana.schedule[1]
        facts.leave = nil
        facts.arrive = nil
        let pane = CostsFormat.dayPane(facts, montana.days[1], deviceZone: CostsPreviewValues.deviceZone, today: montana.today,
                                       locale: CostsPreviewValues.locale)
        #expect(pane.facts.prefix(2).map(\.value) == ["–", "–"])
        #expect(pane.facts.prefix(2).map(\.spoken) == ["Leave, no data", "Arrive about, no data"] as [String?])
        #expect(pane.facts[6].spoken == "Lodging, no data", "the model's own sentence for its dash")
    }

    /// DESIGN 9: each pair is one sentence with its figures in words; Summary's pane is "Day 2, Sunday, June 13", its figures its value
    /// then its hint, "Shows Day 2 in the trip".
    @Test func theDayPaneIsSpokenInWords() {
        let pane = CostsPreviewValues.montana.pane(1).values(locale: CostsPreviewValues.locale)
        #expect(pane.facts[2].spoken == "Driving, 5 hours 3 minutes")
        #expect(pane.facts[3].spoken == "Distance, 267.8 miles", "the model's distanceSpoken")
        #expect(pane.facts[4].spoken == "Stops, 3, 1 skipped")
        #expect(pane.facts[5].spoken == "Fuel, 26 dollars 2 cents, 8.4 gallons", "R12-8: a pair names no price")
        #expect(pane.spoken == "Day 2, Sunday, June 13" && pane.hint == "Shows Day 2 in the trip")
        #expect(plainSpaces(pane.spokenFigures) == "Leave, 8:00 AM. Arrive about, 12:18 PM PDT. Driving, 5 hours 3 minutes. "
                + "Distance, 267.8 miles. Stops, 3, 1 skipped. Fuel, 26 dollars 2 cents, 8.4 gallons. "
                + "Lodging, no data. Day total, 26 dollars 2 cents")
        let gallery = CostsPreviewValues.everyFlag().pane(1).values(locale: CostsPreviewValues.locale)
        #expect(plainSpaces(gallery.spokenFigures).hasSuffix("Arrives after 10:00 PM. No place to stay. Drives estimated"), "the flags follow the figures")
    }

    // MARK: A drive row's fuel lines

    /// 6.6 order 4: an unpriced leg's row offers Add Price; a priced one, one whose price is being found, and one with no vehicle do not.
    @Test func anUnpricedLegsRowOffersAddPriceAndAPricedOneDoesNot() {
        let unpriced = CostsPreviewValues.partlyPriced.driveFuel[4], priced = CostsPreviewValues.partlyPriced.driveFuel[3]
        #expect(unpriced.fuelLine == "2.3 gal · no price" && DriveFuelLines(unpriced, onAddPrice: {}).offersAddPrice)
        #expect(priced.fuelLine == "3.3 gal · $10.22 at $3.098" && !DriveFuelLines(priced, onAddPrice: {}).offersAddPrice)
        let finding = CostsPreviewValues.finding.driveFuel[0]
        #expect(finding.sourceLine == CostsWords.findingRegionalPrice && !DriveFuelLines(finding, onAddPrice: {}).offersAddPrice)
        let none = CostsPreviewValues.noVehicle.driveFuel[0]
        #expect(none.fuelLine == nil && !DriveFuelLines(none, onAddPrice: {}).offersAddPrice, "no vehicle: no fuel lines (4.4)")
    }
}
