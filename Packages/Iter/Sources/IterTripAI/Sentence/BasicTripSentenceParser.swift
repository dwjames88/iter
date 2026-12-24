import Foundation
import IterModel

/// The floor: reads a trip sentence with fixed rules, on any device, with no model. It handles the whole grammar alone,
/// because the second phone may have no model at all. Pure.
///
/// What it may claim. No reading of his words is certain: every value it reads is from his words (`.fromWords`), shown
/// with Change. A value is read only when the words that prove it stand where this grammar says, next to what they qualify;
/// where they do not, nothing is read and his words are shown as not understood. The matchers for a count, a date, a nightly
/// budget, a driving limit and a wish's day run over the whole sentence: exactly one distinct candidate is used; two or more
/// ("3 days … 5 days total", "for 3 days, or 4", "leaving June 12 or 13") are a dispute: the field takes its default and
/// both are offered. A nightly figure in a clause with a word not read is no budget at all ("dinner under $50 a night").
///
/// ```
/// duration  := [for|in] NUM (day|days|night|nights|week|weeks)  nights n -> n+1 days; a week = 7 days; "a couple of" = 2
///            | (clause start | for) a/an (day|night)         "a day" after a figure is a rate ("400 miles a day"), never a length;
///                                                            "3 or 4 days", "3-4 days", "a day or two" are disputed, not read;
///                                                            "a night in/at PLACE" is a stay on the way, not the trip
/// route     := from PLACE [(to|→|-) PLACE] | (to|→) PLACE | PLACE (to|→) PLACE   the bare form only at a clause start in a
///                                                            sentence he capitalises; a later "to PLACE" moves the last to via;
///                                                            "to <his start>" again is the way back
///            | PLACE and back                                at a clause start: PLACE is where he goes
///            | (NUM days|a week|…|stay|camping) in PLACE      with no destination read, the one such PLACE is it
/// via       := (via|through|by way of|stopping in|…) PLACE {(,|and) PLACE}
/// wish      := [catching|see|…] [DAYREF] LIGHT [DAYREF] (at|in|over|from|on) PLACE [DAYREF | WEEKDAY [part]]
/// LIGHT     := sunrise | sunset | [morning|evening] golden hour | [morning|evening] blue hour | milky way | night sky | stargazing
/// DAYREF    := [on] day NUM | [on] the ORD (day|morning|evening|night) | [on] the last (day|…) | on WEEKDAY [part]
/// start     := [starting|leaving|departing|on|from] DATE [(to|through|until|-) DATE | DAY]  | between DATE and DATE
///                                                            a date he did not lead in with a start word is left open
/// end       := (returning [on]|back [home] [by|on]|home [by|on]|until|till|through|thru|ending [on]|to) DATE   his last day
/// (unused)  := (by|before|after|around|about) DATE           shown as not understood, never a start
/// budget    := [with] LODGING COMPARATOR (MONEY | NUM) [PER-NIGHT] | [COMPARATOR] MONEY PER-NIGHT [budget]
///            | [a] budget [of] MONEY PER-NIGHT                a nightly figure only with its night or its lodging word
/// total     := MONEY (total | in total | altogether | for the trip | for N nights) | [a] budget [of] MONEY
///                                                            a total is never divided: noted "Not used"
/// lodging   := hotels | motels | campgrounds | camping | RV parks {(,|and|or) …} | (staying|stay) in a(n) hotel|motel|…
/// vehicle   := (in|with|driving|taking) [my|the|our] WORDS   every word of his in one Garage name, one of them a name;
///                                                            never after a length of stay or a stay word ("3 days in the Sierra")
/// limit     := [driving] (no more than|at most|max|up to|under|…) NUM[.D] (hours|h) [of driving] [a day|per day]
///            | NUM (hours|h) [of driving] (a day|per day)     never "of hiking"
/// interests := (see|with|for|including|stopping for) INTEREST {(,|and|or) INTEREST}
/// return    := and back | there and back | and back home | back home | round trip | a loop | loop trip | and return
///            | return trip | returning home
/// PLACE     := a run of words up to a keyword, a day reference, a date word or a time word ("in June", "on 6/12"); in a
///              sentence he capitalises, a lower-case word other than a connector (of, the, or, de, la, …) ends it; it never
///              starts with a figure, a filler or a day reference, never ends on a joining word, and a date is never a place;
///              ", Montana" or ", MT" after it is part of it. In a one-place slot (origin, destination, a wish's place), "and"
///              and a capitalised word after it refuse the place ("Lewis and Clark Caverns" may go on).
/// ```
/// Clauses split on "," ";" "." "and" and "then". Words nobody understood are kept in `unread`, shown.
public enum BasicTripSentenceParser {
    /// `garage`: his vehicles' names, the only names a vehicle phrase is matched against. `dates`: today, for date words.
    /// The reading's `reader` is `.basic(reason: nil)`; the pipeline sets the reason it did not use a model.
    public static func parse(_ text: String, garage: [GarageName], dates: DateContext) -> TripReading {
        let parse = SentenceParse(text: text, garage: garage, dates: dates)
        parse.run()
        return parse.reading
    }
}

/// One parse. A class only so the look-ahead caches can be shared by the nested matchers; it never leaves this target.
final class SentenceParse {
    let text: String
    let tokens: [SentenceToken]
    let dates: DateContext
    let garage: [(id: UUID, parts: [String])]
    var reading: TripReading
    /// The tokens the floor read as something; the validator lets the model fill a role only with the others.
    private(set) var consumed: [Bool]
    /// He writes names with capitals (a capitalised word after the first): then a lower-case word ends a name.
    let capitalises: Bool
    /// Tokens of a clause he negated ("no hotels", "not via Missoula"): never read, and never free for the model.
    private(set) var negated: [Bool]
    /// Tokens of a nightly figure the floor refused ("dinner under $50 a night"): never free for the model either.
    private(set) var refused: Set<Int> = []
    /// Fields his words gave twice, disagreeing: none is read, his words are shown, and the model may not fill them.
    private(set) var disputed: Set<DraftField> = []
    private var fieldSpans: [DraftField: [Range<Int>]] = [:]
    /// Each disputed field's readings, in his order, with his words.
    private var candidates: [DraftField: [Read<DisputeValue>]] = [:]
    /// Each wish whose day his words gave twice: its days, in his order, with his words.
    private var wishCandidates: [Int: [Read<DisputeValue>]] = [:]
    /// Where the words of his last day begin, to read them again on or after his start.
    private var endAt: Int?
    private var stopCache: [Int: Bool] = [:]
    private var placeCache: [Int: Int?] = [:]
    var n: Int { tokens.count }

    init(text: String, garage: [GarageName], dates: DateContext) {
        self.text = text
        tokens = SentenceText.tokens(text)
        self.dates = dates
        self.garage = garage.map { (id: $0.id, parts: SentenceParse.parts(of: $0.name)) }
        reading = TripReading(text: text)
        consumed = Array(repeating: false, count: tokens.count)
        negated = Array(repeating: false, count: tokens.count)
        capitalises = tokens.dropFirst().contains { $0.kind == .word && $0.hasUpper }
    }

    // MARK: The clauses

    enum Clause {
        case returnTrip
        case duration(count: Int, nights: Bool, couple: Bool)
        /// Two readings of his joined by "or" ("3 or 4 days", "June 12 or 13", "$150 or $200", "my Camry or my Tacoma").
        case dispute(field: DraftField, candidates: [(value: DisputeValue, span: Range<Int>)])
        case limit(minutes: Int)
        /// `cents` nil: refused (more than two decimals).
        case budget(cents: Int?, kinds: [LodgingKind])
        /// A total: noted, never divided.
        case total(kinds: [LodgingKind])
        case lodging([LodgingKind])
        /// `eveningBlue`, `eveningGolden`: "blue hour", "golden hour" with no morning or evening word, read as the evening's.
        case wish(window: LightWindowKind, eveningBlue: Bool, eveningGolden: Bool, light: Range<Int>, place: Range<Int>, day: DayHit?)
        case start(DateReading, last: DateReading?)
        /// `at`: where the date's own words begin.
        case end(DateReading, at: Int)
        /// "by Friday": bounds a place, read as nothing, shown.
        case unusedDate
        /// `originAssumed`: one word at a sentence's start, whose capital proves nothing.
        case route(origin: Range<Int>?, destination: Range<Int>?, originAssumed: Bool)
        case via(Range<Int>)
        case vehicle(VehicleHit)
        case interests([Interest])
    }

    struct Match {
        var clause: Clause
        var span: Range<Int>
    }

    struct DayHit {
        var ref: DayRef
        var partOfDay: String?
        var span: Range<Int>
    }

    /// `words`: his words for the vehicle, without "in my".
    enum VehicleHit {
        case matched(UUID, words: Range<Int>)
        case several([UUID], words: Range<Int>)
        case notInGarage(words: Range<Int>)
        /// "in my car": his default vehicle, nothing to read.
        case generic
    }

    enum OpenList { case via, interests }

    // MARK: Run

    func run() {
        var i = 0
        var open: OpenList?
        while i < n {
            if let m = match(at: i, topLevel: true) {
                apply(m)
                switch m.clause {
                case .via: open = .via
                case .interests: open = .interests
                default: open = nil
                }
                i = m.span.upperBound
                continue
            }
            if isSeparator(i) { i += 1; continue }
            if let w = word(i), Self.negators.contains(w), !isNameNegator(i) {
                // "no hotels", "not via Missoula", "skip sunrise at …": the clause is left unread, never read as its opposite.
                var j = i
                while j < n, !isClauseBreak(j) { negated[j] = true; j += 1 }
                i = j
                open = nil
                continue
            }
            if open == .via, let end = scanPlace(from: i) {
                addVia(i..<end)
                i = end
                continue
            }
            if open == .interests, let hit = interest(at: i) {
                addInterests([hit.kind])
                mark(i..<hit.end)
                i = hit.end
                continue
            }
            open = nil
            i += 1
        }
        stayDestination()
        rereadEnd()
        scanOtherCandidates()
        scanAlternatives()
        clearDisputed()
        settle()
        reading.unread = unreadRanges()
        reading.reconcileDates(today: dates.today)
        reading.refreshProblems()
    }

