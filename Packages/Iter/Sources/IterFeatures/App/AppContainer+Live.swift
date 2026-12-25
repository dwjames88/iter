import Foundation
import IterModel
import IterSources
import IterSourcesLive
import IterStore
import IterConditions
import IterDiscovery
import IterAstro
import IterAI
import IterCosts

extension AppContainer {
    /// The owner's real store for this platform (`StoreLocation.directStoreURL()` on the Mac).
    public static var defaultRealStoreURL: URL {
#if os(macOS)
        StoreLocation.directStoreURL()
#else
        StoreLocations.iOSStoreURL(applicationSupportDirectory:
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
#endif
    }

    private static var defaultBackupsDirectory: URL {
#if os(macOS)
        StoreLocations.backupsDirectory()
#else
        StoreLocations.backupsDirectory(applicationSupportDirectory:
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
#endif
    }

    /// The composition root of the app (and of the render copy). Decisions, all structural:
    ///
    /// - **Store.** `StorePlacement.resolve` against `realStoreURL`: only the real bundle id outside a test host can get the
    ///   real store; everything else gets memory or an explicit scratch path (refused inside the real folder, throwing
    ///   `AppContainerError.storePlacementRefused`). A file placement opens through `StoreOpener` only (backup before the
    ///   first V5 open, recovery on failure) with backups beside a scratch store in `Backups/`; the real store uses the real
    ///   backups folder and first runs the one-time copy out of the old sandbox container.
    /// - **Keys.** `KeyVault.system()` only for the real process; every other composition uses an in-memory keychain.
    /// - **Preferences.** The standard defaults only for the real process on its real store; otherwise ephemeral.
    /// - **Location.** `-IterLocation` fixes it; the real process uses `LiveLocationProvider` (asks at launch, nothing
    ///   gated); anything else is inert, so nothing ever prompts.
    /// - **Data.** `-IterSampleDataEnabled YES` swaps every network service for the sample services (`DataMode.sample`).
    ///   Otherwise live adapters. Their construction does no I/O; nothing is requested until a search or a report.
    /// - **Source toggles.** Find rebuilds its engine from `Preferences` on every read of `container.discovery`, so a toggle
    ///   takes effect on the next search. Conditions reads its source settings at launch: a toggle there applies on the
    ///   next launch (the Settings pane says so).
    /// - **Seed.** `-IterSeedTrip YES` adds the sample library, except on the real store.
    ///
    /// - **Clock.** `now` when the caller gives one (tests; the iOS shell passes its own), else the fixed clock of
    ///   `-IterNow` (in-memory launches only, so a real library's day never moves), else the system clock. With the fixed clock
    ///   the sample library starts "tomorrow" from it, so the sample trip and every score are the wireframes' (SAMPLE-DATA.md).
    ///
    /// - Parameter appVersion: for the User-Agent (app name and version only); the bundle's version when nil.
    public static func live(options: LaunchOptions, bundleID: String?, environment: [String: String],
                            realStoreURL: URL = AppContainer.defaultRealStoreURL, appVersion: String? = nil,
                            now: (@Sendable () -> Date)? = nil) throws -> AppContainer {
        try composeLive(options: options, bundleID: bundleID, environment: environment, realStoreURL: realStoreURL,
                        appVersion: appVersion, now: now, preferences: nil, warmOutlines: warmStateOutlines)
    }

    /// `live(...)` with the two things a test must be able to set: the preferences the container reads (nil: chosen by the rules
    /// above, so a test can have a source switched off at launch without touching the standard defaults) and the read of the state
    /// outlines that start schedules (the app's is `warmStateOutlines`).
    static func composeLive(options: LaunchOptions, bundleID: String?, environment: [String: String], realStoreURL: URL,
                            appVersion: String?, now: (@Sendable () -> Date)?, preferences chosen: Preferences?,
                            warmOutlines: @escaping @Sendable () throws -> Void) throws -> AppContainer {
        let plan = try StorePlan(options: options, bundleID: bundleID, environment: environment, realStoreURL: realStoreURL, now: now)
        let built = try StoreBuilder.build(placement: plan.placement, isRealStore: plan.isRealStore, bundleID: bundleID,
                                           backupsDirectory: plan.backupsDirectory, clock: plan.now)
        return compose(plan: plan, built: built, options: options, appVersion: appVersion, preferences: chosen, warmOutlines: warmOutlines)
    }

    /// `live(...)` for the app's launch: the same container, but the store is opened OFF the main thread (the one-time sandbox
    /// copy, the schema read, the backup, the open), so the caller's actor stays free while a big or an old library opens. Only the
    /// disk half runs on the background thread; the `LibraryStore` and everything after it are made here, on the main actor.
    /// Throws what `live` throws.
    ///
    /// `whenOlderLibrary` is the launch gate's signal (`LaunchGate.olderLibrarySignal`): called once, from the thread that opens the store,
    /// when the opener has found a library older than this build's, before it backs up or upgrades anything.
    public static func openLive(options: LaunchOptions, bundleID: String?, environment: [String: String],
                                realStoreURL: URL = AppContainer.defaultRealStoreURL, appVersion: String? = nil,
                                now: (@Sendable () -> Date)? = nil, whenOlderLibrary: (@Sendable () -> Void)? = nil) async throws -> AppContainer {
        try await openComposed(options: options, bundleID: bundleID, environment: environment, realStoreURL: realStoreURL,
                               appVersion: appVersion, now: now, preferences: nil, containers: .live, warmOutlines: warmStateOutlines,
                               whenOlderLibrary: whenOlderLibrary)
    }

    /// `openLive(...)` with what a test must be able to set: the factory the store opener builds containers with (a test holds or fails
    /// it), the preferences, and the outline read.
    static func openComposed(options: LaunchOptions, bundleID: String?, environment: [String: String], realStoreURL: URL,
                             appVersion: String?, now: (@Sendable () -> Date)?, preferences chosen: Preferences?,
                             containers: StoreContainerFactory,
                             warmOutlines: @escaping @Sendable () throws -> Void,
                             whenOlderLibrary: (@Sendable () -> Void)? = nil) async throws -> AppContainer {
        let plan = try StorePlan(options: options, bundleID: bundleID, environment: environment, realStoreURL: realStoreURL, now: now)
        let older: (@Sendable (StoreSchemaVersion) -> Void)? = whenOlderLibrary.map { signal in { @Sendable (_: StoreSchemaVersion) in signal() } }
        let opened = try await StoreBuilder.openOffMain(placement: plan.placement, isRealStore: plan.isRealStore, bundleID: bundleID,
                                                        backupsDirectory: plan.backupsDirectory, containers: containers, clock: plan.now,
                                                        olderLibraryFound: older)
        return compose(plan: plan, built: StoreBuilder.finish(opened, clock: plan.now), options: options, appVersion: appVersion,
                       preferences: chosen, warmOutlines: warmOutlines)
    }

    /// Where the store goes and which clock the launch reads: decided before anything opens, the same for both entries.
    @MainActor private struct StorePlan {
        let placement: StorePlacement
        let isRealProcess: Bool
        let isRealStore: Bool
        let now: @Sendable () -> Date
        let backupsDirectory: URL?

        init(options: LaunchOptions, bundleID: String?, environment: [String: String], realStoreURL: URL,
             now chosen: (@Sendable () -> Date)?) throws {
            now = chosen ?? AppContainer.launchClock(options)
            do {
                placement = try StorePlacement.resolve(bundleID: bundleID, options: options, environment: environment, realStoreURL: realStoreURL)
            } catch let refusal as StorePlacement.Refusal {
                throw AppContainerError.storePlacementRefused(refusal)
            }
            isRealProcess = StorePlacement.isRealProcess(bundleID: bundleID, environment: environment)
            isRealStore = isRealProcess && placement == .file(realStoreURL)
            backupsDirectory = isRealStore ? AppContainer.defaultBackupsDirectory : nil
        }
    }

    /// Everything after the store is open: keys, preferences, location, services, the container, the seed.
    private static func compose(plan: StorePlan, built: StoreBuilder.Built, options: LaunchOptions, appVersion: String?,
                                preferences chosen: Preferences?, warmOutlines: @escaping @Sendable () throws -> Void) -> AppContainer {
        let now = plan.now, placement = plan.placement, isRealProcess = plan.isRealProcess, isRealStore = plan.isRealStore
        let keys = isRealProcess ? KeyVault.system() : KeyVault(keychain: InMemoryKeychain())
        if isRealProcess { keys.carryOverLegacyKeys() }   // once; later launches see the marker and do nothing
        let preferences = chosen ?? (isRealStore ? Preferences(defaults: .standard) : Preferences.ephemeral())

        let location: any LocationProviding
        if let fixed = options.fixedLocation { location = FixedLocationProvider(fixed) }
        else if isRealProcess { location = LiveLocationProvider() }
        else { location = InertLocationProvider() }

        let services: AppServices
        let dataMode: DataMode
        if options.sampleData {
            dataMode = .sample
            services = SampleServices.make(now: now, preferences: preferences, keys: keys)
        } else {
            dataMode = .live
            let version = appVersion.map { UserAgent(version: $0) } ?? UserAgent.current
            services = LiveServices.make(userAgent: version, preferences: preferences, keys: keys, now: now,
                                         persistent: isRealStore, storeDirectory: placement.directory)
            removeSavedLegs(in: services.conditionsService.packsDirectory)
        }
        let container = assemble(options: options, dataMode: dataMode, now: now, built: built, services: services, location: location,
                                 keys: keys, preferences: preferences, seed: options.seedTrip && !isRealStore)
        // The state table is read here, once, off the main actor, for sample and live containers alike (about 20 ms the first time),
        // so the first cost recompute does not parse it on the main actor. A table that cannot be read is not fatal: a leg then has
        // no state and takes no regional price, and `TripCostsModel` logs it once (6.6).
        Task.detached(priority: .utility) { _ = try? warmOutlines() }
        return container
    }

    /// What a container's start schedules: the first read of the bundled state-outline table, which every later read reuses.
    nonisolated static func warmStateOutlines() throws {
        _ = try StateOutlines.stateCode(latitude: 0, longitude: 0)
    }

    /// Earlier builds kept each trip's drive legs in `<OfflinePacks>/<tripID>.legs`. They are Apple Maps results, which may not be
    /// stored beyond a temporary use (Apple Maps terms, Attachment 6, 2.5), so every live launch deletes what is left of them. Only
    /// `*.legs` files go; the packs beside them are not touched. No directory (sample data, in memory) or no such folder: nothing to do.
    static func removeSavedLegs(in packsDirectory: URL?) {
        guard let packsDirectory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: packsDirectory.path) else { return }
        for name in names where name.hasSuffix(".legs") {
            try? FileManager.default.removeItem(at: packsDirectory.appendingPathComponent(name))
        }
    }

    /// The common last step of every composition.
    static func assemble(options: LaunchOptions, dataMode: DataMode, now: @escaping @Sendable () -> Date, built: StoreBuilder.Built,
                         services: AppServices, location: any LocationProviding, keys: KeyVault, preferences: Preferences,
                         seed: Bool) -> AppContainer {
        built.library.actionName = { StoreActionNames.english($0) }
        // A sample container never fetches: it holds the sample's seeded week, whatever the composition left (X12, R9-4).
        let regionalPrices = dataMode == .sample ? sampleRegionalPrices : services.regionalPrices
        let container = AppContainer(
            options: options, dataMode: dataMode, now: now, library: built.library, store: built.status,
            conditionsService: services.conditionsService, conditions: ConditionsStore(service: services.conditionsService),
            discovery: services.discoveryFactory(), placeSearch: services.placeSearch, geocoder: services.geocoder,
            routing: services.routing, streetLevel: services.streetLevel, magnetic: services.magnetic,
            gridReference: services.gridReference, location: location, keyVault: keys, preferences: preferences,
            sources: services.sources, regionalPrices: regionalPrices,
            costsStore: costsStore(dataMode: dataMode, options: options, library: built.library, preferences: preferences, now: now))
        // "Learn From My Library": the profile is summed from the library at search time (cheap), only when the toggle is on.
        let library = built.library
        container.discoveryFactory = { [preferences] in
            let engine = services.discoveryFactory()
            guard preferences.learnFromLibrary else { return engine }
            return engine.with(libraryProfile: LibraryProfile.current(in: library))
        }
        container.recoveryNoticeWriter = built.recoveryWriter
        if seed {
            let seeded = SampleLibrary.seed(into: built.library, now: now())
            // A render with the fixed clock says what it seeded, so a log shows the clock took (the smoke launch greps it).
            if options.fixedNow != nil, let trip = built.library.trips.trip(id: seeded.canyonCountryID), let start = LocalDay(iso: trip.startDayISO) {
                print(fixedClockLine(clock: now(), tripName: trip.name, start: start, dayCount: trip.dayCount, recents: options.seedsSampleRecents))
                fflush(stdout)
            }
        }
        return container
    }

    /// The sample's regional prices: EIA Rocky Mountain, regular, $3.098, the week of Mon, Jun 7, 2027, seeded and not a figure EIA
    /// published (X12). Made once: building it works out the Montana trip.
    private static let sampleRegionalPrices: RegionalPrices = .seeded([CostsPreviewData.montana().seededAverage])

    /// The clock of a launch: `-IterNow` when it is honoured, else the system clock.
    static func launchClock(_ options: LaunchOptions) -> @Sendable () -> Date {
        guard let fixed = options.fixedNow else { return { Date() } }
        return { fixed }
    }

    /// `iter-now: clock=2026-12-08T01:20:00Z trip="Canyon Country" days=2026-12-08..2026-12-11 count=4 recents=2`
    static func fixedClockLine(clock: Date, tripName: String, start: LocalDay, dayCount: Int, recents: Bool) -> String {
        let end = start.adding(days: max(0, dayCount - 1))
        return "iter-now: clock=\(ISO8601DateFormatter().string(from: clock)) trip=\"\(tripName)\" days=\(start)..\(end) count=\(dayCount) recents=\(recents ? SampleRecents.queries.count : 0)"
    }

    /// A completer for the Suggestions list, one per search model: the sample completer in sample mode (it completes from the
    /// curated catalogue and the header reads "Sample Places"); nil until the MapKit adapter arrives (phase 3), when `FindModel`
    /// shows no Apple Maps rows.
    public func makeSearchCompleter() -> (any SearchCompleting)? {
        dataMode == .sample ? SampleCompleter() : nil
    }
}

extension StorePlacement {
    /// The folder the placement lives in (nil in memory): where per-store support folders (offline packs) go.
    var directory: URL? {
        if case .file(let url) = self { return url.deletingLastPathComponent() }
        return nil
    }
}

/// The live adapters, wired exactly as `Phase4LiveTests` wires them.
@MainActor
enum LiveServices {
    static func make(userAgent: UserAgent, preferences: Preferences, keys: KeyVault, now: @escaping @Sendable () -> Date,
                     persistent: Bool, storeDirectory: URL?) -> AppServices {
        let http = SourceHTTP(userAgent: userAgent)
        let cacheDirectory: URL? = persistent
            ? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appending(path: "Iter/Sources", directoryHint: .isDirectory)
            : nil
        let cache = SourceCache(directory: cacheDirectory)

        let nomads = NOMADSForecastProvider(http: http, cache: cache)
        let metar = AviationWeatherProvider(http: http)
        let conditionSources: [any SourceDescribing] = [
            nomads, HRRRSmokeProvider(sharing: nomads), MetNorwayProvider(http: http), metar, NWSProvider(http: http),
            SWPCAuroraProvider(http: http), HMSSmokeProvider(http: http), TerrariumTerrainProvider(http: http, blobCache: cache),
            NoSkyBrightnessProvider(), NoSeeingProvider(),
        ]
        let overpass = OverpassProvider(http: http)
        let discoveryProviders = DiscoveryProviders(
            geocoders: [MapKitGeocoder()], boundaries: [OverpassBoundaryProvider(http: http)],
            gazetteers: [MapKitPOIGazetteer(), overpass, GNISProvider(http: http)],
            placeSearch: [MapKitPlaceSearch()], textEvidence: [WikipediaProvider(http: http), WikivoyageProvider(http: http)],
            photoEvidence: [CommonsProvider(http: http)])

        let placeSearch = MapKitPlaceSearch()
        let geocoder = MapKitGeocoder()
        let routing = MapKitDirections()
        let lookAround = MapKitLookAround()
        let magnetic = WorldMagneticModelProvider()
        let mgrs = MGRSProvider()

        // Descriptors for Settings ▸ Sources & Credits: every wired source plus the catalogue entries nothing here uses yet
        // (satellite and radar overlays, point elevation), so the credits cover everything the app can show.
        var descriptors = conditionSources.map(\.descriptor)
        descriptors += [placeSearch.descriptor, geocoder.descriptor, routing.descriptor, lookAround.descriptor, magnetic.descriptor, mgrs.descriptor]
        let wired = Set(descriptors.map(\.id))
        descriptors += discoveryProviders.geocoders.map(\.descriptor) + discoveryProviders.boundaries.map(\.descriptor)
            + discoveryProviders.gazetteers.map(\.descriptor) + discoveryProviders.textEvidence.map(\.descriptor)
            + discoveryProviders.photoEvidence.map(\.descriptor)
        var seen = Set<SourceID>()
        descriptors = (descriptors + SourceCatalogue.all.filter { !wired.contains($0.id) }).filter { seen.insert($0.id).inserted }

        let settings = SourceSettings.current(preferences, keys: keys)
        let service = ConditionsService(ConditionsDependencies(
            registry: SourceRegistry(sources: conditionSources, settings: settings), cache: cache,
            clock: SystemSourceClock(), ephemeris: Astronomy(),
            packDirectory: storeDirectory?.appending(path: "OfflinePacks", directoryHint: .isDirectory)))

        return AppServices(
            conditionsService: service,
            discoveryFactory: {
                DiscoveryEngine(providers: discoveryProviders.filtered(.current(preferences, keys: keys)), model: LiveServices.languageModel())
            },
            placeSearch: placeSearch, geocoder: geocoder, routing: routing, streetLevel: lookAround, magnetic: magnetic,
            gridReference: mgrs, sources: descriptors,
            regionalPrices: regionalPrices(settings: settings, http: http, cache: cache))
    }

