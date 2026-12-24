import SwiftUI
import IterFeatures
import IterModel
import IterUI

/// The place card (DESIGN 2.4; wireframes 05, 09, 14): one view for the iPhone sheet, the iPad sidebar, the Mac floating card and the
/// docked card. It reads the card `FindModel` holds for the selection and the place's `ConditionsModel`, and draws the header, the
/// action tiles and the modules in the order of the spec: the answer, the week, then the sky that explains the score, then sun and moon.
/// The bar (Back and Share) is `PanelRoot`'s, so the same card sits in a sheet, a column and a floating panel.
///
/// **Detents.** At small the card is one line under the bar: the compact chip, then "Sunrise 7:24 AM tomorrow · in 13 h". Medium and
/// large show the whole card; the sheet decides how much is on screen.
/// The stop a place card was opened from: the trip it belongs to and the stop's own id, so what the stop adds to the card (its road, its stay) can be
/// made from them. A card opened from Find or Home has none.
public struct PlaceCardStop: Equatable, Sendable {
    public var trip: UUID
    public var stop: UUID

    public init(trip: UUID, stop: UUID) {
        self.trip = trip
        self.stop = stop
    }
}

public struct PlaceCardView: View {
    let models: PanelModels
    var detent: PanelDetent = .large
    /// Opened from a trip's stop: the first tile reads Remove, and the trip says which. nil: a place opened from Find or Home.
    let stop: PlaceCardStop?
    var isStop: Bool { stop != nil }

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsWhy = false
    @State private var width: CGFloat = 0

    public init(models: PanelModels, detent: PanelDetent = .large, stop: PlaceCardStop? = nil) {
        self.models = models
        self.detent = detent
        self.stop = stop
    }

    /// The stop's road section and Stay models, made from the card's stop ids over the window's cost model; nil for a stop that is not in the trip, and with no cost model.
    static func makeRoadModels(models: PanelModels, trip: UUID, stop: UUID) -> (road: StopRoadModel?, stay: StayModel?) { (nil, nil) }

    private var find: FindModel { models.find }
    private var isNarrow: Bool { width < PanelMetrics.narrowBelow }

    public var body: some View {
        if let card = find.card {
            let conditions = models.conditionsModel(for: card.place)
            Group {
                if detent == .small { smallLine(card, conditions) } else { full(card, conditions) }
            }
            .onAppear { conditions.beginViewing(); models.follow(conditions) }
            .onChange(of: find.cardScore?.day) { models.follow(conditions) }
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
                PanelStateNotes(models: models, showsSample: false)
                header(card, conditions)
                actions(card)
                TimelineView(.everyMinute) { _ in NextLightModule(conditions: conditions, now: models.now, isNarrow: isNarrow, isSample: models.isSample, showsWhy: $showsWhy) }
                if showsWhy, !PanelMetrics.whyIsPopover { WhyModule(conditions: conditions, now: models.now) }
                WeekModule(conditions: conditions, isNarrow: isNarrow)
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
    private func header(_ card: PlaceCard, _ conditions: ConditionsModel) -> some View {
        // A score from an earlier forecast tier is not final: the chip carries the dash until the full forecast replaces it (DESIGN 2.4 "States").
        let chip = find.cardScore.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale, isProvisional: conditions.headline?.isProvisional ?? false) }
        let name = Text(card.name).font(IterFont.name).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        let locality = Text(card.locality).font(IterFont.subheadline).foregroundStyle(IterText.secondary)
        return VStack(alignment: .leading, spacing: 4) {
            if let chip {
                PlaceHeaderLayout(stacksChip: typeSize >= .accessibility1) {
                    name
                    ScoreChip(chip, size: .large)
                    locality
                    if let day = chip.caption?.text { Text(day).font(IterFont.caption).foregroundStyle(IterText.secondary).fixedSize() }
                }
            } else {
                name
                if !card.locality.isEmpty { locality }
            }
            Text(facts(card)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(headerSpoken(card, chip))
    }

    private func facts(_ card: PlaceCard) -> String {
        PlaceText.factsLine(card, result: find.rows.first { $0.id == card.id }, locale: locale)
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
