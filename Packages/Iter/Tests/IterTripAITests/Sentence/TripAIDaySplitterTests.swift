import Testing
@testable import IterTripAI
import IterModel

/// Spreading the driving over his days: even shares, the warning over his limit and its offer, nights moved by the light he
/// asked for, and integer rounding named where it happens. Every figure here was recomputed with exact fractions and
/// brute-force searches.
@Suite("Spreading the driving over his days")
struct TripAIDaySplitterTests {
    typealias F = SentenceFixture

    private func plan(_ seconds: [Double], days: Int? = nil, limit: Int? = 480, anchors: [DayAnchor] = []) -> SplitPlan {
        DaySplitter.plan(legs: seconds.map(F.leg), anchors: anchors, dayCount: days, limitMinutes: limit)
    }

    private func loganPass(_ day: AnchorDay, _ window: LightWindowKind = .goldenMorning, pulls: Bool = true) -> DayAnchor {
        DayAnchor(id: 0, place: "Logan Pass", point: 1, day: day, window: window, pullsNight: pulls)
    }

    // MARK: Even shares and the offer

    @Test func threeDaysSplitAtTwelveAndTwentyFourThousandSeconds() {
        let p = plan([36_000], days: 3)
        #expect(p.nights.map(\.seconds) == [12_000, 24_000])
        #expect(p.nights.map(\.leg) == [0, 0])
        #expect(p.nights.map(\.fraction) == [12_000.0 / 36_000.0, 24_000.0 / 36_000.0])
        #expect(p.nights.map(\.reason) == [.even, .even])
        #expect(p.warning == nil)
        let two = plan([20_000, 16_000], days: 3)
        #expect(two.nights.map(\.seconds) == [12_000, 24_000])
        #expect(two.nights.map(\.leg) == [0, 1])
        #expect(two.nights.map(\.fraction) == [0.6, 0.25])
    }

    @Test func oneDayWarnsAndOffersTwo() {
        let p = plan([36_000], days: 1)
        #expect(p.warning == .overLimit(days: 1, perDayMinutes: 600, limitMinutes: 480, suggestedDays: 2))
        #expect(p.nights.isEmpty)
        #expect(plan([36_000], days: 2).warning == nil)
    }

    @Test func noCountTakesNinetyPercentOfTheLimitADay() {
        let p = plan([36_000])
        #expect(p.dayCount == 2)
        #expect(p.dayCountBasis == .assumed(.daysFromDriving(days: 2, drivingMinutes: 600, limitMinutes: 480)))
        #expect(p.nights.map(\.seconds) == [18_000])
    }

    // MARK: Boundaries, both sides

    @Test func theNinetyPercentRulesBoundary() {
        #expect(plan([25_920]).dayCount == 1)   // 0.9 × 28,800 exactly
        #expect(plan([25_921]).dayCount == 2)
    }

    @Test func theWarningIsJudgedOnTheShownMinutes() {
        #expect(plan([28_829], days: 1).warning == nil)   // 480.48 min shows 480: not over 480
        #expect(plan([28_830], days: 1).warning == .overLimit(days: 1, perDayMinutes: 481, limitMinutes: 480, suggestedDays: 2))
        #expect(plan([86_400], days: 3).warning == nil)   // exactly 8 h a day
        #expect(plan([86_580], days: 3).warning == .overLimit(days: 3, perDayMinutes: 481, limitMinutes: 480, suggestedDays: 4))
        #expect(plan([86_580], days: 4).warning == nil)
    }

    @Test func tenHoursADayOverThreeDaysOffersFour() {
        let p = plan([108_000], days: 3)
        #expect(p.warning == .overLimit(days: 3, perDayMinutes: 600, limitMinutes: 480, suggestedDays: 4))
        // The count offered shows no warning and no button; a count at the offer shows none either.
        #expect(plan([108_000], days: 4).warning == nil)
        #expect(plan([108_000], days: 5).warning == nil)
    }

    @Test func theOfferIsTheFewestDaysWhoseShownShareClears() {
        // ⌈T ÷ L⌉ would say 3; two days show 480 min a day, which is not over 480.
        let p = plan([57_620], days: 1)
        #expect(p.warning == .overLimit(days: 1, perDayMinutes: 960, limitMinutes: 480, suggestedDays: 2))
        #expect(plan([57_620], days: 2).warning == nil)
    }

