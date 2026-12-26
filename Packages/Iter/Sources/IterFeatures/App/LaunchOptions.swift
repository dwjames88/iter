import Foundation
import IterModel

/// The launch switches the shells read (ported from the old `AppLaunch`). Parsed once from the process arguments, which
/// is where `-Key value` pairs land (they also reach `UserDefaults`' argument domain, but this type never reads defaults,
/// so a stale preference can never switch a real launch into a test mode or back).
///
/// | Switch | Effect |
/// |---|---|
/// | `-IterInMemoryStore YES` | Opens an in-memory store. No file is read or written. |
/// | `-IterStorePath <path>` | Opens the store at this path (render and test copies only; ignored by the real app id). |
/// | `-IterSampleDataEnabled YES` | Conditions, Find and routing come from the built-in sample services, not the network. |
/// | `-IterLocation lat,lon` | A fixed location; no permission is ever asked. |
/// | `-IterSection find\|trips\|places\|trip` | The section to open on. |
/// | `-IterSeedTrip YES` | Adds the sample trip (and opens it with `-IterSection trip`). |
///
/// The redesign's switches (BUILD-PLAN.md, "Switches the redesign adds"). They are parsed here and acted on by the shells and
/// models; none of them but `-IterShell` (whose default is the new interface) is read for a launch that does not pass it, and none touches the real library.
///
/// | Switch | Effect |
/// |---|---|
/// | `-IterShell new\|old` | Which shell runs. The new interface is the default (26 Dec): `old` selects the old one, `new` is what no switch means. A value this build does not know, and the switch with no value, are the default too. |
/// | `-IterNow <ISO 8601>` | Fixes the clock (`fixedNow`, in-memory launches only; `AppContainer.live` hands it to the services). |
/// | `-IterPanel home\|suggest\|results\|place\|trip\|go\|garage\|vehicle\|summary` | The panel's state at launch (`panel`). `garage`, `vehicle` and `summary` are the road-trip views and need the container's costs store (a sample in-memory container has one); without it `garage` is Home and the other two are the plain trip. |
/// | `-IterSheetDetent small\|medium\|large` | iPhone sheet height (`sheetDetent`). `peek`, `half`, `full` are aliases, for good. |
/// | `-IterGoSample <case>` | Shows the Go tray from `GoSample.<case>.snapshot(now: renderNow)` (`goSample`, the case name). |
/// | `-IterInspector YES\|NO` | Mac and iPad: the trip inspector open or closed (`inspector`; nil when absent). |
/// | `-IterClock 12\|24` | Overrides the clock format for a render (`clock`). |
/// | `-IterFindQuery <text>` | The rig's existing query switch, read by the panel for Suggestions and Results (`findQuery`). |
/// | `-IterTripDay <n>` | The day the trip shows when `-IterPanel trip` opens (`tripDay`), 1-based as "Day 2" reads. A day the trip does not have is ignored. |
/// | `-IterOpenStop <n>` | The card of the trip's nth stop (`openStop`), 1-based as its plate reads, opened with `-IterPanel trip`. Out of range is ignored. |
/// | `-IterSheet newTrip\|vehicle\|tripSettings\|placeEditor` | Presents a sheet at launch (`sheet`): New Trip, whose first place is the one `-IterPanel place` opened, else none; `vehicle`, the trip's vehicle's form (or the EPA picker when it has none); `tripSettings`, Trip Settings for the trip the panel opened; `placeEditor`, the place editor over the place `-IterPanel place` opened (ignored with any other panel). `vehicle` and `tripSettings` need the container's costs store and are ignored without one. An unknown value is ignored. |
public struct LaunchOptions: Sendable, Equatable {
    /// `-IterShell`. The new shell is the default (26 Dec); `-IterShell old` selects the old one. Read from the process arguments only, never from the defaults.
    public enum ShellChoice: String, Sendable, Equatable, CaseIterable { case old, new }
    /// `-IterClock`: the clock format a render forces, over the user's Time Format preference.
    public enum ClockOverride: Int, Sendable, Equatable, CaseIterable { case twelveHour = 12, twentyFourHour = 24 }

    public var inMemoryStore: Bool
    public var storePath: String?
    public var sampleData: Bool
    public var fixedLocation: Coordinate?
    public var section: String?
    public var seedTrip: Bool
    public var shell: ShellChoice
    public var panel: PanelState?
    public var sheetDetent: PanelDetent?
    /// The `GoSample` case name, as given (`leaveSoon`). The Go shell looks it up with `GoSample(rawValue:)`.
    public var goSample: String?
    public var inspector: Bool?
    public var clock: ClockOverride?
    public var findQuery: String?
    /// `-IterSheet`: the sheet the launch presents. Nil when absent or not a value this build knows.
    public var sheet: LaunchSheet?
    /// `-IterTripDay`: 1-based. Nil when absent, not a number, or under 1.
    public var tripDay: Int?
    /// `-IterOpenStop`: 1-based. Nil when absent, not a number, or under 1.
    public var openStop: Int?
    /// Every argument, for switches a shell adds of its own.
    public var arguments: [String]

