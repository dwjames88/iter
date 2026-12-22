import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// Summary's VoiceOver sentences (DESIGN 9, 2.12), tested as values: each is the model's (`source.spoken`, `row.spoken`, the legs' and
/// totals' `spoken`, `lodgingTotalSpoken`) or the Day pane's `DayPaneValues.spokenFigures`. Which element is given which sentence or hint
/// is the view's, which a package test cannot read (its host has an empty tree): the hint lines here pin words only (HC-4C-R5).
extension CostsAccessibilityTests {
    @Test func summarysSentences() throws {
        let sample = CostsPreviewValues.montana, values = try #require(sample.summary)
        let view = TripSummaryView(values, schedule: sample.schedule, deviceZone: CostsPreviewValues.deviceZone, today: sample.today,
                                   onChooseVehicle: {}, onSetBasis: { _, _ in .saved }, onCommitPrice: { _ in .saved }, onUseAverages: {},
                                   onSelectDay: { _ in }, onAddLodgingPrice: { _ in })
        #expect(CostsWords.vehicleRow == "Vehicle" && values.vehicleRowSpoken == "2023 Toyota Camry LE/SE, 32 miles per gallon combined")
        #expect(CostsWords.opensVehicles == "Opens the vehicles to choose from", "Trip Settings' Vehicle row's hint: one destination, one hint")
        #expect(CostsPreviewValues.noVehicle.summary?.vehicleRowSpoken == "Choose Vehicle")
        #expect(values.yourPrice.spokenLabel == "Gas price" && values.yourPrice.spokenValue == "none entered, per gallon")
        #expect(values.sources.map(\.spoken) == ["EIA Rocky Mountain average, week of Jun 7, 3 dollars 9.8 cents per gallon, legs 1 to 5"])
        let panes = view.panes.map { $0.values(locale: CostsPreviewValues.locale) }
        #expect(panes.map(\.spoken) == ["Day 1, Saturday, June 12", "Day 2, Sunday, June 13"])
        #expect(panes[1].spokenFigures.replacingOccurrences(of: "\u{202F}", with: " ")
                == "Leave, 8:00 AM. Arrive about, 12:18 PM PDT. Driving, 5 hours 3 minutes. Distance, 267.8 miles. Stops, 3, 1 skipped. "
                + "Fuel, 26 dollars 2 cents, 8.4 gallons. Lodging, no data. Day total, 26 dollars 2 cents")
        let table = view.byLegTable(locale: CostsPreviewValues.locale)
        #expect(table.rows.map(\.spoken) == values.legs.map { $0.spoken as String? } && table.totals?.spoken == values.legTotals.spoken)
        #expect(values.legs[0].spoken.hasSuffix("5.5 gallons at 3 dollars 9.8 cents per gallon"), "R12-8: one spoken form of a price")
        #expect(view.daysTotals.totals?.spoken == values.totals.spoken)
        #expect(view.lodging.totalSpoken == "Total, 189 dollars")
    }

    /// A stay is read as the model's sentence, its note included; an unpriced one "no price", its total "no data".
    @Test func aStayIsTheModelsSentence() throws {
        let past = try #require(CostsPreviewValues.pastTrip.summary?.lodging.first)
        #expect(past.spoken == "Lodge at Whitefish Lake, 2 nights, 378 dollars, 2 of 3 nights in this trip")
        let montana = try #require(CostsPreviewValues.montana.summary?.lodging.first)
        #expect(montana.spoken == "Lodge at Whitefish Lake, 1 night, 189 dollars")
        let unpriced = try #require(CostsPreviewValues.unpricedStay.summary)
        #expect(unpriced.lodging.first?.spoken == "Lodge at Whitefish Lake, 1 night, no price" && unpriced.lodgingTotalSpoken == "Total, no data")
    }

    #if os(iOS)
    /// R6 (RULINGS-REVIEW-9): at accessibility 3 on a 375 pt phone (Summary 343 wide inside the panel's margins), the Vehicle row's value
    /// and each priced stay's line keep every word whole: each line's frame at least as wide as its widest word. iOS only: the Mac's type
    /// does not scale.
    @Test func summarysRowsKeepTheirWordsWholeAtAccessibility3() async throws {
        let size = DynamicTypeSize.accessibility3
        for sample in [CostsPreviewValues.montana, CostsPreviewValues.pastTrip] {
            let values = try #require(sample.summary)
            let frames = try await CostsSnapshot.frames(sample.summaryView().environment(\.dynamicTypeSize, size), width: 343, height: 6_000)
            let lines = frames.names(withPrefix: "summary.vehicleLine.")
            #expect(!lines.isEmpty, "the vehicle's lines drawn")
            for name in lines {
                let text = String(name.dropFirst("summary.vehicleLine.".count))
                let width = try #require(frames.frame(name)).width
                let widest = try await costsWidestWord(in: text, font: IterFont.body, size: size)
                print("measured: Vehicle \"\(text)\" \(width) wide at AX3, its widest word \(widest)")
                #expect(width >= widest - 0.5, "Vehicle \"\(text)\": \(width) wide, its widest word \(widest)")
            }
            let stay = try #require(values.lodging.first), line = try #require(frames.frame("lodging.line"))
            let widest = try await costsWidestWord(in: stay.line, font: IterFont.body, size: size)
            print("measured: Lodging \"\(stay.line)\" \(line.width) wide at AX3, its widest word \(widest)")
            #expect(line.width >= widest - 0.5, "Lodging \"\(stay.line)\": \(line.width) wide, its widest word \(widest)")
        }
    }
    #endif
}
