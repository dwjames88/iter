import Foundation
import Observation
import OSLog
import IterCosts

/// The vehicle sheet's form (DESIGN 2.14). Each figure is taken only as it will be shown: whole mpg (6.1), kWh per 100 mi and the tank to
/// one decimal, whole miles of range, each within its bounds. Anything else, one decimal too many included, blocks Save and the field says
/// why; nothing typed is rounded or clamped. "EPA 32" and Reset compare with the catalogue's row of the vehicle's year and `epaID`, which is
/// looked up, never stored (R11-1): a revised rating shows the stored figure with Reset offered, and never changes it silently.
@MainActor @Observable
public final class VehicleFormModel {
    public enum Field: CaseIterable, Hashable, Sendable {
        case city, highway, combined, kWhPer100Miles, rangeMiles, tankGallons
    }

    public var name: String
    /// A new kind brings a grade it can be costed at (`Vehicle.Kind.fuelGrades`): Diesel sets Diesel, Electric sets Electricity, and a
    /// gasoline kind keeps a gasoline grade or takes Regular. The figures are kept whatever the kind, so a plug-in hybrid's electric
    /// figures come back with it; each is saved only where the kind uses it.
    public var kind: Vehicle.Kind {
        get { chosenKind }
        set {
            if !newValue.fuelGrades.contains(fuelGrade) { fuelGrade = newValue.fuelGrades.first ?? .electricity }
            chosenKind = newValue
        }
    }
    public var fuelGrade: Vehicle.FuelGrade
    public var city: String
    public var highway: String
    public var combined: String
    public var kWhPer100Miles: String
    public var rangeMiles: String
    public var tankGallons: String
    /// The Default vehicle switch as it shows; bind the toggle to it, disabled while `isDefaultLocked`. On while it is locked (the default
    /// cannot be switched off: another vehicle is made the default instead), and a write then is no change; else on only if he has switched
    /// it on. So it follows the Garage, whichever window changes it, until he switches it. Save writes the default only if he did.
    public var isDefault: Bool {
        get { isDefaultLocked || chosenDefault == true }
        set { if !isDefaultLocked { chosenDefault = newValue ? true : nil } }
    }

    private var chosenKind: Vehicle.Kind
    /// True while he has switched it on; nil when he has not, or has switched it off again.
    private var chosenDefault: Bool? = nil
    /// The figures of the EPA row of `epaID`, as a vehicle (so an electric one has no MPGe); nil for one entered by hand or not found.
    private var epa: Vehicle?
    /// What the form showed when it opened, or at its last Save: `hasChanges` compares with it.
    private var opening: Draft
    /// The vehicle the form held then (nil if it could not be saved as it opened): Save writes only the fields that differ from it.
    @ObservationIgnored private var opened: Vehicle?

    /// Everything the form lets him change, as typed.
    private struct Draft: Equatable {
        var name: String
        var kind: Vehicle.Kind
        var fuelGrade: Vehicle.FuelGrade
        var figures: [String]
        var chosenDefault: Bool?
    }

    @ObservationIgnored let store: any CostsStoring
    /// The window's: Add and Save are undone there. A host may set it when its window's arrives.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored let catalog: EPACatalog?
    @ObservationIgnored let locale: Locale
    /// What the saved vehicle keeps of the one it started from: its id, year, make, model, trim and `epaID`.
    @ObservationIgnored let base: Vehicle

