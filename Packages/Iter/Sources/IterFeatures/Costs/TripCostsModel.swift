import Foundation
import Observation
import os
import IterCosts
import IterModel
import IterPlan
import IterSources

/// A trip's costs as every cost view shows them: the Costs bar, each day's figures, the drive rows' fuel lines, Summary, the header's
/// Days and Distance, each stop's three distances, and Go's and Home's lines (DESIGN 2.5, 2.12, 4.4, 6.6, 7.1). Every figure is the cost
/// core's (`TripCostInputs`), put into words by `CostsText` and `CostsWords`: nothing here adds, rounds or divides money.
///
/// It takes the plan from `update(_:)` and his typed fields from `store`; it stores no distance, duration or cost (DESIGN 1.7). While
/// open it watches `store.revision` and asks the regional averages it needs (`TripCostsModel+Fetch.swift`); closed, it runs nothing.
@MainActor @Observable
public final class TripCostsModel {
    public let tripID: UUID

    /// nil before the first `update`, and for a trip with no stops (2.5: "an empty trip: no bar").
    public private(set) var bar: CostsBarValues?
    /// nil before the first `update`.
    public private(set) var header: TripHeaderCostValues?
    /// One per day index, `0..<trip.dayCount`.
    public private(set) var days: [DayCostValues] = []
    /// One per drive, in `TripCostInputs.drives` order.
    public private(set) var driveFuel: [DriveFuelValue] = []
    /// nil before the first `update`. An empty trip has the Vehicle and Price block only: no days, legs, stays or foot (2.12 States).
    public private(set) var summary: SummaryCostValues?
    /// By stop id: "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls" (2.4, 2a).
    public private(set) var threeDistances: [UUID: String] = [:]
    /// The core's inputs and each leg's price, for Trip Settings, Go's modules and tests.
    public private(set) var inputs: TripCostInputs?
    public private(set) var prices: [LegPrice] = []
    /// A leg waits for a regional figure not yet answered (6.6: "Finding the regional price…").
    public private(set) var isFindingRegionalPrice = false
    /// Each night's stay as booked, for Go's Tonight and Home's night line (`TripCostsModel+Go.swift`). Kept here, not read from the store
    /// when asked, so a view that shows one follows this model's recomputes.
    private(set) var bookedNights: [BookedNight?] = []

    @ObservationIgnored let store: any CostsStoring
    /// The window's: every write this model makes is undone there (`CostsStoring`). A host may set it when its window's arrives.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored let regional: RegionalPrices
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let timeZone: TimeZone
    @ObservationIgnored let locale: Locale
    @ObservationIgnored let unit: DistanceUnit
    @ObservationIgnored var basis: TripCostBasis?
    @ObservationIgnored var isOpen = false
    @ObservationIgnored var observing = false
    @ObservationIgnored var seenRevision = -1
    @ObservationIgnored var legStates: [Coordinate: String?] = [:]
    @ObservationIgnored var reportedOutlines = false
    // The regional fetch, TripCostsModel+Fetch.swift.
    @ObservationIgnored var fetched: [RegionalAverage] = []
    @ObservationIgnored var answered: Set<FuelPriceGrade> = []
    @ObservationIgnored var fetchTask: Task<Void, Never>?
    @ObservationIgnored var askedGrade: Vehicle.FuelGrade?

    private static let log = Logger(subsystem: "com.dwjames.iter", category: "costs")

    /// - `timeZone`: the device's; a typed price's date is read in it. `locale` formats every figure; `unit` is the region's distance unit
    ///   with Settings' override applied by the caller. `undoManager`: the window's; nil writes without undo (previews, tests).
    public init(tripID: UUID, store: any CostsStoring, regional: RegionalPrices, now: @escaping @Sendable () -> Date,
                timeZone: TimeZone, locale: Locale, unit: DistanceUnit, undoManager: UndoManager? = nil) {
        self.tripID = tripID
        self.store = store
        self.undoManager = undoManager
        self.regional = regional
        self.now = now
        self.timeZone = timeZone
        self.locale = locale
        self.unit = unit
    }

    isolated deinit {
        fetchTask?.cancel()
    }

    // MARK: Lifecycle

    /// A cost screen came on: watch the store and ask for the regional averages the trip needs (6.6: only while a trip needs them).
    public func open() {
        guard !isOpen else { return }
        isOpen = true
        armObservation()
        recompute()
    }

    /// The screen went: the fetch is cancelled, and an answer that still comes publishes nothing.
    public func close() {
        guard isOpen else { return }
        isOpen = false
        cancelFetch()
    }

    /// The plan, as `BuildModel`'s recompute builds it. It always re-reads the store and recomputes, open or closed.
    public func update(_ basis: TripCostBasis) {
        self.basis = basis
        recompute()
    }

    /// The regional averages' source is switched off (6.6): for Trip Settings' off line, which follows its draft's vehicle, not the saved
    /// trip's (Summary's `regionalOff` is nil for an electric vehicle).
    public var regionalIsOff: Bool {
        if case .off = regional { return true }
        return false
    }

