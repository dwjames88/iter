import SwiftUI
import IterFeatures
import IterModel
import IterSky
import IterUI

/// Add Stop for one day (DESIGN 2.5): a Search… row, then the saved places, nearest to where the day starts from first, each with its compact score for that day. One view for
/// both presentations, the pushed page (compact) and the popover over the row (regular). Tapping a place adds it as the day's last stop and closes the list; Search… leaves it
/// for the map search, so a place that is not saved is added from its card (Add to Trip).
struct AddStopPage: View {
    /// What the list says when it has no rows: nothing saved, or nothing saved that the words match.
    enum Empty: Equatable { case noSavedPlaces, noMatches }

    let models: PanelModels
    let tripID: UUID
    let day: Int
    let presentation: AddStopPresentation

    @State private var query: String
    @State private var list: BuildAddStopList
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    init(models: PanelModels, tripID: UUID, day: Int, presentation: AddStopPresentation, query: String = "") {
        self.models = models
        self.tripID = tripID
        self.day = day
        self.presentation = presentation
        _query = State(initialValue: query)
        _list = State(initialValue: models.buildModel(for: tripID).addStopList(forDay: day, query: query))
    }

    private var model: BuildModel { models.buildModel(for: tripID) }
    private var actions: TripEditActions { TripEditActions(models: models, tripID: tripID) }

    static func emptyKind(candidates: Int, query: String) -> Empty? {
        guard candidates == 0 else { return nil }
        return query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .noSavedPlaces : .noMatches
    }

    var body: some View {
        VStack(spacing: 0) {
            if presentation == .popover {
                Text("Add Stop").font(IterFont.headline).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, PanelMetrics.margin).padding(.top, 14).padding(.bottom, 8)
            }
            filterField
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    searchRow
                    RowDivider()
                    PanelSectionHeader(title: String(localized: "Saved Places", locale: locale)).padding(.top, 12)
                    if let anchor = list.anchorName, !list.candidates.isEmpty {
                        Text("Nearest to \(anchor) first").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                            .padding(.horizontal, PanelMetrics.margin).padding(.bottom, 4)
                    }
                    content
                }
            }
        }
        .onAppear {
            model.requestAddStopScores(forDay: day)
            refresh()
        }
        .onChange(of: query) { refresh() }
        // The forecasts arrive a moment after the list opens: the scores fill in.
        .task {
            for _ in 0..<5 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                refresh()
            }
        }
    }

    private var filterField: some View {
        TextField(text: $query, prompt: Text("Search Saved Places")) { Text("Search Saved Places") }
            .textFieldStyle(.roundedBorder)
            .padding(.horizontal, PanelMetrics.margin)
            .padding(.vertical, 8)
            .iterProbe("addStop.field")
    }

    private var searchRow: some View {
        Button {
            actions.searchMap(query: query, day: day, from: presentation)
            if presentation == .popover { dismiss() }
        } label: {
            Label(String(localized: "Search…", locale: locale), systemImage: "magnifyingglass")
                .font(IterFont.body)
                .frame(maxWidth: .infinity, minHeight: PanelMetrics.target, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panelRowMargins()
        .iterProbe("addStop.search")
    }

    @ViewBuilder private var content: some View {
        switch Self.emptyKind(candidates: list.candidates.count, query: query) {
        case .noSavedPlaces?:
            ContentUnavailableView {
                Label(String(localized: "No Saved Places", locale: locale), systemImage: "mappin.slash")
            } description: {
                Text("Places you save appear here.")
            }
            .iterProbe("addStop.empty")
        case .noMatches?:
            ContentUnavailableView.search(text: query).iterProbe("addStop.noMatches")
        case nil:
            ForEach(list.candidates) { candidate in
                row(candidate)
                RowDivider(afterPlaceRow: true)
            }
        }
    }

    private func row(_ c: BuildAddCandidate) -> some View {
        HStack(spacing: 0) {
            PlaceRowView(name: c.place.name, detail: detail(c).map { PlaceRowView.Detail($0) }, symbol: CategorySymbol.symbol(c.place.category), chip: chip(c),
                         style: .phone, action: { add(c) })
            // A slot of its own on every row, so the chips line up whether or not the place is already on the day.
            Image(systemName: "checkmark").font(IterFont.subheadline.weight(.semibold)).foregroundStyle(IterText.secondary).opacity(c.isOnDay ? 1 : 0)
                .frame(width: 20).accessibilityHidden(true)
        }
        .panelRowMargins()
        .accessibilityLabel(Text("Add \(c.place.name)"))
        .accessibilityValue(c.isOnDay ? Text("Added") : Text(verbatim: ""))
        .iterProbe("addStop.row.\(c.id)")
    }

    private func detail(_ c: BuildAddCandidate) -> String? {
        let place = c.place
        guard let meters = c.distanceMeters else { return place.locality.isEmpty ? nil : place.locality }
        // The distance first: where the line is cut it is the locality that loses its end, not the figure the list is ordered by.
        let distance = TimeText.distance(meters: meters, locale: locale)
        return place.locality.isEmpty ? distance : "\(distance) · \(place.locality)"
    }

    private func chip(_ c: BuildAddCandidate) -> PlaceRowView.Chip? {
        guard let w = c.window else { return nil }
        return PlaceRowView.Chip(kind: w.kind, time: w.start, zone: c.place.timeZone, score: w.score, state: w.score == nil ? [.loading] : [],
                                 band: w.score.flatMap { PanelMapping.band(LightBand(score: $0)) })
    }

    private func add(_ c: BuildAddCandidate) {
        guard actions.add(c.place, day: day, from: presentation) != nil else { return }
        if presentation == .popover { dismiss() }
    }

    private func refresh() {
        let next = model.addStopList(forDay: day, query: query)
        if next != list { list = next }
    }
}

/// The Add Stop trigger and its presentation in one place: a control (the timeline's Add Stop row, the empty trip's Add Stop button) gets `open`, which pushes the page on the
/// compact layout and shows the popover from the control on the regular ones. The choice is the size class, so no layout names a platform.
struct AddStopHost<Content: View>: View {
    let models: PanelModels
    let tripID: UUID
    let day: Int
    @ViewBuilder var content: (_ open: @escaping () -> Void) -> Content

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showsPopover = false

    var body: some View {
        content {
            if TripEditActions(models: models, tripID: tripID).beginAddStop(day: day, sizeClass: sizeClass) == .popover { showsPopover = true }
        }
        .popover(isPresented: $showsPopover) {
            AddStopPage(models: models, tripID: tripID, day: day, presentation: .popover)
                .frame(width: PanelMetrics.addStopPopover.width, height: PanelMetrics.addStopPopover.height)
        }
    }
}
