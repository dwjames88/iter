import Foundation
import Testing
import IterAI
@testable import IterTripAI

// The corridor sentence: the floor reads the whole grammar with no model; the model's reading is kept only where his words
// support it.

private let planSentence = "good sights, food and photo spots between Great Falls and Glacier"

@Suite struct AlongCorridorFloor {
    /// The example sentence, read by the floor alone.
    @Test func thePlanSentenceReadsWithoutAModel() {
        let r = BasicCorridorParser.parse(planSentence)
        #expect(r.from == "Great Falls" && r.to == "Glacier" && r.kinds == [.sights, .food, .photo])
        #expect(r.namesARoute && r.countRead == nil && r.count == 8 && r.day == nil && r.maxDetourMinutes == nil)
    }

    /// His spelling and capitals stay; a place name ends at "on day"; "Park" inside a place name is not the Parks chip.
    @Test func aPlaceNameEndsAtADayAndKeepsItsWords() {
        let r = BasicCorridorParser.parse("Gas between Great Falls and Glacier National Park on day 1")
        #expect(r.from == "Great Falls" && r.to == "Glacier National Park" && r.day == 1 && r.kinds == [.fuel])
        let curly = BasicCorridorParser.parse("coffee from Coeur d’Alene to St. Regis")
        #expect(curly.from == "Coeur d’Alene" && curly.to == "St. Regis" && curly.kinds == [.food])
    }

    @Test func onTheWayAndAlongNameARoute() {
        let way = BasicCorridorParser.parse("gas stations on the way to Whitefish")
        #expect(way.from == nil && way.to == "Whitefish" && way.kinds == [.fuel] && way.namesARoute)
        let along = BasicCorridorParser.parse("lunch along Day 2's route")
        #expect(along.from == nil && along.to == nil && along.day == 2 && along.kinds == [.food] && along.namesARoute)
        let nothing = BasicCorridorParser.parse("gas on the second day")
        #expect(nothing.day == 2 && nothing.kinds == [.fuel] && !nothing.namesARoute)
    }

    @Test func aCountAndADetourAreRead() {
        let r = BasicCorridorParser.parse("3 gas stations from Libby to Sandpoint within 10 minutes")
        #expect(r.countRead == 3 && r.from == "Libby" && r.to == "Sandpoint" && r.maxDetourMinutes == 10 && r.kinds == [.fuel])
        #expect(BasicCorridorParser.parse("five places to eat no more than 20 min out of the way").countRead == 5)
        #expect(BasicCorridorParser.parse("five places to eat no more than 20 min out of the way").maxDetourMinutes == 20)
        #expect(BasicCorridorParser.parse("a viewpoint within an hour of the drive").maxDetourMinutes == 60)
        #expect(BasicCorridorParser.parse("rest areas half an hour off the route at most").maxDetourMinutes == 30)
        // A bare duration says nothing about a detour; "3 days" is not a count.
        #expect(BasicCorridorParser.parse("food, we drive 15 minutes").maxDetourMinutes == nil)
        #expect(BasicCorridorParser.parse("sights for 3 days").countRead == nil)
    }

    /// Out of range is unknown, never clamped: 30 rows is not read (the default 8 stands), 200 minutes is not a detour, day 61 is
    /// not a day.
    @Test func outOfRangeNumbersAreUnknown() {
        let r = BasicCorridorParser.parse("30 gas stations within 200 minutes on day 61")
        #expect(r.countRead == nil && r.count == 8 && r.maxDetourMinutes == nil && r.day == nil)
    }

    /// "rv park" is lodging, "park" alone is Parks; kinds keep his order, without repeats, at most six.
    @Test func theLongestPhraseWinsAndKindsKeepHisOrder() {
        #expect(BasicCorridorParser.parse("an RV park, then a park").kinds == [.lodging, .parks])
        let many = BasicCorridorParser.parse("photos, gas, lunch, hotels, museums, overlooks, parks, restrooms, gas")
        #expect(many.kinds == [.photo, .fuel, .food, .lodging, .sights, .viewpoints])
    }

    /// EV Chargers is its own kind (DESIGN 2.1); "gas" is Fuel for any trip.
    @Test func chargersAreTheirOwnKind() {
        let way = BasicCorridorParser.parse("EV chargers on the way to Whitefish")
        #expect(way.kinds == [.evChargers] && way.to == "Whitefish")
        #expect(BasicCorridorParser.parse("gas and a supercharger").kinds == [.fuel, .evChargers])
    }

    @Test func nothingReadIsEmpty() {
        #expect(BasicCorridorParser.parse("asdf").isEmpty)
        #expect(BasicCorridorParser.parse("").isEmpty)
    }
}

@Suite struct AlongCorridorModel {
    /// The example sentence the same with the model as without it.
    @Test func theModelsAgreeingReadingIsTheFloors() {
        let basic = BasicCorridorParser.parse(planSentence)
        let dto = CorridorRequestDTO(from: "Great Falls", to: "Glacier", kinds: ["sights", "food", "photo"])
        let r = CorridorRequestValidator.request(from: dto, userText: planSentence, basic: basic)
        #expect(r == basic)
    }

