import Foundation
import IterAI
import IterDiscovery

/// What he asked for along a route. His words and choices only: no coordinate, nothing from Apple.
public struct CorridorRequest: Hashable, Sendable {
    /// The ends he named, as he wrote them (a leading "the" dropped).
    public var from: String?
    public var to: String?
    /// The chips his words name, in his order, at most `maximumKinds`.
    public var kinds: [AlongKind]
    /// How many rows he asked for, when he gave a number in 1…20; `count` is the default without one.
    public var countRead: Int?
    /// The longest detour he accepts, in minutes, 1…120.
    public var maxDetourMinutes: Int?
    /// The day he named, as he numbers it (Day 1 is the first), 1…60.
    public var day: Int?
    /// His words name a route: "between … and …", "from … to …", "on the way to …" or "along". Find's Ask Iter row uses it.
    public var namesARoute: Bool
    /// What the model read that his words do not support, kept to be shown, since the model never supplies a number his words do
    /// not contain: a place not in his words, a number he did not say, or a reading where the floor read something else.
    public var droppedFromModel: [String]
    /// Kinds the model chose where the floor had read kinds of its own (the floor wins).
    public var ignoredModelKinds: [AlongKind]
    /// The kinds are the model's, because his words named none: shown as the model's reading.
    public var kindsFromModel: Bool

    public static let defaultCount = 8
    public static let maximumKinds = 6
    public static let counts = 1...20
    public static let detourMinutes = 1...120
    public static let days = 1...60

    public init(from: String? = nil, to: String? = nil, kinds: [AlongKind] = [], countRead: Int? = nil, maxDetourMinutes: Int? = nil,
                day: Int? = nil, namesARoute: Bool = false, droppedFromModel: [String] = [], ignoredModelKinds: [AlongKind] = [],
                kindsFromModel: Bool = false) {
        self.from = from
        self.to = to
        self.kinds = kinds
        self.countRead = countRead
        self.maxDetourMinutes = maxDetourMinutes
        self.day = day
        self.namesARoute = namesARoute
        self.droppedFromModel = droppedFromModel
        self.ignoredModelKinds = ignoredModelKinds
        self.kindsFromModel = kindsFromModel
    }

    public var count: Int { countRead ?? Self.defaultCount }
    /// Nothing was read.
    public var isEmpty: Bool { from == nil && to == nil && kinds.isEmpty && countRead == nil && maxDetourMinutes == nil && day == nil && !namesARoute }
}

/// The model's view of a corridor sentence: strings and integers only, so it can carry no coordinate (`mentionsCoordinates` is
/// false, a test). Its only `Codable` type, because it is the model's answer; it holds his words and nothing from Apple.
public struct CorridorRequestDTO: AIGenerable, Hashable {
    public var from: String?
    public var to: String?
    public var kinds: [String]
    public var count: Int?
    public var maxDetourMinutes: Int?
    public var day: Int?

    public init(from: String? = nil, to: String? = nil, kinds: [String] = [], count: Int? = nil, maxDetourMinutes: Int? = nil, day: Int? = nil) {
        self.from = from
        self.to = to
        self.kinds = kinds
        self.count = count
        self.maxDetourMinutes = maxDetourMinutes
        self.day = day
    }

    public static var aiSchema: AISchema {
        .object(name: "CorridorRequest", description: "What a traveller wants to find along a drive.", properties: [
            AIProperty("from", .string(description: "Where the drive starts, copied from the user's words."), optional: true),
            AIProperty("to", .string(description: "Where the drive ends, copied from the user's words."), optional: true),
            AIProperty("kinds", .array(of: .string(choices: AlongKind.allCases.map(\.rawValue)), description: "The kinds of stop wanted.",
                                       maxCount: CorridorRequest.maximumKinds)),
            AIProperty("count", .integer(description: "How many places the user asked for.", range: CorridorRequest.counts), optional: true),
            AIProperty("maxDetourMinutes", .integer(description: "The longest detour the user accepts, in minutes, only if they said one.",
                                                    range: CorridorRequest.detourMinutes), optional: true),
            AIProperty("day", .integer(description: "The trip day the user named, 1 for the first day.", range: CorridorRequest.days), optional: true),
        ])
    }

