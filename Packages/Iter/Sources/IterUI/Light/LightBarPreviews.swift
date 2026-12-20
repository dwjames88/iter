import IterModel
import SwiftUI

#Preview("Light bar") {
    VStack(spacing: 24) {
        LightBar(day: PreviewSamples.lightDay(), windows: [TimeSpan(start: PreviewSamples.at(8, 7, 24), end: PreviewSamples.at(8, 8, 5))],
                 now: PreviewSamples.at(8, 12, 0), labels: .sun(sunrise: PreviewSamples.at(8, 7, 24), sunset: PreviewSamples.at(8, 16, 58)), summary: "Light on Tuesday, December 8.")
        LightBar(day: PreviewSamples.lightDay(), labels: .hours, summary: "Light on Tuesday, December 8.")
    }
    .padding()
}
