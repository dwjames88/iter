import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// Thursday 10 December on the Canyon Country trip (SAMPLE-DATA section 4; wireframes 06 and 10): every row type of DESIGN 4.4
/// on its spine, with the times and the durations between them as displayed.
@MainActor
@Suite(.serialized) struct TimelineSnapshotTests {
    private typealias S = Sample

    /// Leave Lodging in Moab to Delicate Arch: the leave, the drive, the margin, the walk, the set up, the stop, the spare.
    private struct Thursday: View {
        var body: some View {
            let z = S.denver
            VStack(alignment: .leading, spacing: 0) {
                LeaveRow(leaveBy: S.at(10, 6, 8, 35), zone: z, title: "Leave Lodging in Moab", detail: .latestTimeToLeave, spine: .start)
                DriveRow(leave: S.at(10, 6, 8, 35), park: S.at(10, 6, 46, 57), meters: 44_800, basis: "Estimated")
                ParkRow(park: S.at(10, 6, 46, 57), next: S.at(10, 6, 55, 47), zone: z)
                WalkInRow(arriveBy: S.at(10, 6, 55, 47), setUpBy: S.at(10, 7, 5, 47), zone: z)
                SetUpRow(setUpBy: S.at(10, 7, 5, 47), windowStart: S.at(10, 7, 25, 47), zone: z)
                StopRow(windowStart: S.at(10, 7, 25, 47), zone: z, number: 6, name: "Mesa Arch", windowName: "Sunrise", windowDetail: "until 8:07\u{202F}AM",
                        chip: S.chip(.goldenMorning, S.at(10, 7, 25, 47), 82, band: .great, confidence: .medium))
                SpareRow(freeAt: S.at(10, 8, 7, 6), leaveBy: S.at(10, 13, 57, 28), zone: z)
                LeaveRow(leaveBy: S.at(10, 13, 57, 28), zone: z, title: "Leave Mesa Arch", detail: .status(.fits))
                DriveRow(leave: S.at(10, 13, 57, 28), park: S.at(10, 14, 54, 4), meters: 66_000, basis: "Estimated")
                ParkRow(park: S.at(10, 14, 54, 4), next: S.at(10, 15, 4, 44), zone: z)
                WalkInRow(arriveBy: S.at(10, 15, 4, 44), setUpBy: S.at(10, 15, 54, 44), zone: z)
                SetUpRow(setUpBy: S.at(10, 15, 54, 44), windowStart: S.at(10, 16, 14, 44), zone: z)
                StopRow(windowStart: S.at(10, 16, 14, 44), zone: z, number: 7, name: "Delicate Arch", windowName: "Golden hour", windowDetail: "sunset 4:56\u{202F}PM",
                        chip: S.chip(.goldenEvening, S.at(10, 16, 14, 44), 77, band: .great, confidence: .high), spine: .end)
            }
            .frame(width: 370, alignment: .leading)
        }
    }

    /// The other rows: statuses, lodging, flexible and overnight stops, the transfer, a stop with a long window line.
    private struct Others: View {
        var body: some View {
            let z = S.denver
            VStack(alignment: .leading, spacing: 0) {
                LeaveRow(leaveBy: S.at(10, 5, 2), zone: z, title: "Leave Sunset Point", detail: .status(.tight(spare: 240)), spine: .start)
                LeaveRow(leaveBy: S.at(10, 9, 30), zone: z, title: "Leave Goblin Valley", detail: .status(.doesNotFit(short: 540)))
                LeaveRow(leaveBy: S.at(10, 12, 44), zone: z, title: "Leave Delicate Arch", detail: .noFixedArrival, dayWord: "Fri")
                DriveRow(leave: S.at(10, 12, 44), park: S.at(10, 14, 50), meters: 121_000, basis: "Typical traffic")
                ParkRow(park: S.at(10, 14, 50), next: nil, zone: z, hasWalkIn: false)
                PlaceStopRow(time: TimelineTime("5:19\u{202F}PM", prefix: "about"), symbol: "fuelpump.fill", title: "Fuel in Hanksville",
                             subtitle: "no fixed time · 20 min stop")
                PlaceStopRow(time: TimelineTime(S.at(10, 21, 30), zone: z, locale: Locale(identifier: "en_US")), title: "Lodging in Moab · by 9:30\u{202F}PM")
                PlaceStopRow(time: TimelineTime("9:22\u{202F}PM"), title: "Lodging in Moab", subtitle: "Overnight") {
                    Text("Find Hotels").font(IterFont.footnote.weight(.semibold)).foregroundStyle(IterTone.accentEmphasis)
                }
                TransferRow(transfer: TripText.Transfer(rule: .morning, leaveBy: S.at(10, 6, 8), zone: z), today: S.today, title: "Leave Lodging in Moab",
                            spine: .through, onChoose: { _ in })
                StopRow(windowStart: S.at(10, 16, 14), zone: z, number: 8, name: "Goblin Valley State Park Overlook", windowName: "Golden hour",
                        windowDetail: "sunset 4:56\u{202F}PM",
                        chip: S.chip(.goldenEvening, S.at(10, 16, 14), 100, state: [.lowConfidence], band: .epic, confidence: .low), spine: .end)
            }
            .frame(width: 370, alignment: .leading)
        }
    }

