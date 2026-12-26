import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterConditions
import IterGoActivity
import IterModel
import IterUI
@testable import IterScreens

/// What the screens say, against docs/redesign/wireframes/SAMPLE-DATA.md, and that `PanelRoot` follows `AppNavigator`. The words are built by
/// the same functions the views call (`PanelMapping`, `PlaceText`, `TripTimeline`, `GoTrayText`), so a line asserted here is the line drawn.
@MainActor @Suite(.serialized) struct PanelScreenTests {
    static let us = Locale(identifier: "en_US")

    /// The kit writes "7:24 AM" with a narrow no-break space and "Dec 8 – 11" with thin spaces around the dash, as the system's formats do; a
    /// test reads them as plain spaces.
    private func p(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{2009}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    // MARK: Navigation

    @Test func theScreenFollowsTheNavigator() throws {
        let f = try PanelFixture(goSample: .drivingMissed)   // a hosted Go: only then does anything make the tray the root
        let nav = f.navigator
        func screen() -> PanelScreen { PanelScreen(root: nav.root, top: nav.top) }
        let place = UUID(), trip = UUID(), stop = UUID()

        #expect(screen() == .home)
        nav.beginSearch()
        #expect(screen() == .suggestions && nav.detent == .large)
        nav.showResults()
        #expect(screen() == .results && nav.detent == .medium, "Return replaces Suggestions with Results")
        nav.showPlace(place)
        #expect(screen() == .place(place))
        nav.back()
        #expect(screen() == .results, "Back steps one level")
        nav.clearSearch()
        #expect(screen() == .home)
        nav.showTrip(trip)
        #expect(screen() == .trip(trip))
        nav.showStop(trip: trip, stop: stop)
        #expect(screen() == .stop(trip: trip, stop: stop))
        nav.back(); nav.back()
        #expect(screen() == .home)
        nav.showAllTrips()
        #expect(screen() == .seeAll)
        nav.startGo()
        #expect(screen() == .goTray && nav.detent == .small)
        nav.showHomeOverGo()
        #expect(screen() == .homeOverGo)
        nav.endGo()
        #expect(screen() == .home)
    }

    @Test func theLaunchStatesLandOnTheirScreens() throws {
        let f = try PanelFixture(goSample: .drivingMissed)   // a hosted Go: only then does anything make the tray the root
        let nav = f.navigator
        let id = UUID()
        nav.apply(.suggest);  #expect(PanelScreen(root: nav.root, top: nav.top) == .suggestions)
        nav.apply(.results);  #expect(PanelScreen(root: nav.root, top: nav.top) == .results)
        nav.apply(.place, placeID: id); #expect(PanelScreen(root: nav.root, top: nav.top) == .place(id))
        nav.apply(.trip, tripID: id); #expect(PanelScreen(root: nav.root, top: nav.top) == .trip(id))
        nav.apply(.go);       #expect(PanelScreen(root: nav.root, top: nav.top) == .goTray && nav.detent == .small)
        nav.apply(.home);     #expect(PanelScreen(root: nav.root, top: nav.top) == .home)
    }

    @Test func aLevelAddressedByRouteDrawsThatLevelAndNoOther() throws {
        let f = try PanelFixture(goSample: .drivingMissed)   // a hosted Go: only then does anything make the tray the root
        let nav = f.navigator, models = f.models
        let place = UUID(), trip = UUID(), stop = UUID()
        func screen(_ level: PanelRoute?) -> PanelScreen { PanelRoot(models: models, level: level).screen }

        nav.beginSearch(); nav.showResults(); nav.showPlace(place)   // Results, then a place card over it
        #expect(PanelRoot(models: models).screen == .place(place), "without a level the view follows the navigator's top, as before")
        #expect(screen(nil) == .home && screen(.results) == .results && screen(.place(place)) == .place(place))
        #expect(screen(.suggestions) == .suggestions && screen(.home) == .homeOverGo)
        #expect(screen(.trip(trip)) == .trip(trip) && screen(.stop(trip: trip, stop: stop)) == .stop(trip: trip, stop: stop))
        #expect(screen(.allTrips) == .seeAll && screen(.savedPlaces) == .seeAll)
        nav.startGo()
        #expect(screen(nil) == .goTray, "the root page is the Go tray while Go is the root")
        #expect(screen(.results) == .results && PanelRoot(models: models).screen == .goTray)
    }

    // MARK: Home (SAMPLE-DATA 1; wireframes 02 and 03)

    @Test func homeRowsReadAsTheSheetDoes() async throws {
        let f = try PanelFixture()
        #expect(await f.settleHome())
        let m = f.models, rows = m.library.homePlaces
        // name, the compact line (window, start, day), drive figure, chip score
        let sheet: [(String, String, String, Int)] = [
            ("Mesa Arch", "Sunrise 7:24 AM tomorrow", "about 38 min drive", 58),
            ("Delicate Arch", "Golden hour 4:14 PM tomorrow", "about 22 min drive", 31),
            ("Goblin Valley", "Golden hour 4:20 PM tomorrow", "about 1 h 52 min drive", 46),
            ("Horseshoe Bend", "Sunrise 7:26 AM tomorrow", "about 4 h 45 min drive", 85),
            ("Tunnel View", "Golden hour 3:59 PM tomorrow", "about 16 h 32 min drive", 58),
        ]
        #expect(rows.map(\.name) == sheet.map(\.0))
        for (row, expected) in zip(rows, sheet) {
            let score = try #require(row.score), figure = try #require(PanelMapping.figure(row.drive))
            #expect(p(PanelMapping.windowLine(score, now: m.now, locale: Self.us)).hasPrefix(expected.1), "\(row.name): \(PanelMapping.windowLine(score, now: m.now, locale: Self.us))")
            #expect(p(RowText.driveFigure(seconds: figure.seconds, isEstimate: !figure.isRoadRoute, locale: Self.us)) == expected.2)
            #expect(score.value == expected.3)
            #expect(PanelMapping.chip(score, device: PanelFixture.denver, now: m.now, locale: Self.us).caption?.dayWord == "tomorrow")
        }
        #expect(m.library.savedPlaces.count == 8, "Show All 8")
    }

    @Test func theNextTripCardCountsToTheFirstStop() async throws {
        let f = try PanelFixture()
        let library = f.models.library
        let trip = try #require(library.nextTrip), start = try #require(library.nextTripStart)
        #expect(trip.name == "Canyon Country" && trip.stopCount == 9)
        #expect(p(TimeText.dateRange(from: trip.startDay, to: trip.endDay, today: library.today, locale: Self.us)) == "Dec 8 – 11")
        #expect(start.counts == .firstStop && start.stopName == "Horseshoe Bend")
        #expect(p(TimeText.countdownNumber(TimeInterval(try #require(start.minutesRemaining(at: f.models.now))) * 60, locale: Self.us)) == "21 h 24 min")
        let arrive = try #require(start.arriveBy)
        #expect(p(TimeText.timeWithDay(arrive, in: try #require(TimeZone(identifier: start.zoneIdentifier)), now: f.models.now, locale: Self.us)) == "3:44 PM tomorrow")
    }

    @Test func tripsReadTheirStartWord() throws {
        let f = try PanelFixture()
        let library = f.models.library
        let words = Dictionary(uniqueKeysWithValues: library.trips.map { ($0.name, RowText.tripStart($0.startDay, today: library.today, locale: Self.us)) })
        #expect(words["Canyon Country"] == "tomorrow" && words["Moab Recon"] == "Dec 28" && words["Eastern Sierra Autumn"] == "Jan 22, 2027")
    }

    // MARK: Suggestions and Results (wireframes 04 and 09)

    @Test func theSavedRowsOfSuggestionsKeepTheirOwnWindow() async throws {
        let f = try PanelFixture()
        f.find.text = "arch"
        #expect(await PanelFixture.wait { f.scoresAreComplete(f.find.localMatches.map { ($0.place.id, $0.score?.day) }) })
        let lines = try f.find.localMatches.map { p(PanelMapping.windowLine(try #require($0.score), now: f.models.now, locale: Self.us)) }
        #expect(lines == ["Sunrise 7:24 AM tomorrow", "Golden hour 4:14 PM tomorrow"])
        #expect(f.find.suggestions.askText == "arch")
    }

    @Test func resultsReadAsWireframe09() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        let m = f.models, rows = f.find.rows
        #expect(rows.map(\.name) == ["Mesa Arch", "Dead Horse Point"])
        let sheet: [(String, String, Bool, Int, String)] = [("about 38 min drive", "Arch · 1 source", true, 58, "7:24 AM"), ("about 22 min drive", "Viewpoint · 1 source", false, 55, "7:23 AM")]
        for (row, expected) in zip(rows, sheet) {
            let figure = try #require(PanelMapping.figure(row.drive)), score = try #require(row.score)
            #expect(p(RowText.driveFigure(seconds: figure.seconds, isEstimate: !figure.isRoadRoute, locale: Self.us)) == expected.0)
            #expect(p(RowText.resultDetail(kind: row.kindsText, sourceCount: row.sourceNames.count, locale: Self.us)) == expected.1)
            #expect(row.isSaved == expected.2 && score.value == expected.3)
            #expect(p(TimeText.time(score.start, in: score.timeZone, locale: Self.us)) == expected.4)
            #expect(PanelMapping.chip(score, device: PanelFixture.denver, now: m.now, locale: Self.us).caption?.text == "tomorrow")
        }
        let target = try #require(f.find.resolvedScoreTarget)
        #expect(LightText.name(try #require(target.window)) == "Sunrise" && target.dayOffset == 1)
    }

    #if os(macOS)
    /// The Mac's rows and page say nothing twice: no count of sources in a row, no day under a chip the day filter names, no foot. The day is back when the filter is another day, and VoiceOver
    /// reads it either way.
    @Test func theMacsResultsSayTheDayAndTheSourcesOnce() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        let filter = try #require(f.find.resolvedScoreTarget)
        #expect(filter.dayOffset == 1)
        for (row, kind) in zip(f.find.rows, ["Arch", "Viewpoint"]) {
            #expect(PanelMapping.resultDetail(row, countsSources: false, locale: Self.us).text == kind, "no \"1 source\"")
            let score = try #require(row.score), chip = PanelMapping.chip(score, device: PanelFixture.denver, now: f.models.now, locale: Self.us)
            func caption(filterDay: LocalDay?) -> String? {
                PlaceRowView(name: row.name, symbol: .system("mappin"), chip: chip, showsDayWord: ResultsView.showsDayWord(score, filterDay: filterDay)).caption(of: chip)
            }
            #expect(caption(filterDay: filter.day) == nil, "the filter says Tomorrow")
            #expect(caption(filterDay: LocalDay(year: 2026, month: 12, day: 10)) == "tomorrow" && caption(filterDay: f.models.library.today) == "tomorrow", "the filter is another day")
            #expect(caption(filterDay: nil) == "tomorrow", "each place's own window: the filter names no day")
            var abroad = chip
            abroad.caption?.zoneAbbreviation = "PST"
            #expect(PlaceRowView(name: row.name, symbol: .system("mappin"), chip: abroad, showsDayWord: false).caption(of: abroad) == "PST", "a zone that is not the device's is still said")
        }
    }

    /// What the page's foot said is in the Sources popover: the window scored for, the forecast's source and age, how many sources were asked and how long they took.
    @Test func theSourcesPopoverHoldsTheSearchsFacts() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        f.find.progress.elapsed = 2
        let facts = ResultsFacts(models: f.models, locale: Self.us).all.map { "\($0.label): \(p($0.value))" }
        #expect(facts == ["Scores for: Sunrise tomorrow, Tue, Dec 8", "Forecast: Sample data · just now", "Searched: 3 sources in 2 s"])
        #expect(SourcesPopover(models: f.models).facts.count == 3, "the popover draws them")
    }

    /// A day word that stands alone starts with a capital on the Mac, where it is drawn; the words themselves, which the phone draws and sentences use, do not change.
    @Test func aStandaloneDayWordStartsWithACapitalOnTheMac() async throws {
        let f = try PanelFixture()
        #expect(await f.settleHome())
        let trip = try #require(f.canyonCountry)
        let word = RowText.tripStartShort(trip.startDay, today: f.models.library.today, locale: Self.us)
        #expect(word == "tomorrow" && word.asStandaloneValue == "Tomorrow")
        #expect("tomorrow, Tue, Dec 8".asStandaloneValue == "Tomorrow, Tue, Dec 8" && "Dec 28".asStandaloneValue == "Dec 28" && "tomorrow · PST".asStandaloneValue == "Tomorrow · PST")
    }

    /// The Kinds menu says how many kinds are on; with none it is its name.
    @Test func theKindsMenuSaysWhenTheRowsAreFiltered() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        #expect(ResultsView.kindsTitle(f.find.kindFilters, locale: Self.us) == "Kinds")
        f.find.toggleKind(.arch)
        #expect(ResultsView.kindsTitle(f.find.kindFilters, locale: Self.us) == "Kinds · 1" && f.find.rows.map(\.name) == ["Mesa Arch"])
        f.find.toggleKind(.viewpoint)
        #expect(ResultsView.kindsTitle(f.find.kindFilters, locale: Self.us) == "Kinds · 2" && f.find.rows.count == 2)
    }

