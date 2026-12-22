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

/// Waits for work the model started on the main actor that no test can await, a store write reaching an open model through its
/// observation: yields first, then 1 ms naps, until `condition` holds or 60 seconds have passed on a clock. The bound is a deadline, not a
/// count of polls, so a loaded machine is waited for and only a real hang fails. Sixty, not ten: a whole `IterFeaturesTests` run starts
/// some 800 tests at once and its main actor works through them for 12 to 13 seconds, so a ten-second bound sat on the edge and failed
/// once. A regional question is never waited for here: `costsAwaitQuestion` and the stub's `untilAsked`/`untilHeld` wait for the event
/// itself. A cancelled test (its time limit passed) stops waiting.
@MainActor
func costsEventually(_ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(60))
    var attempt = 0
    while clock.now < deadline, !Task.isCancelled {
        if condition() { return true }
        if attempt < 40 { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(1)) }
        attempt += 1
    }
    return condition()
}

/// Waits for a regional question the model asked (its `fetchTask`, taken with `try #require` right after the call that asks) to end:
/// answered (`received` and its recompute have run) or, cancelled, dropped. No clock: it returns once that has happened, however long the
/// machine takes. A test using it carries `.timeLimit(.minutes(5))` for a real hang (the limit's clock also counts the whole target's
/// main-actor backlog, 12 to 13 seconds on the Mac today): when it passes, the test is cancelled, so is the question, a held stub answers
/// it, the task ends, and the test goes on to fail on what it reads rather than hang. It takes no optional, so a test cannot wait on
/// "no question" and read state with nothing waited for.
@MainActor
func costsAwaitQuestion(_ question: Task<Void, Never>) async {
    await withTaskCancellationHandler {
        await question.value
    } onCancel: {
        question.cancel()
    }
}

/// A `FuelPriceProviding` with no network. It records each grade asked; it answers at once, or, while `holds`, only when released. A
/// question cancelled while held, or before it is held, is answered with the current answer, so a model that publishes after a cancel
/// would show it, and no question hangs. A test waits for the model's question itself with `untilAsked` and `untilHeld`,
/// never for a clock, so the order is forced: asked, held, released, answered.
final class CostsFakeFuelPrices: FuelPriceProviding, @unchecked Sendable {
    let descriptor = SourceCatalogue.eiaRetailFuel
    private let lock = NSLock()
    private let holds: Bool
    private var answer: [FuelPrice]
    private var waiting: [UUID: CheckedContinuation<[FuelPrice], Never>] = [:]
    private var asked: [FuelPriceGrade] = []
    private var cancels = 0
    private var cancelledIDs: Set<UUID> = []
    private var watchers: [UUID: Watcher] = [:]
    private var cancelledWatchers: Set<UUID> = []

    /// A test waiting for the stub to reach a state: `ready(asked, held)`, the questions asked in all and those held now.
    private struct Watcher {
        let ready: @Sendable (_ asked: Int, _ held: Int) -> Bool
        let continuation: CheckedContinuation<Void, Never>
    }

    init(answer: [FuelPrice], holds: Bool = false) {
        self.answer = answer
        self.holds = holds
    }

    var calls: [FuelPriceGrade] { lock.withLock { asked } }
    var held: Int { lock.withLock { waiting.count } }
    var cancelled: Int { lock.withLock { cancels } }

    func prices(for grade: FuelPriceGrade) async -> [FuelPrice] {
        let (immediate, woken) = lock.withLock { () -> ([FuelPrice]?, [CheckedContinuation<Void, Never>]) in
            asked.append(grade)
            return (holds ? nil : answer, readyWatchers())
        }
        for watcher in woken { watcher.resume() }
        if let immediate { return immediate }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<[FuelPrice], Never>) in
                let (early, woken) = lock.withLock { () -> ([FuelPrice]?, [CheckedContinuation<Void, Never>]) in
                    if cancelledIDs.contains(id) { return (answer, []) }
                    waiting[id] = continuation
                    return (nil, readyWatchers())
                }
                for watcher in woken { watcher.resume() }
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

    /// Answers every held question, with `replacement` when given (it also becomes the answer). With nothing held it only replaces the
    /// answer: use `setAnswer` for that.
    func release(_ replacement: [FuelPrice]? = nil) {
        let found = lock.withLock { () -> ([CheckedContinuation<[FuelPrice], Never>], [FuelPrice]) in
            if let replacement { answer = replacement }
            defer { waiting = [:] }
            return (Array(waiting.values), answer)
        }
        for continuation in found.0 { continuation.resume(returning: found.1) }
    }

    /// The answer every later question (and every cancelled one) gets; nothing held is answered.
    func setAnswer(_ replacement: [FuelPrice]) {
        lock.withLock { answer = replacement }
    }

    /// Returns once `count` questions are held at the same moment (a stub that `holds`), however long the model takes to ask: no clock,
    /// and a `release()` after it always finds the question it answers. Returns at once if the test is cancelled (its time limit passed).
    /// It counts the questions held NOW, not new ones since the call: after a grade change it means the new question only because the
    /// model cancels the old one synchronously before it asks (`fetchIfNeeded`), which takes the old one out of `held` at once.
    func untilHeld(_ count: Int = 1) async {
        await until { _, held in held >= count }
    }

    /// Returns once `count` questions have been asked in all, held or answered. Returns at once if the test is cancelled.
    func untilAsked(_ count: Int) async {
        await until { asked, _ in asked >= count }
    }

    private func until(_ ready: @escaping @Sendable (_ asked: Int, _ held: Int) -> Bool) async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let now = lock.withLock { () -> Bool in
                    if cancelledWatchers.contains(id) || ready(asked.count, waiting.count) { return true }
                    watchers[id] = Watcher(ready: ready, continuation: continuation)
                    return false
                }
                if now { continuation.resume() }
            }
        } onCancel: {
            let found = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                cancelledWatchers.insert(id)
                return watchers.removeValue(forKey: id)?.continuation
            }
            found?.resume()
        }
    }

    /// With the lock held: takes out every watcher whose state has come, to be resumed once the lock is let go. A question asked or held
    /// is the only change that can make one ready (a cancel or a release only lowers `held`).
    private func readyWatchers() -> [CheckedContinuation<Void, Never>] {
        let ready = watchers.filter { $0.value.ready(asked.count, waiting.count) }
        for id in ready.keys { watchers[id] = nil }
        return ready.values.map(\.continuation)
    }
}
