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

    /// Writes `MapSession.layers` whenever a model the map draws changes, and runs the camera rules that frame what arrived: a search's
    /// results (3.6 rule 2), a trip that has opened (rule 6), and Go starting (rule 13: you and the next stop, with the next stop
    /// selected; R4: on every platform). Selection both ways, Go's following and the rest of 3.6 are phase 2's.
    private func keepLayersCurrent() async {
        let session = shell.session, models = shell.models, navigator = shell.navigator, locale = locale
        session.firstLaunch(storedRegion: nil, userLocation: models.container.location.current)
        var framedSearch: Int?
        let layers = Observations {
            ModelLayers.layers(find: models.find, library: models.library, trip: shell.openTrip,
                               go: navigator.root == .go ? models.goSnapshot : nil, symbol: { LightText.symbol($0) },
                               time: { TimeText.time($0, in: $1, locale: locale) })
        }
        for await new in layers {
            let old = session.layers
            guard new != old else { continue }
            session.layers = new
            if let go = new.go, let stop = new.trip?.stops.first {
                guard old.go == nil else { continue }
                session.select(.stop(tripID: stop.tripID, stopID: stop.stopID), from: .panel)
                session.goStarted()
                if let you = go.you { session.goPositionChanged(you: you, nextStop: go.nextStop, now: models.goNow) }
            } else if old.go != nil {
                session.goEnded()
                session.clearSelection()
            } else if let trip = new.trip, trip.tripID != old.trip?.tripID {
                session.tripOpened()
            } else if !new.results.isEmpty {
                // A search is framed once, whatever its results contain: the session is told which search these belong to, so another
                // query is framed after a gesture even when its results hold the last ones, and the same query's results arriving one
                // at a time (or again) are one framing (MAP-PERF.md, "the search's identity").
                let search = models.find.searchIdentity
                if search != framedSearch || Set(new.results.map(\.placeID)) != Set(old.results.map(\.placeID)) {
                    framedSearch = search
                    session.searchSubmitted(search: search)
                }
            }
        }
    }
}