    /// A dispute: neither reading is used (the Draft fills the default and shows "Assumed"); each is offered by name.
    private func clearDisputed() {
        for field in disputed {
            switch field {
            case .days: reading.dayCount = nil
            case .drivingLimit: reading.drivingLimitMinutes = nil
            case .budget: reading.nightlyBudgetCents = nil
            case .startDate: reading.startDay = nil
            case .endDate: reading.endDay = nil; endAt = nil
            case .vehicle: reading.vehicle = nil
            case .origin: reading.origin = nil
            default: break
            }
            reading.disputes.append(Dispute(field: field, candidates: candidates[field] ?? []))
        }
        for index in wishCandidates.keys.sorted() where reading.wishes.indices.contains(index) {
            reading.wishes[index].day = nil
            reading.disputes.append(Dispute(field: .wish, wish: index, candidates: wishCandidates[index] ?? []))
        }
        reading.disputes.sort(by: Dispute.inDraftOrder)
    }

    /// A second reading of his that disagrees with the first: the field is a dispute, and both are offered.
    private func conflict(_ field: DraftField, existing: Read<DisputeValue>?, new: Read<DisputeValue>) {
        disputed.insert(field)
        if let existing { addCandidate(field, existing) }
        addCandidate(field, new)
    }

    private func addCandidate(_ field: DraftField, _ candidate: Read<DisputeValue>) {
        if !(candidates[field] ?? []).contains(where: { $0.value == candidate.value }) {
            candidates[field, default: []].append(candidate)
        }
    }

    /// The only candidate: a count, budget, limit or start anywhere else in his unread words that disagrees is a second one.
    private func scanOtherCandidates() {
        func scan(_ field: DraftField, current: Read<DisputeValue>?, _ matcher: (Int) -> Match?, _ value: (Match) -> DisputeValue?) {
            guard let current, !disputed.contains(field) else { return }
            for i in 0..<n where !consumed[i] && !negated[i] {
                guard let m = matcher(i), let v = value(m), !m.span.contains(where: { consumed[$0] || negated[$0] }) else { continue }
                if v != current.value {
                    conflict(field, existing: current, new: Read(v, words: SentenceText.phrase(text, tokens, m.span)))
                    mark(m.span)
                }
            }
        }
        scan(.days, current: reading.dayCount.map { Read(.days($0.value), words: $0.words, basis: $0.basis) }, { self.duration(at: $0) }) { m in
            if case .duration(let count, let nights, let couple) = m.clause, !couple { return .days(count + (nights ? 1 : 0)) }
            return nil
        }
        scan(.budget, current: reading.nightlyBudgetCents.map { Read(.cents($0.value), words: $0.words, basis: $0.basis) }, { self.budget(at: $0) }) { m in
            if case .budget(let cents?, _) = m.clause { return .cents(cents) }
            return nil
        }
        scan(.drivingLimit, current: reading.drivingLimitMinutes.map { Read(.minutes($0.value), words: $0.words, basis: $0.basis) },
             { self.limit(at: $0) }) { m in
            if case .limit(let minutes) = m.clause { return .minutes(minutes) }
            return nil
        }
        scan(.startDate, current: reading.startDay.map { Read(.date($0.value), words: $0.words, basis: $0.basis) }, { self.start(at: $0) }) { m in
            if case .start(let date, _) = m.clause { return .date(date.day) }
            return nil
        }
    }

    /// The clause around tokens `span`: out to the nearest mark, "and" or "then" on each side.
    func clause(around span: Range<Int>) -> Range<Int> {
        var lower = span.lowerBound
        while lower > 0, !isClauseBreak(lower - 1) { lower -= 1 }
        var upper = span.upperBound
        while upper < n, !isClauseBreak(upper) { upper += 1 }
        return lower..<upper
    }

    /// Every word of the clause around `span` was read by a known rule (a filler counts as read; a negated word does not).
    func clauseFullyRead(_ span: Range<Int>) -> Bool {
        clause(around: span).allSatisfy { k in
            if negated[k] { return false }
            switch tokens[k].kind {
            case .separator, .symbol, .arrow, .dash, .slash: return true
            default: return consumed[k] || Self.fillers.contains(tokens[k].folded)
            }
        }
    }

    /// The tokens his words `range` cover.
    func tokenSpan(of range: Range<String.Index>?) -> Range<Int>? {
        guard let range else { return nil }
        let inside = tokens.indices.filter { range.contains(tokens[$0].range.lowerBound) }
        guard let first = inside.first, let last = inside.last else { return nil }
        return first..<(last + 1)
    }

    /// A nightly budget in a clause with a word that was not read ("$100 per person", "dinner under $50 a night") is no budget
    /// at all, and its words are shown; a kind of lodging named in it ("hotels") is still read.
    private func settle() {
        guard let budget = reading.nightlyBudgetCents else { return }
        if let span = tokenSpan(of: budget.words), clauseFullyRead(span) { return }
        for span in fieldSpans[.budget] ?? [] {
            var k = span.lowerBound
            while k < span.upperBound {
                if let kept = lodgingTerms(at: k, singular: true) { k = kept.end; continue }
                consumed[k] = false
                refused.insert(k)
                k += 1
            }
        }
        reading.nightlyBudgetCents = nil
    }

    /// "3 days in Tacoma", "a week in Glacier", "a long weekend in Glacier": with no destination read, the one place after a
    /// length of stay or a stay word and "in" is where he goes.
    private func stayDestination() {
        guard reading.destination == nil, !disputed.contains(.destination) else { return }
        var found: [Range<Int>] = []
        for k in 1..<max(1, n) where word(k) == "in" && !consumed[k] && !negated[k] {
            guard let before = word(k - 1), Self.stayBeforeIn.contains(before), let end = singlePlace(from: k + 1),
                  !((k + 1)..<end).contains(where: { consumed[$0] || negated[$0] }) else { continue }
            found.append((k + 1)..<end)
        }
        guard found.count == 1, let place = found.first else { return }
        reading.destination = placeRead(place)
        mark((place.lowerBound - 1)..<place.upperBound)
    }

    // MARK: Alternatives ("or")

    /// After a value whose words end at token `end`: marks, then "or" [maybe]; the token where the alternative begins.
    private func alternativeStart(after end: Int) -> Int? {
        var k = end
        while k < n, tokens[k].kind == .separator { k += 1 }
        guard word(k) == "or" else { return nil }
        k += 1
        if word(k) == "maybe" { k += 1 }
        guard k < n, !consumed[k], !negated[k] else { return nil }
        return k
    }

    /// A bare figure after "or" is the field's only when its clause ends there or its own unit follows ("or 4", "or 4 days";
    /// never "or 300 miles").
    private func endsAlternative(at e: Int, units: Set<String>) -> Bool {
        guard e < n, tokens[e].kind != .separator else { return true }
        guard let w = word(e) else { return false }
        return units.contains(w) || w == "and" || w == "then"
    }

    /// The "or" [maybe] before an alternative at `k` was read with it.
    private func markOr(before k: Int) {
        var j = k - 1
        if word(j) == "maybe" { j -= 1 }
        if word(j) == "or" { mark(j..<k) }
    }

    /// "the 13th", "13" after a date: that day in the month and year of `like`.
    private func bareDay(at k: Int, like: LocalDay) -> (end: Int, day: LocalDay)? {
        let j = word(k) == "the" ? k + 1 : k
        guard isDigitNumber(j), let d = tokens[j].number ?? tokens[j].ordinal, (1...31).contains(d) else { return nil }
        if let next = word(j + 1), DateWords.months[next] != nil { return nil }
        guard let day = LocalDay(iso: String(format: "%04d-%02d-%02d", like.year, like.month, d)) else { return nil }
        return (j + 1, day)
    }

    /// "for 3 days, or 4", "hotels under $200, or $250", "max 6 hours a day, or 7", "leaving June 12, 2027, or June 13, 2027",
    /// "on day 2, or day 3": a value of the same kind after "or" is a second candidate for the field it follows.
    private func scanAlternatives() {
        func after(_ words: Range<String.Index>?) -> Int? {
            tokenSpan(of: words).flatMap { alternativeStart(after: $0.upperBound) }
        }
        func offer<V: Hashable & Sendable>(_ field: DraftField, _ current: Read<V>?, _ value: V, _ span: Range<Int>,
                                           candidate: (V) -> DisputeValue) {
            guard let current, current.value != value else { return }
            conflict(field, existing: Read(candidate(current.value), words: current.words, basis: current.basis),
                     new: Read(candidate(value), words: SentenceText.phrase(text, tokens, span)))
            mark(span)
            markOr(before: span.lowerBound)
        }
        if let count = reading.dayCount, !disputed.contains(.days), let k = after(count.words), let c = self.count(at: k),
           endsAlternative(at: k + c.length, units: Set(Self.lengthUnits.keys)) {
            var end = k + c.length
            var nights = false
            if case .fromWords(.daysFromNights) = count.basis { nights = true }
            var per = 1
            if let unit = word(end), let length = Self.lengthUnits[unit] { nights = length.nights; per = length.days; end += 1 }
            offer(.days, count, c.value * per + (nights ? 1 : 0), k..<end) { .days($0) }
        }
        if let budget = reading.nightlyBudgetCents, !disputed.contains(.budget), let k = after(budget.words) {
            if let m = money(at: k), let cents = m.cents {
                offer(.budget, budget, cents, k..<m.end) { .cents($0) }
            } else if isDigitNumber(k), let dollars = tokens[k].number, endsAlternative(at: k + 1, units: []) {
                offer(.budget, budget, dollars * 100, k..<(k + 1)) { .cents($0) }
            }
        }
        if let limit = reading.drivingLimitMinutes, !disputed.contains(.drivingLimit), let k = after(limit.words),
           let c = self.count(at: k), endsAlternative(at: k + c.length, units: Self.hourUnits) {
            var end = k + c.length
            if let unit = word(end), Self.hourUnits.contains(unit) { end += 1 }
            offer(.drivingLimit, limit, c.value * 60, k..<end) { .minutes($0) }
        }
        for field in [DraftField.startDate, .endDate] where !disputed.contains(field) {
            guard let current = field == .startDate ? reading.startDay : reading.endDay, let k = after(current.words) else { continue }
            let context = field == .endDate ? reading.startDay.map { dates.startingOn($0.value) } ?? dates : dates
            if let bare = bareDay(at: k, like: current.value) {
                offer(field, current, bare.day, k..<bare.end) { .date($0) }
            } else if let date = DateWords.match(tokens, at: k, context: context, afterLead: true) {
                offer(field, current, date.reading.day, k..<date.end) { .date($0) }
            }
        }
        for (index, wish) in reading.wishes.enumerated() {
            guard let day = wish.day, let k = after(day.words) else { continue }
            let other: (ref: DayRef, span: Range<Int>)?
            if let hit = dayRef(at: k) {
                other = (hit.ref, hit.span)
            } else if case .day = day.value, let c = self.count(at: k) {
                other = (.day(c.value), k..<(k + c.length))
            } else {
                other = nil
            }
            guard let other, other.ref != day.value else { continue }
            var list = wishCandidates[index] ?? [Read(.day(day.value), words: day.words, basis: day.basis)]
            if !list.contains(where: { $0.value == .day(other.ref) }) {
                list.append(Read(.day(other.ref), words: SentenceText.phrase(text, tokens, other.span)))
            }
            wishCandidates[index] = list
            mark(other.span)
            markOr(before: other.span.lowerBound)
        }
    }

