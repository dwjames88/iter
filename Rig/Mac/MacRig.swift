#if DEBUG || ITER_RIG
import Foundation
import IterFeatures

/// The Mac shell's side of the rig. The hooks in the shell are one line each (`IterApp.init`, `MainWindow.appear`,
/// `LaunchResult.launch`); everything else is in `Rig/`.
///
/// Launch switches added here, for screenshots, the same names the iPhone app uses. Only the render copy and Debug builds have
/// them, and they only steer the window that appears (they never touch a store):
///
/// | Switch | Effect |
/// |---|---|
/// | `-IterFindQuery <text>` | Runs a Find search when the window appears |
/// | `-IterFindSelect first\|saved` | Shows the first result (after `-IterFindQuery`) or the first saved place on Find's card |
/// | `-IterOpenPlace first` | Opens the first saved place's page (needs `-IterSeedTrip YES`) |
/// | `-IterSeedPins N`, `-IterPanBench [seconds]` | The pin-load harness (`Rig/Shared/PinLoad.swift`, `PanBench.swift`) |
@MainActor
enum MacRig {
    /// The app is starting (first line of `IterApp.init`).
    static func appStarting() {
        LaunchTimer.begin()
        RenderWindow.installIfRequested()
    }

    /// The first window's content appeared (`MainWindow.appear`): the next commit is the first frame; content-ready is what
    /// the smoke run calls ready (plus the results or card a switch asked for), polled every 10 ms.
    static func windowAppeared(_ window: WindowShell, shell: AppShell) {
        LaunchTimer.contentAppeared()
        let options = shell.container.options
        func value(_ key: String) -> String? {
            guard let i = options.arguments.firstIndex(of: key), i + 1 < options.arguments.count else { return nil }
            return options.arguments[i + 1]
        }
        let expectsTripRows = options.seedTrip && options.section?.lowercased() == "trip"
        let query = value("-IterFindQuery").flatMap { $0.isEmpty ? nil : $0 }
        let select = value("-IterFindSelect")?.lowercased()
        let opensPlace = value("-IterOpenPlace")?.lowercased() == "first"

        if opensPlace, let first = window.library.savedPlaces.first { window.navigator.open(.place(first.id)) }
        if let query {
            window.navigator.open(.find)
            window.find.text = query
            window.find.submit()
        }
        if select == "saved", let first = window.library.savedPlaces.first, let place = window.library.place(id: first.id) {
            window.navigator.open(.find)
            window.find.selectPlace(place)
        }
        Task { @MainActor in
            var selected = false
            for _ in 0..<2500 {   // 25 s, the smoke run's own limit
                if query != nil, select == "first", !selected, window.find.phase == .finished, let row = window.find.rows.first {
                    window.find.select(row.id)
                    selected = true
                }
                let tripReady = !expectsTripRows || window.currentBuild?.rows.isEmpty == false
                let resultsReady = query == nil || (window.find.phase == .finished && !window.find.rows.isEmpty)
                let cardReady = (select != "first" && select != "saved") || window.find.card != nil
                if tripReady && resultsReady && cardReady {
                    let stops = window.currentBuild?.stops.count ?? window.library.trips.reduce(0) { $0 + $1.stopCount }
                    LaunchTimer.contentReady(detail: "route=\(window.route.shortName) trips=\(window.library.trips.count) stops=\(stops) results=\(window.find.rows.count)")
                    await PanBench.runIfRequested(arguments: options.arguments, pinCount: PinLoad.count(in: options.arguments) ?? 0)
                    return
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
            LaunchTimer.contentReady(detail: "timeout=25s route=\(window.route.shortName)")
        }
    }
}
#endif
