import Foundation
import Testing
@testable import IterTripAI
import IterAI
import IterModel

/// The model's answer and its schema; the rule that nothing of this core can be written by accident (no value derived from
/// his words or a route line is `Codable`); where each value says it came from; and that the core holds no network, no
/// model session and no clock.
/// This package's root, from this file's path (`…/Packages/Iter/Tests/IterTripAITests/Sentence/<this file>`).
let tripAIPackageRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

#if os(macOS)
/// On the Mac the package is always on disk where the test was built from: the scan always runs, and a missing source fails it.
let tripAISourcesScanned = true
#else
/// Elsewhere (the simulator) the scan runs only where the host's package is readable; where it is not, it is reported skipped.
let tripAISourcesScanned = FileManager.default.fileExists(atPath: tripAIPackageRoot.appendingPathComponent("Package.swift").path)
#endif

@Suite("The model's answer, the origins, and what can be written")
struct TripAISentenceSchemaTests {
    typealias F = SentenceFixture

    private func problems(_ json: String) -> [String] {
        AISchemaValidation.problems(json: Data(json.utf8), against: TripSentenceDTO.aiSchema)
    }

    private let minimal = #"{"via":[],"wishes":[],"lodgingKinds":[],"interests":[]}"#

    @Test func theSchemaNamesNoCoordinate() {
        #expect(TripSentenceDTO.aiSchema.mentionsCoordinates == false)
    }

