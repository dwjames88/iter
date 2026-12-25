import Foundation
import Observation
import IterCosts
import IterModel
import IterStore

/// Trip Settings (DESIGN 2.13), the one place for a trip's settings: a draft copied from the library and the costs store when the sheet
/// opens. Every change stays in the draft; `cancel()` drops it and `done()` writes it all at once, to both stores, as one undo step named
/// "Trip Settings" (2.8: inside a modal sheet an edit takes effect on the confirming action, and Cancel changes nothing). Done writes only
/// what he changed in this sheet, so a price typed or a rename made in another window while it was open stays, and the sheet shows it:
/// every row he has not changed reads the trip as it is now.
///
/// `values` is worked out when read, from the draft, the Garage and the trip's cost model, so a view that reads it follows all three.
@MainActor @Observable
public final class TripSettingsModel {
    /// The Driving limit stepper (2.13): half hours from 1 h to 16 h, then "No limit".
    public static let drivingLimits: [DrivingLimit] = stride(from: 60, through: 960, by: 30).map { DrivingLimit.minutes($0) } + [.noLimit]

    public let tripID: UUID
    /// His changes: each field that differs from `opened` is one he made here.
    private var edits: Draft
    /// The trip as stored when he last changed something (or when the sheet opened), which `done()` compares with.
    @ObservationIgnored private var opened: Draft
    /// The trip as Done would leave it: as stored now, with his changes laid on. Every row shows it and every setter edits it, so a
    /// change of his is always made over what he sees.
    private var draft: Draft {
        get { laidOn(Self.saved(tripID, library, store)) }
        set {
            if let current = Self.saved(tripID, library, store)?.draft { opened = current }
            edits = newValue
        }
    }

    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let store: any CostsStoring
    /// The window's undo manager: Done's step goes on it. Held weakly; a host may set it later. nil: Done writes and registers nothing.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored private let costs: TripCostsModel
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let timeZone: TimeZone
    @ObservationIgnored private let locale: Locale

    private static let defaultLatestArrival = LocalTime(hour: 22, minute: 0)

    /// nil when the trip no longer exists.
    public init?(tripID: UUID, library: LibraryStore, store: any CostsStoring, costs: TripCostsModel, now: @escaping @Sendable () -> Date,
                 timeZone: TimeZone, locale: Locale, undoManager: UndoManager? = nil) {
        guard let saved = Self.saved(tripID, library, store)?.draft else { return nil }
        self.tripID = tripID
        edits = saved
        opened = saved
        self.library = library
        self.store = store
        self.undoManager = undoManager
        self.costs = costs
        self.now = now
        self.timeZone = timeZone
        self.locale = locale
    }

    // MARK: What the sheet shows