    /// Re-reads the store with the plan it has and recomputes now, open or closed: a writer through the store (Trip Settings, a stop, a stay) calls it after each
    /// write, so every cost on screen changes in the same frame (DESIGN 4.6). Nothing before the first `update`.
    public func refresh() {
        guard basis != nil else { return }
        recompute()
    }

    /// While open, a write by anyone through `store` reaches the figures on the next main-actor turn, once however many writes that turn
    /// made (BuildModel's pattern, `BuildModel.swift:248`). Closed, nothing watches: the writer calls `refresh()`, or `open()` catches up.
    func armObservation() {
        guard isOpen, !observing else { return }
        observing = true
        withObservationTracking {
            _ = store.revision
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.observing = false
                guard self.isOpen else { return }
                if self.store.revision != self.seenRevision { self.recompute() }
                self.armObservation()
            }
        }
    }

    // MARK: Actions

    /// Your price, in the Costs bar and Summary (DESIGN 4.6, 6.6 order 2): a gas price for the trip's effective grade, or an electric
    /// vehicle's price per kWh. A value outside the field's range writes nothing. An emptied field (blank or spaces) clears the price it
    /// edits, exactly as `clearYourPrice()` does.
    public func setYourPrice(_ text: String) -> PriceEntryResult {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            clearYourPrice()
            return .saved
        }
        let edit = yourPriceEdit(text)
        guard edit.result == .saved, let fields = edit.fields, let milli = edit.milli else { return edit.result }
        store.setLastPrice(milli: milli, for: edit.energy)
        write(actionName: Self.yourPriceActionName(edit.energy)) { $0 = fields }
        return .saved
    }

    /// The one reading of Your price's text, and the one builder of "this trip with this price typed in Your price":
    /// what `setYourPrice` writes and what `fuelCents(withYourPrice:)` costs, so the figure Siri says before a write is the figure the
    /// write shows. The unit and the grade are the costing vehicle's (kWh for an electric vehicle; a gas price recorded with the
    /// effective grade). An emptied field clears that price, the fields `clearYourPrice()` writes; a refused text is `.invalid` with no
    /// fields. `fields` nil: nothing to write (emptied with none stored). `milli`: the price to remember as last used.
    func yourPriceEdit(_ text: String) -> (result: PriceEntryResult, fields: TripCostFields?, energy: EnergyUnit, milli: Int?) {
        let vehicle = store.costingVehicle(forTrip: tripID)
        let energy: EnergyUnit = vehicle?.kind == .electric ? .kilowattHours : .gallons
        var fields = store.tripCosts(tripID)
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            if energy == .kilowattHours, fields.electricityPriceMilli != nil {
                fields.electricityPriceMilli = nil
            } else if energy == .gallons, fields.gasPrice != nil {
                fields.gasPrice = nil
            } else {
                return (result: .saved, fields: nil, energy: energy, milli: nil)
            }
            return (result: .saved, fields: fields, energy: energy, milli: nil)
        }
        switch PriceInput.parse(text, unit: energy, locale: locale) {
        case .failure(let error):
            return (result: .invalid(error.message), fields: nil, energy: energy, milli: nil)
        case .success(let milli):
            applyYourPrice(milli, energy, vehicle, to: &fields)
            return (result: .saved, fields: fields, energy: energy, milli: milli)
        }
    }

    /// His price for the trip: a kWh price, or a gas price recorded with the costing copy's grade, the effective one, never the
    /// trip's stored field alone (with no vehicle, none). The one place a typed or remembered price becomes stored fields.
    private func applyYourPrice(_ milli: Int, _ energy: EnergyUnit, _ vehicle: Vehicle?, to fields: inout TripCostFields) {
        if energy == .kilowattHours {
            fields.electricityPriceMilli = milli
        } else {
            fields.gasPrice = TypedPrice(milli: milli, setAt: now(), grade: vehicle?.fuelGrade)
        }
    }

    private static func yourPriceActionName(_ energy: EnergyUnit) -> String {
        energy == .kilowattHours ? CostsWords.changeElectricityPrice : CostsWords.changeGasPrice
    }

    /// "Use $3.098 (last used)" on the Costs bar and in Summary (2.13; per kWh for an electric vehicle): the price he typed last for this
    /// field's unit (`LastPrices.milli(for:)`, the one reader Trip Settings uses too), written as a typed price is, one undo step under
    /// the same name. With none remembered nothing is written and the field says what it takes.
    public func useLastPrice() -> PriceEntryResult {
        let vehicle = store.costingVehicle(forTrip: tripID)
        let energy: EnergyUnit = vehicle?.kind == .electric ? .kilowattHours : .gallons
        guard let milli = store.lastPrices.milli(for: energy) else { return .invalid(CostsText.priceRangeMessage(energy, locale: locale)) }
        writeYourPrice(milli, energy, vehicle)
        return .saved
    }

    /// A remembered price written as a typed one is (`applyYourPrice`), one undo step under the field's name.
    private func writeYourPrice(_ milli: Int, _ energy: EnergyUnit, _ vehicle: Vehicle?) {
        write(actionName: Self.yourPriceActionName(energy)) { applyYourPrice(milli, energy, vehicle, to: &$0) }
    }

    /// Clears the price Your price edits: an electric vehicle's price per kWh, after which its drives take 6.6's order as on any trip with
    /// no typed price; else his gas price, which is Use Averages (6.6: "Use Averages, beside a typed trip price, clears it"). One undo step
    /// that puts the price back; nothing is written when there is none.
    public func clearYourPrice() {
        if store.costingVehicle(forTrip: tripID)?.kind == .electric {
            write(actionName: CostsWords.changeElectricityPrice) { $0.electricityPriceMilli = nil }
        } else {
            write(actionName: CostsWords.useAverages) { $0.gasPrice = nil }
        }
    }

    /// nil: the Garage's default. The trip's own grade goes with the old vehicle in the same undo step, so a Premium trip
    /// moved to a diesel truck is costed on diesel.
    public func setVehicle(_ id: UUID?) {
        write(actionName: CostsWords.changeVehicle) { fields in
            fields.vehicleID = id
            fields.fuelGrade = nil
        }
    }

    /// The Economy choice (2.12). With `customText`, the Custom figure is read by `EconomyInput` (1.0 to 200.0, one decimal). A figure it
    /// cannot read, or Custom with no figure typed or stored, changes nothing and says what the field takes, as Trip Settings does. An
    /// emptied Custom field clears the figure, as an emptied price field clears its price; Custom cannot stand without
    /// one, so a trip on Custom goes back to Combined. With no figure stored nothing is written.
    @discardableResult
    public func setBasis(_ basis: FuelBasis, customText: String? = nil) -> PriceEntryResult {
        if let customText, customText.trimmingCharacters(in: .whitespaces).isEmpty {
            // With no figure stored only Custom has nothing to do; another basis is still chosen.
            guard basis != .custom || store.tripCosts(tripID).customMPG != nil else { return .saved }
            write(actionName: CostsWords.changeEconomy) { fields in
                fields.customMPG = nil
                if basis != .custom { fields.fuelBasis = basis } else if fields.fuelBasis == .custom { fields.fuelBasis = nil }
            }
            return .saved
        }
        let tenths = customText.flatMap { EconomyInput.parse($0, locale: locale) }
        let refused = customText != nil && tenths == nil
        guard !refused, basis != .custom || tenths != nil || store.tripCosts(tripID).customMPG != nil else {
            return .invalid(CostsWords.customMPGRangeMessage(locale: locale))
        }
        write(actionName: CostsWords.changeEconomy) { fields in
            fields.fuelBasis = basis
            if let tenths { fields.customMPG = Double(tenths) / 10 }
        }
        return .saved
    }

    /// One write through the seam, and the figures in the same turn (2.5 acceptance 13).
    func write(actionName: String, _ change: (inout TripCostFields) -> Void) {
        var fields = store.tripCosts(tripID)
        change(&fields)
        store.setTripCosts(fields, for: tripID, actionName: actionName, undoManager: undoManager)
        recompute()
    }

    // MARK: Recompute

    func recompute() {
        seenRevision = store.revision
        let vehicle = store.costingVehicle(forTrip: tripID)
        fetchIfNeeded(for: vehicle)
        guard let basis else { return }
        let instant = now()
        let fields = store.tripCosts(tripID)
        let stopFields = self.stopFields(basis)
        let inputs = costInputs(basis, fields: fields, vehicle: vehicle, stopFields: stopFields, now: instant)
        let frame = TripCostsFrame(basis: basis, fields: fields, stopFields: stopFields, vehicle: vehicle, inputs: inputs,
                                   costs: inputs.summary, drives: TripCostInputs.drives(basis.layout), regional: regional,
                                   lastPrices: store.lastPrices, now: instant, timeZone: timeZone, locale: locale, unit: unit)
        let days = frame.days, bar = frame.bar
        publish(\.inputs, inputs)
        publish(\.prices, inputs.prices)
        publish(\.isFindingRegionalPrice, inputs.prices.contains { $0.source == .pending })
        publish(\.header, frame.header)
        publish(\.bar, basis.trip.stops.isEmpty ? nil : bar)
        publish(\.days, days)
        publish(\.driveFuel, frame.driveFuel)
        publish(\.threeDistances, frame.threeDistances)
        publish(\.summary, frame.summary(days: days, bar: bar))
        publish(\.bookedNights, frame.bookedNights)
    }

    /// Each leg's price as it would be with `fields` (Trip Settings' draft: its vehicle, grade and price), over this trip's plan, its
    /// stops' prices and the averages held now, so the sheet's regional rows and its last-used offer follow the draft
    /// before Done. A grade the model has not been asked for reads `.pending` with live averages (only an open model asks, for the saved
    /// trip's grade). [] before the first `update`. A view reading it follows this model's recomputes (it reads `inputs`).
    public func prices(with fields: TripCostFields) -> [LegPrice] {
        guard inputs != nil, let basis else { return [] }
        // Reads the leg-state cache `recompute` filled; it may fill an entry, which is untracked storage, from inside a view's body.
        return costInputs(basis, fields: fields, vehicle: store.costingVehicle(for: fields), stopFields: stopFields(basis), now: now()).prices
    }

    /// The trip's fuel in cents as it would be with `fields`: the figure the Costs bar's Fuel would then show, nil exactly where it would
    /// show "–" (a leg with no price, a leg whose regional price is still being found, a drive still loading, no vehicle). The same path
    /// as the shown figure and as `prices(with:)`: the same inputs through the core's arithmetic. With the trip's stored fields it is the
    /// bar's Fuel on a model whose last recompute saw the store (an open model, or one refreshed after the last write; a closed model
    /// does not watch the store). Nothing is written, no revision moves and no undo step is registered. nil before the first `update`.
    /// An empty trip (no drive) has no bar to match: 0 with a price in `fields`, nil without. For a typed Your price, ask
    /// `fuelCents(withYourPrice:)`, which builds the fields exactly as `setYourPrice` stores them.
    ///
    /// **Regional averages: ask an open model that has its answer.** A leg priced by a regional average is costed only once the model
    /// has that grade's answer, and only an OPEN model asks for it (6.6: no request while no cost screen shows the trip). On a model
    /// that was never opened, or while `isFindingRegionalPrice` is true, every such leg is unknown, so the trip's fuel is nil (Montana,
    /// priced by the EIA average, gives nil closed and 4,864 open and answered). A caller with no screen (an intent) calls `open()`,
    /// waits (bounded, 10 s on `ContinuousClock`) until `isFindingRegionalPrice` is false, asks, then calls `close()`; a figure still
    /// nil then is the honest answer: say no comparison.
    public func fuelCents(with fields: TripCostFields) -> Int? {
        guard inputs != nil, let basis else { return nil }
        return costInputs(basis, fields: fields, vehicle: store.costingVehicle(for: fields), stopFields: stopFields(basis),
                          now: now()).summary.totals.fuelCents
    }

    /// The trip's fuel in cents as it would be after `setYourPrice(text)`, by the same reading and the same builder (`yourPriceEdit`),
    /// so the figure said before the write is the figure the write shows: the same unit, the same effective grade,
    /// an emptied field clearing the price, a refused text refused with the same message. `fuelCents` is nil where the bar's Fuel would
    /// read "–", and nil when the text is refused. Everything `fuelCents(with:)` says about regional averages holds here: ask an open
    /// model that has its answer. Nothing is written and no last-used price is remembered.
    public func fuelCents(withYourPrice text: String) -> (result: PriceEntryResult, fuelCents: Int?) {
        let edit = yourPriceEdit(text)
        guard edit.result == .saved else { return (result: edit.result, fuelCents: nil) }
        return (result: .saved, fuelCents: fuelCents(with: edit.fields ?? store.tripCosts(tripID)))
    }

    func stopFields(_ basis: TripCostBasis) -> [UUID: StopCostFields] {
        Dictionary(basis.trip.stops.map { ($0.id, store.stopCosts($0.id)) }, uniquingKeysWith: { first, _ in first })
    }

    /// The core's inputs for trip fields over the plan: the costing vehicle given, his typed prices, each stay's nights and total.
    func costInputs(_ basis: TripCostBasis, fields: TripCostFields, vehicle: Vehicle?, stopFields: [UUID: StopCostFields],
                    now instant: Date) -> TripCostInputs {
        // A stop's typed price is a pump price, so none is read at a Charge stop. It prices legs only at a stop whose role is the one that
        // refills this trip's vehicle (`RefillKind.of`): a Fuel stop on a trip that is not electric. A skipped stop prices nothing, since
        // he will not buy there; nor does one whose kind has since become another, which no longer holds its stored role (`StopRole.of`).
        // The electric arm (`refill != .fuel ? []`) changes no figure today: the resolver already takes a stop price only for a vehicle
        // that is not electric (`FuelPriceResolver.resolve`, order 1). It is kept as the stated rule, not as dead code to delete, and
        // nothing may rely on it alone: the resolver's own guard stays. `vehicle` is the costing vehicle these inputs are for (the
        // stored trip's, or a draft's), so a draft's change of vehicle re-decides which stops refill.
        let refill = RefillKind.of(vehicle?.kind)
        let stopPrices = refill != .fuel ? [] : basis.trip.stops.compactMap { stop -> StopPrice? in
            guard let costs = stopFields[stop.id], !costs.isSkipped, StopRole.of(stop.kind, stored: costs.role).refill == refill,
                  let typed = costs.fuelPrice else { return nil }
            return StopPrice(stopID: stop.id, name: basis.stopNames[stop.id] ?? stop.place.name, milli: typed.milli, grade: typed.grade,
                             setAt: typed.setAt)
        }
        // An electricity price has no stored date (DESIGN 1.7) and nothing shows one (an electric trip names no source), so a fixed date
        // keeps equal inputs equal and nothing is republished.
        let tripPrice: (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date)?
        if vehicle?.kind == .electric {
            tripPrice = fields.electricityPriceMilli.map { (milli: $0, grade: nil, setAt: Date.distantPast) }
        } else {
            tripPrice = fields.gasPrice.map { (milli: $0.milli, grade: $0.grade, setAt: $0.setAt) }
        }
        let mpgBasis: FuelSettings.MPGBasis = switch fields.fuelBasis ?? .combined {
        case .combined: .combined
        case .highway: .highway
        case .custom: .custom(fields.customMPG)
        }
        let regionalNow = regionalFigures(for: vehicle)
        return TripCostInputs(
            layout: basis.layout, trip: basis.trip, vehicle: vehicle, mpgBasis: mpgBasis, legStates: basis.legStarts.map { state(at: $0) },
            stopPrices: stopPrices, tripPrice: tripPrice, averages: regionalNow.averages, isFetching: regionalNow.isFetching, now: instant,
            pending: basis.pending, nights: stopFields.compactMapValues(\.stayNights), cents: stopFields.compactMapValues(\.stayTotalCents))
    }

    /// Assigns only when different, so a view reading the property is not invalidated by an equal value.
    func publish<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<TripCostsModel, T>, _ value: T) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }

    /// The state a leg leaves from, for its regional price (6.6), read once per place. The bundled table can fail only as a whole; then
    /// no leg has a state, so none takes a regional price, and the failure is logged once.
    func state(at start: Coordinate?) -> String? {
        guard let start else { return nil }
        if let known = legStates[start] { return known }
        var code: String?
        do {
            code = try StateOutlines.stateCode(latitude: start.latitude, longitude: start.longitude)
        } catch {
            if !reportedOutlines {
                reportedOutlines = true
                Self.log.error("State outlines could not be read: \(String(describing: error), privacy: .public)")
            }
        }
        legStates[start] = .some(code)
        return code
    }
}

