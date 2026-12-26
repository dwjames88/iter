import XCTest

/// The real-input rig's ONE launch helper (TESTING-INPUT.md). Every UI test launches the app through `InputApp.launch`, which
///
///  1. refuses, before anything is launched, any app that is not one of the two rig-safe bundle ids (the iPhone app on a simulator, the Mac render
///     copy) and names the real Mac app (`com.dwjames.iter`) in its message;
///  2. always passes the switches that keep a run off any real library: `-IterShell new -IterInMemoryStore YES -IterSampleDataEnabled YES`,
///     with a sample trip seeded and the clock and location fixed (`-IterSeedTrip ... -IterNow ... -IterClock 12 -IterLocation ...`, per `Scenario`);
///  3. refuses an environment or argument list that names a store path (`-IterStorePath`) or that leaves the in-memory switch out.
///
/// Nothing here touches a system setting, the real app, or `~/Library/Application Support/Iter`.
enum InputApp {
    /// The real Mac app: never driven by a test.
    static let realMacBundleID = "com.dwjames.iter"
    /// The two apps a test may drive: the iPhone and iPad app on the simulator, and the Mac render copy (Test configuration).
    static let allowedBundleIDs: Set<String> = ["com.dwjames.iter.ios", "com.dwjames.iter.render"]

    /// The two sample worlds, as scripts/shot-set.sh names them (`MONTANA` and `SAMPLE`). The sample's SEARCH answers only near Canyonlands: a search is
    /// judged at the map's area and the Montana Loop frames the map in Montana, where "viewpoints" and "Whitefish" both find "No Results" (read from three
    /// runs' trees). So a flow that searches launches the Canyon Country world; a flow about the Montana Loop's days and costs launches the Montana one.
    enum Scenario {
        /// The Montana Loop (Jun 12 to 13, 2027), seeded in memory; the map is in Montana.
        case montana
        /// Canyon Country (four days, Moab Recon, Eastern Sierra Autumn), `-IterSeedTrip YES`; the map is at Moab, where the sample's places are.
        case canyon
        /// Canyon Country with the clock on the trip's first morning (Dec 8, 9:00 AM): the trip "starts today", so its page offers Start Trip (it also does with `.canyon`, where it starts tomorrow).
        case canyonToday

        var switches: [String] {
            switch self {
            case .montana: ["-IterSeedTrip", "montana", "-IterNow", "2027-06-12T07:30:00-06:00", "-IterLocation", "48.41,-114.34"]
            case .canyon: ["-IterSeedTrip", "YES", "-IterNow", "2026-12-07T18:20:00-07:00", "-IterLocation", "38.5733,-109.5498"]
            case .canyonToday: ["-IterSeedTrip", "YES", "-IterNow", "2026-12-08T09:00:00-07:00", "-IterLocation", "38.5733,-109.5498"]
            }
        }
        var name: String {
            switch self {
            case .montana: "montana"
            case .canyon: "canyon"
            case .canyonToday: "canyon-today"
            }
        }
    }

    /// The switches every launch carries, in order: the shell, the in-memory store, sample data, the 12-hour clock, then the scenario's trip, clock and location.
    /// `extra` follows, and may not repeat the in-memory or store switches (the guard refuses a store path).
    static func arguments(_ scenario: Scenario = .montana, extra: [String] = []) -> [String] {
        ["-IterShell", "new", "-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterClock", "12"] + scenario.switches + extra
    }

    struct Refusal: Error, CustomStringConvertible {
        let description: String
    }

    /// The guard. Throws unless the app is a rig-safe one and the arguments keep the run in memory. Pure, so it is tested without a launch.
    static func check(bundleID: String, arguments: [String], environment: [String: String] = [:]) throws {
        if bundleID == realMacBundleID {
            throw Refusal(description: "refusing to drive \(bundleID): that is the real Mac app. The rig drives only the iPhone app on a simulator and the Mac render copy.")
        }
        guard allowedBundleIDs.contains(bundleID) else {
            throw Refusal(description: "refusing to drive \(bundleID): not one of \(allowedBundleIDs.sorted().joined(separator: ", ")).")
        }
        guard let i = arguments.firstIndex(of: "-IterInMemoryStore"), i + 1 < arguments.count, arguments[i + 1].lowercased() == "yes" else {
            throw Refusal(description: "refusing to launch \(bundleID) without -IterInMemoryStore YES.")
        }
        if arguments.contains("-IterStorePath") {
            throw Refusal(description: "refusing to launch \(bundleID) with -IterStorePath: the rig never points an app at a store file.")
        }
        for key in environment.keys where key.uppercased().contains("STOREPATH") || key.uppercased().contains("APPLICATION_SUPPORT") {
            throw Refusal(description: "refusing to launch \(bundleID) with \(key) in its environment.")
        }
    }

    /// Launches `bundleID` with the rig's switches. `environment` is added to the app's launch environment (the perf runs pass the probe's).
    @MainActor
    static func launch(bundleID: String, scenario: Scenario = .montana, extra: [String] = [], environment: [String: String] = [:]) throws -> XCUIApplication {
        let args = arguments(scenario, extra: extra)
        try check(bundleID: bundleID, arguments: args, environment: environment)
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = args
        for (k, v) in environment { app.launchEnvironment[k] = v }
        app.launch()
        return app
    }
}
