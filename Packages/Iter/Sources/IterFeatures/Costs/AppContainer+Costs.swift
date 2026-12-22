import Foundation

extension AppContainer {
    /// The store of the cost fields, handed to every cost model. Only a sample container whose library is itself in memory gets one, so
    /// nothing he keeps loses its costs: anywhere else his typed prices would vanish at relaunch (A20), so it gets none and shows no cost
    /// screen until TC7's `LibraryCostsStore` takes this line's place. Each call makes a new, empty store: call it once per container and
    /// share it, so two windows on one trip read the same costs.
    public func makeCostsStore() -> (any CostsStoring)? {
        guard dataMode == .sample, options.inMemoryStore else { return nil }
        return InMemoryCostsStore(now: now)
    }
}
