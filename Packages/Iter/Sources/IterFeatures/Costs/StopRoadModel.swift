import Foundation
import Observation
import IterCosts
import IterModel
import IterStore

/// A stop's road section, the part of module 2a this model holds (DESIGN 2.4): Price here on a Fuel stop, the three distances, Kind and Skip this
/// stop. Every edit is written at once (2.8), each one undo step. The window picker, set-up, walk-in, dwell and note are the place card's.
///
/// `values` is worked out when read, from the library, the costs store and the trip's cost model, so a view that reads it follows all
/// three. Each write refreshes the trip's cost model, so every cost it changes moves in the same frame (4.6). Once the stop or its trip is
/// gone (deleted in another window while a field here was being typed), every write does nothing: no record, no revision, no undo step.
@MainActor @Observable
public final class StopRoadModel {
    public let tripID: UUID
    public let stopID: UUID

    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let store: any CostsStoring
    /// The window's undo manager: each edit's step goes on it. Held weakly; a host may set it later. nil: edits register nothing.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored private let costs: TripCostsModel
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let timeZone: TimeZone
    @ObservationIgnored private let locale: Locale

    /// nil when the trip or the stop no longer exists.
    public init?(tripID: UUID, stopID: UUID, library: LibraryStore, store: any CostsStoring, costs: TripCostsModel,
                 now: @escaping @Sendable () -> Date, timeZone: TimeZone, locale: Locale, undoManager: UndoManager? = nil) {
        guard library.containsStop(stopID, inTrip: tripID) else { return nil }
        self.tripID = tripID
        self.stopID = stopID
        self.library = library
        self.store = store
        self.undoManager = undoManager
        self.costs = costs
        self.now = now
        self.timeZone = timeZone
        self.locale = locale
    }

    /// nil once the stop is gone.
    public var values: StopRoadValues? {
        _ = library.revision
        _ = store.revision
        guard let stop = library.trips.value(id: tripID)?.stops.first(where: { $0.id == stopID }) else { return nil }
        let fields = store.stopCosts(stopID)
        // The stored role only while it agrees with the kind the scheduler reads: a kind changed elsewhere is never contradicted.
        let role = StopRole.of(stop.kind, stored: fields.role)
        let vehicle = store.costingVehicle(forTrip: tripID)
        return StopRoadValues(role: role, roles: StopRole.allCases, isSkipped: fields.isSkipped, threeDistances: costs.threeDistances[stopID],
                              priceHere: role == .fuel ? priceHere(fields.fuelPrice, name: stop.place.name) : nil,
                              showsChooseVehicle: role.refill != nil && vehicle == nil,
                              refillNote: Self.refillsNothing(role, for: vehicle) ? CostsText.notARefill : nil)
    }

    /// The role, the kind the scheduler reads, and the dwell as one step named "Change Kind", the house's name for a change of kind
    /// (`StoreActionNames`), whichever of them is written, as the trip builder's Kind menu names it (2.4). The dwell takes the new role's
    /// default when it still equals the old role's, and a Waypoint's is 0 whatever it was, because it is locked there. A stop that
    /// becomes Charge holds no typed price: the store keeps that rule on every write, so the price goes in this same step and one Undo
    /// brings back the role and price.
    public func setRole(_ role: StopRole) {
        guard let current = values?.role, role != current,
              let record = library.trips.trip(id: tripID)?.orderedStops.first(where: { $0.id == stopID }) else { return }
        let resetsDwell = role.isDwellLocked || record.dwellMinutes == Self.storedDwell(current)
        let name = StoreActionNames.english(.setStopKind)
        costsUndoStep(on: undoManager, library: library, named: name) {
            library.trips.setKind(record, to: role.stopKind)
            if resetsDwell { library.trips.setDwell(record, minutes: Self.storedDwell(role)) }
            store.setStopCosts(updated { $0.role = role }, for: stopID, actionName: name, undoManager: undoManager)
        }
        costs.refresh()
    }

