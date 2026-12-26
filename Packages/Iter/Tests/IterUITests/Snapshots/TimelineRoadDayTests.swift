import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// The rows a road day needs (DESIGN 4.4; the Montana Loop's Sunday, SAMPLE-DATA section 6, wireframe 15): the lines under a drive, the
/// Skipped stop, "Day start" and "No rest" on the Leave row, a time on another date, a numbered plate for every kind of stop, and no
/// "Arrive about" Park row. iOS values in the tests' first branch, Mac in the second, as the spec brackets them.
@MainActor
@Suite(.serialized) struct TimelineRoadDayTests {
    private let us = Locale(identifier: "en_US")
    private let mountain = TimeZone(identifier: "America/Denver")!
    private let pacific = TimeZone(identifier: "America/Los_Angeles")!
    private let sunday = LocalDay(year: 2027, month: 6, day: 13)

    /// An instant of Sun 13 Jun 2027 in Mountain time.
    private func mdt(_ h: Int, _ m: Int) -> Date { sunday.at(hour: h, minute: m, in: mountain) }
    private func at(_ day: Int, _ h: Int, _ m: Int, in zone: TimeZone? = nil) -> Date {
        LocalDay(year: 2027, month: 6, day: day).at(hour: h, minute: m, in: zone ?? mountain)
    }

    // MARK: 1. Lines under a drive

    /// A drive, then `lines` lines under it, then the Park ring: the rows of one column, each reporting under its own prefix.
    private struct LegWithLines: View {
        var lines: [String]
        var body: some View {
            PrefixedColumn(width: 370) {
                LeaveRow(leaveBy: Sample.at(10, 8, 0), zone: Sample.denver, title: "Leave Lodge", detail: .dayStart, spine: .start)
                DriveRow(leave: Sample.at(10, 8, 0), park: Sample.at(10, 9, 37), distance: .tenths(896, .miles), basis: "Sample", hasLines: !lines.isEmpty)
                if !lines.isEmpty {
                    DriveLinesRow { VStack(alignment: .leading, spacing: 0) { ForEach(lines, id: \.self) { DriveLine($0) } } }
                }
                ParkRow(park: Sample.at(10, 9, 37), next: Sample.at(10, 9, 47), zone: Sample.denver, spine: .end)
            }
        }
    }

