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
                if models.isSample { SampleRow() }
                if models.isOffline { OfflineRow() }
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
                RowDivider()
            }
        }
        listHeader(String(localized: "Search Nearby", locale: locale)).padding(.top, entries.isEmpty ? 0 : 8)
        ForEach(CategoryChips.kinds, id: \.self) { kind in
            SuggestionLine(symbol: CategorySymbol.symbol(kind), title: Text(CategoryChips.word(kind)), subtitle: nil, minHeight: 52,
                           action: { find.text = CategoryChips.word(kind).lowercased() })
            RowDivider()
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
                RowDivider()
            }
            ForEach(find.tripMatches) { t in
                SuggestionLine(symbol: .system("point.topleft.down.to.point.bottomright.curvepath"), title: highlighted(t.name, t.nameHighlights),
                               subtitle: Text(tripLine(t)), minHeight: 56, spokenTitle: t.name, action: { navigator.showTrip(t.id) })
                RowDivider()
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
                RowDivider()
            }
        }
        if let coordinate = find.suggestions.coordinate {
            let text = NumberText.coordinates(latitude: coordinate.latitude, longitude: coordinate.longitude, locale: locale)
            SuggestionLine(symbol: .system("mappin.and.ellipse"), title: Text("Drop a pin at \(text)"), subtitle: nil, minHeight: 52, action: {
                Task { _ = await find.dropPin(at: coordinate) }
            })
            RowDivider()
        }
        if let notice = find.completionNotice { PanelNoticeLine(text: notice.text, systemImage: nil) }
    }

    // MARK: Row 1: Ask Iter

    private func askRow(_ text: String) -> some View {
        Button {
            find.askIter()
            navigator.showResults()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkle.magnifyingglass").font(IterFont.body).foregroundStyle(IterText.primary).frame(width: 36).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask Iter for \(Text(text).bold()) photo spots").font(IterFont.body).foregroundStyle(IterText.primary)
                        .lineLimit(typeSize >= .accessibility1 ? 4 : 2)
                    Text(askSources).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(.fill.tertiary, in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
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

    private func tripLine(_ t: TripMatch) -> String {
        let today = models.library.today
        return "\(TimeText.dateRange(from: t.startDay, to: t.endDay, today: today, locale: locale)) · \(InflectedCount.stops(t.stopCount, locale: locale))"
    }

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

    private func listHeader(_ title: String) -> some View {
        Text(title).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .padding(.horizontal, PanelMetrics.margin)
            .accessibilityAddTraits(.isHeader)
    }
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
    @ScaledMetric(relativeTo: .headline) private var circle: CGFloat = 36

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
            HStack(spacing: 12) {
                CategorySymbolImage(symbol)
                    .font(IterFont.subheadline).foregroundStyle(IterText.primary)
                    .frame(width: circle, height: circle).background(.fill.tertiary, in: .circle).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    title.font(IterFont.body).foregroundStyle(IterText.primary).lineLimit(typeSize >= .accessibility1 ? 3 : 1)
                    if let subtitle {
                        subtitle.font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(typeSize >= .accessibility1 ? 2 : 1)
                    }
                }
                Spacer(minLength: 4)
                if let chip {
                    if typeSize < .accessibility1 { ScoreChip(chip, size: .compact) }
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, PanelMetrics.margin)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
    }

    private var spoken: String {
        var parts = [spokenTitle ?? ""]
        if let chip { parts.append(chip.factLine()) }
        if let spokenKind { parts.append(spokenKind) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
