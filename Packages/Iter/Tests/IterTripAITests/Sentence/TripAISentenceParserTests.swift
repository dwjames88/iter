import Foundation
import Testing
@testable import IterTripAI
import IterModel

/// The floor alone, no model anywhere (the parser takes none): its grammar and the planning examples. A place or a vehicle
/// is from his words with the note `.openClass`; a count, date or budget is from his words as he wrote it, the only candidate
/// for its field in his sentence. Every "today" is `SentenceFixture.may1` unless a test says otherwise.
@Suite("The floor reads his sentence")
struct TripAISentenceParserTests {
    typealias F = SentenceFixture

    // MARK: The planning examples

    @Test func threeDaysWithASunriseOnDayTwo() {
        let r = F.read("Three days from Great Falls to Glacier, sunrise at Logan Pass on day two")
        #expect(r.origin?.value == "Great Falls")
        #expect(r.origin?.basis == .fromWords(.openClass))
        #expect(r.origin?.origin == .fromYourWords)
        #expect(r.destination?.value == "Glacier")
        #expect(r.dayCount?.value == 3)
        #expect(r.dayCount?.basis == .fromWords(.asWritten))
        #expect(r.wordsOf(r.dayCount) == "Three days")
        #expect(r.wishes.count == 1)
        #expect(r.wishes.first?.window.value == .goldenMorning)
        #expect(r.wishes.first?.window.basis == .fromWords(.asWritten))
        #expect(r.wishes.first?.place.value == "Logan Pass")
        #expect(r.wishes.first?.day?.value == .day(2))
        #expect(TripReading.dayIndex(.day(2), dayCount: 3, startDay: nil) == 1)
        #expect(r.unread.isEmpty)
        #expect(r.problems.isEmpty)
        #expect(r.reader == .basic(reason: nil))
        #expect(!r.couldNotReadAll)
    }

    @Test func hotelsUnderTwoHundredIsANightlyBudget() {
        let r = F.read("three days from Great Falls to Seattle with hotels under $200")
        #expect(r.origin?.value == "Great Falls")
        #expect(r.destination?.value == "Seattle")
        #expect(r.dayCount?.value == 3)
        #expect(r.lodgingKinds == [.hotel])
        #expect(r.nightlyBudgetCents?.value == 20_000)
        #expect(r.nightlyBudgetCents?.basis == .fromWords(.asWritten))
        #expect(r.dayCount?.basis == .fromWords(.asWritten))
        #expect(r.wordsOf(r.nightlyBudgetCents) == "with hotels under $200")
        #expect(r.unread.isEmpty)
    }

    @Test func fiveDaysAndBackLeavingJuneTwelveWithASunrise() {
        let r = F.read("5 days from Great Falls to Glacier and back, leaving June 12, sunrise at Lake McDonald")
        #expect(r.dayCount?.value == 5)
        #expect(r.origin?.value == "Great Falls")
        #expect(r.destination?.value == "Glacier")
        #expect(r.returns)
        #expect(r.wordsOf(r.returnToStart) == "and back")
        #expect(r.startDay?.value == F.day("2027-06-12"))
        // No year: an open date; the Draft shows "From your words" with Change.
        #expect(r.startDay?.basis == .fromWords(.openDate(F.day("2027-06-12"))))
        #expect(r.startDay?.origin == .fromYourWords)
        #expect(r.dayCount?.basis == .fromWords(.asWritten))
        #expect(r.wordsOf(r.startDay) == "leaving June 12")
        #expect(r.wishes.map(\.window.value) == [.goldenMorning])
        #expect(r.wishes.map(\.place.value) == ["Lake McDonald"])
        #expect(r.wishes.first?.day == nil)
        #expect(r.via.isEmpty)
        #expect(r.unread.isEmpty)
        #expect(r.problems.isEmpty)
        #expect(r.disputes.isEmpty)
    }

