import SwiftUI
import IterFeatures
import IterModel
import IterUI

/// The place card (DESIGN 2.4; wireframes 05, 09, 14): one view for the iPhone sheet, the iPad sidebar, the Mac floating card and the
/// docked card. It reads the card `FindModel` holds for the selection and the place's `ConditionsModel`, and draws the header, the
/// action tiles and the modules in the order of the spec: the answer, the week, then the sky that explains the score, then sun and moon.
/// The bar (Back, Share, Close) is `PanelRoot`'s, so the same card sits in a sheet, a column and a floating panel.
///
/// **Detents.** At small the card is one line under the bar: the compact chip, then "Sunrise 7:24 AM tomorrow · in 13 h". Medium and
/// large show the whole card; the sheet decides how much is on screen.
public struct PlaceCardView: View {
    let models: PanelModels
    var detent: PanelDetent = .large
    /// Opened from a trip's stop: the first tile reads Remove, and the trip says which.
    var isStop = false

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsWhy = false
    @State private var width: CGFloat = 0

    public init(models: PanelModels, detent: PanelDetent = .large, isStop: Bool = false) {
        self.models = models
        self.detent = detent
        self.isStop = isStop
    }

    private var find: FindModel { models.find }

    public var body: some View {
        if let card = find.card {
            let conditions = models.conditionsModel(for: card.place)
            Group {
                if detent == .small { smallLine(card, conditions) } else { full(card, conditions) }
            }
            .onAppear { conditions.beginViewing() }
            .onDisappear { conditions.endViewing() }
        } else {
            ContentUnavailableView(String(localized: "No place selected", locale: locale), systemImage: "mappin.slash")
        }
    }

    // MARK: Small

