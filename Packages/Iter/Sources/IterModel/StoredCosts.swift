import Foundation

// The trip-cost fields of V6 (DESIGN 1.7), as the store keeps them: his own inputs only, never anything from Apple Maps but a
// Place ID. Enums are raw strings, as in the records, so a value an older build does not know survives a round trip; IterFeatures
// reads them (`TripCostFields`, `StopCostFields`, `GarageVehicle`). What nil reads as is DESIGN 1.7's.

/// A trip's.
public struct StoredTripCosts: Codable, Hashable, Sendable {
    public var vehicleID: UUID?
    public var fuelBasisRaw: String?
    public var customMPG: Double?
    /// Thousandths of a dollar per gallon.
    public var gasPriceMilli: Int?
    public var gasPriceSetAt: Date?
    public var gasPriceGradeRaw: String?
    /// Thousandths of a dollar per kWh.
    public var electricityPriceMilli: Int?
    /// Minutes after local midnight.
    public var dayStartMinutes: Int?
    /// Minutes after local midnight, by day index.
    public var dayStartOverrides: [Int: Int]
    public var drivingLimitMinutes: Int?
    public var latestArrivalMinutes: Int?
    public var fuelGradeRaw: String?
    public var transferTimingDefaultRaw: String?
    public var nightlyBudgetCents: Int?
    public var avoidTolls: Bool
    public var avoidHighways: Bool
    public var fuelReservePercent: Int?

    public init(vehicleID: UUID? = nil, fuelBasisRaw: String? = nil, customMPG: Double? = nil, gasPriceMilli: Int? = nil,
                gasPriceSetAt: Date? = nil, gasPriceGradeRaw: String? = nil, electricityPriceMilli: Int? = nil,
                dayStartMinutes: Int? = nil, dayStartOverrides: [Int: Int] = [:], drivingLimitMinutes: Int? = nil,
                latestArrivalMinutes: Int? = nil, fuelGradeRaw: String? = nil, transferTimingDefaultRaw: String? = nil,
                nightlyBudgetCents: Int? = nil, avoidTolls: Bool = false, avoidHighways: Bool = false,
                fuelReservePercent: Int? = nil) {
        self.vehicleID = vehicleID
        self.fuelBasisRaw = fuelBasisRaw
        self.customMPG = customMPG
        self.gasPriceMilli = gasPriceMilli
        self.gasPriceSetAt = gasPriceSetAt
        self.gasPriceGradeRaw = gasPriceGradeRaw
        self.electricityPriceMilli = electricityPriceMilli
        self.dayStartMinutes = dayStartMinutes
        self.dayStartOverrides = dayStartOverrides
        self.drivingLimitMinutes = drivingLimitMinutes
        self.latestArrivalMinutes = latestArrivalMinutes
        self.fuelGradeRaw = fuelGradeRaw
        self.transferTimingDefaultRaw = transferTimingDefaultRaw
        self.nightlyBudgetCents = nightlyBudgetCents
        self.avoidTolls = avoidTolls
        self.avoidHighways = avoidHighways
        self.fuelReservePercent = fuelReservePercent
    }
}

/// A stop's.
public struct StoredStopCosts: Codable, Hashable, Sendable {
    public var roleRaw: String?
    public var isSkipped: Bool
    public var stayNights: Int?
    public var stayTotalCents: Int?
    public var stayURL: String?
    public var stayConfirmation: String?
    public var stayNotes: String?
    /// A Place ID.
    public var stayMapItemID: String?
    /// Thousandths of a dollar per gallon.
    public var fuelPriceMilli: Int?
    public var fuelPriceSetAt: Date?
    public var fuelPriceGradeRaw: String?

    public init(roleRaw: String? = nil, isSkipped: Bool = false, stayNights: Int? = nil, stayTotalCents: Int? = nil,
                stayURL: String? = nil, stayConfirmation: String? = nil, stayNotes: String? = nil, stayMapItemID: String? = nil,
                fuelPriceMilli: Int? = nil, fuelPriceSetAt: Date? = nil, fuelPriceGradeRaw: String? = nil) {
        self.roleRaw = roleRaw
        self.isSkipped = isSkipped
        self.stayNights = stayNights
        self.stayTotalCents = stayTotalCents
        self.stayURL = stayURL
        self.stayConfirmation = stayConfirmation
        self.stayNotes = stayNotes
        self.stayMapItemID = stayMapItemID
        self.fuelPriceMilli = fuelPriceMilli
        self.fuelPriceSetAt = fuelPriceSetAt
        self.fuelPriceGradeRaw = fuelPriceGradeRaw
    }
}