    /// Each line under a drive adds 16 [13 measured, 12 designed] pt to the drive's 36 [26], the lines add no lane time, and the car stays where it was.
    @Test func eachLineAddsOneLineToTheDrive() async throws {
        let none = try await Measure.frames(LegWithLines(lines: []), width: 370, height: 600)
        let one = try await Measure.frames(LegWithLines(lines: ["5.5 gal · $17.04 at $3.098"]), width: 370, height: 600)
        let two = try await Measure.frames(LegWithLines(lines: ["5.5 gal · $17.04 at $3.098", "Enters PDT (−1 h)"]), width: 370, height: 600)
        #if os(iOS)
        let (driveHeight, line): (CGFloat, CGFloat) = (36, 16)
        #else
        // DESIGN says 12 on the Mac; the system's `footnote` is 10 pt there and its line is 13 pt high (measured on macOS 27.3): the lines are
        // the screen's `footnote` text, so a line is what the font makes it. Reported to the lead as a spec figure to correct.
        let (driveHeight, line): (CGFloat, CGFloat) = (26, 13)
        #endif
        let drive = none.rect("r1.row").height
        #expect(abs(drive - driveHeight) < 0.5, "the drive row is \(drive), designer \(driveHeight)")
        // With lines the drive's own row holds its text and the lines' row the rest: the two together are the drive's 36 [26] and a line each.
        let whole1 = one.rect("r1.row").height + one.rect("r2.row").height, whole2 = two.rect("r1.row").height + two.rect("r2.row").height
        #expect(abs(whole1 - (drive + line)) < 0.6, "one line: the drive is \(whole1), designer \(drive + line)")
        #expect(abs(whole2 - (drive + 2 * line)) < 1.0, "two lines: the drive is \(whole2), designer \(drive + 2 * line)")
        // The Park row below moves down by exactly the lines' height, and the lane times of the rows above do not move.
        let parkMoved1 = one.rect("r3.row").minY - none.rect("r2.row").minY, parkMoved2 = two.rect("r3.row").minY - none.rect("r2.row").minY
        #expect(abs(parkMoved1 - line) < 0.6 && abs(parkMoved2 - 2 * line) < 1.0, "the Park row moves down by the lines' height: \(parkMoved1), \(parkMoved2)")
        #expect(abs(one.rect("r0.time").minY - none.rect("r0.time").minY) < 0.01 && abs(two.rect("r0.time").minY - none.rect("r0.time").minY) < 0.01, "the Leave time stays")
        // No lane time is added: the lines have none; and the car is where it was.
        #expect(one.frames["r2.time"] == nil && two.frames["r2.time"] == nil, "the lines row has no lane time")
        #expect(abs(one.rect("r1.node").minY - none.rect("r1.node").minY) < 0.01 && abs(two.rect("r1.node").midX - none.rect("r1.node").midX) < 0.01)
        #expect(two.frames["r2.node"].map { $0.width < 0.5 } ?? true, "the lines row puts no node on the spine")
        // The lines are on the content edge, directly under the drive's text, and the lines' row follows the drive's row with no gap.
        #expect(abs(one.rect("r2.content").minX - one.rect("r1.content").minX) < 0.01, "lines on the content edge")
        #expect(abs(one.rect("r2.content").minY - one.rect("r1.content").maxY) < 0.5, "the first line is directly under the drive's text")
        #expect(abs(one.rect("r2.row").minY - one.rect("r1.row").maxY) < 0.01, "the lines' row follows the drive row with no gap")
        print("DRIVE LINES drive", drive, "one", whole1, "two", whole2, "park moved", parkMoved1, parkMoved2)
    }

