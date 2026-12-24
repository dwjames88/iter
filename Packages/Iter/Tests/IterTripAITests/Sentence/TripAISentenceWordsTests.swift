import Foundation
import Testing
@testable import IterTripAI
import IterModel

/// Every line the sentence core gives a view, word for word, with its spoken twin. Durations come from the core's one
/// driving-total function: a number and its unit joined by a no-break space (U+00A0), hours and minutes at any size.
@Suite("Every line the Draft shows, word for word")
struct TripAISentenceWordsTests {
    typealias F = SentenceFixture
    typealias W = TripSentenceWords
    let nb = "\u{00A0}"

    @Test func whoReadIt() {
        #expect(W.reader(.model).text == "Read on this device by Apple Intelligence")
        #expect(W.reader(.basic(reason: .deviceNotEligible)).text == "Basic reading: AI unavailable (this device cannot run Apple Intelligence)")
        #expect(W.reader(.basic(reason: nil)).text == "Basic reading: AI did not answer")
        #expect(W.reader(.basicNoModel).text == "Basic reading: AI not set up")
        #expect(W.couldNotReadAll.text == "Iter could not read all of that on this device. Fill in the rest below.")
    }

    @Test func unreadWords() {
        let line = W.unread(["in Montana", "asdf"])
        #expect(line?.text == "Not understood: \u{201C}in Montana\u{201D}, \u{201C}asdf\u{201D}")
        #expect(line?.spoken == "Not understood: in Montana, asdf")
        #expect(W.unread([]) == nil)
    }

    @Test func everyValueRowSaysWhereItCameFrom() {
        #expect(W.origin(.fromYourWords).text == "From your words")
        #expect(W.origin(.assumed).text == "Assumed")
        #expect(W.spokenRow("3 days", origin: .fromYourWords) == "3 days, from your words")
        #expect(W.spokenRow("Great Falls", origin: .assumed) == "Great Falls, assumed")
    }

    @Test func howAValueFromHisWordsWasTaken() {
        func line(_ note: WordsNote, _ context: DateContext = SentenceFixture.may1) -> SentenceLine? {
            W.wordsNote(note, now: context.now, timeZone: context.timeZone, locale: F.enUS)
        }
        #expect(line(.daysFromNights(nights: 4, days: 5))?.text == "5 days for 4 nights")
        #expect(line(.coupleOfDays)?.text == "2 days for \u{201C}a couple of days\u{201D}")
        #expect(line(.coupleOfDays)?.spoken == "2 days for a couple of days")
        #expect(line(.coupleOfNights)?.text == "3 days for \u{201C}a couple of nights\u{201D}")
        #expect(line(.eveningBlueHour)?.text == "The evening blue hour")
        #expect(line(.originAtSentenceStart)?.text == "The first words of your sentence")
        let june12 = line(.openDate(F.day("2027-06-12")))
        #expect(june12?.text == "Sat, Jun 12")
        #expect(june12?.spoken == "Saturday, June 12")
        let january3 = line(.openDate(F.day("2027-01-03")), F.context(2026, 12, 30))
        #expect(january3?.text == "Sun, Jan 3, 2027")
        #expect(january3?.spoken == "Sunday, January 3, 2027")
        // Where the value says it all, there is no detail line.
        #expect(line(.eveningGoldenHour)?.text == "The evening golden hour")
        #expect(line(.daysForNamedDay(days: 3))?.text == "3 days, to include Day 3")
        for note in [WordsNote.asWritten, .openClass, .fromDates] {
            #expect(line(note) == nil)
        }
    }

