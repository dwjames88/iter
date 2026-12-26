import SwiftUI
import IterFeatures
import IterModel
import IterSky
import IterSources
import IterUI

/// Results (DESIGN 2.3; the sidebar of wireframe 09): the header, the window and day chips with the kind filters, the rows, and the foot (on the Mac only what did not answer).
/// Every row is scored on one shared window, judged at the search area (`FindModel.resolvedScoreTarget`), so every chip shows the window
/// and day the two chips above the list name. The order is `FindModel`'s: set once after a bounded wait, and a later score moves nothing:
/// it shows Sort Now in the header. This view only draws that and asks the model to change the target, the sort or the filters.
///
/// On the Mac the window, the day and the kinds are three small system menus that fit the sidebar at its narrowest (240 pt), where the phone and the iPad scroll a line of chips.
public struct ResultsView: View {
    let models: PanelModels
    var detent: PanelDetent = .large

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.panelPresentation) private var presentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsSources = false
    @State private var picksDate = false
    @State private var pickedDate = Date()

    public init(models: PanelModels, detent: PanelDetent = .large) {
        self.models = models
        self.detent = detent
    }

    private var find: FindModel { models.find }
    private var navigator: AppNavigator { models.navigator }
    private var isRunning: Bool {
        switch find.phase {
        case .lookingUp, .discovering: true
        case .idle, .finished, .failed, .cancelled: false
        }
    }

    public var body: some View {
        if detent != .small {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        PanelStateNotes(models: models).padding(.horizontal, Self.rowMargin)
                        header
                        chips
                        content
                        if !find.rows.isEmpty { foot.padding(.top, 12) }
                    }
                    .padding(.bottom, 24)
                }
                // A pin tapped on the map selects its row, and the list brings it into view (DESIGN 2.3).
                .onChange(of: find.selectedID) { _, id in if let id { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) } } }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear { reportVisible() }
            .onChange(of: find.rows.map(\.id)) { _, _ in reportVisible() }
            .onChange(of: find.isOrderStale) { _, stale in
                if stale { AccessibilityNotification.Announcement(String(localized: "Sort now. Scores have changed since the list was ordered.", locale: locale)).post() }
            }
        }
    }

    private func reportVisible() { find.setVisibleResults(Set(find.rows.map(\.id))) }

    // MARK: Header

    /// "2 Places", or "Searching…" while nothing has come; nothing at all over a search that found nothing or failed (a count of 0 there
    /// says less than the state under it).
    private var countTitle: String? {
        if isRunning, find.rows.isEmpty { return String(localized: "Searching…", locale: locale) }
        return find.rows.isEmpty ? nil : InflectedCount.places(find.rows.count, locale: locale).localizedCapitalized
    }

    private var progressLine: String? {
        guard isRunning, find.progress.total > 0 else { return nil }
        return String(localized: "Searching… \(find.progress.done) of \(find.progress.total) sources", locale: locale)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            // The count, then the area: the area is dropped first when space runs out, and shortened at the tail before that.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { countText; areaText }
                countText
            }
            Spacer(minLength: 4)
            if find.isOrderStale, find.sortPhase == .sorted { sortNow }
            sortMenu
            sourcesButton
        }
        .padding(.leading, Self.rowMargin).padding(.trailing, PanelMetrics.margin)   // the Mac's 4 pt between the two keep "Canyonlands" beside the count at 260
        .frame(minHeight: PanelMetrics.target)
    }

    @ViewBuilder private var countText: some View {
        if let title = progressLine ?? countTitle {
            Text(title).font(IterFont.headline).foregroundStyle(IterText.primary).lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader).iterProbe("results.count")
        }
    }

    @ViewBuilder private var areaText: some View {
        if let name = find.area?.name, progressLine == nil, countTitle != nil {
            Text(name).font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(1).truncationMode(.tail)
        }
    }

    /// Sort Now: shown only while the order is stale, leading the Sort menu, so no row moves to make room for it. A bordered capsule, small,
    /// no tint, with a 44 pt touch area on iOS.
    private var sortNow: some View {
        Button { find.sortNow() } label: { Label(String(localized: "Sort Now", locale: locale), systemImage: "arrow.up.arrow.down").font(IterFont.footnoteSemibold) }
            .buttonStyle(PanelCapsuleStyle())
            .fixedSize()
            .transition(.opacity)
            .accessibilityLabel(String(localized: "Sort now. Scores have changed since the list was ordered.", locale: locale))
    }

    private func sortName(_ sort: FindSort) -> String {
        switch sort {
        case .bestLight: String(localized: "Best Light", locale: locale)
        case .nearest: String(localized: "Nearest", locale: locale)
        case .shortestDrive: String(localized: "Shortest Drive", locale: locale)
        }
    }

    private var sortMenu: some View {
        Menu {
            ForEach(FindSort.allCases, id: \.self) { sort in
                Button { find.sort = sort } label: {
                    if find.sort == sort { Label(sortName(sort), systemImage: "checkmark") } else { Text(sortName(sort)) }
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down").font(IterFont.subheadline).foregroundStyle(IterText.primary)
                .frame(minWidth: PanelMetrics.target, minHeight: PanelMetrics.target).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(String(localized: "Sort", locale: locale))
    }

    /// Rows are separated by a hairline on the phone; the Mac's sidebar rows are closer and have none.
    private var usesDividers: Bool { PlaceRowView.Style.platform == .phone }
    private var downSources: [SourceChip] { find.chips.filter { $0.state == .down } }
    /// Every source that was asked failed: the Sources button carries the warning, as it does for one that is down.
    private var noSourceAnswered: Bool { if case .failed = find.phase { true } else { false } }

    private var sourcesButton: some View {
        Button { showsSources = true } label: {
            HStack(spacing: 4) {
                if !downSources.isEmpty || noSourceAnswered { Image(systemName: "exclamationmark.triangle").foregroundStyle(IterTone.warning).accessibilityHidden(true) }
                Text("Sources")
            }
            .font(IterFont.subheadline).foregroundStyle(IterText.primary)
            .frame(minHeight: PanelMetrics.target).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .popover(isPresented: $showsSources) { SourcesPopover(models: models).presentationCompactAdaptation(.popover) }
    }

    // MARK: Chips

    private var resolved: ResolvedScoreTarget? { find.resolvedScoreTarget }

    private var windowChipLabel: (name: String, symbol: String?) {
        if let kind = resolved?.window {
            #if os(macOS)
            return (LightText.name(kind).localizedCapitalized, LightText.symbol(kind))   // the title of a system menu: "Golden Hour"
            #else
            return (LightText.name(kind), LightText.symbol(kind))
            #endif
        }
        return (String(localized: "Own Window", locale: locale), nil)
    }

    private var dayChipLabel: String {
        guard let r = resolved, let day = r.day, let offset = r.dayOffset else { return String(localized: "Next", locale: locale) }
        switch offset {
        case 0: return String(localized: "Today", locale: locale)
        case 1: return String(localized: "Tomorrow", locale: locale)
        default: return TimeText.dateLine(day, today: models.library.today, locale: locale)
        }
    }

    #if os(macOS)
    /// The filters on one line: the window, the day, and one Kinds menu with a check for each kind that is on. They are not scrolled, so none is off the sidebar's edge: where the line is too
    /// narrow for the labels whole, a date loses its weekday, then the window its symbol.
    private var chips: some View {
        datePopover(ViewThatFits(in: .horizontal) {
            filterLine(day: dayChipLabel, showsSymbol: true)
            filterLine(day: shortDayLabel, showsSymbol: true)
            filterLine(day: shortDayLabel, showsSymbol: false)
        })
        .iterProbe("results.filters")
        .padding(.leading, Self.rowMargin).padding(.trailing, PanelMetrics.margin)
        .frame(maxWidth: .infinity, minHeight: PanelMetrics.target, alignment: .leading)
        .padding(.bottom, find.rows.isEmpty ? 0 : 4)   // the first row's selection stands clear of the capsules
    }

    private func filterLine(day: String, showsSymbol: Bool) -> some View {
        HStack(spacing: 4) {   // 8 as drawn: a bezel stands 2 pt inside its button
            windowMenu(showsSymbol: showsSymbol).iterProbe("results.window")
            dayMenu(day).iterProbe("results.day")
            if !find.kindFilters.isEmpty { kindsMenu.iterProbe("results.kinds") }
        }
    }

    /// The day of a picked date without its weekday ("Dec 10"), for a line too narrow for "Thu, Dec 10".
    private var shortDayLabel: String {
        guard let day = resolved?.day, let offset = resolved?.dayOffset, !(0...1).contains(offset) else { return dayChipLabel }
        return RowText.tripStartShort(day, today: models.library.today, locale: locale)
    }

    /// "Kinds", or "Kinds · 2" while two of them narrow the rows, so a list that is filtered says so with the menu closed.
    static func kindsTitle(_ filters: [KindFilter], locale: Locale) -> String {
        let on = filters.count { $0.isOn }
        let title = String(localized: "Kinds", locale: locale, comment: "The menu of Results' kind filters on the Mac")
        return on == 0 ? title : "\(title) · \(on.formatted(.number.locale(locale)))"
    }

    private var kindsMenu: some View {
        Menu {
            ForEach(find.kindFilters) { filter in
                Toggle("\(filter.title) \(filter.count.formatted(.number.locale(locale)))", isOn: Binding(get: { filter.isOn }, set: { _ in find.toggleKind(filter.kind) }))
            }
        } label: { Text(Self.kindsTitle(find.kindFilters, locale: locale)) }
        .resultsFilterStyle()
    }
    #else
    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                windowChip
                dayChip
                ForEach(find.kindFilters) { filter in
                    Button { find.toggleKind(filter.kind) } label: { Text("\(filter.title) \(filter.count.formatted(.number.locale(locale)))") }
                        .buttonStyle(PanelChipStyle(isSelected: filter.isOn))
                        .accessibilityAddTraits(filter.isOn ? [.isSelected] : [])
                }
            }
            .padding(.horizontal, PanelMetrics.margin)
        }
        .scrollClipDisabled()
        .frame(minHeight: PanelMetrics.target)
    }

    private var windowChip: some View { windowMenu(showsSymbol: true) }
    private var dayChip: some View { datePopover(dayMenu(dayChipLabel)) }
    #endif

    private func windowMenu(showsSymbol: Bool) -> some View {
        let label = windowChipLabel
        let current = find.scoreTarget.window
        return Menu {
            windowItem(String(localized: "Next Light", locale: locale), .nextLight, current)
            windowItem(LightText.menuName(.goldenMorning), .kind(.goldenMorning), current)
            windowItem(String(localized: "Golden Hour", locale: locale), .kind(.goldenEvening), current)
            windowItem(LightText.menuName(.blueMorning), .kind(.blueMorning), current)
            windowItem(LightText.menuName(.blueEvening), .kind(.blueEvening), current)
            windowItem(LightText.menuName(.night), .kind(.night), current)
            windowItem(String(localized: "Each Place's Own", locale: locale), .placesOwn, current)
        } label: {
            HStack(spacing: 6) {
                if showsSymbol, let symbol = label.symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(label.name)
            }
        }
        .resultsFilterStyle()
        .accessibilityLabel(String(localized: "Window, \(label.name)", locale: locale))
    }

    private func windowItem(_ title: String, _ window: FindScoreTarget.Window, _ current: FindScoreTarget.Window) -> some View {
        Button { find.scoreTarget.window = window } label: {
            if current == window { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    private func dayMenu(_ title: String) -> some View {
        let current = find.scoreTarget.day
        return Menu {
            dayItem(String(localized: "Next", locale: locale), .next, current)
            dayItem(String(localized: "Today", locale: locale), .today, current)
            dayItem(String(localized: "Tomorrow", locale: locale), .tomorrow, current)
            Button(String(localized: "Pick a Date…", locale: locale)) { picksDate = true }
        } label: {
            Text(title)
        }
        .resultsFilterStyle()
        .accessibilityLabel(String(localized: "Day, \(dayChipLabel)", locale: locale))
    }

    /// Pick a Date's calendar, from the day's chip (on the Mac from the line of filters, which is redrawn when the date changes its width).
    private func datePopover(_ control: some View) -> some View {
        control.popover(isPresented: $picksDate) {
            DatePicker(String(localized: "Date", locale: locale), selection: $pickedDate, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden()
                .padding(PanelMetrics.margin).presentationCompactAdaptation(.popover)
                .onChange(of: pickedDate) { _, date in
                    find.scoreTarget.day = .date(LocalDay(date, in: models.deviceZone))
                    picksDate = false
                }
        }
    }

    private func dayItem(_ title: String, _ day: FindScoreTarget.Day, _ current: FindScoreTarget.Day) -> some View {
        Button { find.scoreTarget.day = day } label: {
            if current == day { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    // MARK: Rows and states

    @ViewBuilder private var content: some View {
        switch find.phase {
        case .failed(let text) where find.rows.isEmpty:
            allFailed(text)
        case .idle, .lookingUp, .discovering, .finished, .cancelled, .failed:
            if find.rows.isEmpty {
                if isRunning { placeholders } else { noResults }
            } else {
                rows
            }
        }
    }

    /// The rows' third line counts the sources that found the place, on the phone and the iPad; the Mac's popover does.
    private var countsSources: Bool { PlaceRowView.Style.platform == .phone }

    /// The margin of a row, and the leading one of the lines over and under the rows, so the page has one left edge. The Mac's is wider than the other pages' by what the selection needs around
    /// a row: its fill is 10 pt from the sidebar's edges.
    static var rowMargin: CGFloat {
        #if os(macOS)
        10 + PlaceRowView.selectionOutset
        #else
        PanelMetrics.margin
        #endif
    }

    /// Whether a row says its score's day under the chip: on the Mac only when it is not the day the filter names; on the phone and the iPad always.
    static func showsDayWord(_ score: FindScore?, filterDay: LocalDay?) -> Bool {
        #if os(macOS)
        filterDay == nil || score?.day != filterDay
        #else
        true
        #endif
    }

    private var rows: some View {
        ForEach(find.rows) { row in
            PlaceRowView(
                name: row.name,
                figure: PanelMapping.figure(row.drive),
                detail: PanelMapping.resultDetail(row, countsSources: countsSources, locale: locale),
                symbol: PanelMapping.symbol(kinds: row.kinds),
                chip: row.score.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale) },
                style: .platform,
                isSelected: find.selectedID == row.id,
                showsDayWord: Self.showsDayWord(row.score, filterDay: resolved?.day),
                action: { open(row) })
                .padding(.horizontal, Self.rowMargin)
                .id(row.id)
            if usesDividers { RowDivider(afterPlaceRow: true) }
        }
    }

    private func open(_ row: FindRow) {
        find.select(row.id)
        if let card = find.card { navigator.showPlace(card.place.id) }
    }

    /// Searching, nothing yet: three placeholder rows of the real row's size.
    private var placeholders: some View {
        ForEach(0..<3, id: \.self) { _ in
            PlaceRowView(name: "Placeholder name", figure: PlaceRowView.Figure(seconds: 1800, isRouted: false),
                         detail: PlaceRowView.Detail(countsSources ? "Placeholder · 1 source" : "Placeholder"), symbol: .system("mappin"), chip: PanelMapping.placeholderChip, style: .platform)
                .padding(.horizontal, Self.rowMargin)
                .redacted(reason: .placeholder)
                .accessibilityHidden(true)
            if usesDividers { RowDivider(afterPlaceRow: true) }
        }
    }

    private var noResults: some View {
        ContentUnavailableView {
            Label {
                Text("No Results for “\(find.text)”")
            } icon: {
                Image(systemName: "magnifyingglass")
            }
        } description: {
            Text("Search This Area, or ask Iter.")
        } actions: {
            Button("Search This Area") { find.searchHere() }.buttonStyle(PanelCapsuleStyle())
            Button("Ask Iter") { find.askIter() }.buttonStyle(PanelCapsuleStyle())
        }
        .padding(.top, 16)
    }

    private func allFailed(_ text: String) -> some View {
        ContentUnavailableView {
            Label {
                Text("Search could not reach its sources")
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
        } description: {
            Text(text)
        } actions: {
            Button("Try Again") { find.submit() }.buttonStyle(PanelCapsuleStyle())
        }
        .padding(.top, 16)
    }

    // MARK: Foot

    #if os(macOS)
    /// The Mac's page ends with its rows, and says under them only what went wrong: a source that did not answer. What the phone's foot says of a search that went well is in the Sources popover.
    @ViewBuilder private var foot: some View {
        if !downSources.isEmpty { VStack(alignment: .leading, spacing: 8) { downLines }.padding(.horizontal, Self.rowMargin) }
    }
    #else
    /// "Scores for", "Forecast" and "Searched" on one aligned column (`footnote`).
    private var foot: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline).accessibilityHidden(true)
            ResultsFactsGrid(facts: ResultsFacts(models: models, locale: locale).all)
            downLines
        }
        .padding(.horizontal, PanelMetrics.margin)
    }
    #endif

    private var downLines: some View {
        ForEach(downSources) { chip in
            StatusLabel(.didNotAnswer(source: chip.name), size: .footnote, locale: locale)
        }
    }
}

/// What a search was scored for, on which forecast, and what it asked: the foot of Results on the phone and the iPad, and the end of the Sources popover on the Mac.
@MainActor struct ResultsFacts {
    struct Fact: Equatable, Identifiable {
        var label: String
        var value: String
        var id: String { label }
    }

    let models: PanelModels
    let locale: Locale

    private var find: FindModel { models.find }

    /// The facts that are known, in order.
    var all: [Fact] {
        [scoresFor.map { Fact(label: String(localized: "Scores for", locale: locale), value: $0) },
         forecast.map { Fact(label: String(localized: "Forecast", locale: locale), value: $0) },
         searched.map { Fact(label: String(localized: "Searched", locale: locale), value: $0) }].compactMap { $0 }
    }

    /// "Sunrise tomorrow, Tue, Dec 8", and " · GMT−7" when the area's zone is a guess.
    private var scoresFor: String? {
        guard let r = find.resolvedScoreTarget else { return nil }
        guard let kind = r.window, let day = r.day else { return String(localized: "Each place's own window", locale: locale) }
        let today = models.library.today
        var text = "\(LightText.name(kind)) \(TimeText.dayWord(day, today: today, isNight: kind == .night, locale: locale)), \(TimeText.dateLine(day, today: today, locale: locale))"
        if r.zoneIsEstimate, let id = r.zoneIdentifier, let zone = TimeZone(identifier: id), let start = find.rows.compactMap(\.score).first?.start {
            text += " · " + TimeText.gmtOffset(zone, at: start)
        }
        return text
    }

    /// "Sample data · just now": the forecast source behind the first score and its age.
    private var forecast: String? {
        guard let s = find.rows.compactMap(\.score).first(where: { $0.source != nil && $0.asOf != nil }), let source = s.source, let at = s.asOf else { return nil }
        return DataText.sourceLine(source: ConditionsModel.catalogueName(source), run: nil, fetchedAt: at, now: models.now, in: s.timeZone, locale: locale)
    }

    /// "3 sources in 2 s".
    private var searched: String? {
        switch find.phase {
        case .lookingUp, .discovering: return nil
        case .idle, .finished, .failed, .cancelled: break
        }
        guard find.progress.total > 0 else { return nil }
        return PanelMapping.searched(sources: find.progress.total, elapsed: find.progress.elapsed, locale: locale)
    }
}

/// The facts on one aligned column (`footnote`).
struct ResultsFactsGrid: View {
    let facts: [ResultsFacts.Fact]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 4) {
            ForEach(facts) { fact in
                GridRow {
                    Text(fact.label).font(IterFont.footnote).foregroundStyle(IterText.secondary).gridColumnAlignment(.leading)
                    Text(fact.value).font(IterFont.footnote.weight(.semibold)).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
                        .gridColumnAlignment(.leading)
                }
            }
        }
    }
}

private extension View {
    /// How a filter of Results is drawn: the Panel's chip on the phone and the iPad; on the Mac a small capsule, the system's bordered button.
    func resultsFilterStyle() -> some View {
        #if os(macOS)
        menuStyle(.button).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small).menuIndicator(.hidden)
        #else
        menuStyle(.button).buttonStyle(PanelChipStyle()).menuIndicator(.hidden)
        #endif
    }
}

