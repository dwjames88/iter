import Foundation
import Testing
import IterAstro
import IterCosts
import IterModel
import IterPlan
import IterSky
import IterStore
@testable import IterFeatures

// E25 in the builder (wave 2R, B2 item 1): where the model has a costs store, the plan honours the trip's day settings; where it has none,
// nothing moves. Canyon Country is the sample the wireframes draw (Friday: SAMPLE-DATA section 4), Montana the road trip (section 6).

private let denver = TimeZone(identifier: "America/Denver")!
private let sampleNow = ISO8601DateFormatter().date(from: "2026-12-08T01:20:00Z")!

private func hm(_ date: Date?, _ zone: TimeZone = denver) -> String { shownTime(date, in: zone) }

/// The sample trip as the app builds it, at the wireframes' clock, with no route fetched (every leg a straight-line estimate).
@MainActor
private func sampleModel() throws -> (model: BuildModel, container: AppContainer, trip: Trip) {
    var options = LaunchOptions()
    options.fixedLocation = Coordinate(latitude: 38.5733, longitude: -109.5498)
    options.seedTrip = true
    let container = try AppContainer.sample(options: options, now: { sampleNow }, seed: true)
    let trip = try #require(container.library.trips.values().first { $0.name == SampleLibrary.tripName })
    return (container.makeBuildModel(tripID: trip.id), container, trip)
}

/// A drive row's words as the screens read them.
private func words(_ d: BuildDrive) -> String {
    let spare = d.spareSeconds.map { String($0) } ?? "-"
    let caption = d.leaveCaption == nil ? "-" : "caption"
    return "\(d.fromName) leave \(hm(d.leaveBy)) park \(hm(d.arrive)) by \(hm(d.parkBy)) \(d.shownMinutes ?? -1) \(String(describing: d.rule)) \(spare) \(caption)"
}

/// Every row's timeline words, so two plans can be compared row for row.
@MainActor
private func timeline(_ model: BuildModel) -> [String] {
    model.rows.map { row in
        switch row.kind {
        case .drive(let d): "drive " + words(d)
        case .transfer(let t): "transfer " + (t.drive.map(words) ?? "-")
        case .stop(let s): "stop \(s.name) \(hm(s.time)) about \(hm(s.arriveAbout)) until \(hm(s.shootUntil)) \(s.number)"
        case .dayHeader(let h): "day \(h.index) \(h.stopCount) \(h.drivingShownMinutes)"
        default: row.id
        }
    }
}

@MainActor
@Suite("Build: the day settings of the costs store") struct BuildDaySettingsTests {
    // MARK: Item 1 (a), (b): Canyon Country's Friday

    @Test func fridayIsReTimedForwardFromTheEightOClockStartOnceTheStoreIsAttached() throws {
        let (model, _, trip) = try sampleModel()
        defer { model.close() }
        let fuel = try #require(trip.stops.first { $0.place.name == "Fuel in Hanksville" })
        // Today (no store): the backward day, leave Delicate Arch 12:44 PM.
        #expect(hm(model.drive(into: "Fuel in Hanksville")?.leaveBy) == "12:44")
        #expect(model.drive(into: "Fuel in Hanksville")?.leaveCaption == nil)
        model.attachCosts(store: InMemoryCostsStore(now: { sampleNow }))
        let drive = try #require(model.drive(into: "Fuel in Hanksville"))
        // E25, IterPlanTests' DayStartCanyonCountry: leave Delicate Arch 8:00 AM (15:00Z, "Day start"), Fuel in Hanksville about 10:06 AM,
        // 20 min there, leave 10:26 AM, Goblin Valley's leave-by stays 3:28 PM, a spare of 5 h 2 min.
        #expect(drive.leaveBy == Date(timeIntervalSince1970: 1_797_001_200) && drive.dayStart == drive.leaveBy)
        #expect(drive.leaveCaption == .dayStart)
        #expect(hm(drive.leaveBy) == "08:00" && hm(drive.arrive) == "10:06" && drive.shownMinutes == 126)
        let stop = try #require(model.stop(named: "Fuel in Hanksville"))
        #expect(stop.id == fuel.id && hm(stop.arriveAbout) == "10:06" && hm(stop.shootUntil) == "10:26")
        let goblin = try #require(model.drive(into: "Goblin Valley"))
        #expect(hm(goblin.leaveBy) == "15:28" && goblin.rule == .deadline && goblin.shownSpareMinutes == 302)
        guard case .fits(let spare)? = goblin.fit else { Issue.record("expected Fits, got \(String(describing: goblin.fit))"); return }
        #expect(spare == goblin.spareSeconds)
        #expect(goblin.leaveCaption == nil)
    }