/// A vehicle in the Garage (`VehicleRecord`).
public struct StoredVehicle: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var year: Int?
    public var make: String?
    public var model: String?
    public var trim: String?
    public var kindRaw: String
    public var fuelGradeRaw: String
    public var cityMPG: Double?
    public var highwayMPG: Double?
    public var combinedMPG: Double?
    public var kWhPer100Miles: Double?
    public var rangeMiles: Int?
    public var tankGallons: Double?
    public var epaID: Int?
    public var isDefault: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID, name: String, year: Int? = nil, make: String? = nil, model: String? = nil, trim: String? = nil,
                kindRaw: String, fuelGradeRaw: String, cityMPG: Double? = nil, highwayMPG: Double? = nil, combinedMPG: Double? = nil,
                kWhPer100Miles: Double? = nil, rangeMiles: Int? = nil, tankGallons: Double? = nil, epaID: Int? = nil,
                isDefault: Bool, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.name = name
        self.year = year
        self.make = make
        self.model = model
        self.trim = trim
        self.kindRaw = kindRaw
        self.fuelGradeRaw = fuelGradeRaw
        self.cityMPG = cityMPG
        self.highwayMPG = highwayMPG
        self.combinedMPG = combinedMPG
        self.kWhPer100Miles = kWhPer100Miles
        self.rangeMiles = rangeMiles
        self.tankGallons = tankGallons
        self.epaID = epaID
        self.isDefault = isDefault
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

extension PrivateStayField {
    /// The stored column the field is. A case added to `PrivateStayField` does not compile until it is given its column here, so the
    /// shared file cannot carry it by accident.
    public var storedPath: WritableKeyPath<StoredStopCosts, String?> {
        switch self {
        case .bookingLink: \.stayURL
        case .confirmation: \.stayConfirmation
        case .notes: \.stayNotes
        }
    }
}

// MARK: - A library undo, field by field

/// One field of a cost record as its stored columns, the unit an undo puts back: the snapshot's columns where the undone step changed
/// the field (the snapshot and the step's other side differ), the record's current columns where it did not. A raw column is a string,
/// so a value no build knows is put back exactly. The library's restore and `LibraryCostsStore`'s undo use the same lists.
public struct StoredCostsField<Record> {
    /// The columns, so the lists can be checked against the type's stored properties.
    public let paths: [PartialKeyPath<Record>]
    public let merge: (_ snapshot: Record, _ other: Record, _ onto: inout Record) -> Void

    static func value<Value: Equatable>(_ path: WritableKeyPath<Record, Value>) -> Self {
        Self(paths: [path]) { snapshot, other, onto in
            if snapshot[keyPath: path] != other[keyPath: path] { onto[keyPath: path] = snapshot[keyPath: path] }
        }
    }

    /// Three columns that are one field (a price: its thousandths, its date, its grade), never put back apart.
    static func group<A: Equatable, B: Equatable, C: Equatable>(_ a: WritableKeyPath<Record, A>, _ b: WritableKeyPath<Record, B>,
                                                                 _ c: WritableKeyPath<Record, C>) -> Self {
        Self(paths: [a, b, c]) { snapshot, other, onto in
            guard snapshot[keyPath: a] != other[keyPath: a] || snapshot[keyPath: b] != other[keyPath: b]
                    || snapshot[keyPath: c] != other[keyPath: c] else { return }
            onto[keyPath: a] = snapshot[keyPath: a]
            onto[keyPath: b] = snapshot[keyPath: b]
            onto[keyPath: c] = snapshot[keyPath: c]
        }
    }

    /// A dictionary each of whose keys is its own field (a day's start): only the keys the two sides differ on.
    static func keyed<Key: Hashable, Value: Equatable>(_ path: WritableKeyPath<Record, [Key: Value]>) -> Self {
        Self(paths: [path]) { snapshot, other, onto in
            for key in Set(snapshot[keyPath: path].keys).union(other[keyPath: path].keys)
            where snapshot[keyPath: path][key] != other[keyPath: path][key] {
                onto[keyPath: path][key] = snapshot[keyPath: path][key]
            }
        }
    }
}