    /// The dashed spine runs the whole stretch, from the Leave dot to the Park ring, through the lines, in one unbroken rhythm: 2 on, 4 off.
    @Test func theSpineIsDashedThroughTheLines() async throws {
        let (probe, image) = try await Measure.render(LegWithLines(lines: ["5.5 gal · $17.04 at $3.098", "Enters PDT (−1 h)"]), width: 370, height: 500)
        let px = try #require(Pixels(image))
        let scale = Double(image.width) / 370
        let x = Int((probe.rect("r1.node").midX * scale).rounded()), bg = Int(((probe.rect("r1.node").midX + 7) * scale).rounded())
        func ink(_ y: Int) -> Bool {
            let a = px.rgba(x, y), b = px.rgba(bg, y)
            return abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) > 12
        }
        // From under the car to the Park ring's top: the lines' rows are inside this stretch.
        let from = Int(((probe.rect("r1.node").maxY + 1) * scale).rounded(.up)), to = Int(((probe.rect("r3.node").minY - 1) * scale).rounded(.down))
        #expect(probe.rect("r2.row").maxY > probe.rect("r1.node").maxY + 4, "the lines are below the car")
        var runs: [(on: Bool, start: Int, length: Int)] = []
        var y = from
        while y < to {
            let on = ink(y)
            var n = 0
            while y + n < to && ink(y + n) == on { n += 1 }
            runs.append((on, y, n)); y += n
        }
        #expect(runs.count >= 8, "dashes from the car to the ring: \(runs.count) runs")
        var starts: [Int] = []
        for run in runs.dropFirst().dropLast() {
            if run.on { #expect(Double(run.length) <= 2 * scale + 1.5, "a dash is 2 pt: \(run)"); starts.append(run.start) }
            else { #expect(Double(run.length) <= 4 * scale + 1.5, "a gap is 4 pt, never a solid stretch or a break: \(run)") }
        }
        let period = 6 * scale
        let phases = starts.map { Double($0).truncatingRemainder(dividingBy: period) }
        // Phases wrap at the period: compare each with the first, on the circle.
        let first = phases[0]
        let spread = phases.map { p -> Double in let d = abs(p - first).truncatingRemainder(dividingBy: period); return min(d, period - d) }.max() ?? 0
        #expect(spread <= 1.5, "every dash starts at the same phase of the 6 pt period, through the lines: spread \(spread) px")
    }

    /// 6.1 inside a trip: one decimal at every length, in the unit of the region or the setting.
    @Test func aDriveWritesItsDistanceInTenths() {
        let leave = mdt(8, 0), park = mdt(8, 57)
        func line(_ d: TimelineDistance) -> String { plainSpaces(DriveRow.line(leave: leave, park: park, distance: d, locale: us)) }
        #expect(line(.tenths(410, .miles)) == "57 min · 41.0 mi")
        #expect(line(.tenths(1750, .miles)) == "57 min · 175.0 mi")
        #expect(line(.tenths(99, .miles)) == "57 min · 9.9 mi")
        #expect(line(.tenths(2816, .kilometers)) == "57 min · 281.6 km")
        // Outside a trip, as before: one decimal under 10, whole above.
        #expect(line(.meters(66_000)) == "57 min · 41 mi")
        #expect(plainSpaces(DriveRow.line(leave: leave, park: park, distance: .tenths(410, .miles), locale: Locale(identifier: "en_GB"))).contains("41.0 mi"))
    }

    /// The spoken sentence of a leg: with no fuel sentence it is what it was; with the screen's fuel sentence (R12-8's one form of a price) it is appended.
    @Test func aLegSpeaksItsFuelOnlyWhenTheScreenGivesTheSentence() {
        func said(_ fuel: String?) -> String {
            plainSpaces(TimelineSpeech.leg(leaveTitle: "Leave Lodge", leaveBy: mdt(8, 0), zone: mountain, destination: "Libby", driveSeconds: 97 * 60, marginSeconds: nil,
                                           detail: .dayStart, fuel: fuel, locale: us))
        }
        let base = "Leave Lodge by 8:00 AM. Drive 1 hour, 37 minutes to Libby. Day start."
        #expect(said(nil) == base)
        #expect(said("") == base)
        let sentence = "Fuel 5.5 gallons, 17 dollars 4 cents, at 3 dollars 9.8 cents per gallon"
        #expect(said(sentence) == base + " " + sentence + ".")
        // A sentence that already ends in a full stop is not given a second one.
        #expect(said(sentence + ".") == base + " " + sentence + ".")
        // The source is the screen's sentence's, not the kit's: a sentence with one keeps it whole.
        #expect(said("Fuel 5.5 gallons, no price") == base + " Fuel 5.5 gallons, no price.")
        // The margin form, as in the spec's own example (4.4, VoiceOver): the existing sentence unchanged.
        let fits = plainSpaces(TimelineSpeech.leg(leaveTitle: "Leave Mesa Arch", leaveBy: Sample.at(10, 13, 57, 28), zone: Sample.denver, destination: "Delicate Arch",
                                                  driveSeconds: 57 * 60, marginSeconds: 10 * 60, detail: .status(.fits), fuel: "Fuel 3 gallons, no price", locale: us))
        #expect(fits == "Leave Mesa Arch by 1:57 PM. Drive 57 minutes to Delicate Arch, with a 10 minute margin. Fits. Fuel 3 gallons, no price.")
    }

    // MARK: 2. The Skipped stop

    private struct JustSkipped: View {
        var body: some View {
            PrefixedColumn(width: 370) {
                LeaveRow(leaveBy: Sample.at(10, 9, 52), zone: Sample.denver, title: "Leave Libby", detail: .noFixedArrival, spine: .start)
                SkippedStopRow(name: "Kootenai Falls")
                DriveRow(leave: Sample.at(10, 9, 52), park: Sample.at(10, 11, 53), distance: .tenths(1053, .miles), basis: "Sample", spine: .end)
            }
        }
    }

    /// 44 [32] high, no time, a hollow plate with no number (nothing inside the ring), the name in secondary text and "Skipped" under it.
    @Test func theSkippedStopIsAHollowPlateWithNoNumberAndNoTime() async throws {
        let (probe, image) = try await Measure.render(JustSkipped(), width: 370, height: 300)
        let row = probe.rect("r1.row"), node = probe.rect("r1.node"), name = probe.rect("r1.name"), word = probe.rect("r1.skipped")
        #if os(iOS)
        #expect(abs(row.height - 44) < 0.6, "the Skipped row is \(row.height), designer 44")
        #expect(abs(node.width - 26) < 0.5, "the hollow plate is the plate's size")
        #else
        #expect(row.height >= 32 - 0.1, "the Skipped row is \(row.height), designer 32 as a minimum")
        #expect(abs(node.width - 20) < 0.5, "the hollow plate is the plate's size")
        #endif
        #expect(probe.frames["r1.time"] == nil, "a skipped stop has no time")
        #expect(word.minY >= name.maxY - 0.5 && abs(word.minX - name.minX) < 0.1, "\"Skipped\" is under the name, on the content edge")
        #expect(abs(node.midY - row.midY) < 1.0, "the plate is centred on the row")
        // Nothing is drawn inside the ring: every pixel of the plate's inner square is the one colour (no digit, no symbol).
        let px = try #require(Pixels(image))
        let scale = Double(image.width) / 370
        let inner = node.insetBy(dx: node.width * 0.3, dy: node.height * 0.3)
        let reference = px.rgba(Int((node.midX * scale).rounded()), Int((node.midY * scale).rounded()))
        var different = 0
        for yy in Int((inner.minY * scale).rounded())...Int((inner.maxY * scale).rounded()) {
            for xx in Int((inner.minX * scale).rounded())...Int((inner.maxX * scale).rounded()) {
                let p = px.rgba(xx, yy)
                if abs(p.r - reference.r) + abs(p.g - reference.g) + abs(p.b - reference.b) > 6 { different += 1 }
            }
        }
        #expect(different == 0, "the plate is hollow: \(different) pixels inside it differ from its fill")
        // The ring is `map/pinInactive` (#857369 in light): a pixel on its edge is near that colour.
        let ringY = Int((node.midY * scale).rounded())
        var near = false
        for xx in Int((node.minX * scale).rounded())...Int(((node.minX + 3) * scale).rounded()) {
            let p = px.rgba(xx, ringY)
            if abs(p.r - 0x85) + abs(p.g - 0x73) + abs(p.b - 0x69) < 30 { near = true }
        }
        #expect(near, "the ring is drawn in map/pinInactive")
    }

    /// "Name, skipped", and the same words in the catalogue's own form.
    @Test func aSkippedStopIsSpokenWithItsState() {
        #expect(SkippedStopRow.spoken(name: "Kootenai Falls", locale: us) == "Kootenai Falls, skipped")
    }

    // MARK: 3 and 4. The Leave row's captions and a time on another date

    @Test func theLeaveRowsTwoNewCaptions() {
        #expect(LeaveDetail.dayStart.spoken == "Day start" && LeaveDetail.noRest.spoken == "No rest")
        #expect(LeaveDetail.dayStart.spokenText(locale: us) == "Day start" && LeaveDetail.noRest.spokenText(locale: us) == "No rest")
        // They are siblings of "Latest time to leave": plain words, no symbol and no status.
        #expect(LeaveDetail.dayStart != .latestTimeToLeave && LeaveDetail.noRest != .noFixedArrival)
        let legs = [LeaveDetail.dayStart, .noRest].map {
            plainSpaces(TimelineSpeech.leg(leaveTitle: "Leave Lodge", leaveBy: mdt(8, 0), zone: mountain, destination: "Libby", driveSeconds: 97 * 60, marginSeconds: nil, detail: $0, locale: us))
        }
        #expect(legs[0].hasSuffix("Day start.") && legs[1].hasSuffix("No rest."))
    }

    /// 6.1, Time inside a day: the pane's day gives the day. The same day carries nothing; another date carries the short weekday, measured from the pane's
    /// day (never "today", "tomorrow" or "yesterday"); more than 6 days from it, the date line. Each time is judged on its own.
    @Test func aTimeOnAnotherDateCarriesTheWeekdayFromThePanesDay() {
        let today = LocalDay(year: 2027, month: 6, day: 11)
        func word(_ d: Date, pane: LocalDay? = nil) -> String? { TimelineDay.word(of: d, in: mountain, paneDay: pane ?? sunday, today: today, locale: us) }
        func time(_ d: Date) -> String { plainSpaces(TimelineDay.time(d, in: mountain, paneDay: sunday, today: today, locale: us)) }
        // Same day: nothing, whatever the hour.
        #expect(word(at(13, 0, 5)) == nil && word(at(13, 23, 59)) == nil)
        #expect(time(at(13, 8, 0)) == "8:00 AM")
        // The day before (Sat 12) and the day after (Mon 14), by weekday.
        #expect(word(at(12, 23, 10)) == "Sat" && time(at(12, 23, 10)) == "11:10 PM Sat")
        #expect(word(at(14, 0, 30)) == "Mon" && time(at(14, 0, 30)) == "12:30 AM Mon")
        // Two days away, and six: the weekday still; seven: the date line, with no year inside the pane's year.
        #expect(word(at(11, 22, 0)) == "Fri" && time(at(11, 22, 0)) == "10:00 PM Fri")
        #expect(word(at(19, 9, 0)) == "Sat")
        #expect(word(at(20, 9, 0)) == "Sun, Jun 20")
        // Judged by the zone of the place, not the device's: 11:10 PM Saturday in Spokane is a Saturday in the pane of Sunday.
        #expect(TimelineDay.word(of: at(12, 23, 10, in: pacific), in: pacific, paneDay: sunday, today: today, locale: us) == "Sat")
        // Another pane's day: the same instant is on its own day there.
        #expect(word(at(12, 23, 10), pane: LocalDay(year: 2027, month: 6, day: 12)) == nil)
        // A leg's sentence says the weekday too, and says nothing when the leave is on the pane's day.
        func said(_ d: Date, pane: LocalDay?) -> String {
            plainSpaces(TimelineSpeech.leg(leaveTitle: "Leave Lodge", leaveBy: d, zone: mountain, destination: "Libby", driveSeconds: 60 * 60, marginSeconds: nil, detail: nil,
                                           paneDay: pane, today: today, locale: us))
        }
        #expect(said(at(12, 23, 10), pane: sunday).hasPrefix("Leave Lodge by 11:10 PM Sat."))
        #expect(said(at(13, 8, 0), pane: sunday).hasPrefix("Leave Lodge by 8:00 AM."))
        #expect(said(at(12, 23, 10), pane: nil).hasPrefix("Leave Lodge by 11:10 PM."))
    }

    // MARK: 5. Numbered plates

    /// Every stop's plate shows its number; only the lodging (a bed) and the start place (a house) show a symbol; the kind's symbol leads the name.
    @Test func everyKindOfStopHasItsNumberOnThePlate() {
        func row(_ number: Int?, _ symbol: String) -> PlaceStopRow<EmptyView> { PlaceStopRow(time: TimelineTime("9:37 AM"), number: number, symbol: symbol, title: "Sandpoint") }
        #expect(row(4, "mappin").plate == .plate(number: 4, symbol: nil), "a waypoint's plate draws 4")
        #expect(row(3, "fuelpump.fill").plate == .plate(number: 3, symbol: nil), "a fuel stop's draws 3")
        #expect(row(nil, "bed.double.fill").plate == .plate(number: nil, symbol: "bed.double.fill"), "a lodging's draws the bed")
        #expect(row(nil, "house.fill").plate == .plate(number: nil, symbol: "house.fill"), "the start place's draws the house")
        // The old form, a symbol and no number, is the same plate it always drew.
        #expect(PlaceStopRow(time: TimelineTime("9:37 AM"), symbol: "mappin", title: "Sandpoint").plate == .plate(number: nil, symbol: "mappin"))
    }

    /// A numbered stop speaks its number, as the light stop does (DESIGN 9, Timeline): "Stop 4, Sandpoint. no fixed time". The phrase comes from the one
    /// helper both rows call; a row with no number (a lodging, the start place) has no label of its own and reads its words as before.
    @Test func aNumberedStopSpeaksItsNumber() {
        #expect(TimelineSpeech.stop(number: 6, name: "Mesa Arch", locale: us) == "Stop 6, Mesa Arch")
        #expect(PlaceStopRow<EmptyView>.spoken(number: 4, title: "Sandpoint", subtitle: "no fixed time", locale: us) == "Stop 4, Sandpoint. no fixed time")
        #expect(PlaceStopRow<EmptyView>.spoken(number: 3, title: "Libby", subtitle: nil, locale: us) == "Stop 3, Libby")
        #expect(PlaceStopRow<EmptyView>.spoken(number: 3, title: "Libby", subtitle: "", locale: us) == "Stop 3, Libby")
        // The same phrase as the light stop's, through the same helper: its sentence starts with it.
        #expect(PlaceStopRow<EmptyView>.spoken(number: 6, title: "Mesa Arch", subtitle: nil, locale: us) == TimelineSpeech.stop(number: 6, name: "Mesa Arch", locale: us))
        // No number: no label of its own.
        #expect(PlaceStopRow<EmptyView>.spoken(number: nil, title: "Lodging in Moab", subtitle: "Overnight", locale: us) == nil)
        #expect(PlaceStopRow<EmptyView>.spoken(number: nil, title: "Home", subtitle: nil, locale: us) == nil)
    }

    private struct Plates: View {
        var body: some View {
            PrefixedColumn(width: 370) {
                PlaceStopRow(time: TimelineTime(instant: Sample.at(10, 9, 37), zone: Sample.denver, prefix: "about"), number: 4, symbol: "mappin", title: "Sandpoint",
                             subtitle: "no fixed time", spine: .start)
                PlaceStopRow(time: TimelineTime(instant: Sample.at(10, 21, 30), zone: Sample.denver), title: "Lodging in Moab", subtitle: "Overnight", spine: .end)
            }
        }
    }

    private struct TwoKinds: View {
        var body: some View {
            PrefixedColumn(width: 356) {
                StopRow(window: .goldenEvening, start: Sample.at(10, 16, 29), end: Sample.at(10, 16, 43), zone: Sample.denver, number: 1, name: "Horseshoe Bend", chip: nil, spine: .start)
                PlaceStopRow(time: TimelineTime(instant: Sample.at(10, 21, 0), zone: Sample.denver), title: "Lodging in Page", subtitle: "by 9:00 PM", spine: .end)
            }
            .environment(\.usesOpaqueSystemFills, true)
        }
    }

    /// The Mac's trip column: a light stop's card and a lodging's start their names on one edge.
    @Test func theTwoKindsOfStopStartTheirNamesOnOneEdge() async throws {
        let probe = try await Measure.frames(TwoKinds(), width: 356, height: 300)
        #expect(abs(probe.rect("r0.name").minX - probe.rect("r1.name").minX) < 0.5, "\(probe.rect("r0.name")) \(probe.rect("r1.name"))")
    }

    /// The kind's symbol is inside the module, ahead of the name, when the plate has the number.
    @Test func theKindsSymbolLeadsTheNameInTheModule() async throws {
        let probe = try await Measure.frames(Plates(), width: 370, height: 300)
        let symbol = probe.rect("r0.kindSymbol"), name = probe.rect("r0.name"), module = probe.rect("r0.row")
        #expect(symbol.width > 0 && symbol.maxX <= name.minX, "the symbol is before the name: \(symbol) \(name)")
        #expect(abs(symbol.midY - name.midY) < 4, "on the name's line")
        #expect(symbol.minX >= module.minX, "inside the row")
        #expect(probe.frames["r1.kindSymbol"] == nil, "a lodging has no symbol ahead of its name: the bed is on its plate")
    }

    @Test func platesOfEveryKind() async throws {
        try await ComponentSnapshot.assertMatches(PlatesOnPanel(), name: "timeline-plates", size: CGSize(width: 402, height: Self.canvas(ios: 280, mac: 215)), axHeightScale: 3.2)
    }

    private struct PlatesOnPanel: View {
        var body: some View {
            PrefixedColumn(width: 370) {
                PlaceStopRow(time: TimelineTime(instant: Sample.at(10, 9, 37), zone: Sample.denver, prefix: "about"), number: 3, symbol: "fuelpump.fill", title: "Fuel in Libby",
                             subtitle: "no fixed time · 15 min stop", spine: .start)
                PlaceStopRow(time: TimelineTime(instant: Sample.at(10, 11, 53), zone: Sample.pacific, prefix: "about"), number: 4, symbol: "mappin", title: "Sandpoint",
                             subtitle: "no fixed time")
                PlaceStopRow(time: TimelineTime(instant: Sample.at(10, 21, 30), zone: Sample.denver), title: "Lodging in Moab", subtitle: "Overnight", spine: .end)
            }
        }
    }

    // MARK: 6. One instant, one row

    /// The Park row always carries its margin; the words "Arrive about" are in no part of the kit's timeline any more.
    @Test func theParkRowAlwaysCarriesItsMargin() throws {
        let park = mdt(9, 37)
        #expect(plainSpaces(ParkRow.line(park: park, next: mdt(9, 47), locale: us)) == "Park · 10 min margin")
        #expect(plainSpaces(ParkRow.line(park: park, next: mdt(9, 55), locale: us)) == "Park · 18 min margin")
        // The row of a drive still being worked out, and the transitional row a screen passes no margin for: "Park", never "Arrive about".
        #expect(ParkRow.line(park: nil, next: nil, locale: us) == "Park")
        #expect(ParkRow.line(park: park, next: nil, locale: us) == "Park")
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/IterUI/Timeline")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        #expect(files.count >= 4)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("\"Arrive about\""), "\(file.lastPathComponent) still draws \"Arrive about\"")
        }
    }

    // MARK: References

    /// The canvas of a reference: tall enough for the whole column on each platform (the iOS rows are taller than the Mac's), so nothing is cut off.
    private static func canvas(ios: CGFloat, mac: CGFloat) -> CGFloat {
        #if os(iOS)
        return ios
        #else
        return mac
        #endif
    }

    /// A road day, as wireframe 15 draws Sunday's: Day start, a drive with its lines, a numbered fuel stop, a skipped stop on the dashed
    /// stretch of the leg that bridges it, a drive with two lines, a waypoint and a rest stop with their numbers.
    private struct RoadDay: View {
        private static let mt = TimeZone(identifier: "America/Denver")!, pt = TimeZone(identifier: "America/Los_Angeles")!
        private static func t(_ h: Int, _ m: Int, _ zone: TimeZone = mt) -> Date { LocalDay(year: 2027, month: 6, day: 13).at(hour: h, minute: m, in: zone) }

        var body: some View {
            let mt = Self.mt, pt = Self.pt
            let t = { (h: Int, m: Int) in Self.t(h, m, Self.mt) }
            let p = { (h: Int, m: Int) in Self.t(h, m, Self.pt) }
            PrefixedColumn(width: 370) {
                LeaveRow(leaveBy: t(8, 0), zone: mt, title: "Leave Lodge at Whitefish Lake", detail: .dayStart, paneDay: LocalDay(year: 2027, month: 6, day: 13), spine: .start)
                DriveRow(leave: t(8, 0), park: t(9, 37), distance: .tenths(896, .miles), basis: "Sample", hasLines: true)
                DriveLinesRow { DriveLine("2.8 gal · $8.67 at $3.098") }
                PlaceStopRow(time: TimelineTime(instant: t(9, 37), zone: mt, prefix: "about"), number: 3, symbol: "fuelpump.fill", title: "Libby",
                             subtitle: "no fixed time · 15 min stop")
                LeaveRow(leaveBy: t(9, 52), zone: mt, title: "Leave Libby", detail: .noFixedArrival, paneDay: LocalDay(year: 2027, month: 6, day: 13))
                SkippedStopRow(name: "Kootenai Falls")
                DriveRow(leave: t(9, 52), park: t(11, 53), distance: .tenths(1053, .miles), basis: "Sample", hasLines: true)
                DriveLinesRow {
                    VStack(alignment: .leading, spacing: 0) {
                        DriveLine("3.3 gal · $10.22 at $3.098")
                        DriveLine("Enters PDT (−1 h)")
                    }
                }
                PlaceStopRow(time: TimelineTime(instant: p(10, 53), zone: pt, prefix: "about"), number: 4, symbol: "mappin", title: "Sandpoint", subtitle: "no fixed time")
                DriveRow(leave: p(10, 53), park: p(12, 18), distance: .tenths(729, .miles), basis: "Sample", hasLines: true)
                DriveLinesRow { DriveLine("2.3 gal · $7.13 at $3.098") }
                PlaceStopRow(time: TimelineTime(instant: p(12, 18), zone: pt, prefix: "about"), number: 5, symbol: "cup.and.saucer.fill", title: "Spokane",
                             subtitle: "no fixed time · rest", spine: .end)
            }
        }
    }

    @Test func aRoadDay() async throws {
        try await ComponentSnapshot.assertMatches(RoadDay(), name: "timeline-road-day", size: CGSize(width: 402, height: Self.canvas(ios: 600, mac: 480)), axHeightScale: 3.4)
    }

    /// The row with two lines under its drive, on its own.
    private struct DriveWithTwoLines: View {
        var body: some View {
            PrefixedColumn(width: 370) {
                LeaveRow(leaveBy: Sample.at(10, 9, 52), zone: Sample.denver, title: "Leave Libby", detail: .noFixedArrival, spine: .start)
                DriveRow(leave: Sample.at(10, 9, 52), park: Sample.at(10, 11, 53), distance: .tenths(1053, .miles), basis: "Sample", hasLines: true)
                DriveLinesRow {
                    VStack(alignment: .leading, spacing: 0) {
                        DriveLine("3.3 gal · $10.22 at $3.098")
                        DriveLine("Enters PDT (−1 h)")
                    }
                }
                ParkRow(park: Sample.at(10, 11, 53), next: Sample.at(10, 12, 3), zone: Sample.denver, spine: .end)
            }
        }
    }

    @Test func aDriveWithTwoLines() async throws {
        try await ComponentSnapshot.assertMatches(DriveWithTwoLines(), name: "timeline-drive-lines", size: CGSize(width: 402, height: Self.canvas(ios: 195, mac: 140)), axHeightScale: 4.0)
    }

    /// The Leave row's captions, one under each: Latest time to leave, Day start, No rest; and a leave on another date than the pane's with its weekday.
    private struct Captions: View {
        var body: some View {
            let pane = LocalDay(year: 2026, month: 12, day: 10)
            PrefixedColumn(width: 370) {
                LeaveRow(leaveBy: Sample.at(10, 6, 8, 35), zone: Sample.denver, title: "Leave Lodging in Moab", detail: .latestTimeToLeave, paneDay: pane, spine: .start)
                LeaveRow(leaveBy: Sample.at(10, 8, 0), zone: Sample.denver, title: "Leave Delicate Arch", detail: .dayStart, paneDay: pane)
                LeaveRow(leaveBy: Sample.at(10, 8, 34), zone: Sample.denver, title: "Leave Goblin Valley", detail: .noRest, paneDay: pane)
                LeaveRow(leaveBy: Sample.at(9, 23, 10), zone: Sample.denver, title: "Leave Horseshoe Bend", detail: .noFixedArrival, paneDay: pane)
                LeaveRow(leaveBy: Sample.at(11, 0, 30), zone: Sample.denver, title: "Leave Fuel in Hanksville", detail: .latestTimeToLeave, paneDay: pane, spine: .end)
            }
        }
    }

    @Test func theLeaveCaptionsAndAWeekday() async throws {
        try await ComponentSnapshot.assertMatches(Captions(), name: "timeline-leave-captions", size: CGSize(width: 402, height: Self.canvas(ios: 300, mac: 230)), axHeightScale: 4.0)
    }
}
