import Foundation
import Testing
import IterModel
import IterSources
import IterSky
import IterStore
import IterAstro
import IterConditions
@testable import IterFeatures

// The worked example of docs/redesign/wireframes/SAMPLE-DATA.md section 3: Mesa Arch in sample mode with the fixed clock
// Mon 7 Dec 2026 18:20 in Moab (2026-12-07T18:20:00-07:00 = 2026-12-08T01:20:00Z), the numbers wireframe 05 draws.
// The lines starting "SAMPLE" are what the code produced, printed for the report.

private let fixedNow = ISO8601DateFormatter().date(from: "2026-12-08T01:20:00Z")!
private let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)

// MARK: Test-local formatting (the real formatters belong to the UI kit; these only print and prove the values are enough)

private func clock12(_ h: Int, _ m: Int) -> String { "\(h % 12 == 0 ? 12 : h % 12):\(String(format: "%02d", m)) \(h < 12 ? "AM" : "PM")" }

private func dayWord(_ offset: Int, weekday: String) -> String {
    switch offset {
    case 0: "today"
    case 1: "tomorrow"
    case -1: "yesterday"
    default: weekday
    }
}

private func weekday(_ d: LocalDay) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "EEE"
    f.timeZone = TimeZone(identifier: "UTC")!
    return f.string(from: d.noon(in: TimeZone(identifier: "UTC")!))
}

private func agePhrase(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds / 60)
    if minutes < 1 { return "just now" }
    if minutes < 120 { return "\(minutes) min ago" }
    return "\(minutes / 60) h ago"
}

/// "Sample data · run 6:00 PM · just now", the form of DESIGN 6.1 "Source line", with the shield word for a military origin.
private func sourceLine(_ f: FreshnessFact) -> String {
    var parts: [String] = []
    if f.isMilitary { parts.append("[shield] Military" + (f.origin.map { " (\($0.label))" } ?? "")) }
    parts.append(f.sourceName)
    if let i = f.issued {
        let when = clock12(i.hour, i.minute) + (i.dayOffset == 0 ? "" : " " + dayWord(i.dayOffset, weekday: weekday(i.day)))
        parts.append((f.ageBasis == .observed ? "observed " : "run ") + when)
    }
    parts.append(agePhrase(f.age))
    if f.isStale { parts.append("STALE") }
    return parts.joined(separator: " · ")
}

@MainActor
private func gridText(_ m: ConditionsModel) -> String {
    let header = m.week[0].cells.map { "\(weekday($0.day)) \($0.day.day)" }
    var out = ["                  " + header.map { $0.padding(toLength: 12, withPad: " ", startingAt: 0) }.joined()]
    for row in m.week {
        let cells = row.cells.map { c -> String in
            let conf = c.confidence.map { $0 == .low ? "L" : ($0 == .medium ? "M" : "H") } ?? "-"
            let score = c.score.map(String.init) ?? "–"
            let t = c.start.map { clock12($0.hour, $0.minute) } ?? "no window"
            let flag = c.isNext ? "*" : (c.isSelected ? "o" : " ")
            return "\(score) \(conf)\(flag)\(t)".padding(toLength: 12, withPad: " ", startingAt: 0)
        }
        out.append(ConditionsText.name(row.kind).padding(toLength: 18, withPad: " ", startingAt: 0) + cells.joined())
    }
    return out.joined(separator: "\n")
}

@MainActor
@Suite("ConditionsModel: the sample place at the fixed clock")
struct ConditionsSampleTests {
    private func container() throws -> AppContainer {
        var options = LaunchOptions()
        options.fixedLocation = moab
        options.seedTrip = true
        return try AppContainer.sample(options: options, now: { fixedNow }, seed: true)
    }