    @Test func thursdayAndTheTripsDrivingAreUnchangedByTheDayStart() throws {
        let (model, _, _) = try sampleModel()
        defer { model.close() }
        let before = model.rows
        let drivingBefore = model.header?.drivingShownMinutes
        model.attachCosts(store: InMemoryCostsStore(now: { sampleNow }))
        // Every bound opener (a sunrise stop) keeps its times, so Tuesday to Thursday read as before, Thursday's driving 1 h 35 min.
        #expect(model.rows.filter { $0.day <= 2 } == before.filter { $0.day <= 2 })
        let days = model.dayHeaders()
        #expect(days.map(\.drivingShownMinutes) == [7, 343, 95, 150])
        #expect(days[2].drivingShownMinutes == 95)
        // The trip's Driving is 9 h 55 min before and after: Friday's fuel stop is driven for the same 126 min, only later.
        #expect(drivingBefore == 595 && model.header?.drivingShownMinutes == 595)
        #expect(model.drive(into: "Mesa Arch").map { hm($0.leaveBy) } == "06:08")
    }

    // MARK: Item 1 (e): no store, nothing moves

    @Test func withNoStoreThePlanIsTodaysRowForRow() throws {
        let (model, _, trip) = try sampleModel()
        defer { model.close() }
        #expect(model.costsStore == nil && model.costsUpdateCount == 0)
        // The plan the scheduler gives with no day settings, as the timeline reads it.
        let engine = LightEngine(ephemeris: Astronomy())
        let ordered = trip.stopsInTripOrder
        var legs: [LegKey: Leg] = [:]
        for (a, b) in zip(ordered, ordered.dropFirst()) { legs[LegKey(a.id, b.id)] = Leg.estimate(from: a.place.coordinate, to: b.place.coordinate) }
        let windows = Scheduler().sessionWindows(for: trip, engine: engine)
        let today = Scheduler().schedule(trip: trip, start: nil, windows: windows, legs: legs)
        let schedule = try #require(model.lastSchedule)
        #expect(schedule.dayFlags.isEmpty && schedule.stops.allSatisfy { $0.dayStart == nil })
        for expected in today.stops {
            let actual = try #require(schedule.schedule(for: expected.stopID))
            #expect(hm(actual.leaveBy) == hm(expected.leaveBy) && hm(actual.arriveBy) == hm(expected.arriveBy))
            #expect(hm(actual.departAt) == hm(expected.departAt) && actual.leaveRule == expected.leaveRule && actual.safetyMargin == expected.safetyMargin)
            #expect(actual.issues == expected.issues && actual.spareSeconds == expected.spareSeconds && actual.transferTiming == expected.transferTiming)
        }
        // Friday's backward day, and every drive without a caption.
        #expect(hm(model.drive(into: "Fuel in Hanksville")?.leaveBy) == "12:44" && hm(model.drive(into: "Goblin Valley")?.leaveBy) == "15:28")
        #expect(model.rows.compactMap(\.drive).allSatisfy { $0.leaveCaption == nil && $0.dayStart == nil })
        #expect(model.header?.drivingShownMinutes == 595)
    }

    @Test func theDefaultsMoveOnlyFridaysFlexibleOpener() throws {
        let (model, _, _) = try sampleModel()
        defer { model.close() }
        let before = timeline(model)
        let store = InMemoryCostsStore(now: { sampleNow })
        model.attachCosts(store: store)
        let after = timeline(model)
        #expect(before.count == after.count)
        // The only rows that move are the ones of Friday's flexible opener: its Leave row (and its transfer card), its stop and the
        // spare of the drive after it.
        let moved = zip(before, after).filter { $0 != $1 }.map(\.1)
        #expect(!moved.isEmpty && moved.allSatisfy { $0.contains("Hanksville") || $0.contains("Delicate Arch") || $0.contains("Goblin") || $0.hasPrefix("transfer Delicate Arch") })
    }

    // MARK: Item 1 (c), (d): Montana