    /// `editing` a Garage vehicle, or a new one `from` a catalogue row (the picker's Next), or a new one entered by hand. `catalog` finds
    /// the row of an edited vehicle's `epaID` in `open()`.
    public init(store: any CostsStoring, catalog: EPACatalog?, editing: Vehicle? = nil, from entry: EPAEntry? = nil, locale: Locale = .current,
                undoManager: UndoManager? = nil) {
        let picked = entry?.vehicle()
        let start = editing ?? picked ?? Vehicle(name: "", kind: .gas)
        self.store = store
        self.undoManager = undoManager
        self.catalog = catalog
        self.locale = locale
        base = start
        epa = picked
        let figures = [Self.text(start.cityMPG, .city, locale), Self.text(start.highwayMPG, .highway, locale),
                       Self.text(start.combinedMPG, .combined, locale), Self.text(start.kWhPer100Miles, .kWhPer100Miles, locale),
                       Self.text(start.rangeMiles.map { Double($0) }, .rangeMiles, locale), Self.text(start.tankGallons, .tankGallons, locale)]
        name = start.name
        chosenKind = start.kind
        fuelGrade = start.fuelGrade
        city = figures[0]
        highway = figures[1]
        combined = figures[2]
        kWhPer100Miles = figures[3]
        rangeMiles = figures[4]
        tankGallons = figures[5]
        opening = Draft(name: start.name, kind: start.kind, fuelGrade: start.fuelGrade, figures: figures, chosenDefault: nil)
        opened = vehicle
    }

    /// The id Save writes under: the edited vehicle's, or the new one's, fixed when the form is made (for the host after a Save).
    public var vehicleID: UUID { base.id }

    /// Something differs from what the form opened on (the picked row, the stored vehicle, or an empty form): a field as typed, the kind,
    /// the grade or the Default switch. Leaving with it asks "Discard Changes?". False again when the change is put back, and after Save.
    public var hasChanges: Bool { draft != opening }

    /// Finds the catalogue's row of an edited vehicle by its year and `epaID` alone, on the catalogue's actor, for "EPA 32" and Reset. A
    /// vehicle entered by hand has none. A row no longer in the catalogue, or a catalogue that cannot be read, leaves the figures as they
    /// are with no hint, and is logged.
    public func open() async {
        guard epa == nil, let catalog, let id = base.epaID, let year = base.year else { return }
        do {
            if let found = try await catalog.entry(year: year, epaID: id) {
                epa = found.vehicle()
            } else {
                garageLog.notice("EPA row \(id, privacy: .public) is not in the \(year, privacy: .public) catalogue")
            }
        } catch {
            garageLog.error("EPA catalogue could not be read for the vehicle form: \(String(describing: error), privacy: .public)")
        }
    }

    /// The vehicle is in the Garage: the confirm word is Save, the undo name "Edit Vehicle". It becomes true with the first Save. If
    /// another window deletes the vehicle, the form reads as adding it again: Add, and a Save adds it back with what the form holds,
    /// under "Add Vehicle".
    public var isEditing: Bool { stored != nil }

    /// Delete Vehicle at the foot of the form: a saved vehicle's form only, never the Add form (2.14).
    public var canDelete: Bool { isEditing }

    /// Deletes the vehicle at once, as one undo step named "Delete Vehicle" in the window's stack; its Undo brings the vehicle back in
    /// its place, the default again if it was. The host closes the form.
    public func delete() {
        store.deleteVehicle(id: base.id, actionName: CostsWords.deleteVehicle, undoManager: undoManager)
    }

    /// It is the default whatever the toggle says: the Garage's first vehicle, or the default (the store always keeps one). Disable the
    /// toggle.
    public var isDefaultLocked: Bool {
        _ = store.revision
        return store.vehicles.isEmpty || stored?.isDefault == true
    }

    /// The sheet's title, adding or editing: "Vehicle" (2.8, frame 18).
    public var title: String { CostsWords.Garage.sheetTitle }

    /// The footer under the "Fuel economy" section while its figures have an EPA row to differ from (frame 18); nil for a vehicle entered
    /// by hand, or before `open()` has found its row.
    public var economyFooter: String? { epa == nil ? nil : CostsWords.Garage.fromEPA }

    /// "Add", or "Save" when editing (2.14, 2.8).
    public var confirmTitle: String { isEditing ? CostsWords.Garage.save : CostsWords.Garage.add }