/// One recompute: the plan, his fields and the core's figures at one `now`, and the strings made from them. Every string is
/// `CostsText`'s or `CostsWords`'; nothing here works out a figure the core has.
struct TripCostsFrame {
    let basis: TripCostBasis
    let fields: TripCostFields
    /// Each stop's stored fields, as the store gave them this recompute.
    let stopFields: [UUID: StopCostFields]
    /// The costing copy, with the trip's effective grade.
    let vehicle: Vehicle?
    let inputs: TripCostInputs
    let costs: TripCostSummary
    let drives: [TripDriveItem]
    let regional: RegionalPrices
    let lastPrices: LastPrices
    let now: Date
    let timeZone: TimeZone
    let locale: Locale
    let unit: DistanceUnit

    var prices: [LegPrice] { inputs.prices }
    var isElectric: Bool { vehicle?.kind == .electric }

    func money(_ cents: Int?) -> String { CostsText.money(cents: cents, locale: locale) }
    func energy(_ tenths: Int?) -> String { CostsText.energy(tenths: tenths, unit: costs.unit, locale: locale) }
    func distance(_ miles: Int?, _ kilometers: Int?) -> String {
        CostsText.distance(miles: miles, kilometers: kilometers, unit: unit, locale: locale)
    }

    /// The drives made on `day` (`drivenOnDay`, as the core counts them), as indices into `drives`.
    func legs(onDay day: Int) -> [Int] { inputs.legs.indices.filter { inputs.legs[$0].dayIndex == day } }