    /// "Sunrise 7:24 AM tomorrow · in 13 h": the compact chip and the window's words (the chip has no time of its own).
    @ViewBuilder private func smallLine(_ card: PlaceCard, _ conditions: ConditionsModel) -> some View {
        if let score = find.cardScore {
            let chip = PanelMapping.chip(score, device: models.deviceZone, now: models.now, locale: locale)
            HStack(spacing: 8) {
                ScoreChip(chip, size: .compact)
                Text(PanelMapping.windowLine(score, now: models.now, locale: locale) + " · " + TimeText.countdown(score.start.timeIntervalSince(models.now), locale: locale))
                    .font(IterFont.subheadline).foregroundStyle(IterText.primary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, PanelMetrics.margin)
        }
    }

    // MARK: Full

    private func full(_ card: PlaceCard, _ conditions: ConditionsModel) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PanelMetrics.margin) {
                if models.isSample { SampleRow().padding(.horizontal, -PanelMetrics.margin) }
                if models.isOffline { OfflineRow().padding(.horizontal, -PanelMetrics.margin) }
                header(card)
                actions(card)
                TimelineView(.everyMinute) { _ in NextLightModule(conditions: conditions, now: models.now, showsWhy: $showsWhy) }
                if showsWhy, !PanelMetrics.whyIsPopover { WhyModule(conditions: conditions, now: models.now) }
                WeekModule(conditions: conditions, isNarrow: width < PanelMetrics.narrowBelow)
                SkyAtWindowModule(conditions: conditions, now: models.now)
                HoursModule(conditions: conditions)
                SunMoonModule(conditions: conditions)
                StationNowModule(conditions: conditions, now: models.now)
                WorthKnowingModule(card: card, score: find.cardScore, conditions: conditions, readout: find.spots.readout(for: card.coordinate, elevationMeters: card.place.elevationMeters))
                WhyPlaceModule(card: card)
                SourcesModule(conditions: conditions, now: models.now)
            }
            .padding(.horizontal, PanelMetrics.margin)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.width - 2 * PanelMetrics.margin } action: { width = $0 }
    }

    // MARK: Module 1: header

    /// The name beside the large chip (a third line, or `accessibility1`, puts the chip under it), the locality with the day word under the
    /// chip, and the facts line: "Desert · about 38 min drive · Saved" from the library, "Arch · about 38 min drive · Single source" from
    /// results (the kind and the verification are the result's).
    private func header(_ card: PlaceCard) -> some View {
        let score = find.cardScore
        let chip = score.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale) }
        let name = Text(card.name).font(IterFont.name).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        return VStack(alignment: .leading, spacing: 4) {
            if let chip {
                PlaceHeaderLayout(stacksChip: typeSize >= .accessibility1) { name; ScoreChip(chip, size: .large) }
            } else {
                name
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if !card.locality.isEmpty { Text(card.locality).font(IterFont.subheadline).foregroundStyle(IterText.secondary) }
                Spacer(minLength: 8)
                if let text = chip?.caption?.text { Text(text).font(IterFont.caption).foregroundStyle(IterText.secondary).fixedSize() }
            }
            Text(facts(card)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(headerSpoken(card, chip))
    }

    private func facts(_ card: PlaceCard) -> String {
        let fromResults = find.rows.first { $0.id == card.id }
        let kind = fromResults?.kindsText ?? LightText.name(card.place.category)
        let word: String? = if card.isOwn { card.verificationLabel } else if card.isSaved && fromResults == nil { StatusWord.saved.text(locale: locale) }
            else { card.verification.map(verificationWord) }
        return [kind, PlaceText.driveInFacts(card.drive, locale: locale), word].compactMap { $0 }.joined(separator: " · ")
    }

    private func verificationWord(_ v: Verification) -> String {
        switch v {
        case .confirmed: StatusWord.confirmed(sources: max(2, find.card?.sourceNames.count ?? 2)).text(locale: locale)
        case .singleSource: StatusWord.singleSource.text(locale: locale)
        case .userPlaced: String(localized: "Placed by you", locale: locale)
        }
    }

    /// The name, its locality, then the chip's sentence (DESIGN 9): "Mesa Arch, Canyonlands National Park, UT. Sunrise 7:24 AM tomorrow · 58 Good".
    private func headerSpoken(_ card: PlaceCard, _ chip: PlaceRowView.Chip?) -> String {
        [card.name, card.locality, chip?.factLine(locale: locale), facts(card)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". ")
    }

    // MARK: Module 2: actions

    private func actions(_ card: PlaceCard) -> some View {
        ActionTileRow {
            if isStop {
                ActionTile(String(localized: "Remove", locale: locale), systemImage: "minus.circle", emphasis: .prominent)
            } else {
                addToTrip(card)
            }
            ActionTile(card.isSaved ? String(localized: "Saved", locale: locale) : String(localized: "Save", locale: locale), systemImage: "bookmark",
                       isDone: card.isSaved, doneSystemImage: "bookmark.fill") { find.toggleSaved() }
            ActionTile(String(localized: "Directions", locale: locale), systemImage: "location.fill")
            ActionTileMenu(String(localized: "More", locale: locale), systemImage: "ellipsis") {
                Button(String(localized: "Share", locale: locale), systemImage: "square.and.arrow.up") {}
                Button(String(localized: "Edit", locale: locale), systemImage: "pencil") {}
                Button(String(localized: "Move Pin", locale: locale), systemImage: "mappin.and.ellipse") {}
                Button(String(localized: "Look Around", locale: locale), systemImage: "binoculars") {}
                Button(String(localized: "Copy Coordinates", locale: locale), systemImage: "doc.on.doc") {}
                Button(String(localized: "More from Apple Maps", locale: locale), systemImage: "map") {}
                Button(String(localized: "Delete", locale: locale), systemImage: "trash", role: .destructive) {}
            }
        }
    }

    /// The one prominent tile: a menu of trips, each with its days, then New Trip… (the kit's menu tile is never prominent).
    private func addToTrip(_ card: PlaceCard) -> some View {
        Menu {
            ForEach(find.tripChoices()) { trip in
                Menu(trip.name) {
                    ForEach(0..<max(trip.dayCount, 1), id: \.self) { day in
                        Button(String(localized: "Day \(day + 1)", locale: locale)) { _ = find.addToTrip(trip.id, day: day) }
                    }
                }
            }
            Divider()
            Button(String(localized: "New Trip…", locale: locale), systemImage: "plus") { models.navigator.present(.newTrip(templateID: nil, firstPlace: card.place.id)) }
        } label: {
            Label(String(localized: "Add to Trip", locale: locale), systemImage: "plus")
        }
        .menuStyle(.button)
        .buttonStyle(ActionTileStyle(isProminent: true))
        .menuIndicator(.hidden)
        .focusEffectDisabled()
        .accessibilityLabel(String(localized: "Add to Trip", locale: locale))
    }
}
