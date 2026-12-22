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
            PrefixedColumn(width: 370) {
                LeaveRow(leaveBy: S.at(10, 6, 8, 35), zone: z, title: "Leave Lodging in Moab", detail: .latestTimeToLeave, spine: .start)
                DriveRow(leave: S.at(10, 6, 8, 35), park: S.at(10, 6, 46, 57), meters: 44_800, basis: "Estimated")
                ParkRow(park: S.at(10, 6, 46, 57), next: S.at(10, 6, 55, 47), zone: z)
                WalkInRow(arriveBy: S.at(10, 6, 55, 47), setUpBy: S.at(10, 7, 5, 47), zone: z)
                SetUpRow(setUpBy: S.at(10, 7, 5, 47), windowStart: S.at(10, 7, 25, 47), zone: z)
                StopRow(window: .goldenMorning, start: S.at(10, 7, 25, 47), end: S.at(10, 8, 7, 6), zone: z, number: 6, name: "Mesa Arch",
                        chip: S.chip(.goldenMorning, S.at(10, 7, 25, 47), 82, band: .great, confidence: .medium))
                SpareRow(freeAt: S.at(10, 8, 7, 6), leaveBy: S.at(10, 13, 57, 28), zone: z)
                LeaveRow(leaveBy: S.at(10, 13, 57, 28), zone: z, title: "Leave Mesa Arch", detail: .status(.fits))
                DriveRow(leave: S.at(10, 13, 57, 28), park: S.at(10, 14, 54, 4), meters: 66_000, basis: "Estimated")
                ParkRow(park: S.at(10, 14, 54, 4), next: S.at(10, 15, 4, 44), zone: z)
                WalkInRow(arriveBy: S.at(10, 15, 4, 44), setUpBy: S.at(10, 15, 54, 44), zone: z)
                SetUpRow(setUpBy: S.at(10, 15, 54, 44), windowStart: S.at(10, 16, 14, 44), zone: z)
                StopRow(window: .goldenEvening, start: S.at(10, 16, 14, 44), end: S.at(10, 16, 56, 21), zone: z, number: 7, name: "Delicate Arch",
                        chip: S.chip(.goldenEvening, S.at(10, 16, 14, 44), 77, band: .great, confidence: .high), spine: .end)
            }
        }
    }

    /// The other rows: statuses, Friday's drive to a flexible stop timed backward (SAMPLE-DATA section 4, D3: 12:44 PM, 2 h 6 min, park 2:50 PM with
    /// the 18 min margin, the fuel stop at 3:08 PM with no "about"), lodging, overnight stops, the transfer, a stop with a long window line.
    private struct Others: View {
        @Environment(\.locale) private var locale

        var body: some View {
            let z = S.denver
            PrefixedColumn(width: 370) {
                LeaveRow(leaveBy: S.at(10, 5, 2), zone: z, title: "Leave Sunset Point", detail: .status(.tight(spare: 240)), spine: .start)
                LeaveRow(leaveBy: S.at(10, 9, 30), zone: z, title: "Leave Goblin Valley", detail: .status(.doesNotFit(short: 540)))
                LeaveRow(leaveBy: S.at(11, 12, 44, 13), zone: z, title: "Leave Delicate Arch", detail: .latestTimeToLeave, paneDay: LocalDay(year: 2026, month: 12, day: 10))
                DriveRow(leave: S.at(11, 12, 44, 13), park: S.at(11, 14, 50, 26), meters: 147_300, basis: "Typical traffic")
                ParkRow(park: S.at(11, 14, 50, 26), next: S.at(11, 15, 8, 3), zone: z, hasWalkIn: false)
                PlaceStopRow(time: TimelineTime(instant: S.at(11, 15, 8, 3), zone: z), symbol: "fuelpump.fill", title: "Fuel in Hanksville", subtitle: "20 min stop")
                PlaceStopRow(time: TimelineTime(instant: S.at(10, 21, 30), zone: z), title: "Lodging in Moab",
                             subtitle: "by \(TimeText.time(S.at(10, 21, 30), in: z, locale: locale))")
                PlaceStopRow(time: TimelineTime(instant: S.at(10, 21, 22), zone: z), title: "Lodging in Moab", subtitle: "Overnight") {
                    Text("Find Hotels").font(IterFont.footnote.weight(.semibold)).foregroundStyle(IterTone.accentEmphasis)
                }
                TransferRow(transfer: TripText.Transfer(rule: .morning, leaveBy: S.at(10, 6, 8), zone: z), today: S.today, title: "Leave Lodging in Moab",
                            spine: .through, onChoose: { _ in })
                StopRow(window: .blueEvening, start: S.at(10, 16, 56), end: S.at(10, 17, 26), zone: z, number: 8, name: "Goblin Valley State Park Overlook",
                        chip: S.chip(.blueEvening, S.at(10, 16, 56), 100, state: [.lowConfidence], band: .epic, confidence: .low), spine: .end)
            }
        }
    }

    /// A stop module with and without the terrain line (DESIGN 4.4, E24): Delicate Arch on Thu 10 Dec, where the ridge ends direct light at
    /// 4:46 PM, 10 min before sunset ("Golden hour · until 4:46 PM"), and Mesa Arch, where it hides the first 9 min of the sunrise window (7:25 to 7:34 as displayed).
    private struct Terrain: View {
        var body: some View {
            let z = S.denver
            PrefixedColumn(width: 370) {
                StopRow(window: .goldenMorning, start: S.at(10, 7, 25, 47), end: S.at(10, 8, 7, 6), zone: z, number: 6, name: "Mesa Arch",
                        chip: S.chip(.goldenMorning, S.at(10, 7, 25, 47), 82, band: .great, confidence: .medium), spine: .start)
                StopRow(window: .goldenMorning, start: S.at(10, 7, 25, 47), end: S.at(10, 8, 7, 6), zone: z, number: 6, name: "Mesa Arch",
                        chip: S.chip(.goldenMorning, S.at(10, 7, 25, 47), 82, band: .great, confidence: .medium), terrainNote: "Ridge hides the first 9 min")
                StopRow(window: .goldenEvening, start: S.at(10, 16, 14, 44), end: S.at(10, 16, 46), zone: z, number: 7, name: "Delicate Arch",
                        chip: S.chip(.goldenEvening, S.at(10, 16, 14, 44), 77, band: .great, confidence: .high), terrainNote: "Ridge hides the last 10 min", spine: .end)
            }
        }
    }

    @Test func terrainLine() async throws {
        try await ComponentSnapshot.assertMatches(Terrain(), name: "timeline-terrain", size: CGSize(width: 402, height: 420), axHeightScale: 3.2)
    }

    /// The terrain line adds 18 [14] to the stop row (80 to 98 [58 to 72]); its symbol is `mountain.2` at 12 pt [10], 4 pt before the text.
    @Test func theTerrainLineGrowsTheStop() async throws {
        let probe = try await Measure.frames(Terrain(), width: 370, height: 700)
        let without = probe.rect("r0.row"), with = probe.rect("r1.row"), module = probe.rect("r1.module"), window = probe.rect("r1.window"), note = probe.rect("r1.terrain")
        #if os(iOS)
        #expect(with.height >= 98 - 0.1 && without.height >= 80 - 0.1, "rows \(without.height) and \(with.height), designer 80 and 98")
        #else
        #expect(with.height >= 72 - 0.1 && without.height >= 58 - 0.1, "rows \(without.height) and \(with.height), designer 58 and 72")
        #endif
        #expect(with.height > without.height + 12, "the terrain line grows the row: \(without.height) -> \(with.height)")
        #expect(note.minY >= window.maxY - 0.5 && note.minX == window.minX, "the note is under the window line: \(note) \(window)")
        #expect(note.maxX <= module.maxX - TimelineMetrics.stopPadding + 0.5, "the note stays inside the module")
        print("TERRAIN rows", without.height, "->", with.height, "module", probe.rect("r0.module").height, "->", module.height, "note", note.height)
    }

    /// Leave Mesa Arch (SAMPLE-DATA section 4): 4:14 PM − 20 min − 50 min − 10 min − 57 min = 1:57 PM, free at 8:07 AM, spare 5 h 50 min.
    private struct Arithmetic: View {
        var body: some View {
            let z = S.denver
            ModuleCard(title: "Leave Mesa Arch") {
                LeaveArithmetic(.init(windowStart: S.at(10, 16, 14, 44), setUp: 20 * 60, walkIn: 50 * 60, margin: 10 * 60, marginRule: "5 min + 10% of the drive",
                                      drive: 57 * 60, leaveBy: S.at(10, 13, 57, 28), freeAt: S.at(10, 8, 7, 6), freeReason: "the sunrise window ends", zone: z))
            }
            .frame(width: 330)
        }
    }

    @Test func arithmetic() async throws {
        try await ComponentSnapshot.assertMatches(Arithmetic(), name: "timeline-arithmetic", size: CGSize(width: 362, height: 300), axHeightScale: 2.6)
    }

    /// A leg whose drive is being worked out (DESIGN 2.5 States: "–:––" in the lane of Leave and Park, "Working out the drive…" with the row's
    /// height kept, Walk in and Set up with their times), then a leg with its arithmetic opened under the Leave row (the iPhone's form,
    /// DESIGN 4.4), then Add Stop on the spine at the day's end (a dashed plus on the spine's centre, the label on the content edge).
    private struct LoadingAndAddStop: View {
        var body: some View {
            let z = S.denver
            PrefixedColumn(width: 370) {
                LeaveRow(time: TimelineTime("–:––"), title: "Leave Lodging in Moab", spine: .start)
                DriveRow()
                ParkRow(time: TimelineTime("–:––", weight: .quiet))
                WalkInRow(arriveBy: S.at(10, 6, 55, 47), setUpBy: S.at(10, 7, 5, 47), zone: z)
                SetUpRow(setUpBy: S.at(10, 7, 5, 47), windowStart: S.at(10, 7, 25, 47), zone: z)
                LeaveRow(leaveBy: S.at(10, 13, 57, 28), zone: z, title: "Leave Mesa Arch", detail: .status(.fits), action: {})
                TimelineDetailRow {
                    LeaveArithmetic(.init(windowStart: S.at(10, 16, 14, 44), setUp: 20 * 60, walkIn: 50 * 60, margin: 10 * 60, marginRule: "5 min + 10% of the drive",
                                          drive: 57 * 60, leaveBy: S.at(10, 13, 57, 28), freeAt: S.at(10, 8, 7, 6), freeReason: "the sunrise window ends", zone: z))
                        .padding(.vertical, 8)
                }
                DriveRow(leave: S.at(10, 13, 57, 28), park: S.at(10, 14, 54, 4), meters: 66_000, basis: "Estimated")
                ParkRow(park: S.at(10, 14, 54, 4), next: S.at(10, 15, 4, 44), zone: z)
                AddStopRow(spine: .end)
            }
        }
    }

    @Test func loadingDisclosureAndAddStop() async throws {
        try await ComponentSnapshot.assertMatches(LoadingAndAddStop(), name: "timeline-loading", size: CGSize(width: 402, height: 640), axHeightScale: 3.2)
    }

    /// The spine's centre is 114 pt from the column's edge on iOS (the measured 12-hour lane, 78, plus the 20 pt `timeline/spineGap`), and a
    /// ring is 7 pt: a Park row's node.
    @Test func theSpineAndTheRingsAreTheSpecsSize() async throws {
        let probe = try await Measure.frames(LoadingAndAddStop(), width: 370, height: 640)
        #if os(iOS)
        let node = probe.rect("r2.node"), time = probe.rect("r0.time")
        #expect(abs(node.width - 7) < 0.6, "the Park ring is \(node.width) pt, designer 7")
        #expect(abs((probe.rect("r0.node").midX) - 98) < 1.0, "spine centre \(probe.rect("r0.node").midX) from the column's edge (114 less the 16 pt margin)")
        _ = time
        #endif
        #expect(probe.rect("r9.node").width > 0, "Add Stop has a mark on the spine")
    }

    /// Every kind of window reads in one form: the window's name, then "until" and when it ends. DESIGN.md's "Golden hour · sunset 4:56 PM"
    /// is not parallel with "Sunrise · until 8:07 AM", so "until" it is.
    @Test func everyStopReadsInTheSameForm() {
        let us = Locale(identifier: "en_US")
        func line(_ kind: LightWindowKind, _ end: Date) -> String {
            let p = StopWindowLine.parts(kind, end: end, zone: S.denver, locale: us)
            return "\(p.name) · \(p.detail)".replacingOccurrences(of: "\u{202F}", with: " ")
        }
        #expect(line(.goldenMorning, S.at(10, 8, 7)) == "Sunrise · until 8:07 AM")
        #expect(line(.goldenEvening, S.at(10, 16, 56)) == "Golden hour · until 4:56 PM")
        #expect(line(.blueEvening, S.at(10, 17, 26)) == "Blue hour · until 5:26 PM")
        #expect(line(.blueMorning, S.at(10, 7, 25)) == "Blue hour · until 7:25 AM")
        #expect(line(.night, S.at(10, 21, 31)) == "Night · until 9:31 PM")
    }

    /// The keyboard focus ring of the timeline's custom controls: the stop module and a tappable leave row, drawn as if focused.
    private struct Focused: View {
        var body: some View {
            let z = S.denver
            VStack(alignment: .leading, spacing: 0) {
                LeaveRow(leaveBy: S.at(10, 6, 8, 35), zone: z, title: "Leave Lodging in Moab", detail: .latestTimeToLeave, spine: .start, action: {})
                StopRow(window: .goldenMorning, start: S.at(10, 7, 25, 47), end: S.at(10, 8, 7, 6), zone: z, number: 6, name: "Mesa Arch",
                        chip: S.chip(.goldenMorning, S.at(10, 7, 25, 47), 82, band: .great, confidence: .medium), spine: .end)
            }
            .environment(\.iterShowsFocusRing, true)
            .frame(width: 370, alignment: .leading)
        }
    }

    @Test func focusRings() async throws {
        try await ComponentSnapshot.assertMatches(Focused(), name: "timeline-focus", size: CGSize(width: 402, height: 230), axHeightScale: 2.6)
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
        #expect(plainSpaces(TimeText.shortDuration(TripText.total(of: shown), locale: Locale(identifier: "en_US"))) == "9 h 55 min")
        // The day's: 38 + 57 = 1 h 35 min.
        #expect(plainSpaces(TimeText.shortDuration(TripText.total(of: [38 * 60, 57 * 60]), locale: Locale(identifier: "en_US"))) == "1 h 35 min")
    }

    // MARK: Measured

    /// DESIGN 4.4 at the default text size, 12-hour clock: the lane, the spine 20 [18] after it (the lane is the times' advance width, 78, and
    /// a time's ink ends about 1.5 pt inside it, so the plate clears the ink by about 8.5 and the centre is 114 from the panel's edge), one
    /// content edge for every row, the stop module on that edge with the compact chip on the name's line, the row heights.
    @Test func timelineMeasured() async throws {
        let probe = try await Measure.frames(Thursday(), width: 370, height: 900)
        let lane = TimelineMetrics.laneWidth(timeStyle: .twelveHour)
        let ring = probe.rect("r2.node"), plate = probe.rect("r5.node"), dot = probe.rect("r0.node"), car = probe.rect("r1.node")
        #if os(iOS)
        #expect(abs(lane - 76) <= 2, "lane \(lane), designer 76")
        let gap: CGFloat = 20, edge: CGFloat = 21, plateSize: CGFloat = 26
        #else
        let gap: CGFloat = 18, edge: CGFloat = 17, plateSize: CGFloat = 20
        #endif
        // One spine: every node centred on it, 20 [18] after the lane.
        for name in ["r0.node", "r1.node", "r2.node", "r5.node", "r6.node", "r12.node"] {
            #expect(abs(probe.rect(name).midX - (lane + gap)) < 0.5, "\(name) centre \(probe.rect(name).midX), spine \(lane + gap)")
        }
        #expect(abs(plate.width - plateSize) < 0.5)
        // The plate clears the lane (and so the widest time in it) by `gap` less its radius: 7 on iOS, 8 on the Mac; the time's ink ends
        // about 1.5 pt inside its box, so the eye sees 8.5 and 9.5.
        #expect(abs((plate.minX - lane) - (gap - plateSize / 2)) < 0.5, "plate to lane \(plate.minX - lane)")
        #expect(plate.minX - probe.rect("r5.time").maxX >= gap - plateSize / 2 - 0.5, "plate to its time \(plate.minX - probe.rect("r5.time").maxX)")
        // One content edge: the plate's radius plus 8 [7] after the spine's centre, for every row and for the stop module.
        let edges = (0...12).map { probe.rect("r\($0).content").minX }
        #expect(edges.allSatisfy { abs($0 - edges[0]) < 0.1 }, "content edges \(edges)")
        #expect(abs(edges[0] - (lane + gap + edge)) < 0.5, "content edge \(edges[0]), spine + \(edge)")
        #expect(abs(probe.rect("r5.module").minX - edges[0]) < 0.1 && abs(probe.rect("r12.module").minX - edges[0]) < 0.1, "the stop module starts on the edge")
        // Heights: Leave 52, Drive 36, Park 34, stop row 80 with a 72 module.
        let h = (0...12).map { probe.rect("r\($0).row").height }
        #if os(iOS)
        #expect(h[0] >= 52 - 0.1 && h[1] >= 36 - 0.1 && h[2] >= 34 - 0.1 && h[5] >= 80 - 0.1 && probe.rect("r5.module").height >= 72 - 0.1, "heights \(h)")
        #endif
        // The compact chip is on the name's line, the window line across the module's width under both.
        let name = probe.rect("r5.name"), chip = probe.rect("r5.chip"), window = probe.rect("r5.window"), module = probe.rect("r5.module")
        #expect(abs(chip.midY - name.midY) < 1.5 && chip.maxX <= module.maxX - TimelineMetrics.stopPadding + 0.5, "chip \(chip) beside the name \(name)")
        #expect(window.minY >= name.maxY - 0.5 && abs(window.minX - name.minX) < 0.1, "window line under the name: \(window)")
        print("TIMELINE lane", lane, "spine", dot.midX, "plate", plate.width, "plate to lane", plate.minX - lane, "content edge", edges[0], "heights", h.map { Int($0.rounded()) },
              "module", module.height, "chip", chip.width, "x", chip.height, "car", car.width, "ring", ring.width)
    }

    /// From `accessibility1` every row's text, a stop's time and its module share one content edge; the compact chip is on its own line
    /// under the window line, whole, so the score is never dropped. (iOS only: text does not scale on the Mac.)
    @Test func largeTextKeepsOneEdgeAndTheScore() async throws {
        #if os(iOS)
        let probe = try await Measure.frames(Thursday(), width: 370, height: 2600, typeSize: .accessibility3)
        let edges = (0...12).map { probe.rect("r\($0).content").minX }
        #expect(edges.allSatisfy { abs($0 - edges[0]) < 0.1 }, "content edges at AX3: \(edges)")
        for i in [5, 12] {
            let time = probe.rect("r\(i).time"), module = probe.rect("r\(i).module"), window = probe.rect("r\(i).window"), chip = probe.rect("r\(i).chip")
            #expect(abs(time.minX - edges[0]) < 0.1, "stop \(i): the time starts on the edge \(time.minX), \(edges[0])")
            #expect(abs(module.minX - edges[0]) < 0.1, "stop \(i): the module starts on the edge")
            #expect(time.maxY <= module.minY + 0.5, "the time is above its module")
            #expect(chip.minY >= window.maxY - 0.5 && chip.width > 0, "the chip is on its own line under the window line: \(chip) \(window)")
        }
        // One spine at every size.
        let xs = [0, 1, 2, 5, 12].map { probe.rect("r\($0).node").midX }
        #expect(xs.allSatisfy { abs($0 - xs[0]) < 0.5 }, "spine \(xs)")
        #endif
    }

    /// The drive is dashed (2 on, 4 off) for the whole stretch from the Leave dot to the Park ring, in one unbroken rhythm across the
    /// three rows it runs through; the spine is solid below the ring. Measured on the rendered pixels at 2x.
    @Test func theDriveSpineIsDashedFromTheDotToTheRing() async throws {
        let (probe, image) = try await Measure.render(Thursday(), width: 370, height: 900)
        let px = try #require(Pixels(image))
        let scale = Double(image.width) / 370
        let spineX = Int((probe.rect("r2.node").midX * scale).rounded())
        let bgX = Int(((probe.rect("r2.node").midX + 7) * scale).rounded())
        func ink(_ y: Int) -> Bool {
            let a = px.rgba(spineX, y), b = px.rgba(bgX, y)
            return abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) > 12
        }
        func runs(_ from: CGFloat, _ to: CGFloat) -> [(on: Bool, start: Int, length: Int)] {
            var out: [(Bool, Int, Int)] = []
            var y = Int((from * scale).rounded(.up))
            let end = Int((to * scale).rounded(.down))
            while y < end {
                let on = ink(y)
                var n = 0
                while y + n < end && ink(y + n) == on { n += 1 }
                out.append((on, y, n)); y += n
            }
            return out
        }
        let s2 = scale / 2   // pixels per dash unit pair: a period of 6 pt is 6 * scale px
        let period = 6 * scale
        // The stretch: below the Leave dot, either side of the car, down to the Park ring.
        let stretches: [(CGFloat, CGFloat)] = [(probe.rect("r0.node").maxY + 1, probe.rect("r1.node").minY - 1), (probe.rect("r1.node").maxY + 1, probe.rect("r2.node").minY - 1)]
        var starts: [Int] = []
        for (a, b) in stretches {
            let r = runs(a, b)
            #expect(r.count >= 4, "dashes between \(a) and \(b): \(r)")
            for run in r.dropFirst().dropLast() {
                if run.on { #expect(Double(run.length) <= 2 * scale + 1.5, "a dash is 2 pt: \(run)"); starts.append(run.start) }
                else { #expect(Double(run.length) <= 4 * scale + 1.5, "a gap is 4 pt: \(run)") }
            }
        }
        // Every dash starts at the same phase of the 6 pt period, counted from the column's top, across the rows.
        let phases = starts.map { Double($0).truncatingRemainder(dividingBy: period) }
        let spread = (phases.max() ?? 0) - (phases.min() ?? 0)
        #expect(spread <= 1.5 || spread >= period - 1.5, "dash phases \(phases) of a \(period) px period")
        _ = s2
        // Solid below the ring: no gap from the ring to the next row's node.
        let below = runs(probe.rect("r2.node").maxY + 1, probe.rect("r3.node").minY - 1)
        #expect(below.count == 1 && below[0].on, "the spine is solid below the ring: \(below)")
        // And nothing above the Leave dot: the spine starts at it.
        let above = runs(2, probe.rect("r0.node").minY - 1)
        #expect(above.allSatisfy { !$0.on }, "no spine above the Leave dot: \(above)")
    }
}
