import SwiftUI
import IterFeatures
import IterMap
import IterModel
import IterUI

/// The window's one map, under the toolbar, the sidebar and the inspector (DESIGN.md 1.4, 3.1), and the loop that keeps its layers and
/// first camera in step with the models. The map is made by the session's controller on first use and handed back after that, so the
/// panel, the card and the inspector never make another.
struct Shell2Map: View {
    let shell: Shell2
    @Environment(\.locale) private var locale

    var body: some View {
        IterMapView(session: shell.session, extensions: IterMapStandard.extensions())
            .ignoresSafeArea()
            .task { await keepLayersCurrent() }
    }

    /// Writes `MapSession.layers` whenever a model the map draws changes, and runs the two camera rules that frame what arrived:
    /// a search's results (3.6 rule 2) and a trip that has opened (rule 6). Selection both ways and the rest of 3.6 are phase 2's.
    private func keepLayersCurrent() async {
        let session = shell.session, models = shell.models, locale = locale
        session.firstLaunch(storedRegion: nil, userLocation: models.container.location.current)
        let layers = Observations {
            ModelLayers.layers(find: models.find, library: models.library, trip: shell.openTrip, symbol: { LightText.symbol($0) },
                               time: { TimeText.time($0, in: $1, locale: locale) })
        }
        for await new in layers {
            let old = session.layers
            guard new != old else { continue }
            session.layers = new
            // A camera command waits for the map to have a size and the shell to have given it its insets: it is framed inside them.
            while session.viewport.isEmpty || session.insets == .zero { try? await Task.sleep(for: .milliseconds(20)) }
            if let trip = new.trip, trip.tripID != old.trip?.tripID {
                session.tripOpened()
            } else if !new.results.isEmpty, Set(new.results.map(\.placeID)) != Set(old.results.map(\.placeID)) {
                session.searchSubmitted()
            }
        }
    }
}