    /// Leave Mesa Arch (SAMPLE-DATA section 4): 4:14 PM − 20 min − 50 min − 10 min − 57 min = 1:57 PM, free at 8:07 AM, spare 5 h 50 min.
    private struct Arithmetic: View {
        var body: some View {
            let z = S.denver
            ModuleCard(title: "Leave Mesa Arch") {
                LeaveArithmetic(.init(windowStart: S.at(10, 16, 14, 44), setUp: 20 * 60, walkIn: 50 * 60, margin: 10 * 60 + 40, marginRule: "5 min + 10% of the drive",
                                      drive: 56 * 60 + 36, leaveBy: S.at(10, 13, 57, 28), freeAt: S.at(10, 8, 7, 6), freeReason: "the sunrise window ends", zone: z))
            }
            .frame(width: 330)
        }
    }

    @Test func arithmetic() async throws {
        try await ComponentSnapshot.assertMatches(Arithmetic(), name: "timeline-arithmetic", size: CGSize(width: 362, height: 300), axHeightScale: 2.6)
    }

    @Test func thursday() async throws {
        try await ComponentSnapshot.assertMatches(Thursday(), name: "timeline-thursday", size: CGSize(width: 402, height: 640), axHeightScale: 3.4)
    }

    @Test func otherRows() async throws {
        try await ComponentSnapshot.assertMatches(Others(), name: "timeline-others", size: CGSize(width: 402, height: 720), axHeightScale: 3.4)
    }

    /// The lane holds the widest time the clock can show: "10:40 AM" in `body` semibold, never shortened.
    @Test func theLaneHoldsTheWidestTime() {
        let w12 = TimelineMetrics.laneWidth(timeStyle: .twelveHour), w24 = TimelineMetrics.laneWidth(timeStyle: .twentyFourHour)
        #if os(macOS)
        #expect(abs(w12 - 60) <= 4 && abs(w24 - 42) <= 4, "Mac lane 12-hour \(w12), 24-hour \(w24)")
        #else
        #expect(abs(w12 - 76) <= 4 && abs(w24 - 52) <= 4, "iOS lane 12-hour \(w12), 24-hour \(w24)")
        #endif
        #expect(w12 > w24 + 10)
    }

    /// VoiceOver reads a leave and its drive as one element (DESIGN 4.4).
    @Test func aLegIsOneSpokenSentence() {
        let us = Locale(identifier: "en_US")
        let said = TimelineSpeech.leg(leaveTitle: "Leave Mesa Arch", leaveBy: S.at(10, 13, 57, 28), zone: S.denver, destination: "Delicate Arch",
                                      driveSeconds: 57 * 60, marginSeconds: 10 * 60, detail: .status(.fits), locale: us)
        #expect(said.replacingOccurrences(of: "\u{202F}", with: " ") == "Leave Mesa Arch by 1:57 PM. Drive 57 minutes to Delicate Arch, with a 10 minute margin. Fits.")
    }

    /// Each row's time is the time above it plus the duration shown between them (DESIGN 6.1, acceptance 1).
    @Test func durationsAreTheDifferenceOfTheTimesAsDisplayed() {
        #expect(TripText.shownSeconds(from: S.at(10, 6, 8, 35), to: S.at(10, 6, 46, 57)) == 38 * 60)     // the engine's 38 min 22 s
        #expect(TripText.shownSeconds(from: S.at(10, 6, 46, 57), to: S.at(10, 6, 55, 47)) == 9 * 60)     // the engine's 8 min 50 s
        #expect(TripText.shownSeconds(from: S.at(10, 8, 7, 6), to: S.at(10, 13, 57, 28)) == (5 * 60 + 50) * 60)
        // The trip's driving: 7 + 133 + 188 + 22 + 38 + 57 + 126 + 24 minutes, 9 h 55 min; the engine's sum is 9 h 57 min.
        let shown: [TimeInterval] = [7, 133, 188, 22, 38, 57, 126, 24].map { $0 * 60 }
        #expect(TimeText.shortDuration(TripText.total(of: shown), locale: Locale(identifier: "en_US")) == "9 h 55 min")
        // The day's: 38 + 57 = 1 h 35 min.
        #expect(TimeText.shortDuration(TripText.total(of: [38 * 60, 57 * 60]), locale: Locale(identifier: "en_US")) == "1 h 35 min")
    }
}