    @Test func dayFiveInAThreeDayTripBlocksCreate() {
        let five = F.read("3 days from Great Falls to Glacier, sunrise at Logan Pass on day five")
        #expect(five.problems == [.dayBeyondTrip(day: 5, dayCount: 3)])
        #expect(five.blocksCreate)
        // The other side of the boundary: the last day is in the trip.
        let three = F.read("3 days from Great Falls to Glacier, sunrise at Logan Pass on day three")
        #expect(three.problems.isEmpty)
        #expect(!three.blocksCreate)
    }

    @Test func nothingRead() {
        let r = F.read("asdf")
        #expect(r.readsNothing)
        #expect(r.unreadWords == ["asdf"])
        #expect(r.couldNotReadAll)
    }

    @Test func theModelsExampleSentenceIsReadByTheFloorToo() {
        let r = F.read("out to Glacier from Great Falls for three days, catching sunrise at Logan Pass the second morning")
        #expect(r.destination?.value == "Glacier")
        #expect(r.origin?.value == "Great Falls")
        #expect(r.dayCount?.value == 3)
        #expect(r.wishes.first?.window.value == .goldenMorning)
        #expect(r.wishes.first?.place.value == "Logan Pass")
        #expect(r.wishes.first?.day?.value == .day(2))
        #expect(r.unread.isEmpty)
    }

    @Test func aPlaceBeforeAndBackAtAClauseStartIsWhereHeGoes() {
        let r = F.read("Glacier and back")
        #expect(r.destination?.value == "Glacier" && r.destination?.basis == .fromWords(.openClass))
        #expect(r.returns)
        #expect(r.returnToStart?.basis == .fromWords(.asWritten))
        #expect(r.unread.isEmpty)
        #expect(!r.couldNotReadAll)
        // An opener is never a place: "Home and back" reads only the way back.
        #expect(F.read("Home and back").destination == nil)
    }

    // MARK: Days

    @Test func nightsAreReadAsDaysFromHisWords() {
        let r = F.read("4 nights from Great Falls to Glacier")
        #expect(r.dayCount?.value == 5)
        #expect(r.dayCount?.basis == .fromWords(.daysFromNights(nights: 4, days: 5)))
        #expect(r.dayCount?.origin == .fromYourWords)
        #expect(r.wordsOf(r.dayCount) == "4 nights")
    }

    @Test func aCoupleIsTwoFromHisWords() {
        let days = F.read("a couple of days to Glacier")
        #expect(days.dayCount?.value == 2)
        #expect(days.dayCount?.basis == .fromWords(.coupleOfDays))
        #expect(days.destination?.value == "Glacier")
        let nights = F.read("a couple of nights to Glacier")
        #expect(nights.dayCount?.value == 3)
        #expect(nights.dayCount?.basis == .fromWords(.coupleOfNights))
    }

    @Test(arguments: [("60 days to Glacier", 60), ("59 nights to Glacier", 60), ("1 day to Glacier", 1), ("a day to Glacier", 1),
                      ("twenty one days to Glacier", 21), ("a 5-day trip to Glacier", 5), ("one week to Glacier", 7),
                      ("a 2-week trip to Glacier", 14)])
    func dayCountsInRange(_ text: String, _ days: Int) {
        let r = F.read(text)
        #expect(r.dayCount?.value == days)
        #expect(r.notes.isEmpty)
        #expect(r.destination?.value == "Glacier")
    }

    @Test(arguments: [("61 days to Glacier", "61 days"), ("60 nights to Glacier", "60 nights"), ("0 days to Glacier", "0 days"),
                      ("9 weeks to Glacier", "9 weeks")])
    func dayCountsOutOfRangeAreLeftOutNeverClamped(_ text: String, _ words: String) {
        let r = F.read(text)
        #expect(r.dayCount == nil)
        #expect(r.notes.count == 1)
        guard case .outOfRange(.days, let range)? = r.notes.first else { Issue.record("no out-of-range note"); return }
        #expect(r.words(range) == words)
    }