extension StoredCostsField {
    /// `value` with every field that holds a column `withheld` names (through `columns`) taken whole from `local`. A price's three
    /// columns are one field, so a file that withholds one of them never pairs this device's price with the file's date and grade. A
    /// name this build does not store is ignored.
    static func keeping(_ withheld: Set<String>, of value: Record, from local: Record, columns: [String: PartialKeyPath<Record>],
                        fields: [Self]) -> Record {
        let named = Set(withheld.compactMap { columns[$0] })
        var kept = value
        for field in fields where field.paths.contains(where: { named.contains($0) }) {
            let before = kept
            field.merge(local, before, &kept)
        }
        return kept
    }
}

extension StoredTripCosts {
    /// This value with each field holding a column `withheld` names ("trip.costs.nightlyBudgetCents") taken from `local`; a price
    /// is never split: naming any of its three columns keeps all three. A name this build does not store is ignored.
    public func keeping(_ withheld: Set<String>, from local: StoredTripCosts) -> StoredTripCosts {
        StoredCostsField<StoredTripCosts>.keeping(withheld, of: self, from: local, columns: Self.columnsByWithheldName, fields: Self.fields)
    }

    /// Every column, by the name a withheld marker gives it in a trip file.
    public static var withheldNames: Set<String> { Set(columnsByWithheldName.keys) }

    static var columnsByWithheldName: [String: PartialKeyPath<StoredTripCosts>] {
        [
            "trip.costs.vehicleID": \StoredTripCosts.vehicleID,
            "trip.costs.fuelBasis": \StoredTripCosts.fuelBasisRaw,
            "trip.costs.customMPG": \StoredTripCosts.customMPG,
            "trip.costs.gasPriceMilli": \StoredTripCosts.gasPriceMilli,
            "trip.costs.gasPriceSetAt": \StoredTripCosts.gasPriceSetAt,
            "trip.costs.gasPriceGrade": \StoredTripCosts.gasPriceGradeRaw,
            "trip.costs.electricityPriceMilli": \StoredTripCosts.electricityPriceMilli,
            "trip.costs.dayStartMinutes": \StoredTripCosts.dayStartMinutes,
            "trip.costs.dayStartOverrides": \StoredTripCosts.dayStartOverrides,
            "trip.costs.drivingLimitMinutes": \StoredTripCosts.drivingLimitMinutes,
            "trip.costs.latestArrivalMinutes": \StoredTripCosts.latestArrivalMinutes,
            "trip.costs.fuelGrade": \StoredTripCosts.fuelGradeRaw,
            "trip.costs.transferTimingDefault": \StoredTripCosts.transferTimingDefaultRaw,
            "trip.costs.nightlyBudgetCents": \StoredTripCosts.nightlyBudgetCents,
            "trip.costs.avoidTolls": \StoredTripCosts.avoidTolls,
            "trip.costs.avoidHighways": \StoredTripCosts.avoidHighways,
            "trip.costs.fuelReservePercent": \StoredTripCosts.fuelReservePercent,
        ]
    }

    /// Every stored column once, one entry per field of `TripCostFields`: the gas price's three columns together, `dayStartOverrides`
    /// key by key.
    public static var fields: [StoredCostsField<StoredTripCosts>] {
        [.value(\.vehicleID), .value(\.fuelBasisRaw), .value(\.customMPG), .group(\.gasPriceMilli, \.gasPriceSetAt, \.gasPriceGradeRaw),
         .value(\.electricityPriceMilli), .value(\.dayStartMinutes), .keyed(\.dayStartOverrides),
         .value(\.drivingLimitMinutes), .value(\.latestArrivalMinutes), .value(\.fuelGradeRaw), .value(\.transferTimingDefaultRaw),
         .value(\.nightlyBudgetCents), .value(\.avoidTolls), .value(\.avoidHighways), .value(\.fuelReservePercent)]
    }