    /// The Fuel grade row's choices: the kind's (`Vehicle.Kind.fuelGrades`), and, while the kind is the one it was stored with, the
    /// vehicle's own grade where that is outside them, so a stored vehicle opens on a choice it offers and saves unchanged. None for
    /// Electric, whose row is hidden.
    public var gradeOptions: [Vehicle.FuelGrade] {
        guard kind != .electric else { return [] }
        let own = base.fuelGrade
        return kind.fuelGrades + (kind == base.kind && !kind.fuelGrades.contains(own) ? [own] : [])
    }

    /// Whether the form shows the field (2.14): mpg for every kind but Electric; kWh per 100 mi and range for Electric, and for a plug-in
    /// hybrid as information when it holds a figure the field takes (an EPA one); the tank always.
    public func shows(_ field: Field) -> Bool {
        switch field {
        case .city, .highway, .combined: kind != .electric
        case .kWhPer100Miles, .rangeMiles: kind == .electric || kind == .plugInHybrid && units(field) != nil
        case .tankGallons: true
        }
    }

    /// "Costed on gas only." under the figures for a plug-in hybrid, picked or entered by hand (2.12, 2.13); nil for every other kind. The
    /// same name and sentence as Trip Settings' `phevNote`.
    public var phevNote: String? { kind == .plugInHybrid ? CostsWords.costedOnGasOnly : nil }

    /// A plug-in hybrid's kWh per 100 mi and range are read-only: it is costed on gas (`phevNote`).
    public func isEditable(_ field: Field) -> Bool {
        kind != .plugInHybrid || (field != .kWhPer100Miles && field != .rangeMiles)
    }

    /// Why the field cannot be saved, under it ("Enter mpg from 1 to 200"); nil when it is hidden, empty, or holds a figure it takes.
    public func message(for field: Field) -> String? {
        guard shows(field), !self[keyPath: Self.path(field)].trimmingCharacters(in: .whitespaces).isEmpty, units(field) == nil else { return nil }
        return Self.message(field, locale)
    }

    /// The field read by VoiceOver after its label (9): the figure as typed and its unit in words, "28 miles per gallon", "13.2 gallons";
    /// empty, the one empty-field sentence, "none entered, miles per gallon" (`CostsWords.noneEntered(_:)`).
    public func spokenValue(for field: Field) -> String {
        let typed = self[keyPath: Self.path(field)].trimmingCharacters(in: .whitespaces)
        return typed.isEmpty ? CostsWords.noneEntered(field.spokenUnit) : "\(typed) \(field.spokenUnit)"
    }

    /// "EPA 32" under an editable figure that differs from the catalogue's, a figure it cannot save included; nil where the catalogue has
    /// none for the field (the tank, a vehicle entered by hand, an electric vehicle's mpg), or the field is hidden or read-only.
    public func epaHint(for field: Field) -> String? {
        guard shows(field), isEditable(field), let reference = epaFigure(field), units(field) != Self.units(of: reference, field) else { return nil }
        return CostsWords.Garage.epaFigure(Self.text(reference, field, locale))
    }

    /// Puts the catalogue's figure back in the field.
    public func reset(_ field: Field) {
        guard isEditable(field), let reference = epaFigure(field) else { return }
        self[keyPath: Self.path(field)] = Self.text(reference, field, locale)
    }

    /// A name, and Combined (or kWh per 100 mi for an electric vehicle), are enough (2.14); no shown field may hold what it cannot save,
    /// and the grade must be one the row offers.
    public var canSave: Bool { vehicle != nil }