    @Test func twoCountsThatDisagreeAreADisputeAndNeitherIsRead() {
        let r = F.read("3 days to Glacier for 4 days")
        #expect(r.dayCount == nil)
        #expect(r.dispute(.days)?.candidates.map(\.value) == [.days(3), .days(4)])
        #expect(r.dispute(.days)?.candidates.map { r.wordsOf($0) } == ["3 days", "for 4 days"])
        #expect(r.unread.isEmpty)
        // Two that agree are read: "3 days and 2 nights".
        #expect(F.read("to Glacier, 3 days and 2 nights").dayCount?.value == 3)
    }

    // MARK: Budget, limit, lodging, interests, return

    @Test(arguments: [("hotels under 200 dollars", 20_000), ("a budget of $150 a night", 15_000), ("motels below $89.50 per night", 8_950),
                      ("a $200 a night budget", 20_000), ("lodging up to $120/night", 12_000)])
    func aBudgetWithItsSubjectIsRead(_ text: String, _ cents: Int) {
        let r = F.read("to Glacier, \(text)")
        #expect(r.nightlyBudgetCents?.value == cents)
        #expect(r.nightlyBudgetCents?.basis == .fromWords(.asWritten))
        #expect(r.unread.isEmpty)
    }

    @Test(arguments: [("$200 a night", 20_000), ("under $1 a night", 100), ("under $5,000 a night", 500_000)])
    func aBareNightlyFigureIsABudget(_ text: String, _ cents: Int) {
        let r = F.read("to Glacier, \(text)")
        #expect(r.nightlyBudgetCents?.value == cents)
        #expect(r.nightlyBudgetCents?.basis == .fromWords(.asWritten))
        #expect(r.unread.isEmpty)
    }

    @Test(arguments: ["dinner under $50 a night", "hotels under $100 per person", "hotels under $500 for the week", "parking under $20 a night"])
    func aFigureInAClauseWithAWordNotReadIsNoBudget(_ text: String) {
        let r = F.read("to Glacier, \(text)")
        #expect(r.nightlyBudgetCents == nil)
        #expect(!r.unread.isEmpty)
    }

    @Test(arguments: [("a budget of $200 a night for food", ["budget of $200 a night"]),
                      ("a budget of $50 a night for gas", ["budget of $50 a night for gas"])])
    func aFigureForSomethingElseIsNoLodgingBudget(_ text: String, _ unread: [String]) {
        let r = F.read("to Glacier, \(text)")
        #expect(r.nightlyBudgetCents == nil)
        #expect(r.unreadWords == unread)
    }

    @Test(arguments: ["hotels under $200 for us", "hotels under $200 a night for the trip", "hotels under $200 a night for 3 nights"])
    func aStayOrAnyoneAfterForKeepsTheBudget(_ text: String) {
        #expect(F.read("to Glacier, \(text)").nightlyBudgetCents?.value == 20_000)
    }

    @Test func aKindOfLodgingIsStillReadWhenItsFigureIsNot() {
        let r = F.read("to Glacier, hotels under $100 per person")
        #expect(r.nightlyBudgetCents == nil)
        #expect(r.lodgingKinds == [.hotel])
        #expect(r.unreadWords == ["under $100 per person"])
    }

    @Test(arguments: ["a budget of $150", "200 dollars total", "$600 for the trip"])
    func aTotalIsNotedAndNeverDivided(_ text: String) {
        let r = F.read("to Glacier, \(text)")
        #expect(r.nightlyBudgetCents == nil)
        guard case .notUsed(.budget, let range)? = r.notes.first else { Issue.record("no total note"); return }
        #expect(r.words(range) == text)
        #expect(r.unread.isEmpty)
    }