    /// `current` with this snapshot's value in each field the undone step changed; with no other side, this snapshot whole.
    public func restoring(over other: StoredTripCosts?, onto current: StoredTripCosts) -> StoredTripCosts {
        guard let other else { return self }
        var restored = current
        for field in Self.fields { field.merge(self, other, &restored) }
        return restored
    }
}

extension StoredStopCosts {
    /// What a shared trip file leaves out, as its `withheld` marker names them: `PrivateStayField`, every case.
    public static var withheldInSharedFiles: [String] { PrivateStayField.allCases.map(\.withheldName) }

    /// This value without the private fields (a shared file's form of a stop).
    public var withoutPrivateFields: StoredStopCosts {
        var shared = self
        for field in PrivateStayField.allCases { shared[keyPath: field.storedPath] = nil }
        return shared
    }

    /// This value with each field holding a column `withheld` names ("stop.costs.stayTotalCents") taken from `local`: a file changes
    /// only what it carries, and a price is never split. A name this build does not store is ignored.
    public func keeping(_ withheld: Set<String>, from local: StoredStopCosts) -> StoredStopCosts {
        StoredCostsField<StoredStopCosts>.keeping(withheld, of: self, from: local, columns: Self.columnsByWithheldName, fields: Self.fields)
    }

    /// The names of his three booking fields this value leaves empty (nil or ""). On a merge an empty one never replaces his: only a
    /// value replaces a value.
    public var emptyPrivateFields: Set<String> {
        Set(PrivateStayField.allCases.filter { (self[keyPath: $0.storedPath] ?? "").isEmpty }.map(\.withheldName))
    }

    /// Every column, by the name a withheld marker gives it in a trip file.
    public static var withheldNames: Set<String> { Set(columnsByWithheldName.keys) }

    static var columnsByWithheldName: [String: PartialKeyPath<StoredStopCosts>] {
        [
            "stop.costs.role": \StoredStopCosts.roleRaw,
            "stop.costs.isSkipped": \StoredStopCosts.isSkipped,
            "stop.costs.stayNights": \StoredStopCosts.stayNights,
            "stop.costs.stayTotalCents": \StoredStopCosts.stayTotalCents,
            "stop.costs.stayURL": \StoredStopCosts.stayURL,
            "stop.costs.stayConfirmation": \StoredStopCosts.stayConfirmation,
            "stop.costs.stayNotes": \StoredStopCosts.stayNotes,
            "stop.costs.stayMapItemID": \StoredStopCosts.stayMapItemID,
            "stop.costs.fuelPriceMilli": \StoredStopCosts.fuelPriceMilli,
            "stop.costs.fuelPriceSetAt": \StoredStopCosts.fuelPriceSetAt,
            "stop.costs.fuelPriceGrade": \StoredStopCosts.fuelPriceGradeRaw,
        ]
    }

    public static var fields: [StoredCostsField<StoredStopCosts>] {
        [.value(\.roleRaw), .value(\.isSkipped), .value(\.stayNights), .value(\.stayTotalCents), .value(\.stayURL),
         .value(\.stayConfirmation), .value(\.stayNotes), .value(\.stayMapItemID),
         .group(\.fuelPriceMilli, \.fuelPriceSetAt, \.fuelPriceGradeRaw)]
    }

    /// As `StoredTripCosts.restoring(over:onto:)`.
    public func restoring(over other: StoredStopCosts?, onto current: StoredStopCosts) -> StoredStopCosts {
        guard let other else { return self }
        var restored = current
        for field in Self.fields { field.merge(self, other, &restored) }
        return restored
    }
}

// MARK: - A charging stop holds no typed price

extension StoredStopCosts {
    /// The role column's value for a charging stop (the cost models' `StopRole.charge`).
    public static let chargeRoleRaw = "charge"

    /// This value as the store keeps it. No price is typed, shown or read at a charging stop, so none is kept on one: every write of a
    /// stop's costs comes through here (the record's `costs`, both cost stores), so no write, undo, redo, import or copy leaves a price
    /// on it. Only the role Charge does this: a role this build does not know keeps its price, as it keeps the role.
    public func droppingPriceAtCharge() -> StoredStopCosts {
        guard roleRaw == Self.chargeRoleRaw else { return self }
        var kept = self
        kept.fuelPriceMilli = nil
        kept.fuelPriceSetAt = nil
        kept.fuelPriceGradeRaw = nil
        return kept
    }
}
