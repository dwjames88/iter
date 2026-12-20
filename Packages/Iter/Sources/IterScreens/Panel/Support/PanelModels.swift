import Foundation
import Observation
import IterFeatures
import IterGoActivity
import IterModel

/// What the panel's screens read, in one place the shells build once per window (DESIGN 1.1: the panel's owner is `AppNavigator`; the
/// models behind it are Find, Library, Build per trip, Conditions per place, and the Go snapshot). Every screen is bound read-only to
/// these in sample mode: a screen shows what the model holds and asks the navigator or the model to move; it keeps no state of its own
/// that a number depends on. Nothing here reads the wall clock: `now` is the container's clock, which is fixed with `-IterNow`.
///
/// The Build and Conditions models are made on first use and kept, so a screen that comes back (Back from a place card to its trip)
/// finds the model it left, with its drives and scores already in.
@MainActor @Observable
public final class PanelModels {
    public let container: AppContainer
    public let navigator: AppNavigator
    public let find: FindModel
    public let library: LibraryModel
    public let recents: RecentSearches
    /// The Go tray's snapshot: `GoSample.<case>` for `-IterGoSample`, else whatever the Go engine last published (phase 2).
    public var goSnapshot: GoSnapshot?
    /// There is no network. Set by the shell from its path monitor; the screens show the offline row and the stale marks.
    public var isOffline = false
    /// The device's own zone: a place whose clock reads differently at that instant says so beside its time (DESIGN 4.1).
    public let deviceZone: TimeZone

    @ObservationIgnored var builds: [UUID: BuildModel] = [:]
    @ObservationIgnored var conditions: [UUID: ConditionsModel] = [:]

    public init(container: AppContainer, navigator: AppNavigator, find: FindModel? = nil, library: LibraryModel? = nil,
                recents: RecentSearches? = nil, deviceZone: TimeZone = .autoupdatingCurrent, goSnapshot: GoSnapshot? = nil) {
        self.container = container
        self.navigator = navigator
        let recents = recents ?? container.makeRecentSearches()
        self.recents = recents
        self.find = find ?? container.makeFindModel(recents: recents)
        self.library = library ?? container.makeLibraryModel(timeZone: deviceZone)
        self.deviceZone = deviceZone
        self.goSnapshot = goSnapshot ?? Self.sampleGo(container.options)
    }

    /// The container's clock.
    public var now: Date { container.now() }
    public var isSample: Bool { container.dataMode == .sample }

    /// `-IterGoSample <case>`: `GoSample.<case>.snapshot(now: renderNow)`; nil without the switch or for a name that is not a case.
    public static func sampleGo(_ options: LaunchOptions) -> GoSnapshot? {
        guard let name = options.goSample, let sample = GoSample(rawValue: name) else { return nil }
        return sample.snapshot(now: sample.renderNow)
    }

    /// The Go tray's clock: the sample's own moment while a sample shows, else the container's.
    public var goNow: Date {
        if let name = container.options.goSample, let sample = GoSample(rawValue: name) { return sample.renderNow }
        return now
    }

    public func buildModel(for tripID: UUID) -> BuildModel {
        if let m = builds[tripID] { return m }
        let m = container.makeBuildModel(tripID: tripID)
        builds[tripID] = m
        return m
    }

    public func conditionsModel(for place: Place) -> ConditionsModel {
        if let m = conditions[place.id] { return m }
        let m = container.makeConditionsModel(place: place)
        conditions[place.id] = m
        return m
    }

    /// The card's modules show the window its chip names: that day and that kind of window, until the user chooses another cell of the week
    /// (a card opened from Results is scored on the results' shared window, which need not be the place's own).
    func follow(_ conditions: ConditionsModel) {
        guard let score = find.cardScore, conditions.selectedWindow == nil else { return }
        if let cell = conditions.week.lazy.flatMap(\.cells).first(where: { $0.day == score.day && $0.kind == score.kind }) { conditions.select(cell) }
        else { conditions.select(day: score.day) }
    }

    /// The place a `.place(id)` level shows: the Find card's place when it is that one, else the saved place of that id, selected
    /// into Find so the card, the score and the pin are the same ones.
    public func openPlace(_ id: UUID) {
        if find.card?.place.id == id { return }
        if let place = library.place(id: id) { find.selectPlace(place) }
    }
}