    /// The instructions a caller gives the model with this schema (temperature 0, one attempt, as `QueryPlanner` does).
    public static let instructions = """
    You read a request for stops along a drive. Fields: from, to, kinds, count, maxDetourMinutes, day. Rules:
    - from and to are place names copied from the user's words. Omit them if the user named none.
    - kinds must be chosen from the allowed values only.
    - Never output coordinates, latitudes, longitudes or distances. Give a number only if the user said it.
    """
}

/// The rule-based reading, which handles the whole grammar with no model, so it works where the on-device model does not.
public enum BasicCorridorParser {
    public static func parse(_ text: String) -> CorridorRequest { reading(text).request }

    /// The reading and which of his tokens the ends took (a number inside a place name, "Exit 12", is never a day, a count or a
    /// detour), for the validator in this file.
    fileprivate static func reading(_ text: String) -> (request: CorridorRequest, tokens: [CorridorToken], used: Set<Int>) {
        let tokens = CorridorToken.make(text)
        var used = Set<Int>()
        var request = CorridorRequest()

        // Ends: "between X and Y", "from X to Y", "on the/my/our way [from X] to Y"; "along" only says a route is meant.
        if let between = tokens.firstIndex(where: { !$0.isBreak && $0.word == "between" }),
           let x = placeRun(tokens, from: between + 1, endingAt: ["and"]), tokens.indices.contains(x.upperBound),
           tokens[x.upperBound].word == "and", let y = placeRun(tokens, from: x.upperBound + 1, endingAt: []) {
            request.from = words(text, tokens, x)
            request.to = words(text, tokens, y)
            used.formUnion(between..<y.upperBound)
        } else if let way = wayIndex(tokens) {
            var next = way.upperBound
            if tokens.indices.contains(next), tokens[next].word == "from", let x = placeRun(tokens, from: next + 1, endingAt: ["to"]),
               tokens.indices.contains(x.upperBound), tokens[x.upperBound].word == "to" {
                request.from = words(text, tokens, x)
                used.formUnion(way.lowerBound..<x.upperBound)
                next = x.upperBound
            }
            if tokens.indices.contains(next), tokens[next].word == "to", let y = placeRun(tokens, from: next + 1, endingAt: []) {
                request.to = words(text, tokens, y)
                used.formUnion(way.lowerBound..<y.upperBound)
            }
        } else if let from = tokens.firstIndex(where: { !$0.isBreak && $0.word == "from" }),
                  let x = placeRun(tokens, from: from + 1, endingAt: ["to"]), tokens.indices.contains(x.upperBound),
                  tokens[x.upperBound].word == "to", let y = placeRun(tokens, from: x.upperBound + 1, endingAt: []) {
            request.from = words(text, tokens, x)
            request.to = words(text, tokens, y)
            used.formUnion(from..<y.upperBound)
        }
        let saysAlong = tokens.contains { !$0.isBreak && $0.word == "along" }
        request.namesARoute = request.from != nil || request.to != nil || saysAlong || wayIndex(tokens) != nil

        // Evidence is local (the rule the trip sentence's reader follows too): a number is a quantity only with its own unit or noun
        // beside it. A party size ("the 2 of us", "4 people") and a number in a road's name ("US 2", "I 90", "Highway 93", "Exit 12",
        // "Mile 40", "County Road 12") are never a day, a count or a detour, for the floor or the model.
        let skipped = used.union(partySizes(tokens)).union(roadNumbers(tokens, in: text))
        request.day = inRange(dayNumbers(tokens, skipping: skipped).first, CorridorRequest.days)
        request.maxDetourMinutes = inRange(detourMinuteValues(tokens, skipping: skipped).first, CorridorRequest.detourMinutes)
        request.countRead = inRange(countNumbers(tokens, skipping: skipped).first, CorridorRequest.counts)
        request.kinds = kinds(tokens, skipping: used)
        return (request, tokens, skipped)
    }

