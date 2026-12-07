import IterModel
import SwiftUI

private struct ScoreChipPreview: View {
    var body: some View {
        let time = PreviewSamples.at(8, 10, 40)
        VStack(alignment: .leading, spacing: 14) {
            ForEach([ScoreChip.Size.large, .regular, .compact], id: \.self) { size in
                HStack(spacing: 10) {
                    ForEach([0, 31, 58, 85, 100], id: \.self) { ScoreChip(kind: .goldenMorning, time: time, zone: PreviewSamples.denver, score: $0, size: size) }
                }
            }
            HStack(spacing: 10) {
                ScoreChip(kind: .goldenMorning, time: time, zone: PreviewSamples.denver, score: 75, state: .lowConfidence)
                ScoreChip(kind: .goldenEvening, time: time, zone: PreviewSamples.denver, score: 71, state: .stale)
                ScoreChip(kind: .goldenMorning, time: time, zone: PreviewSamples.denver, score: nil, state: .noForecast)
                ScoreChip(kind: .goldenMorning, time: time, zone: PreviewSamples.denver, score: 58, state: .selected)
            }
        }
        .padding()
    }
}

#Preview("Score chip, 12-hour, light") { ScoreChipPreview().environment(\.locale, Locale(identifier: "en_US")) }
#Preview("Score chip, 24-hour, dark") { ScoreChipPreview().environment(\.locale, Locale(identifier: "en_GB")).preferredColorScheme(.dark) }
#Preview("Score chip, AX3") { ScoreChipPreview().dynamicTypeSize(.accessibility3) }