    private func settled(_ place: Place, in c: AppContainer, selected: Int = 1) async -> ConditionsModel {
        let today = LocalDay(fixedNow, in: place.timeZone)
        let m = c.makeConditionsModel(place: place, selectedDay: today.adding(days: selected))
        m.start()
        // Every day of the grid at its final tier, as the numbers below are. The selected day is complete well before the outlook,
        // which loads at background priority: a near-term day still waiting for the terrain scores its golden windows 6 to 10 high.
        #expect(await waitUntil(.seconds(120)) { m.status == .complete && m.week.allSatisfy { $0.cells.allSatisfy { $0.tier == .complete } } })
        await m.loadLive()
        return m
    }

    @Test func mesaArchsWeekIsWireframe05CellForCell() async throws {
        let c = try container()
        let mesa = try #require(CuratedSpots.spot(id: "mesa-arch"))
        let m = await settled(mesa, in: c)
        defer { m.stop() }
        print("SAMPLE clock \(fixedNow) = Mon 7 Dec 2026 6:20 PM MST; place \(mesa.name), zone \(mesa.timeZoneIdentifier), selected \(m.selectedDay)")
        print("SAMPLE week rows\n" + gridText(m).split(separator: "\n").map { "SAMPLE " + $0 }.joined(separator: "\n"))

        // SAMPLE-DATA.md: scores, and which are low (L) or medium (M) confidence.
        let scores: [LightWindowKind: [Int]] = [.goldenMorning: [58, 81, 82, 75, 27, 82, 83], .goldenEvening: [36, 78, 75, 74, 43, 71, 81],
                                                .night: [28, 34, 41, 33, 61, 36, 34]]
        let confidence: [LightWindowKind: [Confidence]] = [.goldenMorning: [.high, .medium, .medium, .low, .low, .low, .low],
                                                           .goldenEvening: [.high, .medium, .medium, .low, .low, .low, .low],
                                                           .night: [.high, .medium, .low, .low, .low, .low, .low]]
        #expect(m.week.map(\.kind) == [.goldenMorning, .goldenEvening, .night])
        for row in m.week {
            #expect(row.cells.map(\.score) == scores[row.kind]!.map { Optional($0) }, "\(row.kind)")
            #expect(row.cells.map(\.confidence) == confidence[row.kind]!.map { Optional($0) }, "\(row.kind)")
            #expect(row.cells.map(\.isLowConfidence) == confidence[row.kind]!.map { $0 == .low }, "dashed cells: \(row.kind)")
            #expect(row.cells.allSatisfy { $0.load == .ready })
        }
        // Tue 8 to Mon 14: the first column is tomorrow because every daylight window of 7 Dec has passed.
        #expect(m.week[0].cells.map(\.day.day) == [8, 9, 10, 11, 12, 13, 14] && m.week[0].cells.map(\.dayOffset) == [1, 2, 3, 4, 5, 6, 7])
        // Window times at the place: sunrise 7:24 AM on Tue 8 Dec, and the golden evening that day at 4:17 PM.
        let tueSunrise = try #require(m.week[0].cells.first)
        #expect(tueSunrise.start.map { [$0.hour, $0.minute] } == [7, 24] && tueSunrise.start?.dayOffset == 1 && tueSunrise.start?.zoneIdentifier == "America/Denver")
        #expect(m.week[1].cells.first?.start.map { [$0.hour, $0.minute] } == [16, 17])
        // The next window is Tue 8 Dec's sunrise (Mesa Arch is a sunrise place), and it is the one outlined and shown in module 3.
        #expect(m.week.flatMap(\.cells).filter(\.isNext).map(\.id) == [tueSunrise.id])
        #expect(m.week.flatMap(\.cells).filter(\.isSelected).map(\.id) == [tueSunrise.id])
        #expect(m.headline?.value == 58 && m.headline?.kind == .goldenMorning)
        #expect(!m.week.flatMap(\.cells).contains { $0.isToday })
    }

