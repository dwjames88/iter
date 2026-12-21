import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// The light bar (DESIGN 4.5): the sun form with the stop windows outlined and the now tick, the hours form, and none.
@MainActor
@Suite(.serialized) struct LightBarSnapshotTests {
    private typealias S = Sample

    private struct Gallery: View {
        var body: some View {
            let day = S.lightDay(8)
            let window = [TimeSpan(start: S.at(8, 7, 24, 9), end: S.at(8, 8, 5, 21)), TimeSpan(start: S.at(8, 16, 17), end: S.at(8, 16, 58))]
            VStack(alignment: .leading, spacing: 22) {
                Text("Sun labels, windows, now (today)").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                LightBar(day: day, windows: window, now: S.at(8, 12, 12), labels: .sun(sunrise: S.at(8, 7, 24), sunset: S.at(8, 16, 58)),
                         summary: "Light on Tuesday, December 8. Sunrise 7:24 AM, golden hour until 8:05 AM. Sunset 4:58 PM.")
                Text("Hours labels, no now (another day)").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                LightBar(day: day, windows: [window[0]], labels: .hours, summary: "Light on Tuesday, December 8.")
                Text("No labels (Go)").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                LightBar(day: day, windows: [window[1]], now: S.at(8, 16, 30), labels: .none, summary: "Light on Tuesday, December 8.")
                Text("Trip day: the stops' own events (Thu 10 Dec)").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                LightBar(day: S.lightDay(10), windows: [TimeSpan(start: S.at(10, 7, 25, 47), end: S.at(10, 8, 7, 6)), TimeSpan(start: S.at(10, 16, 14, 44), end: S.at(10, 16, 56, 21))],
                         labels: .sun(sunrise: S.at(10, 7, 25), sunset: S.at(10, 16, 56)), summary: "Light on Thursday, December 10.")
                Text("Narrow panel (200 pt): the sun labels only").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                LightBar(day: day, windows: [window[0]], labels: .sunOnly(sunrise: S.at(8, 7, 24), sunset: S.at(8, 16, 58)), summary: "Light on Tuesday, December 8.")
                    .frame(width: 200)
            }
            .frame(width: 340, alignment: .leading)
        }
    }

    @Test func gallery() async throws {
        try await ComponentSnapshot.assertMatches(Gallery(), name: "light-bar", size: CGSize(width: 380, height: 500), axHeightScale: 1.8)
    }

    @Test func nowIsDrawnOnlyOnTheBarsOwnDay() {
        let day = S.lightDay(8)
        #expect(day.start <= S.at(8, 12, 12) && S.at(8, 12, 12) < day.end)
        #expect(!(day.start <= S.at(9, 12, 12) && S.at(9, 12, 12) < day.end))
    }
}
