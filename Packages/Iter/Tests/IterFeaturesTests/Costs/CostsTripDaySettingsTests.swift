import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterSky
@testable import IterFeatures

/// The one reading of the stored day fields into the scheduler's `DaySettings`. The app does not pass it to the scheduler yet; the cost
/// samples (`CostsPreviewData`) are scheduled with it.
@Suite struct CostsTripDaySettingsTests {
    let eight = LocalTime(hour: 8, minute: 0)

    @Test func anUntouchedTripStartsAt8WithAn8HourLimitUnlikeTodaysUnwiredSchedulerSoTheSampleFridayRetimesWhenWired() {
        let days = TripCostFields.empty.daySettings(dayCount: 2)
        #expect(days == DaySettings(start: eight, drivingLimitMinutes: 480))
        #expect(days != DaySettings.none)
    }

    @Test func theDrivingLimitPassesThroughDrivingLimitOnly() {
        // Stored nil is 8 h; 0 is No limit, which is the scheduler's nil; n is n; a figure off the stepper is the 8 h default.
        #expect(TripCostFields(drivingLimitMinutes: nil).daySettings(dayCount: 1).drivingLimitMinutes == 480)
        #expect(TripCostFields(drivingLimitMinutes: 0).daySettings(dayCount: 1).drivingLimitMinutes == nil)
        #expect(TripCostFields(drivingLimitMinutes: 300).daySettings(dayCount: 1).drivingLimitMinutes == 300)
        #expect(TripCostFields(drivingLimitMinutes: 45).daySettings(dayCount: 1).drivingLimitMinutes == 480)
    }

    @Test func theStartAndEachDaysOwnStartAreKeyedByDay() {
        let fields = TripCostFields(dayStartMinutes: 390, dayStartOverrides: [0: 420, 2: 315, 3: 300, 1: 1_500, -1: 360])
        let days = fields.daySettings(dayCount: 3)
        #expect(days.start == LocalTime(hour: 6, minute: 30))
        // Day 3 is past the trip, day 1's 1:00 AM next day is unknown, and no day is -1: none of them is given.
        #expect(days.startOverrides == [0: LocalTime(hour: 7, minute: 0), 2: LocalTime(hour: 5, minute: 15)])
        // A stored start that is no time of day is unknown, so the trip takes the default.
        #expect(TripCostFields(dayStartMinutes: 1_440).daySettings(dayCount: 1).start == eight)
    }

    @Test func theLatestArrivalIsATimeOfDayOrNone() {
        #expect(TripCostFields(latestArrivalMinutes: 1_320).daySettings(dayCount: 1).latestArrival == LocalTime(hour: 22, minute: 0))
        #expect(TripCostFields(latestArrivalMinutes: 1_439).daySettings(dayCount: 1).latestArrival == LocalTime(hour: 23, minute: 59))
        #expect(TripCostFields(latestArrivalMinutes: 1_500).daySettings(dayCount: 1).latestArrival == nil)
        #expect(TripCostFields.empty.daySettings(dayCount: 1).latestArrival == nil)
    }

    /// Each sample is scheduled with its trip's own day settings (both untouched: 8:00 AM, 8 hours), so its drive rows leave when its
    /// hand-written facts say (SAMPLE-DATA 4 and 6). Their clock minutes stay the Driving figures, whole minutes from a whole-minute start
    /// (`CostsPreviewDataTests.drivingMinutesAreTheLayoutsDriveRows`).
    @Test @MainActor func theSamplesAreScheduledWithTheirTripsOwnDaySettingsAndAgreeWithTheirFacts() throws {
        let montana = CostsPreviewData.montana()
        let drives = TripCostInputs.drives(montana.layout)
        // Saturday: Great Falls at 8:00 AM MDT, Logan Pass 11:45 AM for two hours. Sunday: the lodge at 8:00 AM MDT, Libby 9:37 AM for
        // 15 min, Sandpoint 11:53 AM MDT (10:53 AM PDT).
        #expect(drives.map { $0.leaveBy?.timeIntervalSince1970 }
                == [1_812_808_800, 1_812_829_500, 1_812_895_200, 1_812_901_920, 1_812_909_180] as [TimeInterval?])
        let seconds = drives.map { $0.leg?.seconds ?? 0 }
        // The facts' leave and arrive are the layout's: the lodge at 3:14 PM MDT, Spokane at 12:18 PM PDT.
        #expect(montana.schedule[0].leave == drives[0].leaveBy && montana.schedule[0].arrive == drives[1].leaveBy?.addingTimeInterval(seconds[1]))
        #expect(montana.schedule[1].leave == drives[2].leaveBy && montana.schedule[1].arrive == drives[4].leaveBy?.addingTimeInterval(seconds[4]))
        // Canyon Country's Friday leaves Delicate Arch at the 8:00 AM MST day start (IterPlan's `DayStartCanyonCountry`): the drive to
        // Fuel in Hanksville, the trip's seventh.
        let sample = CostsPreviewData.canyonCountryCosts()
        let canyon = TripCostInputs.drives(sample.basis.layout)
        #expect(canyon.count == 8 && canyon[6].leaveBy == Date(timeIntervalSince1970: 1_797_001_200))
        // Thursday opens with Mesa Arch, a light stop held by its sunrise window, and a day start governs flexible stops only
        // (`Scheduler.schedule`): the drive leaves at 6:08 AM MST, the facts' leave cut to the minute as it is shown, before the 8:00 AM
        // start and rightly unflagged. Under the trip's own settings the scheduler flags no day, and the facts carry no flag.
        let thursday = try #require(canyon[4].leaveBy)
        #expect(Date(timeIntervalSince1970: (thursday.timeIntervalSince1970 / 60).rounded(.down) * 60) == sample.thursday.leave)
        let trip = sample.basis.trip
        let windows = Scheduler().sessionWindows(for: trip, engine: LightEngine(ephemeris: MemoizedEphemeris.shared))
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: windows, legs: [:],
                                            days: TripCostFields.empty.daySettings(dayCount: trip.dayCount))
        #expect(schedule.dayFlags.isEmpty && sample.thursday.flags.isEmpty)
    }
}