    func name(_ stopID: UUID) -> String {
        basis.stopNames[stopID] ?? basis.trip.stops.first { $0.id == stopID }?.place.name ?? CostsText.unknown
    }

    var header: TripHeaderCostValues {
        TripHeaderCostValues(days: CostsText.daysValue(days: basis.trip.dayCount, nights: inputs.calendarNights),
                             distance: distance(costs.totals.tenthsOfMiles, costs.totals.tenthsOfKilometers))
    }

    // MARK: The Costs bar (2.5)

    var bar: CostsBarValues {
        CostsBarValues(fuel: fuelPair(day: nil, choosesVehicle: true), lodging: lodgingPair, total: totalPair,
                       gasLine: gasLine(prices, opensSummary: true), yourPrice: vehicle == nil ? nil : yourPrice(captioned: false))
    }

    /// A level's Fuel pair (2.5): the trip's (`day` nil) or a day's. Under the cost, the gallons or kWh, and how many legs are priced when
    /// some are not. With no vehicle "–", and on the Costs bar the Choose Vehicle button as its caption. A figure still loading has none.
    func fuelPair(day: Int?, choosesVehicle: Bool) -> CostPairValue {
        let (cents, tenths, own): (Int?, Int?, [Int]) = if let day {
            (costs.days[day].fuelCents, costs.days[day].energyTenths, legs(onDay: day))
        } else {
            (costs.totals.fuelCents, costs.totals.energyTenths, Array(drives.indices))
        }
        let spokenCost = CostsWords.spokenMoney(cents: cents)
        guard vehicle != nil else {
            return CostPairValue(label: CostsWords.fuel, value: money(cents), caption: choosesVehicle ? CostsWords.chooseVehicle : nil,
                                 captionIsAction: choosesVehicle,
                                 spoken: CostsWords.pairSpoken(label: CostsWords.fuel, value: spokenCost, caption: nil))
        }
        // Counted from this recompute's figures, as `TripCostInputs.legsPriced` counts, without running the arithmetic again.
        let priced = own.filter { costs.legs[$0].fuelCents != nil }.count
        let partial = priced < own.count ? CostsText.legsPriced(priced, of: own.count) : nil
        let caption = tenths.map { CostsWords.joinedLine([energy($0), partial]) }
        // Its caption as shown, in words (9: "Fuel, 48 dollars 64 cents, 15.7 gallons"): the pair names no price; the Gas price line
        // and the drive rows do.
        let spokenCaption = tenths.map {
            CostsWords.joinedSpoken([CostsWords.spokenEnergy(tenths: $0, unit: costs.unit), partial])
        }
        return CostPairValue(label: CostsWords.fuel, value: money(cents), caption: caption,
                             spoken: CostsWords.pairSpoken(label: CostsWords.fuel, value: spokenCost, caption: spokenCaption))
    }