    /// An open last day (a weekday, "the 15th", a month and day with no year) is read again on or after his start; a weekday
    /// on the start's own weekday is the next one ("leaving Friday, back Friday" is a week).
    private func rereadEnd() {
        guard let at = endAt, let last = reading.endDay, let start = reading.startDay?.value, case .fromWords(.openDate) = last.basis,
              let date = DateWords.match(tokens, at: at, context: dates.startingOn(start), afterLead: true) else { return }
        let day = date.isWeekday && date.reading.day == start ? date.reading.day.adding(days: 7) : date.reading.day
        reading.endDay = Read(day, words: last.words, basis: .fromWords(.openDate(day)))
    }

    func isClauseBreak(_ k: Int) -> Bool {
        tokens[k].kind == .separator || ["and", "then"].contains(word(k) ?? "")
    }

    /// The sentence's start: its first token, or after ". ", "! ", "? ".
    private func sentenceStart(_ i: Int) -> Bool {
        i == 0 || (tokens[i - 1].kind == .separator && [".", "!", "?"].contains(tokens[i - 1].folded))
    }

    /// Every clause that may start at `i`, in priority order. `topLevel` adds the route, which may begin with a bare place.
    func match(at i: Int, topLevel: Bool) -> Match? {
        // "back home by June 15" is his last day, not only the way back.
        if word(i) == "back" || word(i) == "home", let m = endDate(at: i) { return m }
        if let m = returnTrip(at: i) { return m }
        if let m = duration(at: i) { return m }
        if let m = limit(at: i) { return m }
        if let m = budget(at: i) { return m }
        if let m = lodging(at: i) { return m }
        if let m = wish(at: i) { return m }
        if let m = endDate(at: i) { return m }
        if let m = unusedDate(at: i) { return m }
        if let m = start(at: i) { return m }
        if topLevel, let m = route(at: i) { return m }
        if let m = via(at: i) { return m }
        if let m = vehicle(at: i) { return m }
        if let m = interests(at: i) { return m }
        return nil
    }

    /// True where a place must end: a keyword clause, a day reference or a time word begins here.
    private func stops(at k: Int) -> Bool {
        if let cached = stopCache[k] { return cached }
        let result = isHardStop(k) || match(at: k, topLevel: false) != nil || dayRef(at: k) != nil || timeBoundary(k)
            || (Self.negators.contains(word(k) ?? "") && !isNameNegator(k))
        stopCache[k] = result
        return result
    }

    /// "in June", "on 6/12", "at the end of …", "during the summer": a time, which ends a place.
    private func timeBoundary(_ k: Int) -> Bool {
        guard let w = word(k), Self.timePrepositions.contains(w), let next = word(k + 1) else { return false }
        if DateWords.months[next] != nil || DateWords.weekdays[next] != nil || Self.seasons.contains(next)
            || DateWords.partsOfDay.contains(next) || ["early", "late", "mid"].contains(next) { return true }
        if next == "the", let third = word(k + 2), Self.theTimes.contains(third) { return true }
        return isDigitNumber(k + 1)
    }

    // MARK: Applying

    private func apply(_ m: Match) {
        let words = SentenceText.phrase(text, tokens, m.span)
        switch m.clause {
        case .returnTrip:
            if reading.returnToStart == nil { reading.returnToStart = Read(true, words: words) }
            mark(m.span)
        case .dispute(let field, let readings):
            // Two readings of his joined by "or": neither is used; both are offered by name.
            disputed.insert(field)
            for candidate in readings {
                addCandidate(field, Read(candidate.value, words: SentenceText.phrase(text, tokens, candidate.span)))
            }
            mark(m.span)
        case .duration(let count, let nights, let couple):
            let days = nights ? count + 1 : count
            let inRange = nights ? TripReading.nightCountRange.contains(count) : TripReading.dayCountRange.contains(count)
            guard inRange, TripReading.dayCountRange.contains(days) else {
                reading.notes.append(.outOfRange(.days, words: words)); mark(m.span); return
            }
            let basis: ReadBasis = couple ? .fromWords(nights ? .coupleOfNights : .coupleOfDays)
                : nights ? .fromWords(.daysFromNights(nights: count, days: days))
                : .fromWords(.asWritten)
            setSingle(&reading.dayCount, Read(days, words: words, basis: basis), field: .days, span: m.span) { .days($0) }
        case .limit(let minutes):
            guard TripReading.drivingLimitRange.contains(minutes) else {
                reading.notes.append(.outOfRange(.drivingLimit, words: words)); mark(m.span); return
            }
            setSingle(&reading.drivingLimitMinutes, Read(minutes, words: words), field: .drivingLimit, span: m.span) { .minutes($0) }
        case .budget(let maybeCents, let kinds):
            addLodging(kinds)
            guard let cents = maybeCents, TripReading.budgetCentsRange.contains(cents) else {
                reading.notes.append(.outOfRange(.budget, words: words)); mark(m.span); return
            }
            setSingle(&reading.nightlyBudgetCents, Read(cents, words: words), field: .budget, span: m.span) { .cents($0) }
        case .total(let kinds):
            addLodging(kinds)
            reading.notes.append(.notUsed(.budget, words: words))
            mark(m.span)
        case .lodging(let kinds):
            addLodging(kinds)
            mark(m.span)
        case .wish(let window, let eveningBlue, let eveningGolden, let light, let place, let day):
            mark(m.span)
            guard reading.wishes.count < TripReading.maxWishes else {
                if !reading.notes.contains(.tooMany(.wish, kept: TripReading.maxWishes)) {
                    reading.notes.append(.tooMany(.wish, kept: TripReading.maxWishes))
                }
                return
            }
            let placeWords = SentenceText.phrase(text, tokens, place)
            let windowBasis: ReadBasis = eveningBlue ? .fromWords(.eveningBlueHour) : eveningGolden ? .fromWords(.eveningGoldenHour)
                : .fromWords(.asWritten)
            reading.wishes.append(WishReading(
                window: Read(window, words: SentenceText.phrase(text, tokens, light), basis: windowBasis),
                place: Read(String(text[placeWords]), words: placeWords, basis: .fromWords(.openClass)),
                day: day.map { Read($0.ref, words: SentenceText.phrase(text, tokens, $0.span)) }))
        case .start(let date, let last):
            let basis: ReadBasis = date.isAssumed ? .fromWords(.openDate(date.day)) : .fromWords(.asWritten)
            let read = Read(date.day, words: words, basis: basis)
            if let existing = reading.startDay, existing.value != date.day {
                conflict(.startDate, existing: Read(.date(existing.value), words: existing.words, basis: existing.basis),
                         new: Read(.date(date.day), words: words, basis: basis))
                mark(m.span)
                return
            }
            if reading.startDay == nil { reading.startDay = read }
            fieldSpans[.startDate, default: []].append(m.span)
            if let last {
                let lastBasis: ReadBasis = last.isAssumed ? .fromWords(.openDate(last.day)) : .fromWords(.asWritten)
                if let existing = reading.endDay {
                    if existing.value != last.day {
                        conflict(.endDate, existing: Read(.date(existing.value), words: existing.words, basis: existing.basis),
                                 new: Read(.date(last.day), words: words, basis: lastBasis))
                    }
                } else {
                    reading.endDay = Read(last.day, words: words, basis: lastBasis)
                }
                fieldSpans[.endDate, default: []].append(m.span)
            }
            mark(m.span)
        case .end(let date, let at):
            if reading.endDay == nil { endAt = at }
            let basis: ReadBasis = date.isAssumed ? .fromWords(.openDate(date.day)) : .fromWords(.asWritten)
            setSingle(&reading.endDay, Read(date.day, words: words, basis: basis), field: .endDate, span: m.span) { .date($0) }
        case .unusedDate:
            break
        case .route(let origin, let destination, let originAssumed):
            if let origin {
                var read = placeRead(origin)
                read.basis = .fromWords(originAssumed ? .originAtSentenceStart : .openClass)
                if let existing = reading.origin {
                    if !samePlace(existing.value, read.value) {
                        // Two starts in his words ("Great Falls to Glacier, a gift from Dad"): a dispute, both offered.
                        conflict(.origin, existing: Read(.place(existing.value), words: existing.words, basis: existing.basis),
                                 new: Read(.place(read.value), words: read.words, basis: read.basis))
                    }
                } else {
                    reading.origin = read
                }
                mark(m.span.lowerBound..<origin.upperBound)
            } else {
                mark(m.span.lowerBound..<(m.span.lowerBound + 1))
            }
            if let destination {
                var read = placeRead(destination)
                read.basis = .fromWords(.openClass)
                if origin == nil, let start = reading.origin, samePlace(start.value, read.value) {
                    // "to <where he starts>" again: the way back, never a new destination.
                    var lower = destination.lowerBound - 1
                    if lower > 0, let w = word(lower - 1), ["back", "returning", "return"].contains(w) { lower -= 1 }
                    if reading.returnToStart == nil {
                        reading.returnToStart = Read(true, words: SentenceText.phrase(text, tokens, lower..<destination.upperBound))
                    }
                    mark(lower..<destination.upperBound)
                    return
                }
                if let previous = reading.destination, !samePlace(previous.value, read.value) {
                    // "from A to B … to C": B is on the way.
                    if reading.via.count < TripReading.maxVia { reading.via.append(previous) }
                    else { noteTooManyVia() }
                }
                reading.destination = read
                mark((origin == nil ? m.span.lowerBound : destination.lowerBound - 1)..<destination.upperBound)
            }
        case .via(let place):
            mark(m.span.lowerBound..<place.lowerBound)
            addVia(place)
        case .vehicle(let hit):
            switch hit {
            case .generic:
                mark(m.span)
            case .matched(let id, let range):
                setVehicle(.matched(Read(id, words: SentenceText.phrase(text, tokens, range), basis: .fromWords(.openClass))), span: m.span)
            case .several(let ids, let range):
                setVehicle(.several(words: SentenceText.phrase(text, tokens, range), ids: ids), span: m.span)
            case .notInGarage(let range):
                setVehicle(.notInGarage(words: SentenceText.phrase(text, tokens, range)), span: m.span)
            }
        case .interests(let kinds):
            addInterests(kinds)
            mark(m.span)
        }
    }