    public var values: TripSettingsValues {
        _ = library.revision
        _ = store.revision
        // One look at the trip as stored builds every row, so the rows drawn together always agree, whatever another window writes.
        let stored = Self.saved(tripID, library, store), draft = laidOn(stored)
        let vehicle = store.costingVehicle(for: draft.fields), grades = fuelGrades(vehicle)
        let isElectric = vehicle?.kind == .electric, days = draft.fields.daySettings(dayCount: draft.dayCount)
        let basis = draft.fields.fuelBasis ?? .combined
        // The draft's legs as the cost model would price them: the regional rows and the last-used offer follow the
        // draft's vehicle, grade and price before Done.
        let draftPrices = costs.prices(with: draft.fields)
        return TripSettingsValues(
            name: draft.name,
            canFinish: Self.canFinish(draft.name),
            startDay: draft.startDay,
            dayCount: draft.dayCount,
            stopsMovedWarning: stopsMovedWarning(stored?.trip, dayCount: draft.dayCount),
            startPlaceText: draft.startPlaceID.flatMap { library.places.value(id: $0)?.name } ?? CostsWords.noStartPlace,
            startPlaces: startPlaces(stored?.trip, chosen: draft.startPlaceID),
            startPlaceID: draft.startPlaceID,
            folders: [TripSettingsValues.Folder(id: nil, name: CostsWords.noFolder)]
                + library.folders.values(kind: .trips).map { TripSettingsValues.Folder(id: $0.id, name: $0.name) },
            folderID: draft.folderID,
            dayStart: days.start ?? TripCostFields.defaultDayStart,
            overrides: days.startOverrides,
            overridesSummary: CostsWords.overridesSummary(dayIndexes: Array(days.startOverrides.keys)),
            latestArrivalOn: days.latestArrival != nil,
            latestArrival: days.latestArrival ?? Self.defaultLatestArrival,
            drivingLimit: DrivingLimit(stored: draft.fields.drivingLimitMinutes),
            transferTimingDefault: draft.fields.transferTimingDefault ?? .morning,
            vehicleText: vehicle?.name ?? CostsWords.chooseVehicle,
            vehicleRows: chooserRows,
            vehicleID: vehicle?.id,
            basis: basis,
            economy: EconomyOption.options(for: vehicle, selected: basis, locale: locale),
            customEconomy: .customEconomy(mpg: draft.fields.customMPG, locale: locale),
            phevNote: vehicle?.kind == .plugInHybrid ? CostsWords.costedOnGasOnly : nil,
            fuelGrade: grades.isEmpty ? nil : vehicle?.fuelGrade,
            fuelGrades: grades,
            // An electric vehicle's kWh price is Your price. A plug-in hybrid is costed on gas: it has no Electricity price row while no
            // cost reads one, and its stored kWh price stays stored and unread.
            yourPrice: isElectric ? electricityField(draft) : gasPriceField(draft, vehicle, draftPrices),
            regionalRows: isElectric ? [] : regionalRows(draftPrices),
            nightlyBudget: nightlyBudgetField(draft),
            unitsText: DistanceUnit(locale: locale) == .miles ? CostsWords.miles : CostsWords.kilometers,
            timeFormatText: Self.isTwelveHour(locale) ? CostsWords.twelveHour : CostsWords.twentyFourHour,
            timeZonesNote: CostsWords.timeZonesNote,
            avoidTolls: draft.fields.avoidTolls,
            avoidHighways: draft.fields.avoidHighways,
            fuelRange: vehicle.map { FuelRangeRowValue.row(reservePercent: draft.fields.fuelReservePercent, vehicle: $0, mpgBasis: draft.fields.mpgBasis,
                                                           locale: locale) })
    }

    // MARK: Trip

    public func setName(_ name: String) { draft.name = name }

    public func setStartDay(_ day: LocalDay) { draft.startDay = day }

    /// 1 to 60 days (2.13); any other count is refused and the draft keeps its own.
    public func setDayCount(_ count: Int) {
        guard (1...60).contains(count) else { return }
        draft.dayCount = count
    }

    /// A place in the library, or nil for none (the first stop): one of `values.startPlaces`, or a place the host has just made from
    /// Current Location or Search…, which then joins the choices.
    public func setStartPlace(_ placeID: UUID?) {
        if let placeID, library.places.value(id: placeID) == nil { return }
        draft.startPlaceID = placeID
    }

    /// A trip folder, or nil for none.
    public func setFolder(_ folderID: UUID?) {
        if let folderID, library.folders.value(id: folderID)?.kind != .trips { return }
        draft.folderID = folderID
    }

    // MARK: Each day

    /// The time already shown (8:00 AM with none stored) changes nothing.
    public func setDayStart(_ time: LocalTime) {
        guard time != TripCostFields.timeOfDay(draft.fields.dayStartMinutes) ?? TripCostFields.defaultDayStart else { return }
        draft.fields.dayStartMinutes = time.minutesSinceMidnight
    }

    /// A day's own start, or nil for "Trip default". Only the draft's days take one.
    public func setDayStart(onDay day: Int, to time: LocalTime?) {
        guard (0..<draft.dayCount).contains(day) else { return }
        draft.fields.dayStartOverrides[day] = time?.minutesSinceMidnight
    }

    /// On: 10:00 PM until a time is chosen (2.13); off: no latest arrival.
    public func setLatestArrivalOn(_ on: Bool) {
        guard on != (TripCostFields.timeOfDay(draft.fields.latestArrivalMinutes) != nil) else { return }
        draft.fields.latestArrivalMinutes = on ? Self.defaultLatestArrival.minutesSinceMidnight : nil
    }

    /// A time of day, so never after 11:59 PM (R9-8).
    public func setLatestArrival(_ time: LocalTime) { draft.fields.latestArrivalMinutes = time.minutesSinceMidnight }

    /// One of `drivingLimits`; anything else is refused. Written only through `DrivingLimit`.
    public func setDrivingLimit(_ limit: DrivingLimit) {
        guard Self.drivingLimits.contains(limit), limit != DrivingLimit(stored: draft.fields.drivingLimitMinutes) else { return }
        draft.fields.drivingLimitMinutes = limit.stored
    }