    /// The counted nights' shares when any is priced, else unknown: a stay with no price is "–", never $0.00.
    var lodgingCents: Int? { inputs.lodging.contains { $0.cents != nil } ? costs.totals.lodgingCents : nil }

    /// Lodging, captioned with the nights that have a stay ("2 nights · 2 unpriced"); no caption with no stay.
    var lodgingPair: CostPairValue {
        let unpriced = inputs.unpricedNightsWithAStay
        let caption = inputs.nightsWithAStay == 0 ? nil : CostsText.lodgingCaption(nights: inputs.nightsWithAStay, unpriced: unpriced)
        let spokenCaption = inputs.nightsWithAStay == 0 ? nil
            : CostsWords.joinedSpoken([CostsText.nights(inputs.nightsWithAStay), unpriced == 0 ? nil : CostsWords.unpriced(unpriced)])
        return CostPairValue(label: CostsWords.lodging, value: money(lodgingCents), caption: caption,
                             spoken: CostsWords.pairSpoken(label: CostsWords.lodging, value: CostsWords.spokenMoney(cents: lodgingCents),
                                                           caption: spokenCaption))
    }

    /// Fuel + Lodging as shown; with no vehicle, Lodging (2.5: "Total = Lodging"), at every level.
    var totalCents: Int? { vehicle == nil ? lodgingCents : costs.totals.totalCents }