    /// A field read once: a second reading that agrees is taken as read; one that disagrees makes the field a dispute, and
    /// both are offered (`clearDisputed`).
    private func setSingle<V: Hashable & Sendable>(_ value: inout Read<V>?, _ read: Read<V>, field: DraftField, span: Range<Int>,
                                                   candidate: (V) -> DisputeValue) {
        if let existing = value, existing.value != read.value {
            conflict(field, existing: Read(candidate(existing.value), words: existing.words, basis: existing.basis),
                     new: Read(candidate(read.value), words: read.words, basis: read.basis))
        } else {
            if value == nil { value = read }
            fieldSpans[field, default: []].append(span)
        }
        mark(span)
    }

    private func setVehicle(_ value: VehicleReading, span: Range<Int>) {
        if let existing = reading.vehicle, !Self.sameVehicle(existing, value) {
            func candidate(_ v: VehicleReading) -> Read<DisputeValue> {
                switch v {
                case .matched(let read): Read(.vehicle(read.value), words: read.words, basis: read.basis)
                case .several(let words, let ids): Read(.vehicleWords(String(text[words]), ids: ids), words: words)
                case .notInGarage(let words): Read(.vehicleWords(String(text[words]), ids: []), words: words)
                }
            }
            disputed.insert(.vehicle)
            addCandidate(.vehicle, candidate(existing))
            addCandidate(.vehicle, candidate(value))
        } else {
            if reading.vehicle == nil { reading.vehicle = value }
            fieldSpans[.vehicle, default: []].append(span)
        }
        mark(span)
    }

    /// One vehicle read twice, whatever words named it.
    static func sameVehicle(_ a: VehicleReading, _ b: VehicleReading) -> Bool {
        switch (a, b) {
        case (.matched(let x), .matched(let y)): x.value == y.value
        case (.several(_, let x), .several(_, let y)): Set(x) == Set(y)
        case (.notInGarage, .notInGarage): true
        default: false
        }
    }

    private func addVia(_ place: Range<Int>) {
        mark(place)
        let read = placeRead(place)
        if reading.via.contains(where: { samePlace($0.value, read.value) }) { return }
        guard reading.via.count < TripReading.maxVia else { noteTooManyVia(); return }
        reading.via.append(read)
    }

    private func noteTooManyVia() {
        let note = ReadingNote.tooMany(.via, kept: TripReading.maxVia)
        if !reading.notes.contains(note) { reading.notes.append(note) }
    }

    private func addLodging(_ kinds: [LodgingKind]) {
        for kind in kinds where !reading.lodgingKinds.contains(kind) { reading.lodgingKinds.append(kind) }
    }

    private func addInterests(_ kinds: [Interest]) {
        for kind in kinds where !reading.interests.contains(kind) { reading.interests.append(kind) }
    }

    /// A place in his words: open words (any run of words may be a name).
    private func placeRead(_ range: Range<Int>) -> Read<String> {
        let words = SentenceText.phrase(text, tokens, range)
        return Read(String(text[words]), words: words, basis: .fromWords(.openClass))
    }

    /// Two readings of one place: the same words, a leading "the" aside.
    func samePlace(_ a: String, _ b: String) -> Bool { Self.placeKey(a) == Self.placeKey(b) }

    static func placeKey(_ s: String) -> [String] {
        var parts = Self.parts(of: s)
        if parts.first == "the", parts.count > 1 { parts.removeFirst() }
        return parts
    }

    private func mark(_ span: Range<Int>) {
        for k in span where k >= 0 && k < n { consumed[k] = true }
    }

    // MARK: Small readers

    func word(_ k: Int) -> String? { k >= 0 && k < n && tokens[k].isWordLike ? tokens[k].folded : nil }

    private func words(_ sequence: [String], at k: Int) -> Bool {
        guard k >= 0, k + sequence.count <= n else { return false }
        return sequence.indices.allSatisfy { word(k + $0) == sequence[$0] }
    }

    private func firstOf(_ sequences: [[String]], at k: Int) -> Int? {
        sequences.first { words($0, at: k) }.map(\.count)
    }

    func isSeparator(_ k: Int) -> Bool {
        k < n && (tokens[k].kind == .separator || ["and", "then"].contains(word(k) ?? ""))
    }

    private func isHardStop(_ k: Int) -> Bool {
        guard k < n else { return true }
        switch tokens[k].kind {
        case .word, .number, .ordinal: return Self.hardStops.contains(tokens[k].folded)
        default: return true
        }
    }

    private func isDigitNumber(_ k: Int) -> Bool {
        guard k >= 0, k < n, tokens[k].isDigits else { return false }
        return tokens[k].number != nil || tokens[k].ordinal != nil
    }

    /// A clause starts at `k`: the sentence's start, after a mark, or after "and", "then", "for", "over".
    private func clauseStart(_ k: Int) -> Bool {
        guard k > 0 else { return true }
        switch tokens[k - 1].kind {
        case .separator, .arrow, .dash: return true
        default: return ["and", "then", "for", "over"].contains(tokens[k - 1].folded)
        }
    }

    /// A count: digits, a number word, or a tens word and a unit ("twenty one"). Returns the value and its token count.
    func count(at k: Int) -> (value: Int, length: Int)? {
        guard k >= 0, k < n, let value = tokens[k].number else { return nil }
        if SentenceText.isTens(value), k + 1 < n, let unit = tokens[k + 1].number, (1...9).contains(unit),
           tokens[k + 1].folded.allSatisfy(\.isLetter) {
            return (value + unit, 2)
        }
        return (value, 1)
    }

    // MARK: Matchers (also the validator's evidence: a model's figure counts only where one of these finds it)

    func returnTrip(at i: Int) -> Match? {
        firstOf(Self.returnPhrases, at: i).map { Match(clause: .returnTrip, span: i..<(i + $0)) }
    }

    func duration(at i: Int) -> Match? {
        var k = i
        // "for 3 days", "in 3 days" (not "leaving in 3 days": a start, left unread).
        let lead = word(k) == "for" || (word(k) == "in" && !(word(k - 1).map { DateWords.startLeads.contains($0) || ["leave", "leaving"].contains($0) } ?? false))
        if lead { k += 1 }
        var value: Int?
        var couple = false
        if word(k) == "a" || word(k) == "an" {
            guard lead || clauseStart(i) else { return nil }
            if word(k + 1) == "couple" { couple = true; value = 2; k += 2 }
            else if let unit = word(k + 1), let length = Self.lengthUnits[unit] {
                // "a day or two", "a week or two": two counts he has not chosen between.
                if word(k + 2) == "or", let second = count(at: k + 3), word(k + 3 + second.length) == nil {
                    let extra = length.nights ? 1 : 0
                    return Match(clause: .dispute(field: .days, candidates: [(value: .days(length.days + extra), span: k..<(k + 2)),
                                                                            (value: .days(second.value * length.days + extra),
                                                                             span: (k + 3)..<(k + 3 + second.length))]),
                                 span: i..<(k + 3 + second.length))
                }
                value = 1; k += 1
            }
            else if count(at: k + 1) != nil { k += 1 }
            else { return nil }
        } else if word(k) == "couple" {
            guard lead || clauseStart(i) else { return nil }
            couple = true; value = 2; k += 1
        }
        if couple, word(k) == "of" { k += 1 }
        if value == nil {
            guard let c = count(at: k) else { return nil }
            if !lead, word(k - 1) == "in" { return nil }   // judged at "in", and refused there
            // "3 or 4 days", "3-4 days", "3 to 4 days": two counts he has not chosen between, read at the first.
            if k >= 2, word(k - 1) == "or" || word(k - 1) == "to" || tokens[k - 1].kind == .dash, count(at: k - 2) != nil { return nil }
            // "3 days or 5 days", "a week or 10 days": the second of two lengths he has not chosen between is not read either.
            if k >= 3, word(k - 1) == "or", let u = word(k - 2), Self.lengthUnits[u] != nil,
               count(at: k - 3) != nil || word(k - 3) == "a" || word(k - 3) == "an" { return nil }
            let j = k + c.length
            if word(j) == "or" || word(j) == "to" || (j < n && tokens[j].kind == .dash), let second = count(at: j + 1),
               let unit = word(j + 1 + second.length), let length = Self.lengthUnits[unit] {
                let extra = length.nights ? 1 : 0
                let unitAt = j + 1 + second.length
                return Match(clause: .dispute(field: .days, candidates: [(value: .days(c.value * length.days + extra), span: k..<(k + c.length)),
                                                                        (value: .days(second.value * length.days + extra),
                                                                         span: (j + 1)..<(unitAt + 1))]),
                             span: i..<(unitAt + 1))
            }
            value = c.value
            k += c.length
        }
        guard let unit = word(k), let length = Self.lengthUnits[unit], let amount = value else { return nil }
        // "a day or two"
        if word(k + 1) == "or", count(at: k + 2) != nil || word(k + 2) == "a" || word(k + 2) == "an" { return nil }
        // "a night at Many Glacier": a stay on the way, not the trip's length.
        if amount == 1, !couple, length.nights, word(k + 1) == "in" || word(k + 1) == "at" { return nil }
        return Match(clause: .duration(count: amount * length.days, nights: length.nights, couple: couple), span: i..<(k + 1))
    }