    /// Morning Of is stored as nil, the default. Stored and shown only: the schedule does not read it yet.
    public func setTransferTimingDefault(_ timing: TransferTiming) {
        draft.fields.transferTimingDefault = timing == .morning ? nil : timing
    }

    // MARK: Vehicle and fuel

    /// A vehicle in the Garage (the chooser's tap); any other id is refused, and the vehicle the draft is already costed on changes
    /// nothing (with none stored, the trip keeps following the Garage's default). Another vehicle clears the trip's own grade, so the trip
    /// takes the new vehicle's, in the same step at Done: a Premium trip moved to a diesel truck is never costed on Premium.
    /// The vehicle the sheet opened on, chosen back, brings back its own grade and stored choice, so nothing reads as changed.
    public func setVehicle(_ vehicleID: UUID) {
        guard vehicleID != vehicle?.id, store.vehicles.contains(where: { $0.vehicle.id == vehicleID }) else { return }
        let back = vehicleID == store.costingVehicle(for: opened.fields)?.id
        draft.fields.vehicleID = back ? opened.fields.vehicleID : vehicleID
        draft.fields.fuelGrade = back ? opened.fields.fuelGrade : nil
    }

    /// Custom is taken only once it has a figure: the field beside the choices sets one and chooses Custom (`setCustomMPG`), so the trip
    /// is never costed at an unknown economy. Chosen with none, it says so in the Custom field's words.
    @discardableResult
    public func setBasis(_ basis: FuelBasis) -> PriceEntryResult {
        guard basis != .custom || draft.fields.customMPG != nil else { return .invalid(CostsWords.customMPGRangeMessage(locale: locale)) }
        if basis != (draft.fields.fuelBasis ?? .combined) { draft.fields.fuelBasis = basis }
        return .saved
    }

