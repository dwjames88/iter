import IterFeatures
import IterUI
import SwiftUI

/// Start place's choices, pushed on Trip Settings' stack (2.13, R12-7): "None: the first stop", the trip's places, the saved places, each
/// a tap that chooses it and comes back, the chosen one checked; then Current Location and Search…, each only when the host gives it.
/// While one is awaited its row shows the house's spinner and the rest of the sheet stays in use; a place it gives is chosen and the page
/// comes back, nothing changes when it gives none. Leaving the page drops the wait.
struct StartPlaceChooser: View {
    enum Finding: Hashable { case currentLocation, search }

    let places: [TripSettingsValues.Folder]
    let chosen: UUID?
    let onChoose: (UUID?) -> Void
    let useCurrentLocation: (@MainActor () async -> UUID?)?
    let searchStartPlace: (@MainActor () async -> UUID?)?
    @State private var finding: Finding?
    @State private var filter = ""
    @Environment(\.dismiss) private var dismiss

    init(places: [TripSettingsValues.Folder], chosen: UUID?, onChoose: @escaping (UUID?) -> Void,
         useCurrentLocation: (@MainActor () async -> UUID?)? = nil, searchStartPlace: (@MainActor () async -> UUID?)? = nil) {
        self.places = places
        self.chosen = chosen
        self.onChoose = onChoose
        self.useCurrentLocation = useCurrentLocation
        self.searchStartPlace = searchStartPlace
    }

