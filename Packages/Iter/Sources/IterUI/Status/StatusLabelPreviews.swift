import SwiftUI

#Preview("Status labels") {
    VStack(alignment: .leading, spacing: 8) {
        StatusLabel(.fits)
        StatusLabel(.tight(spare: 240))
        StatusLabel(.doesNotFit(short: 540))
        StatusLabel(.estimatedNoRoadRoute)
        StatusLabel(.noForecast)
        StatusLabel(.nearlyTime, size: .headline)
    }
    .padding()
}