    /// The Custom field: 1.0 to 200.0 mpg, one decimal (`EconomyInput`); it chooses Custom. Anything else keeps the old figure and says
    /// why, in the field's row.
    /// Emptied, it clears the figure; a trip costed on Custom then goes back to Combined, the default, since Custom with no figure would
    /// cost it at an unknown economy (every field: an empty entry clears).
    public func setCustomMPG(_ text: String) -> PriceEntryResult {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            draft.fields.customMPG = nil
            if draft.fields.fuelBasis == .custom { draft.fields.fuelBasis = nil }
            return .saved
        }
        guard let tenths = EconomyInput.parse(text, locale: locale) else { return .invalid(CostsWords.customMPGRangeMessage(locale: locale)) }
        draft.fields.customMPG = Double(tenths) / 10
        draft.fields.fuelBasis = .custom
        return .saved
    }

    /// The trip's own grade, never the Garage's, and only one the row offers (`fuelGrades`). The vehicle's own grade is stored as
    /// nil, so the trip follows the vehicle again.
    public func setFuelGrade(_ grade: Vehicle.FuelGrade) {
        guard let vehicle, fuelGrades(vehicle).contains(grade) else { return }
        draft.fields.fuelGrade = grade == garageGrade(vehicle.id) ? nil : grade
    }

    /// Your price. For gas, recorded with the grade the trip is costed at, $0.500 to $20.000 a gallon; for an electric vehicle, the trip's
    /// price per kWh, $0.010 to $2.000. A value outside keeps the old one (4.6). An emptied field clears the price, as Use
    /// Averages does. The price the trip has now, typed again for the same grade, keeps its date, so nothing reads as changed.
    public func setYourPrice(_ text: String) -> PriceEntryResult {
        if isElectric { return setElectricityPrice(text) }
        guard !Self.isEmptied(text) else {
            clearYourPrice()
            return .saved
        }
        return enter(text, .gallons) { milli in
            let first = store.tripCosts(tripID).gasPrice.flatMap { $0.milli == milli && $0.grade == gasGrade ? $0 : nil }
            draft.fields.gasPrice = first ?? TypedPrice(milli: milli, setAt: now(), grade: gasGrade)
        }
    }

    /// Clears the price the Your price field shows: Use Averages for gas, so each leg takes 6.6's order again; an electric trip's kWh price.
    public func clearYourPrice() {
        if isElectric { draft.fields.electricityPriceMilli = nil } else { draft.fields.gasPrice = nil }
    }

    /// The Your price field's suggestion ("Use $3.098 (last used)"): the price he typed last, a gallon's, or a kWh's for an electric vehicle.
    /// Decided when tapped, on the trip as it is then, not on what was drawn: once the field offers no last price (another window has
    /// typed one, or an average now prices the legs), the tap does nothing.
    public func useLastPrice() {
        guard values.yourPrice.suggestion != nil else { return }
        if isElectric { return useLastElectricityPrice() }
        guard let milli = store.lastPrices.milli(for: .gallons) else { return }
        draft.fields.gasPrice = TypedPrice(milli: milli, setAt: now(), grade: gasGrade)
    }

    /// An electric vehicle's Your price, through `setYourPrice`: $0.010 to $2.000 a kWh; a value outside keeps the old one; an emptied
    /// field clears it (the trip then has no kWh price, and its Fuel reads "–").
    private func setElectricityPrice(_ text: String) -> PriceEntryResult {
        guard !Self.isEmptied(text) else {
            draft.fields.electricityPriceMilli = nil
            return .saved
        }
        return enter(text, .kilowattHours) { draft.fields.electricityPriceMilli = $0 }
    }

    /// An electric vehicle's Your price suggestion, "Use $0.160 (last used)", through `useLastPrice`.
    private func useLastElectricityPrice() {
        guard let milli = store.lastPrices.milli(for: .kilowattHours) else { return }
        draft.fields.electricityPriceMilli = milli
    }

    /// The Fuel range check (2.13, 6.7): on at 15% (`FuelRangeRowValue.firstReserve`), off with no reserve. The state already shown changes
    /// nothing; a stored figure outside 0 to 50 shows off (`FuelRangeCheck.reserve(stored:)`) and stays stored until this writes.
    public func setFuelRangeCheck(_ on: Bool) {
        guard on != (FuelRangeCheck.reserve(stored: draft.fields.fuelReservePercent) != nil) else { return }
        draft.fields.fuelReservePercent = on ? FuelRangeRowValue.firstReserve : nil
    }

    /// A press of the Reserve stepper while the check is on: to the nearest step above or below the reserve as stored (17% → 20% or 15%);
    /// nothing past an end.
    public func stepFuelReserve(up: Bool) {
        guard let percent = FuelRangeCheck.reserve(stored: draft.fields.fuelReservePercent),
              let next = FuelRangeRowValue.step(from: percent, up: up) else { return }
        draft.fields.fuelReservePercent = next
    }

    // MARK: Route (R12-1)

    /// Stored and shown only: no route is planned with them yet, so the page shows them only where its host says the routing uses them.
    public func setAvoidTolls(_ on: Bool) { draft.fields.avoidTolls = on }

    public func setAvoidHighways(_ on: Bool) { draft.fields.avoidHighways = on }

    // MARK: Lodging

    /// Empty clears the budget; $0.00 is no budget too (`CostsText.overBudget` reads 0 as none). Text `MoneyInput` refuses keeps the old
    /// budget and says why.
    public func setNightlyBudget(_ text: String) -> PriceEntryResult {
        let typed = text.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else {
            draft.fields.nightlyBudgetCents = nil
            return .saved
        }
        guard let cents = MoneyInput.parse(typed, locale: locale) else { return .invalid(CostsWords.moneyRangeMessage(locale: locale)) }
        draft.fields.nightlyBudgetCents = cents > 0 ? cents : nil
        return .saved
    }

    // MARK: Cancel and Done

    /// He changed something here since the sheet opened (or since the last Done or Cancel): Cancel then asks before it drops anything,
    /// and the sheet holds against a swipe. A change made in another window is not his.
    public var hasChanges: Bool { edits != opened }

    /// Drops every change: the draft is what is saved again.
    public func cancel() {
        guard let saved = Self.saved(tripID, library, store)?.draft else { return }
        edits = saved
        opened = saved
    }

    /// Writes every change at once (2.13 acceptance): the library's (name, dates, start place, folder) and the costs store's, as one undo
    /// step named "Trip Settings", and the trip's costs follow in the same frame (4.6). Only what he changed in this sheet is written, each
    /// field over the trip as it now is, so a change made elsewhere while the sheet was open is kept. A typed price is also remembered as
    /// the next trip's suggestion, which is not an edit and not undone. Nothing happens while the name is empty, or once the trip is gone.
    public func done() {
        guard Self.canFinish(draft.name), let record = library.trips.trip(id: tripID), let saved = Self.saved(tripID, library, store)?.draft
        else { return }
        var edited = edits
        edited.name = edits.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // A day this sheet removed takes its own start with it; one removed elsewhere is not this sheet's to tidy.
        if edited.dayCount != opened.dayCount {
            edited.fields.dayStartOverrides = edited.fields.dayStartOverrides.filter { $0.key < edited.dayCount }
        }
        var written = Self.merged(edited, opened: opened, over: saved)
        // Day starts are written for the trip's own days only, so a start for a day the trip no longer has (one removed here, or by
        // another window) is never written back.
        if written.fields.dayStartOverrides != saved.fields.dayStartOverrides {
            written.fields.dayStartOverrides = written.fields.dayStartOverrides.filter { (0..<written.dayCount).contains($0.key) }
        }
        // A folder or a start place deleted in another window while the sheet was open is not written: the trip keeps its own.
        let folder = written.folderID.flatMap { library.folders.folder(id: $0) }
        let refiles = written.folderID != saved.folderID && (written.folderID == nil || folder != nil)
        let restarts = written.startPlaceID != saved.startPlaceID
            && (written.startPlaceID == nil || written.startPlaceID.flatMap { library.places.value(id: $0) } != nil)
        if written.name != saved.name || written.startDay != saved.startDay || written.dayCount != saved.dayCount
            || restarts || refiles || written.fields != saved.fields {
            costsUndoStep(on: undoManager, library: library, named: CostsWords.tripSettings) {
                if written.name != saved.name { library.trips.rename(record, to: written.name) }
                if written.startDay != saved.startDay || written.dayCount != saved.dayCount {
                    library.trips.setDates(record, startDay: written.startDay, dayCount: written.dayCount)
                }
                if restarts { library.trips.setStartPlace(record, to: written.startPlaceID) }
                if refiles { library.folders.moveTrips([record], to: folder, index: nil) }
                if written.fields != saved.fields {
                    store.setTripCosts(written.fields, for: tripID, actionName: CostsWords.tripSettings, undoManager: undoManager)
                }
            }
        }
        if let price = edited.fields.gasPrice, price != opened.fields.gasPrice { store.setLastPrice(milli: price.milli, for: .gallons) }
        if let milli = edited.fields.electricityPriceMilli, milli != opened.fields.electricityPriceMilli {
            store.setLastPrice(milli: milli, for: .kilowattHours)
        }
        // The sheet now stands on the trip as written.
        if let now = Self.saved(tripID, library, store)?.draft {
            edits = now
            opened = now
        }
        costs.refresh()
    }

    // MARK: Parts

    /// The draft: the library's part of the sheet and the trip's cost fields.
    private struct Draft: Equatable {
        var name: String
        var startDay: LocalDay
        var dayCount: Int
        var startPlaceID: UUID?
        var folderID: UUID?
        var fields: TripCostFields
    }

    /// The trip as stored now, in one look: the library's trip and its costs, as the draft holds them; nil once the trip is gone. The
    /// sheet's rows are built from one such look each time they are drawn (`values`).
    private static func saved(_ tripID: UUID, _ library: LibraryStore, _ store: any CostsStoring) -> (trip: Trip, draft: Draft)? {
        library.trips.value(id: tripID).map {
            ($0, Draft(name: $0.name, startDay: $0.startDay, dayCount: $0.dayCount, startPlaceID: $0.startPlaceID, folderID: $0.folderID,
                       fields: store.tripCosts(tripID)))
        }
    }

    /// The trip as Done would leave it over `stored`: as stored, with his changes laid on; his own draft once the trip is gone.
    private func laidOn(_ stored: (trip: Trip, draft: Draft)?) -> Draft {
        stored.map { Self.merged(edits, opened: opened, over: $0.draft) } ?? edits
    }

    /// The trip as Done leaves it: each field he changed in this sheet (`edited` against `opened`), and every other field as it is now
    /// (`saved`), changed elsewhere or not. A day's own start is a field of its own, one row per day (2.13): the days this sheet set,
    /// changed or removed are written, and every other day keeps what the store holds now, another window's start included. No other
    /// field is a collection: `gasPrice` is one price, typed as a whole.
    private static func merged(_ edited: Draft, opened: Draft, over saved: Draft) -> Draft {
        var result = saved
        func take<Value: Equatable>(_ key: WritableKeyPath<Draft, Value>) {
            if edited[keyPath: key] != opened[keyPath: key] { result[keyPath: key] = edited[keyPath: key] }
        }
        take(\.name)
        take(\.startDay)
        take(\.dayCount)
        take(\.startPlaceID)
        take(\.folderID)
        take(\.fields.vehicleID)
        take(\.fields.fuelBasis)
        take(\.fields.customMPG)
        take(\.fields.fuelGrade)
        take(\.fields.gasPrice)
        take(\.fields.electricityPriceMilli)
        take(\.fields.dayStartMinutes)
        let days = Set(edited.fields.dayStartOverrides.keys).union(opened.fields.dayStartOverrides.keys)
        for day in days where edited.fields.dayStartOverrides[day] != opened.fields.dayStartOverrides[day] {
            result.fields.dayStartOverrides[day] = edited.fields.dayStartOverrides[day]
        }
        take(\.fields.drivingLimitMinutes)
        take(\.fields.latestArrivalMinutes)
        take(\.fields.transferTimingDefault)
        take(\.fields.nightlyBudgetCents)
        take(\.fields.fuelReservePercent)
        take(\.fields.avoidTolls)
        take(\.fields.avoidHighways)
        // A vehicle chosen here brings its own grade (2.13: changing the vehicle clears the trip's own grade), even over a grade another
        // window set while the sheet was open.
        if edited.fields.vehicleID != opened.fields.vehicleID { result.fields.fuelGrade = edited.fields.fuelGrade }
        // Custom is never written without a figure, even when this sheet chose Custom while another window cleared the figure: the
        // basis the emptied field's rule gives, Combined.
        if result.fields.fuelBasis == .custom, result.fields.customMPG == nil { result.fields.fuelBasis = nil }
        return result
    }

    /// Done is enabled for a name of 1 to 120 characters, spaces aside (2.13).
    private static func canFinish(_ name: String) -> Bool {
        (1...120).contains(name.trimmingCharacters(in: .whitespacesAndNewlines).count)
    }

    /// The Start place row's choices (2.13): none, then the trip builder's candidates in its order (`BuildModel.startPlaceCandidates(trip:
    /// saved:)`), then the current start place when it is none of them (a place the host just made, from Current Location or
    /// Search…, which are the host's).
    private func startPlaces(_ trip: Trip?, chosen: UUID?) -> [TripSettingsValues.Folder] {
        var places = BuildModel.startPlaceCandidates(trip: trip, saved: library.places.savedValues())
        if let id = chosen, !places.contains(where: { $0.id == id }), let current = library.places.value(id: id) {
            places.append(current)
        }
        return [TripSettingsValues.Folder(id: nil, name: CostsWords.noStartPlace)]
            + places.map { TripSettingsValues.Folder(id: $0.id, name: $0.name) }
    }

    /// The vehicle chooser's rows, the Garage's one builder of them (`GarageModel.chooserRows`, the Garage's rows with no default mark),
    /// which the chooser opened from Summary and the Costs bar shows too.
    private var chooserRows: [GarageRowValue] { GarageModel.chooserRows(store.vehicles, locale: locale) }

    /// A field emptied, spaces aside: a price cleared, not a figure refused.
    private static func isEmptied(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The vehicle the draft is costed on, with its effective grade: the store's one rule over the draft's fields, which are not saved yet.
    private var vehicle: Vehicle? { store.costingVehicle(for: draft.fields) }

    private var isElectric: Bool { vehicle?.kind == .electric }

    /// The grade a gas price typed now is recorded with; nil with no vehicle, and for an electric one, which has no gas price.
    private var gasGrade: Vehicle.FuelGrade? { Self.gasGrade(vehicle) }

    private static func gasGrade(_ vehicle: Vehicle?) -> Vehicle.FuelGrade? { vehicle?.kind == .electric ? nil : vehicle?.fuelGrade }

    /// The grade the Garage gives a vehicle, which the costing copy replaces with the effective grade.
    private func garageGrade(_ vehicleID: UUID) -> Vehicle.FuelGrade? {
        store.vehicles.first { $0.vehicle.id == vehicleID }?.vehicle.fuelGrade
    }

    /// The grades the row offers, the vehicle kind's (`Vehicle.Kind.fuelGrades`) and the Garage's own grade for it when that kind's list
    /// lacks it, so the selection is always one of them; [] hides the row (an electric vehicle, or none).
    private func fuelGrades(_ vehicle: Vehicle?) -> [Vehicle.FuelGrade] {
        guard let vehicle, !vehicle.kind.fuelGrades.isEmpty else { return [] }
        let own = garageGrade(vehicle.id)
        return Vehicle.FuelGrade.allCases.filter { vehicle.kind.fuelGrades.contains($0) || $0 == own }
    }

    /// A typed price: `write` takes it in thousandths; a value `PriceInput` refuses writes nothing and returns its message.
    private func enter(_ text: String, _ unit: EnergyUnit, write: (Int) -> Void) -> PriceEntryResult {
        switch PriceInput.parse(text, unit: unit, locale: locale) {
        case .failure(let error): return .invalid(error.message)
        case .success(let milli):
            write(milli)
            return .saved
        }
    }

    /// Change Dates' rule: the stored trip's stops past the new last day.
    private func stopsMovedWarning(_ trip: Trip?, dayCount: Int) -> String? {
        let moved = trip?.stops.filter { $0.dayIndex >= dayCount }.count ?? 0
        return moved > 0 ? CostsWords.stopsMoved(moved, toDay: dayCount) : nil
    }

    private func gasPriceField(_ draft: Draft, _ vehicle: Vehicle?, _ draftPrices: [LegPrice]) -> PriceFieldValue {
        let typed = draft.fields.gasPrice
        // "Offered when no average is available" (2.13): no leg of the draft is priced by a regional average, nor waiting for one.
        let averaged = draftPrices.contains {
            if case .regional = $0.source { return true }
            return $0.source == .pending
        }
        let spoken = CostsWords.priceFieldSpoken(milli: typed?.milli, unit: .gallons)
        return PriceFieldValue(
            label: CostsWords.yourPrice,
            text: typed.map { CostsText.price(milli: $0.milli, locale: locale) },
            prompt: CostsWords.addPrompt,
            unit: CostsText.perUnit(.gallons),
            caption: typed.map { CostsText.entered($0.setAt, now: now(), timeZone: timeZone, locale: locale) },
            showsUseAverages: typed != nil,
            suggestion: typed == nil && !averaged ? CostsText.lastUsed(milli: store.lastPrices.milli(for: .gallons), locale: locale) : nil,
            gradeNote: gradeNote(typed, Self.gasGrade(vehicle)),
            spokenLabel: spoken.label,
            spokenValue: spoken.value,
            focusCaption: CostsWords.replacesRegionalAverage(draftPrices))
    }

    /// "Your $3.098 was for Regular": the draft's price was typed for another grade than the draft's, so the resolver will pass it over
    /// (its rule: a typed grade that is set and differs, `FuelPriceResolver.resolve`). Worked on the draft, which no resolver has seen yet.
    private func gradeNote(_ price: TypedPrice?, _ grade: Vehicle.FuelGrade?) -> String? {
        guard let price, let typedFor = price.grade, let grade, typedFor != grade else { return nil }
        return CostsText.skippedText(SkippedPrice(origin: .trip, milli: price.milli, grade: typedFor), locale: locale)
    }

    /// The Nightly budget field (2.13): no unit beside it (the row says "Nightly"), and nothing typed with no budget. Spoken with the unit
    /// its own sentence uses: "200 dollars a night", empty "none entered, a night".
    private func nightlyBudgetField(_ draft: Draft) -> PriceFieldValue {
        let cents = draft.fields.nightlyBudgetCents
        return PriceFieldValue(
            label: CostsWords.nightlyBudgetRow,
            text: cents.map { CostsText.money(cents: $0, locale: locale) },
            prompt: CostsWords.addPrompt,
            unit: "",
            caption: nil,
            showsUseAverages: false,
            suggestion: nil,
            gradeNote: nil,
            spokenLabel: CostsWords.nightlyBudgetRow,
            spokenValue: CostsWords.nightlyBudgetSpoken(cents: cents))
    }

    /// An electric vehicle's Your price, per kWh (2.13). No average exists for it, so its suggestion shows whenever it is empty; it
    /// records no date and no grade.
    private func electricityField(_ draft: Draft) -> PriceFieldValue {
        let milli = draft.fields.electricityPriceMilli
        let spoken = CostsWords.priceFieldSpoken(milli: milli, unit: .kilowattHours)
        return PriceFieldValue(
            label: CostsWords.yourPrice,
            text: milli.map { CostsText.price(milli: $0, locale: locale) },
            prompt: CostsWords.addPrompt,
            unit: CostsText.perUnit(.kilowattHours),
            caption: nil,
            showsUseAverages: false,
            suggestion: milli == nil ? CostsText.lastUsed(milli: store.lastPrices.milli(for: .kilowattHours), locale: locale) : nil,
            gradeNote: nil,
            spokenLabel: spoken.label,
            spokenValue: spoken.value)
    }

    /// Each EIA area and week the draft's legs use, as the trip's cost model would resolve them, or the off line (2.13). While the
    /// average is being found, the row says so in the Costs bar's words, "Finding the regional price…" (6.6), and names no week yet.
    private func regionalRows(_ draftPrices: [LegPrice]) -> [String] {
        guard !costs.regionalIsOff else { return [CostsWords.regionalOffSettings] }
        if draftPrices.contains(where: { $0.source == .pending }) {
            return CostsText.sourceParts(.pending, now: now(), timeZone: timeZone, locale: locale)
        }
        return FuelPriceResolver.groups(of: draftPrices).compactMap { group in
            guard case .regional = group.source else { return nil }
            return CostsText.sourceText(group.source, now: now(), timeZone: timeZone, locale: locale)
        }
    }

    /// The locale's clock, as IterUI reads it (`ScoreChipMetrics`).
    private static func isTwelveHour(_ locale: Locale) -> Bool {
        switch locale.hourCycle {
        case .zeroToEleven, .oneToTwelve: true
        default: false
        }
    }
}

