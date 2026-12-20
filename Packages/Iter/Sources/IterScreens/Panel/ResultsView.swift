import SwiftUI
import IterFeatures
import IterModel
import IterSky
import IterSources
import IterUI

/// Results (DESIGN 2.3; the sidebar of wireframe 09): the header, the window and day chips with the kind filters, the rows, and the foot.
/// Every row is scored on one shared window, judged at the search area (`FindModel.resolvedScoreTarget`), so every chip shows the window
/// and day the two chips above the list name. The order is `FindModel`'s: set once after a bounded wait, and a later score moves nothing:
/// it shows Sort Now in the header. This view only draws that and asks the model to change the target, the sort or the filters.
public struct ResultsView: View {
    let models: PanelModels
    var detent: PanelDetent = .large

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.panelPresentation) private var presentation
    @State private var showsSources = false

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
    private var rowStyle: PlaceRowView.Style { .platform }

    public var body: some View {
        if detent != .small {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if models.isSample { SampleRow() }
                    if models.isOffline { OfflineRow() }
                    header
                    chips
                    content
                    if !find.rows.isEmpty { foot.padding(.top, 12) }
                }
                .padding(.bottom, 24)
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

    private var countTitle: String {
        if isRunning, find.rows.isEmpty { return String(localized: "Searching…", locale: locale) }
        return InflectedCount.places(find.rows.count, locale: locale).localizedCapitalized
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
        .padding(.horizontal, PanelMetrics.margin)
        .frame(minHeight: presentation == .sheet ? 44 : 28)
    }

    private var countText: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(progressLine ?? countTitle).font(IterFont.headline).foregroundStyle(IterText.primary).lineLimit(1).fixedSize()
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder private var areaText: some View {
        if let name = find.area?.name, progressLine == nil {
            Text(name).font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(1).truncationMode(.tail)
        }
    }

    /// Sort Now: shown only while the order is stale, leading the Sort menu, so no row moves to make room for it. A bordered capsule, small,
    /// no tint, with a 44 pt touch area on iOS.
    private var sortNow: some View {
        Button { find.sortNow() } label: {
            Label(String(localized: "Sort Now", locale: locale), systemImage: "arrow.up.arrow.down")
                .font(IterFont.footnoteSemibold).foregroundStyle(IterText.primary)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(.fill.tertiary, in: .capsule)
                .frame(minHeight: PanelMetrics.target)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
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

    private var downSources: [SourceChip] { find.chips.filter { $0.state == .down } }

    private var sourcesButton: some View {
        Button { showsSources = true } label: {
            HStack(spacing: 4) {
                if !downSources.isEmpty { Image(systemName: "exclamationmark.triangle").foregroundStyle(IterTone.warning).accessibilityHidden(true) }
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
        if let kind = resolved?.window { return (LightText.name(kind), LightText.symbol(kind)) }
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

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                windowChip
                dayChip
                ForEach(find.kindFilters) { filter in
                    Toggle(isOn: Binding(get: { filter.isOn }, set: { _ in find.toggleKind(filter.kind) })) {
                        Text("\(filter.title) \(filter.count.formatted(.number.locale(locale)))")
                    }
                    .toggleStyle(ResultsChipToggleStyle())
                }
            }
            .padding(.horizontal, PanelMetrics.margin)
        }
        .scrollClipDisabled()
        .frame(minHeight: presentation == .sheet ? 44 : 32)
    }

    private var windowChip: some View {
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
            ResultsChipLabel(text: label.name, symbol: label.symbol)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(String(localized: "Window, \(label.name)", locale: locale))
    }

    private func windowItem(_ title: String, _ window: FindScoreTarget.Window, _ current: FindScoreTarget.Window) -> some View {
        Button { find.scoreTarget.window = window } label: {
            if current == window { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    private var dayChip: some View {
        let current = find.scoreTarget.day
        return Menu {
            dayItem(String(localized: "Next", locale: locale), .next, current)
            dayItem(String(localized: "Today", locale: locale), .today, current)
            dayItem(String(localized: "Tomorrow", locale: locale), .tomorrow, current)
        } label: {
            ResultsChipLabel(text: dayChipLabel, symbol: nil)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(String(localized: "Day, \(dayChipLabel)", locale: locale))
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

    private var rows: some View {
        ForEach(find.rows) { row in
            PlaceRowView(
                name: row.name,
                figure: PanelMapping.figure(row.drive),
                detail: PlaceRowView.Detail(RowText.resultDetail(kind: row.kindsText, sourceCount: row.sourceNames.count, locale: locale),
                                            isSaved: row.isSaved, isLowConfidence: row.score?.isLowConfidence ?? false),
                symbol: PanelMapping.symbol(kinds: row.kinds, category: nil),
                chip: row.score.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale) },
                style: rowStyle,
                isSelected: find.selectedID == row.id,
                action: { open(row) })
                .panelRowMargins()
            if rowStyle == .phone { RowDivider() }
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
                         detail: PlaceRowView.Detail("Placeholder · 1 source"), symbol: .system("mappin"), style: rowStyle)
                .panelRowMargins()
                .redacted(reason: .placeholder)
                .accessibilityHidden(true)
            if rowStyle == .phone { RowDivider() }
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
            Button("Search This Area") { find.searchHere() }.buttonStyle(.bordered)
            Button("Ask Iter") { find.askIter() }.buttonStyle(.bordered)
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
            Button("Try Again") { find.submit() }.buttonStyle(.bordered)
        }
        .padding(.top, 16)
    }

    // MARK: Foot

    /// "Scores for", "Forecast" and "Searched" on one aligned column (`footnote`).
    private var foot: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline).accessibilityHidden(true)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 4) {
                if let scoresFor { footRow(String(localized: "Scores for", locale: locale), scoresFor) }
                if let forecast { footRow(String(localized: "Forecast", locale: locale), forecast) }
                if let searched { footRow(String(localized: "Searched", locale: locale), searched) }
            }
            ForEach(downSources) { chip in
                StatusLabel(.didNotAnswer(source: chip.name), size: .footnote, locale: locale)
            }
        }
        .padding(.horizontal, PanelMetrics.margin)
    }

    private func footRow(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).font(IterFont.footnote).foregroundStyle(IterText.secondary).gridColumnAlignment(.leading)
            Text(value).font(IterFont.footnote.weight(.semibold)).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
                .gridColumnAlignment(.leading)
        }
    }

    /// "Sunrise tomorrow, Tue, Dec 8", and " · GMT−7" when the area's zone is a guess.
    private var scoresFor: String? {
        guard let r = resolved else { return nil }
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

    /// "3 sources in under 1 s".
    private var searched: String? {
        guard find.progress.total > 0, !isRunning else { return nil }
        let n = InflectedCount.sources(find.progress.total, locale: locale)
        let seconds = find.progress.elapsed
        let took = seconds < 1 ? String(localized: "under 1 s", locale: locale) : TimeText.shortDuration(seconds.rounded(), locale: locale)
        return String(localized: "\(n) in \(took)", locale: locale, comment: "Results foot: how many sources answered and how long it took, e.g. 3 sources in under 1 s")
    }
}

