import Foundation
import Observation
import OSLog
import IterCosts

/// The vehicle sheet's picker (DESIGN 2.14): year, then make, model and trim, from the bundled EPA catalogue. Every level is read on the
/// catalogue's actor, off the main actor, and only the chosen year's file is ever opened. Each choice supersedes a read still running, so
/// a slow year can never overwrite a later choice. When the catalogue cannot be read the picker says so in one line, logs it once, and
/// Enter Manually still works.
@MainActor @Observable
public final class VehiclePickerModel {
    public enum Level: Int, Comparable, Sendable {
        case year, make, model, trim

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }

        /// "Year", "Make", "Model", "Trim": the list's title, and the Mac pop-up button's label (2.14).
        public var title: String {
            switch self {
            case .year: CostsWords.Garage.year
            case .make: CostsWords.Garage.make
            case .model: CostsWords.Garage.model
            case .trim: CostsWords.Garage.trim
            }
        }

        /// A row of this level as VoiceOver reads it (9): "Year, 2023", "Make, Toyota".
        public func spoken(_ value: String) -> String { CostsWords.joinedSpoken([title, value]) }
    }

    /// The level he is choosing at: on iOS the list on top, on the Mac the first pop-up button not yet chosen.
    public private(set) var level = Level.year
    public private(set) var year: Int?
    public private(set) var make: String?
    public private(set) var model: String?
    /// Filters the current level's list, ignoring case and accents. Cleared whenever the level changes.
    public var search = ""
    /// A level is being read from the catalogue.
    public private(set) var isLoading = false
    /// "Vehicle data could not be read" after the catalogue failed, never silent; Enter Manually is still offered.
    public private(set) var failure: String?

    /// The sheet's title, as the form's: "Vehicle" (2.8, frame 18).
    public var title: String { CostsWords.Garage.sheetTitle }

    /// Newest first, as the catalogue lists them (2027 to 1984).
    public var years: [Int] { filtered(allYears, at: .year) { String($0) } }
    /// In the catalogue's order: numbers in numeric order ("Model 3" before "Model 10").
    public var makes: [String] { filtered(allMakes, at: .make) { $0 } }
    public var models: [String] { filtered(allModels, at: .model) { $0 } }
    /// One row per catalogue entry, in trim order; entries with the same trim stay separate rows (`entry.epaID` tells them apart).
    public var trims: [TrimRowValue] { filtered(allTrims, at: .trim) { $0.title } }

    private var allYears: [Int] = []
    private var allMakes: [String] = []
    private var allModels: [String] = []
    private var allTrims: [TrimRowValue] = []

    @ObservationIgnored let store: any CostsStoring
    /// The window's, handed to the forms it makes. A host may set it when its window's arrives.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored let catalog: EPACatalog
    @ObservationIgnored let locale: Locale
    /// Moved on by every choice; a read publishes only if no later choice was made while it ran.
    @ObservationIgnored private var generation = 0
    /// Failures logged: at most one per sheet. Tests read it.
    @ObservationIgnored private(set) var failuresLogged = 0

    public init(store: any CostsStoring, catalog: EPACatalog, locale: Locale = .current, undoManager: UndoManager? = nil) {
        self.store = store
        self.undoManager = undoManager
        self.catalog = catalog
        self.locale = locale
    }

    /// Reads the years (`years.json` alone; no year file is opened). Called when the sheet appears; again after a failure, it retries.
    public func open() async {
        guard allYears.isEmpty else { return }
        let token = begin()
        if let years = await load(token, { try await $0.years() }) { allYears = years }
    }

    public func choose(year: Int) async {
        let token = begin()
        level = .make
        self.year = year
        make = nil
        model = nil
        allMakes = []
        allModels = []
        allTrims = []
        if let makes = await load(token, { try await $0.makes(year: year) }) { allMakes = makes }
    }

    public func choose(make: String) async {
        guard let year else { return }
        let token = begin()
        level = .model
        self.make = make
        model = nil
        allModels = []
        allTrims = []
        if let models = await load(token, { try await $0.models(year: year, make: make) }) { allModels = models }
    }

    public func choose(model: String) async {
        guard let year, let make else { return }
        let token = begin()
        level = .trim
        self.model = model
        allTrims = []
        if let entries = await load(token, { try await $0.trims(year: year, make: make, model: model) }) {
            allTrims = entries.map { Self.trimRow($0, locale: locale) }
        }
    }

    /// Whether the level's list can be chosen from (the Mac's pop-up buttons, each enabled by the one before, 2.14): the level before it is
    /// chosen and the level's own list has arrived. A list being read, or one that could not be read, is not enabled.
    public func isEnabled(_ list: Level) -> Bool {
        switch list {
        case .year: !allYears.isEmpty
        case .make: year != nil && !allMakes.isEmpty
        case .model: make != nil && !allModels.isEmpty
        case .trim: model != nil && !allTrims.isEmpty
        }
    }

    /// The form for the chosen trim, its figures filled from the catalogue (2.14, Next). The view holds the trim he picked until Next.
    public func choose(trim: TrimRowValue) -> VehicleFormModel {
        VehicleFormModel(store: store, catalog: catalog, from: trim.entry, locale: locale, undoManager: undoManager)
    }

    /// The form with nothing filled in (Enter Manually), which works whether or not the catalogue could be read.
    public func enterManually() -> VehicleFormModel {
        VehicleFormModel(store: store, catalog: nil, locale: locale, undoManager: undoManager)
    }

    /// Up one level, as iOS pops a list: the choice that led to this level is undone, and a read still running is dropped. A pop of two
    /// levels is two calls.
    public func back() {
        guard let previous = Level(rawValue: level.rawValue - 1) else { return }
        generation += 1
        isLoading = false
        failure = nil
        search = ""
        switch level {
        case .year: break
        case .make: year = nil; allMakes = []
        case .model: make = nil; allModels = []
        case .trim: model = nil; allTrims = []
        }
        level = previous
    }

    /// Back to `target`, as a host's navigation stack pops to its page: each choice below it is undone and a read still running is
    /// dropped, as `back()` does one level at a time. Each level's page calls it when it appears, so a pop the view cannot see still
    /// reaches the model. Nothing happens at or above the current level.
    public func back(to target: Level) {
        while level > target { back() }
    }

    /// "2.5 L, 4 cyl, Automatic (S8), FWD" over "28 city · 39 highway · 32 combined · Regular" (2.14); an electric trim's figures are its kWh
    /// per 100 mi and range, never the MPGe the dataset files under city, highway and combined.
    nonisolated static func trimRow(_ entry: EPAEntry, locale: Locale) -> TrimRowValue {
        let shown: [String?], spoken: [String?]
        if entry.kind == .electric {
            let kWh = entry.kWhPer100Miles, range = entry.rangeMiles
            shown = GarageModel.electricFigures(kWhPer100Miles: kWh, rangeMiles: range, locale: locale, spoken: false)
            spoken = GarageModel.electricFigures(kWhPer100Miles: kWh, rangeMiles: range, locale: locale, spoken: true)
        } else {
            func mpg(_ figure: Int) -> String { CostsText.mpg(Double(figure), locale: locale) }
            let rest = [CostsWords.economyOnBasis(mpg(entry.highway), .highway), CostsWords.economyOnBasis(mpg(entry.combined), .combined),
                        CostsText.gradeName(entry.fuelGrade)]
            shown = [CostsWords.Garage.cityFigure(mpg(entry.city))] + rest
            spoken = [CostsWords.Garage.cityFigure(CostsWords.Garage.spokenMPG(mpg(entry.city)))] + rest
        }
        var sentence: [String?] = [Level.trim.title, entry.trim]
        sentence += spoken
        return TrimRowValue(title: entry.trim, detail: CostsWords.joinedLine(shown), entry: entry, spoken: CostsWords.joinedSpoken(sentence))
    }

    /// A new choice: it supersedes any read still running.
    private func begin() -> Int {
        generation += 1
        search = ""
        isLoading = true
        failure = nil
        return generation
    }

    /// Runs `read` on the catalogue's actor. nil when a later choice superseded it (nothing is published) or when it failed (`failure`).
    private func load<Value: Sendable>(_ token: Int, _ read: @Sendable (EPACatalog) async throws -> Value) async -> Value? {
        do {
            let value = try await read(catalog)
            guard token == generation else { return nil }
            isLoading = false
            failure = nil
            return value
        } catch {
            guard token == generation else { return nil }
            isLoading = false
            failure = CostsWords.vehicleDataUnreadable
            if failuresLogged == 0 {
                failuresLogged += 1
                garageLog.error("EPA catalogue could not be read: \(String(describing: error), privacy: .public)")
            }
            return nil
        }
    }

    private func filtered<Item>(_ items: [Item], at list: Level, _ text: (Item) -> String) -> [Item] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard list == level, !query.isEmpty else { return items }
        return items.filter { text($0).localizedStandardContains(query) }
    }
}

extension AppContainer {
    /// The vehicle sheet's picker over the bundled EPA catalogue, saving into the container's one cost store and undone in the window that
    /// shows it; nil without a store (no store, no cost screen).
    public func makeVehiclePickerModel(store: (any CostsStoring)?, undoManager: UndoManager?) -> VehiclePickerModel? {
        store.map { VehiclePickerModel(store: $0, catalog: EPACatalog(), undoManager: undoManager) }
    }
}
