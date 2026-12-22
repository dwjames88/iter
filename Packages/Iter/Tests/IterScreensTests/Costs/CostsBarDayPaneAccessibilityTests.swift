import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// R6 (RULINGS-REVIEW-9): the width the widest word of `text` needs on one line, in `font` at `size`, each word laid out as the views lay
/// it out. A text whose frame is narrower than this has broken a word inside itself.
@MainActor
func costsWidestWord(in text: String, font: Font, size: DynamicTypeSize) async throws -> CGFloat {
    var widest: CGFloat = 0
    for word in text.split(whereSeparator: \.isWhitespace) {
        let ruler = Text(String(word)).font(font).fixedSize().iterProbe("ruler").environment(\.dynamicTypeSize, size)
        let frames = try await CostsSnapshot.frames(ruler, width: 2_000)
        widest = max(widest, try #require(frames.frame("ruler")).width)
    }
    return widest
}

/// The Costs bar's, the Day pane's and a drive's lines' VoiceOver sentences (DESIGN 9), from the values and words each element is given:
/// each pair one sentence with its figures in words, a dash said "no data"; a flag one sentence with its line; the title and Summary's pane
/// in words; a drive's fuel the model's sentence; every button its words. Each is built where the view takes it (the values, `CostsFormat`,
/// `DriveFuelLines.spokenLine`), and the view calls the same: no test reads a hosted tree (a package test's host has an empty one). What
/// only a run shows is for the hosted suites.
extension CostsAccessibilityTests {
    private func plainSpaces(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// The bar: each pair read as the model's sentence; Your price named by what it prices, an empty one "none entered";
    /// the source line one sentence; the Summary row's word and its two ways' hint. The words only: which element is given which word
    /// or hint is the view's, which a package test cannot read (its host has an empty accessibility tree); HC-4B-R5a/b check it.
    @Test func theCostsBarsSentences() throws {
        let values = try #require(CostsPreviewValues.montana.bar), price = try #require(values.yourPrice)
        #expect(values.fuel.spoken == "Fuel, 48 dollars 64 cents, 15.7 gallons", "R12-8, DESIGN 9: a pair names no price")
        #expect(CostsPreviewValues.montana.costsBar().pairGrid.facts.map(\.spoken) == [values.fuel.spoken, values.lodging.spoken, values.total.spoken])
        #expect(price.spokenLabel == "Gas price" && price.spokenValue == "none entered, per gallon")
        #expect(GasPriceLine(try #require(values.gasLine)).spoken == "Gas price, EIA Rocky Mountain average, week of Jun 7")
        #expect(CostsWords.summary == "Summary" && CostsWords.opensSummary == "Opens Summary")
    }

    /// No vehicle: Fuel is "Fuel, no data" and Choose Vehicle is not in its sentence (the kit reads the caption button on its own).
    @Test func noVehiclesFuelLeavesChooseVehicleToItsButton() throws {
        let fuel = try #require(CostsPreviewValues.sample.costsBar().pairGrid.facts.first)
        #expect(fuel.spoken == "Fuel, no data" && fuel.caption == CostsWords.chooseVehicle && fuel.captionIsAction)
    }

    /// The Day pane on Canyon Country's Thursday: the title in words, each pair's sentence, its two flags; then every flag with its
    /// line, on the gallery's made-up day.
    @Test func theDayPanesSentences() {
        let pane = CostsPreviewValues.sample.pane(2).values(locale: CostsPreviewValues.locale)
        #expect(pane.spoken == "Day 3, Thursday, December 10")
        #expect(pane.facts.map { plainSpaces($0.spoken ?? "") } == ["Leave, 6:08 AM", "Arrive, 2:54 PM", "Driving, 1 hour 35 minutes",
                                                                    "Distance, 68.8 miles", "Stops, 2", "Fuel, no data", "Lodging, no data",
                                                                    "Day total, no data"])
        #expect(pane.flags.map { plainSpaces($0.spoken) } == ["No place to stay", "Drives estimated"])
        let gallery = CostsPreviewValues.everyFlag().pane(1).values(locale: CostsPreviewValues.locale)
        #expect(gallery.spoken == "Day 2, Tuesday, April 11")
        #expect(gallery.flags.map { plainSpaces($0.spoken) } == ["Does not fit", "No rest, Arrives 7:10 AM, after the 6:40 AM leave-by",
                                                                 "Leaves before 8:00 AM", "Over 8 hours of driving", "Arrives after 10:00 PM",
                                                                 "No place to stay", "Drives estimated"])
    }

    /// DESIGN 9: Summary's pane is one button, "Day 2, Sunday, June 13", its figures its value, its hint "Shows Day 2 in the trip".
    @Test func summarysDayPaneIsOneSentence() {
        let pane = CostsPreviewValues.montana.pane(1, onSelectDay: {}).values(locale: CostsPreviewValues.locale)
        #expect(pane.spoken == "Day 2, Sunday, June 13" && pane.hint == "Shows Day 2 in the trip")
        #expect(pane.spokenFigures == CostsWords.sentences(pane.facts.compactMap(\.spoken)), "the day's figures, each pair's own sentence")
    }

    /// 6.6 order 4: an unpriced drive's line is read as the model's sentence, and Add Price is its own button with its words. The word is
    /// pinned here; that the button shows it is the reference `drive-fuel-lines-unpriced`'s, and what VoiceOver reads of it a hand check's.
    @Test func aDrivesFuelLineIsTheModelsSentence() {
        let unpriced = CostsPreviewValues.partlyPriced.driveFuel[4]
        #expect(unpriced.spoken == "Fuel 2.3 gallons, no price" && DriveFuelLines(unpriced, onAddPrice: {}).spokenLine == unpriced.spoken)
        #expect(CostsWords.addPrice == "Add Price")
        #expect(DriveFuelLines(CostsPreviewValues.noVehicle.driveFuel[0], onAddPrice: {}).spokenLine == nil, "no line, nothing read")
    }

    #if os(iOS)
    /// R6: at the largest text size on a 375 pt phone (the bar 343 wide inside the panel's 16 pt margins) the gas line's source keeps every
    /// word whole, one source and two: its text at least as wide as its widest word. iOS only: the Mac's type does not scale.
    @Test func theGasLinesWordsStayWholeAtTheLargestSize() async throws {
        for sample in [CostsPreviewValues.montana, CostsPreviewValues.mixed] {
            let gas = try #require(sample.bar?.gasLine)
            let frames = try await CostsSnapshot.frames(sample.costsBar().environment(\.dynamicTypeSize, .accessibility5), width: 343)
            let source = try #require(frames.frame("costs.gasSource"))
            let widest = try await costsWidestWord(in: gas.value, font: IterFont.footnote, size: .accessibility5)
            print("measured: \"\(gas.value)\" \(source.width) wide at AX5, its widest word \(widest)")
            #expect(source.width >= widest - 0.5, "\"\(gas.value)\": \(source.width) wide, its widest word \(widest)")
        }
    }
    #endif
}