    @Test func aFullAnswerPassesAndDecodes() throws {
        let json = #"{"origin":"Great Falls","destination":"Glacier","via":["Missoula"],"dayCount":5,"nightCount":4,"#
            + #""startDateWords":"June 12","wishes":[{"window":"goldenMorning","placeText":"Lake McDonald","dayNumber":2}],"#
            + #""vehicleWords":"the Camry","nightlyBudgetDollars":200,"lodgingKinds":["hotel"],"maxDrivingHours":6,"#
            + #""interests":["photo"],"returnToStart":true}"#
        #expect(problems(json).isEmpty)
        let dto = try JSONDecoder().decode(TripSentenceDTO.self, from: Data(json.utf8))
        #expect(dto == TripSentenceDTO(origin: "Great Falls", destination: "Glacier", via: ["Missoula"], dayCount: 5, nightCount: 4,
                                       startDateWords: "June 12", wishes: [.init(window: "goldenMorning", placeText: "Lake McDonald", dayNumber: 2)],
                                       vehicleWords: "the Camry", nightlyBudgetDollars: 200, lodgingKinds: ["hotel"], maxDrivingHours: 6,
                                       interests: ["photo"], returnToStart: true))
        #expect(problems(minimal).isEmpty)
    }

    @Test func choicesAndRangesAreTheSchemasToRefuse() {
        #expect(!problems(#"{"via":[],"wishes":[],"lodgingKinds":["hostel"],"interests":[]}"#).isEmpty)
        #expect(!problems(#"{"via":[],"wishes":[{"window":"noon","placeText":"Glacier"}],"lodgingKinds":[],"interests":[]}"#).isEmpty)
        #expect(problems(#"{"via":[],"wishes":[],"lodgingKinds":[],"interests":[],"dayCount":60}"#).isEmpty)
        #expect(!problems(#"{"via":[],"wishes":[],"lodgingKinds":[],"interests":[],"dayCount":61}"#).isEmpty)
        #expect(!problems(#"{"via":[],"wishes":[],"lodgingKinds":[],"interests":[],"nightlyBudgetDollars":5001}"#).isEmpty)
        #expect(!problems(#"{"via":[],"wishes":[],"lodgingKinds":[],"interests":[],"maxDrivingHours":17}"#).isEmpty)
        // A coordinate has nowhere to go.
        #expect(!problems(#"{"via":[],"wishes":[],"lodgingKinds":[],"interests":[],"latitude":46.5}"#).isEmpty)
        #expect(!problems(#"{"via":[],"wishes":[],"lodgingKinds":[],"interests":[],"dayCount":2.5}"#).isEmpty)
    }

    @Test func theCallIsAsFindsIs() {
        #expect(TripSentenceDTO.callOptions.temperature == 0)
        #expect(TripSentenceDTO.callOptions.maxAttempts == 1)
        #expect(TripSentenceDTO.callOptions.timeout == .seconds(10))
        #expect(TripSentenceDTO.prompt(for: "5 days to Glacier").prompt == "Trip: 5 days to Glacier")
        #expect(TripSentenceDTO.prompt(for: "x").instructions == TripSentenceDTO.instructions)
    }

    @Test func noValueOfThisCoreCanBeWritten() {
        let reading = F.read("5 days from Great Falls to Glacier and back, leaving June 12, sunrise at Lake McDonald in my Camry")
        let lake = DayAnchor(id: 0, place: "Lake McDonald", point: 1, day: .free, window: .goldenMorning)
        let plan = DaySplitter.plan(legs: [F.leg(12_600), F.leg(5_400), F.leg(10_800)], anchors: [lake], dayCount: 5, limitMinutes: 480)
        let values: [Any] = [
            reading, reading.origin!, reading.wishes[0], reading.vehicle!, reading.startDay!, ReadBasis.fromWords(.asWritten),
            DraftProblem.dayBeyondTrip(day: 5, dayCount: 3), ReadingNote.tooMany(.via, kept: 8),
            ModelDrop(field: .days, said: .days(4), reason: .notInYourWords), DroppedValue.text("Spokane"),
            plan, plan.nights[0], NightReason.even, lake, AnchorDay.free, SplitWarning.overLimit(days: 1, perDayMinutes: 600, limitMinutes: 480, suggestedDays: 2),
            DateReading(day: F.day("2027-06-12"), isAssumed: true), F.camry, F.may1, SentenceLine("x"),
            // Every other value type of this core, listed.
            DraftAssumption.draftDefault, DraftField.days, DraftRow(field: .days, value: nil, origin: .assumed, candidates: [], words: nil),
            DraftRowValue.days(3), Reader.model, DayRef.last, LodgingKind.hotel, Interest.photo,
            ModelDrop.Reason.notInYourWords, Read(3, words: nil), Read(true, words: nil), Read(UUID(), words: nil),
            Read(F.day("2027-06-12"), words: nil), WishReading(window: Read(.night, words: nil), place: Read("x", words: nil), day: nil),
            VehicleReading.notInGarage(words: "x".startIndex..<"x".endIndex), plan.notHeld, NotHeldWish.Reason.noNightBefore,
            NotHeldWish(id: 0, place: "x", window: .night, day: 0, reason: .noNightAfter), DraftProblem.datesDisagree(dayCount: 1, datesDayCount: 2),
            ReadBasis.readByModel, ReadOrigin.fromYourWords, WordsNote.openDate(F.day("2027-06-12")), DisputeValue.place("x"),
            Dispute(field: .origin, candidates: [Read(.place("x"), words: nil, basis: .fromWords(.openClass))]),
        ]
        for value in values {
            #expect(!(value is any Encodable), "\(type(of: value)) must not be Encodable")
            #expect(!(value is any Decodable), "\(type(of: value)) must not be Decodable")
        }
        // The check can fail: the model's answer is Codable, as AIGenerable requires.
        let dto: Any = TripSentenceDTO()
        #expect(dto is any Encodable)
    }

    // MARK: Where each value came from

    /// Every basis, and the origin the Draft shows under its value. "Assumed" is only for a value he did not write.
    static let origins: [(ReadBasis, ReadOrigin)] = [
        (.readByModel, .fromYourWords),
        (.fromWords(.asWritten), .fromYourWords),
        (.fromWords(.openClass), .fromYourWords),
        (.fromWords(.originAtSentenceStart), .fromYourWords),
        (.fromWords(.daysFromNights(nights: 3, days: 4)), .fromYourWords),
        (.fromWords(.coupleOfDays), .fromYourWords),
        (.fromWords(.coupleOfNights), .fromYourWords),
        (.fromWords(.eveningBlueHour), .fromYourWords),
        (.fromWords(.eveningGoldenHour), .fromYourWords),
        (.fromWords(.openDate(SentenceFixture.day("2027-06-12"))), .fromYourWords),
        (.fromWords(.fromDates), .fromYourWords),
        (.fromWords(.daysForNamedDay(days: 3)), .fromYourWords),
        (.assumed(.daysFromDriving(days: 2, drivingMinutes: 600, limitMinutes: 480)), .assumed),
        (.assumed(.pace(limitMinutes: 480)), .assumed),
        (.assumed(.nearest(to: "Glacier")), .assumed),
        (.assumed(.draftDefault), .assumed),
        (.assumed(.disputeDefault), .assumed),
    ]

    @Test(arguments: TripAISentenceSchemaTests.origins)
    func everyBasisHasOneOrigin(_ basis: ReadBasis, _ origin: ReadOrigin) {
        #expect(basis.origin == origin)
        #expect(Read(0, words: nil, basis: basis).origin == origin)
    }

    @Test func theOriginTableListsEveryKindOfBasis() {
        // A new basis does not compile here until it is added to `origins` and to this switch.
        func kind(_ basis: ReadBasis) -> String {
            switch basis {
            case .readByModel: "readByModel"
            case .fromWords(let note):
                switch note {
                case .asWritten: "asWritten"
                case .openClass: "openClass"
                case .originAtSentenceStart: "originAtSentenceStart"
                case .daysFromNights: "daysFromNights"
                case .coupleOfDays: "coupleOfDays"
                case .coupleOfNights: "coupleOfNights"
                case .eveningBlueHour: "eveningBlueHour"
                case .eveningGoldenHour: "eveningGoldenHour"
                case .openDate: "openDate"
                case .fromDates: "fromDates"
                case .daysForNamedDay: "daysForNamedDay"
                }
            case .assumed(let assumption):
                switch assumption {
                case .daysFromDriving: "daysFromDriving"
                case .pace: "pace"
                case .nearest: "nearest"
                case .draftDefault: "draftDefault"
                case .disputeDefault: "disputeDefault"
                }
            }
        }
        #expect(Set(Self.origins.map { kind($0.0) }).count == 17)
        #expect(Self.origins.count == 17)
    }

    // MARK: Every value the reader can set reaches the trip through a row of the draft

    /// What each stored property of the reading feeds: a row of the draft, or nothing he can set.
    static let rowOfProperty: [String: DraftField] = [
        "origin": .origin, "destination": .destination, "via": .via, "dayCount": .days, "startDay": .startDate, "endDay": .endDate,
        "wishes": .wish, "vehicle": .vehicle, "nightlyBudgetCents": .budget, "lodgingKinds": .lodging,
        "drivingLimitMinutes": .drivingLimit, "returnToStart": .returnToStart, "interests": .interests,
    ]
    /// Stored properties that set nothing on the trip: his text, the words shown as not understood, notes, the model's drops,
    /// who read it, the problems that block Create, and the disputes (carried by the rows as their candidates).
    static let notValues: Set<String> = ["text", "unread", "notes", "droppedFromModel", "droppedFromModelOmitted", "reader", "problems",
                                         "disputes"]

    /// The values a property puts on its field's rows, as `DraftRowValue`s, in the rows' order.
    private func rowValues(of field: DraftField, in r: TripReading) -> [DraftRowValue?] {
        switch field {
        case .origin: [r.origin.map { .place($0.value) }]
        case .destination: [r.destination.map { .place($0.value) }]
        case .via: r.via.map { .place($0.value) }
        case .days: [r.dayCount.map { .days($0.value) }]
        case .startDate: [r.startDay.map { .date($0.value) }]
        case .endDate: [r.endDay.map { .date($0.value) }]
        case .wish: r.wishes.map { .wish($0) }
        case .vehicle: [r.vehicle.map { .vehicle($0) }]
        case .budget: [r.nightlyBudgetCents.map { .cents($0.value) }]
        case .drivingLimit: [r.drivingLimitMinutes.map { .minutes($0.value) }]
        case .lodging: [r.lodgingKinds.isEmpty ? nil : .lodging(r.lodgingKinds)]
        case .interests: [r.interests.isEmpty ? nil : .interests(r.interests)]
        case .returnToStart: [r.returnToStart.map { .returns($0.value) }]
        }
    }

    @Test func everyStoredPropertyOfTheReadingHasItsOwnRow() throws {
        // One to one: each stored property the reader sets feeds its own field, and every field is fed by one property.
        #expect(Set(Self.rowOfProperty.values).count == Self.rowOfProperty.count)
        #expect(Self.rowOfProperty.count == DraftField.allCases.count)
        let text = "from Great Falls to Glacier via Missoula, leaving June 12, 2027, back June 14, 2027, sunrise at Logan Pass on day 2, "
            + "in my Camry, hotels under $200, no more than 6 hours a day, to see sights, and back"
        let r = F.read(text)
        let rows = r.rows
        var seen: Set<DraftField> = []
        for child in Mirror(reflecting: r).children {
            let label = try #require(child.label)
            if Self.notValues.contains(label) { continue }
            let field = try #require(Self.rowOfProperty[label], "\(label) is set by the reader but has no row of the draft")
            seen.insert(field)
            // The property's own value is on its rows, every one of them read from his words.
            let mine = rows.filter { $0.field == field }
            #expect(mine.map(\.value) == rowValues(of: field, in: r), "\(label): its rows do not show its value")
            #expect(mine.allSatisfy { $0.value != nil && $0.origin == .fromYourWords }, "\(label)")
        }
        #expect(seen == Set(DraftField.allCases))
    }

    @Test func aFieldNotReadIsAnAssumedRowAndADisputeOffersItsCandidates() throws {
        let r = F.read("to Glacier for 3 days, or 4")
        let days = try #require(r.rows.first { $0.field == .days })
        #expect(days.value == nil && days.origin == .assumed)
        #expect(days.candidates.map(\.value) == [.days(3), .days(4)])
        let start = try #require(r.rows.first { $0.field == .startDate })
        #expect(start.value == nil && start.origin == .assumed && start.candidates.isEmpty)
        let wish = F.read("to Glacier for 3 days, sunrise at Logan Pass on day 2, or day 3")
        let row = try #require(wish.rows.first { $0.field == .wish })
        #expect(row.index == 0 && row.origin == .fromYourWords)
        #expect(row.candidates.map(\.value) == [.day(.day(2)), .day(.day(3))])
    }

    /// The scan never passes by not looking: on the Mac it always runs and FAILS when the sources are not where `#filePath` says;
    /// elsewhere it runs only where the host's package is readable, and Swift Testing reports it SKIPPED where it is not.
    @Test(.enabled(if: tripAISourcesScanned, "The sources are read only where the package is on disk (always on the Mac)"))
    func theCoreHoldsNoNetworkNoModelSessionAndNoClock() throws {
        let manifest = tripAIPackageRoot.appendingPathComponent("Package.swift")
        try #require(FileManager.default.fileExists(atPath: manifest.path), "no package at \(tripAIPackageRoot.path)")
        let folder = tripAIPackageRoot.appendingPathComponent("Sources/IterTripAI/Sentence")
        let present = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        // The eight files of this core, by name (the folder may gain the Draft's files; each of these must be read).
        let core = ["BasicTripSentenceParser.swift", "DateWords.swift", "DaySplitter.swift", "SentenceText.swift", "TripReading.swift",
                    "TripSentenceDTO.swift", "TripSentenceValidator.swift", "TripSentenceWords.swift"]
        #expect(Set(core).isSubset(of: Set(present)), "missing: \(Set(core).subtracting(present).sorted())")
        // Patterns, so "startDate(" is not "Date(" and "self.now" is not ".now".
        let banned = [#"URLSession"#, #"import FoundationModels"#, #"LanguageModelSession\("#, #"NSDataDetector\("#, #"\.generate\("#,
                      #"(?<![A-Za-z0-9_])Date\("#, #"Date\.now"#, #"(?<![A-Za-z0-9_)\]])\.now\b"#, #"(?<![A-Za-z0-9_)\]])\.current\b"#,
                      #"(Calendar|TimeZone|Locale)\.current"#,
                      // Every other way to read a clock, a zone or a locale.
                      #"autoupdatingCurrent"#, #"\bNSDate\b"#, #"Date\.init\("#, #"\b(Continuous|Suspending)Clock\b"#, #"DispatchTime\.now"#,
                      #"CFAbsoluteTimeGetCurrent"#, #"systemUptime"#, #"\bNSTimeZone\b"#, #"\bDateFormatter\(\)"#, #"\.formatted\(\)"#]
        for name in core {
            let source = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
            #expect(source.contains("import "), "\(name) was not read")
            // Comments may name what the code must not hold; only code lines are scanned.
            let code = source.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            for pattern in banned {
                #expect(code.range(of: pattern, options: .regularExpression) == nil, "\(name) holds \(pattern)")
            }
            // Nothing of this core but the model's answer may be written.
            if name != "TripSentenceDTO.swift" {
                #expect(code.range(of: #"\b(Codable|Encodable|Decodable)\b"#, options: .regularExpression) == nil, "\(name) declares a coding conformance")
            }
        }
    }
}