    /// The rows the filter leaves: every row, None first, with no words typed; with words, only the places whose name holds them, the way the
    /// system matches (case and accents aside), and no None row. Pure, so it is not the view's main actor's.
    nonisolated static func visible(_ places: [TripSettingsValues.Folder], filter: String) -> [TripSettingsValues.Folder] {
        let words = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return places }
        return places.filter { $0.id != nil && $0.name.localizedStandardContains(words) }
    }

    var body: some View {
        let shown = Self.visible(places, filter: filter)
        Form {
            if places.contains(where: { $0.id != nil }) {
                Section {
                    TextField(CostsWords.filterStartPlaces, text: $filter)
                        .autocorrectionDisabled()
                        .iterProbe("chooser.filter")
                }
            }
            Section {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, place in
                    Button {
                        onChoose(place.id)
                        dismiss()
                    } label: { ChosenRow(isChosen: place.id == chosen) { Text(place.name).foregroundStyle(IterText.primary) } }
                    .buttonStyle(.plain)
                    .environment(\.iterProbePrefix, "chooser.row.\(index).")
                    .iterProbe("chooser.row.\(index)")
                }
                if shown.isEmpty { ContentUnavailableView.search(text: filter).iterProbe("chooser.noMatches") }
            }
            if useCurrentLocation != nil || searchStartPlace != nil {
                Section {
                    if useCurrentLocation != nil { find(.currentLocation, CostsWords.currentLocation).iterProbe("chooser.currentLocation") }
                    if searchStartPlace != nil { find(.search, CostsWords.searchPlaces).iterProbe("chooser.search") }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(CostsWords.startPlaceRow)
        .task(id: finding) {
            guard let finding, let find = finding == .currentLocation ? useCurrentLocation : searchStartPlace else { return }
            let id = await find()
            guard !Task.isCancelled else { return }
            self.finding = nil
            if let id {
                onChoose(id)
                dismiss()
            }
        }
    }

    private func find(_ kind: Finding, _ title: String) -> some View {
        Button { finding = kind } label: {
            HStack(spacing: IterSpace.md) {
                Text(title)
                Spacer(minLength: IterSpace.md)
                if finding == kind { ProgressView().controlSize(.small) }
            }
            .frame(minHeight: IterSize.hitTargetPlatform)
            .contentShape(.rect)
        }
        .disabled(finding != nil)
    }
}

/// The Garage's rows as a chooser, pushed on its host's stack: Trip Settings' (2.13, R12-6), or the trip's own for a screen that chooses the
/// trip's vehicle at once. A tap on a row CHOOSES the vehicle (`onChoose`) and comes back (in the Garage proper a tap edits); the chosen
/// vehicle carries the checkmark. It holds nothing of its host: rows, choice and actions are given. Each row's own visible Edit button
/// (the word, with the context menu and the swipe as accelerators) and Add Vehicle under the rows open the Garage's pages when the host
/// gives them. Rows, Edit, Add Vehicle and the empty state are the Garage's own, so the two screens cannot drift.
struct VehicleChooser: View {
    let rows: [GarageRowValue]
    let chosen: UUID?
    let onChoose: (UUID) -> Void
    let onAddVehicle: (() -> Void)?
    let onEditVehicle: ((UUID) -> Void)?
    @Environment(\.dismiss) private var dismiss

    init(rows: [GarageRowValue], chosen: UUID?, onChoose: @escaping (UUID) -> Void, onAddVehicle: (() -> Void)? = nil,
         onEditVehicle: ((UUID) -> Void)? = nil) {
        self.rows = rows
        self.chosen = chosen
        self.onChoose = onChoose
        self.onAddVehicle = onAddVehicle
        self.onEditVehicle = onEditVehicle
    }

    var body: some View {
        Group {
            if rows.isEmpty {
                GarageEmptyState(onAdd: onAddVehicle).iterProbe("chooser.empty")
            } else {
                Form {
                    Section {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            self.row(row)
                                .environment(\.iterProbePrefix, "chooser.row.\(index).")
                                .iterProbe("chooser.row.\(index)")
                        }
                    }
                    if let onAddVehicle {
                        Section { GarageAddButton(onAdd: onAddVehicle) }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .navigationTitle(CostsWords.vehicleRow)
    }

    /// The vehicle the choice takes when the Garage's pages close: one just added from the chooser (he added it to use it; the first one,
    /// with an empty Garage, too; R12-6); not one edited or deleted, and nothing after Cancel. Trip Settings' and the standalone chooser's
    /// one rule.
    static func vehicleToChoose(adding: Bool, saved: UUID?) -> UUID? { adding ? saved : nil }

    /// The chosen row is read as selected; the others are plain rows.
    static func traits(isChosen: Bool) -> AccessibilityTraits { isChosen ? .isSelected : [] }

    /// The choose button and, beside it (not inside its label, so a list row keeps the two taps apart), the Garage's Edit button, read as
    /// "Edit" and the vehicle's name; each target the control's own label, at least the platform's minimum.
    private func row(_ row: GarageRowValue) -> some View {
        let isChosen = row.id == chosen
        return HStack(spacing: IterSpace.sm) {
            Button {
                onChoose(row.id)
                dismiss()
            } label: {
                GarageRowContent(row) {
                    if isChosen {
                        Image(systemName: "checkmark").font(IterFont.headline).foregroundStyle(.tint).accessibilityHidden(true).iterProbe("check")
                    }
                }
                .iterProbe("choose")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.spoken)
            .accessibilityAddTraits(Self.traits(isChosen: isChosen))
            if let onEditVehicle { GarageEditButton(row: row) { onEditVehicle(row.id) } }
        }
        .contextMenu { edit(row) }
        .swipeActions(edge: .trailing) { edit(row) }
    }

    @ViewBuilder private func edit(_ row: GarageRowValue) -> some View {
        if let onEditVehicle { Button(CostsWords.editVehicle, systemImage: "pencil") { onEditVehicle(row.id) } }
    }
}

/// A start place's row: its name and, on the one chosen, a checkmark; one element with the selected trait.
private struct ChosenRow<Content: View>: View {
    let isChosen: Bool
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: IterSpace.md) {
            content
            Spacer(minLength: IterSpace.md)
            if isChosen {
                Image(systemName: "checkmark").font(IterFont.headline).foregroundStyle(.tint).accessibilityHidden(true).iterProbe("check")
            }
        }
        .frame(minHeight: IterSize.hitTargetPlatform)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
