import Foundation
import Testing
@testable import IterTripAI
import IterModel

/// Date words against a "today" passed in, never the clock. Every expected day was recomputed with Python's datetime.
/// 2027-05-01 is a Saturday; 2027-05-05 a Wednesday; 2027-05-07 a Friday; 2027-05-09 a Sunday.
@Suite("Date words against a today passed in")
struct TripAIDateWordsTests {
    typealias F = SentenceFixture

    private func resolve(_ words: String, _ context: DateContext = SentenceFixture.may1) -> DateReading? {
        DateWords.resolve(words, context: context)
    }

    @Test func juneTwelveAndThisWeekend() {
        // now 2027-05-01T12:00-06:00
        #expect(DateWords.resolve("starting June 12", now: F.may1.now, zone: F.denver, calendar: F.may1.calendar)
                == DateReading(day: F.day("2027-06-12"), isAssumed: true))
        // On a Saturday the coming Saturday is today.
        #expect(resolve("this weekend") == DateReading(day: F.day("2027-05-01"), isAssumed: true))
        #expect(resolve("this weekend", F.context(2027, 5, 5)) == DateReading(day: F.day("2027-05-08"), isAssumed: true))
        #expect(resolve("this weekend", F.context(2027, 5, 2)) == DateReading(day: F.day("2027-05-02"), isAssumed: true))
        #expect(resolve("next weekend", F.context(2027, 5, 2)) == DateReading(day: F.day("2027-05-08"), isAssumed: true))
    }

    @Test func theYearRollsOver() {
        let december30 = F.context(2026, 12, 30)
        #expect(resolve("January 3", december30) == DateReading(day: F.day("2027-01-03"), isAssumed: true))
        #expect(resolve("tomorrow", F.context(2026, 12, 31)) == DateReading(day: F.day("2027-01-01"), isAssumed: false))
    }

    @Test func aLeapDay() {
        #expect(resolve("Feb 29") == DateReading(day: F.day("2028-02-29"), isAssumed: true))
        #expect(resolve("February 29, 2027") == nil)
        #expect(resolve("February 29, 2028") == DateReading(day: F.day("2028-02-29"), isAssumed: false))
    }

    @Test func nextFridayOnAFriday() {
        let friday = F.context(2027, 5, 7)
        #expect(resolve("next Friday", friday) == DateReading(day: F.day("2027-05-14"), isAssumed: true))
        #expect(resolve("Friday", friday) == DateReading(day: F.day("2027-05-07"), isAssumed: true))
        #expect(resolve("this Friday", friday) == DateReading(day: F.day("2027-05-07"), isAssumed: true))
        #expect(resolve("next Friday", F.context(2027, 5, 5)) == DateReading(day: F.day("2027-05-14"), isAssumed: true))
        // "Next week" follows the calendar's first weekday.
        #expect(resolve("next Friday", F.context(2027, 5, 9, firstWeekday: 1)) == DateReading(day: F.day("2027-05-21"), isAssumed: true))
        #expect(resolve("next Friday", F.context(2027, 5, 9, firstWeekday: 2)) == DateReading(day: F.day("2027-05-14"), isAssumed: true))
        #expect(resolve("next week", F.context(2027, 5, 1, firstWeekday: 1)) == DateReading(day: F.day("2027-05-02"), isAssumed: true))
        #expect(resolve("next week", F.context(2027, 5, 1, firstWeekday: 2)) == DateReading(day: F.day("2027-05-03"), isAssumed: true))
    }

    @Test func aDateAlreadyPastThisYearIsNextYears() {
        #expect(resolve("April 30") == DateReading(day: F.day("2028-04-30"), isAssumed: true))
        // The other side: today itself is not past.
        #expect(resolve("May 1") == DateReading(day: F.day("2027-05-01"), isAssumed: true))
    }

    @Test(arguments: ["June 12", "12 June", "the 12th of June", "Jun. 12", "june 12th", "leaving on June 12"])
    func formsOfJuneTwelve(_ words: String) {
        #expect(resolve(words) == DateReading(day: F.day("2027-06-12"), isAssumed: true))
    }

    @Test func statedYearsAndISO() {
        #expect(resolve("June 12th, 2028") == DateReading(day: F.day("2028-06-12"), isAssumed: false))
        #expect(resolve("2027-06-12") == DateReading(day: F.day("2027-06-12"), isAssumed: false))
        #expect(resolve("on the 12th") == DateReading(day: F.day("2027-05-12"), isAssumed: true))
    }

    @Test func todayTomorrowAndTheirParts() {
        #expect(resolve("today") == DateReading(day: F.day("2027-05-01"), isAssumed: false))
        #expect(resolve("tonight") == DateReading(day: F.day("2027-05-01"), isAssumed: false))
        #expect(resolve("this evening") == DateReading(day: F.day("2027-05-01"), isAssumed: false))
        #expect(resolve("tomorrow evening") == DateReading(day: F.day("2027-05-02"), isAssumed: false))
    }

    @Test func todayIsTheZonesDay() {
        // 03:00 UTC on May 2, 2027 is still May 1 in Denver.
        let late = F.context(2027, 5, 2, hour: 3, zone: F.utc)
        #expect(resolve("today", late) == DateReading(day: F.day("2027-05-02"), isAssumed: false))
        let denver = DateContext(now: late.now, timeZone: F.denver, calendar: late.calendar)
        #expect(resolve("today", denver) == DateReading(day: F.day("2027-05-01"), isAssumed: false))
    }

    @Test func anOpenLastDayIsReadFromTheStart() {
        // On the start's own weekday, a last day is a week later, never the start itself.
        let friday = F.context(2027, 5, 7)
        let range = F.read("to Glacier from Friday to Friday", at: friday)
        #expect(range.startDay?.value == F.day("2027-05-07") && range.endDay?.value == F.day("2027-05-14"))
        let back = F.read("to Glacier leaving Friday, back Friday", at: friday)
        #expect(back.endDay?.value == F.day("2027-05-14") && back.dayCount?.value == 8)
        // Any other weekday is the first one on or after the start.
        let saturday = F.read("to Glacier leaving Friday, back Saturday")
        #expect(saturday.endDay?.value == F.day("2027-05-08") && saturday.dayCount?.value == 2)
        let sunday = F.read("to Glacier leaving Sunday, back Friday")
        #expect(sunday.startDay?.value == F.day("2027-05-02") && sunday.endDay?.value == F.day("2027-05-07"))
    }

    @Test(arguments: ["6/12", "June 31", "sometime soon", "Friday Harbor", "in 3 days", "", "June"])
    func wordsThatAreNotADate(_ words: String) {
        #expect(resolve(words) == nil)
    }
}