    @Test func aDaysOwnStartMovesOnlyThatDay() async throws {
        let m = try MontanaTrip()
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        model.attachCosts(store: store)
        #expect(await m.load(model))
        // The default: 8:00 AM both days (SAMPLE-DATA section 6).
        #expect(hm(model.drive(into: "Logan Pass")?.leaveBy) == "08:00" && hm(model.drive(into: "Libby")?.leaveBy) == "08:00")
        #expect(model.drive(into: "Libby")?.leaveBy == Date(timeIntervalSince1970: 1_812_895_200))
        #expect(model.drive(into: "Libby")?.leaveCaption == .dayStart)
        var fields = store.tripCosts(m.record.id)
        fields.dayStartOverrides = [1: 450]
        store.setTripCosts(fields, for: m.record.id, actionName: "Day Start", undoManager: nil)
        model.refreshIfChanged()
        // Day 2 (index 1) leaves at 7:30 AM (1,812,893,400); Saturday still leaves at 8:00 AM.
        #expect(model.drive(into: "Libby")?.leaveBy == Date(timeIntervalSince1970: 1_812_893_400))
        #expect(model.drive(into: "Logan Pass")?.leaveBy == Date(timeIntervalSince1970: 1_812_808_800))
        // The trip's own start moves every day without an override of its own.
        fields.dayStartOverrides = [:]
        fields.dayStartMinutes = 420
        store.setTripCosts(fields, for: m.record.id, actionName: "Day Start", undoManager: nil)
        model.refreshIfChanged()
        #expect(hm(model.drive(into: "Logan Pass")?.leaveBy) == "07:00" && hm(model.drive(into: "Libby")?.leaveBy) == "07:00")
    }

    @Test func theDrivingLimitAndTheLatestArrivalFlagTheDaysOverThem() async throws {
        let m = try MontanaTrip()
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        model.attachCosts(store: store)
        #expect(await m.load(model))
        // 314 and 303 minutes of driving are under the default 8 h; nothing is flagged.
        #expect(model.lastSchedule?.dayFlags == [:])
        var fields = store.tripCosts(m.record.id)
        fields.drivingLimitMinutes = 60
        store.setTripCosts(fields, for: m.record.id, actionName: "Driving Limit", undoManager: nil)
        model.refreshIfChanged()
        #expect(model.lastSchedule?.dayFlags == [0: [.overDrivingLimit], 1: [.overDrivingLimit]])
        // No limit at all (stored 0): the same days are not flagged.
        fields.drivingLimitMinutes = DrivingLimit.noLimit.stored
        store.setTripCosts(fields, for: m.record.id, actionName: "Driving Limit", undoManager: nil)
        model.refreshIfChanged()
        #expect(model.lastSchedule?.dayFlags == [:])
        // A 3:00 PM latest arrival: Saturday's 3:14 PM MDT is after it, Sunday's 12:18 PM PDT is not.
        fields.drivingLimitMinutes = nil
        fields.latestArrivalMinutes = 15 * 60
        store.setTripCosts(fields, for: m.record.id, actionName: "Latest Arrival", undoManager: nil)
        model.refreshIfChanged()
        #expect(model.lastSchedule?.dayFlags == [0: [.pastLatestArrival]])
    }

    @Test func aWriteToTheStoreReachesTheRowsOnItsOwnWhileTheModelIsOpen() async throws {
        let m = try MontanaTrip()
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        model.attachCosts(store: store)
        #expect(await m.load(model))
        var fields = store.tripCosts(m.record.id)
        fields.dayStartMinutes = 6 * 60
        store.setTripCosts(fields, for: m.record.id, actionName: "Day Start", undoManager: nil)
        let moved = await settle { hm(model.drive(into: "Logan Pass")?.leaveBy) == "06:00" }
        #expect(moved, "the store's revision is watched like the library's")
    }

    @Test func daySettingsReadTheStoredFieldsTheWayTheCostsStoreDefinesThem() {
        // Nothing written: 8:00 AM, the 8 h default, no latest arrival (A20 H4, R9-6).
        #expect(BuildModel.daySettings(from: .empty) == DaySettings(start: LocalTime(hour: 8, minute: 0), drivingLimitMinutes: 480))
        var fields = TripCostFields()
        fields.dayStartMinutes = 6 * 60 + 45
        fields.dayStartOverrides = [2: 9 * 60]
        fields.drivingLimitMinutes = 0
        fields.latestArrivalMinutes = 22 * 60
        #expect(BuildModel.daySettings(from: fields) == DaySettings(
            start: LocalTime(hour: 6, minute: 45), startOverrides: [2: LocalTime(hour: 9, minute: 0)], drivingLimitMinutes: nil,
            latestArrival: LocalTime(hour: 22, minute: 0)))
        // A stored limit that is not one of the steps reads as the default; one that is, as itself.
        fields.drivingLimitMinutes = 45
        #expect(BuildModel.daySettings(from: fields).drivingLimitMinutes == 480)
        fields.drivingLimitMinutes = 600
        #expect(BuildModel.daySettings(from: fields).drivingLimitMinutes == 600)
        // A start outside the day is kept inside it.
        fields.dayStartMinutes = 5_000
        #expect(BuildModel.daySettings(from: fields).start == LocalTime(hour: 23, minute: 59))
    }
}
