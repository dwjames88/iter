import Foundation

/// What the detail area shows. Shared by the Mac sidebar and the iOS shells. Sidebar sections (owner's rule): Find, Trips
/// (All Trips, pinned trips, trip folders), Saved Places (folders; replaces "Locations"). Conditions opens from any place.
public enum AppRoute: Hashable, Codable, Sendable {
    case find
    case allTrips
    case trip(UUID)
    case tripFolder(UUID)
    case savedPlaces
    case placeFolder(UUID)
    /// A saved place's own page (Conditions for it, with its card).
    case place(UUID)
}

// MARK: The new panel (DESIGN.md 1.2 and E13)
//
// `AppRoute` above is the OLD shell's: the Mac sidebar selection and the iOS tabs switch over it exhaustively, so it gains no
// case while the old shell runs (phase 1; phase 2 removes the old shells and can fold the two together). The panel's
// stack is `PanelRoute`, and it lives in `AppNavigator.path`.

/// The iPhone sheet's three heights by name (DESIGN.md 1.2). The sheet turns them into `.height(smallDetent)`, `.medium` and
/// `.large`; when Go runs, small is the taller Go-tray height. Mac and iPad keep the value and ignore it.
public enum PanelDetent: String, Hashable, Codable, Sendable, CaseIterable, Comparable {
    case small, medium, large

    private var rank: Int { switch self { case .small: 0; case .medium: 1; case .large: 2 } }
    public static func < (lhs: PanelDetent, rhs: PanelDetent) -> Bool { lhs.rank < rhs.rank }

    /// A launch value: `small`, `medium`, `large`, or the rig's older names `peek`, `half`, `full` (kept for good so
    /// `scripts/shot-set.sh` keeps working). Case-insensitive; anything else is nil.
    public init?(launchValue: String) {
        switch launchValue.lowercased() {
        case "small", "peek": self = .small
        case "medium", "half": self = .medium
        case "large", "full": self = .large
        default: return nil
        }
    }
}

/// What sits at the bottom of the panel's stack: Home (the Library), or the Go tray while a trip runs (DESIGN.md 1.2:
/// "Go becomes the root; Search pushes Home on top of it").
public enum PanelRoot: String, Hashable, Codable, Sendable {
    case home, go
}

/// One level pushed over the panel's root. Place cards, trips and stops are named by id, so the stack can be restored and
/// compared; the search text and its results live in `FindModel`, not here.
public enum PanelRoute: Hashable, Codable, Sendable {
    /// Home over the Go tray: the tray's Search button. (With Home as the root the stack is empty instead.)
    case home
    /// The list while the search field is focused and typing (DESIGN.md 2.2). Transient: choosing a row replaces it.
    case suggestions
    /// The results list for the model's current query (2.3).
    case results
    /// The place card (2.4), for a saved, own or found place.
    case place(UUID)
    /// A trip: header, day strip and the day's timeline (2.5).
    case trip(UUID)
    /// A stop's place card in its trip's context (2.4), with the trip it belongs to.
    case stop(trip: UUID, stop: UUID)
    /// Home's See All lists.
    case allTrips
    case savedPlaces
    /// The Garage alone (Settings' Garage as a screen): the render switch `-IterPanel garage` and nothing else. No trip control opens it (DESIGN 2.14
    /// as it stands: a trip reaches its vehicles through the chooser). Only in a container that has a costs store.
    case garage
    /// The open trip's vehicle chooser (DESIGN R14-10, R15-8, R18-9), a level of the trip's own stack, named by the trip's id. Back, never Close.
    case tripVehicle(UUID)
    /// The open trip's Summary (DESIGN 2.12, R10-3), a level of the trip's own stack, named by the trip's id. Back, never Close.
    case tripSummary(UUID)
    /// The open trip's Add Stop page for one day (DESIGN 2.5, Add Stop: the pushed list on the iPhone), a level of the trip's own stack. Back, never Close.
    case addStop(trip: UUID, day: Int)

    /// The pushed levels an old-shell route comes to in the panel. `.find` is Home itself (nothing pushed); folders are rows
    /// in the Library now, so they show their list.
    public init?(_ route: AppRoute) {
        switch route {
        case .find: return nil
        case .allTrips, .tripFolder: self = .allTrips
        case .trip(let id): self = .trip(id)
        case .savedPlaces, .placeFolder: self = .savedPlaces
        case .place(let id): self = .place(id)
        }
    }
}

/// The panel's state at launch, `-IterPanel home|suggest|results|place|trip|go|garage|vehicle|summary`. The navigator turns it into a root, a stack
/// and a detent (`AppNavigator.apply`); the shells and models fill in what the state shows (the query, the selection). `garage`, `vehicle` and
/// `summary` are the road-trip views' render switches (`garage` is Settings' Garage alone; `vehicle` and `summary` are the trip's levels): each
/// needs the container's costs store and is Home or the plain trip without one.
public enum PanelState: String, Hashable, Codable, Sendable, CaseIterable {
    case home, suggest, results, place, trip, go, garage, vehicle, summary

    public init?(launchValue: String) { self.init(rawValue: launchValue.lowercased()) }
}