/// The Sources popover (DESIGN 2.3): one row per source of the run, its name, its state word and count, and the reason when it was not asked
/// or did not answer. A source of military origin carries the shield and the engine's origin label (DESIGN 6.5). On the Mac it ends with the search's facts (`ResultsFacts`), which
/// have no foot of the page there.
struct SourcesPopover: View {
    let models: PanelModels
    @Environment(\.locale) private var locale

    /// The facts under the sources: none on the phone and the iPad, whose page has them at its foot.
    var facts: [ResultsFacts.Fact] {
        #if os(macOS)
        ResultsFacts(models: models, locale: locale).all
        #else
        []
        #endif
    }

    private func descriptor(_ id: SourceID) -> SourceDescriptor? { models.container.sources.first { $0.id == id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sources").font(IterFont.headline).accessibilityAddTraits(.isHeader)
            ForEach(models.find.chips) { chip in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        if descriptor(chip.sourceID)?.origin.tier == .military { Image(systemName: "shield.lefthalf.filled").accessibilityHidden(true) }
                        Text(chip.name).font(IterFont.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text(stateWord(chip.state)).font(IterFont.subheadline).foregroundStyle(IterText.secondary)
                    }
                    if let reason = chip.reason { Text(reason).font(IterFont.footnote).foregroundStyle(IterText.secondary) }
                }
                .accessibilityElement(children: .combine)
            }
            if !facts.isEmpty {
                Divider()
                ResultsFactsGrid(facts: facts)
            }
        }
        .padding(16)
        .frame(minWidth: 280, maxWidth: 360, alignment: .leading)
    }

    private func stateWord(_ state: SourceChipState) -> String {
        switch state {
        case .searching: String(localized: "Searching", locale: locale)
        case .slow: String(localized: "Slow", locale: locale)
        case .found(let n): n.formatted(.number.locale(locale))
        case .empty: String(localized: "None", locale: locale)
        case .down: String(localized: "Did not answer", locale: locale)
        case .unavailable: String(localized: "Not set up", locale: locale)
        case .skipped: String(localized: "Skipped", locale: locale)
        }
    }
}