    /// His words for a run of tokens, exactly as he typed them.
    fileprivate static func words(_ text: String, _ tokens: [CorridorToken], _ run: Range<Int>) -> String {
        String(text[tokens[run.lowerBound].range.lowerBound..<tokens[run.upperBound - 1].range.upperBound])
    }

    // MARK: Ends

    /// Words that end a place name (with a break, and the two-word ends in `endsPlace`).
    fileprivate static let placeEnders: Set<String> = [
        "within", "under", "with", "for", "that", "where", "which", "along", "max", "maximum", "please", "today", "tomorrow", "tonight",
        "near", "around", "via",
    ]

    /// The run of words from `start` that names a place: up to a break, a word in `endingAt`, or a word that ends a place. nil
    /// when empty. A leading "the" is left out.
    fileprivate static func placeRun(_ tokens: [CorridorToken], from start: Int, endingAt: Set<String>) -> Range<Int>? {
        var end = start
        while end < tokens.count, !tokens[end].isBreak, !endingAt.contains(tokens[end].word), !endsPlace(tokens, at: end) { end += 1 }
        var first = start
        if first < end - 1, tokens[first].word == "the" { first += 1 }
        return first < end ? first..<end : nil
    }

    fileprivate static func endsPlace(_ tokens: [CorridorToken], at index: Int) -> Bool {
        let word = tokens[index].word
        if placeEnders.contains(word) { return true }
        let next = tokens.indices.contains(index + 1) && !tokens[index + 1].isBreak ? tokens[index + 1].word : ""
        switch word {
        case "on": return ["day", "the", "my", "our"].contains(next)
        case "day": return CorridorNumbers.value(of: next) != nil
        case "no": return next == "more"
        case "at": return next == "most"
        case "less": return next == "than"
        case "up": return next == "to"
        default: return false
        }
    }

    /// "on the way", "on my way", "on our way", and "en route": the indices of those words.
    fileprivate static func wayIndex(_ tokens: [CorridorToken]) -> Range<Int>? {
        for i in tokens.indices where !tokens[i].isBreak {
            if tokens[i].word == "on", i + 2 < tokens.count, ["the", "my", "our"].contains(tokens[i + 1].word), tokens[i + 2].word == "way" {
                return i..<(i + 3)
            }
            if tokens[i].word == "en", i + 1 < tokens.count, tokens[i + 1].word == "route" { return i..<(i + 2) }
            if tokens[i].word == "en-route" { return i..<(i + 1) }
        }
        return nil
    }

    // MARK: Numbers

    fileprivate static let partyWords: Set<String> = ["people", "persons", "adults", "kids", "children", "travelers", "travellers", "guests"]

    /// The indices of a number that sizes his party: "2 of us", "4 people".
    fileprivate static func partySizes(_ tokens: [CorridorToken]) -> Set<Int> {
        var out = Set<Int>()
        for i in tokens.indices where !tokens[i].isBreak && CorridorNumbers.cardinal(tokens[i].word) != nil {
            let next = i + 1 < tokens.count ? tokens[i + 1].word : ""
            let after = i + 2 < tokens.count ? tokens[i + 2].word : ""
            if partyWords.contains(next) || (next == "of" && after == "us") { out.insert(i) }
        }
        return out
    }

    /// The floor reads the FIRST match of each reader; out of range is unknown, never clamped (the default stands).
    fileprivate static func inRange(_ value: Int?, _ range: ClosedRange<Int>) -> Int? { value.flatMap { range.contains($0) ? $0 : nil } }

    /// Words that, right before a number, make the number part of a road's name. "US" and "I" count only as he typed them, in capitals
    /// ("give us 3 gas stations" keeps its count).
    fileprivate static let roadWords: Set<String> = [
        "interstate", "highway", "hwy", "hw", "route", "rt", "rte", "sr", "exit", "mile", "mm", "marker", "road", "rd", "cr", "county",
        "freeway", "fwy", "parkway", "pkwy",
    ]

