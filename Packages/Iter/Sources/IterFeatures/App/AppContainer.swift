import Foundation
import Observation
import IterModel
import IterSources
import IterStore
import IterConditions
import IterDiscovery

/// Whether data comes from the network or the built-in sample services.
public enum DataMode: Sendable, Equatable {
    case live
    /// Sample data: synthetic forecasts, fixture discovery and straight-line routing. Always labelled in the UI.
    case sample
}

/// What the store open produced, for the shell's notices.
public struct StoreStatus: Sendable {
    public var placement: StorePlacement
    /// The store actually open (nil in memory).
    public var activeURL: URL?
    /// Non-nil after the app fell back to a recovered store; show the one-time notice while `needsNotice`.
    public var recovered: RecoveryInfo?
    public var backupFolder: URL?

    public init(placement: StorePlacement, activeURL: URL? = nil, recovered: RecoveryInfo? = nil, backupFolder: URL? = nil) {
        self.placement = placement
        self.activeURL = activeURL
        self.recovered = recovered
        self.backupFolder = backupFolder
    }
}

/// The composition root (BLUEPRINT §3): protocol-typed services, built once by `live(...)` or a test composition, and
/// handed piecemeal to the stage models. Models never receive the container itself (no service locator) and never touch a
/// `ModelContext`; they use `LibraryStore`'s repositories. Concrete adapters are wired only in `AppContainer+Live.swift`.
@MainActor
public final class AppContainer {
    public let options: LaunchOptions
    public let dataMode: DataMode
    /// The clock every model reads (tests pass a fixed one).
    public let now: @Sendable () -> Date

    // Library
    public let library: LibraryStore
    /// What the store open produced. `markRecoveryNoticeShown()` updates `recovered.noticeShown`.
    public internal(set) var store: StoreStatus
    /// Rewrites the recovery manifest (set by the live composition; nil in memory and in tests).
    public var recoveryNoticeWriter: (@MainActor () throws -> Void)?

    // Conditions
    public let conditionsService: ConditionsService
    public let conditions: ConditionsStore

    // Find
    /// The Find engine. A computed property: when the composition supplied a factory (live and sample compositions do) it
    /// builds a fresh engine from the CURRENT `Preferences.disabledSources`, so a source toggle in Settings takes effect
    /// on the next search. Read it per search (`DiscoverySearch(engine: container.discovery)` per run), never cache it.
    public var discovery: DiscoveryEngine { discoveryFactory?() ?? fixedDiscovery }
    /// Builds a discovery engine from current preferences (nil for hand-made containers, which use `fixedDiscovery`).
    public var discoveryFactory: (@MainActor () -> DiscoveryEngine)?
    private let fixedDiscovery: DiscoveryEngine
    public let placeSearch: any PlaceSearchProvider
    public let geocoder: any Geocoder

    // Build
    public let routing: any RoutingProvider
    /// The drives the builder worked out, for Go (`PlannedLegStore.swift`). In memory only, never on disk: they are Apple Maps
    /// results (Apple Maps terms, Attachment 6, 2.5). Go reads what Build worked out in this session; after a relaunch it has none.
    public let plannedLegStore: any PlannedLegStoring = InMemoryPlannedLegStore()

    // Place details
    public let streetLevel: (any StreetLevelImageryProvider)?
    public let magnetic: any MagneticModelProvider
    public let gridReference: any GridReferenceProvider

    // Device and settings
    public let location: any LocationProviding
    public let keyVault: KeyVault
    public let preferences: Preferences
    /// Every source the app knows, for Settings ▸ Sources & Credits and the per-source status lists.
    public let sources: [SourceDescriptor]

    // Trip costs
    /// What the hosts pass to `makeTripCostsModel(..., regional:)` (DESIGN 6.6, R9-4). A live container with the EIA source switched on
    /// holds its provider (`.live`); with the switch off, `.off`: the switch is read once, when the container is built, so a change in
    /// Settings applies the next time Iter opens. A sample container holds the sample's seeded week and never a provider.
    public let regionalPrices: RegionalPrices
    /// The one costs store of this container (DESIGN R14-3; the lead's ruling of 18:09Z): every main window and the Mac's Settings window read this same
    /// object, and the hosts pass it to the models (a model never receives the container). Made once, by the composition, so it cannot be made twice. Only a
    /// sample container whose library is itself in memory has the in-memory one; every other container has the saved one over its own library
    /// (`LibraryCostsStore`), so a price he types is there at the next launch. Undo is each window's: a model is given its window's `UndoManager`, never one kept here.
    public let costsStore: (any CostsStoring)?

    public init(options: LaunchOptions, dataMode: DataMode, now: @escaping @Sendable () -> Date, library: LibraryStore,
                store: StoreStatus, conditionsService: ConditionsService, conditions: ConditionsStore, discovery: DiscoveryEngine,
                placeSearch: any PlaceSearchProvider, geocoder: any Geocoder, routing: any RoutingProvider,
                streetLevel: (any StreetLevelImageryProvider)?, magnetic: any MagneticModelProvider,
                gridReference: any GridReferenceProvider, location: any LocationProviding, keyVault: KeyVault,
                preferences: Preferences, sources: [SourceDescriptor], regionalPrices: RegionalPrices = .off,
                costsStore: (any CostsStoring)? = nil) {
        self.options = options
        self.dataMode = dataMode
        self.now = now
        self.library = library
        self.store = store
        self.conditionsService = conditionsService
        self.conditions = conditions
        self.fixedDiscovery = discovery
        self.placeSearch = placeSearch
        self.geocoder = geocoder
        self.routing = routing
        self.streetLevel = streetLevel
        self.magnetic = magnetic
        self.gridReference = gridReference
        self.location = location
        self.keyVault = keyVault
        self.preferences = preferences
        self.sources = sources
        self.regionalPrices = regionalPrices
        self.costsStore = costsStore
    }

    /// The shell calls this once it has shown the one-time "your library was recovered" notice. No-op when the store was
    /// not recovered (always so in memory).
    public func markRecoveryNoticeShown() {
        guard store.recovered?.needsNotice == true else { return }
        do { try recoveryNoticeWriter?() } catch { return }
        store.recovered?.noticeShown = true
    }
}
