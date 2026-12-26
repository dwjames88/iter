import SwiftUI
import IterFeatures
import IterMap
import IterModel
import IterUI

/// The window's one map, under everything (DESIGN.md 1.2 to 1.4, 3.1), and the loop that keeps its layers and first camera in step with
/// the models. The map is made by the session's controller on first use and handed back after that, so the panel, the sheet, the card and
/// the inspector never make another. A camera command sent before the map has a size and the shell its insets is held by `MapSession`.
public struct Shell2Map: View {
    let shell: Shell2
    @Environment(\.locale) private var locale

    public init(shell: Shell2) { self.shell = shell }

    public var body: some View {
        IterMapView(session: shell.session, extensions: IterMapStandard.extensions())
            .ignoresSafeArea()
            .task { await keepLayersCurrent() }
            .task { await keepStopSelected() }
    }

    /// The stop the panel has open is the map's selected stop (DESIGN 2.5: "selecting a stop row selects its plate on the map"): the plate
    /// is drawn selected and the pin revealed as 3.6 rule 3 says (the row was chosen in the panel), and the selection goes when the stop's
    /// card is closed. It leaves alone a selection it did not make, such as Go's next stop. A stop's card is in the stop's stack (the
    /// inspector's, by kind), on the phone as on the Mac.
    private func keepStopSelected() async {
        let session = shell.session, navigator = shell.navigator
        var mine: MapSelection?
        for await top in Observations({ navigator.split.inspector.last }) {
            if case .stop(let trip, let stop)? = top {
                let selection = MapSelection.stop(tripID: trip, stopID: stop)
                mine = selection
                session.select(selection, from: .panel)
            } else if let selection = mine {
                if session.selection == selection { session.clearSelection() }
                mine = nil
            }
        }
    }

    /// What the map draws now, from the shell's models. On the Mac the trip's overview is about every day, so while it is the content column's root page no day is the active one and every day's
    /// route and stops are drawn as the active day's are (`TripLayer.activeDay` nil); a day chosen dims the others. Go draws its own leg and is left alone.
    static func layers(of shell: Shell2, locale: Locale) -> MapLayers {
        let models = shell.models, go = shell.navigator.root == .go ? models.goSnapshot : nil
        let layers = ModelLayers.layers(find: models.find, library: models.library, trip: shell.openTrip, go: go, symbol: { LightText.symbol($0) },
                                        time: { TimeText.time($0, in: $1, locale: locale) })
        #if os(macOS)
        guard layers.go == nil, shell.tripPage == .overview else { return layers }
        var everyDay = layers
        everyDay.trip?.activeDay = nil
        return everyDay
        #else
        return layers
        #endif
    }

    /// Writes `MapSession.layers` whenever a model the map draws changes, and runs the camera rules that frame what arrived: a search's
    /// results (3.6 rule 2), a trip that has opened (rule 6), and Go starting (rule 13: you and the next stop, with the next stop
    /// selected; R4: on every platform). Selection both ways, Go's following and the rest of 3.6 are phase 2's.
    private func keepLayersCurrent() async {
        let session = shell.session, models = shell.models, locale = locale
        session.firstLaunch(storedRegion: nil, userLocation: models.container.location.current)
        let layers = Observations { Self.layers(of: shell, locale: locale) }
        for await new in layers {
            let old = session.layers
            guard new != old else { continue }
            session.layers = new
            // Results are framed when they are the news of the change. While Go runs, as it ends, or as a trip opens in the same change they
            // are only noted: data arriving never moves the map (3.6), so a search made during Go is not framed when Go ends. Which search
            // was framed is the session's to know (`MapSession.searchSubmitted(search:)`); the shell only says which one these belong to.
            let tripOpening = new.trip != nil && new.trip?.tripID != old.trip?.tripID
            if !new.results.isEmpty {
                let search = models.find.searchIdentity
                if new.go == nil, old.go == nil, !tripOpening { session.searchSubmitted(search: search) } else { session.searchNoted(search: search) }
            }
            if let go = new.go, let stop = new.trip?.stops.first {
                guard old.go == nil else { continue }
                session.select(.stop(tripID: stop.tripID, stopID: stop.stopID), from: .panel)
                session.goStarted()
                if let you = go.you { session.goPositionChanged(you: you, nextStop: go.nextStop, now: models.goNow) }
            } else if old.go != nil {
                session.goEnded()
                session.clearSelection()
            } else if tripOpening {
                session.tripOpened()
            }
        }
    }
}
