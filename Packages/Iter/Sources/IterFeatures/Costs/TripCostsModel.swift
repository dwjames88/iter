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
    /// The core's inputs and each leg's price, for TC3c, TC3d and tests.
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

    /// The plan, as B2 builds it in `BuildModel`'s recompute (H7). It always re-reads the store and recomputes, open or closed.
    public func update(_ basis: TripCostBasis) {
        self.basis = basis
        recompute()
    }

    /// Re-reads the store with the plan it has and recomputes now, open or closed: a writer through the seam (TC3c) calls it after each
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
        let vehicle = store.costingVehicle(forTrip: tripID)
        let energy: EnergyUnit = vehicle?.kind == .electric ? .kilowattHours : .gallons
        switch PriceInput.parse(text, unit: energy, locale: locale) {
        case .failure(let error):
            return .invalid(error.message)
        case .success(let milli):
            store.setLastPrice(milli: milli, for: energy)
            if energy == .kilowattHours {
                write(actionName: CostsWords.changeElectricityPrice) { $0.electricityPriceMilli = milli }
            } else {
                // The costing copy's grade, the effective one, never the trip's stored field alone. With no vehicle it is nil.
                let typed = TypedPrice(milli: milli, setAt: now(), grade: vehicle?.fuelGrade)
                write(actionName: CostsWords.changeGasPrice) { $0.gasPrice = typed }
            }
            return .saved
        }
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

    /// nil: the Garage's default. The trip's own grade goes with the old vehicle in the same undo step (lead 03:27Z), so a Premium trip
    /// moved to a diesel truck is costed on diesel.
    public func setVehicle(_ id: UUID?) {
        write(actionName: CostsWords.changeVehicle) { fields in
            fields.vehicleID = id
            fields.fuelGrade = nil
        }
    }

    /// The Economy choice (2.12). With `customText`, the Custom figure is read by `EconomyInput` (1.0 to 200.0, one decimal); a figure it
    /// cannot read changes nothing and returns false.
    @discardableResult
    public func setBasis(_ basis: FuelBasis, customText: String? = nil) -> Bool {
        let tenths = customText.flatMap { EconomyInput.parse($0, locale: locale) }
        guard customText == nil || tenths != nil else { return false }
        write(actionName: CostsWords.changeEconomy) { fields in
            fields.fuelBasis = basis
            if let tenths { fields.customMPG = Double(tenths) / 10 }
        }
        return true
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
        let stopFields = Dictionary(basis.trip.stops.map { ($0.id, store.stopCosts($0.id)) }, uniquingKeysWith: { first, _ in first })
        // A stop's typed price is a pump price, so none is read at a Charge stop. It prices legs only at a stop whose role is the one that
        // refills this trip's vehicle (`RefillKind.of`): a Fuel stop on a trip that is not electric. A skipped stop prices nothing, since
        // he will not buy there; nor does one whose kind has since become another, which no longer holds its stored role (`StopRole.of`).
        // The electric arm (`refill != .fuel ? []`) changes no figure today: the resolver already takes a stop price only for a vehicle
        // that is not electric (`FuelPriceResolver.resolve`, order 1). It is kept as the stated rule, not as dead code to delete, and
        // nothing may rely on it alone: the resolver's own guard stays.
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
        let inputs = TripCostInputs(
            layout: basis.layout, trip: basis.trip, vehicle: vehicle, mpgBasis: mpgBasis, legStates: basis.legStarts.map { state(at: $0) },
            stopPrices: stopPrices, tripPrice: tripPrice, averages: regionalNow.averages, isFetching: regionalNow.isFetching, now: instant,
            pending: basis.pending, nights: stopFields.compactMapValues(\.stayNights), cents: stopFields.compactMapValues(\.stayTotalCents))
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
    /// The costing copy, with the trip's effective grade (A20 H5).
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
                       gasLine: gasLine(prices, opensSummary: true), yourPrice: yourPrice(captioned: false))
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
        let amount = CostsWords.spokenEnergy(tenths: tenths, unit: costs.unit)
        let figures = Set(own.compactMap { costs.legs[$0].priceMilli })
        let spokenCaption: String? = if tenths == nil {
            nil
        } else if let partial {
            CostsWords.joinedSpoken([amount, partial])
        } else if figures.count == 1, let milli = figures.first, let energyUnit = costs.unit {
            CostsWords.atPrice(amount, CostsWords.spokenPrice(milli: milli, unit: energyUnit))
        } else {
            amount
        }
        return CostPairValue(label: CostsWords.fuel, value: money(cents), caption: caption,
                             spoken: CostsWords.pairSpoken(label: CostsWords.fuel, value: spokenCost, caption: spokenCaption))
    }

    /// The counted nights' shares when any is priced, else unknown: a stay with no price is "–", never $0.00.
    var lodgingCents: Int? { inputs.lodging.contains { $0.cents != nil } ? costs.totals.lodgingCents : nil }

    /// Lodging, captioned with the nights that have a stay ("2 nights · 2 unpriced"); no caption with no stay (H11d).
    var lodgingPair: CostPairValue {
        let unpriced = costs.totals.unpricedNights
        let caption = inputs.nightsWithAStay == 0 ? nil : CostsText.lodgingCaption(nights: inputs.nightsWithAStay, unpriced: unpriced)
        let spokenCaption = inputs.nightsWithAStay == 0 ? nil
            : CostsWords.joinedSpoken([CostsText.nights(inputs.nightsWithAStay), unpriced == 0 ? nil : CostsWords.unpriced(unpriced)])
        return CostPairValue(label: CostsWords.lodging, value: money(lodgingCents), caption: caption,
                             spoken: CostsWords.pairSpoken(label: CostsWords.lodging, value: CostsWords.spokenMoney(cents: lodgingCents),
                                                           caption: spokenCaption))
    }

    /// Fuel + Lodging as shown; with no vehicle, Lodging (2.5: "Total = Lodging"), at every level (REVIEW-TC3A S1).
    var totalCents: Int? { vehicle == nil ? lodgingCents : costs.totals.totalCents }

    var totalPair: CostPairValue {
        let caption = drives.contains { $0.isEstimate } ? CostsWords.drivesEstimated : nil
        return CostPairValue(label: CostsWords.total, value: money(totalCents), caption: caption,
                             spoken: CostsWords.pairSpoken(label: CostsWords.total, value: CostsWords.spokenMoney(cents: totalCents),
                                                           caption: caption))
    }

    func pair(_ label: String, cents: Int?) -> CostPairValue {
        CostPairValue(label: label, value: money(cents), caption: nil,
                      spoken: CostsWords.pairSpoken(label: label, value: CostsWords.spokenMoney(cents: cents), caption: nil))
    }

    /// A level's Gas price line from its legs' prices (6.6, R7-2). A line that names one source carries a fuel stop's grade note; the
    /// trip's own price's note is the Your price field's, so it is not said twice (REVIEW-TC3A N1). An electric vehicle has none (2.5:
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
                ? CostsText.lastUsed(milli: isElectric ? lastPrices.electricityMilli : lastPrices.gasMilli, locale: locale) : nil,
            gradeNote: prices.flatMap(\.skippedForGrade).first(where: { $0.origin == .trip }).map { CostsText.skippedText($0, locale: locale) },
            spokenLabel: spoken.label, spokenValue: spoken.value)
    }

    // MARK: Days and drives (2.5, 4.4)

    var days: [DayCostValues] {
        // A Day pane has a gas line only when the trip's priced legs have more than one source (2.5, R7-2).
        let severalSources = FuelPriceResolver.groups(of: prices).count > 1
        return (0..<basis.trip.dayCount).map { index in
            let day = costs.days[index], own = legs(onDay: index)
            return DayCostValues(
                dayIndex: index, distance: distance(day.tenthsOfMiles, day.tenthsOfKilometers),
                fuel: fuelPair(day: index, choosesVehicle: false), lodging: pair(CostsWords.lodging, cents: day.lodgingCents),
                dayTotal: pair(CostsWords.dayTotal, cents: vehicle == nil ? day.lodgingCents : day.totalCents),
                gasLine: severalSources ? gasLine(own.map { prices[$0] }, opensSummary: false) : nil,
                noPlaceToStay: inputs.daysWithoutStay.contains(index), drivesEstimated: own.contains { drives[$0].isEstimate },
                drivingMinutes: basis.driving.perDay.indices.contains(index) ? basis.driving.perDay[index] : nil)
        }
    }

    /// A drive's fuel line (4.4, 6.6), the one the drive row and Go's Fuel module both show: the core's ("2.8 gal · $8.67 at $3.098",
    /// "5.5 gal · no price"), and "5.5 gal · –" while the leg's regional price is being found, since "no price" is for a leg that has none
    /// (REVIEW-TC3D S1). nil with no vehicle or while the drive loads.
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
            let source = finding || FuelPriceResolver.groups(of: day).count > 1
                ? CostsText.sourceText(prices[index].source, now: now, timeZone: timeZone, locale: locale) : nil
            let spoken: String? = if finding, let tenths = leg.energyTenths, let energyUnit = costs.unit {
                CostsWords.joinedSpoken([CostsWords.fuelAmountSpoken(tenths, unit: energyUnit), CostsWords.spokenUnknown, source])
            } else {
                CostsWords.driveFuelSpoken(leg, unit: costs.unit, source: source)
            }
            return DriveFuelValue(toStopID: drives[index].toStopID, fuelLine: line, sourceLine: source,
                                  showsAddPrice: line != nil && leg.fuelCents == nil && !finding, spoken: spoken)
        }
    }

    var threeDistances: [UUID: String] {
        ThreeDistances.make(layout: basis.layout, legs: costs.legs, unit: unit).mapValues { CostsText.threeDistances($0, locale: locale) }
    }

    /// One per day index: the stay whose counted nights include that day's night (`TripCostInputs.stays`: from its first night, for its
    /// nights inside the trip). Of two stays on one night, the later in the trip, the bed reached last. nil: no stay that night.
    var bookedNights: [BookedNight?] {
        (0..<basis.trip.dayCount).map { night in
            basis.trip.stops.last { stop in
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

/// Words only this package puts together (lead 03:34Z: a word one package uses lives in its own file).
extension CostsWords {
    /// DESIGN's separator inside one line: "15.7 gal · 4 of 5 legs priced", "Lodge at Whitefish Lake · WF-2231 · $189.00".
    static func joinedLine(_ parts: [String?]) -> String { parts.compactMap { $0 }.joined(separator: " · ") }
    /// The same parts as VoiceOver reads them: "15.7 gallons, 4 of 5 legs priced".
    static func joinedSpoken(_ parts: [String?]) -> String { parts.compactMap { $0 }.joined(separator: ", ") }
    /// "5.5 gal at $3.098" (2.12 By Leg); spoken, "15.7 gallons at 3.098 dollars a gallon".
    static func atPrice(_ amount: String, _ price: String) -> String { "\(amount) at \(price)" }
    /// "1 · Great Falls → Logan Pass" (2.12 By Leg).
    static func legTitle(_ number: Int, from: String, to: String) -> String { "\(number) · \(from) → \(to)" }
    /// "32 mpg combined", "30.0 mpg custom" (2.12 Vehicle row; H11e): an economy and the basis it is.
    static func economyOnBasis(_ economy: String, _ basis: FuelBasis) -> String { "\(economy) \(basis.word)" }
    /// "30.0 mpg": his Custom figure (`CostsText.customMPG`) with its unit.
    static func customEconomy(_ figure: String) -> String { "\(figure) mpg" }
    /// The formula foot (2.12, word for word; the electric form is ours, H11g, for the READY entry), with the economy it was worked at.
    static func formula(_ economy: String, electric: Bool) -> String {
        "Fuel = each leg's distance \(electric ? "×" : "÷") \(economy) × that leg's price, rounded to the cent per leg; days and the trip add "
            + "the rounded legs; a leg with no price makes its day's and the trip's fuel '–'."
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
