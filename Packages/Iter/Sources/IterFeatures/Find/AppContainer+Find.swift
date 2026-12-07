import Foundation
import IterDiscovery

extension AppContainer {
    /// The Find model on the container's discovery engine, place search, geocoder, routing, library and preferences, with the
    /// container's search completer (`makeSearchCompleter()`: the sample completer in sample mode, none until the MapKit adapter
    /// lands) and the Recents list. `recents` is the one list Home reads and `FindModel` writes; the model's `recents` property
    /// hands it on, so the shell does not make a second.
    public func makeFindModel(configuration: FindConfiguration = FindConfiguration(), recents: RecentSearches? = nil) -> FindModel {
        let model = FindModel(discoveryFactory: { [unowned self] in self.discovery }, placeSearch: placeSearch, geocoder: geocoder, routing: routing, streetLevel: streetLevel,
                  magnetic: magnetic, gridReference: gridReference, library: library, preferences: preferences, location: location, now: now,
                  configuration: configuration, scores: StoreFindScores(conditions), completer: makeSearchCompleter(),
                  recents: recents ?? makeRecentSearches())
        model.notices = .forLaunch(inMemoryStore: options.inMemoryStore)
        return model
    }

    /// Recent searches (E5). They live in the app's own defaults only when the data is live and the store is a file; sample mode and
    /// in-memory launches get a throwaway suite, so a render or a test never writes the owner's defaults. In sample mode with the fixed
    /// clock (`LaunchOptions.seedsSampleRecents`) the list starts with the two searches of the wireframes.
    public func makeRecentSearches() -> RecentSearches {
        let persistent: Bool
        if case .file = store.placement { persistent = dataMode == .live && !options.inMemoryStore } else { persistent = false }
        let defaults: UserDefaults
        if persistent {
            defaults = .standard
        } else {
            let name = "iter.recents.\(UUID().uuidString)"
            // Never a fallback to `.standard`: a throwaway list must not be able to reach the owner's defaults.
            defaults = UserDefaults(suiteName: name)!
            defaults.removePersistentDomain(forName: name)
        }
        return RecentSearches(defaults: defaults, seed: options.seedsSampleRecents ? RecentSearches.sampleSeed : [], now: now)
    }
}
