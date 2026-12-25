import SwiftUI
import IterCosts
import IterFeatures
import IterModel
import IterUI

/// A row of the Mac sidebar that can be the selection (DESIGN 1.4, REVIEW-12 section C): a trip, one of its days, or a saved place. The sidebar highlights what is selected, so the
/// level of the hierarchy the user is on is always visible; the window turns a selection into what the content column shows.
public enum SidebarItem: Hashable, Sendable {
    /// The trip's overview page.
    case trip(UUID)
    /// One day of a trip: the day's page. Only the open trip shows its days.
    case day(trip: UUID, day: Int)
    /// A saved place: its card.
    case place(UUID)
}

/// The Library as the Mac's sidebar draws it (DESIGN 1.4, 2.1; REVIEW-12 section C): the system's sidebar `List`, with Trips (each opening to its days, each day with its miles),
/// Saved Places and Recents, and the empty library's own state. It replaces Home's hand-drawn rows on the Mac; the iPhone and the iPad keep `HomeView`. A selection is a trip, a day or
/// a place; what each selection does is the shell's (`selection`'s setter). Rows that are not selections (Recents, Show All, a folder) are plain buttons.
public struct SidebarLibrary: View {
    let models: PanelModels
    /// What is selected, and what choosing a row does: both the shell's.
    @Binding var selection: SidebarItem?

    @Environment(\.locale) private var locale
    @State private var showsAllPlaces = false
    @State private var openFolders: Set<UUID> = []

    public init(models: PanelModels, selection: Binding<SidebarItem?>) {
        self.models = models
        _selection = selection
    }

    private var library: LibraryModel { models.library }
    private var navigator: AppNavigator { models.navigator }
    private var isEmptyLibrary: Bool { library.savedPlaces.isEmpty && library.trips.isEmpty && library.tripFolders.isEmpty }

    public var body: some View {
        List(selection: $selection) {
            if models.isSample || models.isOffline { PanelStateNotes(models: models).listRowInsets(EdgeInsets()).selectionDisabled() }
            if isEmptyLibrary {
                emptyState.selectionDisabled()
            } else {
                tripsSection
                placesSection
            }
            recentsSection
        }
        .listStyle(.sidebar)
        .onAppear(perform: reportVisible)
        .onChange(of: library.homePlaces.map(\.id)) { _, _ in reportVisible() }
        .onChange(of: showsAllPlaces) { _, _ in reportVisible() }
        .accessibilityElement(children: .contain)
    }

    // MARK: Trips

    /// Trips and folders as Home lists them: trips in no folder and the folders, soonest first (a folder by its soonest trip).
    private enum TripItem: Identifiable {
        case trip(TripRow)
        case folder(FolderRow, soonest: LocalDay?, trips: [TripRow])
        var id: UUID { switch self { case .trip(let t): t.id; case .folder(let f, _, _): f.id } }
        var sortDay: LocalDay? { switch self { case .trip(let t): t.startDay; case .folder(_, let d, _): d } }
    }

