import IterAI
import IterModel

/// What the on-device model returns for a trip sentence, as Find's `QueryPlanDTO` does for a search.
/// Strings, integers, booleans and lists of them only, so it cannot carry a coordinate, a date value or a price with cents
/// (`AISchema` has no floating-point case). It is the model's answer, never a record: it is `Codable` only because
/// `AIGenerable` decodes it, and nothing stores it. `TripSentenceValidator` keeps a field only where his words support it.
///
/// This target makes no model call: the Draft's pipeline asks its `any LanguageModeling` with `prompt(for:)` and
/// `callOptions`, and the live host's model names `SystemLanguageModel.default`.
public struct TripSentenceDTO: AIGenerable, Hashable {
    public var origin: String?
    public var destination: String?
    public var via: [String]
    public var dayCount: Int?
    public var nightCount: Int?
    public var startDateWords: String?
    public var wishes: [Wish]
    public var vehicleWords: String?
    public var nightlyBudgetDollars: Int?
    public var lodgingKinds: [String]
    public var maxDrivingHours: Int?
    public var interests: [String]
    public var returnToStart: Bool?

    public struct Wish: Codable, Hashable, Sendable {
        public var window: String
        public var placeText: String
        public var dayNumber: Int?

        public init(window: String, placeText: String, dayNumber: Int? = nil) {
            self.window = window
            self.placeText = placeText
            self.dayNumber = dayNumber
        }
    }

    public init(origin: String? = nil, destination: String? = nil, via: [String] = [], dayCount: Int? = nil, nightCount: Int? = nil,
                startDateWords: String? = nil, wishes: [Wish] = [], vehicleWords: String? = nil, nightlyBudgetDollars: Int? = nil,
                lodgingKinds: [String] = [], maxDrivingHours: Int? = nil, interests: [String] = [], returnToStart: Bool? = nil) {
        self.origin = origin
        self.destination = destination
        self.via = via
        self.dayCount = dayCount
        self.nightCount = nightCount
        self.startDateWords = startDateWords
        self.wishes = wishes
        self.vehicleWords = vehicleWords
        self.nightlyBudgetDollars = nightlyBudgetDollars
        self.lodgingKinds = lodgingKinds
        self.maxDrivingHours = maxDrivingHours
        self.interests = interests
        self.returnToStart = returnToStart
    }

    public static var aiSchema: AISchema {
        let days = TripReading.dayCountRange, nights = TripReading.nightCountRange
        return .object(name: "TripSentence", description: "A road trip as the person described it.", properties: [
            AIProperty("origin", .string(description: "Where the trip starts, copied from the person's words."), optional: true),
            AIProperty("destination", .string(description: "Where the trip goes, copied from the person's words."), optional: true),
            AIProperty("via", .array(of: .string(), description: "Places to pass through on the way, in order, copied from the words.",
                                     maxCount: TripReading.maxVia)),
            AIProperty("dayCount", .integer(description: "How many days, only if the person said a number of days.", range: days), optional: true),
            AIProperty("nightCount", .integer(description: "How many nights, only if the person said a number of nights.", range: nights),
                       optional: true),
            AIProperty("startDateWords", .string(description: "The words that say when the trip starts, copied exactly, such as 'June 12' or 'this weekend'."),
                       optional: true),
            AIProperty("wishes", .array(of: .object(name: "Wish", description: "Light the person wants at a place.", properties: [
                AIProperty("window", .string(description: "Which light.", choices: LightWindowKind.allCases.map(\.rawValue))),
                AIProperty("placeText", .string(description: "The place, copied from the person's words.")),
                AIProperty("dayNumber", .integer(description: "The day of the trip, only if the person named it.", range: days), optional: true),
            ]), description: "Light wanted at a place.", maxCount: TripReading.maxWishes)),
            AIProperty("vehicleWords", .string(description: "The words that name the vehicle, copied exactly."), optional: true),
            AIProperty("nightlyBudgetDollars", .integer(description: "The most to spend on lodging a night, in whole dollars, only if said.",
                                                        range: 1...5000), optional: true),
            AIProperty("lodgingKinds", .array(of: .string(choices: LodgingKind.allCases.map(\.rawValue)), description: "Kinds of lodging asked for.",
                                              maxCount: LodgingKind.allCases.count)),
            AIProperty("maxDrivingHours", .integer(description: "The most hours of driving in a day, only if said.", range: 1...16), optional: true),
            AIProperty("interests", .array(of: .string(choices: Interest.allCases.map(\.rawValue)), description: "What the person wants to see.",
                                           maxCount: Interest.allCases.count)),
            AIProperty("returnToStart", .boolean(description: "True only if the person said the trip comes back to where it started."),
                       optional: true),
        ])
    }

    /// The model's instructions. Words for the model, never shown to him.
    public static let instructions = """
    You read a person's description of a road trip into fields: origin, destination, via, dayCount, nightCount, startDateWords, \
    wishes, vehicleWords, nightlyBudgetDollars, lodgingKinds, maxDrivingHours, interests, returnToStart. Rules:
    - Copy every place, date phrase and vehicle exactly as the person wrote it. Never add a state, a country or a park name.
    - Give a number only if the person wrote it. Leave a field out when the words do not say it.
    - window, lodgingKinds and interests must be chosen from the allowed values only.
    - Never output coordinates, latitudes, longitudes, distances or dates as numbers.
    """

    public static func prompt(for text: String) -> AIPrompt {
        AIPrompt(instructions: instructions, prompt: "Trip: \(text)")
    }

    /// As `QueryPlanner` calls the model (`QueryPlanner.swift:119`): temperature 0, one attempt, 10 s.
    public static let callOptions = AICallOptions(timeout: .seconds(10), maxAttempts: 1, temperature: 0)
}
