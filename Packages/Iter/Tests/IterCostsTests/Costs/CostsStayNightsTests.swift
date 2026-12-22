import Foundation
import Testing
import IterModel
import IterPlan
import IterCosts

/// Each stay as the lodging arithmetic counts it (`TripCostInputs.stays`): its first night, so the Stay module's dates line names the
/// nights the Day panes count (the first four tests, TC3c's), and the nights and cents inside the trip, so Summary's lodging rows and
/// Go's Tonight read the core's figures and add none of their own (REVIEW-TC3A S3).
@Suite struct CostsStayNightsTests {
    let en = Locale(identifier: "en_US")

    /// The dates line from the first night the core gives, as the Stay module builds it.
    func datesLine(_ trip: MontanaTrip, _ inputs: TripCostInputs, nights: Int) -> String? {
        inputs.stays[trip.libby.id].map {
            CostsText.stayDates(firstNight: trip.trip.day($0.firstNight), nights: nights, now: MontanaTrip.now, timeZone: MontanaTrip.denver,
                                locale: en)
        }
    }

    /// The days whose pane counts a night of lodging.
    func daysWithANight(_ inputs: TripCostInputs) -> [Int] {
        inputs.summary.days.indices.filter { inputs.summary.days[$0].nights > 0 }
    }

    // MARK: The first night (TC3c's)

    @Test func anEveningBeforeDriveStartsTheStayTheDayBefore() {
        let evening = MontanaTrip(overnight: .waypoint, libby: .lodging, transfer: .eveningBefore)
        #expect(evening.libby.dayIndex == 1 && evening.drives[2].drivenOnDay == 0)
        let inputs = evening.inputs(tripPrice: tripPrice(3098), stayAt: 2, stay: 12_000)
        #expect(Array(inputs.stays.keys) == [evening.libby.id] && inputs.stays[evening.libby.id]?.firstNight == 0)
        #expect(daysWithANight(inputs) == [0])
        #expect(datesLine(evening, inputs, nights: 1) == "Sat, Jun 12 → Sun, Jun 13 · 1 night")
    }

    @Test func aMorningOfDriveStartsTheStayOnTheStopsDay() {
        let morning = MontanaTrip(overnight: .waypoint, libby: .lodging, transfer: .morning)
        #expect(morning.libby.dayIndex == 1 && morning.drives[2].drivenOnDay == 1)
        let inputs = morning.inputs(tripPrice: tripPrice(3098), stayAt: 2, stay: 12_000)
        #expect(Array(inputs.stays.keys) == [morning.libby.id] && inputs.stays[morning.libby.id]?.firstNight == 1)
        #expect(daysWithANight(inputs) == [1])
        #expect(datesLine(morning, inputs, nights: 1) == "Sun, Jun 13 → Mon, Jun 14 · 1 night")
    }

    @Test func theDatesLineNamesTheNightsTheDayPanesCount() {
        // Three nights from the evening-before drive on the 2-day trip: Jun 12 and Jun 13 are in it (days 1 and 2), Jun 14 is past it.
        let evening = MontanaTrip(overnight: .waypoint, libby: .lodging, transfer: .eveningBefore)
        let inputs = evening.inputs(tripPrice: tripPrice(3098), stayAt: 2, nights: 3, stay: 36_000)
        let first = inputs.stays[evening.libby.id]?.firstNight
        #expect(first == 0)
        let counted = daysWithANight(inputs)
        #expect(counted == [0, 1] && counted.first == first)
        #expect(inputs.lodging.map(\.dayIndex) == counted && inputs.outside[evening.libby.id]?.nights == 1)
        #expect(datesLine(evening, inputs, nights: 3) == "Sat, Jun 12 → Tue, Jun 15 · 3 nights")
        // After a morning drive the same stay starts a day later: one night in the trip, two past it.
        let morning = MontanaTrip(overnight: .waypoint, libby: .lodging, transfer: .morning)
        let late = morning.inputs(tripPrice: tripPrice(3098), stayAt: 2, nights: 3, stay: 36_000)
        #expect(daysWithANight(late) == [1] && late.stays[morning.libby.id]?.firstNight == 1 && late.outside[morning.libby.id]?.nights == 2)
        #expect(datesLine(morning, late, nights: 3) == "Sun, Jun 13 → Wed, Jun 16 · 3 nights")
    }

