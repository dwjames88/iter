import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import IterFeatures
import IterModel
import IterUI

/// The place card (DESIGN 2.4; wireframes 05, 09, 14): one view for the iPhone sheet, the iPad sidebar, the Mac floating card and the
/// docked card. It reads the card `FindModel` holds for the selection and the place's `ConditionsModel`, and draws the header, the
/// action tiles and the modules in the order of the spec: the answer, the week, then the sky that explains the score, then sun and moon.
/// On the Mac what follows those five (Now, Worth Knowing, Why This Place, Sources) is under one closed disclosure, `MoreAboutPlace`.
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
    /// Opened from a trip's stop: the card ends with Remove from Trip, and the trip says which. nil: a place opened from Find or Home.
    let stop: PlaceCardStop?
    var isStop: Bool { stop != nil }

    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsWhy = false
    /// The Delete Place confirmation is up (an own spot only).
    @State private var confirmsDelete = false
    /// The Mac's "More About This Place" is open. It opens closed everywhere but in the test that reads what is in it.
    @State private var showsMore = false
    @State private var width: CGFloat = 0
    /// A stop's road section (2a) and, on a lodging, its Stay (2b): made once from the stop's ids, over the window's cost model. nil from Find or Home, and with no costs store.
    @State private var road: StopRoadModel?
    @State private var stay: StayModel?
    @FocusState private var priceHereFocused: Bool
    @FocusState private var stayTotalFocused: Bool

    public init(models: PanelModels, detent: PanelDetent = .large, stop: PlaceCardStop? = nil) {
        self.models = models
        self.detent = detent
        self.stop = stop
        if let stop {
            let made = Self.makeRoadModels(models: models, trip: stop.trip, stop: stop.stop)
            _road = State(initialValue: made.road)
            _stay = State(initialValue: Self.isLodging(models: models, stop: stop) ? made.stay : nil)
        }
    }

    #if os(macOS)
    /// The card with More About This Place open, for the tests that read what it holds.
    init(models: PanelModels, stop: PlaceCardStop? = nil, showsMore: Bool) {
        self.init(models: models, stop: stop)
        _showsMore = State(initialValue: showsMore)
    }
    #endif

    /// Whether the card's stop is a lodging, which adds Stay after This stop (DESIGN 2.4).
    static func isLodging(models: PanelModels, stop: PlaceCardStop) -> Bool {
        models.buildModel(for: stop.trip).stops.first { $0.id == stop.stop }?.kind == .lodging
    }

    /// The stop's road section and Stay models, made from the card's stop ids over the window's cost model; nil for a stop that is not in the trip, and with no cost model.
    static func makeRoadModels(models: PanelModels, trip: UUID, stop: UUID) -> (road: StopRoadModel?, stay: StayModel?) {
        guard let store = models.container.costsStore, let costs = models.costsModel(for: trip) else { return (nil, nil) }
        return (models.container.makeStopRoadModel(tripID: trip, stopID: stop, store: store, costs: costs, undoManager: models.undoManager),
                models.container.makeStayModel(tripID: trip, stopID: stop, store: store, costs: costs, undoManager: models.undoManager))
    }

    /// What the card does when Summary's Add Price on an unpriced stay asks (`navigator.addStayPrice`): this stop's Stay Total takes focus.
    static func answerStayPriceRequest(for stop: UUID?, navigator: AppNavigator, focus: () -> Void) {
        if let stop, navigator.stayPriceStop == stop { focus() }
    }

    private var find: FindModel { models.find }
    private var isNarrow: Bool { width < PanelMetrics.narrowBelow }

    public var body: some View {
        if let card = find.card {
            let conditions = models.conditionsModel(for: card.place)
            Group {
                if detent == .small { smallLine(card, conditions) } else { full(card, conditions) }
            }
            .environment(\.usesSecondaryLabelColor, true)
            .id(stop?.stop)
            .onAppear {
                conditions.beginViewing(); models.follow(conditions)
                if let stop { models.showsCosts(for: stop.trip) }
            }
            .onChange(of: find.cardScore?.day) { models.follow(conditions) }
            .onDisappear {
                conditions.endViewing()
                if let stop { models.hidesCosts(for: stop.trip) }
            }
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
        ScrollViewReader { proxy in
            fullContent(card, conditions)
                .onChange(of: models.navigator.stayPriceRequest) {
                    Self.answerStayPriceRequest(for: stop?.stop, navigator: models.navigator) {
                        withAnimation { proxy.scrollTo("card.stay", anchor: .top) }
                        stayTotalFocused = true
                    }
                }
        }
    }

    private func fullContent(_ card: PlaceCard, _ conditions: ConditionsModel) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PanelMetrics.margin) {
                PanelStateNotes(models: models, showsSample: false)
                header(card, conditions)
                actions(card).iterProbe("card.actions")
                // 2a, This stop, and on a lodging 2b, Stay: after the actions (DESIGN 2.4). Nothing here with no costs store or from Find.
                if let stop, let road {
                    IterUI.ModuleCard(title: CostsWords.thisStop) {
                        ThisStopRoadSection(model: road, onChooseVehicle: { models.navigator.openVehicleChooser(trip: stop.trip) }, priceFocus: $priceHereFocused)
                    }
                    .iterProbe("card.thisStop")
                    if let stay {
                        // More from Apple Maps is a row of the module drawn only for a stay that has a map item; none has before phase 3.
                        StayModule(model: stay, onMoreFromAppleMaps: {}, totalFocus: $stayTotalFocused).id("card.stay").iterProbe("card.stay")
                    }
                }
                // The Timing module (G-A item 3): the stop's own times, after This stop and Stay; it needs no costs store.
                if let stop { StopDetailsSection(models: models, tripID: stop.trip, stopID: stop.stop).iterProbe("card.timing") }
                TimelineView(.everyMinute) { _ in NextLightModule(conditions: conditions, now: models.now, isNarrow: isNarrow, isSample: models.isSample, showsWhy: $showsWhy) }
                    .iterProbe("card.nextLight")
                if showsWhy, !PanelMetrics.whyIsPopover { WhyModule(conditions: conditions, now: models.now) }
                WeekModule(conditions: conditions, isNarrow: isNarrow).iterProbe("card.week")
                SkyAtWindowModule(conditions: conditions, now: models.now).iterProbe("card.sky")
                HoursModule(conditions: conditions).iterProbe("card.hours")
                SunMoonModule(conditions: conditions).iterProbe("card.sunMoon")
                #if os(macOS)
                MoreAboutPlace(isOpen: $showsMore) { aboutPlace(card, conditions) }.iterProbe("card.more")
                #else
                aboutPlace(card, conditions)
                #endif
                // A stop's card ends with the one destructive action, in the system's red and not filled (HIG Buttons).
                if let stop { removeFromTripRow(stop) }
            }
            .padding(.horizontal, PanelMetrics.margin)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.width - 2 * PanelMetrics.margin } action: { width = $0 }
    }

    /// What the place is and where its figures come from, after the light: Now (when there is a reading), Worth Knowing, Why This Place, Sources.
    @ViewBuilder private func aboutPlace(_ card: PlaceCard, _ conditions: ConditionsModel) -> some View {
        StationNowModule(conditions: conditions, now: models.now).iterProbe("card.now")
        WorthKnowingModule(card: card, score: find.cardScore, conditions: conditions, readout: find.spots.readout(for: card.coordinate, elevationMeters: card.place.elevationMeters))
            .iterProbe("card.worthKnowing")
        WhyPlaceModule(card: card).iterProbe("card.whyPlace")
        SourcesModule(conditions: conditions, now: models.now).iterProbe("card.sources")
    }

    // MARK: Module 1: header

    /// The name beside the chip, large on the iPhone and iPad and regular on the Mac (`PlaceHeaderLayout`: a third line, on the Mac a second, or
    /// `accessibility1`, puts the chip under it), the locality with the day word under the
    /// chip, and the facts line: "Desert · about 38 min drive · Saved" from the library, "Arch · about 38 min drive · Single source" from
    /// results (the kind and the verification are the result's).
    private func header(_ card: PlaceCard, _ conditions: ConditionsModel) -> some View {
        // A score from an earlier forecast tier is not final: the chip carries the dash until the full forecast replaces it (DESIGN 2.4 "States").
        let chip = find.cardScore.map { PanelMapping.chip($0, device: models.deviceZone, now: models.now, locale: locale, isProvisional: conditions.headline?.isProvisional ?? false) }
        let name = Text(card.name).font(PlaceHeaderLayout.nameFont).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .iterProbe("card.name")
        let locality = Text(card.locality).font(IterFont.subheadline).foregroundStyle(IterText.secondary)
        return VStack(alignment: .leading, spacing: 4) {
            if let chip {
                PlaceHeaderLayout(stacksChip: typeSize >= .accessibility1) {
                    name
                    ScoreChip(chip, size: PlaceHeaderLayout.chipSize).iterProbe("card.chip")
                    locality
                    if let day = chip.caption?.text { Text(day.asStandaloneValue).font(IterFont.caption).foregroundStyle(IterText.secondary).fixedSize() }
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
        actionRow(card)
            .confirmationDialog(PlaceActions.Words.deleteTitle(card.name), isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button(PlaceActions.Words.deletePlace, role: .destructive) { Self.deletePlace(card, stop: stop, models: models) }
                Button(String(localized: "Cancel", locale: locale), role: .cancel) {}
            } message: {
                if let text = PlaceActions.Words.deleteMessage(trips: PlaceActions(models: models, placeID: card.place.id).tripsUsing(), locale: locale) { Text(text) }
            }
    }

    /// The iPhone and iPad: the tiles by `ActionTileRow`'s own rule. The Mac: always one row, four labelled tiles where each gets `PanelMetrics.actionTileMin`
    /// (the trip's column), and in the sidebar Add to Trip with its word and the other three as symbols. A stop's three labelled tiles fit any column.
    @ViewBuilder private func actionRow(_ card: PlaceCard) -> some View {
        #if os(macOS)
        if isStop {
            ActionTileRow { otherActions(card) }
        } else {
            ViewThatFits(in: .horizontal) {
                ActionTileRow(minTileWidth: PanelMetrics.actionTileMin) {
                    addToTrip(card)
                    otherActions(card)
                }
                ActionTileCompactRow { addToTrip(card) } icons: { otherActions(card) }
            }
        }
        #else
        ActionTileRow {
            if !isStop { addToTrip(card) }
            otherActions(card)
        }
        #endif
    }

    @ViewBuilder private func otherActions(_ card: PlaceCard) -> some View {
        ActionTile(card.isSaved ? String(localized: "Saved", locale: locale) : String(localized: "Save", locale: locale), systemImage: "bookmark",
                   isDone: card.isSaved, doneSystemImage: "bookmark.fill") { find.toggleSaved() }
        ActionTile(String(localized: "Directions", locale: locale), systemImage: "location.fill") { openURL(Self.directionsURL(card)) }
        ActionTileMenu(String(localized: "More", locale: locale), systemImage: "ellipsis") {
            moreMenu(card)
        }
    }

    /// The More menu (DESIGN 2.4 module 2, G-A item 4): Share, Edit Place, Copy Coordinates and, for a place the person made, Delete Place last in the destructive role. Move Pin, Look
    /// Around and More from Apple Maps are cut until phase 3 builds them.
    @ViewBuilder private func moreMenu(_ card: PlaceCard) -> some View {
        let actions = PlaceActions(models: models, placeID: card.place.id)
        ForEach(PlaceActions.moreItems(canEdit: actions.canEdit, isOwn: card.isOwn), id: \.self) { item in
            switch item {
            case .share:
                ShareLink(item: Self.mapsURL(card), subject: Text(card.name)) { Label(PlaceActions.Words.share, systemImage: "square.and.arrow.up") }
            case .editPlace:
                Button(PlaceActions.Words.editPlace, systemImage: "pencil") { actions.editPlace() }
            case .copyCoordinates:
                Button(PlaceActions.Words.copyCoordinates, systemImage: "doc.on.doc") { Self.copy(Self.coordinatesText(card)) }
            case .deletePlace:
                Button(PlaceActions.Words.deletePlace, systemImage: "trash", role: .destructive) { confirmsDelete = true }
            }
        }
    }

    /// Deletes the place the person made (the stops that used it go with it, one undo step) and leaves its card.
    @MainActor static func deletePlace(_ card: PlaceCard, stop: PlaceCardStop?, models: PanelModels) {
        guard PlaceActions(models: models, placeID: card.place.id).deleteOwnSpot() else { return }
        models.navigator.back(from: stop.map { .stop(trip: $0.trip, stop: $0.stop) } ?? .place(card.place.id))
    }

    /// Apple Maps for the place: its pin, named. Opening a URL writes nothing to disk.
    static func mapsURL(_ card: PlaceCard) -> URL {
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [URLQueryItem(name: "ll", value: coordinatesText(card)), URLQueryItem(name: "q", value: card.name)]
        return c.url!
    }

    /// Apple Maps' directions to the place by car, from where the user is.
    static func directionsURL(_ card: PlaceCard) -> URL {
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [URLQueryItem(name: "daddr", value: coordinatesText(card)), URLQueryItem(name: "dirflg", value: "d")]
        return c.url!
    }

    /// "47.1234,-113.5678": what a coordinates URL and the clipboard take.
    static func coordinatesText(_ card: PlaceCard) -> String {
        "\(String(format: "%.5f", card.coordinate.latitude)),\(String(format: "%.5f", card.coordinate.longitude))"
    }

    static func copy(_ text: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }

    // MARK: Remove from Trip (a stop's card)

    /// The stop's one destructive action, last on the card: the system's red, bordered and not filled, and it does it.
    private func removeFromTripRow(_ stop: PlaceCardStop) -> some View {
        Button(role: .destructive) { Self.removeFromTrip(stop, models: models) } label: {
            Label(String(localized: "Remove from Trip", locale: locale), systemImage: "minus.circle")
                .frame(maxWidth: .infinity, minHeight: PanelMetrics.target)
                .foregroundStyle(Color.red)   // the system's red, said outright: a render that is not a live window does not apply the destructive role's
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .iterProbe("card.removeFromTrip")
    }

    /// Takes the stop out of its trip through the library (one undo step, "Remove Stop", like every other delete), then goes back to the trip.
    @MainActor static func removeFromTrip(_ stop: PlaceCardStop, models: PanelModels) {
        TripEditActions(models: models, tripID: stop.trip).removeFromTrip(stop.stop)
        models.navigator.back(from: .stop(trip: stop.trip, stop: stop.stop))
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
        .iterProbe("tile.Add to Trip")
        .focusEffectDisabled()
        .accessibilityLabel(String(localized: "Add to Trip", locale: locale))
    }
}