    public init(inMemoryStore: Bool = false, storePath: String? = nil, sampleData: Bool = false, fixedLocation: Coordinate? = nil,
                section: String? = nil, seedTrip: Bool = false, shell: ShellChoice = .new, panel: PanelState? = nil,
                sheetDetent: PanelDetent? = nil, goSample: String? = nil, inspector: Bool? = nil, clock: ClockOverride? = nil,
                findQuery: String? = nil, sheet: LaunchSheet? = nil, tripDay: Int? = nil, openStop: Int? = nil, arguments: [String] = []) {
        self.inMemoryStore = inMemoryStore
        self.storePath = storePath
        self.sampleData = sampleData
        self.fixedLocation = fixedLocation
        self.section = section
        self.seedTrip = seedTrip
        self.shell = shell
        self.panel = panel
        self.sheetDetent = sheetDetent
        self.goSample = goSample
        self.inspector = inspector
        self.clock = clock
        self.findQuery = findQuery
        self.sheet = sheet
        self.tripDay = tripDay
        self.openStop = openStop
        self.arguments = arguments
    }

    /// Parses `-Key value` pairs. Unknown switches are kept in `arguments` only.
    public init(arguments: [String]) {
        func value(_ key: String) -> String? {
            guard let i = arguments.firstIndex(of: key), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        func flag(_ key: String) -> Bool {
            guard let v = value(key)?.lowercased() else { return false }
            return ["yes", "true", "1"].contains(v)
        }
        /// YES or NO; nil when absent or neither.
        func tristate(_ key: String) -> Bool? {
            switch value(key)?.lowercased() {
            case "yes", "true", "1": true
            case "no", "false", "0": false
            default: nil
            }
        }
        self.init(inMemoryStore: flag("-IterInMemoryStore"), storePath: value("-IterStorePath"), sampleData: flag("-IterSampleDataEnabled"),
                  fixedLocation: value("-IterLocation").flatMap(LaunchOptions.coordinate(from:)), section: value("-IterSection"),
                  seedTrip: flag("-IterSeedTrip"),
                  shell: value("-IterShell").flatMap { ShellChoice(rawValue: $0.lowercased()) } ?? .new,
                  panel: value("-IterPanel").flatMap(PanelState.init(launchValue:)),
                  sheetDetent: value("-IterSheetDetent").flatMap(PanelDetent.init(launchValue:)),
                  goSample: value("-IterGoSample").flatMap { $0.isEmpty ? nil : $0 },
                  inspector: tristate("-IterInspector"),
                  clock: value("-IterClock").flatMap(Int.init).flatMap(ClockOverride.init(rawValue:)),
                  findQuery: value("-IterFindQuery").flatMap { $0.isEmpty ? nil : $0 },
                  sheet: value("-IterSheet").flatMap(LaunchSheet.init(launchValue:)),
                  tripDay: value("-IterTripDay").flatMap(Int.init).flatMap { $0 >= 1 ? $0 : nil },
                  openStop: value("-IterOpenStop").flatMap(Int.init).flatMap { $0 >= 1 ? $0 : nil },
                  arguments: arguments)
    }

    /// The current process's switches.
    public static var current: LaunchOptions { LaunchOptions(arguments: ProcessInfo.processInfo.arguments) }

    static func coordinate(from text: String) -> Coordinate? {
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return Coordinate(latitude: lat, longitude: lon)
    }
}

/// A sheet `-IterSheet` can ask for at launch. One case today; the ones the road-trip hosts add (Trip Settings, the vehicle chooser) are theirs.
public enum LaunchSheet: String, Sendable, Equatable, CaseIterable {
    case newTrip
    /// The vehicle sheet over the trip: its vehicle's form, or the EPA picker when it has none. Needs the container's costs store.
    case vehicle
    /// Trip Settings over the trip. Needs the container's costs store.
    case tripSettings
    /// The place editor over the place the panel opened (`-IterPanel place`). Needs no costs store.
    case placeEditor

    /// The switch's value, any case; nil for a value this build does not know (the switch is then ignored, as the others are).
    public init?(launchValue: String) {
        guard let match = Self.allCases.first(where: { $0.rawValue.lowercased() == launchValue.lowercased() }) else { return nil }
        self = match
    }
}

extension LaunchOptions {
    /// With the fixed clock in sample mode the panel starts with two recent searches, "viewpoints near Canyonlands" and
    /// "Dead Horse Point" (E20; `SampleRecents.queries`), so Home's Recents row is the wireframes'. Whoever creates `RecentSearches`
    /// seeds them when this is true.
    public var seedsSampleRecents: Bool { sampleData && fixedNow != nil }
}
