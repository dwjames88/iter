import Foundation
import Testing
import IterModel
@testable import IterFeatures
@testable import IterScreens

// The trip's timeline on the sample trip, Canyon Country (SAMPLE-DATA 4), through the same fixture the panel screens use: its header, its
// Thursday in tenths and its Friday once the trip has a costs store and so a day start. The Montana tests of the road day are in
// `TripTimelineTests.swift`.

@MainActor @Suite("Timeline: Canyon Country", .serialized) struct TripTimelineSampleTests {
    private let us = TimelineLines.us

    @Test func thursdaysDrivesReadInTenths() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        let text = TimelineLines.lines(TripTimeline.items(day: 2, rows: model.rows, locale: us))
        // DESIGN 2.5 acceptance 7, with the figures of 6.1: each leg's metres converted and rounded once.
        #expect(text.prefix(3) == ["6:08 AM Leave Lodging in Moab · Latest time to leave", "38 min · 27.8 mi · Estimated", "6:46 AM Park · 9 min margin"], "\(text)")
        #expect(text.contains("57 min · 41.0 mi · Estimated"), "\(text)")
    }

    @Test func noCanyonCountryDriveCarriesAClockLine() async throws {
        // Page is in Arizona: the same offset as Utah in December (the sample's days), so no drive of the sample enters another clock.
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        for day in 0..<4 {
            let drives = TripTimeline.items(day: day, rows: model.rows, locale: us).compactMap { item -> TimelineItem.Drive? in if case .drive(let d) = item.kind { d } else { nil } }
            #expect(!drives.isEmpty && drives.allSatisfy { $0.lines.isEmpty }, "day \(day + 1)")
        }
    }

    @Test func theHeaderReadsTheTripsDistanceInTenthsAndTheDaysAddUpToIt() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        let header = try #require(model.header)
        #expect(TripView.distanceText(header, isLoadingDrives: false, locale: us) == "432.7 mi")
        let days = model.rows.compactMap { row -> BuildDayHeader? in if case .dayHeader(let h) = row.kind { h } else { nil } }
        #expect(days.map(\.distanceTenths) == [51, 2494, 688, 1094] && header.distanceTenths == 4327)
        // Each day's drive rows add up to the day's distance, and the days to the header.
        var total = 0
        for day in 0..<4 {
            let tenths = TripTimeline.items(day: day, rows: model.rows, locale: us).compactMap { item -> Int? in
                if case .drive(let d) = item.kind, case .tenths(let n, _) = d.distance { n } else { nil }
            }.reduce(0, +)
            #expect(tenths == days[day].distanceTenths, "day \(day + 1)")
            total += tenths
        }
        #expect(total == header.distanceTenths)
    }

    /// DESIGN 2.5 acceptance 9, E25: with a costs store the trip is timed from its 8:00 AM start, so Friday's fuel stop is timed forward from it
    /// ("about"), the opener reads "Day start" and Goblin Valley's leave-by stays where its window puts it.
    @Test func fridayWithAStoreOpensOnTheDayStartAndTimesTheFuelStopForward() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        model.attachCosts(store: InMemoryCostsStore(now: { PanelFixture.clock }))
        let fuel = try #require(model.stops.first { $0.name == "Fuel in Hanksville" })
        let items = TripTimeline.items(day: 3, rows: model.rows, locale: us)
        let text = TimelineLines.lines(items)
        #expect(text[0] == "8:00 AM Leave Delicate Arch · Day start", "\(text)")
        #expect(text[1].hasPrefix("2 h 6 min · ") && text[1].hasSuffix(" mi · Estimated"), "\(text)")
        #expect(text[2] == "about 10:06 AM · \(fuel.number) Fuel in Hanksville", "no Park row before a stop timed forward: \(text)")
        #expect(text[3].hasPrefix("10:26 AM Spare 5 h"), "\(text)")
        #expect(text[4] == "3:28 PM Leave Fuel in Hanksville · Fits", "\(text)")
        #expect(!text.contains { $0.contains("Latest time to leave") }, "the day start replaces the backward day's words: \(text)")
    }
}

@MainActor @Suite("Timeline: Start Trip (R11-12)") struct TripTimelineStartTripTests {
    @Test func startTripShowsOnEveryPlatformWhenTheFirstDayIsTodayOrTomorrow() {
        let today = LocalDay(year: 2026, month: 12, day: 7)
        #expect(TripView.showsStartTrip(firstDay: today, today: today))
        #expect(TripView.showsStartTrip(firstDay: today.adding(days: 1), today: today))
        #expect(!TripView.showsStartTrip(firstDay: today.adding(days: 2), today: today))
        #expect(!TripView.showsStartTrip(firstDay: today.adding(days: -1), today: today))
    }
}