    func limit(at i: Int) -> Match? {
        var k = i
        if word(k) == "drive" || word(k) == "driving" { k += 1 }
        let lead = firstOf(Self.limitLeads, at: k)
        k += lead ?? 0
        let minutes: Int
        if let c = count(at: k) {
            minutes = c.value * 60
            k += c.length
        } else if let tenths = hourTenths(at: k) {
            // "6.5 hours a day": one decimal place of hours, six minutes a tenth.
            minutes = tenths * 6
            k += 1
        } else {
            return nil
        }
        guard let unit = word(k), Self.hourUnits.contains(unit) else { return nil }
        k += 1
        k += firstOf([["of", "driving"], ["of", "drive"], ["driving"], ["behind", "the", "wheel"]], at: k) ?? 0
        if word(k) == "of" { return nil }   // "4 hours of hiking"
        let perDay = firstOf(Self.perDay, at: k)
        k += perDay ?? 0
        if perDay != nil, word(k) == "of", !["driving", "drive"].contains(word(k + 1) ?? "") { return nil }   // "a day of hiking"
        guard lead != nil || perDay != nil else { return nil }
        return Match(clause: .limit(minutes: minutes), span: i..<k)
    }

    /// "6.5": hours with one decimal place, in tenths of an hour; nil for any other figure.
    private func hourTenths(at k: Int) -> Int? {
        guard k >= 0, k < n, case .decimal = tokens[k].kind else { return nil }
        let parts = tokens[k].folded.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[1].count == 1, let whole = Int(parts[0]), let tenth = Int(parts[1]),
              parts[0].allSatisfy(\.isASCII), parts[1].allSatisfy(\.isASCII) else { return nil }
        return whole * 10 + tenth
    }

    /// "$200 a night for food", "a budget of $50 a night for gas": "for" and words that name neither lodging, nor a length of
    /// stay, nor anyone in particular (fillers only: "for us") say what the money is for, so it is no lodging budget. Kept:
    /// "for 3 nights", "for the night", "for the trip", "for our stay", "for a hotel", "for 2 rooms", "for us".
    private func purposeFollows(at k: Int) -> Bool {
        guard word(k) == "for" else { return false }
        let j = k + 1
        var end = j
        while end < n, !isClauseBreak(end) { end += 1 }
        guard end > j else { return false }
        var a = j
        if let w = word(a), ["a", "an", "the", "our", "each", "every", "one"].contains(w) { a += 1 }
        if let c = count(at: a) { a += c.length }
        if let unit = word(a), Self.lengthUnits[unit] != nil { return false }
        if firstOf(Self.stayTails, at: j) != nil { return false }
        if lodgingTerms(at: a, singular: true) != nil || firstOf(Self.lodgingLeads, at: a) != nil { return false }
        return !(j..<end).allSatisfy { tokens[$0].kind == .separator || Self.fillers.contains(tokens[$0].folded) }
    }

    /// A money figure: "$200", "$89.50", "200 dollars"; never a figure with a distance or time unit after it.
    func money(at k: Int) -> (cents: Int?, end: Int)? {
        guard k >= 0, k < n else { return nil }
        if case .money(let cents) = tokens[k].kind {
            if let next = word(k + 1), Self.nonMoneyUnits.contains(next) { return nil }
            return (cents, Self.dollarWords.contains(word(k + 1) ?? "") ? k + 2 : k + 1)
        }
        if let value = tokens[k].number, tokens[k].isDigits, Self.dollarWords.contains(word(k + 1) ?? "") { return (value * 100, k + 2) }
        return nil
    }

    private func perNight(at k: Int) -> Int? {
        if let length = firstOf(Self.perNight, at: k) { return k + length }
        if k < n, tokens[k].kind == .slash, word(k + 1) == "night" || word(k + 1) == "nt" { return k + 2 }
        return nil
    }

    /// A nightly budget only with its per-night words or a lodging word governing it; a total is matched as `.total`.
    func budget(at i: Int) -> Match? {
        var k = i
        if word(k) == "with" { k += 1 }
        var kinds: [LodgingKind] = []
        var lodgingLead = false
        if let hit = lodgingTerms(at: k, singular: true) { kinds = hit.kinds; k = hit.end; lodgingLead = true }
        else if let length = firstOf(Self.lodgingLeads, at: k) { k += length; lodgingLead = true }
        let comparator = firstOf(Self.comparators, at: k)
        k += comparator ?? 0
        var budgetWord = false
        if comparator == nil, !lodgingLead {
            if words(["a", "budget"], at: k) { k += 2; budgetWord = true }
            else if word(k) == "budget" { k += 1; budgetWord = true }
            if budgetWord, word(k) == "of" { k += 1 }
            if !budgetWord, word(k) == "a", k + 1 < n, case .money = tokens[k + 1].kind { k += 1 }
        }
        var found = money(at: k)
        // A bare number only when nothing follows it in its clause, or its night does ("under 5000 feet" is no price).
        if found == nil, lodgingLead, comparator != nil, k < n, let value = tokens[k].number, tokens[k].isDigits,
           k + 1 >= n || isClauseBreak(k + 1) || perNight(at: k + 1) != nil {
            found = (cents: value * 100, end: k + 1)
        }
        guard let figure = found else { return nil }
        let moneyAt = k
        k = figure.end
        // "$150 or $200": two figures he has not chosen between.
        if word(k) == "or", let first = figure.cents, let second = money(at: k + 1), let secondCents = second.cents {
            let end = perNight(at: second.end) ?? second.end
            return Match(clause: .dispute(field: .budget, candidates: [(value: .cents(first), span: moneyAt..<figure.end),
                                                                      (value: .cents(secondCents), span: (k + 1)..<second.end)]),
                         span: i..<end)
        }
        if let length = firstOf(Self.totalMarkers, at: k) { return Match(clause: .total(kinds: kinds), span: i..<(k + length)) }
        // "$600 for 3 nights": the figure is a total; "for 3 nights" stays the trip's length.
        if word(k) == "for", let c = count(at: k + 1), let unit = word(k + 1 + c.length), Self.dayUnits[unit] != nil {
            return Match(clause: .total(kinds: kinds), span: i..<k)
        }
        let night = perNight(at: k)
        k = night ?? k
        if night != nil, word(k) == "budget" { k += 1 }
        if (lodgingLead && comparator != nil) || night != nil {
            if purposeFollows(at: k) { return nil }
            return Match(clause: .budget(cents: figure.cents, kinds: kinds), span: i..<k)
        }
        if budgetWord { return Match(clause: .total(kinds: kinds), span: i..<k) }
        return nil
    }

    /// "hotels", "RV parks", "hotels or motels"; a singular form ("hotel") only where `singular` allows it.
    private func lodgingTerms(at k: Int, singular: Bool) -> (kinds: [LodgingKind], end: Int)? {
        func term(_ j: Int) -> (LodgingKind, Int)? {
            guard let w = word(j) else { return nil }
            if w == "rv", let p = word(j + 1), p == "parks" || (singular && p == "park") { return (.rvPark, j + 2) }
            if let kind = Self.lodgingPlurals[w] { return (kind, j + 1) }
            if singular, let kind = Self.lodgingSingulars[w] { return (kind, j + 1) }
            return nil
        }
        guard let first = term(k) else { return nil }
        var kinds = [first.0]
        var end = first.1
        while end < n, word(end) == "or" || word(end) == "and" || tokens[end].folded == ",", let next = term(end + 1) {
            if !kinds.contains(next.0) { kinds.append(next.0) }
            end = next.1
        }
        return (kinds, end)
    }

    func lodging(at i: Int) -> Match? {
        var k = i
        k += firstOf([["staying"], ["stay"], ["sleeping"], ["sleep"], ["with"]], at: k) ?? 0
        if word(k) == "in" || word(k) == "at" { k += 1 }
        var singular = false
        if word(k) == "a" || word(k) == "an" { k += 1; singular = true }
        guard let hit = lodgingTerms(at: k, singular: singular) else { return nil }
        return Match(clause: .lodging(hit.kinds), span: i..<hit.end)
    }

    func dayRef(at i: Int) -> DayHit? {
        var k = i
        let on = word(k) == "on"
        if on { k += 1 }
        if word(k) == "day", let c = count(at: k + 1), c.value >= 1 {
            return DayHit(ref: .day(c.value), partOfDay: nil, span: i..<(k + 1 + c.length))
        }
        if word(k) == "the" {
            if k + 1 < n, let ordinal = tokens[k + 1].ordinal, ordinal >= 1, let unit = word(k + 2), Self.dayUnitsOfAWish.contains(unit) {
                return DayHit(ref: .day(ordinal), partOfDay: unit == "day" ? nil : unit, span: i..<(k + 3))
            }
            if word(k + 1) == "last", let unit = word(k + 2), Self.dayUnitsOfAWish.contains(unit) {
                return DayHit(ref: .last, partOfDay: unit == "day" ? nil : unit, span: i..<(k + 3))
            }
        }
        if on, let w = word(k), let weekday = DateWords.weekdays[w] {
            if let part = word(k + 1), ["morning", "evening", "night"].contains(part) {
                return DayHit(ref: .weekday(weekday), partOfDay: part, span: i..<(k + 2))
            }
            return DayHit(ref: .weekday(weekday), partOfDay: nil, span: i..<(k + 1))
        }
        return nil
    }

    /// "Saturday morning" right after a wish's place: that wish's day (no other slot takes a bare weekday).
    private func bareWeekday(at i: Int) -> DayHit? {
        guard let w = word(i), let weekday = DateWords.weekdays[w] else { return nil }
        if let part = word(i + 1), ["morning", "evening", "night"].contains(part) {
            return DayHit(ref: .weekday(weekday), partOfDay: part, span: i..<(i + 2))
        }
        return DayHit(ref: .weekday(weekday), partOfDay: nil, span: i..<(i + 1))
    }

    enum Light: Equatable { case fixed(LightWindowKind), golden, blue }

    func light(at k: Int) -> (light: Light, end: Int)? {
        for (sequence, light) in Self.lights where words(sequence, at: k) { return (light, k + sequence.count) }
        return nil
    }

