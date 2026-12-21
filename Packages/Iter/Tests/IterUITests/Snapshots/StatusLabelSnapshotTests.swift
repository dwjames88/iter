import SwiftUI
import Testing

@testable import IterUI

/// The status vocabulary of DESIGN 6.3 as `StatusLabel`: a symbol, a word and a role colour, at `footnote` (timeline rows) and
/// `headline` (the Go tray and the Lock Screen).
@MainActor
@Suite(.serialized) struct StatusLabelSnapshotTests {
    private static let words: [[StatusWord]] = [
        [.fits, .tight(spare: 240), .doesNotFit(short: 540)],
        [.onTime, .nearlyTime, .leaveNow, .late(by: 360), .missed, .atStop],
        [.withTraffic, .typicalTraffic, .estimatedNoRoadRoute, .sample],
        [.quickForecast, .stale(asOf: "6:29\u{202F}AM"), .offline(lastUpdate: "12:41\u{202F}PM"), .noForecast, .outOfCoverage],
        [.confidence(.low), .confirmed(sources: 2), .singleSource, .saved, .didNotAnswer(source: "Wikipedia"), .notSetUp(source: "Google")],
    ]

    private struct Gallery: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Array(StatusLabelSnapshotTests.words.enumerated()), id: \.offset) { _, group in
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(group, id: \.self) { StatusLabel($0, locale: Locale(identifier: "en_US")) }
                    }
                }
                Text("Go tray, headline").font(IterFont.footnote).foregroundStyle(.secondary)
                StatusLabel(.nearlyTime, size: .headline, locale: Locale(identifier: "en_US"))
                StatusLabel(.late(by: 360), size: .headline, locale: Locale(identifier: "en_US"))
                StatusLabel(.onTime, size: .headline, locale: Locale(identifier: "en_US"))
            }
            .frame(width: 330, alignment: .leading)
        }
    }

    @Test func vocabulary() async throws {
        try await ComponentSnapshot.assertMatches(Gallery(), name: "status-label", size: CGSize(width: 370, height: 760), axHeightScale: 3.2)
    }

    @Test func everyRoleHasItsOwnSymbolAndTheWordsAreTheList() {
        #expect(Set(StatusLabel.Role.allCases.map(\.symbol)).count == 4)
        #expect(StatusLabel.Role.ok.symbol == "checkmark.circle" && StatusLabel.Role.warning.symbol == "exclamationmark.triangle")
        #expect(StatusLabel.Role.danger.symbol == "xmark.octagon" && StatusLabel.Role.info.symbol == "info.circle")
        let us = Locale(identifier: "en_US")
        #expect(plainSpaces(StatusWord.tight(spare: 240).text(locale: us)) == "Tight · 4 min spare")
        #expect(plainSpaces(StatusWord.doesNotFit(short: 540).text(locale: us)) == "Does not fit · short 9 min")
        #expect(plainSpaces(StatusWord.late(by: 360).text(locale: us)) == "Late · 6 min")
        #expect(StatusWord.fits.role == .ok && StatusWord.tight(spare: 1).role == .warning && StatusWord.missed.role == .danger && StatusWord.noForecast.role == .info)
    }
}
