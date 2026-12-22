import Foundation
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// A stop's lane time carries its zone's abbreviation when the place's clock offset differs from the device's at that instant (DESIGN 6.1, Clock
// time: "offsets compared, not zone names; `PlaceZone.abbreviation(of:at:comparedTo:)`"; 4.4: "about 10:53 AM PDT"). It sits in the lane's under-line
// slot, the one a day word takes, joined to it as the day word and zone read beside a chip: "tomorrow · PST" (6.1, the Day word and Clock time rows).
// The tests read `TripTimeline.laneTime`, the function `TripView.placeTime` calls, so what is asserted is what the row is built with.

private let denver = TimeZone(identifier: "America/Denver")!
private let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
private let us = TimelineLines.us

/// `(name, text, prefix, under-line)` of every stop that is drawn as a place row (a lodging or waypoint; a Photo stop's lane is the kit's own `StopRow`).
private func lanes(_ run: TimelineRun, day: Int, device: TimeZone) -> [(name: String, text: String, prefix: String?, under: String?)] {
    run.items(day: day).compactMap { item in
        guard case .stop(let s, let arriveBy) = item.kind, s.kind != .light else { return nil }
        let time = TripTimeline.laneTime(s, arriveBy: arriveBy, device: device, locale: us)
        return (s.name, TimelineLines.plain(time.text ?? ""), time.prefix, time.dayWord)
    }
}

@Suite("Timeline: a stop's lane carries its zone when the clock differs (R20-F)") struct TripTimelineLaneZoneTests {
    private let run = TimelineMontana().run()

    @Test func sandpointAndSpokaneCarryPDTWithAMountainDevice() {
        let sunday = lanes(run, day: 1, device: denver)
        #expect(sunday.map(\.name) == ["Libby", "Sandpoint", "Spokane"])
        #expect(sunday.map(\.under) == [nil, "PDT", "PDT"], "\(sunday)")
        // The time itself is unchanged: the place's own clock, still "about".
        #expect(sunday.map(\.text) == ["9:37 AM", "10:53 AM", "12:18 PM"] && sunday.allSatisfy { $0.prefix == "about" }, "\(sunday)")
    }

    @Test func theSaturdayStopsCarryNoneWithAMountainDevice() {
        let saturday = lanes(run, day: 0, device: denver)
        #expect(saturday.count == 2 && saturday.allSatisfy { $0.under == nil }, "\(saturday)")
    }

    @Test func aPacificDeviceReadsTheOtherWay() {
        // The clock on the wall of a Pacific phone: Sandpoint and Spokane agree with it, every Mountain stop is the one that differs.
        #expect(lanes(run, day: 1, device: losAngeles).map(\.under) == ["MDT", nil, nil])
        #expect(lanes(run, day: 0, device: losAngeles).map(\.under) == ["MDT", "MDT"])
    }

    @Test func aStopWithNoTimeCarriesNone() throws {
        // A Libby with no time of its own: the lane is "–:––" and no zone follows it.
        let libby = try #require(run.items(day: 1).compactMap { item -> BuildStop? in if case .stop(let s, _) = item.kind, s.name == "Libby" { s } else { nil } }.first)
        var bare = libby
        bare.arriveAbout = nil
        bare.time = nil
        let time = TripTimeline.laneTime(bare, arriveBy: nil, device: losAngeles, locale: us)
        #expect(time.text == "–:––" && time.dayWord == nil && time.prefix == nil)
    }

    @Test func aBackwardTimedStopCarriesItsZoneToo() throws {
        // An opener timed backward draws its arrive-by with no "about": the zone follows it all the same.
        let sandpoint = try #require(run.items(day: 1).compactMap { item -> BuildStop? in if case .stop(let s, _) = item.kind, s.name == "Sandpoint" { s } else { nil } }.first)
        let arriveBy = try #require(sandpoint.arriveAbout)
        let time = TripTimeline.laneTime(sandpoint, arriveBy: arriveBy, device: denver, locale: us)
        #expect(time.prefix == nil && time.dayWord == "PDT")
    }

    @Test func theZoneJoinsADayWordAsItDoesBesideAChip() {
        // DESIGN 6.1: "beside a chip it goes with the day word", as in "tomorrow · PST".
        #expect(TripTimeline.laneUnderLine(dayWord: "tomorrow", zone: "PST") == "tomorrow · PST")
        #expect(TripTimeline.laneUnderLine(dayWord: nil, zone: "PDT") == "PDT")
        #expect(TripTimeline.laneUnderLine(dayWord: "Thu", zone: nil) == "Thu")
        #expect(TripTimeline.laneUnderLine(dayWord: nil, zone: nil) == nil)
    }

    @Test func noMontanaLeaveOrParkRowIsOnADifferentClockThanTheMountainDevice() {
        // What the kit's own rows (Leave, Park, Walk in, Set up, Spare) would carry if they took the zone: nothing in Montana, so no image of it moves with them.
        var checked = 0
        for day in 0..<2 {
            for item in run.items(day: day) {
                switch item.kind {
                case .leave(let l):
                    guard let at = l.leaveBy else { continue }
                    checked += 1
                    #expect(l.zone.secondsFromGMT(for: at) == denver.secondsFromGMT(for: at), "\(l.title)")
                case .park(let park?, _, let zone, _):
                    checked += 1
                    #expect(zone.secondsFromGMT(for: park) == denver.secondsFromGMT(for: park))
                default: break
                }
            }
        }
        #expect(checked == 4, "Montana's two Saturday and two Sunday Leave rows (Great Falls, Logan Pass, the lodge, Libby)")
    }
}

@MainActor @Suite("Timeline: Canyon Country's lanes carry no zone (R20-F)", .serialized) struct TripTimelineLaneZoneSampleTests {
    private func canyon() async throws -> (rows: [BuildRow], device: TimeZone) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        return (f.models.buildModel(for: try #require(f.canyonCountry).id).rows, f.models.deviceZone)
    }

    private func laneZones(_ rows: [BuildRow], day: Int, device: TimeZone) -> [String?] {
        TripTimeline.items(day: day, rows: rows, locale: us).compactMap { item -> String?? in
            guard case .stop(let s, let arriveBy) = item.kind, s.kind != .light else { return nil }
            return .some(TripTimeline.laneTime(s, arriveBy: arriveBy, device: device, locale: us).dayWord)
        }
    }

    @Test func everyLaneIsWithoutOneInDecemberPageIncluded() async throws {
        // Page is in Arizona (America/Phoenix) and the device is Denver: the names differ, the offsets agree in December (MST both).
        let (rows, device) = try await canyon()
        var seen = 0
        for day in 0..<4 {
            let zones = laneZones(rows, day: day, device: device)
            seen += zones.count
            #expect(zones.allSatisfy { $0 == nil }, "day \(day + 1): \(zones)")
        }
        #expect(seen > 0)
        #expect(rows.contains { if case .stop(let s) = $0.kind { s.timeZone.identifier == "America/Phoenix" } else { false } }, "the sample has a stop on Page's clock")
    }

    @Test func aPacificDeviceReadsEveryCanyonCountryLaneAsMST() async throws {
        let (rows, _) = try await canyon()
        var seen = 0
        for day in 0..<4 {
            let zones = laneZones(rows, day: day, device: losAngeles)
            seen += zones.count
            #expect(zones.allSatisfy { $0 == "MST" }, "day \(day + 1): \(zones)")
        }
        #expect(seen > 0)
    }
}