    /// The indices of numbers that belong to a road's name: right after a road word ("Highway 93", "State Route 20", "Exit 12",
    /// "Mile Marker 40", "County Road 12"), or after "US" or "I" written in capitals ("US 2", "I 90").
    fileprivate static func roadNumbers(_ tokens: [CorridorToken], in text: String) -> Set<Int> {
        var out = Set<Int>()
        for i in tokens.indices where i >= 1 && !tokens[i].isBreak && !tokens[i - 1].isBreak && CorridorNumbers.cardinal(tokens[i].word) != nil {
            let word = tokens[i - 1].word, typed = String(text[tokens[i - 1].range])
            if roadWords.contains(word) || typed == "US" || typed == "I" { out.insert(i) }
        }
        return out
    }

    /// Every "day 2", "day two", "Day 2's", "the second day", in his order.
    fileprivate static func dayNumbers(_ tokens: [CorridorToken], skipping used: Set<Int>) -> [Int] {
        var out: [Int] = []
        for i in tokens.indices where !used.contains(i) && !tokens[i].isBreak {
            if tokens[i].word == "day", i + 1 < tokens.count, !used.contains(i + 1), let n = CorridorNumbers.value(of: tokens[i + 1].word) {
                out.append(n)
            } else if tokens[i].word == "day", i >= 1, !used.contains(i - 1), let n = CorridorNumbers.ordinal(tokens[i - 1].word) {
                out.append(n)
            }
        }
        return out
    }

    fileprivate static let minuteUnits: Set<String> = ["min", "mins", "minute", "minutes"]
    fileprivate static let hourUnits: Set<String> = ["h", "hr", "hrs", "hour", "hours"]
    fileprivate static let detourBefore: Set<String> = ["within", "under", "than", "most", "max", "maximum", "to"]
    fileprivate static let detourAfter: Set<String> = ["detour", "out", "off", "extra", "away"]

    /// Every "within 10 minutes", "under 15 min", "no more than 20 minutes", "a 10 minute detour", "15 min out of the way", "within an
    /// hour", "half an hour off the route", in his order. A bare "15 minutes" says nothing.
    fileprivate static func detourMinuteValues(_ tokens: [CorridorToken], skipping used: Set<Int>) -> [Int] {
        var out: [Int] = []
        for i in tokens.indices where !used.contains(i) && !tokens[i].isBreak {
            guard i + 1 < tokens.count else { break }
            let unit = tokens[i + 1].word
            var minutes: Int?
            if minuteUnits.contains(unit), let n = CorridorNumbers.value(of: tokens[i].word) {
                minutes = n
            } else if hourUnits.contains(unit) {
                if ["an", "a"].contains(tokens[i].word) {
                    minutes = i >= 1 && tokens[i - 1].word == "half" ? 30 : 60
                } else if let n = CorridorNumbers.value(of: tokens[i].word) {
                    minutes = n * 60
                }
            }
            guard let minutes else { continue }
            let start = i >= 1 && tokens[i - 1].word == "half" ? i - 1 : i
            let before = tokens[max(0, start - 2)..<start].map(\.word)
            let after = tokens[min(tokens.count, i + 2)..<min(tokens.count, i + 4)].map(\.word)
            guard before.contains(where: detourBefore.contains) || after.contains(where: detourAfter.contains) else { continue }
            out.append(minutes)
        }
        return out
    }

    fileprivate static let countNouns: Set<String> = ["stops", "places", "spots", "options", "ideas", "suggestions", "picks", "things"]
    fileprivate static let notCounted: Set<String> = ["day", "days", "night", "nights", "mile", "miles", "mi", "km", "kilometers", "kilometres"]