    /// The Costs bar's Total. With no vehicle it is the Lodging alone and says so, "lodging only", and names no estimate, since
    /// no drive is in it; a dash there (no stay priced) has no caption. With a vehicle, "drives estimated" when a drive is an estimate.
    var totalPair: CostPairValue {
        let caption = vehicle == nil ? lodgingOnly(totalCents) : drives.contains { $0.isEstimate } ? CostsWords.drivesEstimated : nil
        return pair(CostsWords.total, cents: totalCents, caption: caption)
    }

    /// "lodging only" for a Total that is its Lodging (no vehicle) and has a figure; nil for a dash and whenever a vehicle is chosen.
    func lodgingOnly(_ cents: Int?) -> String? {
        vehicle == nil && cents != nil ? CostsWords.lodgingOnly : nil
    }

    func pair(_ label: String, cents: Int?, caption: String? = nil) -> CostPairValue {
        CostPairValue(label: label, value: money(cents), caption: caption,
                      spoken: CostsWords.pairSpoken(label: label, value: CostsWords.spokenMoney(cents: cents), caption: caption))
    }

    /// A level's Gas price line from its legs' prices (6.6, R7-2). A line that names one source carries a fuel stop's grade note; the
    /// trip's own price's note is the Your price field's, so it is not said twice. An electric vehicle has none (2.5:
    /// "Your price" "$0.160" "per kWh" only).
    func gasLine(_ levelPrices: [LegPrice], opensSummary: Bool) -> GasLineValue? {
        guard !isElectric, let line = CostsText.gasPrice(levelPrices, now: now, timeZone: timeZone, locale: locale) else { return nil }
        let sources = FuelPriceResolver.groups(of: levelPrices).count
        let skipped = sources == 1
            ? levelPrices.filter { $0.priceMilli != nil }.flatMap(\.skippedForGrade).first(where: { $0.origin != .trip }) : nil
        return GasLineValue(label: line.label, value: line.value, gradeNote: skipped.map { CostsText.skippedText($0, locale: locale) },
                            opensSummary: opensSummary && sources > 1)
    }

    /// Your price (2.5, 2.12, 4.6): his gas price, or an electric vehicle's price per kWh. "Use $3.098 (last used)" is offered while the
    /// field is empty and no average prices a leg or is being found (2.13); Summary captions a typed gas price with its date.
    func yourPrice(captioned: Bool) -> PriceFieldValue {
        let energyUnit: EnergyUnit = isElectric ? .kilowattHours : .gallons
        let milli = isElectric ? fields.electricityPriceMilli : fields.gasPrice?.milli
        let averaged = prices.contains { if case .regional = $0.source { true } else { false } }
        let finding = prices.contains { $0.source == .pending }
        let typed = captioned && !isElectric ? fields.gasPrice : nil
        let spoken = CostsWords.priceFieldSpoken(milli: milli, unit: energyUnit)
        return PriceFieldValue(
            label: CostsWords.yourPrice, text: milli.map { CostsText.price(milli: $0, locale: locale) }, prompt: CostsWords.addPrompt,
            unit: CostsText.perUnit(energyUnit),
            caption: typed.map { CostsText.entered($0.setAt, now: now, timeZone: timeZone, locale: locale) },
            showsUseAverages: !isElectric && fields.gasPrice != nil,
            suggestion: milli == nil && !averaged && !finding
                ? CostsText.lastUsed(milli: lastPrices.milli(for: energyUnit), locale: locale) : nil,
            gradeNote: prices.flatMap(\.skippedForGrade).first(where: { $0.origin == .trip }).map { CostsText.skippedText($0, locale: locale) },
            spokenLabel: spoken.label, spokenValue: spoken.value,
            focusCaption: isElectric ? nil : CostsWords.replacesRegionalAverage(prices))
    }

