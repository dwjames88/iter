import AppKit
import SwiftUI
import IterFeatures
import IterModel
import IterScreens

/// What the new Mac window owns once (DESIGN.md 1.1): the panel's models over one navigator, and the one map session. The views read it;
/// nothing here draws. `-IterShell new` shows `MainWindow2`, which builds one of these from the app's container.
@MainActor
final class Shell2 {
    let models: PanelModels
    let session = MapSession()
    var navigator: AppNavigator { models.navigator }

    init(container: AppContainer) {
        models = PanelModels(container: container, navigator: AppNavigator())
        applyLaunch(container.options)
    }

    /// `-IterPanel` and `-IterFindQuery`: the panel's state at launch (a place card is the first saved place). Without `-IterPanel` it
    /// launches at Home. The Mac has no detent, so `-IterSheetDetent` is not read.
    private func applyLaunch(_ options: LaunchOptions) {
        let state = options.panel ?? .home
        let library = models.library
        if let query = options.findQuery, [.suggest, .results, .place].contains(state) {
            models.find.text = query
            if state != .suggest { models.find.submit() }
        }
        navigator.apply(state, hasQuery: options.findQuery != nil,
                        tripID: library.trips.first { $0.name == SampleLibrary.tripName }?.id ?? library.trips.first?.id,
                        placeID: library.homePlaces.first?.id)
    }

    /// The open trip's model: the last trip on the panel's stack.
    var openTrip: BuildModel? {
        for route in navigator.path.reversed() {
            switch route {
            case .trip(let id), .stop(let id, _): return models.buildModel(for: id)
            default: continue
            }
        }
        return nil
    }

    // MARK: Ready

    /// The screen `-IterPanel` asked for has what it draws: the results, the card, the trip's rows.
    private var isReady: Bool {
        switch navigator.top {
        case .results?: models.find.phase == .finished
        case .place?: models.find.card != nil
        case .trip?: openTrip?.rows.isEmpty == false
        default: true
        }
    }

    /// Says so when the window has its content: the rig's `content-ready` line (`scripts/shot-mac.sh` waits for it), and the smoke run's
    /// `smoke: ready` with its quit (`-IterSmokeQuitAfter`), which the old window's `SmokeRun` gives the old shell.
    func announceReady(app: AppShell) async {
        let clock = ContinuousClock()
        let deadline = clock.now + SmokeRun.loadTimeout
        while !isReady, clock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        #if DEBUG || ITER_RIG
        openRequestedStop()
        #endif
        let trips = models.library.trips
        let panel = models.container.options.panel?.rawValue ?? "home"
        #if DEBUG || ITER_RIG
        LaunchTimer.contentReady(detail: "panel=\(panel) trips=\(trips.count) results=\(models.find.rows.count)")
        #endif
        guard let quitAfter = app.smoke.quitAfter, app.smokeState == .idle else { return }
        guard isReady else { SmokeRun.fail(app, "the window did not finish loading in \(SmokeRun.loadTimeout.components.seconds) s"); return }
        let stops = openTrip?.stops.count ?? trips.reduce(0) { $0 + $1.stopCount }
        SmokeRun.emit(SmokeRun.readyLine(trips: trips.count, stops: stops, route: panel))
        app.smokeState = .ready
        try? await Task.sleep(for: .seconds(quitAfter))
        NSApp.terminate(nil)
    }

    #if DEBUG || ITER_RIG
    /// `-IterOpenStop N` (the render copy's, for the one picture no other switch reaches): the open trip's Nth stop, 1-based, with its card
    /// pushed in the inspector. A stop row asks the navigator only, so the stop's place is selected here.
    private func openRequestedStop() {
        let arguments = models.container.options.arguments
        guard let i = arguments.firstIndex(of: "-IterOpenStop"), i + 1 < arguments.count, let n = Int(arguments[i + 1]),
              let trip = openTrip, trip.stops.indices.contains(n - 1), let place = models.library.place(id: trip.stops[n - 1].placeID) else { return }
        models.find.selectPlace(place)
        navigator.showStop(trip: trip.tripID, stop: trip.stops[n - 1].id)
    }
    #endif
}