    /// Every "3 gas stations", "five places to eat", "top 5", in his order.
    fileprivate static func countNumbers(_ tokens: [CorridorToken], skipping used: Set<Int>) -> [Int] {
        var out: [Int] = []
        for i in tokens.indices where !used.contains(i) && !tokens[i].isBreak {
            if tokens[i].word == "top", i + 1 < tokens.count, !used.contains(i + 1), let n = CorridorNumbers.value(of: tokens[i + 1].word) {
                out.append(n)
                continue
            }
            guard let n = CorridorNumbers.cardinal(tokens[i].word), i + 1 < tokens.count else { continue }
            let next = tokens[i + 1].word
            if notCounted.contains(next) || minuteUnits.contains(next) || hourUnits.contains(next) { continue }
            if i >= 1, tokens[i - 1].word == "day" { continue }
            let ahead = (i + 1)..<min(tokens.count, i + 4)
            let names = ahead.contains { j in
                !tokens[j].isBreak && !used.contains(j) && (countNouns.contains(tokens[j].word) || CorridorKindWords.match(tokens, at: j) != nil)
            }
            if names { out.append(n) }
        }
        return out
    }

    // MARK: Kinds

    /// Every kind his words name outside the place names, in his order, without repeats, at most six.
    fileprivate static func kinds(_ tokens: [CorridorToken], skipping used: Set<Int>) -> [AlongKind] {
        var out: [AlongKind] = []
        var i = 0
        while i < tokens.count {
            if !used.contains(i), let match = CorridorKindWords.match(tokens, at: i) {
                if !out.contains(match.kind), out.count < CorridorRequest.maximumKinds { out.append(match.kind) }
                i += match.length
            } else {
                i += 1
            }
        }
        return out
    }

    /// Route words that never name a place on their own (a model end of only these, or of kind words, is dropped).
    fileprivate static let routeWords: Set<String> = [
        "way", "route", "along", "the", "my", "our", "on", "to", "from", "between", "and", "en", "en-route", "drive", "road", "trip",
    ]

    /// Whether a model's end is only kind words, count nouns and route words ("gas", "the way", "food stops"): not a place.
    fileprivate static func isOnlyKindOrRouteWords(_ end: String) -> Bool {
        let tokens = CorridorToken.make(end).filter { !$0.isBreak }
        guard !tokens.isEmpty else { return true }
        var i = 0
        while i < tokens.count {
            if let match = CorridorKindWords.match(tokens, at: i) {
                i += match.length
            } else if routeWords.contains(tokens[i].word) || countNouns.contains(tokens[i].word) {
                i += 1
            } else {
                return false
            }
        }
        return true
    }
}

/// The keyword lists, longest phrase first: "rv park" is lodging, "park" is parks.
fileprivate enum CorridorKindWords {
    static let phrases: [(words: [String], kind: AlongKind)] = {
        let table: [AlongKind: [String]] = [
            .fuel: ["gas station", "gas stations", "gas", "fuel", "petrol", "diesel", "fill up", "gas up", "refuel", "refueling"],
            .evChargers: ["ev charger", "ev chargers", "ev charging", "charging station", "charging stations", "supercharger",
                          "superchargers", "charger", "chargers", "charging"],
            .food: ["places to eat", "place to eat", "food", "eat", "eating", "lunch", "dinner", "breakfast", "brunch", "coffee", "cafe",
                    "cafes", "restaurant", "restaurants", "meal", "meals", "bite", "snack", "snacks", "bakery", "bakeries", "diner", "diners"],
            .lodging: ["places to stay", "place to stay", "somewhere to stay", "rv park", "rv parks", "hotel", "hotels", "motel", "motels",
                       "lodging", "camping", "campground", "campgrounds", "campsite", "campsites", "sleep"],
            .sights: ["things to see", "visitor center", "visitor centers", "historic site", "historic sites", "sights", "sight",
                      "sightseeing", "landmark", "landmarks", "museum", "museums", "monument", "monuments", "attraction", "attractions"],
            .viewpoints: ["scenic view", "scenic views", "scenic overlook", "scenic overlooks", "viewpoint", "viewpoints", "view", "views",
                          "overlook", "overlooks", "vista", "vistas", "lookout", "lookouts", "pullout", "pullouts", "scenic"],
            .parks: ["national park", "national parks", "state park", "state parks", "park", "parks"],
            .restAreas: ["rest area", "rest areas", "rest stop", "rest stops", "restroom", "restrooms", "bathroom", "bathrooms", "toilet",
                         "toilets"],
            .photo: ["photo spot", "photo spots", "photo stop", "photo stops", "photo ops", "picture spots", "photo", "photos",
                     "photography", "photograph", "pictures"],
        ]
        let all: [(words: [String], kind: AlongKind)] = table.flatMap { kind, phrases in
            phrases.map { (words: $0.split(separator: " ").map(String.init), kind: kind) }
        }
        return all.sorted { a, b in
            if a.words.count != b.words.count { return a.words.count > b.words.count }
            return a.words.joined() < b.words.joined()
        }
    }()

    /// The kind a phrase starting at `index` names, and how many words it takes.
    static func match(_ tokens: [CorridorToken], at index: Int) -> (kind: AlongKind, length: Int)? {
        for phrase in phrases where index + phrase.words.count <= tokens.count {
            let words = (0..<phrase.words.count).map { tokens[index + $0] }
            if words.allSatisfy({ !$0.isBreak }), words.map(\.word) == phrase.words { return (kind: phrase.kind, length: phrase.words.count) }
        }
        return nil
    }
}