    // MARK: Days and drives (2.5, 4.4)

    var days: [DayCostValues] {
        // A Day pane has a gas line only when the trip's priced legs have more than one source (2.5, R7-2).
        let severalSources = FuelPriceResolver.groups(of: prices).count > 1
        return (0..<basis.trip.dayCount).map { index in
            let day = costs.days[index], own = legs(onDay: index)
            let minutes = basis.driving.perDay.indices.contains(index) ? basis.driving.perDay[index] : nil
            return DayCostValues(
                dayIndex: index, distance: distance(day.tenthsOfMiles, day.tenthsOfKilometers),
                distanceSpoken: CostsWords.spokenDistance(tenths: shownTenths(day.tenthsOfMiles, day.tenthsOfKilometers), unit: unit),
                fuel: fuelPair(day: index, choosesVehicle: false), lodging: pair(CostsWords.lodging, cents: day.lodgingCents),
                dayTotal: pair(CostsWords.dayTotal, cents: vehicle == nil ? day.lodgingCents : day.totalCents,
                               caption: lodgingOnly(vehicle == nil ? day.lodgingCents : day.totalCents)),
                gasLine: severalSources ? gasLine(own.map { prices[$0] }, opensSummary: false) : nil,
                noPlaceToStay: inputs.daysWithoutStay.contains(index), drivesEstimated: own.contains { drives[$0].isEstimate },
                drivingMinutes: minutes, driving: CostsText.drivingTotal(minutes: minutes, locale: locale),
                drivingSpoken: CostsWords.spokenDuration(minutes: minutes))
        }
    }

    /// A drive's fuel line (4.4, 6.6), the one the drive row and Go's Fuel module both show: the core's ("2.8 gal · $8.67 at $3.098",
    /// "5.5 gal · no price"), and "5.5 gal · –" while the leg's regional price is being found, since "no price" is for a leg that has none.
    /// nil with no vehicle or while the drive loads.
    func fuelLine(_ index: Int) -> String? {
        let leg = costs.legs[index]
        guard prices[index].source == .pending else { return CostsText.driveFuel(leg, unit: costs.unit, locale: locale) }
        return leg.energyTenths.map { CostsWords.joinedLine([energy($0), CostsText.unknown]) }
    }

    /// Each drive row's fuel lines (4.4): the source only where the sources differ inside the row's day (6.6), and on a leg whose regional
    /// price is still being found, which offers no Add Price and is spoken "no data", as its "–".
    var driveFuel: [DriveFuelValue] {
        drives.indices.map { index in
            let leg = costs.legs[index], line = fuelLine(index)
            let finding = prices[index].source == .pending
            let day = legs(onDay: inputs.legs[index].dayIndex).map { prices[$0] }
            let named = finding || FuelPriceResolver.groups(of: day).count > 1
            let source = named ? CostsText.sourceText(prices[index].source, now: now, timeZone: timeZone, locale: locale) : nil
            let sourceLines = named ? CostsText.sourceParts(prices[index].source, now: now, timeZone: timeZone, locale: locale) : []
            let spoken: String? = if finding, let tenths = leg.energyTenths, let energyUnit = costs.unit {
                CostsWords.joinedSpoken([CostsWords.fuelAmountSpoken(tenths, unit: energyUnit), CostsWords.spokenUnknown, source])
            } else {
                CostsWords.driveFuelSpoken(leg, unit: costs.unit, source: source)
            }
            return DriveFuelValue(toStopID: drives[index].toStopID, fuelLine: line, sourceLine: source, sourceLines: sourceLines,
                                  showsAddPrice: line != nil && leg.fuelCents == nil && !finding, spoken: spoken)
        }
    }

    var threeDistances: [UUID: String] {
        ThreeDistances.make(layout: basis.layout, legs: costs.legs, unit: unit).mapValues { CostsText.threeDistances($0, locale: locale) }
    }