    @Test(arguments: ["under $0.99 a night", "under $5,000.01 a night", "under $200.005 a night"])
    func budgetsOutOfRangeOrTooPreciseAreLeftOut(_ text: String) {
        let r = F.read("to Glacier, \(text)")
        #expect(r.nightlyBudgetCents == nil)
        #expect(r.notes.count == 1)
        guard case .outOfRange(.budget, let range)? = r.notes.first else { Issue.record("no out-of-range note"); return }
        #expect(r.words(range) == text)
    }

    @Test(arguments: [("no more than 6 hours of driving a day", 360), ("at most 16 h a day", 960), ("8 hours a day", 480),
                      ("1 hour a day", 60), ("driving max 7 hours", 420)])
    func drivingLimits(_ text: String, _ minutes: Int) {
        let r = F.read("to Glacier, \(text)")
        #expect(r.drivingLimitMinutes?.value == minutes)
        #expect(r.unread.isEmpty)
    }

    @Test func aLimitOverSixteenHoursIsLeftOut() {
        let r = F.read("to Glacier, max 17 hours a day")
        #expect(r.drivingLimitMinutes == nil)
        guard case .outOfRange(.drivingLimit, let range)? = r.notes.first else { Issue.record("no out-of-range note"); return }
        #expect(r.words(range) == "max 17 hours a day")
    }

    @Test func lodgingKinds() {
        #expect(F.read("to Glacier, camping and RV parks").lodgingKinds == [.campground, .rvPark])
        #expect(F.read("to Glacier staying in a motel").lodgingKinds == [.motel])
        // A singular inside a place's name is the place: Many Glacier Hotel.
        let hotel = F.read("to Many Glacier Hotel")
        #expect(hotel.destination?.value == "Many Glacier Hotel")
        #expect(hotel.lodgingKinds.isEmpty)
    }

    @Test func interests() {
        #expect(F.read("to Glacier to see sights, food and scenic drives").interests == [.sights, .food, .scenicDrives])
        #expect(F.read("to Glacier with photo spots").interests == [.photo])
    }

    @Test(arguments: ["to Glacier and back", "round trip to Glacier", "to Glacier, a loop", "to Glacier and back home", "to Glacier there and back"])
    func returnsToTheStart(_ text: String) {
        let r = F.read(text)
        #expect(r.returns)
        #expect(r.destination?.value == "Glacier")
        #expect(r.unread.isEmpty)
    }

    // MARK: Places

    @Test func aViaList() {
        let r = F.read("from Great Falls to Spokane via Missoula, Coeur d'Alene and Wallace")
        #expect(r.destination?.value == "Spokane")
        #expect(r.via.map(\.value) == ["Missoula", "Coeur d'Alene", "Wallace"])
        #expect(r.unread.isEmpty)
    }

    @Test func atMostEightPlacesOnTheWay() {
        let r = F.read("from Great Falls to Bozeman via Belt, Stanford, Lewistown, Roundup, Billings, Laurel, Columbus, Big Timber and Livingston")
        #expect(r.via.count == 8)
        #expect(r.via.last?.value == "Big Timber")
        #expect(r.notes == [.tooMany(.via, kept: 8)])
    }

    @Test(arguments: [("Great Falls to Glacier", "Great Falls", "Glacier"), ("Great Falls \u{2192} Glacier", "Great Falls", "Glacier"),
                      ("from Great Falls - Glacier", "Great Falls", "Glacier"), ("to Glacier from Great Falls", "Great Falls", "Glacier")])
    func routeForms(_ text: String, _ origin: String, _ destination: String) {
        let r = F.read(text)
        #expect(r.origin?.value == origin)
        #expect(r.destination?.value == destination)
        #expect(r.unread.isEmpty)
    }

    @Test func aLaterToMovesTheEarlierDestinationOnTheWay() {
        let r = F.read("from Great Falls to Missoula to Spokane")
        #expect(r.via.map(\.value) == ["Missoula"])
        #expect(r.destination?.value == "Spokane")
    }