    func wish(at i: Int) -> Match? {
        var k = i
        if let w = word(k), Self.wishLeads.contains(w) { k += 1 }
        let before = dayRef(at: k)
        if let before { k = before.span.upperBound }
        if word(k) == "the" { k += 1 }
        guard let found = light(at: k) else { return nil }
        let lightSpan = k..<found.end
        k = found.end
        var day = before
        if day == nil, let mid = dayRef(at: k) { day = mid; k = mid.span.upperBound }
        guard let prep = word(k), Self.wishPrepositions.contains(prep), let placeEnd = singlePlace(from: k + 1) else { return nil }
        let place = (k + 1)..<placeEnd
        k = placeEnd
        if day == nil, let after = dayRef(at: k) ?? bareWeekday(at: k) { day = after; k = after.span.upperBound }
        let part = day?.partOfDay
        let (window, assumed): (LightWindowKind, Bool) = switch found.light {
        case .fixed(let kind): (kind, false)
        case .golden: (part == "morning" ? .goldenMorning : .goldenEvening, false)
        case .blue: part == "morning" ? (.blueMorning, false) : part == "evening" ? (.blueEvening, false) : (.blueEvening, true)
        }
        let eveningGolden = found.light == .golden && part != "morning" && part != "evening"
        return Match(clause: .wish(window: window, eveningBlue: assumed, eveningGolden: eveningGolden, light: lightSpan, place: place, day: day),
                     span: i..<k)
    }

    /// His last day: "returning June 15", "home by June 15, 2027", "until …", "through Friday".
    private func endDate(at i: Int) -> Match? {
        guard let length = firstOf(Self.endLeads, at: i) else { return nil }
        var k = i + length
        if word(k) == "on" { k += 1 }
        guard let date = DateWords.match(tokens, at: k, context: dates, afterLead: true) else { return nil }
        return Match(clause: .end(date.reading, at: k), span: i..<date.end)
    }

    /// "by Friday", "around the 4th": a date that is neither a start nor his last day; it ends a place and is shown unread.
    private func unusedDate(at i: Int) -> Match? {
        guard let w = word(i), Self.unusedDateLeads.contains(w) else { return nil }
        var k = i + 1
        if word(k) == "the", let w2 = word(k + 1), ["end", "middle", "beginning", "start"].contains(w2), word(k + 2) == "of" { k += 3 }
        if let date = DateWords.matchRange(tokens, at: k, context: dates, afterLead: true) {
            return Match(clause: .unusedDate, span: i..<date.end)
        }
        if let w3 = word(k), DateWords.months[w3] != nil || Self.seasons.contains(w3) {
            return Match(clause: .unusedDate, span: i..<(k + 1))
        }
        return nil
    }

    private func start(at i: Int) -> Match? {
        // "and back home on Sunday": a date right after the way back is his last day, never a start; left unread.
        if let previous = word(i - 1), previous == "back" || previous == "home" { return nil }
        if word(i) == "between" {
            guard let first = DateWords.match(tokens, at: i + 1, context: dates, afterLead: true), word(first.end) == "and",
                  let second = DateWords.match(tokens, at: first.end + 1, context: dates.startingOn(first.reading.day), afterLead: true),
                  second.reading.day >= first.reading.day else { return nil }
            return Match(clause: .start(first.reading, last: second.reading), span: i..<second.end)
        }
        if word(i - 1) == "or" { return nil }   // "June 12 or June 13": the second of two he has not chosen between
        var k = i
        var lead = false
        if let w = word(k), DateWords.startLeads.contains(w) {
            k += 1
            lead = true
            if word(k) == "on" { k += 1 }
        }
        guard let found = DateWords.matchRange(tokens, at: k, context: dates, afterLead: lead) else { return nil }
        if word(found.end) == "or" {
            // "June 12 or June 13", "June 12 or 13", "Friday or Saturday": two dates he has not chosen between.
            var second = DateWords.match(tokens, at: found.end + 1, context: dates, afterLead: true).map { (end: $0.end, day: $0.reading.day) }
            if second == nil, found.end + 1 < n, tokens[found.end + 1].isDigits, let d = tokens[found.end + 1].number ?? tokens[found.end + 1].ordinal,
               let day = LocalDay(iso: String(format: "%04d-%02d-%02d", found.start.day.year, found.start.day.month, d)) {
                second = (end: found.end + 2, day: day)
            }
            if let second {
                // "June 12 or 13": the second's words carry the month he gave the first.
                let next = found.end + 1
                let bare = (tokens[next].number != nil || tokens[next].ordinal != nil) && DateWords.months[word(next + 1) ?? ""] == nil
                let secondWords = bare ? k..<second.end : next..<second.end
                return Match(clause: .dispute(field: .startDate, candidates: [(value: .date(found.start.day), span: k..<found.end),
                                                                             (value: .date(second.day), span: secondWords)]),
                             span: i..<second.end)
            }
        }
        // A date he did not lead in with "leaving", "on", "from" … is left open.
        let start = DateReading(day: found.start.day, isAssumed: found.start.isAssumed || !lead)
        let last = found.last.map { DateReading(day: $0.day, isAssumed: $0.isAssumed || !lead) }
        return Match(clause: .start(start, last: last), span: i..<found.end)
    }

    private func isJoiner(_ k: Int, dash: Bool) -> Bool {
        guard k < n else { return false }
        return word(k) == "to" || tokens[k].kind == .arrow || (dash && tokens[k].kind == .dash)
    }

    private func route(at i: Int) -> Match? {
        if word(i) == "from" {
            guard let originEnd = singlePlace(from: i + 1) else { return nil }
            if isJoiner(originEnd, dash: true), let destinationEnd = singlePlace(from: originEnd + 1) {
                return Match(clause: .route(origin: (i + 1)..<originEnd, destination: (originEnd + 1)..<destinationEnd, originAssumed: false),
                             span: i..<destinationEnd)
            }
            return Match(clause: .route(origin: (i + 1)..<originEnd, destination: nil, originAssumed: false), span: i..<originEnd)
        }
        if word(i) == "to" || tokens[i].kind == .arrow {
            guard let end = singlePlace(from: i + 1) else { return nil }
            return Match(clause: .route(origin: nil, destination: (i + 1)..<end, originAssumed: false), span: i..<end)
        }
        // "Glacier and back": a place at a clause start, then the way back, is where he goes.
        if bareStart(i), let w = word(i), !Self.openers.contains(w), let end = singlePlace(from: i), word(end) == "and",
           returnTrip(at: end) != nil {
            return Match(clause: .route(origin: nil, destination: i..<end, originAssumed: false), span: i..<end)
        }
        // The bare "X to Y" only in a sentence he capitalises, with X a name at the start of a clause. With "from PLACE"
        // elsewhere too, the two starts are a dispute.
        guard capitalises, bareStart(i), let originEnd = singlePlace(from: i), isJoiner(originEnd, dash: false),
              let destinationEnd = singlePlace(from: originEnd + 1) else { return nil }
        // One word at a sentence's start carries no evidence from its capital: an opener is never a start, and any other such
        // word is the origin from his words, noted as the first words of his sentence.
        let oneWordAtStart = originEnd - i == 1 && sentenceStart(i)
        if oneWordAtStart, let w = word(i), Self.openers.contains(w) { return nil }
        return Match(clause: .route(origin: i..<originEnd, destination: (originEnd + 1)..<destinationEnd, originAssumed: oneWordAtStart),
                     span: i..<destinationEnd)
    }

    /// The sentence's start, after a mark, or right after a day reference ("Day 1: Great Falls to Glacier").
    private func bareStart(_ i: Int) -> Bool {
        guard i > 0 else { return true }
        switch tokens[i - 1].kind {
        case .separator, .arrow, .dash: return true
        default: break
        }
        return (max(0, i - 4)..<i).contains { dayRef(at: $0)?.span.upperBound == i }
    }

    private func via(at i: Int) -> Match? {
        guard let length = firstOf(Self.viaLeads, at: i), let end = scanPlace(from: i + length) else { return nil }
        return Match(clause: .via((i + length)..<end), span: i..<end)
    }

    private func vehicle(at i: Int) -> Match? {
        guard let lead = word(i), Self.vehicleLeads.contains(lead) else { return nil }
        var k = i + 1
        var determiner: String?
        if let d = word(k), ["my", "the", "our"].contains(d) { determiner = d; k += 1 }
        // "in"/"with" name a vehicle only with "my"/"our"; "driving"/"taking"/"take" with "my", "our" or "the".
        guard let det = determiner else { return nil }
        let inOrWith = lead == "in" || lead == "with"
        // "in the Yukon" naming his vehicle is his vehicle, unless a length of stay or a stay word stands right before "in"
        // or "with" ("a week in the Yukon", "3 days in the Sierra"): then it is a place, read as the destination.
        if inOrWith, let before = word(i - 1), Self.stayBeforeIn.contains(before) { return nil }
        var runEnd = k
        while runEnd < n, runEnd - k < 6, tokens[runEnd].isWordLike, !isHardStop(runEnd), runEnd == k || !stops(at: runEnd) { runEnd += 1 }
        guard runEnd > k else { return nil }
        for length in stride(from: runEnd - k, through: 1, by: -1) {
            let probe = (k..<(k + length)).flatMap { tokens[$0].folded.split(separator: "-").map(String.init) }
            let hits = garage.filter { Self.vehicleMatches(probe, $0.parts) }.map { $0.id }
            // "in my Camry or my Tacoma", "in my Camry or my Subaru": two vehicles he has not chosen between.
            if !hits.isEmpty, word(k + length) == "or", let second = vehicleAlternative(at: k + length + 1) {
                let first: DisputeValue = hits.count == 1 ? .vehicle(hits[0])
                    : .vehicleWords(String(text[SentenceText.phrase(text, tokens, k..<(k + length))]), ids: hits)
                if second.value != first {
                    return Match(clause: .dispute(field: .vehicle, candidates: [(value: first, span: k..<(k + length)), second]),
                                 span: i..<second.span.upperBound)
                }
            }
            // "the Santa Fe Trail", "the Tacoma Narrows Bridge": his words name something longer than his vehicle.
            if !hits.isEmpty, runsOnAsAName(k + length) { return nil }
            // "a week in the Yukon" with a Yukon in his Garage: a place or his vehicle; neither is read.
            if hits.count == 1 { return Match(clause: .vehicle(.matched(hits[0], words: k..<(k + length))), span: i..<(k + length)) }
            if hits.count > 1 { return Match(clause: .vehicle(.several(hits, words: k..<(k + length))), span: i..<(k + length)) }
        }
        if let w = word(k), Self.genericVehicles.contains(w) {
            return Match(clause: .vehicle(.generic), span: i..<(k + 1))
        }
        if det == "my" || det == "our", lead != "with" {
            // "in my 2019" names no vehicle: left unread, never "No “2019” in your Garage".
            let probe = (k..<runEnd).flatMap { tokens[$0].folded.split(separator: "-").map(String.init) }
            guard probe.contains(where: { Self.isNameWord($0) }) else { return nil }
            return Match(clause: .vehicle(.notInGarage(words: k..<runEnd)), span: i..<runEnd)
        }
        return nil
    }

