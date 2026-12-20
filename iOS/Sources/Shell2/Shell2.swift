import SwiftUI
import IterFeatures
import IterModel
import IterScreens

/// What the new iOS shell owns once per window (DESIGN.md 1.1): the panel's models over one navigator, and the one map session. The
/// views read it; nothing here draws. `-IterShell new` shows `Shell2Root`, which builds one of these from the app's container.
@MainActor
final class Shell2 {
    let models: PanelModels
    let session = MapSession()
    var navigator: AppNavigator { models.navigator }

    init(container: AppContainer) {
        models = PanelModels(container: container, navigator: AppNavigator())
        applyLaunch(container.options)
    }

    /// `-IterPanel`, `-IterSheetDetent` and `-IterFindQuery`: the panel's state at launch (a place card is the first saved place).
    /// Without `-IterPanel` it launches at Home, medium (1.2).
    private func applyLaunch(_ options: LaunchOptions) {
        let state = options.panel ?? .home
        let library = models.library
        if let query = options.findQuery, [.suggest, .results, .place].contains(state) {
            models.find.text = query
            if state != .suggest { models.find.submit() }
        }
        navigator.apply(state, detent: options.sheetDetent, hasQuery: options.findQuery != nil,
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
}

/// The root of `-IterShell new`: the phone or the pad layout of the same models, with the launch clock format applied.
struct Shell2Root: View {
    let old: IOSShell
    /// Made once, when the window first appears: SwiftUI may rebuild this struct often, and a second `Shell2` would run the launch
    /// switches (a search) a second time.
    @State private var shell: Shell2?
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if let shell {
            Group {
                switch ShellLayout.resolve(isPad: UIDevice.current.userInterfaceIdiom == .pad, horizontalSizeClass: sizeClass) {
                case .phone: PhoneShell2(shell: shell)
                case .pad: PadShell2(shell: shell)
                }
            }
            .environment(\.locale, clockLocale(shell.models.container.options))
            .task {
                #if DEBUG || ITER_RIG
                IOSRig.rootAppeared(old)   // the rig's content-ready line (Rig/), read from the old shell's own find and trip
                #endif
            }
        } else {
            Color.clear.onAppear { shell = Shell2(container: old.container) }
        }
    }

    /// `-IterClock 12|24`: the same units, the other clock (the panel's tests do the same).
    private func clockLocale(_ options: LaunchOptions) -> Locale {
        switch options.clock {
        case .twelveHour?: Locale(identifier: "en_US")
        case .twentyFourHour?: Locale(identifier: "en_US@hours=h23")
        case nil: .autoupdatingCurrent
        }
    }
}