/// Number words his sentences use: digits, "one" to "twenty" and the tens, "twenty-five", ordinals ("second", "2nd").
fileprivate enum CorridorNumbers {
    static let cardinals: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11,
        "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    static let ordinals: [String: Int] = [
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10,
        "eleventh": 11, "twelfth": 12, "last": -1,
    ]

    /// A cardinal: digits ("12", "2's") or words ("twelve", "twenty-five").
    static func cardinal(_ word: String) -> Int? {
        var w = word
        if w.hasSuffix("'s") { w.removeLast(2) }
        if !w.isEmpty, w.allSatisfy(\.isASCII), w.allSatisfy(\.isNumber), w.count <= 4 { return Int(w) }
        if let n = cardinals[w] { return n }
        let parts = w.split(separator: "-").map(String.init)
        if parts.count == 2, let tens = cardinals[parts[0]], tens >= 20, tens % 10 == 0, let unit = cardinals[parts[1]], unit < 10 {
            return tens + unit
        }
        return nil
    }

    /// An ordinal: "second", "2nd", "21st"; "last" is not a number.
    static func ordinal(_ word: String) -> Int? {
        if let n = ordinals[word] { return n > 0 ? n : nil }
        for suffix in ["st", "nd", "rd", "th"] where word.hasSuffix(suffix) {
            let digits = word.dropLast(2)
            if !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber), digits.count <= 3 { return Int(digits) }
        }
        return nil
    }

    static func value(of word: String) -> Int? { cardinal(word) ?? ordinal(word) }
}