    /// EIA's weekly averages for the cost models (DESIGN 6.6, R9-4): the provider on this container's `http` and `cache` while the source
    /// is switched on, built once and asked only when a trip's costs need a region's figure; `.off` while it is switched off, and then
    /// no provider exists. The switch is read here, so a change in Settings applies the next time Iter opens.
    static func regionalPrices(settings: SourceSettings, http: any HTTPClient, cache: any BlobCaching) -> RegionalPrices {
        let eia = SourceCatalogue.eiaRetailFuel
        guard settings.isEnabled(eia), settings.keySatisfied(eia) else { return .off }
        return .live(EIAFuelPriceProvider(http: http, cache: cache, descriptor: eia))
    }

    /// Apple Intelligence through the resilient wrapper; the engine falls back to Basic search when it is unavailable.
    static func languageModel() -> (any LanguageModeling)? { ResilientLanguageModel(FoundationModelsLanguageModel()) }
}

extension AppContainer {
    /// The Settings model over this container's preferences, keys and source list (the model never sees the container).
    public func settingsModel() -> SettingsModel {
        SettingsModel(preferences: preferences, keyVault: keyVault, sources: sources, dataMode: dataMode)
    }

    /// The library model over this container's store and clock.
    public func libraryModel(timeZone: TimeZone = .current) -> LibraryModel {
        LibraryModel(library: library, now: now, timeZone: timeZone)
    }
}