    /// Writes his changes through the store ("Add Vehicle", or "Edit Vehicle"); false, with nothing written, while it cannot be saved.
    /// Only the fields he changed since the form opened (or since its last Save) are written, onto the vehicle as it stands, by the
    /// undo's own merge (its redo), so a Save in one window keeps what another changed meanwhile; with none standing, the form's vehicle
    /// is added. The default is written only if he switched it on. A Save that changes nothing writes nothing: no empty undo step.
    @discardableResult
    public func save() -> Bool {
        guard let drafted = vehicle else { return false }
        let standing = stored?.vehicle
        let changes = CostsRecordWrite(before: opened ?? base, after: drafted, fields: CostsUndoFields.vehicle)
        let merged = standing.map { changes.reversed.undone(onto: $0) }
        store.saveVehicle(merged ?? drafted, makeDefault: chosenDefault == true,
                          actionName: standing == nil ? CostsWords.addVehicle : CostsWords.editVehicle, undoManager: undoManager)
        opened = drafted
        chosenDefault = nil
        opening = draft
        return true
    }

    private var draft: Draft {
        Draft(name: name, kind: kind, fuelGrade: fuelGrade, figures: Field.allCases.map { self[keyPath: Self.path($0)] },
              chosenDefault: chosenDefault)
    }

    /// The vehicle Save writes; nil while it cannot be saved. A figure the kind does not use is not saved (an electric vehicle has no mpg).
    var vehicle: Vehicle? {
        let named = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !named.isEmpty, kind == .electric || gradeOptions.contains(fuelGrade), Field.allCases.allSatisfy({ message(for: $0) == nil }),
              figure(kind == .electric ? .kWhPer100Miles : .combined) != nil else { return nil }
        var car = base
        car.name = named
        car.kind = kind
        car.fuelGrade = fuelGrade
        car.cityMPG = figure(.city)
        car.highwayMPG = figure(.highway)
        car.combinedMPG = figure(.combined)
        car.kWhPer100Miles = figure(.kWhPer100Miles)
        car.rangeMiles = shows(.rangeMiles) ? units(.rangeMiles) : nil
        car.tankGallons = figure(.tankGallons)
        return car
    }

    private var stored: GarageVehicle? {
        _ = store.revision
        return store.vehicles.first { $0.vehicle.id == base.id }
    }

    /// The field's figure as saved, nil when hidden, empty or refused.
    private func figure(_ field: Field) -> Double? {
        guard shows(field), let taken = units(field) else { return nil }
        return field.places == 0 ? Double(taken) : Double(taken) / 10
    }

    /// The field's text in its units (tenths where it takes a decimal), nil unless it is a figure the field takes.
    private func units(_ field: Field) -> Int? {
        typedNumber(self[keyPath: Self.path(field)], places: field.places, locale: locale).flatMap { field.bounds.contains($0) ? $0 : nil }
    }

    private func epaFigure(_ field: Field) -> Double? {
        switch field {
        case .city: epa?.cityMPG
        case .highway: epa?.highwayMPG
        case .combined: epa?.combinedMPG
        case .kWhPer100Miles: epa?.kWhPer100Miles
        case .rangeMiles: epa?.rangeMiles.map { Double($0) }
        case .tankGallons: nil
        }
    }

    private static func path(_ field: Field) -> ReferenceWritableKeyPath<VehicleFormModel, String> {
        switch field {
        case .city: \.city
        case .highway: \.highway
        case .combined: \.combined
        case .kWhPer100Miles: \.kWhPer100Miles
        case .rangeMiles: \.rangeMiles
        case .tankGallons: \.tankGallons
        }
    }

    /// A stored figure as its field shows it, in the locale's digits and decimal mark, which `typedNumber` reads back: the field's decimals,
    /// or more when the figure has more, so nothing is rounded on its way into the form (it is refused there, and he sees why).
    private nonisolated static func text(_ figure: Double?, _ field: Field, _ locale: Locale) -> String {
        guard let figure, figure.isFinite else { return "" }
        return figure.formatted(.number.precision(.fractionLength(field.places...6)).grouping(.never).locale(locale))
    }

    private nonisolated static func units(of figure: Double, _ field: Field) -> Int {
        Int(exactly: (figure * (field.places == 0 ? 1 : 10)).rounded()) ?? -1
    }

