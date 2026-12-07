import IterFeatures
import SwiftUI

/// The Map Modes menu of DESIGN.md 2.7, as a stub: one system `Menu`, no custom chooser, so no extra glass. The Map picker and
/// Labels are wired to the session; the other sections show their items disabled until the models behind them exist (phase 3).
struct MapModesMenu: View {
    @Bindable var session: MapSession
    let cell: Double

    var body: some View {
        Menu {
            Picker("Map", selection: $session.mode) {
                Text("Explore").tag(MapMode.explore)
                Text("Driving").tag(MapMode.driving)
                Text("Satellite").tag(MapMode.satellite)
            }
            .pickerStyle(.inline)

            Section("Score Pins By") {
                // Stub: wired in phase 3.
                Button("Next Window") {}.disabled(true)
                Button("Sunrise") {}.disabled(true)
                Button("Sunset") {}.disabled(true)
                Button("Night") {}.disabled(true)
            }

            Section("Show") {
                Toggle("Labels", isOn: $session.satelliteLabels).disabled(session.mode != .satellite)
                // Stub: wired in phase 3.
                Toggle("Light Direction", isOn: .constant(false)).disabled(true)
                Toggle("Daylight", isOn: .constant(false)).disabled(true)
                Toggle("Radar (United States)", isOn: .constant(false)).disabled(true)
                Toggle("Yesterday's Cloud", isOn: .constant(false)).disabled(true)
            }
        } label: {
            Image(systemName: "map")
                .frame(width: cell, height: cell)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .help("Map Modes")
        .accessibilityLabel("Map Modes")
    }
}
