import Foundation
import IterFeatures
import IterModel
import Testing
@testable import IterScreens

/// The one copy of a pane's word that the voice core (IterFeatures, which cannot reach IterScreens) keeps, checked against the pane: the Day pane's
/// Stops pair. The voice's `VoiceText.stops(_:skipped:)` says "3 stops, 1 skipped" where the pane's pair is read "Stops, 3, 1 skipped"
/// (`CostsFormat.dayPane`, whose caption is `CostsWords.skipped`); five inputs, so a word of the copy that moves from the pane's fails here.
@MainActor
@Suite struct TripAIVoiceCrossChecksTests {
    @Test(arguments: [(3, 0), (1, 1), (0, 2), (5, 3), (12, 0)])
    func theStopsPhraseIsThePanesStopsPair(_ stops: Int, _ skipped: Int) throws {
        let montana = CostsPreviewData.montana()
        var schedule = montana.schedule[1]
        schedule.stops = stops
        schedule.skipped = skipped
        let costs = DayCostValues(dayIndex: 1, distance: "267.8 mi", distanceSpoken: "267.8 miles", fuel: CostPairValue(label: "Fuel", value: "–", caption: nil, spoken: "Fuel, no data"),
                                  lodging: CostPairValue(label: "Lodging", value: "–", caption: nil, spoken: "Lodging, no data"),
                                  dayTotal: CostPairValue(label: "Day total", value: "–", caption: nil, spoken: "Day total, no data"), gasLine: nil,
                                  noPlaceToStay: false, drivesEstimated: false, drivingMinutes: 303, driving: "5 h 3 min", drivingSpoken: "5 hours 3 minutes")
        let pane = CostsFormat.dayPane(schedule, costs, deviceZone: TimeZone(identifier: "America/Denver")!, today: schedule.date,
                                       locale: Locale(identifier: "en_US"))
        let fact = try #require(pane.facts.first { $0.label == CostsWords.stops })
        let caption = skipped > 0 ? CostsWords.skipped("\(skipped)") : nil
        #expect(fact.value == "\(stops)" && fact.caption == caption)
        #expect(fact.spoken == ["Stops", "\(stops)", caption].compactMap { $0 }.joined(separator: ", "))
        // Siri: the pane's count and the pane's caption, with the noun the count takes.
        let said = VoiceText.stops(stops, skipped: skipped)
        #expect(said.hasPrefix("\(fact.value) stop"), "\(said)")
        #expect(said.hasSuffix(caption.map { ", \($0)" } ?? (stops == 1 ? "stop" : "stops")), "\(said)")
        #expect(caption == nil || said.components(separatedBy: ", ").last == caption)
    }
}
