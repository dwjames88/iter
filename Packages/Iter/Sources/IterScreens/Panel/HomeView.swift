import SwiftUI
import IterFeatures
import IterModel
import IterUI

/// The sections of the iPhone sheet, top to bottom (DESIGN 2.1, acceptance 7): the Next Trip card, Trips (with New Trip), Saved Places,
/// Recents. A section with nothing to show is left out, except Trips while the library has anything in it: its New Trip is how a trip
/// starts, so it stays with no trips under it.
enum HomeSection: Hashable {
    case nextTrip, trips, savedPlaces, recents

    static func order(hasNextTrip: Bool, hasPlaces: Bool, hasRecents: Bool) -> [HomeSection] {
        [hasNextTrip ? .nextTrip : nil, .trips, hasPlaces ? .savedPlaces : nil, hasRecents ? .recents : nil].compactMap { $0 }
    }
}

/// Home, the Library (DESIGN 2.1; wireframes 01 to 03, and the sidebar of 10). The panel's root: the Next Trip card, Trips, Saved Places and
/// Recents under the search row, which `PanelRoot` draws above it (the trip comes first: RP4). Read-only over `LibraryModel` and `RecentSearches`: a number on it is the
/// model's, a row that has no number yet says so (a loading chip, never a 0), and a tap asks `AppNavigator` to move.
///
/// **Detents.** Small shows the top row only, so this view draws nothing there. Medium and large show the same list; the sheet decides how
/// much of it is on screen. **Presentations.** In the iPhone sheet: chips, the Next Trip card, rows of three lines. In the sidebar (Mac, iPad):
/// the same content as a list of denser rows, folders that open in place and "Show All 8".
public struct HomeView: View {
    let models: PanelModels
    var detent: PanelDetent = .large

    @Environment(\.locale) private var locale
    @Environment(\.panelPresentation) private var presentation
    @State private var showsAllPlaces = false
    @State private var openFolders: Set<UUID> = []

    public init(models: PanelModels, detent: PanelDetent = .large) {
        self.models = models
        self.detent = detent
    }

    private var library: LibraryModel { models.library }
    private var navigator: AppNavigator { models.navigator }
    private var isEmptyLibrary: Bool { library.savedPlaces.isEmpty && library.trips.isEmpty && library.tripFolders.isEmpty }

