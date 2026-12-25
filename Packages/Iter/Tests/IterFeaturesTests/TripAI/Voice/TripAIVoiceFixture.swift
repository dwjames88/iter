import Foundation
import IterCosts
import IterModel
import IterPlan
@testable import IterFeatures

/// The Montana sample as Siri reads it (SAMPLE-DATA 6, `CostsPreviewData.montana()`): en_US, the device on Mountain time as
/// `CostsModelFixture` has it, miles. Every clock is a fixed instant; `tc10a/check/montana.py` recomputes each one and every figure.
enum TripAIVoiceFixture {
    static let locale = Locale(identifier: "en_US")
    static let mountain = TimeZone(identifier: "America/Denver")!
    static let pacific = TimeZone(identifier: "America/Los_Angeles")!

    // Clocks (epoch seconds; local times in Mountain Daylight Time unless named).
    static let saturday0730: TimeInterval = 1_812_807_000   // Sat Jun 12, 2027, 7:30 AM: the sample's clock
    static let saturday1145: TimeInterval = 1_812_822_300   // Logan Pass's arrival
    static let saturday1300: TimeInterval = 1_812_826_800
    static let saturday1515: TimeInterval = 1_812_834_900   // a minute after the lodge's 3:14 PM arrival
    static let saturdayLastSecond: TimeInterval = 1_812_866_399   // 11:59:59 PM
    static let sundayMidnight: TimeInterval = 1_812_866_400
    static let sunday0030: TimeInterval = 1_812_868_200     // 11:30 PM Saturday in Pacific time
    static let sunday1153: TimeInterval = 1_812_909_180     // Sandpoint's arrival, 10:53 AM Pacific
    static let sundayLastSecond: TimeInterval = 1_812_952_799
    static let mondayMidnight: TimeInterval = 1_812_952_800
    static let juneFirstNoon: TimeInterval = 1_811_872_800  // Tue Jun 1, 2027

    // The sample's instants (E25 from an 8:00 AM day start).
    static let leaveGreatFalls = Date(timeIntervalSince1970: 1_812_808_800)
    static let arriveLogan = Date(timeIntervalSince1970: 1_812_822_300)
    static let leaveLogan = Date(timeIntervalSince1970: 1_812_829_500)
    static let arriveLodge = Date(timeIntervalSince1970: 1_812_834_840)
    static let leaveLodge = Date(timeIntervalSince1970: 1_812_895_200)
    static let arriveLibby = Date(timeIntervalSince1970: 1_812_901_020)
    static let arriveSandpoint = Date(timeIntervalSince1970: 1_812_909_180)
    static let arriveSpokane = Date(timeIntervalSince1970: 1_812_914_280)

    static func context(_ epoch: TimeInterval, zone: TimeZone = TripAIVoiceFixture.mountain,
                        locale: Locale = TripAIVoiceFixture.locale, unit: DistanceUnit = .miles) -> VoiceContext {
        VoiceContext(now: Date(timeIntervalSince1970: epoch), zone: zone, locale: locale, unit: unit)
    }

    // The sample's distances as the cost core works them, in both units from the metres (check/montana.py): miles × 10 is
    // metres × 10000 / 1609344 rounded half up, kilometres × 10 is metres / 100 rounded half up.
    static let toLodge = VoiceDistance(tenthsOfMiles: 584, tenthsOfKilometers: 940)
    static let toLibby = VoiceDistance(tenthsOfMiles: 896, tenthsOfKilometers: 1442)
    static let toSpokane = VoiceDistance(tenthsOfMiles: 729, tenthsOfKilometers: 1173)
    static let wholeTrip = VoiceDistance(tenthsOfMiles: 5012, tenthsOfKilometers: 8066)

    static func day(_ month: Int, _ day: Int, _ year: Int = 2027) -> LocalDay { LocalDay(year: year, month: month, day: day) }