    /// Skip this stop: stored and shown here; the schedule does not read it yet. A skipped stop prices no leg. Named "Skip Stop", and
    /// "Unskip Stop" back.
    public func setSkipped(_ skipped: Bool) {
        edit(skipped ? CostsWords.skipStop : CostsWords.unskipStop) { $0.isSkipped = skipped }
    }

    /// Price here, recorded with the grade the trip is costed at, or with none when the trip has no vehicle yet, so the vehicle chosen
    /// later is priced from it whatever its grade. A value outside $0.500 to $20.000 keeps the old one (4.6). An emptied field clears the
    /// price, as its Clear button does (every price field: an empty entry clears). While the field is not shown (the stop is gone, its
    /// role is not Fuel, or the trip is electric) nothing is written or cleared, whatever the text, and the result is `.saved`, so the
    /// field, which is going too, shows no message: no price is ever typed at a Charge stop, and a price kept under another role stays as
    /// it is.
    public func setPriceHere(_ text: String) -> PriceEntryResult {
        guard values?.priceHere != nil else { return .saved }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            clearPriceHere()
            return .saved
        }
        switch PriceInput.parse(text, unit: .gallons, locale: locale) {
        case .failure(let error): return .invalid(error.message)
        case .success(let milli):
            let typed = TypedPrice(milli: milli, setAt: now(), grade: gasGrade)
            edit(CostsWords.changePriceHere) { $0.fuelPrice = typed }
            return .saved
        }
    }

    /// The field's Clear. Nothing while the field is not shown, so a price kept under another role is never cleared from here.
    public func clearPriceHere() {
        guard values?.priceHere != nil else { return }
        edit(CostsWords.changePriceHere) { $0.fuelPrice = nil }
    }

    // MARK: Parts

    /// The stop is still in its trip, and the trip in the library.
    private var isHere: Bool { library.containsStop(stopID, inTrip: tripID) }

    /// One edit as one named step, only while the stop is here.
    private func edit(_ actionName: String, _ change: (inout StopCostFields) -> Void) {
        guard isHere else { return }
        store.editStopCosts(stopID, actionName, undoing: undoManager, refreshing: costs, change)
    }

    private func updated(_ change: (inout StopCostFields) -> Void) -> StopCostFields {
        var fields = store.stopCosts(stopID)
        change(&fields)
        return fields
    }

    /// Price here is offered at a Fuel stop of any trip that is not electric, with no vehicle yet too (per gallon, no grade): the one
    /// rule the road section and Go's Fuel module both read (`TripCostsModel.fuel(forDriveAt:priceHere:)`).
    public static func offersPriceHere(for vehicle: Vehicle?) -> Bool { RefillKind.of(vehicle?.kind) == .fuel }

    /// The grade the trip is costed at, where Price here is offered; nil with no vehicle, whose grade is unknown, and for an electric
    /// vehicle, whose costs never take a pump price.
    private var gasGrade: Vehicle.FuelGrade? {
        let vehicle = store.costingVehicle(forTrip: tripID)
        return Self.offersPriceHere(for: vehicle) ? vehicle?.fuelGrade : nil
    }

    /// A Fuel or Charge stop that does not refill the trip's vehicle: Fuel on an electric trip, Charge on one that takes fuel. Only with a
    /// vehicle: with none, the row offers Choose Vehicle instead.
    private static func refillsNothing(_ role: StopRole, for vehicle: Vehicle?) -> Bool {
        guard let refill = role.refill, let vehicle else { return false }
        return refill != RefillKind.of(vehicle.kind)
    }

    /// At a Fuel stop of a trip that is not electric (2.4), labelled with the grade, "Regular, per gallon"; with no vehicle yet, "Price
    /// here, per gallon" with no grade, beside Choose Vehicle (`showsChooseVehicle`), its caption "Prices every leg from here to your next
    /// priced fuel stop" even once typed, since nothing is priced without a vehicle. An electric vehicle's costs never take a pump price.
    private func priceHere(_ typed: TypedPrice?, name: String) -> PriceFieldValue? {
        guard Self.offersPriceHere(for: store.costingVehicle(forTrip: tripID)) else { return nil }
        let grade = gasGrade
        let legs = costs.prices.filter {
            if case .fuelStop(let id, _, _) = $0.source { return id == stopID }
            return false
        }.count
        let caption = typed.map {
            CostsWords.priceHereCaptionTyped(entered: CostsText.entered($0.setAt, now: now(), timeZone: timeZone, locale: locale), legs: legs)
        }
        let spoken = CostsWords.priceFieldSpoken(milli: typed?.milli, unit: .gallons)
        // The grade is the label and the unit follows the field: "Regular [$3.199] per gallon", DESIGN's "Regular, per gallon".
        return PriceFieldValue(
            label: grade.map { CostsText.gradeName($0) } ?? CostsWords.priceHere,
            text: typed.map { CostsText.price(milli: $0.milli, locale: locale) },
            prompt: CostsWords.addPrompt,
            unit: CostsText.perUnit(.gallons),
            caption: grade == nil ? CostsWords.priceHereCaptionEmpty : (caption ?? CostsWords.priceHereCaptionEmpty),
            showsUseAverages: false,
            suggestion: nil,
            gradeNote: grade.flatMap { gradeNote(typed, $0, name) },
            spokenLabel: spoken.label,
            spokenValue: spoken.value)
    }

    /// "$3.199 was for Regular": typed for another grade than the trip's, so the resolver passes it over, and with no reach-back the legs
    /// after it take the next price in 6.6's order. Read from the stored grade, so a last stop that prices no leg says it too.
    private func gradeNote(_ typed: TypedPrice?, _ grade: Vehicle.FuelGrade, _ name: String) -> String? {
        guard let typed, let typedFor = typed.grade, typedFor != grade else { return nil }
        return CostsText.skippedText(SkippedPrice(origin: .fuelStop(stopID: stopID, name: name), milli: typed.milli, grade: typedFor),
                                     locale: locale)
    }

    /// A role's default dwell as a stop stores it. Photo's "by its window" and Lodging's "overnight" (2.4) are a dwell of 0, which the
    /// scheduler reads as through the window and as overnight (`Scheduler`'s `departAt`).
    private static func storedDwell(_ role: StopRole) -> Int { role.defaultDwellMinutes ?? 0 }
}