    public var body: some View {
        if detent != .small {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    stateRows
                    if presentation == .sheet { CategoryChips(onChoose: choose) }
                    if isEmptyLibrary {
                        emptyState
                    } else if presentation == .sheet {
                        sheetSections
                    } else {
                        sidebarSections
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear(perform: reportVisible)
            .onChange(of: library.homePlaces.map(\.id)) { _, _ in reportVisible() }
            .accessibilityElement(children: .contain)
        }
    }

    // MARK: Taps

    /// A category chip: fills the field with its word and searches (DESIGN 2.1). Search This Area needs the map's region, so a search
    /// from a chip runs as a typed query until the shell gives Find a viewport.
    private func choose(_ kind: FeatureKind) {
        models.find.text = CategoryChips.word(kind).lowercased()
        models.find.submit()
        navigator.showResults()
    }

    private func open(place id: UUID) {
        models.openPlace(id)
        navigator.showPlace(id)
    }

    private func reportVisible() {
        library.setVisiblePlaces(Set(visiblePlaces.map(\.id)))
    }

    // MARK: Rows to show

    private var visiblePlaces: [PlaceRow] {
        let all = library.homePlaces
        return presentation == .sheet ? Array(all.prefix(3)) : (showsAllPlaces ? library.savedPlaces : Array(all.prefix(3)))
    }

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
        // The library's own order is soonest first; a stable sort keeps it where two start the same day, and a folder with no trips goes last.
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

    // MARK: States

    private var stateRows: some View { PanelStateNotes(models: models).panelRowMargins() }

    private var emptyState: some View {
        ContentUnavailableView {
            Label {
                Text("No trips or places yet")
            } icon: {
                Image(systemName: "map")
            }
        } description: {
            Text(HomeEmptyWords.description(touch: HomeEmptyWords.deviceHasTouch, locale: locale))
        } actions: {
            Button { Self.newTrip(navigator) } label: {
                Label(String(localized: "New Trip", locale: locale), systemImage: "plus").lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(PanelChipStyle())
        }
        .padding(.top, 24)
    }

    /// New Trip: the existing request for the New Trip sheet (the shell presents it; the Place card's "New Trip…" asks the same).
    static func newTrip(_ navigator: AppNavigator) { navigator.present(.newTrip(templateID: nil, firstPlace: nil)) }

    // MARK: Sheet

    var sheetOrder: [HomeSection] {
        HomeSection.order(hasNextTrip: library.nextTrip != nil, hasPlaces: !library.homePlaces.isEmpty, hasRecents: !models.recents.entries.isEmpty)
    }

    @ViewBuilder private var sheetSections: some View {
        ForEach(sheetOrder, id: \.self) { section in
            switch section {
            case .nextTrip: nextTripCard
            case .trips: tripsSection
            case .savedPlaces: savedPlacesSection
            case .recents: recents(headerTop: 28)
            }
        }
    }

    @ViewBuilder private var nextTripCard: some View {
        if let trip = library.nextTrip {
            NextTripCard(trip: trip, start: library.nextTripStart, now: models.now, today: library.today, action: { navigator.showTrip(trip.id) })
                .padding(.horizontal, PanelMetrics.margin)
                .padding(.top, 16)
        }
    }

    @ViewBuilder private var tripsSection: some View {
        PanelSectionHeader(title: String(localized: "Trips", locale: locale), trailing: tripItems.isEmpty ? nil : String(localized: "See All", locale: locale),
                           trailingLabel: String(localized: "See all trips", locale: locale), action: { navigator.showAllTrips() },
                           capsule: .init(title: String(localized: "New Trip", locale: locale), systemImage: "plus", perform: { Self.newTrip(navigator) }))
            .padding(.top, 28)
        ForEach(Array(tripItems.prefix(3))) { item in
            tripLine(item).panelRowMargins()
            RowDivider()
        }
    }

    @ViewBuilder private var savedPlacesSection: some View {
        PanelSectionHeader(title: String(localized: "Saved Places", locale: locale), trailing: String(localized: "See All", locale: locale),
                           trailingLabel: String(localized: "See all saved places", locale: locale), action: { navigator.showAllSavedPlaces() })
            .padding(.top, 28)
        ForEach(Array(visiblePlaces.enumerated()), id: \.element.id) { _, row in
            placeRow(row).panelRowMargins()
            RowDivider(afterPlaceRow: true)
        }
    }

    private func placeRow(_ row: PlaceRow) -> some View {
        PlaceRowView(
            name: row.name,
            figure: PanelMapping.figure(row.drive),
            detail: row.locality.isEmpty ? nil : PlaceRowView.Detail(row.locality),
            symbol: CategorySymbol.symbol(row.category),
            chip: row.score.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale) },
            style: .phone,
            action: { open(place: row.id) })
    }

    @ViewBuilder private func tripLine(_ item: TripItem) -> some View {
        switch item {
        case .trip(let t):
            TripRowView(name: t.name, detail: tripDetail(t), trailing: RowText.tripStart(t.startDay, today: library.today, locale: locale),
                        style: .phone, action: { navigator.showTrip(t.id) })
        case .folder(let f, _, _):
            FolderRowView(name: f.name, detail: String(localized: "Folder · \(InflectedCount.trips(f.count, locale: locale))", locale: locale),
                          action: { navigator.showAllTrips() })
        }
    }

    private func tripDetail(_ t: TripRow) -> String {
        PanelMapping.tripLine(startDay: t.startDay, endDay: t.endDay, stops: t.stopCount, today: library.today, locale: locale)
    }

    // MARK: Recents

    @ViewBuilder private func recents(headerTop: CGFloat) -> some View {
        let entries = models.recents.entries
        if !entries.isEmpty {
            PanelSectionHeader(title: String(localized: "Recents", locale: locale), style: presentation == .sheet ? .section : .list,
                               trailing: String(localized: "Clear", locale: locale), trailingLabel: String(localized: "Clear recent searches", locale: locale),
                               action: { models.recents.clear() })
                .padding(.top, headerTop)
            ForEach(entries) { entry in
                RecentRow(title: entry.text, detail: recentDetail(entry), action: {
                    models.find.text = entry.text
                    navigator.beginSearch()
                })
                .panelRowMargins()
            }
        }
    }

    private func recentDetail(_ entry: RecentSearches.Entry) -> String? {
        let days = entry.daysAgo(now: models.now, timeZone: models.deviceZone)
        let when = TimeText.dayWord(library.today.adding(days: -days), today: library.today, locale: locale)
        guard let count = entry.resultCount else { return when }
        return "\(InflectedCount.places(count, locale: locale)) · \(when)"
    }

    // MARK: Sidebar

