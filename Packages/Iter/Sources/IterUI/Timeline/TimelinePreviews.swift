import IterModel
import SwiftUI

#Preview("Timeline, Thursday") {
    let z = PreviewSamples.denver
    func t(_ h: Int, _ m: Int, _ s: Int = 0) -> Date { PreviewSamples.at(10, h, m, s) }
    return ScrollView {
        VStack(alignment: .leading, spacing: 0) {
            LeaveRow(leaveBy: t(6, 8, 35), zone: z, title: "Leave Lodging in Moab", detail: .latestTimeToLeave, spine: .start)
            DriveRow(leave: t(6, 8, 35), park: t(6, 46, 57), meters: 44_800, basis: "Estimated")
            ParkRow(park: t(6, 46, 57), next: t(6, 55, 47), zone: z)
            WalkInRow(arriveBy: t(6, 55, 47), setUpBy: t(7, 5, 47), zone: z)
            SetUpRow(setUpBy: t(7, 5, 47), windowStart: t(7, 25, 47), zone: z)
            StopRow(windowStart: t(7, 25, 47), zone: z, number: 6, name: "Mesa Arch", windowName: "Sunrise", windowDetail: "until 8:07 AM",
                    chip: PlaceRowView.Chip(kind: .goldenMorning, time: t(7, 25, 47), zone: z, score: 82))
            SpareRow(freeAt: t(8, 7, 6), leaveBy: t(13, 57, 28), zone: z)
            LeaveRow(leaveBy: t(13, 57, 28), zone: z, title: "Leave Mesa Arch", detail: .status(.fits), spine: .end)
        }
        .padding()
    }
}
