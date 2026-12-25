import Foundation
import Testing
@testable import IterTripAI
import IterModel

/// The frozen corpus (`SentenceCorpus`), read through the real core. Every row gives exactly the reading frozen with it:
/// value, basis and origin for every field, its disputes, its unread words and the model's drops. Against a careful reader's
/// value for every field, the test logs per field how many are right, wrong, disputed and left unread, the wrong ones by
/// sentence, and per sentence what he will feel: Create as it stands, one tap on an offered choice, or Change with typing,
/// over the whole corpus (written to break the reader) and over its ordinary rows (the planning examples and plain sentences).
/// No figure is held to a threshold; each must equal the one frozen with the corpus.
@Suite("The frozen corpus")
struct TripAISentenceCorpusTests {
    typealias Row = [String: Any]


    private func rows() throws -> [Row] {
        try SentenceCorpus.lines.split(separator: "\n").map { line in
            try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? Row)
        }
    }

    // MARK: Reading a row

    private func reading(_ row: Row) throws -> TripReading {
        let text = try #require(row["text"] as? String)
        let garageKey = try #require(row["garage"] as? String)
        let todayKey = try #require(row["today"] as? String)
        let garage = try #require(SentenceCorpus.garages[garageKey])
        let today = try #require(SentenceCorpus.todays[todayKey])
        let basic = SentenceFixture.read(text, garage: garage, at: today)
        guard let dto = row["dto"] as? [String: Any] else { return basic }
        return TripSentenceValidator.reading(from: answer(dto), basic: basic, garage: garage, dates: today)
    }

    private func answer(_ d: [String: Any]) -> TripSentenceDTO {
        let wishes = (d["wishes"] as? [[String: Any]] ?? []).map {
            TripSentenceDTO.Wish(window: $0["window"] as? String ?? "", placeText: $0["placeText"] as? String ?? "", dayNumber: $0["dayNumber"] as? Int)
        }
        return TripSentenceDTO(origin: d["origin"] as? String, destination: d["destination"] as? String, via: d["via"] as? [String] ?? [],
                               dayCount: d["dayCount"] as? Int, nightCount: d["nightCount"] as? Int, startDateWords: d["startDateWords"] as? String,
                               wishes: wishes, vehicleWords: d["vehicleWords"] as? String, nightlyBudgetDollars: d["nightlyBudgetDollars"] as? Int,
                               lodgingKinds: d["lodgingKinds"] as? [String] ?? [], maxDrivingHours: d["maxDrivingHours"] as? Int,
                               interests: d["interests"] as? [String] ?? [], returnToStart: d["returnToStart"] as? Bool)
    }

    // MARK: What a reading gives, in the fixture's terms

    static func basisName(_ basis: ReadBasis) -> String {
        switch basis {
        case .readByModel: "readByModel"
        case .assumed: "assumed"
        case .fromWords(let note):
            switch note {
            case .asWritten: "fromWords.asWritten"
            case .openClass: "fromWords.openClass"
            case .originAtSentenceStart: "fromWords.originAtSentenceStart"
            case .daysFromNights(let nights, let days): "fromWords.daysFromNights(\(nights),\(days))"
            case .coupleOfDays: "fromWords.coupleOfDays"
            case .coupleOfNights: "fromWords.coupleOfNights"
            case .eveningBlueHour: "fromWords.eveningBlueHour"
            case .eveningGoldenHour: "fromWords.eveningGoldenHour"
            case .openDate(let day): "fromWords.openDate(\(day.iso))"
            case .fromDates: "fromWords.fromDates"
            case .daysForNamedDay(let days): "fromWords.daysForNamedDay(\(days))"
            }
        }
    }

    static func originName(_ origin: ReadOrigin) -> String {
        switch origin {
        case .fromYourWords: "fromYourWords"
        case .assumed: "assumed"
        }
    }

    static func carNumber(_ id: UUID) -> Int { Int(id.uuidString.suffix(12)) ?? -1 }

    private func field<V>(_ read: Read<V>, _ value: (V) -> Any) -> [String: Any] {
        ["v": value(read.value), "b": Self.basisName(read.basis), "o": Self.originName(read.origin)]
    }

    private func dayRef(_ ref: DayRef) -> String {
        switch ref {
        case .day(let n): "day \(n)"
        case .weekday(let n): "weekday \(n)"
        case .last: "last"
        }
    }

    private func candidate(_ value: DisputeValue) -> String {
        switch value {
        case .days(let n): "days \(n)"
        case .date(let day): "date \(day.iso)"
        case .cents(let n): "cents \(n)"
        case .minutes(let n): "minutes \(n)"
        case .vehicle(let id): "vehicle \(Self.carNumber(id))"
        case .vehicleWords(let words, let ids): "vehicleWords \(words) [\(ids.map(Self.carNumber).sorted().map(String.init).joined(separator: ", "))]"
        case .place(let place): "place \(place)"
        case .day(let ref): "day \(dayRef(ref))"
        }
    }

    private func reasonName(_ reason: ModelDrop.Reason) -> String {
        switch reason {
        case .notInYourWords: "notInYourWords"
        case .differsFromYourWords: "differsFromYourWords"
        case .notADate: "notADate"
        case .noLightInYourWords: "noLightInYourWords"
        case .outOfRange: "outOfRange"
        case .partOfALongerName: "partOfALongerName"
        case .notAVehicleName: "notAVehicleName"
        case .aTotal: "aTotal"
        case .negatedInYourWords: "negatedInYourWords"
        case .notSaidAsAVehicle: "notSaidAsAVehicle"
        }
    }

    private func gives(_ r: TripReading) -> [String: Any] {
        var out: [String: Any] = [:]
        if let origin = r.origin { out["origin"] = field(origin) { $0 } }
        if let destination = r.destination { out["destination"] = field(destination) { $0 } }
        if !r.via.isEmpty { out["via"] = r.via.map { field($0) { $0 } } }
        if let days = r.dayCount { out["days"] = field(days) { $0 } }
        if let start = r.startDay { out["start"] = field(start) { $0.iso } }
        if let end = r.endDay { out["end"] = field(end) { $0.iso } }
        if let budget = r.nightlyBudgetCents { out["budget"] = field(budget) { $0 } }
        if let limit = r.drivingLimitMinutes { out["limit"] = field(limit) { $0 } }
        if let back = r.returnToStart, back.value { out["returns"] = field(back) { $0 } }
        switch r.vehicle {
        case .matched(let read)?: out["vehicle"] = field(read) { Self.carNumber($0) }
        case .several(_, let ids)?: out["vehicle"] = ["several": ids.map(Self.carNumber).sorted()]
        case .notInGarage?: out["vehicle"] = ["notInGarage": true]
        case nil: break
        }
        if !r.wishes.isEmpty {
            out["wishes"] = r.wishes.map { w -> [String: Any] in
                let day: Any = w.day.map { dayRef($0.value) as Any } ?? NSNull()
                let dayBasis: Any = w.day.map { Self.basisName($0.basis) as Any } ?? NSNull()
                return ["window": w.window.value.rawValue, "wb": Self.basisName(w.window.basis), "place": w.place.value,
                        "pb": Self.basisName(w.place.basis), "day": day, "db": dayBasis]
            }
        }
        if !r.lodgingKinds.isEmpty { out["lodging"] = r.lodgingKinds.map(\.rawValue) }
        if !r.interests.isEmpty { out["interests"] = r.interests.map(\.rawValue) }
        if !r.disputes.isEmpty {
            out["disputes"] = r.disputes.map { d -> [String: Any] in
                var entry: [String: Any] = ["field": "\(d.field)", "candidates": d.candidates.map { candidate($0.value) },
                                            "words": d.candidates.map { r.wordsOf($0) ?? "" }]
                if let wish = d.wish { entry["wish"] = wish }
                return entry
            }
        }
        if !r.unread.isEmpty { out["unread"] = r.unreadWords }
        if !r.droppedFromModel.isEmpty { out["drops"] = r.droppedFromModel.map { "\($0.field) \(reasonName($0.reason))" } }
        if r.droppedFromModelOmitted > 0 { out["dropsOmitted"] = r.droppedFromModelOmitted }
        return out
    }

    /// One value as sorted JSON, so two values compare whatever their Foundation types.
    private func canonical(_ value: Any?) -> String {
        let data = try? JSONSerialization.data(withJSONObject: ["x": value ?? NSNull()], options: [.sortedKeys])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "?"
    }

    private func isNull(_ value: Any?) -> Bool { value == nil || value is NSNull }

    // MARK: Against a careful reader

    /// A dispute's candidates as values comparable with a careful reader's.
    private func candidateValue(_ value: DisputeValue) -> Any {
        switch value {
        case .days(let n), .cents(let n), .minutes(let n): n
        case .date(let day): day.iso
        case .vehicle(let id): Self.carNumber(id)
        case .vehicleWords(_, let ids): ids.isEmpty ? NSNull() : ids.map(Self.carNumber).sorted() as Any
        case .place(let place): place
        case .day(let ref): dayRef(ref)
        }
    }

    /// A single value's bucket (right, wrong, dispute, unread) and what he must do about it (ok, tap, change).
    private func judge(_ want: Any?, _ value: Any?, _ candidates: [Any]?) -> (bucket: String, act: String) {
        if let several = value as? String, several == "several" {
            let ids = candidates?.first as? [Int] ?? []
            if (want as? String) == "several" { return ("right", "tap") }
            if let id = want as? Int, ids.contains(id) { return ("dispute", "tap") }
            return isNull(want) ? ("dispute", "ok") : ("wrong", "change")
        }
        if let candidates {
            if isNull(want) { return ("dispute", "ok") }
            let wanted = canonical(want)
            let hit = (want as? String) == "dispute" || candidates.contains { c in canonical(c) == wanted }
                || candidates.contains { c in (c as? [Int])?.contains(where: { id in canonical(id) == wanted }) ?? false }
            return ("dispute", hit ? "tap" : "change")
        }
        if isNull(value) { return isNull(want) ? ("right", "ok") : ("unread", "change") }
        return canonical(value) == canonical(want) ? ("right", "ok") : ("wrong", "change")
    }

    /// A field read as one value, or its dispute's candidates when his words gave two.
    private func single<V>(_ r: TripReading, _ field: DraftField, _ read: Read<V>?, _ value: (V) -> Any) -> (value: Any?, candidates: [Any]?) {
        if let read { return (value(read.value), nil) }
        return (nil, r.dispute(field).map { $0.candidates.map { candidateValue($0.value) } })
    }

    /// A list he may write in any order (lodging, interests): equal as sets, else wrong or not read.
    private func judgeSet(_ want: Any?, _ mine: [String]) -> (bucket: String, act: String) {
        let wanted = (want as? [String] ?? []).sorted()
        if mine.sorted() == wanted { return ("right", "ok") }
        return (mine.isEmpty ? "unread" : "wrong", "change")
    }

    private static let bucketRank = ["right": 0, "dispute": 1, "unread": 2, "wrong": 3]
    private static let actRank = ["ok": 0, "tap": 1, "change": 2]

    /// Each wish's light and place must be his; its day is judged as a value (a dispute offers his day or not). A place he
    /// left open between two ("Logan Pass or Many Glacier for sunrise") is the list of them in the careful reading: no single
    /// place equals it, so one place read for it chooses for him and is wrong, and no wish read is unread.
    private func judgeWishes(_ want: Any?, _ r: TripReading) -> (bucket: String, act: String) {
        let wanted = (want as? [[Any]]) ?? []
        if r.wishes.isEmpty, !wanted.isEmpty { return ("unread", "change") }
        let same = r.wishes.count == wanted.count && zip(r.wishes, wanted).allSatisfy { pair in
            pair.1.count == 3 && (pair.1[0] as? String) == pair.0.window.value.rawValue && (pair.1[1] as? String) == pair.0.place.value
        }
        guard same else { return ("wrong", "change") }
        var worst: (bucket: String, act: String) = ("right", "ok")
        for (i, pair) in zip(r.wishes, wanted).enumerated() {
            let candidates = r.wishDispute(i).map { $0.candidates.map { candidateValue($0.value) } }
            let one = judge(pair.1[2], pair.0.day.map { dayRef($0.value) as Any }, candidates)
            if Self.bucketRank[one.bucket]! > Self.bucketRank[worst.bucket]! { worst.bucket = one.bucket }
            if Self.actRank[one.act]! > Self.actRank[worst.act]! { worst.act = one.act }
        }
        return worst
    }

    /// Every field the reader can set, judged against the careful reader's value: the same `DraftField` list the rows come
    /// from, by an exhaustive switch, so a field cannot be left out of the scoring any more than out of the sheet.
    private func judge(_ field: DraftField, _ r: TripReading, _ want: [String: Any]) -> (bucket: String, act: String) {
        switch field {
        case .origin:
            let found = single(r, field, r.origin) { $0 }
            return judge(want["origin"], found.value, found.candidates)
        case .destination:
            let found = single(r, field, r.destination) { $0 }
            return judge(want["dest"], found.value, found.candidates)
        case .via:
            let mine = r.via.map(\.value)
            let wanted = want["via"] as? [String] ?? []
            if mine == wanted { return ("right", "ok") }
            return (mine.isEmpty ? "unread" : "wrong", "change")
        case .days:
            let found = single(r, field, r.dayCount) { $0 }
            return judge(want["days"], found.value, found.candidates)
        case .startDate:
            let found = single(r, field, r.startDay) { $0.iso }
            return judge(want["start"], found.value, found.candidates)
        case .endDate:
            let found = single(r, field, r.endDay) { $0.iso }
            return judge(want["end"], found.value, found.candidates)
        case .wish:
            return judgeWishes(want["wishes"], r)
        case .vehicle:
            switch r.vehicle {
            case .matched(let read)?: return judge(want["vehicle"], Self.carNumber(read.value), nil)
            case .several(_, let ids)?: return judge(want["vehicle"], "several", [ids.map(Self.carNumber).sorted()])
            case .notInGarage?, nil:
                return judge(want["vehicle"], nil, r.dispute(.vehicle).map { $0.candidates.map { candidateValue($0.value) } })
            }
        case .budget:
            let found = single(r, field, r.nightlyBudgetCents) { $0 }
            return judge(want["budget"], found.value, found.candidates)
        case .drivingLimit:
            let found = single(r, field, r.drivingLimitMinutes) { $0 }
            return judge(want["limit"], found.value, found.candidates)
        case .lodging:
            return judgeSet(want["lodging"], r.lodgingKinds.map(\.rawValue))
        case .interests:
            return judgeSet(want["interests"], r.interests.map(\.rawValue))
        case .returnToStart:
            return judge(want["returns"], r.returns ? true : nil, nil)
        }
    }

    // MARK: Tests

    @Test func everyRowGivesItsFrozenReading() throws {
        let rows = try rows()
        #expect(rows.count == 601)
        for row in rows {
            let id = row["id"] as? String ?? "?"
            let frozen = try #require(row["gives"] as? [String: Any])
            let mine = gives(try reading(row))
            for key in Set(frozen.keys).union(mine.keys).sorted() where canonical(frozen[key]) != canonical(mine[key]) {
                Issue.record("\(id) \(key): frozen \(canonical(frozen[key])), core \(canonical(mine[key]))")
            }
        }
    }

    @Test func everyFieldIsCountedAndTheWrongOnesAreListed() throws {
        var figures: [DraftField: (right: Int, wrong: Int, dispute: Int, unread: Int)] = [:]
        for field in DraftField.allCases { figures[field] = (0, 0, 0, 0) }
        var feel = (asIs: 0, oneTap: 0, change: 0)
        var ordinary = (asIs: 0, oneTap: 0, change: 0)
        var wrong: [String] = []
        for row in try rows() {
            let id = row["id"] as? String ?? "?"
            let text = row["text"] as? String ?? ""
            let want = try #require(row["want"] as? [String: Any])
            let r = try reading(row)
            var acts: [String] = []
            for field in DraftField.allCases {
                let (bucket, act) = judge(field, r, want)
                switch bucket {
                case "right": figures[field]?.right += 1
                case "wrong":
                    figures[field]?.wrong += 1
                    wrong.append("\(id) \(field) in “\(text)”")
                case "dispute": figures[field]?.dispute += 1
                default: figures[field]?.unread += 1
                }
                acts.append(act)
            }
            let isOrdinary = row["ordinary"] as? Bool ?? false
            if acts.contains("change") {
                feel.change += 1
                if isOrdinary { ordinary.change += 1 }
            } else if acts.contains("tap") {
                feel.oneTap += 1
                if isOrdinary { ordinary.oneTap += 1 }
            } else {
                feel.asIs += 1
                if isOrdinary { ordinary.asIs += 1 }
            }
        }
        for field in DraftField.allCases {
            let f = figures[field]!
            print("corpus \(field): right \(f.right), wrong \(f.wrong), dispute \(f.dispute), unread \(f.unread)")
            let frozen = try #require(SentenceCorpus.figures["\(field)"], "\(field) has no frozen figure")
            #expect(f.right == frozen.right && f.wrong == frozen.wrong && f.dispute == frozen.dispute && f.unread == frozen.unread, "\(field)")
        }
        #expect(SentenceCorpus.figures.count == DraftField.allCases.count)
        for line in wrong { print("corpus wrong: \(line)") }
        print("corpus what he will feel: as it stands \(feel.asIs), one tap \(feel.oneTap), Change with typing \(feel.change)")
        print("corpus, ordinary rows only: as it stands \(ordinary.asIs), one tap \(ordinary.oneTap), Change with typing \(ordinary.change)")
        #expect(feel.asIs == SentenceCorpus.feel.asIs && feel.oneTap == SentenceCorpus.feel.oneTap && feel.change == SentenceCorpus.feel.change)
        #expect(feel.asIs + feel.oneTap + feel.change == 601)
        #expect(ordinary.asIs == SentenceCorpus.feelOrdinary.asIs && ordinary.oneTap == SentenceCorpus.feelOrdinary.oneTap
                && ordinary.change == SentenceCorpus.feelOrdinary.change)
    }

    @Test func nothingTheFloorReadsIsAssumed() throws {
        // "Assumed" is only for a value he did not write: the Draft's defaults, never a reading of his sentence.
        for row in try rows() {
            let r = try reading(row)
            let id = row["id"] as? String ?? "?"
            let read = r.rows.filter { $0.value != nil }
            #expect(read.allSatisfy { $0.origin == .fromYourWords }, "\(id)")
            let defaults = r.rows.filter { $0.value == nil }
            #expect(defaults.allSatisfy { $0.origin == .assumed }, "\(id)")
        }
    }
}