    /// The vehicle after "or": "my Tacoma" (one Garage vehicle), "the Camry" (several fit), "my Subaru" (not in his Garage).
    private func vehicleAlternative(at start: Int) -> (value: DisputeValue, span: Range<Int>)? {
        guard let det = word(start), ["my", "the", "our"].contains(det) else { return nil }
        let j = start + 1
        var runEnd = j
        while runEnd < n, runEnd - j < 6, tokens[runEnd].isWordLike, !isHardStop(runEnd), runEnd == j || !stops(at: runEnd) { runEnd += 1 }
        for length in stride(from: runEnd - j, through: 1, by: -1) {
            let probe = (j..<(j + length)).flatMap { tokens[$0].folded.split(separator: "-").map(String.init) }
            let hits = garage.filter { Self.vehicleMatches(probe, $0.parts) }.map { $0.id }
            if hits.count == 1 { return (.vehicle(hits[0]), j..<(j + length)) }
            if !hits.isEmpty {
                return (.vehicleWords(String(text[SentenceText.phrase(text, tokens, j..<(j + length))]), ids: hits), j..<(j + length))
            }
        }
        if det == "my" || det == "our", runEnd > j {
            let probe = (j..<runEnd).flatMap { tokens[$0].folded.split(separator: "-").map(String.init) }
            if probe.contains(where: { Self.isNameWord($0) }) {
                return (.vehicleWords(String(text[SentenceText.phrase(text, tokens, j..<runEnd)]), ids: []), j..<runEnd)
            }
        }
        return nil
    }

    /// A capitalised word right after a vehicle's words ("the Santa Fe Trail", "the Tacoma Narrows Bridge"): his words name
    /// something longer than his vehicle.
    private func runsOnAsAName(_ k: Int) -> Bool {
        guard capitalises, k < n, tokens[k].kind == .word, tokens[k].hasUpper, let w = word(k), !Self.fillers.contains(w),
              DateWords.weekdays[w] == nil, DateWords.months[w] == nil else { return false }
        return match(at: k, topLevel: false) == nil
    }

    /// "Point No Point": in a sentence he capitalises, a capitalised negator right after a capitalised word is part of a name.
    func isNameNegator(_ k: Int) -> Bool {
        guard capitalises, k >= 1, k < n, tokens[k].hasUpper else { return false }
        let previous = tokens[k - 1]
        return previous.kind == .word && previous.hasUpper && !Self.fillers.contains(previous.folded)
    }

    /// Every word of his is a word of that vehicle's name, and at least one is a name (three letters or more, not a
    /// figure), so a year or a trim alone ("2023", "SE") names nothing.
    static func vehicleMatches(_ probe: [String], _ parts: [String]) -> Bool {
        guard probe.contains(where: { isNameWord($0) }) else { return false }
        return probe.allSatisfy { parts.contains($0) }
    }

    static func isNameWord(_ part: String) -> Bool {
        part.filter(\.isLetter).count >= 3 && !part.allSatisfy(\.isNumber)
    }

    func interest(at k: Int) -> (kind: Interest, end: Int)? {
        for (sequence, kind) in Self.interestPhrases where words(sequence, at: k) { return (kind, k + sequence.count) }
        return nil
    }

    func interests(at i: Int) -> Match? {
        guard let lead = firstOf(Self.interestLeads, at: i), let first = interest(at: i + lead) else { return nil }
        var kinds = [first.kind]
        var end = first.end
        while end < n, word(end) == "and" || word(end) == "or" || tokens[end].folded == ",", let next = interest(at: end + 1) {
            if !kinds.contains(next.kind) { kinds.append(next.kind) }
            end = next.end
        }
        return Match(clause: .interests(kinds), span: i..<end)
    }

    // MARK: Places

    /// May token `j` begin a place?
    private func mayBeginPlace(_ j: Int) -> Bool {
        let t = tokens[j]
        guard t.isWordLike, !isDigitNumber(j) else { return false }   // never a figure
        if isHardStop(j) {
            // "to Via Vista": a keyword he capitalised in a place's slot is part of the name.
            let previous = j > 0 ? word(j - 1) : nil
            let slot = ["to", "from", "via", "at"].contains(previous ?? "") || (j > 0 && tokens[j - 1].kind == .arrow)
            guard capitalises, t.hasUpper, slot else { return false }
        } else if Self.fillers.contains(t.folded), t.folded != "the" {
            return false
        }
        if dayRef(at: j) != nil { return false }   // "Day 1 Great Falls"
        let next = j + 1 < n ? tokens[j + 1] : nil
        if capitalises {
            if t.folded == "the" { return next.map { $0.isWordLike && $0.hasUpper } ?? false }
            return t.hasUpper
        }
        if t.folded == "the" { return next.map { $0.isWordLike && !Self.fillers.contains($0.folded) } ?? false }
        return true
    }

    /// The run of words from `j` that is a place, or nil when `j` cannot begin one.
    func scanPlace(from j: Int) -> Int? {
        if let cached = placeCache[j] { return cached }
        var result: Int?
        if j < n, mayBeginPlace(j) {
            var k = j + 1
            while k < n, tokens[k].isWordLike, !stops(at: k), !dateWordEndsName(k) {
                // In a sentence he capitalises, a lower-case word other than a connector ends a name.
                if capitalises, !tokens[k].hasUpper, !Self.connectors.contains(tokens[k].folded), !isDigitNumber(k) { break }
                k += 1
            }
            // What cannot end a name is given back: a joining word, a trailing connector, a figure before a date mark.
            while k > j + 1 {
                let last = tokens[k - 1]
                if Self.backOff.contains(last.folded) || (capitalises && Self.connectors.contains(last.folded)) { k -= 1; continue }
                if isDigitNumber(k - 1), k < n, tokens[k].kind == .slash || tokens[k].kind == .dash || tokens[k].folded == ":" { k -= 1; continue }
                break
            }
            if (j..<k).allSatisfy({ Self.functionWords.contains(tokens[$0].folded) }) {
                result = nil   // "the", "of the": no name at all
            } else if let date = DateWords.match(tokens, at: j, context: dates, afterLead: true), date.end >= k {
                result = nil   // "through June 15", "to Friday": a date, not a place
            } else {
                if k < n, tokens[k].folded == ",", let end = region(after: k) { k = end }
                result = k
            }
        }
        placeCache[j] = result
        return result
    }

    /// A place in a one-place slot (origin, destination, a wish's place): refused when "and" and a capitalised word follow,
    /// since the name may go on ("Lewis and Clark Caverns").
    func singlePlace(from j: Int) -> Int? {
        guard let end = scanPlace(from: j) else { return nil }
        if capitalises, word(end) == "and", end + 1 < n, tokens[end + 1].kind == .word, tokens[end + 1].hasUpper,
           !Self.fillers.contains(tokens[end + 1].folded) { return nil }
        return end
    }

    /// Inside a name, a weekday or month ends it ("Many Glacier Saturday morning") unless a capitalised name word follows
    /// ("Lake June Lodge"). A place's first word is never judged here ("Friday Harbor").
    private func dateWordEndsName(_ k: Int) -> Bool {
        guard let w = word(k), DateWords.weekdays[w] != nil || DateWords.months[w] != nil else { return false }
        if capitalises, !tokens[k].hasUpper { return false }
        guard k + 1 < n else { return true }
        let next = tokens[k + 1]
        let nameFollows = next.kind == .word && next.hasUpper && !DateWords.partsOfDay.contains(next.folded)
            && DateWords.weekdays[next.folded] == nil && DateWords.months[next.folded] == nil
        return !nameFollows
    }

    /// The end of a state or province named after the comma at `comma`, when what follows it ends a clause.
    private func region(after comma: Int) -> Int? {
        let k = comma + 1
        var end: Int?
        for length in [3, 2, 1] where k + length <= n {
            let name = (k..<(k + length)).compactMap { word($0) }
            guard name.count == length else { continue }
            if Self.regions.contains(name.joined(separator: " ")) { end = k + length; break }
        }
        if end == nil, k < n, tokens[k].isCapitals, Self.regionCodes.contains(tokens[k].folded) { end = k + 1 }
        guard let last = end, last == n || isSeparator(last) || isHardStop(last) || stops(at: last) else { return nil }
        return last
    }

    // MARK: Unread

    private func unreadRanges() -> [Range<String.Index>] {
        var groups: [Range<Int>] = []
        var start: Int?
        var k = 0
        while k <= n {
            let counts = k < n && !consumed[k] && !isSeparator(k) && tokens[k].kind != .symbol
            if counts, start == nil { start = k }
            if !counts, let s = start {
                if k < n, tokens[k].kind == .symbol, !consumed[k] { k += 1; continue }
                groups.append(s..<k)
                start = nil
            }
            k += 1
        }
        return groups.compactMap { group in
            var lower = group.lowerBound, upper = group.upperBound
            while lower < upper, isTrimmable(lower) { lower += 1 }
            while upper > lower, isTrimmable(upper - 1) { upper -= 1 }
            return lower < upper ? SentenceText.phrase(text, tokens, lower..<upper) : nil
        }
    }

    func isTrimmable(_ k: Int) -> Bool {
        switch tokens[k].kind {
        case .word: Self.fillers.contains(tokens[k].folded)
        case .arrow, .dash, .slash, .symbol: true
        default: false
        }
    }

    // MARK: Words of the grammar (not shown to him)

    static func parts(of name: String) -> [String] {
        SentenceText.tokens(name).filter(\.isWordLike).flatMap { $0.folded.split(separator: "-").map(String.init) }
    }

    static let hardStops: Set<String> = [
        "to", "from", "via", "through", "thru", "for", "with", "then", "and", "between", "leaving", "starting", "departing",
        "returning", "into", "until", "till",
    ]

