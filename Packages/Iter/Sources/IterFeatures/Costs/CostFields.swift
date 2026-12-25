import Foundation
import IterCosts
import IterModel

// The fields of DESIGN 1.7 that V6 will store, with the two the trip adds (`fuelGrade`, `transferTimingDefault`), as `CostsStoring` reads and
// writes them. Only his own inputs: nothing Apple Maps gave, and no figure worked from one (1.7, change 5). Defaults are applied by
// readers, not stored; the comment on a field says what nil reads as.

/// A price he typed, with when and for which grade (DESIGN 1.7, 6.6 "Grade").
public struct TypedPrice: Hashable, Sendable {
    /// Thousandths of a dollar per gallon, or per kWh.
    public var milli: Int
    public var setAt: Date
    /// The grade it was typed for; nil applies to whatever the vehicle uses.
    public var grade: Vehicle.FuelGrade?

    public init(milli: Int, setAt: Date, grade: Vehicle.FuelGrade?) {
        self.milli = milli
        self.setAt = setAt
        self.grade = grade
    }
}

/// Which of the vehicle's figures costs the trip (DESIGN 2.12 Economy; no City, "From the proposal's amendments").
public enum FuelBasis: String, CaseIterable, Hashable, Sendable {
    // The raw values are what V6 stores: renaming a case must not change them.
    case combined = "combined"
    case highway = "highway"
    case custom = "custom"

    /// "Combined", "Highway", "Custom": an Economy choice (DESIGN 2.12).
    public var title: String { rawValue.capitalized }
    /// "combined", "highway", "custom": the basis after the figure in the Vehicle row, "27.5 mpg custom" (R11-4).
    public var word: String { rawValue }
}

/// A trip's cost fields.
public struct TripCostFields: Hashable, Sendable {
    /// nil: the Garage's default vehicle. A vehicle since deleted also reads as the default; nothing rewrites it (DESIGN 2.14 States).
    public var vehicleID: UUID?
    /// nil: combined.
    public var fuelBasis: FuelBasis?
    /// The custom basis only, 1.0 to 200.0 mpg.
    public var customMPG: Double?
    /// The trip's own grade (V6 `Trip.fuelGradeRaw`); nil: the vehicle's. Trip Settings writes nil when he picks the vehicle's own
    /// grade, so the trip follows the vehicle again. Read it through `effectiveGrade(for:)`, never on its own.
    public var fuelGrade: Vehicle.FuelGrade?
    /// His gas price for the trip (order 2 of DESIGN 6.6, "Your price").
    public var gasPrice: TypedPrice?
    /// Thousandths of a dollar per kWh: electric and plug-in hybrid.
    public var electricityPriceMilli: Int?
    /// Minutes after local midnight; nil: 480 (8:00 AM).
    public var dayStartMinutes: Int?
    /// A day's own start in minutes, by day index.
    public var dayStartOverrides: [Int: Int]
    /// V6's encoding of the driving limit: read and written only through `DrivingLimit`.
    public var drivingLimitMinutes: Int?
    /// Minutes after local midnight, at most 23:59 (R9-8); nil: no limit.
    public var latestArrivalMinutes: Int?
    /// The trip's default for the drive into a new area (V6 `Trip.transferTimingDefaultRaw`); nil: Morning Of. Stored and read
    /// back only; nothing schedules by it yet.
    public var transferTimingDefault: TransferTiming?
    public var nightlyBudgetCents: Int?
    /// The fuel range check's reserve (DESIGN 2.13, 6.7) as stored: set in steps of 5 from 0 to 50; any whole
    /// percent from 0 to 50 is checked and shown as it is; nil, or a figure outside 0 to 50, is off (`FuelRangeCheck.reserve(stored:)`, the
    /// one parse), the figure kept until he changes it. 0 is a real reserve.
    public var fuelReservePercent: Int?
    /// Avoid tolls and Avoid highways (R12-1): stored and shown only; no route is planned with them yet.
    public var avoidTolls: Bool
    public var avoidHighways: Bool

    public init(vehicleID: UUID? = nil, fuelBasis: FuelBasis? = nil, customMPG: Double? = nil, fuelGrade: Vehicle.FuelGrade? = nil,
                gasPrice: TypedPrice? = nil, electricityPriceMilli: Int? = nil, dayStartMinutes: Int? = nil,
                dayStartOverrides: [Int: Int] = [:], drivingLimitMinutes: Int? = nil, latestArrivalMinutes: Int? = nil,
                transferTimingDefault: TransferTiming? = nil, nightlyBudgetCents: Int? = nil, fuelReservePercent: Int? = nil,
                avoidTolls: Bool = false, avoidHighways: Bool = false) {
        self.vehicleID = vehicleID
        self.fuelBasis = fuelBasis
        self.customMPG = customMPG
        self.fuelGrade = fuelGrade
        self.gasPrice = gasPrice
        self.electricityPriceMilli = electricityPriceMilli
        self.dayStartMinutes = dayStartMinutes
        self.dayStartOverrides = dayStartOverrides
        self.drivingLimitMinutes = drivingLimitMinutes
        self.latestArrivalMinutes = latestArrivalMinutes
        self.transferTimingDefault = transferTimingDefault
        self.nightlyBudgetCents = nightlyBudgetCents
        self.fuelReservePercent = fuelReservePercent
        self.avoidTolls = avoidTolls
        self.avoidHighways = avoidHighways
    }