    /// The literal-occurrence check: an end the model names that is not in his words is dropped and shown.
    @Test func anEndNotInHisWordsIsDropped() {
        let text = "fuel somewhere past Choteau"
        let basic = BasicCorridorParser.parse(text)
        let r = CorridorRequestValidator.request(from: CorridorRequestDTO(from: "Choteau", to: "Augusta"), userText: text, basic: basic)
        #expect(r.from == "Choteau" && r.to == nil && r.droppedFromModel == ["Augusta"] && r.namesARoute)
    }

    /// The floor wins where it read something; the model's other reading is listed.
    @Test func theFloorWinsOnConflict() {
        let basic = BasicCorridorParser.parse(planSentence)
        let dto = CorridorRequestDTO(from: "Great Falls", to: "Glacier National Park", kinds: ["viewpoints"], count: 5)
        let r = CorridorRequestValidator.request(from: dto, userText: planSentence, basic: basic)
        #expect(r.to == "Glacier" && r.kinds == [.sights, .food, .photo] && r.ignoredModelKinds == [.viewpoints])
        #expect(r.countRead == nil && r.droppedFromModel == ["Glacier National Park", "5"])
    }

    /// A number is kept only when his words say it: "the second day" says 2; nothing says 5; "within an hour" says 60.
    @Test func aNumberMustBeInHisWords() {
        let text = "sights on the second day, a few of them, within an hour"
        var basic = BasicCorridorParser.parse(text)
        basic.day = nil
        basic.maxDetourMinutes = nil
        let r = CorridorRequestValidator.request(from: CorridorRequestDTO(kinds: ["sights"], count: 5, maxDetourMinutes: 60, day: 2),
                                                 userText: text, basic: basic)
        #expect(r.day == 2 && r.maxDetourMinutes == 60 && r.countRead == nil && r.droppedFromModel == ["5"])
    }

    /// The model fills only what the floor left empty, and only from the allowed choices.
    @Test func theModelFillsWhatTheFloorLeftEmpty() {
        let text = "somewhere nice to stop between Libby and Sandpoint"
        let basic = BasicCorridorParser.parse(text)
        #expect(basic.kinds.isEmpty)
        let r = CorridorRequestValidator.request(from: CorridorRequestDTO(kinds: ["viewpoints", "sights", "viewpoints", "spa"]), userText: text,
                                                 basic: basic)
        #expect(r.kinds == [.viewpoints, .sights] && r.from == "Libby" && r.to == "Sandpoint" && r.droppedFromModel.isEmpty)
        #expect(r.kindsFromModel && !basic.kindsFromModel)
    }

    /// No schema can carry a coordinate, and its keys are the DTO's coding keys.
    @Test func theSchemaHasNoCoordinateAndMatchesTheDTO() throws {
        #expect(!CorridorRequestDTO.aiSchema.mentionsCoordinates)
        guard case .object(_, _, let properties) = CorridorRequestDTO.aiSchema else { Issue.record("not an object"); return }
        let dto = CorridorRequestDTO(from: "a", to: "b", kinds: ["food"], count: 1, maxDetourMinutes: 2, day: 3)
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(dto)) as? [String: Any])
        #expect(Set(json.keys) == Set(properties.map(\.name)))
        #expect(Set(AlongKind.allCases.map(\.rawValue))
                == ["fuel", "food", "lodging", "sights", "viewpoints", "parks", "rest", "chargers", "photo"])
    }
}

/// The model cannot beat the validator with a number inside a place name, a party size, or an "end" that is only a kind.
@Suite struct AlongCorridorModelGuards {
    /// "Exit 12" and "Exit 20" are place names: neither is a day nor a detour, from the floor or from the model.
    @Test func aNumberInsideAPlaceNameIsNeverADayOrADetour() {
        let text = "3 gas stations between Exit 12 and Exit 20"
        let basic = BasicCorridorParser.parse(text)
        #expect(basic.from == "Exit 12" && basic.to == "Exit 20" && basic.countRead == 3 && basic.day == nil && basic.maxDetourMinutes == nil)
        let r = CorridorRequestValidator.request(from: CorridorRequestDTO(maxDetourMinutes: 20, day: 12), userText: text, basic: basic)
        #expect(r.day == nil && r.maxDetourMinutes == nil && r.countRead == 3 && r.droppedFromModel == ["20", "12"])
    }

    /// "the 2 of us" sizes his party: never a count, from the floor or from the model.
    @Test func aPartySizeIsNeverACount() {
        let text = "food for the 2 of us between Libby and Sandpoint"
        let basic = BasicCorridorParser.parse(text)
        #expect(basic.countRead == nil && basic.from == "Libby")
        let r = CorridorRequestValidator.request(from: CorridorRequestDTO(count: 2), userText: text, basic: basic)
        #expect(r.countRead == nil && r.droppedFromModel == ["2"])
        #expect(BasicCorridorParser.parse("2 people want food").countRead == nil)
        #expect(BasicCorridorParser.parse("4 gas stations for 2 people").countRead == 4)
    }