    /// One per day index: the stay whose counted nights include that day's night (`TripCostInputs.stays`: from its first night, for its
    /// nights inside the trip). Of two stays on one night, the later in the trip, the bed reached last. nil: no stay that night.
    var bookedNights: [BookedNight?] {
        // The later stay on a shared night is later in the scheduler's order, never the stored array's (R13-10).
        let byID = Dictionary(basis.trip.stops.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = inputs.stopOrder.compactMap { byID[$0] }
        return (0..<basis.trip.dayCount).map { night in
            ordered.last { stop in
                inputs.stays[stop.id].map { night >= $0.firstNight && night - $0.firstNight < $0.inTrip } ?? false
            }.flatMap { stop in
                inputs.stays[stop.id].map { stay in
                    let typed = stopFields[stop.id] ?? .empty
                    let confirmation = typed.stayConfirmation?.trimmingCharacters(in: .whitespaces)
                    return BookedNight(name: name(stop.id), confirmation: confirmation.flatMap { $0.isEmpty ? nil : $0 },
                                       nights: stay.nights, totalCents: stay.cents == nil ? nil : typed.stayTotalCents)
                }
            }
        }
    }
}

/// A night's stay as he booked it, from one recompute: what Go's Tonight and Home's night line show (`TripCostsModel+Go.swift`).
struct BookedNight: Hashable {
    let name: String
    let confirmation: String?
    /// All its booked nights, as the core counts them (`TripCostInputs.StayNights.nights`).
    let nights: Int
    /// The booking's whole total as typed, when the core counts the stay as priced; else nil.
    let totalCents: Int?
}

/// Words only the trip's cost model puts together: a word used in one place lives beside it.
extension CostsWords {
    /// DESIGN's separator inside one line: "15.7 gal · 4 of 5 legs priced", "Lodge at Whitefish Lake · WF-2231 · $189.00".
    static func joinedLine(_ parts: [String?]) -> String { parts.compactMap { $0 }.joined(separator: " · ") }
    /// The same parts as VoiceOver reads them: "15.7 gallons, 4 of 5 legs priced".
    static func joinedSpoken(_ parts: [String?]) -> String { parts.compactMap { $0 }.joined(separator: ", ") }
    /// "5.5 gal at $3.098" (2.12 By Leg); spoken, "5.5 gallons at 3 dollars 9.8 cents per gallon".
    static func atPrice(_ amount: String, _ price: String) -> String { "\(amount) at \(price)" }
    /// "1 · Great Falls → Logan Pass" (2.12 By Leg).
    static func legTitle(_ number: Int, from: String, to: String) -> String { "\(number) · \(from) → \(to)" }
    /// "32 mpg combined", "30.0 mpg custom" (2.12 Vehicle row): an economy and the basis it is.
    static func economyOnBasis(_ economy: String, _ basis: FuelBasis) -> String { "\(economy) \(basis.word)" }
    /// "30.0 mpg": his Custom figure (`CostsText.customMPG`) with its unit.
    static func customEconomy(_ figure: String) -> String { "\(figure) mpg" }
    /// The formula foot (DESIGN 2.12), with the economy it was worked at. It names both roundings
    /// the arithmetic makes, a tenth of a gallon (or kWh) and then the cent, so following it on a leg gives the leg's figure: 175.0 mi ÷
    /// 32 mpg is 5.5 gal, × $3.098 is $17.04. The electric form is the same shape with kWh.
    static func formula(_ economy: String, electric: Bool) -> String {
        let energy = electric ? "kWh" : "gallons"
        return "Fuel = each leg's \(energy) × that leg's price, rounded to the cent. \(electric ? "kWh" : "Gallons") = the leg's distance "
            + "\(electric ? "×" : "÷") \(economy), rounded to a tenth. Days and the trip add the rounded legs; a leg with no price makes its "
            + "day's and the trip's fuel '–'."
    }
    /// A source row's legs in words (2.12 "legs 1–5", read as words): "legs 1 to 5", "leg 3", "legs 1 to 2, 4".
    static func spokenLegRanges(_ ranges: [ClosedRange<Int>]) -> String {
        let list = ranges.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound) to \($0.upperBound)" }.joined(separator: ", ")
        return "\(ranges.map(\.count).reduce(0, +) == 1 ? "leg" : "legs") \(list)"
    }
    /// A Fuel stop's passed-over price in words, as `CostsText.skippedText` shows it: "3 dollars 19.9 cents per gallon was for Regular".
    static func spokenSkipped(_ skipped: SkippedPrice) -> String {
        "\(spokenPrice(milli: skipped.milli, unit: .gallons)) was for \(CostsText.gradeName(skipped.grade))"
    }
    /// The Lodging caption's unpriced part spoken ("2 unpriced"), as `CostsText.lodgingCaption` shows it.
    static func unpriced(_ count: Int) -> String { "\(count) unpriced" }
    /// "Fuel 5.5 gallons", the opening of a drive row's spoken fuel line, as `driveFuelSpoken` opens it.
    static func fuelAmountSpoken(_ tenths: Int, unit: EnergyUnit) -> String { "\(fuel) \(spokenEnergy(tenths: tenths, unit: unit))" }
}

extension AppContainer {
    /// The trip's cost model on this container's clock; nil with no costs store, which is no cost screen (a live container has none until
    /// its saved store arrives). `regional` is the caller's: the sample's seeded week, or the live provider. The state table is read once
    /// here, off the main actor, so the first recompute does not parse it. `undoManager`: the window's that shows the model; the store is
    /// the container's one.
    public func makeTripCostsModel(tripID: UUID, store: (any CostsStoring)?, regional: RegionalPrices, timeZone: TimeZone = .current,
                                   locale: Locale = .current, undoManager: UndoManager?) -> TripCostsModel? {
        guard let store else { return nil }
        Task.detached(priority: .utility) { _ = try? StateOutlines.stateCode(latitude: 0, longitude: 0) }
        return TripCostsModel(tripID: tripID, store: store, regional: regional, now: now, timeZone: timeZone, locale: locale,
                              unit: DistanceUnit(locale: locale), undoManager: undoManager)
    }
}