    public static let empty = TripCostFields()
}

extension TripCostFields {
    /// The grade the trip is costed at: the trip's own while the vehicle's kind can take it (`Vehicle.Kind.fuelGrades`), else the
    /// vehicle's. So a Premium trip whose vehicle becomes a diesel, by any route, is costed on diesel, and an electric vehicle keeps its own.
    public func effectiveGrade(for vehicle: Vehicle) -> Vehicle.FuelGrade {
        guard let fuelGrade, vehicle.kind.fuelGrades.contains(fuelGrade) else { return vehicle.fuelGrade }
        return fuelGrade
    }

    /// The vehicle as the cost code is given it: a copy carrying the effective grade, so `FuelPriceResolver` compares every typed price
    /// with the trip's grade and the regional fetch asks for it, with no change to the core. The Garage's vehicle is not touched.
    public func costingVehicle(_ vehicle: Vehicle) -> Vehicle {
        var costed = vehicle
        costed.fuelGrade = effectiveGrade(for: vehicle)
        return costed
    }
}

/// A day's driving limit (DESIGN 2.13: 8 h, half hours from 1 h to 16 h, or "No limit"). V6 keeps it in `drivingLimitMinutes`, where nil
/// is the 8 h default and 0 is No limit (R11-1): this is the one place that reads or writes that encoding.
public enum DrivingLimit: Hashable, Sendable {
    case minutes(Int)
    case noLimit

    /// nil, and a figure outside 2.13's half hours from 1 h to 16 h, read as the 8 h default.
    public init(stored: Int?) {
        switch stored {
        case 0?: self = .noLimit
        case let minutes? where (60...960).contains(minutes) && minutes % 30 == 0: self = .minutes(minutes)
        default: self = .minutes(480)
        }
    }

    public var stored: Int {
        switch self {
        case .minutes(let minutes): minutes
        case .noLimit: 0
        }
    }
}

/// What a stop is for (DESIGN 2.4, 2a), stored beside `StopKind`, which the scheduler still reads.
public enum StopRole: String, CaseIterable, Hashable, Sendable {
    // In 2.4's order. The raw values are what V6 stores: renaming a case must not change them.
    case photo = "photo"
    case sight = "sight"
    case food = "food"
    case fuel = "fuel"
    /// An EV charger: a waypoint as the scheduler reads it, like Fuel. No price is typed or read at one.
    case charge = "charge"
    case rest = "rest"
    case waypoint = "waypoint"
    case lodging = "lodging"

    /// The role of a stop whose role was never set (DESIGN 1.7: nil is from `kind`). Never Fuel or Charge: an older or unmarked stop
    /// refills nothing.
    public static func from(_ kind: StopKind) -> StopRole {
        switch kind {
        case .light: .photo
        case .lodging: .lodging
        case .waypoint: .waypoint
        }
    }

    /// A stop's role: the stored one while it agrees with the kind the scheduler reads, else the kind's. A kind changed
    /// elsewhere (the trip builder's picker, an older build editing the file) is never contradicted: Libby stored as Fuel and made Lodging
    /// is Lodging, with no Price here, and its pump price prices nothing. Every reader of a role reads it here.
    public static func of(_ kind: StopKind, stored: StopRole?) -> StopRole {
        stored.flatMap { $0.stopKind == kind ? $0 : nil } ?? from(kind)
    }

    /// The kind the scheduler reads (DESIGN 1.7): Photo is light, Lodging is lodging, the rest are waypoints.
    public var stopKind: StopKind {
        switch self {
        case .photo: .light
        case .lodging: .lodging
        case .sight, .food, .fuel, .charge, .rest, .waypoint: .waypoint
        }
    }

    /// DESIGN 2.4: a Photo stop's time is its window's and a Lodging stop's is the night, so neither has one.
    public var defaultDwellMinutes: Int? {
        switch self {
        case .sight: 60
        case .food: 45
        case .fuel, .rest: 15
        case .charge: 30
        case .waypoint: 0
        case .photo, .lodging: nil
        }
    }

    /// A Waypoint's dwell is 0 and cannot be changed (DESIGN 2.4).
    public var isDwellLocked: Bool { self == .waypoint }

    /// The SF Symbol that leads the name (DESIGN 2.4, 4.4).
    public var symbol: String {
        switch self {
        case .photo: "camera"
        case .sight: "ticket"
        case .food: "fork.knife"
        case .fuel: "fuelpump"
        case .charge: "ev.charger"
        case .rest: "cup.and.saucer"
        case .waypoint: "smallcircle.filled.circle"
        case .lodging: "bed.double"
        }
    }