    @Test func noLimitNeverWarnsOrOffers() {
        #expect(plan([360_000], days: 1, limit: nil).warning == nil)
        let p = plan([360_000], limit: nil)
        #expect(p.dayCount == 1)
        #expect(p.dayCountBasis == .assumed(.daysFromDriving(days: 1, drivingMinutes: 6_000, limitMinutes: nil)))
    }

    @Test func tooMuchDrivingForATrip() {
        let p = plan([200_000], limit: 60)
        #expect(p.dayCount == 62)
        #expect(p.problems == [.tooMuchDriving(days: 62, limitMinutes: 60)])
    }

    @Test func noOfferBeyondSixtyDays() {
        #expect(plan([219_600], days: 1, limit: 60).warning == .overLimit(days: 1, perDayMinutes: 3_660, limitMinutes: 60, suggestedDays: nil))
        #expect(plan([216_000], days: 1, limit: 60).warning == .overLimit(days: 1, perDayMinutes: 3_600, limitMinutes: 60, suggestedDays: 60))
        #expect(plan([216_000], days: 60, limit: 60).warning == nil)
    }

    // MARK: Light moves a night

    @Test func aMorningWishPullsTheNightBeforeIt() {
        let p = plan([12_000, 6_000], days: 3, anchors: [loganPass(.index(1))])
        #expect(p.nights.map(\.seconds) == [12_000, 15_000])
        #expect(p.nights[0].point == 1)
        #expect(p.nights[0].reason == .atWish(id: 0, morning: true))
        #expect(p.nights[1].leg == 1)
        #expect(p.nights[1].fraction == 0.5)
        #expect(p.wishDays == [0: 1])
    }

    @Test func anEveningWishKeepsTheNightAfterIt() {
        let p = plan([12_000, 6_000], days: 3, anchors: [loganPass(.index(0), .goldenEvening)])
        #expect(p.nights.map(\.seconds) == [12_000, 15_000])
        #expect(p.nights[0].reason == .atWish(id: 0, morning: false))
        #expect(p.wishDays == [0: 0])
    }

    @Test func withNoLodgingNearTheWishTheNightStaysWhereEqualFractionsPutIt() {
        let p = plan([12_000, 6_000], days: 3, anchors: [loganPass(.index(1), pulls: false)])
        #expect(p.nights.map(\.seconds) == [8_000, 14_000])
        #expect(p.nights.map(\.reason) == [.even, .even])
        #expect(p.nights.map(\.fraction) == [8_000.0 / 12_000.0, 2_000.0 / 6_000.0])
        #expect(p.wishDays == [0: 1])
    }

    @Test func aWishOnALaterDayEarlierOnTheRouteIsAProblem() {
        let glacier = DayAnchor(id: 1, place: "Glacier", point: 2, day: .index(0), window: .goldenMorning)
        let p = plan([12_000, 6_000], days: 3, anchors: [loganPass(.index(1)), glacier])
        #expect(p.problems == [.outOfRouteOrder(place: "Logan Pass", day: 2, before: "Glacier", beforeDay: 1)])
        #expect(p.nights.map(\.seconds) == [12_000, 15_000])
    }

    @Test func fiveDaysWithASunriseAtLakeMcDonald() {
        // 5 days, Great Falls → Lake McDonald → Glacier → Great Falls; the wish names no day, so it takes the night nearest it
        // (11,520 s, of 5,760 / 11,520 / 17,280 / 23,040) and the other nights spread evenly around it.
        let lake = DayAnchor(id: 0, place: "Lake McDonald", point: 1, day: .free, window: .goldenMorning)
        let p = plan([12_600, 5_400, 10_800], days: 5, anchors: [lake])
        #expect(p.nights.map(\.seconds) == [6_300, 12_600, 18_000, 23_400])
        #expect(p.nights.map(\.leg) == [0, 0, 1, 2])
        #expect(p.nights.map(\.point) == [nil, 1, 2, nil])
        #expect(p.nights.map(\.fraction) == [0.5, 1, 1, 0.5])
        #expect(p.nights[1].reason == .atWish(id: 0, morning: true))
        #expect(p.wishDays == [0: 2])
    }