    @Test func everyLodgingStopHasAFirstNightAndNoOtherStopHasOne() {
        let montana = MontanaTrip()
        #expect(Array(montana.inputs().stays.keys) == [montana.whitefish.id] && montana.inputs().stays[montana.whitefish.id]?.firstNight == 0)
        #expect(MontanaTrip(overnight: .waypoint).inputs().stays.isEmpty)
        // A lodging with no drive into it (no start place: Logan Pass is reached by none) is on its own day.
        let first = MontanaTrip(first: .lodging, overnight: .waypoint, startPlace: false)
        #expect(first.inputs(stayAt: 0).stays[first.logan.id]?.firstNight == 0)
    }

    // MARK: The nights and cents counted

    /// $567.00 for 3 nights from day 0 of a 2-day trip: two nights inside ($378.00), one past it ($189.00), adding up to the booking.
    @Test func aStayPastTheTripsEnd() throws {
        let montana = MontanaTrip()
        let inputs = montana.inputs(nights: 3, stay: 56_700)
        let stay = try #require(inputs.stays[montana.whitefish.id])
        #expect(stay.firstNight == 0 && stay.nights == 3 && stay.inTrip == 2 && stay.cents == 37_800)
        let outside = try #require(inputs.outside[montana.whitefish.id])
        #expect(outside.nights == 1 && outside.cents == 18_900)
        #expect(stay.cents.map { $0 + (outside.cents ?? 0) } == 56_700 && stay.inTrip + outside.nights == stay.nights)
        #expect(inputs.summary.totals.lodgingCents == stay.cents)
    }

    /// $500.00 over 3 nights does not divide: the shares are 16,667, 16,667 and 16,666 cents, and the counted cents are their sum, exact.
    @Test func anUnevenTotal() throws {
        let long = MontanaTrip(dayCount: 4)
        let inside = try #require(long.inputs(nights: 3, stay: 50_000).stays[long.whitefish.id])
        #expect(inside.nights == 3 && inside.inTrip == 3 && inside.cents == 50_000)
        #expect(long.inputs(nights: 3, stay: 50_000).summary.days.prefix(3).map(\.lodgingCents) == [16_667, 16_667, 16_666] as [Int?])
        let montana = MontanaTrip()
        let inputs = montana.inputs(nights: 3, stay: 50_000)
        let short = try #require(inputs.stays[montana.whitefish.id])
        #expect(short.inTrip == 2 && short.cents == 33_334 && inputs.outside[montana.whitefish.id]?.cents == 16_666)
    }

    /// Whitefish for 2 nights ($300.01) and Libby for 1 ($120.00) share night 1: each stay counts its own nights and cents, and the Day
    /// panes add them, while the Lodging caption counts the night once.
    @Test func twoStaysShareANight() throws {
        let both = MontanaTrip(overnight: .lodging, libby: .lodging, transfer: .morning)
        let inputs = TripCostInputs(layout: both.layout, trip: both.trip, vehicle: nil, legStates: both.legStates, now: MontanaTrip.now,
                                    nights: [both.whitefish.id: 2, both.libby.id: 1], cents: [both.whitefish.id: 30_001, both.libby.id: 12_000])
        let whitefish = try #require(inputs.stays[both.whitefish.id]), libby = try #require(inputs.stays[both.libby.id])
        #expect(whitefish.firstNight == 0 && whitefish.nights == 2 && whitefish.inTrip == 2 && whitefish.cents == 30_001)
        #expect(libby.firstNight == 1 && libby.nights == 1 && libby.inTrip == 1 && libby.cents == 12_000)
        #expect(inputs.summary.days.map(\.lodgingCents) == [15_001, 27_000] as [Int?])
        #expect(inputs.summary.totals.lodgingCents == 42_001 && inputs.nightsWithAStay == 2 && inputs.outside.isEmpty)
    }

    /// The figures are the arithmetic's, not the ones given: 0 nights counts as 1, and a total above the core's bound is no price.
    @Test func theCountedFiguresAreTheArithmetics() throws {
        let montana = MontanaTrip()
        let stay = try #require(montana.inputs(nights: 0, stay: 1_000_000_000_001).stays[montana.whitefish.id])
        #expect(stay.nights == 1 && stay.inTrip == 1 && stay.cents == nil)
        #expect(montana.inputs(stay: nil).stays[montana.whitefish.id]?.cents == nil)
        #expect(montana.inputs(stay: 0).stays[montana.whitefish.id]?.cents == 0)
    }
}
