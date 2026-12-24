import Foundation
import IterDiscovery
import IterModel

/// Nothing the model makes up can enter a draft, as `QueryPlanValidator` guards Find. The model's reading counts only where
/// his own words stand:
/// 1. every word of a place, of date words or of vehicle words is a word of his sentence (`addsNoWord`, checked first, brackets
///    included), and the text occurs literally in it (`DiscoveryNames.occursLiterally`); what is kept is HIS words at that
///    place, never the model's spelling;
/// 2. which reading stands: a count, a date, a nightly budget, a driving limit, a light or a wish's day the floor read stands,
///    and a different model value is listed; the model fills such a field only when the floor left it EMPTY, never chooses
///    between two candidates of a dispute, and never replaces. The same holds for a place and a vehicle: what the floor read
///    stands, and a different model reading is listed ("part of a longer name" when it cuts his name short, else "your
///    words read otherwise"); an empty role, and a further stop on the way, may be filled from his unread words;
/// 3. a figure counts only where the floor's own grammar finds it on unread words, next to its unit: a day count where
///    `duration` matches, hours where `limit` matches, a nightly budget where `budget` matches (never a total);
/// 4. a light or a day number counts only in the same clause as its place; lodging, interests and a return only where their
///    matchers find them on unread words;
/// 5. dates are never values from the model: its date words are read by `DateWords` where they stand in his sentence, with
///    the reader's own refusals there, never after an end word or "or", never in the clause of a light, never against his
///    last day or count, never beside his last day or count given twice, and never so that his words get a problem they
///    did not have: nothing the model supplies may remove, change or dispute anything he said;
/// 6. no schema field can carry a coordinate (`TripSentenceDTO`).
/// What the model fills reads "From your words" (`.readByModel`). Pure.
public enum TripSentenceValidator {
    /// `basic` must be the floor's reading of the same sentence with the same `garage` and `dates`
    /// (`BasicTripSentenceParser.parse(basic.text, garage:dates:)`); the validator reads the sentence again with the same rules
    /// to know which words the floor placed. Every range indexes `basic.text`.
    public static func reading(from dto: TripSentenceDTO, basic: TripReading, garage: [GarageName], dates: DateContext) -> TripReading {
        var check = Check(basic: basic, garage: garage, dates: dates)
        check.run(dto)
        return check.out
    }
}

private struct Check {
    let text: String
    let parse: SentenceParse
    let tokens: [SentenceToken]
    let dates: DateContext
    let basic: TripReading
    var out: TripReading
    /// Tokens a kept model value took, so two of its values cannot claim the same words.
    var covered: Set<Int> = []

    init(basic: TripReading, garage: [GarageName], dates: DateContext) {
        text = basic.text
        let floor = SentenceParse(text: basic.text, garage: garage, dates: dates)
        floor.run()
        parse = floor
        tokens = floor.tokens
        self.dates = dates
        self.basic = basic
        out = basic
        out.reader = .model
        out.droppedFromModel = []
        out.droppedFromModelOmitted = 0
    }

    var n: Int { tokens.count }

    mutating func run(_ dto: TripSentenceDTO) {
        place(dto.origin, field: .origin, floor: \.origin)
        place(dto.destination, field: .destination, floor: \.destination)
        via(dto.via)
        days(dto.dayCount, nights: dto.nightCount)
        wishes(dto.wishes)
        start(dto.startDateWords)   // after the wishes, so a start is checked against them too
        vehicle(dto.vehicleWords)
        budget(dto.nightlyBudgetDollars)
        limit(dto.maxDrivingHours)
        lodging(dto.lodgingKinds)
        interests(dto.interests)
        returns(dto.returnToStart)
        out.unread = unreadLeft()
        out.reconcileDates(today: dates.today)
        out.refreshProblems()
    }

    // MARK: Helpers

    /// Words the floor left unread and no kept model value has taken (symbols aside).
    func isFree(_ range: Range<Int>) -> Bool {
        range.allSatisfy { k in
            tokens[k].kind == .symbol || (!parse.consumed[k] && !parse.negated[k] && !parse.refused.contains(k) && !covered.contains(k))
        }
    }