/// One user action as one undo step named `name` on the window's manager, over the library's writes and the costs store's. The library
/// registers on its own `undoManager`, which may be another window's or none, so for the step it is given this manager and gets its own
/// back after; a step that wrote to the library does the same again in each of its Undos and Redos (its edges), so the library puts its
/// half back into this step, in this window, every time, and the step keeps its name. Grouped here only when the manager does not group
/// by event itself, as `LibraryModel` does. With no manager, the body runs and nothing is registered, the library's writes included.
@MainActor func costsUndoStep(on manager: UndoManager?, library: LibraryStore? = nil, named name: String? = nil, _ body: () -> Void) {
    let held = library?.undoManager
    library?.undoManager = manager
    defer { library?.undoManager = held }
    guard let manager else { return body() }
    let groups = !manager.groupsByEvent
    if groups { manager.beginUndoGrouping() }
    defer { if groups { manager.endUndoGrouping() } }
    let edge = CostsStepEdge(library: library)
    if library != nil { costsStepEdge(name, edge, opens: false, on: manager) }
    let revision = library?.revision
    body()
    edge.wroteLibrary = library != nil && library?.revision != revision
    if edge.wroteLibrary { costsStepEdge(name, edge, opens: true, on: manager) } else if let name { manager.setActionName(name) }
}