    @Test func valuesHeDidNotWrite() {
        func line(_ a: DraftAssumption) -> SentenceLine { W.assumption(a, now: F.may1.now, timeZone: F.denver, locale: F.enUS) }
        let driving = line(.daysFromDriving(days: 2, drivingMinutes: 600, limitMinutes: 480))
        #expect(driving.text == "Assumed: 2 days for 10\(nb)h of driving, up to 8\(nb)h a day")
        #expect(driving.spoken == "Assumed: 2 days for 10 hours of driving, up to 8 hours a day")
        #expect(line(.daysFromDriving(days: 1, drivingMinutes: 6_000, limitMinutes: nil)).text == "Assumed: 1 day")
        #expect(line(.pace(limitMinutes: 480)).text == "Assumed: up to 8\(nb)h of driving a day")
        #expect(line(.pace(limitMinutes: 480)).spoken == "Assumed: up to 8 hours of driving a day")
        #expect(line(.pace(limitMinutes: nil)).text == "Assumed: no driving limit")
        #expect(line(.nearest(to: "Glacier")).text == "Assumed: the one nearest Glacier")
        #expect(line(.draftDefault).text == "Assumed")
        #expect(line(.disputeDefault).text == "Assumed: your words gave two answers")
    }

    @Test func aDisputesCandidatesAreOfferedByName() {
        func line(_ value: DisputeValue) -> SentenceLine {
            W.candidate(value, now: F.may1.now, timeZone: F.denver, locale: F.enUS) { $0 == F.tacoma.id ? F.tacoma.name : F.camry.name }
        }
        #expect(line(.days(3)).text == "3 days")
        #expect(line(.days(1)).text == "1 day")
        #expect(line(.date(F.day("2027-06-12"))).text == "Sat, Jun 12")
        #expect(line(.date(F.day("2027-06-12"))).spoken == "Saturday, June 12")
        #expect(line(.cents(15_000)).text == "$150.00 a night")
        #expect(line(.cents(15_000)).spoken == "150 dollars a night")
        #expect(line(.minutes(480)).text == "8\(nb)h a day")
        #expect(line(.minutes(480)).spoken == "8 hours a day")
        #expect(line(.vehicle(F.tacoma.id)).text == "2019 Toyota Tacoma")
        #expect(line(.place("Great Falls")).text == "Great Falls")
        #expect(line(.vehicleWords("Subaru", ids: [])).text == "\u{201C}Subaru\u{201D}")
        #expect(line(.vehicleWords("Subaru", ids: [])).spoken == "Subaru")
        #expect(line(.day(.day(2))).text == "Day 2")
        #expect(line(.day(.weekday(7))).text == "Saturday")
        #expect(line(.day(.last)).text == "the last day")
    }

    @Test func aLongDrivingTotalStaysInHoursAndMinutes() {
        let line = W.assumption(.daysFromDriving(days: 7, drivingMinutes: 3_130, limitMinutes: 480), now: F.may1.now, timeZone: F.denver, locale: F.enUS)
        #expect(line.text == "Assumed: 7 days for 52\(nb)h 10\(nb)min of driving, up to 8\(nb)h a day")
        #expect(line.spoken == "Assumed: 7 days for 52 hours 10 minutes of driving, up to 8 hours a day")
    }