    @ViewBuilder private var sidebarSections: some View {
        if !tripItems.isEmpty {
            PanelSectionHeader(title: String(localized: "Trips", locale: locale), style: .list)
            ForEach(Array(tripItems.enumerated()), id: \.element.id) { index, item in
                sidebarTrip(item, isNext: index == 0 && library.nextTrip?.id == item.id)
            }
        }
        if !library.homePlaces.isEmpty {
            PanelSectionHeader(title: String(localized: "Saved Places", locale: locale), style: .list).padding(.top, 8)
            ForEach(visiblePlaces) { row in
                SidebarPlaceLine(name: row.name, line: row.score.map { PanelMapping.windowLine($0, now: models.now, locale: locale) } ?? row.locality,
                                 chip: row.score.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale) },
                                 action: { open(place: row.id) })
                    .panelRowMargins()
            }
            ForEach(library.placeFolders) { folder in
                sidebarFolder(folder, isOpen: openFolders.contains(folder.id)) {
                    ForEach(library.places(in: folder.id)) { row in
                        SidebarPlaceLine(name: row.name, line: row.locality, chip: nil, action: { open(place: row.id) }).padding(.leading, Self.folderIndent).panelRowMargins()
                    }
                }
            }
            if library.savedPlaces.count > 3 {
                Button { showsAllPlaces.toggle() } label: {
                    Text(showsAllPlaces ? String(localized: "Show Fewer", locale: locale) : String(localized: "Show All \(library.savedPlaces.count)", locale: locale))
                        .font(IterFont.body).foregroundStyle(IterText.secondary)
                        .frame(maxWidth: .infinity, minHeight: IterGrid.sidebarRowSingle, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain).panelRowMargins()
            }
        }
        recents(headerTop: 8)
    }

    /// How far a folder's rows are indented under it.
    private static let folderIndent: CGFloat = 28

    @ViewBuilder private func sidebarTrip(_ item: TripItem, isNext: Bool) -> some View {
        switch item {
        case .trip(let t):
            sidebarTripRow(t, isNext: isNext, indent: 0)
        case .folder(let f, _, let trips):
            sidebarFolder(f, isOpen: openFolders.contains(f.id), unit: { InflectedCount.trips($0, locale: locale) }) {
                ForEach(trips) { sidebarTripRow($0, isNext: false, indent: Self.folderIndent) }
            }
        }
    }

    /// A folder row that opens in place: chevron, folder symbol, name, and its count trailing (the sidebar's `DisclosureGroup`, DESIGN 2.1).
    @ViewBuilder private func sidebarFolder<Rows: View>(_ f: FolderRow, isOpen: Bool, unit: ((Int) -> String)? = nil, @ViewBuilder rows: () -> Rows) -> some View {
        Button {
            if isOpen { openFolders.remove(f.id) } else { openFolders.insert(f.id) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(IterFont.caption.weight(.semibold)).foregroundStyle(IterText.tertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12).accessibilityHidden(true)
                Image(systemName: "folder").font(IterFont.subheadline).foregroundStyle(IterText.secondary).accessibilityHidden(true)
                Text(f.name).font(IterFont.headline).foregroundStyle(IterText.primary).lineLimit(1)
                Spacer(minLength: 8)
                Text(f.count.formatted(.number.locale(locale))).font(IterFont.subheadline.monospacedDigit()).foregroundStyle(IterText.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: IterGrid.sidebarRowSingle, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panelRowMargins()
        .accessibilityLabel("\(f.name), \(unit?(f.count) ?? f.count.formatted(.number.locale(locale)))")
        .accessibilityValue(isOpen ? String(localized: "expanded", locale: locale) : String(localized: "collapsed", locale: locale))
        if isOpen { rows() }
    }

    private func sidebarTripRow(_ t: TripRow, isNext: Bool, indent: CGFloat) -> some View {
        let isOpenTrip = navigator.path.contains(.trip(t.id))
        return TripRowView(name: t.name,
                           detail: isNext ? "\(TimeText.dateRange(from: t.startDay, to: t.endDay, today: library.today, locale: locale)) · \(nextWord(t))" : nil,
                           trailing: RowText.tripStart(t.startDay, today: library.today, locale: locale),
                           style: isNext ? .sidebarNext : .sidebar, isSelected: isOpenTrip, action: { navigator.showTrip(t.id) })
            .padding(.leading, indent)
            .panelRowMargins()
    }

    /// "starts tomorrow": the next trip's second line in the sidebar.
    private func nextWord(_ t: TripRow) -> String {
        let word = RowText.tripStart(t.startDay, today: library.today, locale: locale)
        return String(localized: "starts \(word)", locale: locale, comment: "Sidebar: the next trip's second line, e.g. starts tomorrow")
    }
}
