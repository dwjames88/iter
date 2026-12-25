import SwiftUI
import IterFeatures
import IterModel
import IterSources
import IterUI

/// Suggestions, the list while the search field is focused and typing (DESIGN 2.2; wireframe 04). Four rows, in this order: the Ask Iter
/// row, Saved (your own places and trips that match, each with its own window), the completer's places (header "Apple Maps", or "Sample
/// Places" in sample mode), and a coordinate row when the text parses as one. With an empty field: Recents, then the category chips as
/// rows. Everything is `FindModel`'s: the completions, `localMatches`, `tripMatches`, `suggestions` and `completionNotice`, word for word.
///
/// Rows 1, 2 and 4 reflect the text in the same frame (they come from `FindModel.text`'s own `didSet`); the completer's rows arrive
/// when it answers, and until then nothing spins. A completer that failed or is offline leaves the other rows and one footnote line.
public struct SuggestionsView: View {
    let models: PanelModels
    var detent: PanelDetent = .large

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.panelPresentation) private var presentation
    @ScaledMetric(relativeTo: .headline) private var circle = PanelMetrics.symbolCircle

    public init(models: PanelModels, detent: PanelDetent = .large) {
        self.models = models
        self.detent = detent
    }

    private var find: FindModel { models.find }
    private var navigator: AppNavigator { models.navigator }
    private var typed: String { find.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PanelStateNotes(models: models).panelRowMargins()
                if typed.isEmpty { emptyField } else { typing }
            }
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Empty field: Recents, then the category chips as rows

    @ViewBuilder private var emptyField: some View {
        let entries = models.recents.entries
        if !entries.isEmpty {
            listHeader(String(localized: "Recents", locale: locale))
            ForEach(entries) { entry in
                SuggestionLine(symbol: .system("clock"), title: Text(entry.text), subtitle: nil, minHeight: 52, action: { find.text = entry.text })
                divider
            }
        }
        listHeader(String(localized: "Search Nearby", locale: locale)).padding(.top, entries.isEmpty ? 0 : 8)
        ForEach(CategoryChips.kinds, id: \.self) { kind in
            SuggestionLine(symbol: CategorySymbol.symbol(kind), title: Text(CategoryChips.word(kind)), subtitle: nil, minHeight: 52,
                           action: { find.text = CategoryChips.word(kind).lowercased() })
            divider
        }
    }

    // MARK: Typing

    @ViewBuilder private var typing: some View {
        if let ask = find.suggestions.askText { askRow(ask).padding(.horizontal, PanelMetrics.margin).padding(.top, 4) }
        if !find.localMatches.isEmpty || !find.tripMatches.isEmpty {
            listHeader(String(localized: "Saved", locale: locale)).padding(.top, 12)
            ForEach(find.localMatches) { m in
                SuggestionLine(symbol: .system("bookmark"), title: highlighted(m.name, m.nameHighlights),
                               subtitle: Text(m.score.map { PanelMapping.windowLine($0, now: models.now, locale: locale) } ?? m.subtitle),
                               chip: m.score.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale) },
                               minHeight: 56, spokenTitle: m.name, action: { open(match: m) })
                divider
            }
            ForEach(find.tripMatches) { t in
                SuggestionLine(symbol: .system("point.topleft.down.to.point.bottomright.curvepath"), title: highlighted(t.name, t.nameHighlights),
                               subtitle: Text(PanelMapping.tripLine(startDay: t.startDay, endDay: t.endDay, stops: t.stopCount, today: models.library.today, locale: locale)), minHeight: 56, spokenTitle: t.name, action: { navigator.showTrip(t.id) })
                divider
            }
        }
        if !find.completions.isEmpty {
            listHeader(models.isSample ? String(localized: "Sample Places", locale: locale) : String(localized: "Apple Maps", locale: locale)).padding(.top, 12)
            ForEach(find.completions) { c in
                let isQuery = c.kind == .query
                SuggestionLine(symbol: .system(isQuery ? "magnifyingglass" : "mappin"), title: highlighted(c.title, c.titleHighlights),
                               subtitle: isQuery ? Text("Search Nearby") : (c.subtitle.isEmpty ? nil : highlighted(c.subtitle, c.subtitleHighlights)),
                               minHeight: 52, spokenTitle: c.title,
                               spokenKind: isQuery ? String(localized: "Search suggestion", locale: locale) : String(localized: "Apple Maps suggestion", locale: locale),
                               action: { open(completion: c) })
                divider
            }
        }
        if let coordinate = find.suggestions.coordinate {
            let text = NumberText.coordinates(latitude: coordinate.latitude, longitude: coordinate.longitude, locale: locale)
            SuggestionLine(symbol: .system("mappin.and.ellipse"), title: Text("Drop a pin at \(text)"), subtitle: nil, minHeight: 52, action: {
                Task { _ = await Self.dropPin(at: coordinate, models: models) }
            })
            divider
        }
        if let notice = find.completionNotice { PanelNote(text: Text(notice.text), systemImage: nil).panelRowMargins().padding(.vertical, 8) }
    }

    /// The coordinate row: drops the pin (an own spot, with its Add Place Undo toast) and opens the card of the spot it made. Returns the spot's id; nil when no spot was made.
    @MainActor @discardableResult
    static func dropPin(at coordinate: Coordinate, models: PanelModels) async -> UUID? {
        guard let dropped = await models.find.dropPin(at: coordinate) else { return nil }
        models.navigator.showPlace(dropped.place.id)
        return dropped.place.id
    }

    // MARK: Row 1: Ask Iter

    private func askRow(_ text: String) -> some View {
        Button {
            find.askIter()
            navigator.showResults()
        } label: {
            // The icon is centred in the circle a row's symbol has, then the gap, so this row's text starts where every row's does (DESIGN 2.2).
            HStack(spacing: 0) {
                Image(systemName: "sparkle.magnifyingglass").font(IterFont.body).foregroundStyle(IterText.primary).accessibilityHidden(true)
                    .frame(width: presentation.symbolWidth(circle: circle))
                    .padding(.trailing, presentation.symbolGap)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask Iter for \(Text(text).bold()) photo spots").font(IterFont.body).foregroundStyle(IterText.primary)
                        .lineLimit(typeSize >= .accessibility1 ? 4 : 2)
                    Text(askSources).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, PanelMetrics.askTrailing)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: PanelMetrics.askRowHeight, alignment: .leading)
            .background(ModuleFill(), in: .rect(cornerRadius: PanelMetrics.askCorner, style: .continuous))
            .contentShape(.rect(cornerRadius: PanelMetrics.askCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ask Iter for \(text) photo spots. \(askSources)")
        .accessibilityAddTraits(.isButton)
    }

    /// The row's second line: the sources that will be asked ("Sample places" in sample mode), led by "Basic search · " after a run that came
    /// back basic. Before the first run of a session it says nothing about Apple Intelligence: the model learns that only from a run.
    private var askSources: String {
        let names = models.isSample ? String(localized: "Sample places", locale: locale) : liveSources
        return find.isBasicSearch ? String(localized: "Basic search · \(names)", locale: locale, comment: "Ask Iter row: the last run came back basic") : names
    }

    private var liveSources: String {
        let disabled = models.container.preferences.disabledSources
        let names = models.container.sources
            .filter { ($0.kinds.contains(.places) || $0.kinds.contains(.gazetteer)) && $0.enabledByDefault && !disabled.contains($0.id) }
            .map(\.name)
        return names.formatted(.list(type: .and, width: .standard).locale(locale))
    }

    // MARK: Taps

    private func open(match m: PlaceMatch) {
        models.openPlace(m.place.id)
        if find.card?.place.id != m.place.id { find.selectPlace(m.place) }
        navigator.showPlace(m.place.id)
    }

    private func open(completion c: SearchCompletion) {
        Task { @MainActor in
            await find.open(c)
            switch c.kind {
            case .place: if let card = find.card { navigator.showPlace(card.place.id) }
            case .query: navigator.showResults()
            }
        }
    }

    // MARK: Text

    /// The title with the typed characters in bold (`titleHighlights`): "Mesa **Arch**".
    private func highlighted(_ text: String, _ ranges: [Range<Int>]) -> Text {
        var out = AttributedString()
        for seg in SearchCompletion.segments(of: text, highlights: ranges) {
            var part = AttributedString(seg.text)
            if seg.isHighlighted { part.inlinePresentationIntent = .stronglyEmphasized }
            out += part
        }
        return Text(out)
    }

    private func listHeader(_ title: String) -> some View { PanelSectionHeader(title: title, style: .list) }

    /// Between rows in the sheet; a sidebar draws none (wireframe 10): its rows have a bare symbol, not a circle, to inset a divider under.
    @ViewBuilder private var divider: some View { if presentation == .sheet { RowDivider() } }
}

/// One suggestion row: a 36 pt circle with a symbol, a title in `body` with its subtitle in `subheadline`, and a compact chip trailing.
/// From `accessibility1` the subtitle wraps to two lines, so nothing is cut (DESIGN 9).
struct SuggestionLine: View {
    var symbol: CategorySymbol
    var title: Text
    var subtitle: Text?
    var chip: PlaceRowView.Chip?
    var minHeight: CGFloat
    var spokenTitle: String?
    var spokenKind: String?
    var action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.panelPresentation) private var presentation
    @ScaledMetric(relativeTo: .headline) private var circle = PanelMetrics.symbolCircle

    init(symbol: CategorySymbol, title: Text, subtitle: Text?, chip: PlaceRowView.Chip? = nil, minHeight: CGFloat,
         spokenTitle: String? = nil, spokenKind: String? = nil, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.chip = chip
        self.minHeight = minHeight
        self.spokenTitle = spokenTitle
        self.spokenKind = spokenKind
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                symbolView.accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    title.font(IterFont.body).foregroundStyle(IterText.primary).lineLimit(typeSize >= .accessibility1 ? 3 : 1)
                    if let subtitle {
                        subtitle.font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if let chip, typeSize < .accessibility1 { ScoreChip(chip, size: .compact) }
            }
            // A row is `minHeight` (52 or 56) high at the default size: its two lines and 4 pt of air are under that, so the minimum decides.
            .padding(.vertical, PanelMetrics.suggestionAir)
            .padding(.horizontal, PanelMetrics.margin)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
    }

    /// A circle with the symbol in the sheet; in a sidebar the bare symbol (DESIGN 4.3), so a time is never pushed off its window's name.
    @ViewBuilder private var symbolView: some View {
        let image = CategorySymbolImage(symbol).font(IterFont.subheadline).foregroundStyle(IterText.primary)
        if presentation == .sheet {
            image.frame(width: circle, height: circle).background(ModuleFill(), in: .circle).padding(.trailing, PanelMetrics.symbolGap)
        } else {
            image.frame(width: PanelMetrics.sidebarSymbol).padding(.trailing, PanelMetrics.sidebarGap)
        }
    }

    private var spoken: String {
        var parts = [spokenTitle ?? ""]
        if let chip { parts.append(chip.factLine()) }
        if let spokenKind { parts.append(spokenKind) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
