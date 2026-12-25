import Foundation
import IterStore

extension AppContainer {
    /// The store of the cost fields, handed to every cost model. A sample container whose library is itself in memory gets the in-memory
    /// store (nothing it holds outlives the process, as its library); every other container gets the saved one over its own library, so
    /// what he types is there at the next launch. Each call makes a new store: call it once per container and share it, so two windows
    /// on one trip read the same costs. Undo is each window's: a model is given its window's `UndoManager` by its factory and passes it
    /// to every write (`CostsStoring`).
    public func makeCostsStore() -> (any CostsStoring)? {
        Self.costsStore(dataMode: dataMode, options: options, library: library, preferences: preferences, now: now)
    }

    static func costsStore(dataMode: DataMode, options: LaunchOptions, library: LibraryStore, preferences: Preferences,
                           now: @escaping @Sendable () -> Date) -> any CostsStoring {
        if dataMode == .sample && options.inMemoryStore { return InMemoryCostsStore(now: now) }
        return LibraryCostsStore(library: library, preferences: preferences, now: now)
    }
}