    /// What the floor never reads as a place: a figure first, a day reference, a date, or date words alone ("October").
    func isNeverAPlace(_ range: Range<Int>) -> Bool {
        let first = range.lowerBound
        if tokens[first].isDigits || parse.dayRef(at: first) != nil { return true }
        if let date = DateWords.match(tokens, at: first, context: dates, afterLead: true), date.end >= range.upperBound { return true }
        let words = range.compactMap { parse.word($0) }
        return !words.isEmpty && words.allSatisfy { w in
            DateWords.months[w] != nil || DateWords.weekdays[w] != nil || SentenceParse.seasons.contains(w) || DateWords.partsOfDay.contains(w)
        }
    }

    /// The model's text with the marks around it dropped ("Glacier," is "Glacier").
    func trimmed(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ",;:.!?"))
            .trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    func his(_ range: Range<Int>) -> String { String(text[SentenceText.phrase(text, tokens, range)]) }
    func wordsOf(_ range: Range<Int>) -> Range<String.Index> { SentenceText.phrase(text, tokens, range) }

    /// A refusal never echoes more than he typed (and never more than `dropTextLimit` characters); at most `maxDrops` lines.
    mutating func drop(_ field: DraftField, _ said: DroppedValue, _ reason: ModelDrop.Reason) {
        guard out.droppedFromModel.count < TripReading.maxDrops else { out.droppedFromModelOmitted += 1; return }
        var shown = said
        if case .text(let s) = said {
            let limit = min(text.count, TripReading.dropTextLimit)
            if s.count > limit { shown = .text(String(s.prefix(limit)) + "\u{2026}") }
        }
        out.droppedFromModel.append(ModelDrop(field: field, said: shown, reason: reason))
    }

    mutating func cover(_ range: Range<Int>) { covered.formUnion(range) }

    enum PlaceHit { case absent, placed(Range<Int>), negated(Range<Int>), partOf(Range<Int>), free(Range<Int>) }

    /// Every word of the model's text, brackets included, is a word of his sentence: a reading that adds a word he did not
    /// write ("Glacier (Montana)") is refused before anything else.
    func addsNoWord(_ said: String) -> Bool {
        let his = Set(tokens.filter(\.isWordLike).flatMap { $0.folded.split(separator: "-").map(String.init) })
        let mine = SentenceText.tokens(said).filter(\.isWordLike).flatMap { $0.folded.split(separator: "-").map(String.init) }
        return !mine.isEmpty && mine.allSatisfy { his.contains($0) }
    }

    /// The model's words cut the floor's name short ("Salt Lake" of "Salt Lake City"): a capitalised word of the same place
    /// stands beside them, or a connector joined to one.
    func cutsAName(_ range: Range<Int>, within own: Range<Int>) -> Bool {
        func capital(_ k: Int) -> Bool {
            own.contains(k) && tokens[k].kind == .word && tokens[k].hasUpper && !SentenceParse.fillers.contains(tokens[k].folded)
        }
        func joinedTo(_ k: Int, _ step: Int) -> Bool {
            guard own.contains(k), let w = parse.word(k), SentenceParse.connectors.contains(w) || w == "and" else { return false }
            return capital(k + step)
        }
        return capital(range.lowerBound - 1) || capital(range.upperBound) || joinedTo(range.lowerBound - 1, -1)
            || joinedTo(range.upperBound, 1)
    }

    /// Where the model's place is in his words: nowhere, only where the floor read it, inside a longer name, or free.
    func placeHit(_ said: String) -> PlaceHit {
        guard addsNoWord(said), DiscoveryNames.occursLiterally(said, in: text) else { return .absent }
        let occurrences = SentenceText.locateAll(said, in: tokens)
        guard let first = occurrences.first else { return .absent }
        if let range = occurrences.first(where: { occurrence in occurrence.contains { parse.negated[$0] } }) { return .negated(range) }
        for range in occurrences where isFree(range) {
            if isNeverAPlace(range) { return .placed(range) }
            func nameWord(_ k: Int) -> Bool {
                k >= 0 && k < n && tokens[k].kind == .word && tokens[k].hasUpper && !SentenceParse.fillers.contains(tokens[k].folded)
                    && isFree(k..<(k + 1))
            }
            // "Lewis and Clark Caverns": a connector of his with a capitalised word beyond it joins the name.
            func joined(_ k: Int, _ step: Int) -> Bool {
                guard k >= 0, k < n, isFree(k..<(k + 1)), let w = parse.word(k), SentenceParse.connectors.contains(w) || w == "and" else { return false }
                return nameWord(k + step)
            }
            if (range.lowerBound > 0 && nameWord(range.lowerBound - 1)) || (range.upperBound < n && nameWord(range.upperBound))
                || joined(range.lowerBound - 1, -1) || joined(range.upperBound, 1) {
                return .partOf(range)
            }
            return .free(range)
        }
        return .placed(first)
    }

    // MARK: Places (rules 1, 2, 5)

    mutating func place(_ said: String?, field: DraftField, floor: WritableKeyPath<TripReading, Read<String>?>) {
        guard let said = trimmed(said) else { return }
        let hit = placeHit(said)
        let range: Range<Int>
        switch hit {
        case .absent: return drop(field, .text(said), .notInYourWords)
        case .placed(let r), .negated(let r), .partOf(let r), .free(let r): range = r
        }
        let words = his(range)
        if basic.dispute(field) != nil { return drop(field, .text(said), .differsFromYourWords(nil)) }
        if let existing = basic[keyPath: floor] {
            if SentenceParse.placeKey(existing.value) == SentenceParse.placeKey(words) { return }
            // What the floor read stands: the model never replaces a reading. A cut-short name says so; anything else
            // differs from his words as read.
            let own = parse.tokenSpan(of: existing.words)
            let insideOwn = own.map { $0.lowerBound <= range.lowerBound && range.upperBound <= $0.upperBound } ?? false
            if insideOwn, let own, cutsAName(range, within: own) {
                return drop(field, .text(said), .partOfALongerName)
            }
            return drop(field, .text(said), .differsFromYourWords(.text(existing.value)))
        }
        switch hit {
        case .placed: return drop(field, .text(said), .differsFromYourWords(nil))
        case .negated: return drop(field, .text(said), .negatedInYourWords)
        case .partOf: return drop(field, .text(said), .partOfALongerName)
        default: break
        }
        let other = field == .origin ? out.destination : out.origin
        if let other, SentenceParse.placeKey(other.value) == SentenceParse.placeKey(words) {
            return drop(field, .text(said), .differsFromYourWords(nil))
        }
        out[keyPath: floor] = Read(words, words: wordsOf(range), basis: .readByModel)
        cover(range)
    }

    mutating func via(_ items: [String]) {
        for item in items {
            guard let said = trimmed(item) else { continue }
            let hit = placeHit(said)
            let range: Range<Int>
            switch hit {
            case .absent: drop(.via, .text(said), .notInYourWords); continue
            case .placed(let r), .negated(let r), .partOf(let r), .free(let r): range = r
            }
            let words = his(range)
            if basic.via.contains(where: { SentenceParse.placeKey($0.value) == SentenceParse.placeKey(words) }) { continue }
            switch hit {
            case .placed: drop(.via, .text(said), .differsFromYourWords(nil)); continue
            case .negated: drop(.via, .text(said), .negatedInYourWords); continue
            case .partOf: drop(.via, .text(said), .partOfALongerName); continue
            default: break
            }
            guard out.via.count < TripReading.maxVia else { continue }
            out.via.append(Read(words, words: wordsOf(range), basis: .readByModel))
            cover(range)
        }
    }

    // MARK: Figures (rule 3): the floor's own grammar, on unread words

    enum Evidence { case absent, placed, free(SentenceParse.Match) }

    func evidence(_ matcher: (Int) -> SentenceParse.Match?, accept: (SentenceParse.Match) -> Bool) -> Evidence {
        var placed = false
        for i in 0..<n {
            guard let m = matcher(i), accept(m) else { continue }
            if isFree(m.span) { return .free(m) }
            placed = true
        }
        return placed ? .placed : .absent
    }

    mutating func days(_ dayCount: Int?, nights: Int?) {
        guard let value = dayCount ?? nights.map({ $0 + 1 }) else { return }
        let said: DroppedValue = dayCount != nil ? .days(value) : .nights(nights!)
        if let floor = basic.dayCount {
            if floor.value != value { drop(.days, said, .differsFromYourWords(.days(floor.value))) }
            return
        }
        // His own counts disagree: the model does not choose for him.
        if basic.dispute(.days) != nil { return drop(.days, said, .differsFromYourWords(nil)) }
        var placed = false
        if let dayCount {
            switch evidence({ parse.duration(at: $0) }, accept: { Self.isDuration($0, count: dayCount, nights: false) }) {
            case .free(let m):
                guard TripReading.dayCountRange.contains(dayCount) else { return drop(.days, said, .outOfRange) }
                out.dayCount = Read(dayCount, words: wordsOf(m.span), basis: .readByModel)
                return cover(m.span)
            case .placed: placed = true
            case .absent: break
            }
        }
        if let nights, nights + 1 == value {
            switch evidence({ parse.duration(at: $0) }, accept: { Self.isDuration($0, count: nights, nights: true) }) {
            case .free(let m):
                guard TripReading.dayCountRange.contains(value) else { return drop(.days, said, .outOfRange) }
                out.dayCount = Read(value, words: wordsOf(m.span), basis: .readByModel)
                return cover(m.span)
            case .placed: return drop(.days, said, .differsFromYourWords(nil))
            case .absent: break
            }
        }
        drop(.days, said, placed ? .differsFromYourWords(nil) : .notInYourWords)
    }

    static func isDuration(_ m: SentenceParse.Match, count: Int, nights: Bool) -> Bool {
        if case .duration(let c, let n, let couple) = m.clause { return c == count && n == nights && !couple }
        return false
    }

    mutating func budget(_ dollars: Int?) {
        guard let dollars else { return }
        let cents = dollars * 100
        if let floor = basic.nightlyBudgetCents {
            if floor.value != cents { drop(.budget, .dollars(dollars), .differsFromYourWords(.cents(floor.value))) }
            return
        }
        if basic.dispute(.budget) != nil { return drop(.budget, .dollars(dollars), .differsFromYourWords(nil)) }
        switch evidence({ parse.budget(at: $0) }, accept: { m in
            if case .budget(let c?, _) = m.clause { return c == cents }
            return false
        }) {
        case .free(let m):
            guard TripReading.budgetCentsRange.contains(cents) else { return drop(.budget, .dollars(dollars), .outOfRange) }
            out.nightlyBudgetCents = Read(cents, words: wordsOf(m.span), basis: .readByModel)
            return cover(m.span)
        case .placed:
            return drop(.budget, .dollars(dollars), .differsFromYourWords(nil))
        case .absent:
            break
        }
        // A total of his ("$600 for 3 nights") is named as one, never kept as a nightly figure.
        drop(.budget, .dollars(dollars), saysTotal(cents: cents) ? .aTotal : .notInYourWords)
    }

    /// His words hold this figure as a total.
    func saysTotal(cents: Int) -> Bool {
        let parse = self.parse
        let found = evidence({ parse.budget(at: $0) }, accept: { m in
            guard case .total = m.clause else { return false }
            return m.span.contains { parse.money(at: $0)?.cents == cents }
        })
        if case .absent = found { return false }
        return true
    }

    mutating func limit(_ hours: Int?) {
        guard let hours else { return }
        let minutes = hours * 60
        if let floor = basic.drivingLimitMinutes {
            if floor.value != minutes { drop(.drivingLimit, .hours(hours), .differsFromYourWords(.minutes(floor.value))) }
            return
        }
        if basic.dispute(.drivingLimit) != nil { return drop(.drivingLimit, .hours(hours), .differsFromYourWords(nil)) }
        switch evidence({ parse.limit(at: $0) }, accept: { m in
            if case .limit(let value) = m.clause { return value == minutes }
            return false
        }) {
        case .free(let m):
            guard TripReading.drivingLimitRange.contains(minutes) else { return drop(.drivingLimit, .hours(hours), .outOfRange) }
            out.drivingLimitMinutes = Read(minutes, words: wordsOf(m.span), basis: .readByModel)
            cover(m.span)
        case .placed:
            drop(.drivingLimit, .hours(hours), .differsFromYourWords(nil))
        case .absent:
            drop(.drivingLimit, .hours(hours), .notInYourWords)
        }
    }

    // MARK: Dates (rule 6)

    /// The date his words name where they stand, read by the reader's own grammar as after a start word, with its refusals
    /// in place ("the second" of "the second morning" is a day of the trip; "Friday" of "Friday Harbor" a name): nil when the
    /// reader refuses them there, or when the date it reads runs past the words given.
    func dateInPlace(_ range: Range<Int>) -> DateReading? {
        var k = range.lowerBound
        while k < range.upperBound, let w = parse.word(k), DateWords.startLeads.contains(w) { k += 1 }
        guard k < range.upperBound, let found = DateWords.match(tokens, at: k, context: dates, afterLead: true),
              found.end == range.upperBound else { return nil }
        return found.reading
    }

    mutating func start(_ said: String?) {
        guard let said = trimmed(said) else { return }
        guard DiscoveryNames.occursLiterally(said, in: text) else { return drop(.startDate, .text(said), .notInYourWords) }
        let occurrences = SentenceText.locateAll(said, in: tokens)
        guard !occurrences.isEmpty else { return drop(.startDate, .text(said), .notInYourWords) }
        guard let resolved = occurrences.compactMap({ dateInPlace($0) }).first else {
            return drop(.startDate, .text(said), .notADate)
        }
        if let floor = basic.startDay {
            if floor.value != resolved.day { drop(.startDate, .text(said), .differsFromYourWords(.startDay(floor.value))) }
            return
        }
        if basic.dispute(.startDate) != nil { return drop(.startDate, .text(said), .differsFromYourWords(nil)) }
        let notStarts = Set(SentenceParse.endLeads.map { $0[0] }).union(SentenceParse.unusedDateLeads).union(["or"])
        for range in occurrences where isFree(range) {
            let previous = parse.word(range.lowerBound - 1)
            if let previous, notStarts.contains(previous) { continue }
            // A day in the clause of a light is that light's day, not the trip's start.
            if clause(around: range).contains(where: { parse.light(at: $0) != nil }) { continue }
            guard let date = dateInPlace(range) else { continue }
            // Nothing the model supplies may remove, change or dispute what he said: a start his last day or the count does
            // not agree with is left out, and his stand.
            if let last = basic.endDay {
                let span = date.day.days(until: last.value) + 1
                guard TripReading.dayCountRange.contains(span) else {
                    return drop(.startDate, .text(said), .differsFromYourWords(nil))
                }
                if let count = out.dayCount, count.value != span {
                    return drop(.startDate, .text(said), .differsFromYourWords(.days(count.value)))
                }
            }
            // His last day given twice, or his count given twice beside his last day: a start would choose for him.
            if basic.dispute(.endDate) != nil || (basic.endDay != nil && basic.dispute(.days) != nil) {
                return drop(.startDate, .text(said), .differsFromYourWords(nil))
            }
            // A start that gives his words a problem they did not have (his Saturday not in the trip, his Day 5 past the
            // count it makes with his last day) disputes them.
            var untouched = out
            untouched.reconcileDates(today: dates.today)
            var trial = out
            trial.startDay = Read(date.day, words: wordsOf(range), basis: .readByModel)
            trial.reconcileDates(today: dates.today)
            let before = untouched.openProblems(dayCount: untouched.dayCount?.value, startDay: untouched.startDay?.value)
            if trial.openProblems(dayCount: trial.dayCount?.value, startDay: trial.startDay?.value).contains(where: { !before.contains($0) }) {
                return drop(.startDate, .text(said), .differsFromYourWords(nil))
            }
            out.startDay = Read(date.day, words: wordsOf(range), basis: .readByModel)
            return cover(range)
        }
        drop(.startDate, .text(said), .differsFromYourWords(nil))
    }

    // MARK: Wishes (rule 4: the light and the day stand with their place)

    /// The clause around `range`: out to the nearest mark, "and" or "then" on each side (marks inside the place aside).
    func clause(around range: Range<Int>) -> Range<Int> {
        func isBreak(_ k: Int) -> Bool { tokens[k].kind == .separator || ["and", "then"].contains(parse.word(k) ?? "") }
        var lower = range.lowerBound
        while lower > 0, !isBreak(lower - 1) { lower -= 1 }
        var upper = range.upperBound
        while upper < n, !isBreak(upper) { upper += 1 }
        return lower..<upper
    }

    mutating func wishes(_ items: [TripSentenceDTO.Wish]) {
        for wish in items {
            guard let window = LightWindowKind(rawValue: wish.window), let placeText = trimmed(wish.placeText) else { continue }
            let hit = placeHit(placeText)
            let range: Range<Int>
            switch hit {
            case .absent: drop(.wish, .text(placeText), .notInYourWords); continue
            case .placed(let r), .negated(let r), .partOf(let r), .free(let r): range = r
            }
            let place = his(range)
            if basic.wishes.contains(where: { fw in
                fw.window.value == window && SentenceParse.placeKey(fw.place.value) == SentenceParse.placeKey(place)
                    && (wish.dayNumber == nil || fw.day?.value == .day(wish.dayNumber!))
            }) { continue }
            switch hit {
            case .placed: drop(.wish, .light(place: place), .differsFromYourWords(nil)); continue
            case .negated: drop(.wish, .light(place: place), .negatedInYourWords); continue
            case .partOf: drop(.wish, .text(placeText), .partOfALongerName); continue
            default: break
            }
            let scope = clause(around: range)
            // The light words of the clause, outside the place, that the floor left unread.
            var lights: [(light: SentenceParse.Light, span: Range<Int>)] = []
            var k = scope.lowerBound
            while k < scope.upperBound {
                if range.contains(k) { k += 1; continue }
                if let found = parse.light(at: k), found.end <= scope.upperBound, !(found.end > range.lowerBound && k < range.upperBound),
                   isFree(k..<found.end) {
                    lights.append((found.light, k..<found.end))
                    k = found.end
                    continue
                }
                k += 1
            }
            let clauseWords = Set(scope.compactMap { parse.word($0) })
            var windows: Set<LightWindowKind> = []
            var assumed = false
            for (light, _) in lights {
                switch light {
                case .fixed(let kind): windows.insert(kind)
                case .golden: windows.insert(clauseWords.contains("morning") ? .goldenMorning : .goldenEvening)
                case .blue:
                    if clauseWords.contains("morning") { windows.insert(.blueMorning) }
                    else { windows.insert(.blueEvening); assumed = assumed || !clauseWords.contains("evening") }
                }
            }
            guard !windows.isEmpty, let lightSpan = lights.first?.span else {
                drop(.wish, .light(place: place), .noLightInYourWords); continue
            }
            guard windows.count == 1, windows.contains(window) else {
                drop(.wish, .light(place: place), .differsFromYourWords(nil)); continue
            }
            var day: Read<DayRef>?
            var daySpan: Range<Int>?
            if let number = wish.dayNumber {
                var x = scope.lowerBound
                while x < scope.upperBound {
                    if !range.contains(x), let ref = parse.dayRef(at: x), ref.span.upperBound <= scope.upperBound, isFree(ref.span) {
                        if ref.ref == .day(number) {
                            day = Read(.day(number), words: wordsOf(ref.span), basis: .readByModel); daySpan = ref.span; break
                        }
                        x = ref.span.upperBound
                        continue
                    }
                    x += 1
                }
                guard day != nil else { drop(.wish, .dayNumber(number), .notInYourWords); continue }
            }
            guard out.wishes.count < TripReading.maxWishes else { continue }
            _ = assumed   // every part of a model's wish is read by the model from his words, the blue hour's included
            out.wishes.append(WishReading(window: Read(window, words: wordsOf(lightSpan), basis: .readByModel),
                                          place: Read(place, words: wordsOf(range), basis: .readByModel), day: day))
            cover(range)
            cover(lightSpan)
            if let daySpan { cover(daySpan) }
        }
    }

    // MARK: The vehicle

    mutating func vehicle(_ said: String?) {
        guard let said = trimmed(said) else { return }
        guard addsNoWord(said), DiscoveryNames.occursLiterally(said, in: text) else { return drop(.vehicle, .text(said), .notInYourWords) }
        let occurrences = SentenceText.locateAll(said, in: tokens)
        guard let first = occurrences.first else { return drop(.vehicle, .text(said), .notInYourWords) }
        let range = occurrences.first(where: { isFree($0) }) ?? first
        var probe = SentenceParse.parts(of: his(range))
        let leadWords: Set<String> = ["my", "the", "our", "in", "with", "driving", "taking", "take"]
        while let lead = probe.first, leadWords.contains(lead) { probe.removeFirst() }
        if probe.count == 1, SentenceParse.genericVehicles.contains(probe[0]) { return }
        guard probe.contains(where: SentenceParse.isNameWord) else { return drop(.vehicle, .text(said), .notAVehicleName) }
        // The floor's lead rule. A determiner ("my", "our", "the") right before his vehicle words, and a lead before it;
        // "in"/"with" never after a stay ("3 days in the Sierra" is a place).
        var p = range.lowerBound
        while p < range.upperBound, let w = parse.word(p), leadWords.contains(w) { p += 1 }
        let determiner = parse.word(p - 1).flatMap { ["my", "the", "our"].contains($0) ? $0 : nil }
        let leadAt = determiner != nil ? p - 2 : p - 1
        let lead = parse.word(leadAt).flatMap { SentenceParse.vehicleLeads.contains($0) ? $0 : nil }
        let afterStay = (lead == "in" || lead == "with") && parse.word(leadAt - 1).map(SentenceParse.stayBeforeIn.contains) == true
        guard lead != nil, determiner != nil, !afterStay else { return drop(.vehicle, .text(said), .notSaidAsAVehicle) }
        let ids = parse.garage.filter { SentenceParse.vehicleMatches(probe, $0.parts) }.map { $0.id }
        let words = wordsOf(range)
        let reading: VehicleReading = switch ids.count {
        case 1: .matched(Read(ids[0], words: words, basis: .readByModel))
        case 0: .notInGarage(words: words)
        default: .several(words: words, ids: ids)
        }
        if basic.dispute(.vehicle) != nil { return drop(.vehicle, .text(said), .differsFromYourWords(nil)) }
        if let floor = basic.vehicle {
            if SentenceParse.sameVehicle(floor, reading) { return }
            // What the floor read stands: the model never replaces a reading.
            return drop(.vehicle, .text(said), .differsFromYourWords(nil))
        }
        guard isFree(range) else { return drop(.vehicle, .text(said), .differsFromYourWords(nil)) }
        out.vehicle = reading
        cover(range)
    }

    // MARK: Choices (rule 4)

    mutating func lodging(_ said: [String]) {
        for kind in said.compactMap(LodgingKind.init(rawValue:)) {
            if basic.lodgingKinds.contains(kind) { continue }
            let found = evidence({ parse.lodging(at: $0) ?? parse.budget(at: $0) }, accept: { m in
                switch m.clause {
                case .lodging(let kinds), .budget(_, let kinds), .total(let kinds): kinds.contains(kind)
                default: false
                }
            })
            guard case .free(let m) = found else {
                if case .placed = found { drop(.lodging, .lodging(kind), .differsFromYourWords(nil)) }
                else { drop(.lodging, .lodging(kind), .notInYourWords) }
                continue
            }
            if !out.lodgingKinds.contains(kind) { out.lodgingKinds.append(kind) }
            cover(m.span)
        }
    }

    mutating func interests(_ said: [String]) {
        for kind in said.compactMap(Interest.init(rawValue:)) {
            if basic.interests.contains(kind) { continue }
            let parse = self.parse
            // An interest counts only where his words ask for it ("see the food"), never from a remark ("the food is great").
            let found = evidence({ i in parse.interests(at: i) }, accept: { m in
                if case .interests(let kinds) = m.clause { return kinds.contains(kind) }
                return false
            })
            guard case .free(let m) = found else {
                if case .placed = found { drop(.interests, .interest(kind), .differsFromYourWords(nil)) }
                else { drop(.interests, .interest(kind), .notInYourWords) }
                continue
            }
            if !out.interests.contains(kind) { out.interests.append(kind) }
            cover(m.span)
        }
    }

    mutating func returns(_ said: Bool?) {
        guard said == true, basic.returnToStart == nil else { return }
        switch evidence({ parse.returnTrip(at: $0) }, accept: { _ in true }) {
        case .free(let m):
            out.returnToStart = Read(true, words: wordsOf(m.span), basis: .readByModel)
            cover(m.span)
        case .placed:
            drop(.returnToStart, .returnTrip, .differsFromYourWords(nil))
        case .absent:
            drop(.returnToStart, .returnTrip, .notInYourWords)
        }
    }

    // MARK: Unread

    /// The floor's unread words less those a kept model value took, regrouped and trimmed as the floor trims them.
    func unreadLeft() -> [Range<String.Index>] {
        guard !covered.isEmpty else { return basic.unread }
        var result: [Range<String.Index>] = []
        for range in basic.unread {
            let inside = tokens.indices.filter { range.contains(tokens[$0].range.lowerBound) && !covered.contains($0) }
            var group: [Int] = []
            func flush() {
                var g = group[...]
                while let f = g.first, parse.isTrimmable(f) { g = g.dropFirst() }
                while let l = g.last, parse.isTrimmable(l) { g = g.dropLast() }
                if let f = g.first, let l = g.last { result.append(tokens[f].range.lowerBound..<tokens[l].range.upperBound) }
                group = []
            }
            for k in inside {
                if let last = group.last, k != last + 1 { flush() }
                group.append(k)
            }
            if !group.isEmpty { flush() }
        }
        return result
    }
}