    /// The filters end inside the column at 260 and at 240 pt, whatever they say: the longest window, a date of another year, a kind on.
    @Test(arguments: [260.0, 240.0]) func theFiltersEndInsideTheSidebar(_ width: CGFloat) async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        func ends() async throws -> CGFloat {
            let probe = try await CostsSnapshot.frames(ResultsView(models: f.models).environment(\.locale, Self.us), width: width, height: 520)
            let row = try #require(probe.frame("results.filters")), kinds = try #require(probe.frame("results.kinds"))
            print("FILTERS", width, "row", row, "kinds", kinds)
            // The page's one left edge: the count, the filters and the rows' text (the rows' margin is the selection's inset of 10 and its outset).
            let count = try #require(probe.frame("results.count")), text = try #require(probe.names(withPrefix: "text").first.flatMap { probe.frame($0) })
            #expect(row.minX == ResultsView.rowMargin && count.minX == row.minX && text.minX == row.minX && kinds.width > 0, "\(count) \(row) \(text)")
            return row.maxX
        }
        #expect(try await ends() <= width - PanelMetrics.margin)
        f.find.toggleKind(.arch)
        f.find.scoreTarget = FindScoreTarget(window: .kind(.goldenEvening), day: .date(LocalDay(year: 2027, month: 1, day: 22)))
        #expect(try await ends() <= width - PanelMetrics.margin)
        f.find.scoreTarget.window = .placesOwn
        #expect(try await ends() <= width - PanelMetrics.margin)
    }

    /// A saved place's second line in the Mac's sidebar: the day, then the time. The chip's symbol names the window, and VoiceOver reads the whole sentence (`windowLine`).
    @Test func aSavedPlacesSecondLineInTheSidebarIsTheDayAndTheTime() async throws {
        let f = try PanelFixture()
        #expect(await f.settleHome())
        let lines = try f.models.library.homePlaces.prefix(3).map { p(PanelMapping.dayTimeLine(try #require($0.score), now: f.models.now, locale: Self.us)) }
        #expect(lines == ["Tomorrow 7:24 AM", "Tomorrow 4:14 PM", "Tomorrow 4:20 PM"])
    }
    #endif

    // MARK: Place card (SAMPLE-DATA 3; wireframes 05 and 09)

    @Test func theFactsLineNamesWhereTheCardWasOpenedFrom() async throws {
        let library = try PanelFixture()
        #expect(await library.settlePlaceCard(fromResults: false))
        let card = try #require(library.find.card)
        #expect(p(PlaceText.factsLine(card, result: nil, locale: Self.us)) == "Desert · about 38 min drive · Saved")

        let results = try PanelFixture()
        #expect(await results.settlePlaceCard(fromResults: true))
        let fromResults = try #require(results.find.card)
        #expect(p(PlaceText.factsLine(fromResults, result: results.find.rows.first { $0.id == fromResults.id }, locale: Self.us)) == "Arch · about 38 min drive · Single source")
    }

    @Test func nextLightIsSunriseTomorrow() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let place = try #require(f.find.card?.place), conditions = f.models.conditionsModel(for: place)
        let h = try #require(conditions.headline), w = try #require(conditions.windows.first { $0.kind == h.kind })
        #expect(h.kind == .goldenMorning && h.value == 58 && h.band == .good && h.confidence == .high)
        #expect(p(TimeText.time(w.span.start, in: place.timeZone, locale: Self.us)) == "7:24 AM")
        #expect(p(TimeText.countdownNumber(w.span.start.timeIntervalSince(f.models.now), locale: Self.us)) == "13 h 04 min")
        #expect(p(PlaceText.lightEnds(w, zone: place.timeZone, locale: Self.us)) == "golden until 8:05 AM")
        #expect(PlaceText.terrainLine(w, zone: place.timeZone, locale: Self.us).map(p) == "Sun clears the ridge at 7:32 AM, 8 min after sunrise")
        let sunrise = conditions.week.first { $0.kind == .goldenMorning }
        #expect(sunrise?.cells.compactMap(\.score) == [58, 81, 82, 75, 27, 82, 83], "Light this week, sunrise row")
        #expect(conditions.week.first { $0.kind == .goldenMorning }?.cells.first?.isSelected == true)
        let hour = try #require(conditions.hours.last { $0.time <= w.span.start })
        #expect(Int(((hour.cloudHigh ?? 0) * 100).rounded()) == 44 && Int(((hour.cloudLow ?? 0) * 100).rounded()) == 49)
        // The Sky module's right column reads this hour (D2): 18.53 km is 11.515 mi, so 12 mi; 11 mph, 32°F, 17%.
        #expect(abs((hour.windMs ?? 0) - 5.0) < 0.1 && abs((hour.tempC ?? 9) - -0.2) < 0.1 && Int(((hour.precipChance ?? 0) * 100).rounded()) == 17)
        let visibility = try #require(hour.visibilityKm)
        #expect(p(TimeText.distance(kilometers: visibility, locale: Self.us)) == "12 mi", "Sky at Sunrise · 7:00 AM: visibility \(visibility) km")
        #expect(p(NumberText.temperature(celsius: hour.tempC ?? 0, locale: Self.us)) == "32°F" && p(NumberText.wind(metersPerSecond: hour.windMs ?? 0, fromDegrees: hour.windDirDeg, locale: Self.us)) == "11 mph WSW")
        // Why 58 reads the window's averages (D2): visibility 18.48 km, 11 mi; low cloud 50%; under the caption that says so.
        let factors = Dictionary(uniqueKeysWithValues: w.contributors.map { ($0.factor, PlaceText.factor($0, locale: Self.us)) })
        let whyVisibility = try #require(factors[.visibility]), whyLowCloud = try #require(factors[.lowCloud])
        #expect(p(whyVisibility.value) == "11 mi" && p(whyLowCloud.value) == "50%", "\(factors)")
        #expect(p(PlaceText.whyCaption(w, zone: place.timeZone, locale: Self.us)) == "Averages over the window, 7:24 AM to 8:05 AM")
    }

    /// M1: the selected week cell is the one for the selected day and the window the card shows, in any column; Thursday's card gives the
    /// Thursday figures, "7:34 AM, 9 min after sunrise" (D1, 7:25 AM to 7:34 AM).
    @Test func aWeekCellChosenOffTheFirstColumnDrivesTheCard() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let place = try #require(f.find.card?.place), conditions = f.models.conditionsModel(for: place)
        let thursday = try #require(conditions.week.first { $0.kind == .goldenMorning }?.cells.first { $0.day == LocalDay(year: 2026, month: 12, day: 10) })
        conditions.select(thursday)
        #expect(await PanelFixture.wait { conditions.headlineWindow.map { LocalDay($0.span.start, in: place.timeZone) == thursday.day && $0.effectiveSpan != nil } == true })
        let selected = try #require(WeekModule(conditions: conditions, isNarrow: false).selection(conditions.week))
        #expect(selected == WeekGrid.Selection(column: thursday.dayOffset, kind: .goldenMorning) && thursday.dayOffset == 3, "\(selected): the week counts from today, Monday")
        #expect(conditions.week.flatMap(\.cells).filter(\.isSelected).map(\.day) == [thursday.day])
        let detail = try #require(conditions.headlineWindow)
        let line = try #require(PlaceText.terrainLine(detail, zone: place.timeZone, locale: Self.us))
        #expect(p(line) == "Sun clears the ridge at 7:34 AM, 9 min after sunrise")
        #expect(p(TimeText.time(detail.span.start, in: place.timeZone, locale: Self.us)) == "7:25 AM", "the sunrise window of Thursday, not Tuesday's 7:24 AM")
    }

    /// S4: Now shows the live score beside the forecast's when there is a live reading.
    @Test func nowShowsTheLiveScoreBesideTheForecast() async throws {
        let f = try PanelFixture()
        guard let place = f.mesaArch else { Issue.record("no Mesa Arch"); return }
        f.models.openPlace(place.id)
        let card = try #require(f.find.card)
        let conditions = await f.installLiveConditions(for: card.place)
        #expect(await PanelFixture.wait { conditions.observation != nil })
        let reading = try #require(conditions.live?.reading)
        #expect(reading.score == 64 && reading.forecastScore == 58)
        #expect(conditions.observation.map { !$0.isOld } == true, "the Now module draws only for an observation under 90 min old")
    }

    /// L9: one row per distinct source, with what it supplies; a sample run's figures are one row, which were one line each.
    @Test func theSourcesModuleIsOneRowPerDistinctSource() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let place = try #require(f.find.card?.place), conditions = f.models.conditionsModel(for: place)
        let facts = conditions.freshness
        #expect(facts.count > 1)
        for g in conditions.freshnessGroups {
            let rows = PlaceText.sourceRows(g.facts)
            #expect(Set(rows.map(\.fact.displayName)).count == rows.count, "no two rows name the same source")
            #expect(rows.flatMap(\.supplies).count == g.facts.count, "every figure is named once, under its source")
        }
        let sample = PlaceText.sourceRows(facts)
        #expect(sample.count == 1 && sample[0].supplies.count == facts.count && p(sample[0].fact.displayName) == "Sample data", "\(sample.map(\.supplies))")
    }

    /// L3: the foot is one line in every state: "Quick forecast from MET Norway", and in a sample run "Quick forecast · Sample data". The module
    /// below it cannot move when the full forecast lands, so the foot row is as tall quick as final, at every width.
    @Test func theQuickFootIsOneLineAndTheFootRowKeepsItsHeight() async throws {
        #expect(p(PlaceText.quickFoot(sourceName: "MET Norway", isSample: false, locale: Self.us)) == "Quick forecast from MET Norway")
        #expect(p(PlaceText.quickFoot(sourceName: "Sample data", isSample: true, locale: Self.us)) == "Quick forecast · Sample data")
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let place = try #require(f.find.card?.place)
        let final = f.models.conditionsModel(for: place)
        let quick = f.installProvisionalConditions(for: place)
        #expect(await PanelFixture.wait { quick.headline != nil })
        #expect(final.headline?.isProvisional == false && quick.headline?.isProvisional == true)
        func foot(_ conditions: ConditionsModel, width: CGFloat) async throws -> CGFloat {
            try await PanelSnapshot.height(NextLightModule(conditions: conditions, now: f.models.now, isNarrow: width < PanelMetrics.narrowBelow, isSample: true,
                                                           showsWhy: .constant(false)).footRow.environment(\.locale, Self.us).frame(width: width), width: width)
        }
        let line = try await PanelSnapshot.height(Text("Wg").font(IterFont.footnote), width: 300)
        for width in [338, 311, 312, 232] as [CGFloat] {
            let a = try await foot(final, width: width), b = try await foot(quick, width: width)
            // One row where the link shares it, two (the foot, then the link) where it does not: never a foot that wraps.
            let rows: CGFloat = width < 260 ? 3 : 2
            #expect(a == b && a > 0 && a < rows * line, "at \(width) pt the foot row is \(a) final and \(b) quick, a line being \(line)")
        }
    }

    /// L5: while a drive of the trip is loading, the totals that depend on it are "–": the header's Driving and Distance and the day's driving.
    @Test func totalsAreDashesWhileDrivesLoad() async throws {
        let f = try PanelFixture()
        let model = try #require(f.stallDrives())
        model.open()
        #expect(await PanelFixture.wait(.seconds(30)) { !model.rows.isEmpty && model.isLoadingDrives })
        #expect(model.rows.contains(where: TripTimeline.isLoadingDrive))
        let ready = try PanelFixture()
        #expect(await ready.settleTrip())
        #expect(!ready.models.buildModel(for: try #require(ready.canyonCountry).id).rows.contains(where: TripTimeline.isLoadingDrive))
    }

    // MARK: A score from an incomplete forecast is never drawn as final

    /// The three surfaces: a Results row (`FindScore.isQuick`), a week cell (`WeekCell.isProvisional`) and the place card's header chip
    /// (`HeadlineScore.tier`). Each carries the low-confidence dash until the full forecast replaces the score.
    @Test func aScoreFromAnIncompleteForecastCarriesTheDash() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        var score = try #require(f.find.rows.first?.score)
        #expect(score.isQuick == false && !PanelMapping.chipState(score).contains(.lowConfidence), "a complete forecast has no dash")
        score.isQuick = true
        #expect(PanelMapping.chipState(score).contains(.lowConfidence), "a quick forecast does")

        let place = try #require(f.mesaArch)
        f.models.openPlace(place.id)
        let card = try #require(f.find.card)
        let conditions = f.installProvisionalConditions(for: card.place)
        #expect(await PanelFixture.wait { conditions.headline != nil && conditions.week.flatMap(\.cells).allSatisfy { $0.score != nil } })
        let cells = conditions.week.flatMap(\.cells)
        #expect(!cells.isEmpty && cells.allSatisfy { $0.isProvisional && $0.score != nil }, "provisional cells keep their score")
        #expect(cells.allSatisfy { PanelMapping.weekCell($0).isLowConfidence && PanelMapping.weekCell($0).score == $0.score }, "and are drawn dashed, never blanked")
        #expect(conditions.headline?.isProvisional == true)
    }

    // MARK: Trip, Thursday Dec 10 (SAMPLE-DATA 4; wireframe 06)

    private func describe(_ item: TimelineItem, zone: TimeZone) -> String {
        let l = Self.us
        func t(_ d: Date) -> String { TimeText.time(d, in: zone, locale: l) }
        switch item.kind {
        case .spare(let free, let leaveBy, _): return "\(t(free)) Spare \(TimeText.shortDuration(TripText.shownSeconds(from: free, to: leaveBy), style: .padded, locale: l))"
        case .leave(let leave): return "\(leave.leaveBy.map(t) ?? "–:––") \(leave.title)" + (leave.detail.map { " · " + words($0) } ?? "")
        case .drive(let d): return "\(TimeText.shortDuration(TimeInterval(d.minutes) * 60, locale: l)) · \(words(d.distance)) · \(d.basis ?? "")"
        case .skipped(let name): return "\(name) · Skipped"
        case .driveLoading: return "Working out the drive…"
        case .park(let park, let next, _, _):
            guard let park else { return "–:–– Park" }
            return "\(t(park)) Park" + (next.map { " · \(TimeText.shortDuration(TripText.shownSeconds(from: park, to: $0), locale: l)) margin" } ?? " · arrive about")
        case .walkIn(let arriveBy, let setUpBy, _): return "\(t(arriveBy)) Walk in · \(TimeText.shortDuration(TripText.shownSeconds(from: arriveBy, to: setUpBy), locale: l))"
        case .setUp(let setUpBy, let start, _): return "\(t(setUpBy)) Set up · \(TimeText.shortDuration(TripText.shownSeconds(from: setUpBy, to: start), locale: l))"
        case .stop(let s, let arriveBy):
            if s.kind != .light {
                return "\(arriveBy.map(t) ?? s.arriveAbout.map { "about " + t($0) } ?? s.time.map(t) ?? "–:––") \(s.name)" + (arriveBy != nil ? " · \(s.dwellMinutes) min stop" : "")
            }
            let line = s.windowStart.flatMap { start in s.lightEndsAt.map { StopWindowLine.parts(s.session, end: $0, zone: zone, locale: l) }.map { "\(t(start)) \(s.number) \($0.name) · \($0.detail)" } } ?? s.name
            return line + " \(s.name) \(s.score.map(String.init) ?? "–")" + (s.terrainNote.map { " · " + RowText.terrainNote(minutes: $0.minutes, isMorning: $0.side == .start, locale: l) } ?? "")
        }
    }

    /// A drive's distance as its row writes it: tenths inside a trip (6.1), the rounded form of a lone drive otherwise.
    private func words(_ distance: TimelineDistance) -> String {
        switch distance {
        case .meters(let m): TimeText.roadDistance(meters: m, locale: Self.us)
        case .tenths(let n, let unit): "\(n / 10).\(n % 10) \(unit == .miles ? "mi" : "km")"
        }
    }

    /// What a Leave row says under its title.
    private func words(_ detail: LeaveDetail) -> String {
        switch detail {
        case .status(let word): word.text(locale: Self.us)
        case .latestTimeToLeave: "Latest time to leave"
        case .noFixedArrival: "No fixed arrival"
        case .dayStart: "Day start"
        case .noRest: "No rest"
        case .eveningBefore: "Evening before"
        case .text(let t): t
        }
    }

    @Test func thursdayReadsAsWireframe06() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        let zone = PanelFixture.denver
        let items = TripTimeline.items(day: 2, rows: model.rows, locale: Self.us)
        let lines = items.map { p(describe($0, zone: zone)) }
        #expect(lines == [
            "6:08 AM Leave Lodging in Moab · Latest time to leave",
            "38 min · 27.8 mi · Estimated",
            "6:46 AM Park · 9 min margin",
            "6:55 AM Walk in · 10 min",
            "7:05 AM Set up · 20 min",
            "7:25 AM 6 Sunrise · until 8:07 AM Mesa Arch 82 · Ridge hides the first 9 min",
            "8:07 AM Spare 5 h 50 min",
            "1:57 PM Leave Mesa Arch · Fits",
            "57 min · 41.0 mi · Estimated",
            "2:54 PM Park · 10 min margin",
            "3:04 PM Walk in · 50 min",
            "3:54 PM Set up · 20 min",
            "4:14 PM 7 Golden hour · until 4:46 PM Delicate Arch 77 · Ridge hides the last 10 min",
        ], "\(lines)")
    }

    /// The arithmetic under a Leave row adds up as displayed: Mesa Arch to Delicate Arch is 4:14 PM − 20 − 50 − 10 − 57 min = 1:57 PM, with the margin
    /// the Park row shows (10 min) and the drive the Drive row shows (57 min), not the engine's 10 min 40 s and 56 min 36 s rounded.
    @Test func theLeaveArithmeticAddsUpAsDisplayed() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        var legs = 0
        for day in 0..<4 {
            for item in TripTimeline.items(day: day, rows: model.rows, locale: Self.us) {
                guard case .leave(let leave) = item.kind, let arithmetic = leave.arithmetic else { continue }
                legs += 1
                let parts = arithmetic.setUp + arithmetic.walkIn + arithmetic.margin + arithmetic.drive
                #expect(TripText.shown(arithmetic.windowStart).addingTimeInterval(-parts) == TripText.shown(arithmetic.leaveBy), "day \(day + 1): \(arithmetic)")
            }
        }
        #expect(legs >= 2)
        let thursday = TripTimeline.items(day: 2, rows: model.rows, locale: Self.us).compactMap { item -> LeaveArithmetic.Inputs? in
            if case .leave(let leave) = item.kind { leave.arithmetic } else { nil }
        }
        #expect(thursday.first.map { $0.margin == 10 * 60 && $0.drive == 57 * 60 } == true, "\(thursday)")
    }

    /// Acceptance 1 of 2.5: each row's time is the time above it plus the duration shown between them, to the minute.
    @Test func everyRowAddsUpToTheMinute() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        for day in 0..<4 {
            var drives = 0
            for item in TripTimeline.items(day: day, rows: model.rows, locale: Self.us) {
                switch item.kind {
                case .drive(let d): drives += d.minutes
                case .spare(let free, let leaveBy, _): #expect(TripText.shownSeconds(from: free, to: leaveBy) >= 600, "a spare under 10 min is Tight on the leave row, not a spare row")
                default: break
                }
            }
            let header = try #require(model.rows.compactMap { row -> BuildDayHeader? in if row.day == day, case .dayHeader(let h) = row.kind { h } else { nil } }.first)
            #expect(drives == header.drivingShownMinutes, "day \(day + 1): the drives shown add up to the day's Driving")
        }
        let total = try #require(model.header)
        #expect(total.drivingShownMinutes == 595 && p(TimeText.shortDuration(total.drivingSeconds, locale: Self.us)) == "9 h 55 min")
    }

    @Test func theTripHeaderAndTheDayRead() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        let h = try #require(model.header)
        #expect(h.stopCount == 9 && TripView.distanceText(h, isLoadingDrives: false, locale: Self.us) == "432.7 mi" && h.drivingIncludesEstimate)
        #expect(model.dayItems.map(\.bestScore) == [68, 79, 82, 81] && model.dayItems.map(\.stopCount) == [2, 3, 2, 2])
        let thursday = try #require(model.rows.compactMap { row -> BuildDayHeader? in if row.day == 2, case .dayHeader(let d) = row.kind { d } else { nil } }.first)
        #expect(p(TimeText.shortDuration(thursday.drivingSeconds, locale: Self.us)) == "1 h 35 min" && NumberText.percent(thursday.moonIllumination ?? -1, locale: Self.us) == "4%")
        #expect(p(TimeText.time(try #require(thursday.light.morning?.sunrise), in: PanelFixture.denver, locale: Self.us)) == "7:25 AM")
        #expect(p(TimeText.time(try #require(thursday.light.evening?.sunset), in: PanelFixture.denver, locale: Self.us)) == "4:56 PM")
    }

    // MARK: A trip opens on a day

    /// The shells open a trip with `PanelModels.buildModel(for:)` (`Shell2.openTrip`, `TripView`), and nothing selects a day for them: the model does,
    /// by one rule. At the sample clock the trip starts tomorrow, so it opens on day 1, Tue, Dec 8, and `TripView` has its "Day 1" block and the
    /// day's light bar (the sunrise and sunset its labels read) instead of drawing the first day's timeline under the header.
    @Test func aTripOpensOnItsFirstDay() async throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry)
        f.navigator.showTrip(trip.id)
        let model = f.models.buildModel(for: trip.id)
        model.open()
        #expect(await PanelFixture.wait { !model.rows.isEmpty && model.conditionsProgress.isComplete })
        #expect(model.selectedDay == 0)
        let day = try #require(TripView(models: f.models, tripID: trip.id).dayHeader)
        #expect(day.index == 0 && p(TimeText.dateLine(day.date, today: f.models.library.today, locale: Self.us)) == "Tue, Dec 8")
        #expect(day.light.morning?.sunrise != nil && day.light.evening?.sunset != nil, "the light bar's labels")
        #expect(model.dayItems.first?.index == 0 && model.selectedDay == model.dayItems.first?.index, "the day strip marks it")
    }

    /// The rule: the day that contains now while the trip is under way; before it starts, the first day whose last window has not ended (the
    /// first); after it ends, the first. The sample trip is seeded from the clock, so it is always Dec 8 to 11 here.
    @Test func theOpeningDayFollowsTheClock() async throws {
        let f = try PanelFixture()
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        let denver = PanelFixture.denver
        func at(_ day: Int, _ hour: Int) -> Date { LocalDay(year: 2026, month: 12, day: day).at(hour: hour, minute: 0, in: denver) }
        for (now, expected) in [(at(7, 18), 0), (at(8, 5), 0), (at(10, 12), 2), (at(11, 21), 3), (at(20, 12), 0)] {
            #expect(f.models.openingDay(of: model, now: now) == expected, "at \(now)")
        }
    }

    // MARK: Go (SAMPLE-DATA 5; wireframes 07 and 08, and the table of DESIGN 7.1)

    private func tray(_ sample: GoSample) -> GoTrayLines {
        GoTrayText.lines(sample.snapshot(now: sample.renderNow), now: sample.renderNow, device: PanelFixture.denver, locale: Self.us)
    }

    @Test func leaveSoonReadsAsWireframe07() {
        let l = tray(.leaveSoon)
        #expect(l.status?.text(locale: Self.us) == "Nearly time" && l.overline == "Leave in" && p(l.display) == "11 min")
        #expect(p(l.line.spoken) == "by 4:28 PM today · Mesa Arch")
        #expect(l.facts.map { p("\($0.label) \($0.value)") } == ["Drive · live 1 h 20 min", "Arrive 5:48 PM", "Blue hour 6:29 PM"])
        #expect(l.action == .navigate)
    }

    @Test func theOtherGoCasesReadByTheTableOf71() {
        func read(_ s: GoSample) -> [String] { let l = tray(s); return [l.status?.text(locale: Self.us) ?? l.info ?? "", l.overline, l.display, l.line.spoken].map(p) }
        #expect(read(.armedEarly) == ["On time", "Leave", "6:23 AM", "tomorrow, Sun, Oct 25 · Fisher Towers"])
        #expect(read(.betweenStops) == ["On time", "Leave in", "22 min", "by 4:39 PM today · Mesa Arch"])
        #expect(read(.leaveNow) == ["Leave now", "Margin left", "13 min", "set up by 6:09 PM · Mesa Arch"])
        #expect(read(.drivingOnTime) == ["On time", "Arrive in", "21 min", "at 5:22 PM · Dead Horse Point · golden hour 5:51 PM"])
        #expect(read(.drivingLate) == ["Late · 15 min", "Arrive", "5:46 PM", "15 min after set-up should begin · golden hour 5:51 PM"])
        #expect(tray(.drivingLate).alternative.map(p) == "Or Mesa Arch for blue hour 6:29 PM · arrive 6:01 PM")
        #expect(read(.drivingMissed)[0...2] == ["Missed", "Arrive", "7:01 PM"])
        #expect(read(.atStopShooting)[0...2] == ["Fits", "Light ends in", "35 min"])
        #expect(read(.atStopStayCost)[0...2] == ["Does not fit · short 24 min", "Light ends in", "30 min"])
        #expect(read(.betweenOvernight) == ["On time", "Leave", "4:55 AM", "tomorrow, Sun, Oct 25 · Fisher Towers"])
        #expect(tray(.paused).action == .resume && tray(.finished).action == .close)
    }

    /// D4: once leave-by has passed, Arrive is what leaving now gives: 4:18 PM + 1 h 30 min = 5:48 PM (SAMPLE-DATA 5).
    @Test func arriveIsWhatLeavingNowGives() {
        let l = tray(.leaveNow)
        #expect(l.facts.map { p("\($0.label) \($0.value)") }.contains("Arrive 5:48 PM"), "\(l.facts)")
        #expect(l.facts.first { $0.label == "Arrive" }.map { p($0.value) } == "5:48 PM")
    }

    /// The drive's label says what it rests on: a router's live answer, a routed leg Build planned ("typical"), or a straight-line estimate
    /// with no route, offline or not routed yet ("estimated"). A straight-line figure is never called typical, and no word says "offline".
    @Test func theDrivesLabelSaysWhatItRestsOn() {
        let sample = GoSample.leaveSoon
        var s = sample.snapshot(now: sample.renderNow)
        for (source, label) in [(GoETASource.live, "Drive · live"), (.planned, "Drive · typical"), (.offlineEstimate, "Drive · estimated")] {
            s.drive?.source = source
            let l = GoTrayText.lines(s, now: sample.renderNow, device: PanelFixture.denver, locale: Self.us)
            #expect(l.facts.first.map { p($0.label) } == label, "\(source): \(l.facts)")
            #expect(!l.facts.contains { p($0.label).localizedCaseInsensitiveContains("offline") })
            #expect(l.facts.first.map { p($0.value) } == "1 h 20 min", "the figure is the same whatever it rests on")
        }
    }

    /// D14: line 4 breaks only between its parts and drops its window part first.
    @Test func lineFourKeepsItsPhrasesAndDropsTheWindowFirst() {
        let late = tray(.drivingLate).line
        #expect(p(late.spoken) == "15 min after set-up should begin · golden hour 5:51 PM")
        #expect(late.window == 1 && late.withoutWindow.parts.count == 1)
        #expect(late.drawn.contains("golden\u{00A0}hour\u{00A0}"), "inside a part every space is a no-break space")
        let stop = tray(.atStopStayCost).line
        #expect(stop.parts.count == 2 && stop.window == 0 && stop.withoutWindow.parts.count == 1)
        // N-S11: "after golden hour ends at 6:28 PM" is the missed line's window part, dropped before the line would wrap.
        let missed = tray(.drivingMissed).line
        #expect(p(missed.spoken) == "after golden hour ends at 6:28 PM · Dead Horse Point" && missed.window == 0 && p(missed.withoutWindow.spoken) == "Dead Horse Point")
    }

    /// L8: a title on two lines never leaves one word on the second: "is finished" stays together.
    @Test func theFinishedTitleKeepsItsLastTwoWordsTogether() {
        let finished = tray(.finished).line
        #expect(p(finished.spoken) == "Canyonlands Weekend is finished")
        #expect(finished.drawn == "Canyonlands Weekend is\u{00A0}finished")
    }

    /// L4: the small detent is the tray plus the air under the facts, rounded up to a whole point: 4 pt in the sheet and 16 on the Mac and iPad.
    @Test func theGoTrayHeightIsAWholePointAndItsAirFollowsThePresentation() async throws {
        let f = try PanelFixture(goSample: .drivingMissed)
        f.navigator.apply(.go, detent: .small)
        func height(_ presentation: PanelPresentation) async throws -> CGFloat {
            try await PanelSnapshot.goTrayHeight(PanelRoot(models: f.models, presentation: presentation), width: 402)
        }
        let sheet = try await height(.sheet), sidebar = try await height(.sidebar)
        #expect(sheet > 0 && sheet == sheet.rounded(.up) && sidebar == sidebar.rounded(.up) && sheet <= PanelMetrics.goTrayCap)
        #expect(sidebar - sheet == 12, "the sidebar's 16 pt against the sheet's 4: \(sidebar) and \(sheet)")
    }

    /// N-S10: a sample run's sky word is "Sample sky" and shortens to "Sample" before it goes; a live run's "Live sky" has no short form, and a
    /// forecast is "Forecast".
    @Test func aSampleRunsSkyWordShortensToSample() {
        func words(_ sample: GoSample, isSample: Bool) -> String {
            let w = GoTrayText.skyWord(sample.snapshot(now: sample.renderNow).sky, isSample: isSample, locale: Self.us)
            return "\(w.full) / \(w.short ?? "-")"
        }
        #expect(words(.drivingMissed, isSample: true) == "Sample sky / Sample" && words(.atStopStayCost, isSample: true) == "Sample sky / Sample")
        #expect(words(.drivingMissed, isSample: false) == "Live sky / -" && words(.nextWindowForecast, isSample: true) == "Forecast / -")
    }

    /// L11: the station's id is its first word only when that is an airport code.
    /// A duration under a minute never reads "0 min" anywhere the Panel formats one (the search's foot said "3 sources in 0 min"): the notes, the
    /// tray's facts and lateness, the status words and the foot, each given 20 seconds.
    @Test func noPanelDurationUnderAMinuteReadsZeroMinutes() throws {
        let us = Self.us
        #expect(p(PlaceText.note(.stale(age: 20), kind: .goldenMorning, locale: us)) == "The forecast is under 1 min old.")
        #expect(p(PlaceText.note(.terrainEndsWindowEarly(by: 20), kind: .goldenMorning, locale: us)) == "The ridge delays direct light by under 1 min.")
        #expect(p(StatusWord.late(by: 20).text(locale: us)) == "Late · under 1 min" && p(StatusWord.tight(spare: 20).text(locale: us)) == "Tight · under 1 min spare")
        #expect(p(PanelMapping.searched(sources: 3, elapsed: 2, locale: us)) == "3 sources in 2 s" && p(PanelMapping.searched(sources: 3, elapsed: 0.2, locale: us)) == "3 sources in under 1 s")
        var snapshot = GoSample.drivingLate.snapshot(now: GoSample.drivingLate.renderNow)
        snapshot.drive?.driveSeconds = 20
        let tray = GoTrayText.lines(snapshot, now: GoSample.drivingLate.renderNow, device: PanelFixture.denver, locale: us)
        #expect(tray.facts.contains { p($0.value) == "under 1 min" } && !tray.facts.contains { $0.value.contains("0 min") && !$0.value.contains("under") })
    }

    @Test func aStationNameThatDoesNotBeginWithACodeShowsNoId() {
        #expect(GoTrayText.stationID("KCNY Canyonlands Field") == "KCNY")
        #expect(GoTrayText.stationID("Canyonlands Field") == nil && GoTrayText.stationID("KCNYX Field") == nil && GoTrayText.stationID(nil) == nil)
    }

    /// Paused says "Paused" as its status and carries the trip name with Resume; nothing is left empty (S13).
    @Test func pausedHasAStatusAndNoEmptyDisplay() {
        let l = tray(.paused)
        #expect(l.info == "Paused" && l.display.isEmpty && l.overline.isEmpty && !l.line.isEmpty)
    }

    // MARK: D1: one figure for the terrain, in the trip and on the card

    /// Mesa Arch on Thursday: 7:25 AM to 7:34 AM. The trip's stop line and the card's terrain line give the same minutes, from the same
    /// two displayed times (the engine's 493 s is not rounded on its own).
    @Test func theTripAndTheCardSayTheSameTerrainMinutes() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        let mesa = try #require(model.stops.first { $0.name == "Mesa Arch" })
        let note = try #require(mesa.terrainNote)
        #expect(note.minutes == 9)

        let place = try #require(f.models.library.place(id: mesa.placeID))
        let conditions = f.models.conditionsModel(for: place)
        conditions.select(day: LocalDay(try #require(mesa.windowStart), in: PanelFixture.denver))
        conditions.beginViewing()
        #expect(await PanelFixture.wait { conditions.headlineWindow?.effectiveSpan != nil })
        let detail = try #require(conditions.headlineWindow)
        let cardNote = try #require(PlaceText.terrain(detail))
        #expect(cardNote.minutes == note.minutes && cardNote.side == note.side, "one rule, for the stop and the card")
        let line = try #require(PlaceText.terrainLine(detail, zone: PanelFixture.denver, locale: Self.us)).replacingOccurrences(of: "\u{202F}", with: " ")
        #expect(line.hasSuffix("9 min after sunrise") || line.hasSuffix("9\u{00A0}min after sunrise"), "\(line)")
    }

    // MARK: D3: Friday's fuel stop is a planned stop

    @Test func fridayAddsUpAndDrawsTheFuelStopAsPlanned() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let model = f.models.buildModel(for: try #require(f.canyonCountry).id)
        let lines = TripTimeline.items(day: 3, rows: model.rows, locale: Self.us).map { p(describe($0, zone: PanelFixture.denver)) }
        // With the container's costs store attached (item 1 of the road-trip hosts) the day starts at its Day start, 8:00 AM, as `DayStartCanyonCountry`
        // pins it and DESIGN 2.5 acceptance 9 reads it ("Friday is re-timed forward"): 8:00 + the 2 h 6 min drive = 10:06 AM at Hanksville, where the fuel
        // stop has no fixed time ("about"); its 20 min stop ends at 10:26 AM; the day's last fixed time, Leave Fuel in Hanksville at 3:28 PM, is
        // unchanged, so the spare is 3:28 - 10:26 = 5 h 02 min. The kit writes a spare's minutes zero-padded (6.1, Duration: "zero-padded only in
        // countdowns and spare"; `SpareRow`), so "5 h 02 min", where acceptance 9's prose says "5 h 2 min".
        // Before the store was attached the plan ran back from that 3:28 PM: 12:44 PM Leave Delicate Arch, 2:50 PM Park (18 min margin), 3:08 PM Fuel + 20 min.
        #expect(lines.prefix(6) == [
            "8:00 AM Leave Delicate Arch · Day start",
            "2 h 6 min · 91.5 mi · Estimated",
            "about 10:06 AM Fuel in Hanksville",
            "10:26 AM Spare 5 h 02 min",
            "3:28 PM Leave Fuel in Hanksville · Fits",
            "24 min · 17.9 mi · Estimated",
        ], "\(lines)")
        // One instant, one row: no Park row before the fuel stop, which has no fixed time (4.4's stop row), and the day's first row is the Day start.
        #expect(!lines.prefix(6).contains { $0.contains("Park") || $0.contains("No fixed arrival") || $0.contains("Latest time to leave") }, "\(lines)")
    }

    // MARK: D10, N8: drives still being worked out

    @Test func aLegWhoseDriveIsLoadingHasNoTimesButKeepsItsRows() async throws {
        let f = try PanelFixture()
        let model = try #require(f.stallDrives())
        model.open()
        #expect(await PanelFixture.wait(.seconds(30)) { !model.rows.isEmpty && model.isLoadingDrives })
        let items = TripTimeline.items(day: 2, rows: model.rows, locale: Self.us)
        let lines = items.map { p(describe($0, zone: PanelFixture.denver)) }
        #expect(lines.contains("–:–– Leave Lodging in Moab") && lines.contains("Working out the drive…") && lines.contains("–:–– Park"), "\(lines)")
        #expect(lines.contains { $0.hasPrefix("6:55 AM Walk in") } && lines.contains { $0.hasPrefix("7:05 AM Set up") }, "Walk in and Set up keep their times")
    }

    // MARK: D12: one rule for a dash

    @Test func aDashIsLowConfidenceOrQuick() {
        #expect(PanelMapping.isDashed(isLowConfidence: true, isProvisional: false))
        #expect(PanelMapping.isDashed(isLowConfidence: false, isProvisional: true))
        #expect(!PanelMapping.isDashed(isLowConfidence: false, isProvisional: false))
    }

    @Test func aQuickResultSaysSoInItsThirdLine() async throws {
        let f = try PanelFixture()
        #expect(await f.settleResults())
        var row = try #require(f.find.rows.first)
        row.score?.isQuick = true
        // L2: no source count until the score is final, so the line ends whole.
        #expect(p(PanelMapping.resultDetail(row, locale: Self.us).text) == "Quick forecast · Arch")
        row.score?.isQuick = false
        #expect(p(PanelMapping.resultDetail(row, locale: Self.us).text) == "Arch · 1 source")
    }
}