    private var tripItems: [TripItem] {
        let loose = library.trips.filter { $0.folderID == nil }.map { TripItem.trip($0) }
        let folders = library.tripFolders.map { f -> TripItem in
            let inside = library.trips(in: f.id)
            return .folder(f, soonest: inside.map(\.startDay).min(), trips: inside)
        }
        let all = loose + folders
        return all.enumerated().sorted { a, b in
            switch (a.element.sortDay, b.element.sortDay) {
            case let (x?, y?): x == y ? a.offset < b.offset : x < y
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): a.offset < b.offset
            }
        }.map(\.element)
    }

    @ViewBuilder private var tripsSection: some View {
        if !tripItems.isEmpty {
            Section(String(localized: "Trips", locale: locale)) {
                ForEach(tripItems) { item in
                    switch item {
                    case .trip(let t): tripRow(t)
                    case .folder(let f, _, let trips): folderRow(f, isOpen: openFolders.contains(f.id)) { ForEach(trips) { tripRow($0) } }
                    }
                }
            }
        }
    }

    /// A trip is a disclosure row: open, it shows its days. Its triangle opens and closes the trip itself (the content column and the map follow), so a trip the user is not
    /// in shows no days, and a click on the row selects its overview.
    private func tripRow(_ t: TripRow) -> some View {
        let isOpen = navigator.split.trip == t.id
        return DisclosureGroup(isExpanded: Binding(get: { isOpen }, set: { open in
            if open { selection = .trip(t.id) } else { navigator.closeTrip() }
        })) {
            if isOpen { ForEach(dayRows(of: t)) { day in dayRow(day, in: t) } }
        } label: {
            HStack(spacing: 8) {
                Label(t.name, systemImage: "map").lineLimit(1)
                Spacer(minLength: 4)
                Text(RowText.tripStart(t.startDay, today: library.today, locale: locale)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .tag(SidebarItem.trip(t.id))
    }

    private struct DayRowValue: Identifiable {
        var index: Int
        var date: LocalDay
        var distance: String
        var id: Int { index }
    }

    /// The open trip's days with their miles, from the plan: "–" while the drives are being worked out.
    private func dayRows(of t: TripRow) -> [DayRowValue] {
        let build = models.buildModel(for: t.id)
        let unit = build.header?.distanceUnit ?? DistanceUnit(locale: locale)
        let headers = build.rows.compactMap { row -> BuildDayHeader? in if case .dayHeader(let h) = row.kind { h } else { nil } }
        return build.dayItems.map { item in
            let tenths = headers.first { $0.index == item.index }?.distanceTenths
            let text = build.isLoadingDrives || tenths == nil ? "–" : CostsText.distance(miles: tenths, kilometers: tenths, unit: unit, locale: locale)
            return DayRowValue(index: item.index, date: item.date, distance: text)
        }
    }

    private func dayRow(_ day: DayRowValue, in t: TripRow) -> some View {
        HStack(spacing: 8) {
            Text("Day \(day.index + 1)").lineLimit(1)
            Text(TimeText.weekday(day.date, locale: locale)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            Text(day.distance).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
        }
        .tag(SidebarItem.day(trip: t.id, day: day.index))
        .accessibilityElement(children: .combine)
    }

    /// A folder row that opens in place, with its count trailing.
    private func folderRow<Rows: View>(_ f: FolderRow, isOpen: Bool, @ViewBuilder rows: @escaping () -> Rows) -> some View {
        DisclosureGroup(isExpanded: Binding(get: { isOpen }, set: { open in if open { openFolders.insert(f.id) } else { openFolders.remove(f.id) } })) {
            rows()
        } label: {
            HStack(spacing: 8) {
                Label(f.name, systemImage: "folder").lineLimit(1)
                Spacer(minLength: 4)
                Text(f.count.formatted(.number.locale(locale))).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .selectionDisabled()
    }

    // MARK: Saved places

    private var visiblePlaces: [PlaceRow] { showsAllPlaces ? library.savedPlaces : Array(library.homePlaces.prefix(3)) }

    @ViewBuilder private var placesSection: some View {
        if !library.homePlaces.isEmpty {
            Section(String(localized: "Saved Places", locale: locale)) {
                ForEach(visiblePlaces) { row in
                    placeLine(name: row.name, line: row.score.map { PanelMapping.windowLine($0, now: models.now, locale: locale) } ?? row.locality,
                              chip: row.score.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale) })
                        .tag(SidebarItem.place(row.id))
                }
                ForEach(library.placeFolders) { folder in
                    folderRow(folder, isOpen: openFolders.contains(folder.id)) {
                        ForEach(library.places(in: folder.id)) { row in
                            placeLine(name: row.name, line: row.locality, chip: nil).tag(SidebarItem.place(row.id))
                        }
                    }
                }
                if library.savedPlaces.count > 3 {
                    Button { showsAllPlaces.toggle() } label: {
                        Text(showsAllPlaces ? String(localized: "Show Fewer", locale: locale) : String(localized: "Show All \(library.savedPlaces.count)", locale: locale))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .selectionDisabled()
                }
            }
        }
    }

    /// A saved place: its name over its window line, with the compact score chip trailing (DESIGN 2.1).
    private func placeLine(name: String, line: String?, chip: PlaceRowView.Chip?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).lineLimit(1).truncationMode(.tail)
                if let line { Text(line).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 4)
            if let chip { ScoreChip(chip, size: .compact) }
        }
        .accessibilityElement(children: .combine)
    }

    private func reportVisible() { library.setVisiblePlaces(Set(visiblePlaces.map(\.id))) }

    // MARK: Recents

    @ViewBuilder private var recentsSection: some View {
        let entries = models.recents.entries
        if !entries.isEmpty {
            Section {
                ForEach(entries) { entry in
                    Button {
                        models.find.text = entry.text
                        navigator.beginSearch()
                    } label: {
                        Label(entry.text, systemImage: "clock").lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .selectionDisabled()
                }
            } header: {
                HStack {
                    Text("Recents")
                    Spacer()
                    Button(String(localized: "Clear", locale: locale)) { models.recents.clear() }
                        .buttonStyle(.plain).foregroundStyle(.secondary).font(.subheadline)
                        .accessibilityLabel(String(localized: "Clear recent searches", locale: locale))
                }
            }
        }
    }

    // MARK: Empty library

    private var emptyState: some View {
        ContentUnavailableView {
            Label { Text("No trips or places yet") } icon: { Image(systemName: "map") }
        } description: {
            Text(HomeEmptyWords.description(touch: HomeEmptyWords.deviceHasTouch, locale: locale))
        } actions: {
            Button { HomeView.newTrip(navigator) } label: {
                Label(String(localized: "New Trip", locale: locale), systemImage: "plus").lineLimit(1)
            }
            .buttonStyle(.bordered)
        }
        .padding(.top, 24)
    }
}
