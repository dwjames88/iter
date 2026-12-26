import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterConditions
import IterGoActivity
import IterModel
@testable import IterScreens

/// The six key screens (K1 to K6) in the panel, drawn from the sample at the fixed clock and compared with their references in
/// `Design/snapshots/redesign/screens/`. On a phone (the iOS run) each is drawn at 402 and 375 pt; on the Mac, in the sidebar column and its card
/// (the trip's own pages are `ColumnReferenceTests`). Light is the default; dark, the 24-hour clock and AX3 are drawn where they change something.
/// A glass sheet and a map do not draw offscreen: the canvas holds the panel's content, the way the shell's surface would carry it.
@MainActor @Suite(.serialized) struct PanelReferenceTests {
    private func root(_ f: PanelFixture, _ presentation: PanelPresentation = PanelSize.presentation, showsBars: Bool = true, closesTrip: Bool = false) -> some View {
        PanelRoot(models: f.models, presentation: presentation, showsBars: showsBars, closesTrip: closesTrip)
    }

    /// A card as its shell shows it: the Mac's docked card draws the Panel's own bar (Back and Share, no Close); the phone's shell draws the system's.
    private func cardRoot(_ f: PanelFixture) -> some View { onSurface(root(f, showsBars: PanelSize.cardBar)) }

    /// The Mac's card is in the sidebar, whose boxes take the translucent system fills (`shell2SidebarPage` sets `isOnGlass`); the phone's is drawn on its own ground.
    @ViewBuilder private func onSurface(_ view: some View) -> some View {
        #if os(macOS)
        view.environment(\.isOnGlass, true)
        #else
        view
        #endif
    }

    private func size(_ detent: PanelDetent, _ width: CGFloat) -> CGSize { CGSize(width: width, height: PanelSize.height(detent, width: width)) }

    private func variants(_ detent: PanelDetent, wide: Bool = false) -> [PanelVariant] {
        guard wide else { return [.light] }
        return detent == .medium ? [.light, .dark, .clock24] : [.light, .dark]
    }

    // MARK: K1 Home (wireframes 01 to 03)

    @Test func k1Home() async throws {
        let f = try PanelFixture()
        #expect(await f.settleHome())
        for width in PanelSize.widths {
            for detent in PanelDetent.allCases {
                f.navigator.apply(.home, detent: detent)
                try await PanelSnapshot.assertMatches(root(f), name: "k1-home-\(Int(width))-\(detent.rawValue)", size: size(detent, width),
                                                      variants: variants(detent, wide: width == PanelSize.widths[0] && detent != .small))
            }
        }
    }

    #if os(iOS)
    /// Home at accessibility type size 3 (iPhone only): the Trips header's capsule has a row of its own, the title and "See All" one line each.
    @Test func k1HomeAccessibility3() async throws {
        let f = try PanelFixture()
        #expect(await f.settleHome())
        f.navigator.apply(.home, detent: .large)
        try await PanelSnapshot.assertMatches(root(f), name: "k1-home-402-large", size: CGSize(width: 402, height: 1900), variants: [.ax3])
    }
    #endif

    @Test func k1HomeEmptyLibrary() async throws {
        let f = try PanelFixture(empty: true)
        f.navigator.apply(.home, detent: .medium)
        try await PanelSnapshot.assertMatches(root(f), name: "k1-home-empty", size: size(.medium, PanelSize.widths[0]))
    }

    /// Scores really loading: the score source never answers, so every chip shows its window and "–" with the pulse, and holds its size.
    @Test func k1HomeScoresLoading() async throws {
        let f = try PanelFixture(scoresNeverAnswer: true)
        f.navigator.apply(.home, detent: .large)
        f.models.library.setVisiblePlaces(Set(f.models.library.homePlaces.map(\.id)))
        // Drawn tall enough to reach Saved Places (the trip comes first now, and Trips fills the medium detent): the chips are what it is for.
        try await PanelSnapshot.assertMatches(root(f), name: "k1-home-loading", size: size(.large, PanelSize.widths[0]))
    }

