import Foundation

/// A car as the cost arithmetic needs it (web planner SPEC §3.3). A manual vehicle has no `epaID` and is first-class: the arithmetic
/// reads only `kind`, the MPG figures and `kWhPer100Miles`.
public struct Vehicle: Hashable, Sendable, Identifiable {
    /// The EPA dataset's five classes; a manual vehicle (natural gas, an RV) picks the closest. The raw values are what a stored record
    /// will hold: renaming a case must not change them.
    public enum Kind: String, CaseIterable, Hashable, Sendable {
        case gas = "gas"
        case diesel = "diesel"
        case hybrid = "hybrid"
        case plugInHybrid = "plugInHybrid"
        case electric = "electric"
    }

    public enum FuelGrade: String, CaseIterable, Hashable, Sendable {
        case regular = "regular"
        case midgrade = "midgrade"
        case premium = "premium"
        case diesel = "diesel"
        case electricity = "electricity"
    }

    public var id: UUID
    public var name: String
    public var year: Int?
    public var make: String?
    public var model: String?
    public var trim: String?
    public var kind: Kind
    public var fuelGrade: FuelGrade
    /// Miles per gallon of gasoline or diesel; a plug-in hybrid's are its gas-only figures. An electric vehicle has none: EPA's
    /// figures for it are MPGe, which is not a cost basis, and its energy is `kWhPer100Miles`.
    public var cityMPG: Double?
    public var highwayMPG: Double?
    public var combinedMPG: Double?
    public var kWhPer100Miles: Double?
    /// Electric range of an electric vehicle, or of a plug-in hybrid on its battery.
    public var rangeMiles: Int?
    public var tankGallons: Double?
    public var epaID: Int?

    public init(id: UUID = UUID(), name: String, year: Int? = nil, make: String? = nil, model: String? = nil, trim: String? = nil,
                kind: Kind, fuelGrade: FuelGrade = .regular, cityMPG: Double? = nil, highwayMPG: Double? = nil,
                combinedMPG: Double? = nil, kWhPer100Miles: Double? = nil, rangeMiles: Int? = nil, tankGallons: Double? = nil,
                epaID: Int? = nil) {
        self.id = id
        self.name = name
        self.year = year
        self.make = make
        self.model = model
        self.trim = trim
        self.kind = kind
        self.fuelGrade = fuelGrade
        self.cityMPG = cityMPG
        self.highwayMPG = highwayMPG
        self.combinedMPG = combinedMPG
        self.kWhPer100Miles = kWhPer100Miles
        self.rangeMiles = rangeMiles
        self.tankGallons = tankGallons
        self.epaID = epaID
    }
}

extension Vehicle.Kind {
    /// The grades a vehicle of this kind can be costed at, in the Fuel grade row's order (DESIGN 2.13): a diesel takes diesel only, an
    /// electric vehicle no grade at all (the row is hidden). A trip's own grade outside this list is not used.
    public var fuelGrades: [Vehicle.FuelGrade] {
        switch self {
        case .gas, .hybrid, .plugInHybrid: [.regular, .midgrade, .premium]
        case .diesel: [.diesel]
        case .electric: []
        }
    }
}