    /// Words that carry no reading of their own: trimmed from the edges of unread words, and never the first word of a place.
    static let fillers: Set<String> = [
        "a", "an", "the", "plan", "planning", "trip", "trips", "road", "roadtrip", "please", "i", "id", "im", "ill", "we", "want",
        "wanna", "would", "like", "me", "us", "lets", "let", "make", "go", "going", "do", "can", "could", "you", "drive", "driving",
        "head", "heading", "for", "with", "of", "to", "out", "also", "just", "catching", "catch", "my", "our", "some",
        "take", "bring", "show", "find", "help", "get", "need", "give", "build", "create", "set", "put", "start", "at",
        "visit", "explore", "tour",
    ]

    /// Lower-case words that may stand inside a name he capitalises ("Truth or Consequences", "Lake of the Woods").
    static let connectors: Set<String> = [
        "of", "the", "and", "or", "de", "la", "le", "les", "du", "des", "del", "da", "di", "van", "von", "y", "en", "sur", "au", "aux",
    ]

    /// Words that are never a place by themselves.
    static let functionWords: Set<String> = [
        "the", "a", "an", "of", "to", "and", "or", "in", "on", "at", "for", "from", "by", "with", "de", "la", "le", "les", "du", "des",
        "del", "da", "di", "y", "en", "au", "aux",
    ]

    /// Words a name never ends on: given back to the words after it.
    static let backOff: Set<String> = [
        "in", "on", "at", "by", "until", "till", "around", "during", "of", "the", "a", "an", "for", "near", "before", "after",
        "with", "from", "via",
    ]

    static let timePrepositions: Set<String> = ["in", "on", "at", "during", "around", "by", "until", "till", "before", "after"]
    static let seasons: Set<String> = ["spring", "summer", "fall", "autumn", "winter"]
    static let theTimes: Set<String> = [
        "morning", "afternoon", "evening", "night", "weekend", "spring", "summer", "fall", "autumn", "winter", "end", "middle", "beginning", "start",
    ]

    static let returnPhrases: [[String]] = [
        ["there", "and", "back"], ["and", "back", "home"], ["and", "back"], ["round", "trip"], ["round-trip"], ["roundtrip"],
        ["back", "home"], ["a", "loop"], ["loop", "trip"], ["and", "return"], ["return", "trip"], ["returning", "home"],
    ]

    /// Unit word → is it nights.
    static let dayUnits: [String: Bool] = ["day": false, "days": false, "night": true, "nights": true]
    /// A length's unit: how many days one of it is, and whether it counts nights. A week is seven days.
    static let lengthUnits: [String: (days: Int, nights: Bool)] = [
        "day": (1, false), "days": (1, false), "night": (1, true), "nights": (1, true), "week": (7, false), "weeks": (7, false),
    ]
    static let dayUnitsOfAWish: Set<String> = ["day", "morning", "evening", "night"]
    static let hourUnits: Set<String> = ["hours", "hour", "hrs", "hr", "h"]
    /// After a figure, a unit that makes it anything but money.
    static let nonMoneyUnits: Set<String> = [
        "miles", "mile", "mi", "km", "kilometers", "kilometres", "hours", "hour", "hrs", "hr", "h", "minutes", "min", "days", "day",
        "nights", "night", "people", "kids", "mpg", "gallons", "percent",
    ]

    static let limitLeads: [[String]] = [
        ["no", "more", "than"], ["not", "more", "than"], ["at", "most"], ["maximum"], ["max"], ["up", "to"], ["under"], ["less", "than"],
    ]

    static let perDay: [[String]] = [["a", "day"], ["per", "day"], ["each", "day"], ["every", "day"], ["daily"]]
    static let perNight: [[String]] = [["a", "night"], ["per", "night"], ["each", "night"], ["every", "night"], ["a", "nite"], ["nightly"]]
    static let dollarWords: Set<String> = ["dollars", "dollar", "bucks", "usd"]

    static let comparators: [[String]] = [
        ["no", "more", "than"], ["not", "more", "than"], ["less", "than"], ["up", "to"], ["at", "most"], ["under"], ["below"], ["maximum"], ["max"], ["not", "over"],
    ]

    /// A stay named after "for" keeps a nightly budget ("hotels under $200 a night for the trip").
    static let stayTails: [[String]] = [["the", "whole", "trip"], ["the", "trip"], ["our", "trip"], ["the", "stay"], ["our", "stay"]]
    static let totalMarkers: [[String]] = [["in", "total"], ["total"], ["altogether"], ["all", "in"], ["for", "the", "whole", "trip"], ["for", "the", "trip"]]

    static let lodgingLeads: [[String]] = [
        ["places", "to", "stay"], ["lodging"], ["rooms"], ["room"], ["stays"], ["accommodation"], ["accommodations"],
    ]

    static let lodgingPlurals: [String: LodgingKind] = [
        "hotels": .hotel, "motels": .motel, "campgrounds": .campground, "campsites": .campground, "camping": .campground,
    ]

    static let lodgingSingulars: [String: LodgingKind] = ["hotel": .hotel, "motel": .motel, "campground": .campground, "campsite": .campground]

    /// Light words ("night" alone is a stay, never night-sky light).
    static let lights: [([String], Light)] = [
        (["morning", "golden", "hour"], .fixed(.goldenMorning)), (["evening", "golden", "hour"], .fixed(.goldenEvening)),
        (["morning", "blue", "hour"], .fixed(.blueMorning)), (["evening", "blue", "hour"], .fixed(.blueEvening)),
        (["golden", "hour"], .golden), (["blue", "hour"], .blue), (["milky", "way"], .fixed(.night)), (["night", "sky"], .fixed(.night)),
        (["stargazing"], .fixed(.night)), (["sunrise"], .fixed(.goldenMorning)), (["sunset"], .fixed(.goldenEvening)),
    ]

    static let wishLeads: Set<String> = [
        "catching", "catch", "see", "seeing", "shoot", "shooting", "photograph", "photographing", "watch", "watching", "for", "with",
    ]

    static let wishPrepositions: Set<String> = ["at", "in", "over", "from", "on"]

    static let viaLeads: [[String]] = [
        ["via"], ["through"], ["thru"], ["by", "way", "of"], ["stopping", "in"], ["stopping", "at"], ["stop", "in"], ["stop", "at"],
        ["passing", "through"],
    ]

    /// Words before his last day. Longest first.
    static let endLeads: [[String]] = [
        ["back", "home", "by"], ["back", "home", "on"], ["home", "by"], ["home", "on"], ["back", "by"], ["back", "on"], ["returning", "on"], ["return", "on"], ["ending", "on"], ["returning"],
        ["until"], ["till"], ["til"], ["through"], ["thru"], ["ending"], ["back"], ["home"], ["to"],
    ]

    static let unusedDateLeads: Set<String> = ["by", "before", "after", "around", "about"]

    /// A clause after one of these is left unread ("no more than" and "not more than" are matched first, as leads).
    static let negators: Set<String> = ["no", "not", "avoid", "avoiding", "skip", "skipping", "without", "except", "never", "dont"]

    /// One word at a sentence's start that is never where a trip starts ("Return to Glacier", "Off to Moab").
    static let openers: Set<String> = [
        "return", "back", "off", "out", "up", "down", "over", "away", "home", "vacation", "weekend", "trip", "roadtrip", "getaway",
        "escape", "honeymoon", "drive", "driving", "going", "heading", "headed", "moving",
    ]

    /// Before "in X", these make X a place, never a vehicle ("3 days in Tacoma", "stay in Tacoma").
    static let stayBeforeIn: Set<String> = ["day", "days", "night", "nights", "stay", "staying", "stayed", "camp", "camping", "camped", "week", "weeks", "weekend"]

    static let vehicleLeads: Set<String> = ["in", "with", "driving", "taking", "take"]
    static let genericVehicles: Set<String> = ["car", "truck", "van", "suv", "vehicle", "minivan"]

    static let interestLeads: [[String]] = [
        ["stopping", "for"], ["stops", "for"], ["stop", "for"], ["see"], ["seeing"], ["with"], ["for"], ["including"],
    ]

    static let interestPhrases: [([String], Interest)] = [
        (["photo", "spots"], .photo), (["photo", "stops"], .photo), (["photography"], .photo), (["photos"], .photo), (["photo"], .photo),
        (["sightseeing"], .sights), (["sights"], .sights), (["good", "food"], .food), (["food"], .food), (["restaurants"], .food),
        (["national", "parks"], .parks), (["state", "parks"], .parks), (["parks"], .parks),
        (["scenic", "drives"], .scenicDrives), (["scenic", "drive"], .scenicDrives), (["scenic", "routes"], .scenicDrives),
        (["scenic", "roads"], .scenicDrives), (["scenic", "byways"], .scenicDrives),
    ]

    /// US states, the District of Columbia, and Canada's provinces and territories, as a place's qualifier after a comma.
    static let regions: Set<String> = [
        "alabama", "alaska", "arizona", "arkansas", "california", "colorado", "connecticut", "delaware", "florida", "georgia", "hawaii",
        "idaho", "illinois", "indiana", "iowa", "kansas", "kentucky", "louisiana", "maine", "maryland", "massachusetts", "michigan",
        "minnesota", "mississippi", "missouri", "montana", "nebraska", "nevada", "new hampshire", "new jersey", "new mexico",
        "new york", "north carolina", "north dakota", "ohio", "oklahoma", "oregon", "pennsylvania", "rhode island", "south carolina",
        "south dakota", "tennessee", "texas", "utah", "vermont", "virginia", "washington", "west virginia", "wisconsin", "wyoming",
        "district of columbia", "alberta", "british columbia", "manitoba", "new brunswick", "newfoundland", "nova scotia", "ontario",
        "prince edward island", "quebec", "saskatchewan", "yukon", "northwest territories", "nunavut",
    ]

    /// Two-letter codes, counted only when written in capitals ("MT", never "in" or "or").
    static let regionCodes: Set<String> = [
        "al", "ak", "az", "ar", "ca", "co", "ct", "de", "fl", "ga", "hi", "id", "il", "in", "ia", "ks", "ky", "la", "me", "md", "ma",
        "mi", "mn", "ms", "mo", "mt", "ne", "nv", "nh", "nj", "nm", "ny", "nc", "nd", "oh", "ok", "or", "pa", "ri", "sc", "sd", "tn",
        "tx", "ut", "vt", "va", "wa", "wv", "wi", "wy", "dc", "ab", "bc", "mb", "nb", "nl", "ns", "on", "pe", "qc", "sk", "yt", "nt", "nu",
    ]
}
