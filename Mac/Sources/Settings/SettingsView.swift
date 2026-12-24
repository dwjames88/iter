import SwiftUI
import IterFeatures

/// The Settings window's tabs, by name, so a command can open one.
enum SettingsTab: Hashable { case general, garage, search, sources, keys, updates }

/// The tab the Settings window shows: set by whatever opens the window on a tab (the Garage).
@MainActor @Observable
final class SettingsTabSelection {
    var tab: SettingsTab = .general
}

/// The Settings scene: five panes, each a grouped form of system controls.
struct SettingsView: View {
    let shell: AppShell

    /// The Garage pane is for a container that has the one costs store.
    static func showsGarage(for container: AppContainer) -> Bool { container.costsStore != nil }

    var body: some View {
        @Bindable var selection = shell.settingsTab
        return TabView(selection: $selection.tab) {
            Tab("General", systemImage: "gearshape", value: SettingsTab.general) { GeneralSettingsPane(model: shell.settings) }
            // The Garage is shown only while the container has a costs store (a sample in-memory container): a live one has none until its saved store arrives.
            if Self.showsGarage(for: shell.container) {
                Tab("Garage", systemImage: "car", value: SettingsTab.garage) { GarageSettingsPane(container: shell.container) }
            }
            Tab("Search", systemImage: "magnifyingglass", value: SettingsTab.search) { SearchSettingsPane(model: shell.settings) }
            Tab("Sources & Credits", systemImage: "books.vertical", value: SettingsTab.sources) { SourcesSettingsPane(model: shell.settings) }
            Tab("Keys", systemImage: "key", value: SettingsTab.keys) { KeysSettingsPane(model: shell.settings) }
            Tab("Updates", systemImage: "arrow.down.circle", value: SettingsTab.updates) { UpdatesSettingsPane(controller: shell.updates) }
        }
        .frame(width: 600, height: 560)
        .scenePadding()
    }
}

/// Settings ▸ General.
struct GeneralSettingsPane: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Picker("Map Style", selection: $model.mapStyle) {
                    ForEach(SettingsModel.mapStyles, id: \.id) { Text($0.title).tag($0.id) }
                }
                Toggle("Show Daylight", isOn: $model.showDaylight)
            } header: {
                Text("Map")
            } footer: {
                Text("Daylight shades the night side of the globe when the map is zoomed out.")
            }
        }
        .formStyle(.grouped)
    }
}
