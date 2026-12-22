import Foundation
import Observation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// Each model's `values` is worked out when read, so a view redraws only because reading it registers the library's revision, the costs
/// store's revision and the cost model's outputs. Each test reads `values` under observation and makes one change of each kind.
@MainActor
@Suite struct CostsSettingsObservationTests {
    @Test func tripSettingsFollowsTheLibraryTheStoreAndTheCostModel() throws {
        let h = try CostsSettingsHarness()
        let fresh = h.freshCosts()
        let settings = try h.settings(costs: fresh)
        let record = try #require(h.library.trips.trip(id: h.tripID))
        #expect(changes({ _ = settings.values }) { h.act { h.library.trips.rename(record, to: "Glacier Run") } })
        #expect(changes({ _ = settings.values }) { h.store.setLastPrice(milli: 3098, for: .gallons) })
        #expect(changes({ _ = settings.values }) { fresh.update(h.montana.basis) })
    }

    @Test func stopRoadFollowsTheLibraryTheStoreAndTheCostModel() throws {
        let h = try CostsSettingsHarness()
        let fresh = h.freshCosts()
        let libby = try h.road(h.libby, costs: fresh)
        let record = try #require(h.stopRecord(h.libby))
        #expect(changes({ _ = libby.values }) { h.act { h.library.trips.setDwell(record, minutes: 30) } })
        #expect(changes({ _ = libby.values }) {
            h.act {
                h.store.setStopCosts(StopCostFields(role: .fuel, isSkipped: true), for: h.libby, actionName: CostsWords.skipStop,
                                     undoManager: h.undo)
            }
        })
        #expect(changes({ _ = libby.values }) { fresh.update(h.montana.basis) })
    }

    @Test func stayFollowsTheLibraryTheStoreAndTheCostModel() throws {
        let h = try CostsSettingsHarness()
        let fresh = h.freshCosts()
        let stay = try h.stay(h.lodge, costs: fresh)
        let record = try #require(h.stopRecord(h.lodge))
        #expect(changes({ _ = stay.values }) { h.act { h.library.trips.setDwell(record, minutes: 30) } })
        var fields = h.store.stopCosts(h.lodge)
        fields.stayNotes = "Late check-in"
        #expect(changes({ _ = stay.values }) {
            h.act { h.store.setStopCosts(fields, for: h.lodge, actionName: CostsWords.changeNotes, undoManager: h.undo) }
        })
        #expect(changes({ _ = stay.values }) { fresh.update(h.montana.basis) })
    }

    /// Whether what `read` reads is changed by `write`, as SwiftUI would see it.
    private func changes(_ read: () -> Void, by write: () -> Void) -> Bool {
        let flag = Changed()
        withObservationTracking(read) { flag.set() }
        write()
        return flag.value
    }
}

/// Set from observation's `onChange`, which may run on any thread.
private final class Changed: @unchecked Sendable {
    private let lock = NSLock()
    private var changed = false

    var value: Bool { lock.withLock { changed } }
    func set() { lock.withLock { changed = true } }
}