/// A step's two edges, shared by its Undo and every Redo after it.
@MainActor private final class CostsStepEdge {
    weak var library: LibraryStore?
    weak var held: UndoManager?
    var wroteLibrary = false
    init(library: LibraryStore?) { self.library = library }
}

/// The first and last action of a step that wrote to the library. In its Undo or Redo, the edge that runs first (`opens`) gives the
/// library the manager running it, so the library puts its half back into this step and not onto another window's; the edge that runs
/// last gives the library its own manager back and names the step. Each registers itself again the other way round, because the next
/// pass runs them in reverse. A step that wrote nothing to the library registers no live edge, so an Undo that changes nothing
/// registers nothing. The handler holds the edge itself: an undo manager does not keep its target alive.
@MainActor private func costsStepEdge(_ name: String?, _ edge: CostsStepEdge, opens: Bool, on manager: UndoManager) {
    manager.registerUndo(withTarget: edge) { [weak manager] _ in
        guard edge.wroteLibrary, let manager else { return }
        if opens {
            edge.held = edge.library?.undoManager
            edge.library?.undoManager = manager
        } else {
            edge.library?.undoManager = edge.held
        }
        costsStepEdge(name, edge, opens: !opens, on: manager)
    }
    if let name { manager.setActionName(name) }
}

/// A host presents Trip Settings with `.sheet(item:)`: it makes the model when the sheet is asked for and holds it in `@State`, never in
/// the sheet's content closure, where every redraw would make a new, empty draft.
extension TripSettingsModel: Identifiable {}

extension AppContainer {
    /// Trip Settings over this container's library, made each time the sheet opens; nil when the trip is gone.
    /// `undoManager`: the window's (`@Environment(\.undoManager)`). Done's one step goes on it, the library's writes included,
    /// whichever manager the library holds.
    public func makeTripSettingsModel(tripID: UUID, store: any CostsStoring, costs: TripCostsModel,
                                      undoManager: UndoManager?) -> TripSettingsModel? {
        TripSettingsModel(tripID: tripID, library: library, store: store, costs: costs, now: now, timeZone: .autoupdatingCurrent,
                          locale: .autoupdatingCurrent, undoManager: undoManager)
    }
}
