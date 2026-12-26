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
            tripLine(name: t.name, start: RowText.tripStartShort(t.startDay, today: library.today, locale: locale).asStandaloneValue)
            .contentShape(Rectangle())
            // The trip's actions, under the pointer's right button (the Mac has no round More button): the iPhone's trip More menu, with a divider before Delete.
            .contextMenu { SidebarTripMenu(models: models, trip: t.id) }
        }
        .tag(SidebarItem.trip(t.id))
    }

    /// A trip's name with its start trailing. The name is not cut to make room for the start: in a sidebar too narrow for both whole (240 pt), the start leaves the row and VoiceOver still reads
    /// it. A name too long for a row of its own is shortened at the tail, with the start beside it.
    private func tripLine(name: String, start: String) -> some View {
        let title = Label { Text(name).lineLimit(1).iterProbe("sidebar.trip.\(name)") } icon: { Image(systemName: "map") }
        let line = HStack(spacing: 8) {
            title
            Spacer(minLength: 0)
            Text(start).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).iterProbe("sidebar.start.\(name)")
        }
        return ViewThatFits(in: .horizontal) {
            line
            title.accessibilityValue(start).frame(maxWidth: .infinity, alignment: .leading)
            line
        }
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
                    placeLine(name: row.name, line: row.score.map { PanelMapping.dayTimeLine($0, now: models.now, locale: locale) } ?? row.locality,
                              spoken: row.score.map { PanelMapping.windowLine($0, now: models.now, locale: locale) },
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

    /// A saved place: its name over the day and time of its window, with the compact score chip trailing (DESIGN 2.1), whose symbol names the window. VoiceOver reads `spoken`, the whole
    /// sentence ("Sunrise 7:24 AM tomorrow"). A place with no score has its locality.
    private func placeLine(name: String, line: String?, spoken: String? = nil, chip: PlaceRowView.Chip?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).lineLimit(1).truncationMode(.tail).iterProbe("sidebar.place.\(name)")
                if let line {
                    Text(line).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).accessibilityLabel(spoken ?? line).iterProbe("sidebar.line.\(name)")
                }
            }
            Spacer(minLength: 4)
            if let chip { ScoreChip(chip, size: .compact) }
        }
        .accessibilityElement(children: .combine)
    }

    private func reportVisible() { library.setVisiblePlaces(Set(visiblePlaces.map(\.id))) }

    // MARK: Recents

    /// The system insets a sidebar's rows this much more than its section headers at the trailing edge, so "Clear" ends where the counts and the chips over it end.
    private static let headerTrailing: CGFloat = 14

    @ViewBuilder private var recentsSection: some View {
        let entries = models.recents.entries
        if !entries.isEmpty {
            Section {
                ForEach(entries) { entry in
                    Button {
                        models.find.text = entry.text
                        navigator.beginSearch()
                    } label: {
                        Label { Text(entry.text).minimumScaleFactor(0.9).iterProbe("sidebar.recent.\(entry.text)") } icon: { Image(systemName: "clock") }.lineLimit(1)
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
                        .padding(.trailing, Self.headerTrailing)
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

// MARK: - A trip's actions on the Mac (right-click on its row, the Trip menu)

/// The actions of a trip's More menu as the Mac's sidebar menu and Trip menu run them: Duplicate, Move to Folder (the folders and "No Folder") and Delete, which asks first. They are
/// `TripMenuActions`, the iPhone's own, so each is the library's edit as one undo step ("Duplicate Trip", "Move Trips", "Delete Trip") and Delete closes the trip it deletes.
@MainActor public struct SidebarTripActions {
    private let actions: TripMenuActions

    public init(models: PanelModels, tripID: UUID) { actions = TripMenuActions(models: models, tripID: tripID) }

    /// The words of the menu, the iPhone's.
    public static var duplicateTitle: String { TripMenuActions.Words.duplicate }
    public static var moveToFolderTitle: String { TripMenuActions.Words.moveToFolder }
    public static var deleteTitle: String { TripMenuActions.Words.delete }
    public static var noFolderTitle: String { TripMenuActions.Words.noFolder }

    /// The folders a trip can be filed in, in the library's order, and the one it is in now (nil: none).
    public var folders: [FolderRow] { actions.folders }
    public var currentFolder: UUID? { actions.currentFolder }

    @discardableResult public func duplicate() -> UUID? { actions.duplicate() }
    @discardableResult public func move(toFolder folder: UUID?) -> Bool { actions.move(toFolder: folder) }
    /// Delete: the window asks first (`View.tripDeleteConfirmation(models:)`).
    public func requestDelete() { actions.requestDelete() }
    /// The confirmation's Delete Trip: the trip closes if it is the open one (the window shows no trip), then goes with its stops; one undo step, "Delete Trip". False for a trip that is gone.
    @discardableResult public func delete() -> Bool { actions.delete() }
    /// The confirmation's Cancel: nothing is deleted.
    public func cancelDelete() { actions.cancelDelete() }
    public var tripName: String { actions.tripName }
}

/// What a trip's context menu in the sidebar holds, in order: the iPhone trip More menu's items (Trip Settings… where it can open, Duplicate, Move to Folder, Delete), with a divider
/// before the destructive one. One list for the view and the tests.
enum SidebarTripMenuEntry: Equatable {
    case item(PanelTripMenuItems.Item)
    case divider

    static func entries(hasTripSettings: Bool, locale: Locale) -> [SidebarTripMenuEntry] {
        PanelTripMenuItems.items(hasTripSettings: hasTripSettings, locale: locale).flatMap { item -> [SidebarTripMenuEntry] in
            item.kind == .delete ? [.divider, .item(item)] : [.item(item)]
        }
    }
}

/// The context menu of a trip row.
struct SidebarTripMenu: View {
    let models: PanelModels
    let trip: UUID

    @Environment(\.locale) private var locale

    var body: some View {
        let settings = PanelTripMenuItems.opener(models: models, trip: trip)
        let actions = SidebarTripActions(models: models, tripID: trip)
        ForEach(Array(SidebarTripMenuEntry.entries(hasTripSettings: settings != nil, locale: locale).enumerated()), id: \.offset) { _, entry in
            switch entry {
            case .divider:
                Divider()
            case .item(let item):
                switch item.kind {
                case .tripSettings: Button(item.title, systemImage: item.symbol) { settings?() }
                case .duplicate: Button(item.title, systemImage: item.symbol) { actions.duplicate() }
                case .moveToFolder: TripMoveToFolderMenu(actions: actions, symbol: item.symbol)
                case .delete: Button(item.title, systemImage: item.symbol, role: .destructive) { actions.requestDelete() }
                }
            }
        }
    }
}

/// Move to Folder: "No Folder" and the folders by name, a check on the trip's own. In a context menu it carries the iPhone's symbol (`symbol`); in the menu bar none.
public struct TripMoveToFolderMenu: View {
    let actions: SidebarTripActions
    let symbol: String?

    public init(actions: SidebarTripActions, symbol: String? = nil) {
        self.actions = actions
        self.symbol = symbol
    }

    public var body: some View {
        let current = actions.currentFolder
        Menu {
            choice(SidebarTripActions.noFolderTitle, isCurrent: current == nil) { actions.move(toFolder: nil) }
            ForEach(actions.folders) { folder in
                choice(folder.name, isCurrent: current == folder.id) { actions.move(toFolder: folder.id) }
            }
        } label: {
            if let symbol { Label(SidebarTripActions.moveToFolderTitle, systemImage: symbol) } else { Text(SidebarTripActions.moveToFolderTitle) }
        }
    }

    private func choice(_ title: String, isCurrent: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { if isCurrent { Label(title, systemImage: "checkmark") } else { Text(title) } }
    }
}

// MARK: - Delete's confirmation, for the whole window

public extension View {
    /// The confirmation of a trip's Delete, for any trip the window asked about (a sidebar row's menu, the Trip menu): "Delete “<name>”?" with Delete Trip (destructive) and Cancel, the iPhone's
    /// own. Drawn once by the window, so it shows whether or not the sidebar or the trip's page does.
    func tripDeleteConfirmation(models: PanelModels) -> some View { modifier(WindowTripDeleteConfirmation(models: models)) }
}

struct WindowTripDeleteConfirmation: ViewModifier {
    let models: PanelModels
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        let asked = models.navigator.tripDeleteRequest
        let actions = asked.map { SidebarTripActions(models: models, tripID: $0) }
        content.confirmationDialog(TripMenuActions.Words.deleteTitle(actions?.tripName ?? ""),
                                   isPresented: Binding(get: { asked != nil }, set: { if !$0 { actions?.cancelDelete() } }),
                                   titleVisibility: .visible) {
            Button(TripMenuActions.Words.deleteTrip, role: .destructive) { actions?.delete() }
            Button(String(localized: "Cancel", locale: locale), role: .cancel) { actions?.cancelDelete() }
        }
    }
}
