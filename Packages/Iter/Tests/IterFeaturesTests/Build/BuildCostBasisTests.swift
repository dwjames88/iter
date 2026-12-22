import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
@testable import IterFeatures

// The plan handed to the trip's cost model (wave 2R, B2 item 6): once per recompute that has a trip and once at attach, never with no
// attachment, built from the plan the rows show and the cost basis `CostsPreviewData.montana()` states.

@MainActor
private func costModel(for m: MontanaTrip, store: InMemoryCostsStore) -> TripCostsModel {
    TripCostsModel(tripID: m.record.id, store: store, regional: .off, now: { montanaNow }, timeZone: montanaDenver, locale: Locale(identifier: "en_US"),
                   unit: .miles)
}

@MainActor
@Suite("Build: the cost basis") struct BuildCostBasisTests {
    @Test func theModelIsHandedTheBasisOncePerRecomputeAndOnceAtAttach() async throws {
        let m = try MontanaTrip()
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        let costs = costModel(for: m, store: store)
        // Nothing is attached: nothing is handed over, however often the plan is recomputed.
        model.refreshIfChanged()
        #expect(model.costsUpdateCount == 0 && costs.basis == nil)
        // Once at attach, with the plan as it stands.
        model.attachCosts(store: store, model: costs)
        #expect(model.costsUpdateCount == 1 && costs.basis != nil)
        // A refresh with nothing changed is no recompute.
        model.refreshIfChanged()
        #expect(model.costsUpdateCount == 1)
        // Once per recompute: an edit of the trip, a write to the store, and a drive that arrives each make one.
        model.rename("Montana Loop, again")
        #expect(model.costsUpdateCount == 2)
        var fields = store.tripCosts(m.record.id)
        fields.dayStartMinutes = 7 * 60
        store.setTripCosts(fields, for: m.record.id, actionName: "Day Start", undoManager: nil)
        model.refreshIfChanged()
        #expect(model.costsUpdateCount == 3)
        let before = model.recomputeCount
        #expect(await m.load(model))
        #expect(model.costsUpdateCount == 3 + (model.recomputeCount - before))
        #expect(model.costsUpdateCount > 3)
    }

    @Test func aModelThatWentAwayIsNotKeptAliveAndNotCalled() throws {
        let m = try MontanaTrip()
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        var costs: TripCostsModel? = costModel(for: m, store: store)
        weak var watcher = costs
        model.attachCosts(store: store, model: costs)
        #expect(model.costsUpdateCount == 1)
        costs = nil
        #expect(watcher == nil, "the builder holds its cost model weakly")
        model.rename("Montana Loop, again")
        #expect(model.costsUpdateCount == 1)
    }

    @Test func montanaGivesTheBasisTheCostsPreviewDataStates() async throws {
        // Kootenai Falls is a stop of the library's trip and skipped; the preview's trip has no such stop and the same five drives.
        let m = try MontanaTrip(kootenai: true)
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        var fields = store.stopCosts(m.stopID("Kootenai Falls"))
        fields.isSkipped = true
        store.setStopCosts(fields, for: m.stopID("Kootenai Falls"), actionName: "Skip Stop", undoManager: nil)
        let costs = costModel(for: m, store: store)
        model.attachCosts(store: store, model: costs)
        #expect(await m.load(model))
        let basis = try #require(costs.basis)
        let preview = CostsPreviewData.montana()
        let expected = preview.basis

        // Names, the start, the loading set and the driving as the rows show it: 225, 89, 97, 121, 85 minutes; 314 and 303 a day; 617.
        #expect(basis.stopNames.values.sorted() == expected.stopNames.values.sorted())
        #expect(basis.trip.stops.map(\.place.name) == expected.trip.stops.map(\.place.name))
        #expect(basis.trip.dayCount == expected.trip.dayCount && basis.trip.name == expected.trip.name)
        #expect(basis.startName == "Great Falls" && basis.startName == expected.startName)
        #expect(basis.pending.isEmpty && basis.pending == expected.pending)
        #expect(basis.driving == expected.driving)
        #expect(basis.driving == DrivingMinutes(perLeg: [225, 89, 97, 121, 85], perDay: [314, 303], trip: 617))
        #expect(basis.legStarts == expected.legStarts)
        // The drives the cost core reads, in its order, one leg Libby to Sandpoint: the same names, metres, seconds and times.
        func shape(_ layout: TripDayLayout) -> [String] {
            TripCostInputs.drives(layout).map { d in "\(d.fromName) \(d.fromStart) \(d.leg?.meters ?? -1) \(d.leg?.seconds ?? -1) \(d.drivenOnDay)" }
        }
        #expect(shape(basis.layout) == shape(expected.layout))
        #expect(shape(basis.layout).count == 5 && shape(basis.layout)[3] == "Libby false 169464.0 7260.0 1")
        // Not compared, and a difference to report: the preview's layout is scheduled with no day settings (`CostsPreviewData.swift:73`), so
        // its drives have no leave-by, where this plan's start the day at 8:00 AM, as the frames draw; and it carries no light.
        #expect(shownTime(basis.layout.groups[0].items.compactMap { if case .driveIn(let d) = $0 { d.leaveBy } else { nil } }.first, in: montanaDenver) == "08:00")
        #expect(basis.layout.groups.map(\.stopCount) == expected.layout.groups.map(\.stopCount) && basis.layout.groups.map(\.drivingSeconds) == expected.layout.groups.map(\.drivingSeconds))
    }

    @Test func drivesStillLoadingArePendingAndEveryFigureOverThemIsUnknown() throws {
        // Attached, never opened: no drive has been asked for, so every incoming drive is loading.
        let m = try MontanaTrip()
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        let costs = costModel(for: m, store: store)
        model.attachCosts(store: store, model: costs)
        let basis = try #require(costs.basis)
        #expect(basis.pending == Set(model.stopIDs))
        #expect(basis.driving == DrivingMinutes(perLeg: [nil, nil, nil, nil, nil], perDay: [nil, nil], trip: nil))
        #expect(basis.legStarts.count == 5 && basis.startName == "Great Falls")
        // The rows show their estimates meanwhile.
        #expect(model.header?.drivingShownMinutes ?? 0 > 0)
    }
}
