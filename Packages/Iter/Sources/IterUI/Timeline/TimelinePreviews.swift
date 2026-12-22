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

#Preview("Timeline, a road day") {
    let mountain = PreviewSamples.denver
    let pane = LocalDay(year: 2026, month: 12, day: 10)
    func t(_ h: Int, _ m: Int) -> Date { PreviewSamples.at(10, h, m) }
    return ScrollView {
        VStack(alignment: .leading, spacing: 0) {
            LeaveRow(leaveBy: t(8, 0), zone: mountain, title: "Leave Lodge at Whitefish Lake", detail: .dayStart, paneDay: pane, spine: .start)
            DriveRow(leave: t(8, 0), park: t(9, 37), distance: .tenths(896, .miles), basis: "Sample", hasLines: true)
            DriveLinesRow { DriveLine("2.8 gal · $8.67 at $3.098") }
            PlaceStopRow(time: TimelineTime(instant: t(9, 37), zone: mountain, prefix: "about"), number: 3, symbol: "fuelpump.fill", title: "Libby",
                         subtitle: "no fixed time · 15 min stop")
            LeaveRow(leaveBy: t(9, 52), zone: mountain, title: "Leave Libby", detail: .noFixedArrival, paneDay: pane)
            SkippedStopRow(name: "Kootenai Falls")
            DriveRow(leave: t(9, 52), park: t(11, 53), distance: .tenths(1053, .miles), basis: "Sample", hasLines: true)
            DriveLinesRow {
                VStack(alignment: .leading, spacing: 0) {
                    DriveLine("3.3 gal · $10.22 at $3.098")
                    DriveLine("Enters PDT (−1 h)")
                }
            }
            PlaceStopRow(time: TimelineTime(instant: t(11, 53), zone: mountain, prefix: "about"), number: 4, symbol: "mappin", title: "Sandpoint",
                         subtitle: "no fixed time", spine: .end)
        }
        .timelineColumn()
        .padding()
    }
}