/// A chip of the Results row: a capsule of `.fill.tertiary`, a window symbol and a word in `subheadline` medium. 36 high on the iPhone, 24 on the Mac.
struct ResultsChipLabel: View {
    var text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(text)
        }
        .font(IterFont.subheadline.weight(.medium))
        .foregroundStyle(IterText.primary)
        .padding(.horizontal, 12)
        .frame(minHeight: ResultsChipLabel.height)
        .background(.fill.tertiary, in: .capsule)
        .frame(minHeight: PanelMetrics.target)
        .contentShape(.rect)
    }

    static var height: CGFloat {
        #if os(macOS)
        24
        #else
        36
        #endif
    }
}

/// A kind filter: the same capsule, with the ink outline of a selected chip when it is on.
struct ResultsChipToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .font(IterFont.subheadline.weight(.medium))
                .foregroundStyle(IterText.primary)
                .padding(.horizontal, 12)
                .frame(minHeight: ResultsChipLabel.height)
                .background(.fill.tertiary, in: .capsule)
                .overlay { if configuration.isOn { Capsule().strokeBorder(IterTone.ink, lineWidth: IterStroke.regular) } }
                .frame(minHeight: PanelMetrics.target)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? [.isSelected] : [])
    }
}

/// The Sources popover (DESIGN 2.3): one row per source of the run, its name, its state word and count, and the reason when it was not asked
/// or did not answer. A source of military origin carries the shield and the engine's origin label (DESIGN 6.5).
struct SourcesPopover: View {
    let models: PanelModels
    @Environment(\.locale) private var locale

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