    @Test func mesaArchsSourceLinesNameTheSampleSourceItsRunAndItsAge() async throws {
        let c = try container()
        let mesa = try #require(CuratedSpots.spot(id: "mesa-arch"))
        let m = await settled(mesa, in: c)
        defer { m.stop() }
        for f in m.freshness { print("SAMPLE source line  \(f.label.padding(toLength: 20, withPad: " ", startingAt: 0)) \(sourceLine(f))   [id \(f.sourceID), origin \(f.origin?.label ?? "none"), fetched \(f.fetchedAt), age \(Int(f.age)) s]") }
        // SAMPLE-DATA.md: "Sample data", run 6:00 PM (01Z), fetched at the fixed clock ("just now"); not military.
        let forecast = try #require(m.freshness(for: .forecast))
        #expect(forecast.sourceName == "Sample data" && forecast.sourceID == SampleConditions.sourceID)
        #expect(forecast.issued.map { [$0.hour, $0.minute, $0.dayOffset] } == [18, 0, 0], "run 6:00 PM today (01Z)")
        #expect(forecast.issuedAt == ISO8601DateFormatter().date(from: "2026-12-08T01:00:00Z"))
        #expect(forecast.fetchedAt == fixedNow && forecast.age == 0 && !forecast.isStale)
        #expect(sourceLine(forecast) == "Sample data · run 6:00 PM · just now")
        for subject in [FreshnessFact.Subject.cloudLayers, .cloudCover, .precipitation, .visibility, .wind] {
            let f = try #require(m.freshness(for: subject), "\(subject)")
            #expect(f.sourceName == "Sample data" && !f.isMilitary && f.origin?.tier == .device && f.origin?.computedOnDevice == true)
        }
        #expect(m.freshness.allSatisfy { !$0.isMilitary }, "no military source in sample mode")
    }

    @Test func todaysCardCarriesTheStationWithItsAgeAndNoMilitaryMark() async throws {
        let c = try container()
        let mesa = try #require(CuratedSpots.spot(id: "mesa-arch"))
        let m = await settled(mesa, in: c, selected: 0)
        defer { m.stop() }
        let o = try #require(m.observation, "today's report holds the nearby station")
        print("SAMPLE observation  \(o.stationName ?? "?") (\(o.stationID ?? "?")) \(o.distanceKm.map { String(format: "%.0f km", $0) } ?? "?") · \(agePhrase(o.ageSeconds)) · military \(o.isMilitary) · \(o.originLabel)")
        let f = try #require(m.freshness(for: .observation))
        print("SAMPLE source line  Observed             \(sourceLine(f))")
        #expect(o.stationName == "Sample airfield (not a real station)" && !o.isMilitary)
        #expect(Int(o.distanceKm ?? 0) == 23 && Int(o.ageSeconds) == 25 * 60)
        #expect(f.age == o.ageSeconds && f.isMilitary == o.isMilitary && !f.isStale)
        #expect(f.detail?.contains("Sample airfield") == true && f.distanceKm.map { Int($0) } == 23)
    }

    @Test func tunnelViewsTimesAreInPacificTimeAndItsDayIsPacificsToday() async throws {
        let c = try container()
        let tunnel = try #require(CuratedSpots.spot(id: "tunnel-view"))
        let m = await settled(tunnel, in: c)
        defer { m.stop() }
        print("SAMPLE week rows (Tunnel View, \(tunnel.timeZoneIdentifier))\n" + gridText(m).split(separator: "\n").map { "SAMPLE " + $0 }.joined(separator: "\n"))
        // 01:20Z on the 8th is 17:20 on Mon 7 Dec in Pacific time: "today" there is the 7th, and Tue 8 is tomorrow.
        #expect(m.outlookDays.first == LocalDay(year: 2026, month: 12, day: 7))
        let next = try #require(m.week.flatMap(\.cells).first { $0.isNext })
        #expect(next.kind == .goldenEvening && next.dayOffset == 1 && next.day.day == 8)
        // SAMPLE-DATA.md: Tunnel View sunset window tomorrow starts 3:59 PM PST.
        #expect(next.start.map { [$0.hour, $0.minute] } == [15, 59] && next.start?.zoneIdentifier == "America/Los_Angeles")
    }
}
