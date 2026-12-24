import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// Every sentence of brief 3.3, word for word on the Montana sample, in the one spoken form of each figure (R12-8, R13-1): the dialog is
/// what is heard. The sample's names are the code's (`CostsPreviewData.montana()`: "Lodge at Whitefish Lake"); figures are recomputed in
/// `tc10a/check/montana.py`.
@Suite struct TripAIVoiceTextTests {
    typealias F = TripAIVoiceFixture
    let montana = CostsPreviewData.montana()
    let atOne = F.context(F.saturday1300)

    // MARK: Row 1, the next move

    @Test func nextMoveRouted() {
        #expect(F.plain(VoiceText.nextMove(F.nextMoveAtOne(), context: atOne))
                == "Leave Logan Pass by 1:45 PM for Lodge at Whitefish Lake: 1 hour 29 minutes, 58.4 miles, arrive about 3:14 PM.")
    }

    /// An estimated leg as the timeline's Drive row shows it: its figures plain, then the screen's own word for the estimate; no "about"
    /// but the forward-timed arrival's, which the screen shows (the lead, 07:00Z).
    @Test func nextMoveEstimated() {
        let sentence = F.plain(VoiceText.nextMove(F.nextMoveAtOne(estimated: true), context: atOne))
        #expect(sentence
                == "Leave Logan Pass by 1:45 PM for Lodge at Whitefish Lake: 1 hour 29 minutes, 58.4 miles, arrive about 3:14 PM. The drive is estimated.")
        #expect(sentence.components(separatedBy: "about").count == 2)
    }

    @Test func nextMoveOnTheRoadAndWithoutALeaveTime() {
        let sunday = F.context(F.sunday1153)
        let driving = NextMoveFacts(tripName: "Montana Loop", from: nil, to: "Spokane", leave: nil, leaveWord: .by, driveMinutes: 85, distance: F.toSpokane,
                                    arrive: VoiceTime(F.arriveSpokane, zone: F.pacific, isAbout: true), isEstimate: false, onTheRoad: true)
        #expect(F.plain(VoiceText.nextMove(driving, context: sunday)) == "Driving to Spokane: arrive about 12:18 PM Pacific Time.")
        let bare = NextMoveFacts(tripName: "Montana Loop", from: nil, to: "Libby", leave: nil, leaveWord: .at, driveMinutes: 97, distance: F.toLibby,
                                 arrive: nil, isEstimate: false)
        #expect(VoiceText.nextMove(bare, context: sunday) == "Next is Libby: 1 hour 37 minutes, 89.6 miles.")
        let fromLodge = NextMoveFacts(tripName: "Montana Loop", from: "Lodge at Whitefish Lake", to: "Libby",
                                      leave: VoiceTime(F.leaveLodge, zone: F.mountain), leaveWord: .at, driveMinutes: 97, distance: F.toLibby,
                                      arrive: VoiceTime(F.arriveLibby, zone: F.mountain, isAbout: true), isEstimate: false)
        #expect(F.plain(VoiceText.nextMove(fromLodge, context: F.context(F.sunday0030)))
                == "Leave Lodge at Whitefish Lake at 8:00 AM for Libby: 1 hour 37 minutes, 89.6 miles, arrive about 9:37 AM.")
    }

    @Test func whenNoTripIsUnderWay() {
        let june1 = F.context(F.juneFirstNoon)
        #expect(VoiceText.empty(.notUnderWay(next: F.montanaTrip), context: june1)
                == "No trip is under way. Your next trip, Montana Loop, starts Saturday, June 12.")
        #expect(VoiceText.empty(.noTrips, context: june1) == "You have no trips in Iter.")
        #expect(VoiceText.empty(.noneComing, context: june1) == "No trip is under way, and none is coming up.")
        #expect(VoiceText.noMoreStopsToday("Montana Loop") == "Montana Loop has no more stops today.")
        #expect(VoiceText.noTimesToday("Montana Loop") == "Today's stops on Montana Loop have no times yet.")
    }

    // MARK: Row 2, a day's drive

    @Test func tomorrowsDrive() {
        #expect(F.plain(VoiceText.dayDrive(F.sundayFacts(montana), context: atOne))
                == "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 267.8 miles, 3 stops, 1 skipped. Leave Lodge at Whitefish Lake at 8:00 AM, "
                + "arrive Spokane about 12:18 PM Pacific Time. Fuel, 26 dollars 2 cents, 8.4 gallons.")
    }

    /// C1 and C2 (REVIEW-11): a day's Driving, Distance and Stops are the Day pane's own pairs as VoiceOver reads them. The Driving is the
    /// model's `DayCostValues.drivingSpoken` and the Distance its `distanceSpoken`, so a day with no driving says "0 minutes" and "0.0 miles"
    /// as the pane does (no "no driving" and no omitted Distance of this file's own), and the Stops pair keeps its "1 skipped".
    /// The Montana sample's Sunday has one skipped stop, so its pane reads "Stops, 3, 1 skipped" and so does Siri; every Sunday answer below says it.
    @Test func aDaysDrivingDistanceAndStopsArePanesOwn() {
        var costs = F.sundayCosts()
        costs.drivingMinutes = 0
        costs.drivingSpoken = CostsWords.spokenDuration(minutes: 0)
        costs.distance = "0.0 mi"
        costs.distanceSpoken = CostsWords.spokenDistance(tenths: 0, unit: .miles)
        let head = "Tomorrow, Sunday, June 13: \(CostsWords.spokenDuration(minutes: 0)) of driving, "
            + "\(CostsWords.spokenDistance(tenths: 0, unit: .miles)), 3 stops, 1 skipped."
        #expect(VoiceText.dayDrive(F.sundayFacts(montana, costs: costs), context: atOne).hasPrefix(head))
        // A figure the pane shows as "–" (no caption) is left out, as the money pairs are.
        costs.drivingMinutes = nil
        costs.drivingSpoken = CostsWords.spokenDuration(minutes: nil)
        costs.distance = CostsText.unknown
        #expect(VoiceText.dayDrive(F.sundayFacts(montana, costs: costs), context: atOne).hasPrefix("Tomorrow, Sunday, June 13: 3 stops, 1 skipped."))
        // The Stops pair with what it skipped: "4 stops, 1 skipped"; none shown and two skipped: "0 stops, 2 skipped".
        var schedule = montana.schedule[1]
        for (stops, skipped, said) in [(4, 1, "4 stops, 1 skipped"), (0, 2, "0 stops, 2 skipped"), (1, 0, "1 stop"), (3, 0, "3 stops")] {
            schedule.stops = stops
            schedule.skipped = skipped
            let facts = DayDriveFacts(day: .tomorrow, schedule: schedule, costs: F.sundayCosts(), unit: .miles)
            #expect(VoiceText.dayDrive(facts, context: atOne).contains(", \(said)."), "\(said)")
            #expect(VoiceText.stops(stops, skipped: skipped) == said)
        }
    }

    /// F (REVIEW-11): `dayDrive` says the Day's Distance in the unit the cost model wrote it in (`DayDriveFacts.unit`), and only when that is
    /// the request's unit (`VoiceContext.unit`), the one every other answer reads: a Distance in the other unit is left out, never
    /// said as the wrong one.
    @Test func theDaysDistanceIsSaidOnlyInTheRequestsUnit() {
        let miles = F.sundayFacts(montana), km = F.sundayFacts(montana, unit: .kilometers)
        #expect(VoiceText.dayDrive(miles, context: atOne).contains("267.8 miles"))
        #expect(!VoiceText.dayDrive(km, context: atOne).contains("267.8") && !VoiceText.dayDrive(km, context: atOne).contains("miles"))
        #expect(VoiceText.dayDrive(km, context: atOne).hasPrefix("Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 3 stops, 1 skipped."))
        let inKm = F.context(F.saturday1300, unit: .kilometers)
        #expect(!VoiceText.dayDrive(miles, context: inKm).contains("267.8") && !VoiceText.dayDrive(miles, context: inKm).contains("kilometers"))
    }

    /// A2 (REVIEW-11): a distance of zero or less is never spoken, as the find-stops core's own line leaves it out
    /// (`AlongWords.figureLineSpoken`): -8 tenths would read "-0.8 miles" and 0 "0.0 miles". The answers leave the figure out and say the rest.
    @Test(arguments: [-8, 0]) func aDistanceOfZeroOrLessIsNeverSpoken(_ tenths: Int) {
        let none = VoiceDistance(tenthsOfMiles: tenths, tenthsOfKilometers: tenths == 0 ? 0 : -13)
        for context in [atOne, F.context(F.saturday1300, unit: .kilometers)] {
            var move = F.nextMoveAtOne()
            move.distance = none
            var without = move
            without.distance = nil
            #expect(VoiceText.nextMove(move, context: context) == VoiceText.nextMove(without, context: context))
            var tonight = F.tonightAtOne
            tonight.remaining?.distance = none
            var tonightWithout = tonight
            tonightWithout.remaining?.distance = nil
            #expect(VoiceText.tonight(tonight, context: context) == VoiceText.tonight(tonightWithout, context: context))
            var totals = F.montanaTotals
            totals.distance = none
            var totalsWithout = totals
            totalsWithout.distance = nil
            #expect(VoiceText.tripSummary(totals, context: context) == VoiceText.tripSummary(totalsWithout, context: context))
            for sentence in [VoiceText.nextMove(move, context: context), VoiceText.tonight(tonight, context: context),
                             VoiceText.tripSummary(totals, context: context)] {
                #expect(!sentence.contains("-") && !sentence.contains("\u{2212}") && !sentence.contains("0.0"), "\(sentence)")
            }
        }
    }

    /// Flags in DESIGN 2.5's order however they arrive (the Day pane's one call, `DayPaneFlag.forDay`, with a range warning among them),
    /// the Driving and Distance pairs plain as the pane shows them (its note says the drives are estimated), no Fuel for a dash.
    @Test func tomorrowsDriveEstimatedWithItsFlags() {
        let facts = F.sundayFacts(montana, scheduleFlags: [.arrivesAfterLatest(LocalTime(hour: 22, minute: 0)), .overDrivingLimit(minutes: 480)],
                                  costs: F.sundayCosts(noPlaceToStay: true, drivesEstimated: true, fuel: F.dash("Fuel"),
                                                       fuelRange: [.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel)]))
        #expect(F.plain(VoiceText.dayDrive(facts, context: atOne))
                == "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 267.8 miles, 3 stops, 1 skipped. Leave Lodge at Whitefish Lake at 8:00 AM, "
                + "arrive Spokane about 12:18 PM Pacific Time. Over 8 hours of driving. No fuel stop for 312.4 miles, range about 290 miles. "
                + "Arrives after 10:00 PM. No place to stay. Drives estimated.")
    }

    /// A day whose own drives are measured but which lies in a stretch the range check could not vouch for: its own note, spoken through
    /// `DayPaneFlag.spoken` (seam-flags 06:56Z, `.fuelRangeNotChecked`), and no "Drives estimated". A day whose own drives are estimated
    /// keeps the one note it had, "Drives estimated, fuel range not checked" (`forDay` folds the two).
    @Test func aMeasuredDayInAnUncheckedStretchSaysAnEarlierDriveIsEstimated() {
        let facts = F.sundayFacts(montana, costs: F.sundayCosts(fuelRange: [.fuelRangeNotChecked]))
        #expect(F.plain(VoiceText.dayDrive(facts, context: atOne))
                == "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 267.8 miles, 3 stops, 1 skipped. Leave Lodge at Whitefish Lake at 8:00 AM, "
                + "arrive Spokane about 12:18 PM Pacific Time. Fuel range not checked, an earlier drive is estimated. "
                + "Fuel, 26 dollars 2 cents, 8.4 gallons.")
        #expect(VoiceText.flagSpoken(.fuelRangeNotChecked, on: F.day(6, 13), atOne) == "Fuel range not checked, an earlier drive is estimated")
        let estimatedDay = F.sundayFacts(montana, costs: F.sundayCosts(drivesEstimated: true, fuelRange: [.fuelRangeNotChecked]))
        #expect(F.plain(VoiceText.dayDrive(estimatedDay, context: atOne))
                == "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 267.8 miles, 3 stops, 1 skipped. Leave Lodge at Whitefish Lake at 8:00 AM, "
                + "arrive Spokane about 12:18 PM Pacific Time. Drives estimated, fuel range not checked. Fuel, 26 dollars 2 cents, 8.4 gallons.")
    }

    @Test func noRestNamesItsTwoTimesAndAnotherDatesWeekday() {
        let rest = DayPaneFlag.NoRest(freedAt: Date(timeIntervalSince1970: F.sunday0030), freed: .arrival, against: .dayStart,
                                      againstAt: F.leaveLodge, zone: F.mountain)
        #expect(F.plain(VoiceText.flagSpoken(.noRest(rest), on: F.day(6, 12), atOne))
                == "No rest, Arrives 12:30 AM Sunday, after the 8:00 AM Sunday day start")
        #expect(F.plain(VoiceText.flagSpoken(.leavesBeforeDayStart(LocalTime(hour: 8, minute: 0)), on: F.day(6, 13), atOne))
                == "Leaves before 8:00 AM")
        #expect(VoiceText.flagSpoken(.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel), on: F.day(6, 13), atOne)
                == "No fuel stop for 312.4 miles, range about 290 miles")
        #expect(VoiceText.flagSpoken(.noFuelStop(.atLeast(whole: 312), range: 290, unit: .miles, refill: .fuel), on: F.day(6, 13), atOne)
                == "No fuel stop for at least 312 miles, range about 290 miles")
        // An electric trip's warning names its own refill; the words are `DayPaneFlag.spoken`'s, never this core's (roles, A41).
        #expect(VoiceText.flagSpoken(.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .charge), on: F.day(6, 13), atOne)
                == "No charging stop for 312.4 miles, range about 290 miles")
        #expect(VoiceText.flagSpoken(.noFuelStop(.atLeast(whole: 312), range: 290, unit: .miles, refill: .charge), on: F.day(6, 13), atOne)
                == "No charging stop for at least 312 miles, range about 290 miles")
        #expect(VoiceText.flagSpoken(.drivesEstimated(fuelRangeNotChecked: false), on: F.day(6, 13), atOne) == "Drives estimated")
        #expect(VoiceText.flagSpoken(.doesNotFit, on: F.day(6, 13), atOne) == "Does not fit")
    }

    @Test func aDayOutsideTheTrip() {
        let trip = F.montanaTrip
        #expect(VoiceText.noDay(trip, day: .dayAfter, .afterTrip(ends: F.day(6, 13)), context: F.context(F.saturday0730))
                == "Montana Loop has no day the day after tomorrow; it ends Sunday, June 13.")
        #expect(VoiceText.noDay(trip, day: .today, .afterTrip(ends: F.day(6, 13)), context: F.context(F.mondayMidnight))
                == "Montana Loop has no day today; it ended Sunday, June 13.")
        #expect(VoiceText.noDay(trip, day: .dayAfter, .beforeTrip(starts: F.day(6, 12)), context: F.context(F.juneFirstNoon))
                == "Montana Loop has no day the day after tomorrow; it starts Saturday, June 12.")
        // On the trip's last day, "tomorrow" says it ends today, not its own date (REVIEW-TC10A N6).
        #expect(VoiceText.noDay(trip, day: .tomorrow, .afterTrip(ends: F.day(6, 13)), context: F.context(F.sunday0030))
                == "Montana Loop has no day tomorrow; it ends today.")
    }

    // MARK: Row 3, tonight

    @Test func tonightAtTheLodge() {
        #expect(VoiceText.tonight(F.tonightAtOne, context: atOne)
                == "Tonight: Lodge at Whitefish Lake. 1 night, 189 dollars. It is 58.4 miles from Logan Pass, 1 hour 29 minutes of driving.")
    }

    @Test func tonightEstimatedUnpricedAndNone() {
        let stay = TonightFacts.Stay(name: "Lodge at Whitefish Lake", nights: 3, totalCents: nil)
        let estimated = TonightFacts(tripName: "Montana Loop", night: .stay(stay),
                                     remaining: RemainingDrive(from: nil, minutes: 52, distance: nil, isEstimate: true))
        #expect(VoiceText.tonight(estimated, context: atOne)
                == "Tonight: Lodge at Whitefish Lake. 3 nights, no price. It is 52 minutes from here. The drive is estimated.")
        let none = TonightFacts(tripName: "Montana Loop", night: .noStay, remaining: nil)
        #expect(VoiceText.tonight(none, context: atOne) == "No place to stay tonight on Montana Loop.")
        // Arrived: a drive of 0 minutes is not said (REVIEW-TC10A N5).
        let there = TonightFacts(tripName: "Montana Loop", night: .stay(F.lodgeStay),
                                 remaining: RemainingDrive(from: "Logan Pass", minutes: 0, distance: VoiceDistance(tenthsOfMiles: 0, tenthsOfKilometers: 0), isEstimate: false))
        #expect(VoiceText.tonight(there, context: atOne) == "Tonight: Lodge at Whitefish Lake. 1 night, 189 dollars.")
    }

    /// The last day with no stay is the trip's normal end (DESIGN 2.5, R8-1): never "No place to stay", in the shape of the other empty
    /// answers; and the resolver's case for it is explicit, on both sides of the last day.
    @Test func theLastDaysNightIsTheTripsEnd() {
        #expect(VoiceText.tonight(TonightFacts(tripName: "Montana Loop", night: .tripEnds, remaining: nil), context: atOne)
                == "Montana Loop ends today, with no stay tonight.")
        #expect(VoiceResolver.night(1, dayCount: 2, hasStay: false) == .tripEnds)
        #expect(VoiceResolver.night(0, dayCount: 2, hasStay: false) == .noStay)
        #expect(VoiceResolver.night(1, dayCount: 2, hasStay: true) == .stay)
        #expect(VoiceResolver.night(0, dayCount: 1, hasStay: false) == .tripEnds)
    }

    // MARK: Row 4, the trip

    @Test func theTripSummarised() {
        #expect(VoiceText.tripSummary(F.montanaTotals, context: F.context(F.saturday0730))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving. Fuel, 48 dollars 64 cents, "
                + "15.7 gallons. Lodging, 189 dollars, 1 night. Total, 237 dollars 64 cents.")
    }

    /// A "–" with nothing under it is not said; with no vehicle the Total keeps "lodging only"; the header's distance is said as shown,
    /// estimated drives or not.
    @Test func theTripSummarisedWithDashesAndEstimates() {
        var facts = F.montanaTotals
        facts.drivesEstimated = true
        facts.money = [F.dash("Fuel"), F.pair("Lodging", "$189.00", caption: "1 night", spoken: "Lodging, 189 dollars, 1 night"),
                       F.pair("Total", "$189.00", caption: "lodging only", spoken: "Total, 189 dollars, lodging only")]
        #expect(VoiceText.tripSummary(facts, context: F.context(F.saturday0730))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving. Drives estimated. "
                + "Lodging, 189 dollars, 1 night. Total, 189 dollars, lodging only.")
        facts.money = [F.dash("Fuel"), F.dash("Lodging"), F.dash("Total")]
        #expect(VoiceText.tripSummary(facts, context: F.context(F.saturday0730))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving. Drives estimated.")
        facts.money = []
        facts.drivesEstimated = false
        #expect(VoiceText.tripSummary(facts, context: F.context(F.saturday0730))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving.")
    }

    /// S3: a "–" whose caption says what is missing is said as the screen reads it, so a Total without the unpriced stay never sounds
    /// complete; a "–" under which stands only an action (no vehicle's Choose Vehicle) is left out.
    @Test func aDashWithACaptionIsSaidAsTheScreenReadsIt() {
        var facts = F.montanaTotals
        facts.money = [F.montanaBar[0],
                       F.pair("Lodging", CostsText.unknown, caption: "1 night · 1 unpriced", spoken: "Lodging, no data, 1 night, 1 unpriced"),
                       F.pair("Total", "$48.64", spoken: "Total, 48 dollars 64 cents")]
        #expect(VoiceText.tripSummary(facts, context: F.context(F.saturday0730))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving. Fuel, 48 dollars 64 cents, "
                + "15.7 gallons. Lodging, no data, 1 night, 1 unpriced. Total, 48 dollars 64 cents.")
        let chooseVehicle = CostPairValue(label: "Fuel", value: CostsText.unknown, caption: "Choose Vehicle", captionIsAction: true,
                                          spoken: "Fuel, no data")
        #expect(VoiceText.shown(chooseVehicle) == nil)
    }

    // MARK: Kilometres (B5): every distance said in the unit it was worked in

    /// The same answers with Settings in kilometres: the core's kilometre figures, never miles relabelled (806.6 km, not "501.2
    /// kilometers"; 94.0 km to the lodge, not "58.4"). The range warning is `DayPaneFlag.spoken`'s and carries its own unit.
    @Test func kilometresAreTheCoresKilometres() {
        let km = F.context(F.saturday1300, unit: .kilometers)
        #expect(VoiceText.tripSummary(F.montanaTotals, context: F.context(F.saturday0730, unit: .kilometers))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 806.6 kilometers, 10 hours 17 minutes of driving. Fuel, 48 dollars 64 cents, "
                + "15.7 gallons. Lodging, 189 dollars, 1 night. Total, 237 dollars 64 cents.")
        #expect(F.plain(VoiceText.nextMove(F.nextMoveAtOne(), context: km))
                == "Leave Logan Pass by 1:45 PM for Lodge at Whitefish Lake: 1 hour 29 minutes, 94.0 kilometers, arrive about 3:14 PM.")
        #expect(VoiceText.tonight(F.tonightAtOne, context: km)
                == "Tonight: Lodge at Whitefish Lake. 1 night, 189 dollars. It is 94.0 kilometers from Logan Pass, 1 hour 29 minutes of driving.")
        // The add's confirmation carries the find-stops core's lines, in the unit the caller gave the core: nothing here converts a distance.
        let core = AddStopFacts(placeName: "Whitefish", dayIndex: 1, after: "Libby", before: "Sandpoint",
                                effectLines: ["14 minutes more, 10.0 kilometers more"], effectRemarks: [])
        #expect(VoiceText.addStopConfirmation(core, context: km)
                == "Add Whitefish to Day 2, between Libby and Sandpoint? 14 minutes more, 10.0 kilometers more.")
        #expect(VoiceText.flagSpoken(.noFuelStop(.measured(tenths: 5029), range: 467, unit: .kilometers, refill: .fuel), on: F.day(6, 13), km)
                == "No fuel stop for 502.9 kilometers, range about 467 kilometers")
    }

    // MARK: Row 5, a stop

    /// A3 (REVIEW-11): the confirmation is the question and then the find-stops core's own spoken lines, verbatim and in the core's order
    /// (`AlongWords.confirmationLinesSpoken`, then `confirmationNotesSpoken`); nothing is reworded or dropped, and only the full stop that
    /// closes each line is added (`VoiceText.sentences`).
    @Test func addStopSaysTheCoresLinesVerbatimAndInOrder() {
        #expect(VoiceText.addStopConfirmation(F.addWhitefish, context: atOne)
                == "Add Whitefish to Day 2, between Libby and Sandpoint? 9 minutes more, 4.4 miles more. Sunday ends 54 minutes later. "
                + "Sunday's driving: 5 hours 12 minutes, was 5 hours 3 minutes.")
        // A stop the add makes unreachable leads, then the figures; "Drives estimated" leads the notes, "On the way" follows it.
        let facts = AddStopFacts(placeName: "Libby", dayIndex: 1, after: "Lodge", before: nil, effectLines: F.doesNotFitLines,
                                 effectRemarks: F.estimatedNotes)
        #expect(VoiceText.addStopConfirmation(facts, context: atOne)
                == "Add Libby to Day 2, after Lodge? East Glacier: does not fit, about 23 minutes short. about 9 minutes more. "
                + "Sunday ends about 52 minutes later. Drives estimated. On the way.")
        // Each line, in order, whatever the lists hold.
        let lines = ["first line", "second line", "third line"], notes = ["a note", "another note"]
        let said = VoiceText.addStopConfirmation(AddStopFacts(placeName: "X", dayIndex: 0, after: nil, before: nil, effectLines: lines,
                                                              effectRemarks: notes), context: atOne)
        #expect(said == "Add X to Day 1? first line. second line. third line. a note. another note.")
    }

    /// Nothing handed over, nothing said: an empty list adds no sentence (the places a stop goes between are the question's).
    @Test func anEmptyListAddsNoSentence() {
        func said(after: String?, before: String?) -> String {
            VoiceText.addStopConfirmation(AddStopFacts(placeName: "Whitefish", dayIndex: 1, after: after, before: before, effectLines: [],
                                                       effectRemarks: []), context: atOne)
        }
        #expect(said(after: "Libby", before: "Sandpoint") == "Add Whitefish to Day 2, between Libby and Sandpoint?")
        #expect(said(after: nil, before: "Libby") == "Add Whitefish to Day 2, before Libby?")
        #expect(said(after: "Spokane", before: nil) == "Add Whitefish to Day 2, after Spokane?")
        #expect(said(after: nil, before: nil) == "Add Whitefish to Day 2?")
    }

    /// S4 and rule 5: the not-a-refill sentence is the cost core's own (`CostsText.notARefill`), carried by the core's notes, and said once
    /// in the whole answer, never again by this file. Pinned by reference to the cost core, not by a copy of its words.
    @Test func theNotARefillSentenceIsSaidExactlyOnce() {
        let facts = AddStopFacts(placeName: "Libby Charging Station", dayIndex: 1, after: "Libby", before: "Sandpoint",
                                 effectLines: F.routedLines, effectRemarks: [CostsText.notARefill])
        let said = VoiceText.addStopConfirmation(facts, context: atOne)
        #expect(said.ranges(of: CostsText.notARefill).count == 1, "\(said)")
        #expect(said.hasSuffix("\(CostsText.notARefill)."), "\(said)")
        #expect(said.ranges(of: "9 minutes more, 4.4 miles more").count == 1, "the detour is said once too: \(said)")
        // Without the note the sentence is not there.
        let plain = VoiceText.addStopConfirmation(F.addWhitefish, context: atOne)
        #expect(!plain.contains("refill"), "\(plain)")
    }

    @Test func theFollowUpLists() {
        let town = AddStopCandidate(id: "a", name: "Whitefish", locality: "Montana", dayIndex: 1, detourMinutes: 14,
                                    figureLine: "about 14 minutes more")
        #expect(VoiceText.placeChoice(town) == VoiceChoice(title: "Whitefish", subtitle: "Montana, on Day 2's route, about 14 minutes more"))
        var bare = town
        bare.locality = nil
        #expect(VoiceText.placeChoice(bare).subtitle == "on Day 2's route, about 14 minutes more")
        // The figure line is the core's, handed in spoken: on the way, or an exact routed detour, and none at all when none is handed over.
        bare.figureLine = "On the way"
        #expect(VoiceText.placeChoice(bare).subtitle == "on Day 2's route, On the way")
        bare.figureLine = ""
        #expect(VoiceText.placeChoice(bare).subtitle == "on Day 2's route")
        #expect(VoiceText.which("Whitefish") == "Which Whitefish?")
        #expect(VoiceText.tripChoice(F.montanaTrip, context: F.context(F.juneFirstNoon)) == VoiceChoice(title: "Montana Loop", subtitle: "June 12 to 13"))
        #expect(VoiceText.nothingFound(named: "Whitefish") == "Nothing called Whitefish was found near today's route.")
        #expect(VoiceText.nothingFound(.fuel) == "No fuel stops were found along the rest of today's route.")
        #expect([VoiceText.whichTrip, VoiceText.whichPlace, VoiceText.whatPricePerGallon, VoiceText.describeTheTrip, VoiceText.added,
                 VoiceText.noTripToAddTo]
                == ["Which trip?", "Which place?", "What price per gallon?", "Describe the trip.", "Added.", "There is no trip to add to today."])
    }

    // MARK: Row 6, the gas price; row 8, a spot

    @Test func theGasPrice() {
        #expect(VoiceText.gasPriceConfirmation(F.gasAt3199)
                == "Set Montana Loop's gas price to 3 dollars 19.9 cents per gallon? Fuel becomes 50 dollars 23 cents instead of 48 dollars 64 cents.")
        #expect(VoiceText.gasPriceSet(F.gasAt3199) == "Gas is now 3 dollars 19.9 cents per gallon for Montana Loop. Fuel 50 dollars 23 cents.")
        #expect(VoiceText.gasPriceElectric(tripName: "Montana Loop") == "Montana Loop's vehicle is electric; there is no gas price to set.")
        #expect(F.gasAt3199.asksToConfirm)
        let same = GasPriceFacts(tripName: "Montana Loop", milli: 3098, oldFuelCents: 4864, newFuelCents: 4864)
        #expect(VoiceText.gasPriceConfirmation(same) == "Set Montana Loop's gas price to 3 dollars 9.8 cents per gallon? Fuel becomes 48 dollars 64 cents.")
    }

    /// No figure now (a leg on an average the model has not answered, REVIEW-TC3E-3 S2): the new figure alone, no comparison.
    @Test func theGasPriceWithoutTheOldFigure() {
        let facts = GasPriceFacts(tripName: "Montana Loop", milli: 3199, oldFuelCents: nil, newFuelCents: 5023)
        #expect(VoiceText.gasPriceConfirmation(facts) == "Set Montana Loop's gas price to 3 dollars 19.9 cents per gallon? Fuel becomes 50 dollars 23 cents.")
        #expect(facts.asksToConfirm)
    }

    /// No figure after his price either (no vehicle; a drive still loading): what the bar's Fuel would read, spoken as the app speaks a
    /// dash, and still a question to confirm.
    @Test func theGasPriceWithNoFigureAfter() {
        // An old figure and no new one: never "instead of" (N17: the old figure is there, so the proof can bite).
        let facts = GasPriceFacts(tripName: "Montana Loop", milli: 3199, oldFuelCents: 4864, newFuelCents: nil)
        #expect(VoiceText.gasPriceConfirmation(facts) == "Set Montana Loop's gas price to 3 dollars 19.9 cents per gallon? Fuel would show no data.")
        #expect(facts.asksToConfirm)
        let written = GasPriceFacts(tripName: "Montana Loop", milli: 3199, oldFuelCents: nil, newFuelCents: nil)
        #expect(VoiceText.gasPriceSet(written) == "Gas is now 3 dollars 19.9 cents per gallon for Montana Loop.")
    }

    /// An electric trip is never asked for, or told of, a price per gallon: the refusal, and nothing to confirm, whatever else the facts hold.
    @Test func anElectricTripHasNoGasPrice() {
        let electric = GasPriceFacts(tripName: "Montana Loop", milli: 160, oldFuelCents: 2005, newFuelCents: 2005, isElectric: true)
        #expect(VoiceText.gasPriceConfirmation(electric) == "Montana Loop's vehicle is electric; there is no gas price to set.")
        #expect(!electric.asksToConfirm)
        #expect(!VoiceText.gasPriceConfirmation(electric).contains("gallon"))
    }

    /// A charging stop is named as such where nothing of that kind was found (`StopRole.charge`, `roles/API.md`).
    @Test func noChargingStopsAreNamedAsSuch() {
        #expect(VoiceText.nothingFound(.charge) == "No charging stops were found along the rest of today's route.")
    }

    /// A refused entry is the field's own refusal, as a sentence, and nothing is asked: no question, no figure.
    @Test func aRefusedPriceIsNotConfirmed() {
        let refused = GasPriceFacts(tripName: "Montana Loop", milli: nil, oldFuelCents: 4864, newFuelCents: nil,
                                    result: .invalid("Enter a price from $0.500 to $20.000"))
        #expect(VoiceText.gasPriceConfirmation(refused) == "Enter a price from 50 cents per gallon to 20 dollars per gallon.")
        #expect(!VoiceText.gasPriceConfirmation(refused).contains("$"))
        #expect(!refused.asksToConfirm)
        let unread = GasPriceFacts(tripName: "Montana Loop", milli: nil, oldFuelCents: 4864, newFuelCents: nil)
        #expect(VoiceText.gasPriceConfirmation(unread) == "What price per gallon?" && !unread.asksToConfirm)
    }

    @Test func aSavedSpot() {
        #expect(VoiceText.savedSpot(coordinates: "48.4111, \u{2212}114.3376") == "Saved a spot at 48.4111, \u{2212}114.3376.")
    }

    // MARK: Clock and dates

    @Test func clockTimesAcrossZonesDatesAndClocks() {
        #expect(F.plain(VoiceText.clock(Date(timeIntervalSince1970: F.sunday0030), zone: F.mountain, on: F.day(6, 12), atOne)) == "12:30 AM Sunday")
        #expect(F.plain(VoiceText.clock(F.arriveSpokane, zone: F.pacific, on: F.day(6, 13), atOne)) == "12:18 PM Pacific Time")
        #expect(F.plain(VoiceText.clock(F.arriveSpokane, zone: F.pacific, on: F.day(6, 13), F.context(F.saturday1300, zone: F.pacific))) == "12:18 PM")
        // Offsets compared, not names: Phoenix keeps Pacific's offset in June, so no zone is named.
        let phoenix = TimeZone(identifier: "America/Phoenix")!
        #expect(F.plain(VoiceText.clock(F.arriveSpokane, zone: phoenix, on: F.day(6, 13), F.context(F.saturday1300, zone: F.pacific))) == "12:18 PM")
        let britain = F.context(F.saturday1300, locale: Locale(identifier: "en_GB"))
        #expect(VoiceText.clock(F.leaveLodge, zone: F.mountain, on: F.day(6, 13), britain) == "08:00")
    }

    @Test func datesWithTheYearOnlyWhenItIsNotThisYear() {
        let lastYear = F.context(1_797_854_400)   // Mon Dec 21, 2026, noon UTC
        #expect(VoiceText.longDay(F.day(6, 13), lastYear) == "Sunday, June 13, 2027")
        #expect(VoiceText.longDay(F.day(6, 13), atOne) == "Sunday, June 13")
        #expect(VoiceText.dateRange(F.day(6, 30), F.day(7, 2), context: atOne) == "June 30 to July 2")
        #expect(VoiceText.dateRange(F.day(12, 30, 2026), F.day(1, 2), context: lastYear) == "December 30, 2026 to January 2, 2027")
        #expect(VoiceText.dateRange(F.day(6, 12), F.day(6, 12), context: atOne) == "June 12")
    }

    // MARK: The words a sentence outside this core calls (the Light answer, TC10c)

    /// Two clock times: the shared AM or PM said once; across noon and across midnight each its own; the zone once, at the end; a 24-hour
    /// clock as such. 8:52 and 9:31 PM are Sat Jun 12, 2027 in Mountain time (check/montana.py).
    @Test func aSpanOfTwoClockTimes() {
        let at = { (epoch: TimeInterval) in Date(timeIntervalSince1970: epoch) }
        let saturday = F.day(6, 12)
        #expect(F.plain(VoiceText.span(from: at(1_812_855_120), to: at(1_812_857_460), zone: F.mountain, on: saturday, context: atOne))
                == "8:52 to 9:31 PM")
        #expect(F.plain(VoiceText.span(from: F.arriveLogan, to: F.leaveLogan, zone: F.mountain, on: saturday, context: atOne))
                == "11:45 AM to 1:45 PM")
        #expect(F.plain(VoiceText.span(from: F.arriveLodge, to: at(F.sunday0030), zone: F.mountain, on: saturday, context: atOne))
                == "3:14 PM to 12:30 AM Sunday")
        #expect(F.plain(VoiceText.span(from: F.leaveLogan, to: F.arriveLodge, zone: F.pacific, on: saturday, context: atOne))
                == "12:45 to 2:14 PM Pacific Time")
        let britain = F.context(F.saturday1300, locale: Locale(identifier: "en_GB"))
        #expect(VoiceText.span(from: F.leaveLogan, to: F.arriveLodge, zone: F.mountain, on: saturday, context: britain) == "13:45 to 15:14")
    }

    @Test func wallTimesDaysAndPlaces() {
        #expect(F.plain(VoiceText.wallClock(LocalTime(hour: 20, minute: 52), context: atOne)) == "8:52 PM")
        #expect(VoiceText.wallClock(LocalTime(hour: 8, minute: 0), context: F.context(F.saturday1300, locale: Locale(identifier: "en_GB"))) == "08:00")
        #expect(F.plain(VoiceText.time(VoiceTime(F.arriveLodge, zone: F.mountain, isAbout: true), on: F.day(6, 12), context: atOne)) == "about 3:14 PM")
        #expect(RelativeDay.allCases.map(VoiceText.dayWord) == ["today", "tomorrow", "the day after tomorrow"])
        #expect(RelativeDay.allCases.map(VoiceText.dayTitle) == ["Today", "Tomorrow", "The day after tomorrow"])
        #expect([VoiceText.placeName("Logan Pass"), VoiceText.placeName(" Logan Pass\n"), VoiceText.placeName(nil), VoiceText.placeName("  ")]
                == ["Logan Pass", "Logan Pass", "here", "here"])
        #expect([VoiceText.atPlace("Logan Pass"), VoiceText.atPlace(nil), VoiceText.atPlace("")] == ["at Logan Pass", "here", "here"])
    }

    // MARK: Pinned for another module (tc10-light's LightAnswer speaks with these three; a change here must fail here first)

    /// `clock` on fixed instants, as the light answer calls it (`on: nil`) and as the nine answers do: same zone; another zone named; the
    /// zone left unnamed when asked; another date's weekday; no weekday without a day; a 24-hour clock.
    @Test func theClockOthersSpeakWithIsPinned() {
        let lodge = F.arriveLodge   // Sat Jun 12, 2027, 3:14 PM MDT, 2:14 PM PDT
        #expect(F.plain(VoiceText.clock(lodge, zone: F.mountain, on: nil, atOne)) == "3:14 PM")
        #expect(F.plain(VoiceText.clock(lodge, zone: F.pacific, on: nil, atOne)) == "2:14 PM Pacific Time")
        #expect(F.plain(VoiceText.clock(lodge, zone: F.pacific, on: nil, atOne, namesZone: false)) == "2:14 PM")
        #expect(F.plain(VoiceText.clock(Date(timeIntervalSince1970: F.sunday0030), zone: F.mountain, on: F.day(6, 12), atOne)) == "12:30 AM Sunday")
        #expect(F.plain(VoiceText.clock(Date(timeIntervalSince1970: F.sunday0030), zone: F.mountain, on: nil, atOne)) == "12:30 AM")
        #expect(VoiceText.clock(lodge, zone: F.mountain, on: nil, F.context(F.saturday1300, locale: Locale(identifier: "en_GB"))) == "15:14")
    }

    /// `longDay` on fixed days: this year's without the year, another year's with it.
    @Test func theLongDayOthersSpeakWithIsPinned() {
        #expect(VoiceText.longDay(F.day(6, 13), atOne) == "Sunday, June 13")
        #expect(VoiceText.longDay(F.day(12, 10), atOne) == "Friday, December 10")
        #expect(VoiceText.longDay(F.day(1, 2, 2028), atOne) == "Sunday, January 2, 2028")
    }

    /// `sentences` on fixed parts: nil and empty dropped, a full stop added only where none ends the part, one space between.
    @Test func theSentencesOthersSpeakWithArePinned() {
        #expect(VoiceText.sentences(["Golden hour at Logan Pass", nil, "", "Is it?", "Done.", "Wow!"]) == "Golden hour at Logan Pass. Is it? Done. Wow!")
        #expect(VoiceText.sentences([nil, ""]) == "")
        #expect(VoiceText.sentences(["Here, sunrise is on now until 8:05 AM, 22 minutes left"]) == "Here, sunrise is on now until 8:05 AM, 22 minutes left.")
    }

    // MARK: The ten shortcuts (W11)

    /// Ten, one per intent; each names the app; none carries his data: only the two static lists may fill a phrase.
    @Test func tenShortcutsAndNoPhraseCarriesHisData() throws {
        #expect(VoiceText.shortcuts.map(\.intent) == VoiceShortcut.Intent.allCases)
        let phrases = VoiceText.shortcuts.flatMap(\.phrases)
        #expect(phrases.count == 15 && Set(phrases).count == 15)
        let token = try Regex(#"\$\{([A-Za-z]+)\}"#)
        for phrase in phrases {
            #expect(phrase.contains("${applicationName}"), "\(phrase)")
            let names = Set(phrase.matches(of: token).compactMap { $0.output[1].substring.map(String.init) })
            #expect(names.isSubset(of: ["applicationName", "day", "kind"]), "\(phrase) carries \(names)")
        }
        #expect(phrases.contains("Open my trip in ${applicationName}") && phrases.contains("Add a stop to my trip in ${applicationName}"))
    }

    // MARK: One spoken form

    /// No sentence holds a display form: no "$", no dash, no "a gallon", no "point", no spelled-out zone letters (R12-8, DESIGN 9).
    @Test func everySentenceIsInTheSpokenForm() {
        let sentences = [VoiceText.nextMove(F.nextMoveAtOne(), context: atOne), VoiceText.nextMove(F.nextMoveAtOne(estimated: true), context: atOne),
                         VoiceText.dayDrive(F.sundayFacts(montana), context: atOne), VoiceText.tonight(F.tonightAtOne, context: atOne),
                         VoiceText.tripSummary(F.montanaTotals, context: atOne), VoiceText.addStopConfirmation(F.addWhitefish, context: atOne),
                         VoiceText.gasPriceConfirmation(F.gasAt3199), VoiceText.gasPriceSet(F.gasAt3199),
                         VoiceText.priceRefused(.gallons), VoiceText.savedSpot(coordinates: "48.4111, \u{2212}114.3376")]
        for sentence in sentences {
            for display in ["$", "\u{2013}", " a gallon", " point ", "PDT", "MDT", " h ", " min,", " min.", " mi ", " mi,", " mi.", " gal ", " gal,",
                            " gal."] {
                #expect(!sentence.contains(display), "\(sentence) holds \(display)")
            }
        }
    }
}
