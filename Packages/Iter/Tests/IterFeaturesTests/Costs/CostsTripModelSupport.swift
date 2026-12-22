import Foundation
import IterCosts
import IterModel
import IterSources
@testable import IterFeatures

/// The Montana sample as the trip's cost model takes it: its store, its basis, en_US, the device on Mountain time (SAMPLE-DATA 6).
@MainActor
enum CostsModelFixture {
    static let locale = Locale(identifier: "en_US")
    static let zone = TimeZone(identifier: "America/Denver")!

    static func store(_ montana: MontanaCosts, seed: CostsSeed? = nil) -> InMemoryCostsStore {
        let now = montana.now
        return InMemoryCostsStore(now: { now }, seed: seed ?? montana.seed)
    }

    /// A model of `montana`'s trip at `now` (the sample's clock unless given), already fed its basis; regional: the seeded week.
    static func model(_ montana: MontanaCosts, store: InMemoryCostsStore, regional: RegionalPrices? = nil, basis: TripCostBasis? = nil,
                      now: Date? = nil, unit: DistanceUnit = .miles) -> TripCostsModel {
        let instant = now ?? montana.now
        let model = TripCostsModel(tripID: montana.trip.id, store: store, regional: regional ?? .seeded([montana.seededAverage]),
                                   now: { instant }, timeZone: zone, locale: locale, unit: unit)
        model.update(basis ?? montana.basis)
        return model
    }

    /// The sample's seeded week as the source layer hands it over: Rocky Mountain (PADD 4), week of Mon, Jun 7, 2027, published Tue, Jun 8.
    static func weekOfJune7(_ milli: Int, grade: FuelPriceGrade = .regular) -> FuelPrice {
        FuelPrice(area: .padd4, grade: grade, priceMilli: milli, week: Date(timeIntervalSince1970: 1_812_326_400),
                  published: Date(timeIntervalSince1970: 1_812_412_800))
    }

    static func garage(_ vehicle: Vehicle, at date: Date) -> [GarageVehicle] {
        [GarageVehicle(vehicle: vehicle, isDefault: true, createdAt: date, updatedAt: date)]
    }
}

/// Waits for work the model started on the main actor (a store change, a fetch answer): yields first, then 1 ms naps, until `condition` holds or
/// ten seconds have passed on a clock. The bound is a deadline, not a count of polls, so a loaded machine is waited for and only a real hang fails.
@MainActor
func costsEventually(_ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(10))
    var attempt = 0
    while clock.now < deadline {
        if condition() { return true }
        if attempt < 40 { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(1)) }
        attempt += 1
    }
    return condition()
}

/// A `FuelPriceProviding` with no network. It records each grade asked; it answers at once, or, while `holds`, only when released. A
/// question cancelled while held, or before it is held, is answered with the current answer, so a model that publishes after a cancel
/// would show it, and no question hangs (REVIEW-TC3A N8).
final class CostsFakeFuelPrices: FuelPriceProviding, @unchecked Sendable {
    let descriptor = SourceCatalogue.eiaRetailFuel
    private let lock = NSLock()
    private let holds: Bool
    private var answer: [FuelPrice]
    private var waiting: [UUID: CheckedContinuation<[FuelPrice], Never>] = [:]
    private var asked: [FuelPriceGrade] = []
    private var cancels = 0
    private var cancelledIDs: Set<UUID> = []

    init(answer: [FuelPrice], holds: Bool = false) {
        self.answer = answer
        self.holds = holds
    }

    var calls: [FuelPriceGrade] { lock.withLock { asked } }
    var held: Int { lock.withLock { waiting.count } }
    var cancelled: Int { lock.withLock { cancels } }

    func prices(for grade: FuelPriceGrade) async -> [FuelPrice] {
        let immediate = lock.withLock { () -> [FuelPrice]? in
            asked.append(grade)
            return holds ? nil : answer
        }
        if let immediate { return immediate }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<[FuelPrice], Never>) in
                let early = lock.withLock { () -> [FuelPrice]? in
                    if cancelledIDs.contains(id) { return answer }
                    waiting[id] = continuation
                    return nil
                }
                if let early { continuation.resume(returning: early) }
            }
        } onCancel: {
            let found = lock.withLock { () -> (CheckedContinuation<[FuelPrice], Never>?, [FuelPrice]) in
                cancels += 1
                cancelledIDs.insert(id)
                return (waiting.removeValue(forKey: id), answer)
            }
            found.0?.resume(returning: found.1)
        }
    }

    /// Answers every held question, with `replacement` when given (it also becomes the answer).
    func release(_ replacement: [FuelPrice]? = nil) {
        let found = lock.withLock { () -> ([CheckedContinuation<[FuelPrice], Never>], [FuelPrice]) in
            if let replacement { answer = replacement }
            defer { waiting = [:] }
            return (Array(waiting.values), answer)
        }
        for continuation in found.0 { continuation.resume(returning: found.1) }
    }
}