    @Test func aWishWithNoNightToPull() {
        let p = plan([12_000, 6_000], days: 1, anchors: [loganPass(.free)])
        #expect(p.nights.isEmpty)
        #expect(p.wishDays == [0: 0])
    }

    @Test func theLastMorning() {
        let p = plan([12_000, 6_000], days: 3, anchors: [loganPass(.last)])
        #expect(p.nights.map(\.seconds) == [6_000, 12_000])
        #expect(p.nights[1].reason == .atWish(id: 0, morning: true))
        #expect(p.wishDays == [0: 2])
    }

    @Test func aWishDayBeyondTheCount() {
        let p = plan([12_000, 6_000], days: 2, anchors: [loganPass(.index(2))])
        #expect(p.problems == [.dayBeyondTrip(day: 3, dayCount: 2)])
    }

    @Test func aNamedDayRaisesTheCountWhenHeGaveNone() {
        let glacier = DayAnchor(id: 0, place: "Glacier", point: 1, day: .index(2), window: .goldenMorning)
        let p = plan([3_600], anchors: [glacier])
        #expect(p.dayCount == 3)
        // The count comes from the day his wish names: from his words, not assumed.
        #expect(p.dayCountBasis == .fromWords(.daysForNamedDay(days: 3)))
        #expect(p.dayCountBasis?.origin == .fromYourWords)
    }

    // MARK: Rounding, named

    @Test func eachLegIsRoundedOnceToWholeSeconds() {
        #expect(DaySplitter.wholeSeconds(F.leg(12_000.5)) == 12_001)
        #expect(DaySplitter.wholeSeconds(F.leg(12_000.4999)) == 12_000)
        #expect(DaySplitter.wholeSeconds(F.leg(-5)) == 0)
        #expect(DaySplitter.wholeSeconds(F.leg(.nan)) == 0)
        #expect(DaySplitter.wholeSeconds(F.leg(.infinity)) == 0)
    }

    @Test func aNightOnAPointBetweenTwoLegs() {
        let p = plan([12_000, 12_000], days: 2)
        #expect(p.nights.first?.point == 1)
        #expect(p.nights.first?.leg == 0)
        #expect(p.nights.first?.fraction == 1)
    }

    @Test func equalFractionsRoundHalfUpOnce() {
        // 10,000 s over 3 days: 3,333.3 → 3,333 and 6,666.7 → 6,667.
        #expect(plan([10_000], days: 3).nights.map(\.seconds) == [3_333, 6_667])
    }

    // MARK: One night, two wishes; a night that cannot be at its wish; no legs

    @Test func aSunriseEarlierOnTheRouteOnALaterDayThanASunsetIsAProblem() {
        // Logan Pass (point 1) sunrise on Day 2 and Glacier (point 2) sunset on Day 1 both want the night after Day 1.
        let glacier = DayAnchor(id: 1, place: "Glacier", point: 2, day: .index(0), window: .goldenEvening)
        let p = plan([12_000, 6_000], days: 3, anchors: [loganPass(.index(1)), glacier])
        #expect(p.problems == [.outOfRouteOrder(place: "Logan Pass", day: 2, before: "Glacier", beforeDay: 1)])
    }