/// The model's reading, kept only where his words support it (the `QueryPlanValidator` pattern, `QueryPlanner.swift:39-64`).
public enum CorridorRequestValidator {
    /// - An end the model names is kept only when it occurs literally in his words (`DiscoveryNames.occursLiterally`) and is not
    ///   only kind or route words ("gas", "the way"); the floor's end wins when the floor read one; anything else is listed in
    ///   `droppedFromModel`.
    /// - A number (count, detour, day) is kept only when his words say it OUTSIDE the place names the floor read and outside a party
    ///   size (as digits, a number word, an ordinal, or hours as minutes) and it is in range; the floor's wins; anything else is listed.
    /// - Kinds come from the allowed choices only; the floor's win when it read any, and the model's others are `ignoredModelKinds`;
    ///   when the floor read none, the model's are used and `kindsFromModel` says so.
    public static func request(from dto: CorridorRequestDTO, userText: String, basic: CorridorRequest) -> CorridorRequest {
        var out = basic
        out.droppedFromModel = []
        out.ignoredModelKinds = []
        out.kindsFromModel = false
        // A model figure is kept only where the floor's OWN matcher finds that figure in his words, for that role, on words no place,
        // party size or road name took (evidence is local).
        let floor = BasicCorridorParser.reading(userText)
        let dayWords = Set(BasicCorridorParser.dayNumbers(floor.tokens, skipping: floor.used))
        let detourWords = Set(BasicCorridorParser.detourMinuteValues(floor.tokens, skipping: floor.used))
        let countWords = Set(BasicCorridorParser.countNumbers(floor.tokens, skipping: floor.used))

        func end(_ model: String?, floor: String?) -> String? {
            guard let model = model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty else { return floor }
            if let floor {
                if DiscoveryNames.normalise(model) != DiscoveryNames.normalise(floor) { out.droppedFromModel.append(model) }
                return floor
            }
            guard DiscoveryNames.occursLiterally(model, in: userText), !BasicCorridorParser.isOnlyKindOrRouteWords(model) else {
                out.droppedFromModel.append(model)
                return nil
            }
            return model
        }
        let from = end(dto.from, floor: basic.from)
        let to = end(dto.to, floor: basic.to)
        out.from = from
        out.to = to

        func number(_ model: Int?, floor: Int?, range: ClosedRange<Int>, said: Set<Int>) -> Int? {
            guard let model else { return floor }
            if let floor {
                if model != floor { out.droppedFromModel.append(String(model)) }
                return floor
            }
            guard range.contains(model), said.contains(model) else {
                out.droppedFromModel.append(String(model))
                return nil
            }
            return model
        }
        let count = number(dto.count, floor: basic.countRead, range: CorridorRequest.counts, said: countWords)
        let detour = number(dto.maxDetourMinutes, floor: basic.maxDetourMinutes, range: CorridorRequest.detourMinutes, said: detourWords)
        let day = number(dto.day, floor: basic.day, range: CorridorRequest.days, said: dayWords)
        out.countRead = count
        out.maxDetourMinutes = detour
        out.day = day

        var modelKinds: [AlongKind] = []
        for raw in dto.kinds {
            if let kind = AlongKind(rawValue: raw), !modelKinds.contains(kind) { modelKinds.append(kind) }
        }
        if basic.kinds.isEmpty {
            out.kinds = Array(modelKinds.prefix(CorridorRequest.maximumKinds))
            out.kindsFromModel = !out.kinds.isEmpty
        } else {
            out.ignoredModelKinds = modelKinds.filter { !basic.kinds.contains($0) }
        }
        out.namesARoute = basic.namesARoute || out.from != nil || out.to != nil
        return out
    }
}

/// A word of his corridor sentence: its folded form and where it is in what he typed, so a place keeps his spelling and capitals.
/// File-private: the trip sentence's reader has its own tokenizer, and this one is not shared.
fileprivate struct CorridorToken: Hashable, Sendable {
    var word: String
    var range: Range<String.Index>
    /// A comma, semicolon, colon, bracket, question or exclamation mark, or a full stop: places and phrases do not cross it.
    var isBreak: Bool

    static let abbreviations: Set<String> = ["st", "mt", "ft", "pt"]

    static func make(_ text: String) -> [CorridorToken] {
        var tokens: [CorridorToken] = []
        var start: String.Index?
        var index = text.startIndex
        func flush(_ end: String.Index) {
            guard let s = start else { return }
            tokens.append(CorridorToken(word: fold(text[s..<end]), range: s..<end, isBreak: false))
            start = nil
        }
        while index < text.endIndex {
            let ch = text[index]
            let next = text.index(after: index)
            let apostrophe = ch == "'" || ch == "\u{2019}" || ch == "\u{2018}"
            if ch.isLetter || ch.isNumber || (start != nil && (apostrophe || ch == "-" || ch == "&")) {
                if start == nil { start = index }
            } else if ch == ".", let s = start, abbreviations.contains(fold(text[s..<index])) {
                // "Mt." keeps its full stop.
            } else {
                flush(index)
                if !ch.isWhitespace { tokens.append(CorridorToken(word: String(ch), range: index..<next, isBreak: true)) }
            }
            index = next
        }
        flush(text.endIndex)
        return tokens
    }

    /// Lower case, no diacritics, curly apostrophes made straight (as `FindIntent.classify` does, `FindIntent.swift:25-28`).
    static func fold(_ s: Substring) -> String {
        String(s).replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }
}