    static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }

    static let montanaTrip = TripSummaryFacts(id: id(1), name: "Montana Loop", startDay: day(6, 12), dayCount: 2, isPinned: false)

    static func trip(_ n: Int, _ name: String, _ start: LocalDay, days: Int, pinned: Bool = false) -> TripSummaryFacts {
        TripSummaryFacts(id: id(n), name: name, startDay: start, dayCount: days, isPinned: pinned)
    }

    /// The sentence with plain spaces where ICU puts a narrow no-break space ("1:45 PM") or a no-break space, so expectations read as typed.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// The sample's schedule as IterPlan's scheduler times it with an 8:00 AM day start (E25): `CostsPreviewData.montana()`'s trip, its
    /// start place and its five routed legs (the fixture's metres and seconds).
    static func schedule(_ montana: MontanaCosts) -> TripSchedule {
        let start = Place(id: montana.trip.startPlaceID!, name: montana.startName, coordinate: montana.legStarts[0]!,
                          timeZoneIdentifier: "America/Denver", category: .landscape, origin: .user)
        let ids = [start.id] + montana.trip.stops.map(\.id), points = [start.coordinate] + montana.trip.stops.map(\.place.coordinate)
        let meters: [Double] = [281_635, 93_986, 144_197, 169_464, 117_321], seconds: [Double] = [13_500, 5_340, 5_820, 7_260, 5_100]
        var legs: [LegKey: Leg] = [:]
        for index in 0..<5 {
            legs[LegKey(ids[index], ids[index + 1])] = Leg(from: points[index], to: points[index + 1], seconds: seconds[index],
                                                           meters: meters[index], isEstimate: false)
        }
        return Scheduler().schedule(trip: montana.trip, start: start, windows: [:], legs: legs,
                                    days: DaySettings(start: LocalTime(hour: 8, minute: 0)))
    }

    // The sample's facts, as the voice service fills them (TC10b), for the sentences of brief 3.3.

    static func nextMoveAtOne(estimated: Bool = false) -> NextMoveFacts {
        NextMoveFacts(tripName: "Montana Loop", from: "Logan Pass", to: "Lodge at Whitefish Lake",
                      leave: VoiceTime(leaveLogan, zone: mountain), leaveWord: .by, driveMinutes: 89, distance: toLodge,
                      arrive: VoiceTime(arriveLodge, zone: mountain, isAbout: true), isEstimate: estimated)
    }

    /// A pair as the cost model builds one (`TripCostsFrame.pair`, `fuelPair`): label, shown value, caption, and its spoken form.
    static func pair(_ label: String, _ value: String, caption: String? = nil, spoken: String) -> CostPairValue {
        CostPairValue(label: label, value: value, caption: caption, spoken: spoken)
    }

    /// A pair the screen shows as "–" (spoken "no data"): Siri leaves it out.
    static func dash(_ label: String) -> CostPairValue { pair(label, CostsText.unknown, spoken: "\(label), no data") }

    /// Sunday's costs as the model shows them, the figures Siri reads: the Distance pair's words, the driving sum, the Fuel pair (Day 2's
    /// three legs, 8.4 gallons, $26.02). Built with `DayCostValues`' init as tc3e leaves it (`CostsDisplayValues.swift:159-161`).
    static func sundayCosts(noPlaceToStay: Bool = false, drivesEstimated: Bool = false, fuel: CostPairValue? = nil,
                            fuelRange: [DayPaneFlag] = []) -> DayCostValues {
        let fuel = fuel ?? pair("Fuel", "$26.02", caption: "8.4 gal", spoken: "Fuel, 26 dollars 2 cents, 8.4 gallons")
        return DayCostValues(dayIndex: 1, distance: "267.8 mi", distanceSpoken: "267.8 miles", fuel: fuel, lodging: dash("Lodging"),
                             dayTotal: pair("Day total", "$26.02", spoken: "Day total, 26 dollars 2 cents"), gasLine: nil,
                             noPlaceToStay: noPlaceToStay, drivesEstimated: drivesEstimated, drivingMinutes: 303, driving: "5 h 3 min",
                             drivingSpoken: "5 hours 3 minutes", fuelRangeFlags: fuelRange)
    }

    static func sundayFacts(_ montana: MontanaCosts, scheduleFlags: [DayPaneFlag] = [], costs: DayCostValues = sundayCosts(),
                            unit: DistanceUnit = .miles) -> DayDriveFacts {
        var schedule = montana.schedule[1]
        schedule.flags = scheduleFlags
        return DayDriveFacts(day: .tomorrow, schedule: schedule, costs: costs, unit: unit)
    }

    static let lodgeStay = TonightFacts.Stay(name: "Lodge at Whitefish Lake", nights: 1, totalCents: 18_900)

    static let tonightAtOne = TonightFacts(tripName: "Montana Loop", night: .stay(lodgeStay),
                                           remaining: RemainingDrive(from: "Logan Pass", minutes: 89, distance: toLodge, isEstimate: false))

    /// The Costs bar's three pairs on Montana as tc3e builds them: Fuel with its gallons, Lodging with its night, Total.
    static let montanaBar = [pair("Fuel", "$48.64", caption: "15.7 gal", spoken: "Fuel, 48 dollars 64 cents, 15.7 gallons"),
                             pair("Lodging", "$189.00", caption: "1 night", spoken: "Lodging, 189 dollars, 1 night"),
                             pair("Total", "$237.64", spoken: "Total, 237 dollars 64 cents")]

    static let montanaTotals = TripTotalsFacts(trip: montanaTrip, nights: 1, distance: wholeTrip, drivingMinutes: 617, drivesEstimated: false,
                                               money: montanaBar)

    /// The find-stops core's spoken confirmation for the Montana add between Libby and Sandpoint, routed: the core's own expectation,
    /// `InsertionTests.routedFiguresAreExactWordForWord` (`AlongWords.confirmationLinesSpoken`, nothing in its notes).
    static let routedLines = ["9 minutes more, 4.4 miles more", "Sunday ends 54 minutes later",
                              "Sunday's driving: 5 hours 12 minutes, was 5 hours 3 minutes"]
    /// An estimated add the core words with its notes (`confirmationNotesSpoken`): "Drives estimated" first, "On the way" for a detour of 0.
    static let estimatedLines = ["Sunday ends about 15 minutes later", "Saturday's driving: about 1 hour 18 minutes, was about 2 hours 1 minute",
                                 "Sunday's driving: about 43 minutes, was 0 minutes"]
    static let estimatedNotes = ["Drives estimated", "On the way"]
    /// A stop the add makes unreachable leads the core's lines (`confirmationLinesSpoken`, AlongWords' own example).
    static let doesNotFitLines = ["East Glacier: does not fit, about 23 minutes short", "about 9 minutes more", "Sunday ends about 52 minutes later"]

    static let addWhitefish = AddStopFacts(placeName: "Whitefish", dayIndex: 1, after: "Libby", before: "Sandpoint",
                                           effectLines: routedLines, effectRemarks: [])

    static let gasAt3199 = GasPriceFacts(tripName: "Montana Loop", milli: 3199, oldFuelCents: 4864, newFuelCents: 5023)
}
