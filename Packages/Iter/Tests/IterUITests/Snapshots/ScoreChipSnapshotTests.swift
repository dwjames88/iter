import CoreGraphics
import Foundation
import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// The redesign's score chip (DESIGN 4.1) in every size and state, on the paper ground, in the variants of
/// `SnapshotVariant.standard`: light, dark, Increase Contrast, AX3, and the 24-hour clock beside the 12-hour one.
@MainActor
@Suite(.serialized) struct ScoreChipSnapshotTests {
    private static let utc = TimeZone(identifier: "UTC")!
    private static func at(_ h: Int, _ m: Int) -> Date { LocalDay(year: 2026, month: 12, day: 8).at(hour: h, minute: m, in: utc) }

    /// Every size at scores along the ramp, then the states of the table in 4.1.
    private struct Gallery: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                ForEach([ScoreChip.Size.large, .regular, .compact], id: \.self) { size in
                    FlowLayout(spacing: 10) {
                        ForEach([0, 31, 58, 100], id: \.self) { s in
                            ScoreChip(kind: .goldenMorning, time: at(10, 40), zone: utc, score: s, size: size)
                        }
                    }
                }
                Text("States").font(IterFont.footnote.weight(.semibold)).foregroundStyle(IterTone.secondary)
                FlowLayout(spacing: 14) {
                    ScoreChip(kind: .goldenMorning, time: at(7, 26), zone: utc, score: 85, size: .regular)
                    ScoreChip(kind: .goldenMorning, time: at(7, 26), zone: utc, score: 75, size: .regular, state: .lowConfidence)
                    ScoreChip(kind: .goldenEvening, time: at(16, 17), zone: utc, score: 71, size: .regular, state: .stale)
                }
                FlowLayout(spacing: 14) {
                    ScoreChip(kind: .goldenMorning, time: at(7, 24), zone: utc, score: nil, size: .regular, state: .noForecast)
                    ScoreChip(kind: .goldenMorning, time: at(7, 24), zone: utc, score: nil, size: .regular, state: .loading)
                    ScoreChip(kind: .goldenMorning, time: at(7, 24), zone: utc, score: 58, size: .regular, state: .selected)
                }
                FlowLayout(spacing: 14) {
                    ScoreChip(kind: .blueEvening, time: at(17, 3), zone: utc, score: 74, size: .compact, state: .lowConfidence)
                    ScoreChip(kind: .night, time: at(18, 40), zone: utc, score: 44, size: .compact, state: .stale)
                    ScoreChip(kind: .goldenMorning, time: at(7, 24), zone: utc, score: nil, size: .compact, state: .noForecast)
                    ScoreChip(kind: .goldenMorning, time: at(7, 24), zone: utc, score: 58, size: .large, state: [.lowConfidence, .stale])
                }
                Text("A column: one width, scores aligned").font(IterFont.footnote.weight(.semibold)).foregroundStyle(IterTone.secondary)
                VStack(alignment: .trailing, spacing: 6) {
                    ForEach(Array([(16, 14, 31), (7, 24, 58), (10, 40, 8), (16, 20, 100)].enumerated()), id: \.offset) { _, row in
                        let (h, m, s) = row
                        ScoreChip(kind: h < 12 ? .goldenMorning : .goldenEvening, time: at(h, m), zone: utc, score: s, size: .regular)
                    }
                }
            }
            .frame(width: 700, alignment: .leading)
        }
    }

    @Test func gallery() async throws {
        try await ComponentSnapshot.assertMatches(Gallery(), name: "score-chip", size: CGSize(width: 740, height: 640), axHeightScale: 1.6)
    }
}
