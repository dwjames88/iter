import Foundation
import Testing
@testable import IterTripAI
import IterModel

/// Words the floor and the checked model never read as something else: an opener is no start, a place named like his
/// vehicle is no vehicle, a negated clause is no request, and two readings of his that disagree are a dispute. The floor may
/// refuse, or read a value from his words, shown with Change. Today is Saturday 2027-05-01.
@Suite("Words never read as something else")
struct TripAISentenceRefusalTests {
    typealias F = SentenceFixture
    typealias W = TripSentenceDTO.Wish

    private func day(_ iso: String) -> LocalDay { F.day(iso) }
    private func garage(plus name: String, id: Int) -> [GarageName] {
        F.garage + [GarageName(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", id))!, name: name)]
    }
    private func check(_ text: String, _ dto: TripSentenceDTO, garage: [GarageName] = SentenceFixture.garage) -> TripReading {
        TripSentenceValidator.reading(from: dto, basic: F.read(text, garage: garage), garage: garage, dates: F.may1)
    }
    private func drop(_ field: DraftField, _ said: DroppedValue, _ reason: ModelDrop.Reason) -> ModelDrop {
        ModelDrop(field: field, said: said, reason: reason)
    }

    // MARK: A capital at a sentence's start is not a name

    @Test(arguments: [("Return to Glacier for 3 days with hotels under $200", "Glacier"), ("Back to Glacier for a long weekend", "Glacier"),
                      ("Off to Glacier on Friday", "Glacier"), ("Vacation to Glacier, 4 days", "Glacier"), ("Down to Moab for 3 days", "Moab"),
                      ("Up to Glacier for 3 days", "Glacier"), ("Escape to Moab, 3 days", "Moab"), ("Home to Glacier and back", "Glacier"),
                      ("We love Montana. Return to Glacier for 3 days.", "Glacier")])
    func anOpenerIsNeverWhereHeStarts(_ text: String, _ destination: String) {
        let r = F.read(text)
        #expect(r.origin == nil)
        #expect(r.dispute(.origin) == nil)
        #expect(r.destination?.value == destination)
    }

    @Test func anOpenerLeftUnreadLeavesTheCountRead() {
        let r = F.read("Down to Moab for 3 days")
        #expect(r.unreadWords == ["Down"])
        #expect(r.dayCount?.value == 3 && r.dayCount?.basis == .fromWords(.asWritten))
        #expect(F.read("Escape to Moab, 3 days").dayCount?.basis == .fromWords(.asWritten))
    }

    @Test func everyPlaceIsFromHisWords() {
        // An opener the floor never reads as a place is no second start.
        let weekend = F.read("Weekend to Moab from Denver")
        #expect(weekend.origin?.value == "Denver" && weekend.origin?.basis == .fromWords(.openClass))
        #expect(weekend.dispute(.origin) == nil && weekend.destination?.value == "Moab" && weekend.unreadWords == ["Weekend"])
        let seattle = F.read("Seattle to Portland")
        #expect(seattle.origin?.value == "Seattle" && seattle.origin?.basis == .fromWords(.originAtSentenceStart))
        #expect(seattle.origin?.origin == .fromYourWords && seattle.destination?.origin == .fromYourWords)
        // Several capitalised words: still a place, still from his words.
        #expect(F.read("Salt Lake City to Truth or Consequences").origin?.basis == .fromWords(.openClass))
        #expect(F.read("3 days, Seattle to Portland").origin?.basis == .fromWords(.openClass))
    }

    // MARK: Two starts in his words

    @Test func twoStartsAreADisputeAndBothAreOfferedByName() throws {
        let gift = F.read("Great Falls to Glacier, a gift from Dad")
        #expect(gift.origin == nil && gift.destination?.value == "Glacier")
        let dad = try #require(gift.dispute(.origin))
        #expect(dad.candidates.map(\.value) == [.place("Great Falls"), .place("Dad")])
        #expect(dad.candidates.map { gift.wordsOf($0) } == ["Great Falls", "Dad"])
        let leaving = F.read("Glacier to Spokane, leaving from Great Falls")
        #expect(leaving.origin == nil && leaving.destination?.value == "Spokane")
        #expect(leaving.dispute(.origin)?.candidates.map(\.value) == [.place("Glacier"), .place("Great Falls")])
    }

    @Test func theModelCannotSettleADispute() {
        let r = check("Glacier to Spokane, leaving from Great Falls", TripSentenceDTO(origin: "Great Falls", destination: "Spokane"))
        #expect(r.origin == nil)
        #expect(r.dispute(.origin) != nil)
        #expect(r.droppedFromModel == [drop(.origin, .text("Great Falls"), .differsFromYourWords(nil))])
    }

    // MARK: A place that shares a Garage model's name

    @Test(arguments: ["3 days in Tacoma", "a night in Tacoma then on to Olympia", "Stay in Tacoma for 2 nights", "a weekend in Tacoma",
                      "2 days in Tacoma, then Seattle", "to Glacier with Tacoma friends"])
    func aPlaceNamedLikeHisTacomaIsNotHisTacoma(_ text: String) {
        #expect(F.read(text).vehicle == nil)
    }

    @Test func modelNamesThatArePlaces() {
        #expect(F.read("3 days in Sedona", garage: garage(plus: "2019 Kia Sedona", id: 3)).vehicle == nil)
        #expect(F.read("a week in Santa Fe, then Taos", garage: garage(plus: "2022 Hyundai Santa Fe AWD", id: 4)).vehicle == nil)
        // After a length of stay or a stay word, "in the X" is a place, read as the destination, never his vehicle.
        let yukon = F.read("a week in the Yukon", garage: garage(plus: "2021 GMC Yukon 4WD", id: 5))
        #expect(yukon.vehicle == nil && yukon.destination?.value == "the Yukon" && yukon.dayCount?.value == 7 && yukon.unread.isEmpty)
        let camping = F.read("camping in the Sierra for 4 days", garage: garage(plus: "2020 GMC Sierra 1500", id: 6))
        #expect(camping.vehicle == nil && camping.destination?.value == "the Sierra")
        // Anywhere else, "in the X" naming his vehicle is his vehicle, from his words, with Change.
        let sierra = F.read("to Mammoth in the Sierra", garage: garage(plus: "2020 GMC Sierra 1500", id: 6))
        #expect(sierra.vehicleID?.basis == .fromWords(.openClass) && sierra.destination?.value == "Mammoth" && sierra.unread.isEmpty)
        // "taking the …", "in my …" name his vehicle, from his words.
        let taking = F.read("to Glacier taking the Tacoma")
        #expect(taking.vehicleID?.value == F.tacoma.id && taking.vehicleID?.basis == .fromWords(.openClass))
        #expect(F.read("to Glacier in my Tacoma").vehicleID?.value == F.tacoma.id)
    }

    // MARK: A bare number is a price only when nothing follows it in its clause

    @Test(arguments: ["campgrounds under 5000 feet", "hotels under 4 stars", "campsites below 3000 ft", "hotels under 100 feet from the lake"])
    func aFigureWithAnythingAfterItIsNoPrice(_ text: String) {
        #expect(F.read("to Glacier, \(text)").nightlyBudgetCents == nil)
    }

    @Test func aBareFigureAtTheClausesEndWithALodgingWordIsAPrice() {
        let motels = F.read("to Glacier, motels under 60")
        #expect(motels.nightlyBudgetCents?.value == 6_000 && motels.nightlyBudgetCents?.basis == .fromWords(.asWritten))
        #expect(F.read("to Glacier, motels under 60 a night").nightlyBudgetCents?.value == 6_000)
    }

    // MARK: A negated clause is never read as its opposite

    @Test(arguments: ["to Glacier, not via Missoula", "to Glacier but not through Missoula", "to Glacier, no hotels",
                      "to Glacier, no sunrise at Logan Pass", "to Glacier, skip sunrise at Logan Pass", "to Glacier without the Camry"])
    func aNegatedClauseIsLeftUnread(_ text: String) {
        let r = F.read(text)
        #expect(r.destination?.value == "Glacier")
        #expect(r.via.isEmpty && r.lodgingKinds.isEmpty && r.wishes.isEmpty && r.vehicle == nil)
        #expect(!r.unread.isEmpty)
    }

    @Test func noMoreThanAndNotMoreThanStayLeads() {
        #expect(F.read("to Glacier, no more than 6 hours a day").drivingLimitMinutes?.value == 360)
        #expect(F.read("to Glacier, hotels not more than $150 a night").nightlyBudgetCents?.value == 15_000)
    }

    // MARK: An open last day is read on or after the start

    @Test(arguments: [("leave Friday after work, back Sunday", "2027-05-07", "2027-05-09"),
                      ("to Glacier leaving Friday, home Sunday", "2027-05-07", "2027-05-09"),
                      ("to Glacier leaving Friday through Sunday", "2027-05-07", "2027-05-09"),
                      ("to Glacier from Friday to Sunday", "2027-05-07", "2027-05-09"),
                      ("to Glacier between Friday and Sunday", "2027-05-07", "2027-05-09"),
                      ("to Glacier leaving June 12, back by the 15th", "2027-06-12", "2027-06-15"),
                      ("to Glacier leaving the 28th to the 3rd", "2027-05-28", "2027-06-03")])
    func anOpenEndFollowsTheStart(_ text: String, _ start: String, _ last: String) {
        let r = F.read(text)
        #expect(r.startDay?.value == day(start) && r.startDay?.basis == .fromWords(.openDate(day(start))))
        #expect(r.endDay?.value == day(last) && r.endDay?.basis == .fromWords(.openDate(day(last))))
        #expect(r.dayCount?.value == day(start).days(until: day(last)) + 1 && r.dayCount?.basis == .fromWords(.fromDates))
        #expect(r.notes.isEmpty)
    }

    @Test(arguments: [("leaving Friday, back Friday", "2027-05-07", "2027-05-14", 8),
                      ("to Glacier from Friday to Friday", "2027-05-07", "2027-05-14", 8)])
    func anOpenEndOnTheStartsWeekdayIsAWeekLater(_ text: String, _ start: String, _ last: String, _ count: Int) {
        let r = F.read(text)
        #expect(r.startDay?.value == day(start))
        #expect(r.endDay?.value == day(last) && r.endDay?.basis == .fromWords(.openDate(day(last))))
        #expect(r.dayCount?.value == count && r.dayCount?.origin == .fromYourWords)
    }

    @Test func backHomeByADateIsHisLastDayNeverAStart() {
        let by = F.read("to Glacier leaving June 12, back home by June 15")
        #expect(by.startDay?.value == day("2027-06-12") && by.endDay?.value == day("2027-06-15"))
        #expect(by.dispute(.startDate) == nil && by.unread.isEmpty)
        let on = F.read("to Glacier and back home on Sunday")
        #expect(on.returns && on.startDay == nil)
        #expect(on.unreadWords == ["on Sunday"])
    }

    @Test func datesThatCannotBeOneTripGiveNoLastDay() {
        let r = F.read("to Glacier leaving June 12, back by June 1")
        #expect(r.startDay?.value == day("2027-06-12"))
        #expect(r.endDay == nil)
        #expect(r.notes.isEmpty)
        #expect(r.unreadWords == ["back by June 1"])
    }

    // MARK: Disputes: his own words disagree, so neither is used

    @Test func twoDatesOrTwoCountsAreADispute() {
        let dates = F.read("to Glacier leaving June 12 or June 13")
        #expect(dates.startDay == nil)
        #expect(dates.dispute(.startDate)?.candidates.map(\.value) == [.date(day("2027-06-12")), .date(day("2027-06-13"))])
        let counts = F.read("Two days in Banff and three days in Jasper")
        #expect(counts.dayCount == nil && counts.dispute(.days)?.candidates.map(\.value) == [.days(2), .days(3)])
        let model = check("Glacier and back, 2 days in Banff and 3 days in Jasper", TripSentenceDTO(dayCount: 3))
        #expect(model.dayCount == nil)
        #expect(model.droppedFromModel == [drop(.days, .days(3), .differsFromYourWords(nil))])
    }

    // MARK: "or": a second value of the same kind is a second candidate

    @Test func anAlternativeAfterOrIsASecondCandidate() {
        let days = F.read("to Glacier for 3 days, or 4")
        #expect(days.dayCount == nil && days.dispute(.days)?.candidates.map(\.value) == [.days(3), .days(4)])
        #expect(days.unread.isEmpty)
        let budget = F.read("to Glacier, hotels under $200, or $250")
        #expect(budget.nightlyBudgetCents == nil && budget.dispute(.budget)?.candidates.map(\.value) == [.cents(20_000), .cents(25_000)])
        #expect(budget.lodgingKinds == [.hotel])
        let limit = F.read("to Glacier, max 6 hours a day, or 7")
        #expect(limit.dispute(.drivingLimit)?.candidates.map(\.value) == [.minutes(360), .minutes(420)])
        let start = F.read("to Glacier leaving tomorrow. Or maybe Friday.")
        #expect(start.dispute(.startDate)?.candidates.map(\.value) == [.date(day("2027-05-02")), .date(day("2027-05-07"))])
        let end = F.read("to Glacier leaving June 12, 2027, back June 15, 2027, or June 16, 2027")
        #expect(end.startDay?.value == day("2027-06-12") && end.endDay == nil && end.dayCount == nil)
        #expect(end.dispute(.endDate)?.candidates.map(\.value) == [.date(day("2027-06-15")), .date(day("2027-06-16"))])
    }

    @Test func twoDaysForOneWishAreADisputeForThatWish() throws {
        let r = F.read("to Glacier for 3 days, sunrise at Logan Pass on day 2, or day 3")
        #expect(r.dayCount?.value == 3)
        #expect(r.wishes.map(\.place.value) == ["Logan Pass"] && r.wishes.first?.day == nil)
        let dispute = try #require(r.wishDispute(0))
        #expect(dispute.field == .wish && dispute.wish == 0)
        #expect(dispute.candidates.map(\.value) == [.day(.day(2)), .day(.day(3))])
        #expect(dispute.candidates.map { r.wordsOf($0) } == ["on day 2", "day 3"])
        // The model cannot choose between them.
        let model = check("to Glacier for 3 days, sunrise at Logan Pass on day 2, or day 3",
                          TripSentenceDTO(wishes: [W(window: "goldenMorning", placeText: "Logan Pass", dayNumber: 3)]))
        #expect(model.wishes.first?.day == nil && model.wishDispute(0) != nil)
    }

    @Test func theModelNeverChoosesInADispute() {
        let r = check("to Glacier for 3 days, or 4", TripSentenceDTO(dayCount: 4))
        #expect(r.dayCount == nil && r.dispute(.days) != nil)
        #expect(r.droppedFromModel == [drop(.days, .days(4), .differsFromYourWords(nil))])
    }

    @Test func aBareSecondDayCarriesTheMonthItsWordsBorrow() throws {
        let r = F.read("to Glacier leaving June 12 or 13")
        let dispute = try #require(r.dispute(.startDate))
        #expect(dispute.candidates.map(\.value) == [.date(day("2027-06-12")), .date(day("2027-06-13"))])
        #expect(dispute.candidates.map { r.wordsOf($0) } == ["June 12", "June 12 or 13"])
    }

    // MARK: Two vehicles

    @Test func twoVehiclesAreADisputeWithBothCandidatesWhateverTheyAre() throws {
        let subaru = F.read("to Glacier in my Camry, taking my Subaru")
        #expect(subaru.vehicle == nil)
        #expect(subaru.dispute(.vehicle)?.candidates.map(\.value) == [.vehicle(F.camry.id), .vehicleWords("Subaru", ids: [])])
        let or = F.read("to Glacier in my Camry or my Subaru")
        #expect(or.vehicle == nil && or.unread.isEmpty)
        #expect(or.dispute(.vehicle)?.candidates.map(\.value) == [.vehicle(F.camry.id), .vehicleWords("Subaru", ids: [])])
        let camry2 = garage(plus: "2016 Toyota Camry XLE", id: 3)
        let two = F.read("to Glacier in my Camry, taking my Subaru", garage: camry2)
        let candidates = try #require(two.dispute(.vehicle)).candidates.map(\.value)
        #expect(candidates == [.vehicleWords("Camry", ids: [F.camry.id, camry2[2].id]), .vehicleWords("Subaru", ids: [])])
    }

    // MARK: Names that run on

    @Test func aCapitalisedNoInsideANameIsPartOfTheName() {
        #expect(F.read("to Point No Point and back").destination?.value == "Point No Point")
        #expect(F.read("to Glacier via Point No Point").via.map(\.value) == ["Point No Point"])
        // Lower case or at a clause's start it is still a negator.
        #expect(F.read("to Glacier, No hotels").lodgingKinds.isEmpty)
    }

    @Test func aVehicleNameThatRunsOnIsNotHisVehicle() {
        let santaFe = garage(plus: "2022 Hyundai Santa Fe AWD", id: 8)
        let trail = F.read("driving the Santa Fe Trail to Taos", garage: santaFe)
        #expect(trail.vehicle == nil && trail.destination?.value == "Taos")
        let bridge = F.read("taking the Tacoma Narrows Bridge to Gig Harbor")
        #expect(bridge.vehicle == nil && bridge.destination?.value == "Gig Harbor")
        #expect(F.read("to Glacier in my Tacoma").vehicleID?.value == F.tacoma.id)
    }

    // MARK: Words that change what a date means

    @Test(arguments: [("to Glacier, book on June 1, 2027", "book"), ("to Glacier, see you on June 12, 2027", "see")])
    func aVerbBeforeADateIsShown(_ text: String, _ verb: String) {
        #expect(F.read(text).unreadWords == [verb])
    }

    // MARK: A year alone

    @Test func aYearAloneSaysNothingAboutHisGarage() {
        let r = F.read("to Glacier in my 2019")
        #expect(r.vehicle == nil)
        #expect(r.unreadWords == ["in my 2019"])
        let model = check("Glacier and back in my 2019", TripSentenceDTO(vehicleWords: "my 2019"))
        #expect(model.droppedFromModel == [drop(.vehicle, .text("my 2019"), .notAVehicleName)])
    }

    // MARK: The model's answers

    @Test func aDateWordIsNeverAPlace() {
        let friday = check("Glacier and back by Friday", TripSentenceDTO(destination: "Friday"))
        #expect(friday.destination?.value == "Glacier")
        #expect(friday.droppedFromModel == [drop(.destination, .text("Friday"), .differsFromYourWords(.text("Glacier")))])
        let october = check("Plan a road trip from Denver to Moab for 4 days in October", TripSentenceDTO(via: ["October"]))
        #expect(october.via.isEmpty)
        #expect(october.droppedFromModel == [drop(.via, .text("October"), .differsFromYourWords(nil))])
    }

    @Test func aJoinedNameIsNeverSplit() {
        let split = check("Lewis and Clark Caverns to Bozeman", TripSentenceDTO(origin: "Lewis", via: ["Clark Caverns"]))
        #expect(split.origin == nil && split.via.isEmpty)
        #expect(split.droppedFromModel == [drop(.origin, .text("Lewis"), .partOfALongerName), drop(.via, .text("Clark Caverns"), .partOfALongerName)])
        let half = check("Lewis and Clark Caverns to Bozeman", TripSentenceDTO(origin: "Clark Caverns"))
        #expect(half.origin == nil)
        let whole = check("Lewis and Clark Caverns to Bozeman", TripSentenceDTO(origin: "Lewis and Clark Caverns"))
        #expect(whole.origin?.value == "Lewis and Clark Caverns" && whole.origin?.basis == .readByModel)
        #expect(whole.origin?.origin == .fromYourWords)
        let or = check("Glacier and back, Logan Pass or Many Glacier for sunrise", TripSentenceDTO(wishes: [W(window: "goldenMorning", placeText: "Many Glacier")]))
        #expect(or.wishes.isEmpty)
    }

    @Test func whatHeSaysNotToIsNeverKept() {
        let avoid = check("Glacier and back, avoid Missoula", TripSentenceDTO(destination: "Glacier", via: ["Missoula"]))
        #expect(avoid.via.isEmpty)
        #expect(avoid.droppedFromModel == [drop(.via, .text("Missoula"), .negatedInYourWords)])
        let not = check("Glacier and back, not via Missoula", TripSentenceDTO(via: ["Missoula"]))
        #expect(not.via.isEmpty)
    }

    @Test func theFloorsDateWordsAreNotNotedTwice() {
        let r = check("Glacier and back, leave Friday after work, back Sunday", TripSentenceDTO(startDateWords: "Friday"))
        #expect(r.startDay?.value == day("2027-05-07") && r.endDay?.value == day("2027-05-09"))
        #expect(r.notes.isEmpty)
    }

    @Test func aRoleTheModelGaveHisUnreadWordsIsFromHisWords() {
        let spokane = check("I love Spokane but let's go to Glacier", TripSentenceDTO(origin: "Spokane"))
        #expect(spokane.origin?.value == "Spokane")
        #expect(spokane.origin?.basis == .readByModel && spokane.origin?.origin == .fromYourWords)
        let far = check("Glacier and back, Spokane is too far", TripSentenceDTO(destination: "Glacier", via: ["Spokane"]))
        #expect(far.destination?.basis == .fromWords(.openClass) && far.via.first?.basis == .readByModel)
        let tacoma = check("4 days in Tacoma and back", TripSentenceDTO(destination: "Tacoma"))
        #expect(tacoma.destination?.value == "Tacoma" && tacoma.vehicle == nil)
        let comma = check("Glacier and back", TripSentenceDTO(destination: "Glacier,"))
        // The model's marks are dropped before his words are looked for.
        #expect(comma.destination?.value == "Glacier")
    }

    @Test func aLightStandsOnlyWithItsOwnPlace() {
        // With the clause as the whole sentence, "sunset" would reach Logan Pass.
        let r = check("Glacier and back, Logan Pass for a hike, Lake McDonald sunset", TripSentenceDTO(wishes: [W(window: "goldenEvening", placeText: "Logan Pass")]))
        #expect(r.wishes.isEmpty)
        #expect(r.droppedFromModel == [drop(.wish, .light(place: "Logan Pass"), .noLightInYourWords)])
    }
}