    /// "gas" occurs in his words but names no place; nor does "the way".
    @Test func anEndOfOnlyKindOrRouteWordsIsDropped() {
        let text = "gas on the way to Missoula"
        let basic = BasicCorridorParser.parse(text)
        #expect(basic.from == nil && basic.to == "Missoula")
        let r = CorridorRequestValidator.request(from: CorridorRequestDTO(from: "gas"), userText: text, basic: basic)
        #expect(r.from == nil && r.to == "Missoula" && r.droppedFromModel == ["gas"])
        let way = CorridorRequestValidator.request(from: CorridorRequestDTO(from: "the way"), userText: text, basic: basic)
        #expect(way.from == nil && way.droppedFromModel == ["the way"])
    }
}

/// Evidence is local, as in the trip sentence's reader: a number is a day, a count or a detour only with
/// its own word beside it ("day 2", "3 gas stations", "within 10 minutes"); a number in a road's name never is, for the floor or the
/// model. "US" and "I" count as road words only as he types them, in capitals.
@Suite struct AlongCorridorRoadNames {
    private func read(_ text: String, _ dto: CorridorRequestDTO) -> CorridorRequest {
        CorridorRequestValidator.request(from: dto, userText: text, basic: BasicCorridorParser.parse(text))
    }

    /// Two sentences that name a road by its number.
    @Test func aRoadNumberIsNeverADayOrACountOrALimit() {
        let us2 = read("gas stations along US 2", CorridorRequestDTO(count: 2, day: 2))
        #expect(us2.day == nil && us2.countRead == nil && us2.droppedFromModel == ["2", "2"] && us2.kinds == [.fuel])
        let i90 = read("find 2 gas stations along I 90", CorridorRequestDTO(maxDetourMinutes: 90))
        #expect(i90.countRead == 2 && i90.maxDetourMinutes == nil && i90.droppedFromModel == ["90"])
    }

    /// Ten more: a road number the model offers as a figure is refused and listed.
    @Test(arguments: [
        ("food near Highway 12", CorridorRequestDTO(day: 12), "12"),
        ("coffee on Route 66", CorridorRequestDTO(maxDetourMinutes: 66), "66"),
        ("3 gas stations off Exit 12", CorridorRequestDTO(day: 12), "12"),
        ("lunch near mile 40", CorridorRequestDTO(maxDetourMinutes: 40), "40"),
        ("rest areas along SR 20", CorridorRequestDTO(maxDetourMinutes: 20), "20"),
        ("food on County Road 12 on day 2", CorridorRequestDTO(count: 12), "12"),
        ("hotels near Hwy 2 for 2 nights", CorridorRequestDTO(count: 2), "2"),
        // A road number right before a kind: without the road-number skip the floor itself reads these as counts.
        ("US 2 gas stations", CorridorRequestDTO(count: 2), "2"),
        ("I 5 rest areas", CorridorRequestDTO(count: 5), "5"),
        ("Exit 12 gas stations", CorridorRequestDTO(count: 12), "12"),
    ])
    func theModelCannotReadARoadNumber(_ text: String, _ dto: CorridorRequestDTO, _ dropped: String) {
        let r = read(text, dto)
        #expect(r.droppedFromModel == [dropped])
        #expect(r.maxDetourMinutes == nil && r.countRead != Int(dropped) && r.day != Int(dropped))
    }

    /// The floor alone: a road number right before a kind is still a name. Without the road-number skip it reads 2, 5 and 12 here,
    /// since a count needs only a kind or a count noun ahead. "us" typed in lower case is a pronoun and keeps its count.
    @Test func aRoadNumberBeforeAKindIsNotACount() {
        let us2 = BasicCorridorParser.parse("US 2 gas stations")
        #expect(us2.countRead == nil && us2.kinds == [.fuel])
        let i5 = BasicCorridorParser.parse("I 5 rest areas")
        #expect(i5.countRead == nil && i5.kinds == [.restAreas])
        #expect(BasicCorridorParser.parse("Exit 12 gas stations").countRead == nil)
        #expect(BasicCorridorParser.parse("give us 2 gas stations").countRead == 2)
    }

    /// And what stays a figure: a count beside its noun, a limit beside its unit, a day beside "day", whatever road is named.
    @Test func aFigureWithItsOwnWordStillReads() {
        #expect(BasicCorridorParser.parse("3 gas stations off Exit 12").countRead == 3)
        #expect(BasicCorridorParser.parse("food on County Road 12 on day 2").day == 2)
        #expect(BasicCorridorParser.parse("give us 3 gas stations").countRead == 3)
        let i90 = BasicCorridorParser.parse("chargers along I-90 within 15 minutes")
        #expect(i90.maxDetourMinutes == 15 && i90.kinds == [.evChargers])
        #expect(BasicCorridorParser.parse("5 places to eat along US-2").countRead == 5)
        #expect(BasicCorridorParser.parse("hotels near Hwy 2 for 2 nights").countRead == nil)
    }
}
