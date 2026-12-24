import IterCosts
import IterModel

/// What he can look for along a route: DESIGN 2.1's chips in their order, the same list as Find's: the road chips, EV Chargers
/// when the Garage holds an electric vehicle, then Photo Spots. The raw values are the choices `CorridorRequestDTO` offers the model
/// and nothing else; nothing stores them.
public enum AlongKind: String, CaseIterable, Hashable, Sendable {
    case fuel
    case food
    case lodging
    case sights
    case viewpoints
    case parks
    case restAreas = "rest"
    case evChargers = "chargers"
    case photo

    /// The raw value of IterFeatures' `StopRole` a stop added from this chip is stored with: the chip he searched for, never Apple's
    /// category, which DESIGN 1.7 forbids storing, and one to one whatever the trip's vehicle: Fuel gives Fuel, EV Chargers gives
    /// Charge. IterTripAI cannot import IterFeatures; the add maps it with `StopRole(rawValue:)`, which tests every case.
    public var stopRoleRawValue: String {
        switch self {
        case .fuel: RefillKind.fuel.rawValue
        case .evChargers: RefillKind.charge.rawValue
        case .food: "food"
        case .lodging: "lodging"
        case .sights, .parks: "sight"
        case .viewpoints, .photo: "photo"
        case .restAreas: "rest"
        }
    }

    /// What a stop of this chip's role refills: Fuel a fuel tank, EV Chargers a battery; nil for every other chip. "Does
    /// this found stop refill this trip" is `refill == the trip's RefillKind` and nothing more; the trip's is the cost core's one
    /// function from its vehicle's kind (IterCosts' `RefillKind`).
    public var refill: RefillKind? { RefillKind(rawValue: stopRoleRawValue) }

    /// The kind the scheduler reads for a stop added from this chip (`StopRole.stopKind`, DESIGN 1.7): Photo is light, Lodging is
    /// lodging, every other chip a waypoint.
    public var addedStopKind: StopKind {
        switch self {
        case .viewpoints, .photo: .light
        case .lodging: .lodging
        case .fuel, .evChargers, .food, .sights, .parks, .restAreas: .waypoint
        }
    }

    /// A chip that would search nothing is not offered. Rest Areas needs OS 27's `RestArea`; Viewpoints needs OS 27's `ScenicView`
    /// or Find's open sources (off unless the host passes a discovery engine). EV Chargers is offered only when the caller says
    /// the Garage holds an electric vehicle (DESIGN 2.1).
    public func isOffered(os27: Bool, openSources: Bool, garageHasElectric: Bool) -> Bool {
        switch self {
        case .restAreas: os27
        case .viewpoints: os27 || openSources
        case .evChargers: garageHasElectric
        case .fuel, .food, .lodging, .sights, .parks, .photo: true
        }
    }

    /// The Apple point-of-interest categories one request for this chip filters on. Empty: no Apple request.
    /// Fuel is fuel stations for any trip; chargers are their own chip (DESIGN 2.1). Photo's are the house's honest
    /// photo categories (`POICategoryMapping.swift:16-27`), so that with no open sources Photo Spots still asks Apple.
    public func categories(os27: Bool) -> [AlongCategory] {
        switch self {
        case .fuel: [.gasStation]
        case .evChargers: [.evCharger]
        case .food: [.restaurant, .cafe, .bakery]
        case .lodging: [.hotel, .campground, .rvPark]
        case .sights: os27 ? [.landmark, .museum, .nationalMonument, .visitorCenter] : [.landmark, .museum, .nationalMonument]
        case .parks: [.nationalPark, .park]
        case .viewpoints: os27 ? [.scenicView] : []
        case .restAreas: os27 ? [.restArea] : []
        case .photo: os27 ? [.beach, .castle, .fortress, .scenicView] : [.beach, .castle, .fortress]
        }
    }

    /// Whether this chip also asks Find's open sources: only when the host passed a discovery engine.
    public func asksOpenSources(_ openSources: Bool) -> Bool {
        openSources && (self == .photo || self == .viewpoints)
    }

    /// One Apple request per tile for each offered kind that has categories: the request groups of a run, in chip order. Their count
    /// is `Corridor.plan`'s `groups`.
    public static func requestGroups(_ kinds: [AlongKind], os27: Bool, openSources: Bool, garageHasElectric: Bool) -> [AlongRequestGroup] {
        allCases.filter { kinds.contains($0) && $0.isOffered(os27: os27, openSources: openSources, garageHasElectric: garageHasElectric) }
            .compactMap { kind in
                let categories = kind.categories(os27: os27)
                return categories.isEmpty ? nil : AlongRequestGroup(kind: kind, categories: categories)
            }
    }
}

/// One Apple point-of-interest request's filter: the chip it serves and its categories.
public struct AlongRequestGroup: Hashable, Sendable {
    public var kind: AlongKind
    public var categories: [AlongCategory]

    public init(kind: AlongKind, categories: [AlongCategory]) {
        self.kind = kind
        self.categories = categories
    }
}

/// `MKPointOfInterestCategory`'s members by their Swift names. The core cannot read MapKit's raw strings (the SDK header declares
/// them as extern constants with no value), so the MapKit adapter maps each case to its constant in one switch,
/// with `requiresOS27` behind its one `#available`.
public enum AlongCategory: String, CaseIterable, Hashable, Sendable {
    case gasStation, evCharger, restaurant, cafe, bakery, hotel, campground, rvPark, landmark, museum, nationalMonument
    case visitorCenter, nationalPark, park, scenicView, restArea, beach, castle, fortress

    /// Declared `ios(27.0) macos(27.0)` in Xcode 27.3's `MKPointOfInterestCategory.h`.
    public var requiresOS27: Bool {
        switch self {
        case .visitorCenter, .scenicView, .restArea: true
        default: false
        }
    }
}

/// Where a candidate came from. The order is the merge's source order (Apple before OpenStreetMap): his saved place
/// first, because adding it reuses his own record, then the curated catalogue, then Apple, then each open source by its id.
public enum AlongSource: Hashable, Sendable, Comparable {
    case saved
    case curated
    case appleMaps
    /// A Find source by its registry id ("osm", "gnis", "wikipedia", …).
    case openSource(String)

    private var rank: Int {
        switch self {
        case .saved: 0
        case .curated: 1
        case .appleMaps: 2
        case .openSource: 3
        }
    }

    public static func < (a: AlongSource, b: AlongSource) -> Bool {
        if a.rank != b.rank { return a.rank < b.rank }
        if case .openSource(let x) = a, case .openSource(let y) = b { return x < y }
        return false
    }
}