    @Test func placesWhoseNamesHoldKeywords() {
        let forks = F.read("from Three Forks to Sunrise Point")
        #expect(forks.origin?.value == "Three Forks")
        #expect(forks.destination?.value == "Sunrise Point")
        #expect(forks.dayCount == nil)
        #expect(forks.wishes.isEmpty)
        #expect(F.read("to Going-to-the-Sun Road").destination?.value == "Going-to-the-Sun Road")
        let mary = F.read("from St. Mary to Two Medicine")
        #expect(mary.origin?.value == "St. Mary")
        #expect(mary.destination?.value == "Two Medicine")
        let harbor = F.read("to Friday Harbor")
        #expect(harbor.destination?.value == "Friday Harbor")
        #expect(harbor.startDay == nil)
    }

    @Test func aStateAfterACommaBelongsToThePlace() {
        let r = F.read("from Great Falls, MT to Coeur d'Alene, Idaho")
        #expect(r.origin?.value == "Great Falls, MT")
        #expect(r.destination?.value == "Coeur d'Alene, Idaho")
        // "in" in small letters is a word, not Indiana: "Glacier, in" would be wrong.
        let days = F.read("to Glacier, in 3 days")
        #expect(days.destination?.value == "Glacier")
        #expect(days.dayCount?.value == 3)
        let camry = F.read("to Glacier, in my Camry")
        #expect(camry.destination?.value == "Glacier")
        #expect(camry.vehicleID?.value == F.camry.id)
    }

    // MARK: Light and days of the trip

    @Test func lightWords() {
        let golden = F.read("to Glacier, golden hour at Lake McDonald")
        #expect(golden.wishes.first?.window.value == .goldenEvening)
        #expect(golden.wishes.first?.window.basis == .fromWords(.eveningGoldenHour))   // no morning or evening word
        let blue = F.read("to Glacier, blue hour at Lake McDonald")
        #expect(blue.wishes.first?.window.value == .blueEvening)
        #expect(blue.wishes.first?.window.basis == .fromWords(.eveningBlueHour))
        let blueMorning = F.read("to Glacier, blue hour at Lake McDonald the second morning")
        #expect(blueMorning.wishes.first?.window.value == .blueMorning)
        #expect(blueMorning.wishes.first?.window.basis == .fromWords(.asWritten))
        #expect(blueMorning.wishes.first?.day?.value == .day(2))
        let goldenMorning = F.read("to Glacier, golden hour at Lake McDonald the first morning")
        #expect(goldenMorning.wishes.first?.window.value == .goldenMorning)
        let milkyWay = F.read("to Glacier, milky way over Logan Pass on the last night")
        #expect(milkyWay.wishes.first?.window.value == .night)
        #expect(milkyWay.wishes.first?.place.value == "Logan Pass")
        #expect(milkyWay.wishes.first?.day?.value == .last)
        let saturday = F.read("to Glacier, sunset at Wild Goose Island on Saturday")
        #expect(saturday.wishes.first?.window.value == .goldenEvening)
        #expect(saturday.wishes.first?.place.value == "Wild Goose Island")
        #expect(saturday.wishes.first?.day?.value == .weekday(7))
        #expect(saturday.startDay == nil)
    }

    @Test func aDayReferenceBeforeTheLight() {
        let r = F.read("to Glacier, on day 2 sunrise at Logan Pass")
        #expect(r.wishes.first?.day?.value == .day(2))
        #expect(r.wishes.first?.place.value == "Logan Pass")
        #expect(r.unread.isEmpty)
    }

    @Test func aWeekdayIsCheckedAgainstTheTripsDays() {
        let r = F.read("3 days to Glacier, sunset at Wild Goose Island on Saturday")
        #expect(r.problems.isEmpty)   // no start date yet: nothing to check against
        // Thu 2027-06-10 + 3 days holds Saturday (index 2); Sun 2027-06-13 + 3 days does not.
        #expect(TripReading.dayIndex(.weekday(7), dayCount: 3, startDay: F.day("2027-06-10")) == 2)
        #expect(r.openProblems(dayCount: 3, startDay: F.day("2027-06-10")).isEmpty)
        #expect(r.openProblems(dayCount: 3, startDay: F.day("2027-06-13")) == [.weekdayNotInTrip(weekday: 7)])
    }