    /// The field's sentence, its bounds written in: "Enter mpg from 1 to 200", "Enter kWh/100 mi from 1.0 to 200.0", "Enter a range from 1
    /// to 1,000 mi", "Enter a tank size from 1.0 to 200.0 gal". The same for a figure out of bounds, unreadable, or with a decimal too
    /// many, as `PriceInputError` does for a price.
    private nonisolated static func message(_ field: Field, _ locale: Locale) -> String {
        func shown(_ units: Int) -> String {
            (Decimal(units) / pow(10, field.places)).formatted(.number.precision(.fractionLength(field.places)).locale(locale))
        }
        return CostsWords.Garage.refusal(field, from: shown(field.bounds.lowerBound), to: shown(field.bounds.upperBound))
    }
}

extension VehicleFormModel.Field {
    /// The row's label (2.14): "City", "Highway", "Combined", "kWh per 100 mi", "Range", "Tank".
    public var title: String {
        switch self {
        case .city: CostsWords.Garage.city
        case .highway: FuelBasis.highway.title
        case .combined: FuelBasis.combined.title
        case .kWhPer100Miles: CostsWords.Garage.kWhPer100Miles
        case .rangeMiles: CostsWords.Garage.range
        case .tankGallons: CostsWords.Garage.tank
        }
    }

    /// After the figure: "mpg", "mi", "gal"; nil for kWh per 100 mi, whose label carries its unit.
    public var unit: String? {
        switch self {
        case .city, .highway, .combined: CostsWords.Garage.mpg
        case .kWhPer100Miles: nil
        case .rangeMiles: CostsWords.Garage.miles
        case .tankGallons: CostsWords.Garage.gallons
        }
    }

    /// The unit in words, as the field is spoken: "miles per gallon", "kilowatt hours per 100 miles", "miles", "gallons".
    public var spokenUnit: String {
        switch self {
        case .city, .highway, .combined: CostsWords.Garage.spokenMilesPerGallon
        case .kWhPer100Miles: CostsWords.Garage.spokenKWhPer100Miles
        case .rangeMiles: CostsWords.Garage.spokenMiles
        case .tankGallons: CostsWords.Garage.spokenGallons
        }
    }

    /// The empty field's prompt: "Optional" for the tank (2.14), else nil.
    public var prompt: String? { self == .tankGallons ? CostsWords.Garage.optional : nil }

    /// The decimals the field takes, which are the ones shown (6.1: economy in whole mpg, kWh per 100 mi to one decimal; gallons to one):
    /// on iOS a number pad for 0, a decimal pad for 1.
    public var places: Int { self == .kWhPer100Miles || self == .tankGallons ? 1 : 0 }

    /// In the field's units: mpg 1 to 200 (the web planner's form; 2.13's Custom range); kWh per 100 mi 1.0 to
    /// 200.0 (the EPA's run from 23.1 to 121); range 1 to 1,000 mi (the EPA's reach 520); a tank 1.0 to 200.0 gal. The cost core costs any
    /// economy above 0 and up to 10,000 (`TripCosts.swift`, `positiveHundredths`), so every figure the form takes is costed.
    var bounds: ClosedRange<Int> {
        switch self {
        case .city, .highway, .combined: 1...200
        case .kWhPer100Miles, .tankGallons: 10...2_000
        case .rangeMiles: 1...1_000
        }
    }
}

extension AppContainer {
    /// The form for a vehicle in the window's cost store, with "EPA 32" from the bundled catalogue; nil without a store or without that
    /// vehicle. (A new vehicle's form comes from the picker: `VehiclePickerModel.choose(trim:)` or `enterManually()`.)
    public func makeVehicleFormModel(store: (any CostsStoring)?, editing vehicleID: UUID, undoManager: UndoManager?) -> VehicleFormModel? {
        guard let store, let vehicle = store.vehicles.first(where: { $0.vehicle.id == vehicleID })?.vehicle else { return nil }
        return VehicleFormModel(store: store, catalog: EPACatalog(), editing: vehicle, undoManager: undoManager)
    }
}
