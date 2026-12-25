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
            filterField.wholePoints()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    searchRow.wholePoints().overlay(alignment: .bottom) { divider(afterPlaceRow: false).frame(height: 1, alignment: .top) }
                    VStack(alignment: .leading, spacing: 0) {
                        PanelSectionHeader(title: String(localized: "Saved Places", locale: locale)).padding(.top, presentation == .popover ? 4 : 12)
                        if let anchor = list.anchorName, !list.candidates.isEmpty {
                            Text("Nearest to \(anchor) first").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                                .padding(.horizontal, PanelMetrics.margin).padding(.bottom, presentation == .popover ? 0 : 4)
                        }
                    }
                    .wholePoints()
                    content
                }
            }
        }
        .onAppear {
            model.requestAddStopScores(forDay: day)
            refresh()
        }
        .onChange(of: query) { refresh() }
        // The forecasts arrive after the list opens: the scores fill in as they do, and the watching stops when none is left to come.
        .task {
            for _ in 0..<30 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                refresh()
                if !Self.scoresPending(list) { return }
            }
        }
    }

    /// The hairline under a row, drawn over the row's own last point (the line is its top half) so that it does not add to the row's height and starts on a whole point, where a line
    /// half a point high is drawn: a render that snaps to whole points loses it at half a point (seen, 25 Dec: the line under every other row). After a place row it starts at the text (the page's circle), in the
    /// popover, whose rows have no circle, at the margin.
    @ViewBuilder private func divider(afterPlaceRow: Bool, id: UUID? = nil) -> some View {
        if presentation == .popover {
            Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline).padding(.horizontal, PanelMetrics.margin).accessibilityHidden(true)
                .iterProbe(id.map { "addStop.divider.\($0)" } ?? "addStop.divider.search")
        } else {
            RowDivider(afterPlaceRow: afterPlaceRow).iterProbe(id.map { "addStop.divider.\($0)" } ?? "addStop.divider.search")
        }
    }

    private var filterField: some View {
        TextField(text: $query, prompt: Text("Search Saved Places")) { Text("Search Saved Places") }
            .textFieldStyle(.roundedBorder)
            .padding(.horizontal, PanelMetrics.margin)
            // The popover is 440 pt for a list of 64 pt rows: its field and header sit closer, so the sixth place begins in view and the list reads as one that scrolls.
            .padding(.top, presentation == .popover ? 6 : 8).padding(.bottom, presentation == .popover ? 2 : 8)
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
                row(candidate).wholePoints().overlay(alignment: .bottom) { divider(afterPlaceRow: true, id: candidate.id).frame(height: 1, alignment: .top) }
            }
        }
    }

    /// A place whose light window has no score yet: its forecast has not come.
    static func scoresPending(_ list: BuildAddStopList) -> Bool { list.candidates.contains { $0.window != nil && $0.window?.score == nil } }

    /// The kit's row for the page: the phone's. For the popover it is the Mac's (DESIGN's bracketed sizes), on the iPad as on the Mac.
    static func rowStyle(for presentation: AddStopPresentation) -> PlaceRowView.Style { presentation == .popover ? .sidebar : .phone }

    private func row(_ c: BuildAddCandidate) -> some View {
        HStack(spacing: 0) {
            PlaceRowView(name: c.place.name, detail: Self.detailText(for: c, anchorPlaceID: list.anchorPlaceID, locale: locale).map { PlaceRowView.Detail($0) },
                         symbol: CategorySymbol.symbol(c.place.category), chip: chip(c), style: Self.rowStyle(for: presentation), action: { add(c) })
                .environment(\.iterProbePrefix, "addStop.row.\(c.id).")
            // A slot of its own on every row, so the chips line up whether or not the place is already on the day.
            Image(systemName: "checkmark").font(IterFont.subheadline.weight(.semibold)).foregroundStyle(IterText.secondary).opacity(c.isOnDay ? 1 : 0)
                .frame(width: 20).accessibilityHidden(true)
        }
        .panelRowMargins()
        .accessibilityLabel(Text("Add \(c.place.name)"))
        .accessibilityValue(c.isOnDay ? Text("Added") : Text(verbatim: ""))
        .iterProbe("addStop.row.\(c.id)")
    }

    /// The row's second line: the distance from where the list is measured, then the locality. The distance leads, so where the line is cut it is the
    /// locality that loses its end, never the figure the list is ordered by. The place the list is measured from has no distance from itself.
    static func detailText(for c: BuildAddCandidate, anchorPlaceID: UUID?, locale: Locale) -> String? {
        let place = c.place
        guard let meters = c.distanceMeters, place.id != anchorPlaceID else { return place.locality.isEmpty ? nil : place.locality }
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
            // No title of its own (DESIGN 2.5 starts at the filter field); VoiceOver still names it.
            AddStopPage(models: models, tripID: tripID, day: day, presentation: .popover)
                .frame(width: PanelMetrics.addStopPopover.width, height: PanelMetrics.addStopPopover.height)
                .accessibilityElement(children: .contain).accessibilityLabel(Text("Add Stop"))
        }
    }
}

// MARK: - Whole points

/// A block of the list that is a whole number of points high. The rows' own heights come from text and chips and so end in fractions; a hairline drawn at the foot of each lands
/// between two pixels for some rows and on one for others, and the line is there under one row and gone under the next. With every block whole, every divider sits at the same
/// place in a pixel, so it is drawn alike under every row.
private struct WholePoints: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(proposal)
        return CGSize(width: size.width, height: size.height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

private extension View {
    func wholePoints() -> some View { WholePoints { self } }
}
