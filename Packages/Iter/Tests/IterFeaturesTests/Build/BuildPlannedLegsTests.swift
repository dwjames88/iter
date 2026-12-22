import Foundation
import Testing
import IterAstro
import IterModel
import IterPlan
import IterSky
import IterSources
import IterStore
@testable import IterFeatures

@MainActor
@Suite struct BuildPlannedLegsTests {
    private func settled(_ model: BuildModel) async -> Bool {
        let done = await settle { !model.isLoadingDrives }
        model.refreshIfChanged()
        return done
    }

    private func model(_ h: BuildHarness, store: any PlannedLegStoring, sample: Bool = false, library: LibraryStore? = nil,
                       tripID: UUID? = nil) -> BuildModel {
        let sleeper = h.sleeper
        return BuildModel(tripID: tripID ?? h.trip.id, library: library ?? h.library, conditions: h.conditions, packs: h.packs, routing: h.routing, now: { testNow },
                          engine: LightEngine(ephemeris: MemoizedEphemeris.shared), timing: BuildTiming(sleep: { try await sleeper.sleep($0) }),
                          legStore: store, isSampleData: sample)
    }

    @Test func buildKeepsItsRealDrivesForGoAndTheyStillFitTheTrip() async throws {
        let h = try BuildHarness()
        let store = InMemoryPlannedLegStore()
        let m = model(h, store: store)
        m.open()
        #expect(await settled(m))
        defer { m.close() }
        let saved = try #require(store.load(tripID: h.trip.id))
        #expect(saved.entries.count == 5, "one drive for each leg of the six-stop trip")
        #expect(saved.entries.allSatisfy { $0.mode == PlannedLegs.drivingMode && !$0.leg.isEstimate && $0.computedAt == testNow })
        let trip = h.trip.value()
        let legs = saved.legs(for: trip, start: nil)
        #expect(legs.count == 5)
        // A place that moved more than the tolerance drops its legs; the rest stay.
        var moved = trip
        moved.stops[1].place.coordinate = Coordinate(latitude: moved.stops[1].place.coordinate.latitude + 0.5, longitude: moved.stops[1].place.coordinate.longitude)
        let after = saved.legs(for: moved, start: nil)
        #expect(after.count == 3)
    }

    @Test func aSecondOpenWritesNothingNew() async throws {
        let h = try BuildHarness()
        let store = InMemoryPlannedLegStore()
        let first = model(h, store: store)
        first.open()
        #expect(await settled(first))
        first.close()
        let firstSave = try #require(store.load(tripID: h.trip.id))
        #expect(store.saveCount == 1, "written once, when the lookups settled")
        let again = model(h, store: store)
        again.open()
        #expect(await settled(again))
        again.close()
        // Same drives, same dates: a later open never shrinks or rewrites what a full plan saved.
        let saved = try #require(store.load(tripID: h.trip.id))
        #expect(saved == firstSave)
        #expect(store.saveCount == 1)
    }

    /// The drives are Apple Maps results: a live container keeps them in memory for Go to read in the same process and writes no `.legs`
    /// file (or anything of them) under the folder it lives in.
    @Test func aLiveContainerKeepsItsPlannedLegsInMemoryAndBuildAndGoShareThem() async throws {
        let h = try BuildHarness()
        let dir = try Fixtures.scratch("iter-legs")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fakeReal = try Fixtures.scratch("iter-fake-real").appending(path: "Iter.store")
        let container = try AppContainer.live(options: LaunchOptions(storePath: dir.appending(path: "Scratch.store").path),
                                              bundleID: "com.dwjames.iter.render", environment: [:], realStoreURL: fakeReal)
        #expect(container.dataMode == .live && container.plannedLegStore is InMemoryPlannedLegStore)
        let tripID = container.library.trips.create(from: TripTemplates.template(id: "canyon-country")!, startDay: h.day).id

        // Build plans the trip against the container's store, as `makeBuildModel` wires it.
        let m = model(h, store: container.plannedLegStore, library: container.library, tripID: tripID)
        m.open()
        #expect(await settled(m))
        m.close()

        // Go reads them the way `GoController.input(forTrip:)` does.
        let trip = try #require(container.library.trips.trip(id: tripID)).value()
        let legs = try #require(container.plannedLegStore.load(tripID: tripID)).legs(for: trip, start: nil)
        #expect(legs.count == 5 && legs.values.allSatisfy { !$0.isEstimate && $0.path.count >= 2 })

        container.library.flush()
        let files = try #require(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)).allObjects.compactMap { $0 as? URL }
        #expect(files.contains { $0.lastPathComponent.hasPrefix("Scratch.store") }, "the store is there, so the walk saw the folder")
        #expect(files.allSatisfy { $0.pathExtension != "legs" })
    }

    @Test func sampleDataBuildsNoPackAndSaysSoInsteadOfFailing() async throws {
        let h = try BuildHarness()
        let m = model(h, store: InMemoryPlannedLegStore(), sample: true)
        m.open()
        m.setPinned(true)
        for _ in 0..<50 { await Task.yield() }
        #expect(h.packs.builds.isEmpty)
        #expect(m.packState == .sampleData)
        m.close()
    }
}

@MainActor
@Suite struct BuildSampleBasisTests {
    @Test func sampleModeLabelsEveryDriveAsSampleNeverTraffic() async throws {
        let h = try BuildHarness()
        let sleeper = h.sleeper
        func bases(sample: Bool) async -> Set<String> {
            let m = BuildModel(tripID: h.trip.id, library: h.library, conditions: h.conditions, packs: h.packs, routing: h.routing, now: { testNow },
                               engine: LightEngine(ephemeris: MemoizedEphemeris.shared), timing: BuildTiming(sleep: { try await sleeper.sleep($0) }),
                               legStore: nil, isSampleData: sample)
            m.open()
            _ = await settle { !m.isLoadingDrives }
            m.refreshIfChanged()
            defer { m.close() }
            return Set(m.driveRows.compactMap { $0.basis?.label })
        }
        let live = await bases(sample: false)
        #expect(live.contains("With traffic"))
        let sample = await bases(sample: true)
        #expect(sample == ["Sample drive time"])
    }
}