    @Test func k1HomeOffline() async throws {
        let f = try PanelFixture()
        #expect(await f.settleHome())
        f.models.isOffline = true
        f.navigator.apply(.home, detent: .large)
        // Tall enough to reach Saved Places: the last values the chips keep while offline are what it is for.
        try await PanelSnapshot.assertMatches(root(f), name: "k1-home-offline", size: size(.large, PanelSize.widths[0]))
    }

    #if os(macOS)
    /// The Mac's sidebar root at its ordinary width and at its narrowest, with the sample library: a trip's name, a saved place's day and time and a recent search are whole.
    @Test(arguments: [260.0, 240.0]) func sidebarLibrary(_ width: CGFloat) async throws {
        let f = try PanelFixture()
        #expect(await f.settleHome())
        try await PanelSnapshot.assertMatches(SidebarLibrary(models: f.models, selection: .constant(nil)), name: "sidebar-library-\(Int(width))", size: CGSize(width: width, height: 560))
    }
    #endif

    // MARK: K2 Suggestions (wireframe 04)

    @Test func k2Suggestions() async throws {
        let f = try PanelFixture()
        f.find.text = "arch"
        #expect(await PanelFixture.wait { !f.find.completions.isEmpty && f.scoresAreComplete(f.find.localMatches.map { ($0.place.id, $0.score?.day) }) })
        f.navigator.apply(.suggest)
        for width in PanelSize.widths {
            try await PanelSnapshot.assertMatches(root(f), name: "k2-suggestions-\(Int(width))", size: size(.large, width),
                                                  variants: width == PanelSize.widths[0] ? [.light, .dark] : [.light])
        }
    }

    @Test func k2SuggestionsEmptyField() async throws {
        let f = try PanelFixture()
        f.navigator.apply(.suggest)
        try await PanelSnapshot.assertMatches(root(f), name: "k2-suggestions-empty", size: size(.large, PanelSize.widths[0]))
    }

    /// The completer failed: rows 1, 2 and 4 stay and one footnote line says so, word for word from the model.
    @Test func k2SuggestionsCompleterUnavailable() async throws {
        let f = try PanelFixture()
        f.find.text = "arch"
        f.find.completionNotice = .unavailable
        f.navigator.apply(.suggest)
        try await PanelSnapshot.assertMatches(root(f), name: "k2-suggestions-unavailable", size: size(.large, PanelSize.widths[0]))
    }

    // MARK: K3 Results (wireframe 09, the sidebar)