    @Test func aSunsetThenALaterSunriseTheSunriseHoldsTheNight() {
        let west = DayAnchor(id: 0, place: "Glacier West", point: 1, day: .index(0), window: .goldenEvening)
        let pass = DayAnchor(id: 1, place: "Logan Pass", point: 2, day: .index(1), window: .goldenMorning)
        let p = plan([12_000, 6_000], days: 3, anchors: [west, pass])
        #expect(p.problems.isEmpty)
        #expect(p.notHeld == [NotHeldWish(id: 0, place: "Glacier West", window: .goldenEvening, day: 0,
                                          reason: .nightHeldBy(id: 1, place: "Logan Pass", window: .goldenMorning))])
        #expect(p.nights.map(\.seconds) == [18_000, 18_000])
        #expect(p.nights.first?.reason == .atWish(id: 1, morning: true))
        #expect(p.wishDays == [0: 0, 1: 1])
    }

    @Test func twoSunrisesOneMorningTheFirstOnTheRouteKeepsIt() {
        let apgar = DayAnchor(id: 0, place: "Apgar", point: 1, day: .index(1), window: .goldenMorning)
        let bowman = DayAnchor(id: 1, place: "Bowman Lake", point: 2, day: .index(1), window: .goldenMorning)
        let p = plan([12_000, 6_000], days: 3, anchors: [apgar, bowman])
        #expect(p.notHeld == [NotHeldWish(id: 1, place: "Bowman Lake", window: .goldenMorning, day: 1,
                                          reason: .sameLight(heldBy: 0, place: "Apgar", window: .goldenMorning))])
        #expect(p.wishDays == [0: 1, 1: 1])
        #expect(p.nights.first?.reason == .atWish(id: 0, morning: true))
    }

    @Test func aSunsetAndTheNextSunriseAtOnePlaceShareTheNight() {
        let evening = DayAnchor(id: 0, place: "Lake McDonald", point: 1, day: .index(0), window: .goldenEvening)
        let morning = DayAnchor(id: 1, place: "Lake McDonald", point: 1, day: .index(1), window: .goldenMorning)
        let p = plan([12_000, 6_000], days: 3, anchors: [evening, morning])
        #expect(p.notHeld.isEmpty && p.problems.isEmpty)
        #expect(p.nights.first?.point == 1)
    }

    @Test func aSunriseOnDayOneAwayFromTheStartHasNoNightBefore() {
        let p = plan([12_000, 6_000], days: 3, anchors: [loganPass(.index(0))])
        #expect(p.notHeld == [NotHeldWish(id: 0, place: "Logan Pass", window: .goldenMorning, day: 0, reason: .noNightBefore)])
        // Not pulled: the wish sits inside Day 1 (half-day 1), and the nights spread evenly after it.
        #expect(p.nights.map(\.seconds) == [13_200, 15_600])
    }

    @Test func aSunsetOnTheLastDayBeforeTheEndHasNoNightAfter() {
        let p = plan([12_000, 6_000], days: 3, anchors: [loganPass(.last, .goldenEvening)])
        #expect(p.notHeld == [NotHeldWish(id: 0, place: "Logan Pass", window: .goldenEvening, day: 2, reason: .noNightAfter)])
        #expect(p.nights.map(\.seconds) == [4_800, 9_600])
    }

    @Test func noLegsNoNights() {
        let p = plan([], days: 3, anchors: [])
        #expect(p.nights.isEmpty)
        #expect(p.dayCount == 3)
    }

    // MARK: A Day 1 sunrise away from the start

    @Test func startADayEarlierAddsADayBeforeTheStart() {
        let today = F.day("2027-05-01")
        let earlier = DaySplitter.startADayEarlier(start: F.day("2027-06-12"), dayCount: 3, today: today)
        #expect(earlier?.start == F.day("2027-06-11") && earlier?.dayCount == 4)
        #expect(DaySplitter.startADayEarlier(start: F.day("2027-06-12"), dayCount: 59, today: today)?.dayCount == 60)
        #expect(DaySplitter.startADayEarlier(start: F.day("2027-06-12"), dayCount: 60, today: today) == nil)
        let line = TripSentenceWords.notHeld(NotHeldWish(id: 0, place: "Logan Pass", window: .goldenMorning, day: 0, reason: .noNightBefore))
        #expect(line.text == "Sunrise at Logan Pass on Day 1 is not planned: no night before it")
        #expect(TripSentenceWords.startADayEarlier == "Start a Day Earlier")
    }

    @Test func startADayEarlierIsNotOfferedBeforeToday() {
        let today = F.day("2027-05-01")
        // Leaving today: a day earlier would be yesterday.
        #expect(DaySplitter.startADayEarlier(start: today, dayCount: 3, today: today) == nil)
        // Leaving tomorrow: a day earlier is today, which he can still do.
        #expect(DaySplitter.startADayEarlier(start: F.day("2027-05-02"), dayCount: 3, today: today)?.start == today)
    }
}