    @Test func atMostSixWishes() {
        let r = F.read("to Glacier, sunrise at Apgar, sunset at Avalanche Lake, sunrise at Bowman Lake, sunset at Polebridge, "
                       + "sunrise at Two Medicine, sunset at Many Glacier, sunrise at Logan Pass")
        #expect(r.wishes.count == 6)
        #expect(r.wishes.last?.place.value == "Many Glacier")
        #expect(r.notes == [.tooMany(.wish, kept: 6)])
    }

    // MARK: Dates

    @Test func startDates() {
        let friday = F.read("to Glacier leaving Friday")
        #expect(friday.startDay?.value == F.day("2027-05-07"))
        #expect(friday.startDay?.basis == .fromWords(.openDate(F.day("2027-05-07"))))
        let withYear = F.read("to Glacier on June 12, 2027")
        #expect(withYear.startDay?.value == F.day("2027-06-12"))
        #expect(withYear.startDay?.basis == .fromWords(.asWritten))
        #expect(F.read("starting 2027-06-12 to Glacier").startDay?.basis == .fromWords(.asWritten))
        let bare = F.read("to Glacier June 12")
        #expect(bare.destination?.value == "Glacier")
        #expect(bare.startDay?.value == F.day("2027-06-12"))
    }

    // MARK: The vehicle: his Garage's names only

    @Test func vehicles() {
        let camry = F.read("to Glacier in my Camry")
        #expect(camry.vehicleID?.value == F.camry.id)
        #expect(camry.vehicleID?.basis == .fromWords(.openClass))
        #expect(camry.wordsOf(camry.vehicleID) == "Camry")
        #expect(camry.destination?.value == "Glacier")
        #expect(F.read("to Glacier taking the Camry").vehicleID?.value == F.camry.id)
        // "in the Camry" naming his vehicle is his vehicle, from his words.
        let the = F.read("to Glacier in the Camry")
        #expect(the.vehicleID?.value == F.camry.id && the.destination?.value == "Glacier" && the.unread.isEmpty)
        let toyota = F.read("to Glacier in our Toyota")
        guard case .several(let words, let ids)? = toyota.vehicle else { Issue.record("not several"); return }
        #expect(toyota.words(words) == "Toyota")
        #expect(ids == [F.camry.id, F.tacoma.id])
        let subaru = F.read("to Glacier in my Subaru")
        guard case .notInGarage(let missing)? = subaru.vehicle else { Issue.record("not missing"); return }
        #expect(subaru.words(missing) == "Subaru")
        let car = F.read("to Glacier in my car")
        #expect(car.vehicle == nil)
        #expect(car.unread.isEmpty)
        let wife = F.read("to Glacier with my wife")
        #expect(wife.vehicle == nil)
        #expect(wife.unreadWords == ["wife"])
        // With an empty Garage nothing matches: "in my Camry" is said to be missing, never invented.
        let noGarage = F.read("to Glacier in my Camry", garage: [])
        #expect(noGarage.destination?.value == "Glacier")
        guard case .notInGarage(let none)? = noGarage.vehicle else { Issue.record("not missing"); return }
        #expect(noGarage.words(none) == "Camry")
    }

    @Test func wordsNobodyUnderstoodAreKept() {
        let r = F.read("5 days around Montana")
        #expect(r.dayCount?.value == 5)
        #expect(r.unreadWords == ["around Montana"])
        #expect(r.couldNotReadAll)
        // After a length of stay, "in PLACE" is where he goes.
        #expect(F.read("5 days in Montana").destination?.value == "Montana")
    }
}