    @Test func k3Results() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        f.navigator.apply(.results)
        for width in PanelSize.widths {
            try await PanelSnapshot.assertMatches(root(f), name: "k3-results-\(Int(width))", size: size(.medium, width),
                                                  variants: width == PanelSize.widths[0] ? [.light, .dark, .clock24] : [.light])
        }
    }

    @Test func k3ResultsSearching() async throws {
        let f = try PanelFixture()
        f.find.text = "viewpoints near Canyonlands"
        f.find.phase = .discovering
        f.find.progress = FindProgress(done: 3, total: 5, elapsed: 1.2, isRunning: true)
        f.navigator.apply(.results)
        try await PanelSnapshot.assertMatches(root(f), name: "k3-results-searching", size: size(.medium, PanelSize.widths[0]))
    }

    @Test func k3ResultsEmpty() async throws {
        let f = try PanelFixture()
        f.find.text = "zzzz"
        f.find.phase = .finished
        f.navigator.apply(.results)
        try await PanelSnapshot.assertMatches(root(f), name: "k3-results-empty", size: size(.medium, PanelSize.widths[0]))
    }

    @Test func k3ResultsFailed() async throws {
        let f = try PanelFixture()
        f.find.text = "viewpoints near Canyonlands"
        f.find.phase = .failed("No source answered.")
        f.navigator.apply(.results)
        try await PanelSnapshot.assertMatches(root(f), name: "k3-results-failed", size: size(.medium, PanelSize.widths[0]))
    }

    #if os(macOS)
    /// The place opened last stays selected in the list it was opened from (Back from its card): the system's unfocused selection, 10 pt from the column's edges.
    @Test func k3ResultsSelected() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        f.navigator.apply(.results)
        f.find.select(try #require(f.find.rows.first { $0.name == "Mesa Arch" }).id)
        try await PanelSnapshot.assertMatches(onSurface(root(f)), name: "k3-results-selected", size: size(.medium, 260), variants: [.light, .dark])
    }

    /// The narrowest sidebar (240 pt), with a picked date and a kind on: every filter is inside the column.
    @Test func k3ResultsNarrowest() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        f.navigator.apply(.results)
        try await PanelSnapshot.assertMatches(onSurface(root(f)), name: "k3-results-240", size: size(.medium, 240))
        f.find.scoreTarget = FindScoreTarget(window: .kind(.goldenEvening), day: .date(LocalDay(year: 2026, month: 12, day: 10)))
        f.find.toggleKind(.arch)
        #expect(await PanelFixture.wait { f.find.rows.count == 1 && f.find.rows.allSatisfy { $0.score?.value != nil && $0.score?.isQuick == false } && f.find.sortPhase == .sorted })
        try await PanelSnapshot.assertMatches(onSurface(root(f)), name: "k3-results-240-filtered", size: size(.medium, 240))
    }

    /// A source that did not answer is still said on the page, under the rows, and on the Sources button; the rest of the phone's foot is not there.
    @Test func k3ResultsOneSourceDown() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        f.navigator.apply(.results)
        f.find.chips[0].state = .down
        try await PanelSnapshot.assertMatches(onSurface(root(f)), name: "k3-results-down", size: size(.medium, 260))
    }

    /// The Sources popover's content: the sources, then what the page's foot says on the phone.
    @Test func k3Sources() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        f.find.progress.elapsed = 2
        try await PanelSnapshot.assertMatches(SourcesPopover(models: f.models), name: "k3-sources", size: CGSize(width: 360, height: 360))
    }
    #endif

    /// Mesa Arch's first row scored from a quick forecast (`FindScore.isQuick`): its chip carries the dash until the full forecast arrives.
    @Test func k3ResultsQuickForecast() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        f.find.rows[0].score?.isQuick = true
        f.navigator.apply(.results)
        try await PanelSnapshot.assertMatches(root(f), name: "k3-results-quick", size: size(.medium, PanelSize.widths[0]))
    }

    // MARK: K4 Place card (wireframes 05, 09, 14)

    /// The card is about 2,300 pt long, so each render is tall enough to show all of it.
    @Test func k4PlaceCardFromLibrary() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        f.navigator.apply(.place, detent: .large, placeID: f.find.card?.place.id)
        for width in PanelSize.widths {
            try await PanelSnapshot.assertMatches(cardRoot(f), name: "k4-place-library-\(Int(width))", size: CGSize(width: width, height: 2600),
                                                  variants: width == PanelSize.widths[0] ? [.light, .dark] : [.light])
        }
        f.navigator.apply(.place, detent: .small, placeID: f.find.card?.place.id)
        try await PanelSnapshot.assertMatches(cardRoot(f), name: "k4-place-library-small", size: size(.small, PanelSize.widths[0]))
    }

    @Test func k4PlaceCardFromResults() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: true))
        f.navigator.apply(.place, detent: .large, hasQuery: true, placeID: f.find.card?.place.id)
        try await PanelSnapshot.assertMatches(cardRoot(f), name: "k4-place-results-\(Int(PanelSize.widths[0]))", size: CGSize(width: PanelSize.widths[0], height: 2600))
    }

    /// The Mac's floating card (360 wide) and the docked card in a narrow column.
    @Test func k4PlaceCardWidths() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: true))
        #if os(macOS)
        try await PanelSnapshot.assertMatches(onSurface(PlaceCardView(models: f.models)).frame(width: PanelSize.card), name: "k4-place-card-360", size: CGSize(width: PanelSize.card, height: 2200),
                                              variants: [.light, .dark])
        #endif
        f.navigator.apply(.place, detent: .large, hasQuery: true, placeID: f.find.card?.place.id)
        try await PanelSnapshot.assertMatches(cardRoot(f), name: "k4-place-docked-280", size: CGSize(width: 280, height: 2800))
    }

    /// Thursday's card: the third column of the week grid is chosen, so the outline sits off the first column and the card reads Thursday's sunrise,
    /// "Sun clears the ridge at 7:34 AM, 9 min after sunrise" (7:25 AM to 7:34 AM, D1). M1 and the terrain line, off Tuesday.
    @Test func k4PlaceCardThursday() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let place = try #require(f.find.card?.place), conditions = f.models.conditionsModel(for: place)
        let thursday = try #require(conditions.week.first { $0.kind == .goldenMorning }?.cells.first { $0.day == LocalDay(year: 2026, month: 12, day: 10) })
        conditions.select(thursday)
        #expect(await PanelFixture.wait { conditions.headlineWindow.map { LocalDay($0.span.start, in: place.timeZone) == thursday.day && $0.effectiveSpan != nil } == true })
        f.navigator.apply(.place, detent: .large, placeID: place.id)
        let width = PanelSize.widths[0]
        try await PanelSnapshot.assertMatches(cardRoot(f), name: "k4-place-thursday-\(Int(width))", size: CGSize(width: width, height: 1500))
    }

    /// Why 58 open (D2): under its caption, "Averages over the window, 7:24 AM to 8:05 AM", visibility reads 11 mi as the window's average, where
    /// Sky at Sunrise reads 12 mi at 7:00 AM. A popover on the Mac (340 wide), a disclosure under Next light on the phone.
    @Test func k4WhyOpen() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let conditions = f.models.conditionsModel(for: try #require(f.find.card?.place))
        let width = PanelMetrics.whyIsPopover ? PanelMetrics.whyPopoverWidth : PanelSize.widths[0] - 32
        try await PanelSnapshot.assertMatches(onSurface(WhyModule(conditions: conditions, now: f.models.now)).frame(width: width), name: "k4-why-\(Int(width))",
                                              size: CGSize(width: width, height: 460))
    }

    /// Now with a live score beside the forecast's (S4): the sample has no live reading, so a fixture gives one, 64 against 58.
    @Test func k4NowWithALiveScore() async throws {
        let f = try PanelFixture()
        guard let place = f.mesaArch else { Issue.record("no Mesa Arch"); return }
        f.models.openPlace(place.id)
        let card = try #require(f.find.card)
        let conditions = await f.installLiveConditions(for: card.place)
        #expect(await PanelFixture.wait { conditions.observation != nil })
        let width = PanelSize.widths[0] - 2 * PanelMetrics.margin
        try await PanelSnapshot.assertMatches(onSurface(StationNowModule(conditions: conditions, now: f.models.now)).frame(width: width), name: "k4-now-live-\(Int(width))",
                                              size: CGSize(width: width, height: 220))
    }

    /// Conditions have not answered: the header and actions are there at once, and the modules that need a forecast hold their place.
    @Test func k4PlaceCardLoading() async throws {
        let f = try PanelFixture()
        guard let place = f.mesaArch else { Issue.record("no Mesa Arch"); return }
        f.models.openPlace(place.id)
        guard let card = f.find.card else { Issue.record("no card"); return }
        f.models.conditions[place.id] = ConditionsModel(place: card.place, feed: StalledFeed(), now: { PanelFixture.clock })
        f.navigator.apply(.place, detent: .large, placeID: place.id)
        try await PanelSnapshot.assertMatches(cardRoot(f), name: "k4-place-loading", size: CGSize(width: PanelSize.widths[0], height: 1500))
    }

    /// Every outlook report at the near-term tier: the week's cells, the header chip and Next light's note say the score is not final.
    @Test func k4PlaceCardProvisional() async throws {
        let f = try PanelFixture()
        guard let place = f.mesaArch else { Issue.record("no Mesa Arch"); return }
        f.models.openPlace(place.id)
        guard let card = f.find.card else { Issue.record("no card"); return }
        #expect(await PanelFixture.wait { f.find.cardScore?.value != nil })
        let conditions = f.installProvisionalConditions(for: card.place)
        #expect(await PanelFixture.wait { conditions.headline != nil && conditions.week.flatMap(\.cells).allSatisfy { $0.score != nil } })
        f.navigator.apply(.place, detent: .large, placeID: place.id)
        try await PanelSnapshot.assertMatches(cardRoot(f), name: "k4-place-provisional", size: CGSize(width: PanelSize.widths[0], height: 1500))
    }

    // MARK: K5 Trip (wireframes 06, 10, 11)

    // The Mac's pictures of the trip are the content column's pages at 380 pt (`ColumnReferenceTests`, `TripTimelineReferenceTests`: `m3-*-380`); these are the phone's and the iPad's.
    #if os(iOS)

    @Test func k5TripThursday() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        f.selectThursday()
        f.navigator.apply(.trip, detent: .large, tripID: f.canyonCountry?.id)
        for width in PanelSize.widths {
            try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-\(Int(width))", size: CGSize(width: width, height: 1500),
                                                  variants: width == PanelSize.widths[0] ? [.light, .dark, .clock24] : [.light])
        }
        // The inspector's trip page is the root of its stack: Close where a pushed level has Back (R10-3); the other widths are the phone's
        // pushed trip and the old 300 pt column, with Back.
        try await PanelSnapshot.assertMatches(PanelSnapshot.inspectorRoot(f), name: "k5-trip-inspector-\(Int(PanelSize.inspector))",
                                              size: CGSize(width: PanelSize.inspector, height: 1400), variants: [.light, .clock24])
        #if os(iOS)
        try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-402", size: CGSize(width: 402, height: 3400), variants: [.ax3])
        #endif
    }

    /// What this reference is for: the inspector's trip page has Close, in Back's place, 44 pt on the phone-sized target and 28 on the Mac, and
    /// no Share beside it (the window's toolbar has Share, frame 10), only More. The picture is the bar and the first of the page: the header's pairs and the
    /// Costs bar's Fuel, Lodging and Total, cut at 143 pt, between the figures and the captions under them, so no line of text is sliced by the edge.
    @Test func k5TripInspectorClose() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        f.navigator.apply(.trip, detent: .large, tripID: f.canyonCountry?.id)
        try await PanelSnapshot.assertMatches(PanelSnapshot.inspectorRoot(f), name: "k5-trip-inspector-close-\(Int(PanelSize.inspector))",
                                              size: CGSize(width: PanelSize.inspector, height: 143), variants: [.light])
    }

    /// A trip as the shells open it, with nothing selecting a day for them (DESIGN 2.5): the model opens on day 1, so the strip marks Tue 8 and the
    /// "Day 1 · Tue, Dec 8" block and the day's light bar sit under it, wireframes 06 and 10.
    @Test func k5TripOpened() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        f.navigator.apply(.trip, detent: .large, tripID: f.canyonCountry?.id)
        try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-opened-\(Int(PanelSize.widths[0]))", size: CGSize(width: PanelSize.widths[0], height: 1500))
    }

    @Test func k5TripOtherDays() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        guard let id = f.canyonCountry?.id else { return }
        for day in [0, 3] {
            f.models.buildModel(for: id).selectDay(day)
            f.navigator.apply(.trip, detent: .large, tripID: id)
            try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-day\(day + 1)-\(Int(PanelSize.widths[0]))", size: CGSize(width: PanelSize.widths[0], height: 1500))
        }
    }

    @Test func k5TripEmpty() async throws {
        let f = try PanelFixture()
        guard let recon = f.models.library.trips.first(where: { $0.name == "Moab Recon" }) else { Issue.record("no Moab Recon"); return }
        let model = f.models.buildModel(for: recon.id)
        model.open()
        #expect(await PanelFixture.wait { model.header != nil })
        f.navigator.apply(.trip, detent: .large, tripID: recon.id)
        try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-empty", size: size(.large, PanelSize.widths[0]))
    }

    #if os(iOS)
    /// The iPhone's disclosure: the leave-by arithmetic open under the Leave row (D11), as a tap on the row leaves it.
    @Test func k5TripLeaveByOpen() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        f.selectThursday()
        let trip = try #require(f.canyonCountry?.id)
        let model = f.models.buildModel(for: trip)
        let leave = try #require(TripTimeline.items(day: 2, rows: model.rows, locale: Locale(identifier: "en_US")).first { if case .leave(let l) = $0.kind { l.arithmetic != nil } else { false } })
        f.navigator.apply(.trip, detent: .large, tripID: trip)
        try await PanelSnapshot.assertMatches(TripView(models: f.models, tripID: trip, openLeave: leave.id).environment(\.panelPresentation, .sheet), name: "k5-trip-leave-open-402",
                                              size: CGSize(width: 402, height: 1500))
    }
    #endif

    /// A trip that is not in the library (deleted while its page was open) says so in words, not with a skeleton that never resolves.
    @Test func k5TripNotFound() async throws {
        let f = try PanelFixture()
        f.navigator.apply(.trip, detent: .large, tripID: UUID())
        try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-notfound", size: size(.large, PanelSize.widths[0]))
    }

    /// Every drive is being worked out (the router never answers): Leave and Park read "–:––", Drive says so and keeps its height, Walk in
    /// and Set up keep their times; the header's Driving and Distance and the day's driving read "–" (DESIGN 2.5 States).
    @Test func k5TripDrivesLoading() async throws {
        let f = try PanelFixture()
        let model = try #require(f.stallDrives())
        model.open()
        #expect(await PanelFixture.wait(.seconds(30)) { !model.rows.isEmpty && model.isLoadingDrives })
        model.selectDay(2)
        f.navigator.apply(.trip, detent: .large, tripID: f.canyonCountry?.id)
        try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-drives-loading", size: CGSize(width: PanelSize.widths[0], height: 1500))
    }

    #endif

    // MARK: K6 Go (wireframes 07 and 08)

    /// The small detent is the tray's own height, measured at this width (DESIGN 7.1), so nothing is clipped and nothing is left empty.
    private func go(_ sample: GoSample, detent: PanelDetent, width: CGFloat, name: String, variants: [PanelVariant] = [.light]) async throws {
        let f = try PanelFixture(goSample: sample)
        f.navigator.apply(.go, detent: detent)
        // A tray reports its height; no trip running reports none, and draws in the plain small height.
        let measured = detent == .small ? try await PanelSnapshot.goTrayHeight(root(f), width: width) : 0
        let height = measured > 0 ? measured : PanelSize.height(detent, width: width)
        try await PanelSnapshot.assertMatches(root(f), name: "k6-go-\(name)-\(Int(width))-\(detent.rawValue)", size: CGSize(width: width, height: height), variants: variants)
    }

    @Test func k6GoLeaveSoon() async throws {
        for width in PanelSize.widths {
            for detent in [PanelDetent.small, .medium] {
                try await go(.leaveSoon, detent: detent, width: width, name: "leaveSoon", variants: width == PanelSize.widths[0] ? [.light, .dark] : [.light])
            }
        }
        try await go(.leaveSoon, detent: .small, width: PanelSize.widths[0], name: "leaveSoon", variants: [.clock24])
    }

    @Test func k6GoStates() async throws {
        let w = PanelSize.widths[0]
        try await go(.armedEarly, detent: .small, width: w, name: "armedEarly")
        try await go(.leaveNow, detent: .small, width: w, name: "leaveNow")
        try await go(.drivingOnTime, detent: .small, width: w, name: "drivingOnTime")
        try await go(.drivingLate, detent: .small, width: w, name: "drivingLate")
        try await go(.drivingMissed, detent: .small, width: w, name: "drivingMissed")
        try await go(.atStopShooting, detent: .medium, width: w, name: "atStopShooting")
        try await go(.atStopStayCost, detent: .small, width: w, name: "atStopStayCost")
        try await go(.paused, detent: .small, width: w, name: "paused")
        try await go(.paused, detent: .medium, width: w, name: "paused")
        try await go(.finished, detent: .medium, width: w, name: "finished")
        try await go(.idle, detent: .small, width: w, name: "idle")
        #if os(macOS)
        // A column that takes the title onto two lines: "is finished" stays together on the second (6.1, Line breaks).
        try await go(.finished, detent: .medium, width: 320, name: "finished-narrow")
        #endif
    }
}

/// A conditions feed that never answers: the place card's loading state.
@MainActor
final class StalledFeed: ConditionsFeed {
    func state(for placeID: UUID, day: LocalDay) -> ConditionsLoadState { .loading(previous: nil) }
    func request(_ place: Place, day: LocalDay, priority: ConditionsPriority) {}
    func refresh(_ place: Place, day: LocalDay, priority: ConditionsPriority) {}
    func cancel(_ placeID: UUID, day: LocalDay) {}
    func live(for place: Place) async -> LiveConditions { await withCheckedContinuation { (_: CheckedContinuation<LiveConditions, Never>) in } }
}