    /// "Photo", "Sight", "Food", "Fuel", "Charge", "Rest", "Waypoint", "Lodging" (DESIGN 2.4).
    public var title: String { rawValue.capitalized }

    /// What a stop of this role refills: Fuel and Charge only; nil for every other role. A stop counts as a refill, and its typed
    /// price is read, only where this equals `RefillKind.of` the trip's vehicle.
    public var refill: RefillKind? {
        switch self {
        case .fuel: .fuel
        case .charge: .charge
        case .photo, .sight, .food, .rest, .waypoint, .lodging: nil
        }
    }
}

/// A stop's cost fields.
public struct StopCostFields: Hashable, Sendable {
    /// nil: `StopRole.from(stop.kind)`.
    public var role: StopRole?
    public var isSkipped: Bool
    /// nil: 1.
    public var stayNights: Int?
    /// The booking's total; nil is unpriced, which is not 0.
    public var stayTotalCents: Int?
    public var stayURL: String?
    public var stayConfirmation: String?
    /// Anything else about the stay, a stay not on Apple Maps included: no address or phone is stored (DESIGN 1.7, change 2).
    public var stayNotes: String?
    /// A Place ID, the one thing from Apple Maps that may be stored, for the system place card (DESIGN 1.7).
    public var stayMapItemID: String?
    /// His price at a Fuel stop (order 1 of DESIGN 6.6, "Price here").
    public var fuelPrice: TypedPrice?

    public init(role: StopRole? = nil, isSkipped: Bool = false, stayNights: Int? = nil, stayTotalCents: Int? = nil, stayURL: String? = nil,
                stayConfirmation: String? = nil, stayNotes: String? = nil, stayMapItemID: String? = nil, fuelPrice: TypedPrice? = nil) {
        self.role = role
        self.isSkipped = isSkipped
        self.stayNights = stayNights
        self.stayTotalCents = stayTotalCents
        self.stayURL = stayURL
        self.stayConfirmation = stayConfirmation
        self.stayNotes = stayNotes
        self.stayMapItemID = stayMapItemID
        self.fuelPrice = fuelPrice
    }

    public static let empty = StopCostFields()
}

/// A vehicle in the Garage. No "overridden" flag: a figure he changed is found by comparing with the EPA entry of its `epaID`.
public struct GarageVehicle: Hashable, Sendable {
    public var vehicle: Vehicle
    /// Exactly one vehicle of a non-empty Garage is the default.
    public var isDefault: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(vehicle: Vehicle, isDefault: Bool, createdAt: Date, updatedAt: Date) {
        self.vehicle = vehicle
        self.isDefault = isDefault
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// The prices he typed last, offered to the next trip ("Use $3.098 (last used)", DESIGN 2.13). V6 keeps them in `Preferences`.
public struct LastPrices: Hashable, Sendable {
    /// Thousandths of a dollar per gallon.
    public var gasMilli: Int?
    /// Thousandths of a dollar per kWh.
    public var electricityMilli: Int?

    public init(gasMilli: Int? = nil, electricityMilli: Int? = nil) {
        self.gasMilli = gasMilli
        self.electricityMilli = electricityMilli
    }

    /// The price he typed last for a field priced in `unit`: the one reader of "last used" (DESIGN 2.13), a gallon's for a gas price, a
    /// kWh's for an electric one. The trip's cost model and Trip Settings both read it, so their "Use $3.098 (last used)" and the price
    /// it writes cannot differ.
    public func milli(for unit: EnergyUnit) -> Int? { unit == .gallons ? gasMilli : electricityMilli }
}

/// What an `InMemoryCostsStore` starts with, and what it holds (`InMemoryCostsStore.contents`).
public struct CostsSeed: Equatable, Sendable {
    public var trips: [UUID: TripCostFields]
    public var stops: [UUID: StopCostFields]
    /// In `createdAt` order.
    public var vehicles: [GarageVehicle]
    public var lastPrices: LastPrices

    public init(trips: [UUID: TripCostFields] = [:], stops: [UUID: StopCostFields] = [:], vehicles: [GarageVehicle] = [],
                lastPrices: LastPrices = LastPrices()) {
        self.trips = trips
        self.stops = stops
        self.vehicles = vehicles
        self.lastPrices = lastPrices
    }

    public static let empty = CostsSeed()
}

extension TripCostFields {
    /// The economy basis these fields cost at (2.12, 2.13): Combined when none is set, Custom with its figure. The one reading of the two
    /// stored fields, for the cost model's inputs and the fuel range check's row alike.
    public var mpgBasis: FuelSettings.MPGBasis {
        switch fuelBasis ?? .combined {
        case .combined: .combined
        case .highway: .highway
        case .custom: .custom(customMPG)
        }
    }
}