@MainActor extension CostsStoring {
    /// One edit of a stop's cost fields as one undo step named `actionName`, on the window's undo manager, then the trip's costs at once.
    /// An edit that changes nothing writes nothing and leaves no empty step. The caller has checked that the stop is still there.
    func editStopCosts(_ stopID: UUID, _ actionName: String, undoing manager: UndoManager?, refreshing costs: TripCostsModel,
                       _ change: (inout StopCostFields) -> Void) {
        var fields = stopCosts(stopID)
        change(&fields)
        guard fields != stopCosts(stopID) else { return }
        costsUndoStep(on: manager) { setStopCosts(fields, for: stopID, actionName: actionName, undoManager: manager) }
        costs.refresh()
    }
}

extension LibraryStore {
    /// The stop is in the trip, and the trip in the library: what a stop's cost module stands on.
    func containsStop(_ stopID: UUID, inTrip tripID: UUID) -> Bool {
        trips.value(id: tripID)?.stops.contains { $0.id == stopID } == true
    }
}

extension AppContainer {
    /// A stop's road section over this container's library; nil when the trip or the stop is gone.
    /// `undoManager`: the window's (`@Environment(\.undoManager)`). Each edit's step goes on it, a Kind change's library writes included,
    /// whichever manager the library holds.
    public func makeStopRoadModel(tripID: UUID, stopID: UUID, store: any CostsStoring, costs: TripCostsModel,
                                  undoManager: UndoManager?) -> StopRoadModel? {
        StopRoadModel(tripID: tripID, stopID: stopID, library: library, store: store, costs: costs, now: now, timeZone: .autoupdatingCurrent,
                      locale: .autoupdatingCurrent, undoManager: undoManager)
    }
}