    @Test func problems() {
        #expect(W.problem(.dayBeyondTrip(day: 5, dayCount: 3), locale: F.enUS).text == "Day 5 is not in a 3-day trip")
        #expect(W.problem(.outOfRouteOrder(place: "Logan Pass", day: 2, before: "Glacier", beforeDay: 1), locale: F.enUS).text
                == "Logan Pass on Day 2 comes after Glacier on Day 1")
        #expect(W.problem(.weekdayNotInTrip(weekday: 7), locale: F.enUS).text == "No Saturday in this trip")
        #expect(W.problem(.tooMuchDriving(days: 62, limitMinutes: 60), locale: F.enUS).text
                == "This drive needs 62 days at up to 1\(nb)h a day; a trip is at most 60 days")
    }

    @Test func theOverLimitWarningAndItsButton() {
        let three = SplitWarning.overLimit(days: 3, perDayMinutes: 600, limitMinutes: 480, suggestedDays: 4)
        #expect(W.warning(three, locale: F.enUS).text == "3 days means 10\(nb)h of driving a day, over your 8\(nb)h limit")
        #expect(W.warning(three, locale: F.enUS).spoken == "3 days means 10 hours of driving a day, over your limit of 8 hours")
        #expect(W.makeItDays(three) == "Make It 4 Days")
        let one = SplitWarning.overLimit(days: 1, perDayMinutes: 600, limitMinutes: 480, suggestedDays: 2)
        #expect(W.warning(one, locale: F.enUS).text == "1 day means 10\(nb)h of driving a day, over your 8\(nb)h limit")
        #expect(W.makeItDays(one) == "Make It 2 Days")
        #expect(W.makeItDays(.overLimit(days: 1, perDayMinutes: 3_660, limitMinutes: 60, suggestedDays: nil)) == nil)
    }

    @Test func whatTheModelSaidThatWasLeftOut() {
        func line(_ drop: ModelDrop) -> SentenceLine { W.dropped(drop, now: F.may1.now, timeZone: F.denver, locale: F.enUS) }
        #expect(line(ModelDrop(field: .destination, said: .text("Spokane"), reason: .notInYourWords)).text
                == "Left out \u{201C}Spokane\u{201D}: not in your words")
        #expect(line(ModelDrop(field: .destination, said: .text("Spokane"), reason: .notInYourWords)).spoken == "Left out Spokane: not in your words")
        #expect(line(ModelDrop(field: .days, said: .days(4), reason: .differsFromYourWords(.days(3)))).text
                == "Kept 3 days from your words; Apple Intelligence read 4 days")
        #expect(line(ModelDrop(field: .budget, said: .dollars(250), reason: .notInYourWords)).text == "Left out $250.00 a night: not in your words")
        #expect(line(ModelDrop(field: .budget, said: .dollars(250), reason: .notInYourWords)).spoken == "Left out 250 dollars a night: not in your words")
        #expect(line(ModelDrop(field: .startDate, said: .text("sometime soon"), reason: .notADate)).text
                == "Left out \u{201C}sometime soon\u{201D}: not a date Iter can read")
    }

    @Test func notesVehiclesAndNights() {
        let r = F.read("to Glacier, under $0.99 a night")
        guard let note = r.notes.first else { Issue.record("no note"); return }
        let line = W.note(note, in: r, locale: F.enUS)
        #expect(line.text == "Left out \u{201C}under $0.99 a night\u{201D}: a budget is $1.00 to $5,000.00 a night")
        #expect(line.spoken == "Left out under $0.99 a night: a budget is 1 dollar to 5000 dollars a night")
        // The day range's refusal reads the one constant: a trip is 1 to 60 days.
        let long = F.read("61 days to Glacier")
        guard let dayNote = long.notes.first else { Issue.record("no day note"); return }
        #expect(W.note(dayNote, in: long, locale: F.enUS).text == "Left out \u{201C}61 days\u{201D}: a trip is 1 to 60 days")
        #expect(W.note(dayNote, in: long, locale: F.enUS).spoken == "Left out 61 days: a trip is 1 to 60 days")
        #expect(TripReading.dayCountRange == 1...60)
        #expect(TripReading.nightCountRange == 0...59)
        let subaru = F.read("to Glacier in my Subaru")
        #expect(subaru.vehicle.flatMap { W.vehicle($0, in: subaru) }?.text
                == "No \u{201C}Subaru\u{201D} in your Garage: the trip uses your default vehicle")
        #expect(W.night(.atWish(id: 0, morning: true), place: "Lake McDonald")?.text == "Night at Lake McDonald, for the morning light there")
        #expect(W.night(.atWish(id: 0, morning: false), place: "Lake McDonald")?.text == "Night at Lake McDonald, after the evening light there")
        #expect(W.night(.even, place: "Lake McDonald") == nil)
    }

    @Test func theDrivingLimitRangeIsStatedShownAndSpoken() {
        // The floor's refusal and the model's read the one constant: a driving limit is 1 h to 16 h a day.
        let r = F.read("to Glacier, max 17 hours a day")
        guard let note = r.notes.first else { Issue.record("no note"); return }
        #expect(W.note(note, in: r, locale: F.enUS).text
                == "Left out \u{201C}max 17 hours a day\u{201D}: a driving limit is 1\(nb)h to 16\(nb)h a day")
        #expect(W.note(note, in: r, locale: F.enUS).spoken == "Left out max 17 hours a day: a driving limit is 1 hour to 16 hours a day")
        let model = W.dropped(ModelDrop(field: .drivingLimit, said: .hours(20), reason: .outOfRange),
                              now: F.may1.now, timeZone: F.denver, locale: F.enUS)
        #expect(model.text == "Left out 20\(nb)h a day: a driving limit is 1\(nb)h to 16\(nb)h a day")
        #expect(model.spoken == "Left out 20 hours a day: a driving limit is 1 hour to 16 hours a day")
        #expect(TripReading.drivingLimitRange == 60...960)
    }

    @Test func datesAndTotals() {
        #expect(W.problem(.datesDisagree(dayCount: 5, datesDayCount: 4), locale: F.enUS).text == "5 days does not match your dates, which make 4 days")
        let dates = W.daysFromDates(4, start: F.day("2027-06-12"), last: F.day("2027-06-15"), now: F.may1.now, timeZone: F.denver, locale: F.enUS)
        #expect(dates.text == "4 days, Sat, Jun 12 to Tue, Jun 15")
        let total = F.read("to Glacier, a budget of $2,000")
        guard let note = total.notes.first else { Issue.record("no note"); return }
        #expect(W.note(note, in: total, locale: F.enUS).text == "Not used: \u{201C}a budget of $2,000\u{201D}, a total. A lodging budget is a price a night.")
        #expect(W.note(note, in: total, locale: F.enUS).spoken == "Not used: a budget of $2,000, a total. A lodging budget is a price a night.")
    }

    @Test func modelDropLines() {
        func line(_ drop: ModelDrop) -> SentenceLine { W.dropped(drop, now: F.may1.now, timeZone: F.denver, locale: F.enUS) }
        #expect(line(ModelDrop(field: .destination, said: .text("Yellowstone"), reason: .partOfALongerName)).text
                == "Left out \u{201C}Yellowstone\u{201D}: part of a longer name in your words")
        #expect(line(ModelDrop(field: .vehicle, said: .text("2023"), reason: .notAVehicleName)).text == "Left out \u{201C}2023\u{201D}: not a vehicle name")
        #expect(line(ModelDrop(field: .budget, said: .dollars(600), reason: .aTotal)).text == "Left out $600.00 a night: your words give it as a total")
        // One wording for a figure out of range, the model's like the floor's.
        #expect(line(ModelDrop(field: .budget, said: .dollars(9000), reason: .outOfRange)).text
                == "Left out $9,000.00 a night: a budget is $1.00 to $5,000.00 a night")
        #expect(W.droppedOmitted(3)?.text == "And 3 more left out")
        #expect(line(ModelDrop(field: .via, said: .text("Missoula"), reason: .negatedInYourWords)).text == "Left out \u{201C}Missoula\u{201D}: your words say not to")
        #expect(line(ModelDrop(field: .vehicle, said: .text("the Camry"), reason: .notSaidAsAVehicle)).text
                == "Left out \u{201C}the Camry\u{201D}: not said as the vehicle you are taking")
        #expect(W.droppedOmitted(0) == nil)
    }

    @Test func notHeldLines() {
        func line(_ reason: NotHeldWish.Reason, _ window: LightWindowKind = .goldenEvening, day: Int = 0) -> String {
            W.notHeld(NotHeldWish(id: 0, place: "Glacier", window: window, day: day, reason: reason)).text
        }
        #expect(line(.nightHeldBy(id: 1, place: "Logan Pass", window: .goldenMorning)) == "Sunset at Glacier on Day 1: the night is at Logan Pass, for the sunrise there")
        #expect(line(.sameLight(heldBy: 1, place: "Apgar", window: .goldenMorning), .goldenMorning, day: 1)
                == "Sunrise at Glacier on Day 2 cannot be planned: that sunrise is at Apgar")
        #expect(line(.noNightBefore, .goldenMorning) == "Sunrise at Glacier on Day 1 is not planned: no night before it")
        #expect(line(.noNightAfter, day: 2) == "Sunset at Glacier on Day 3: the drive goes on after it, so the night is not there")
        #expect(W.lightName(.blueMorning, sentenceStart: true) == "Morning blue hour")
    }
}
