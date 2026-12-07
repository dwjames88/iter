import Foundation
import Observation
import IterModel
import IterSky
import IterConditions
import IterAstro

// A Sky Index score for each result, fed lazily by the shared `ConditionsStore` (BLUEPRINT §7, step 9): rows in view are
// asked for first, a quick score stays on screen until the complete one replaces it, and a place with no score shows no number.

/// The score one row, pin or card shows: one light window of one day at one place. Never a number standing in for missing data:
/// `value` is nil while loading and when no forecast could score the window, and nil is shown as an en dash, never as 0.
public struct FindScore: Equatable, Sendable {
    public var kind: LightWindowKind
    /// The window's start (the chip's time), an instant; show it in `timeZone`.
    public var start: Date
    /// The window's end (DESIGN.md E6: "ended" is judged against it).
    public var end: Date
    /// The place's own calendar day the window belongs to, in `timeZone`.
    public var day: LocalDay
    public var value: Int?
    /// The band of `value` (`LightBand`, IterSky); nil when there is no value.
    public var band: LightBand?
    public var confidence: Confidence?
    /// True while the store is still fetching and there is nothing to show yet. A shown score is never "loading".
    public var isLoading: Bool
    public var zoneIdentifier: String
    /// When the forecast behind the number was fetched ("as of 6:29 AM" on a stale chip); nil when there is no value.
    public var asOf: Date?
    /// The forecast source behind the number; nil when there is no value.
    public var source: SourceID?
    /// The forecast is older than the engine's limit (3 h): the chip carries the clock badge.
    public var isStale: Bool
    /// The number comes from the quick forecast and the complete one is still on its way: it may move (DESIGN.md 6.3, "Quick forecast").
    /// Never true without a value.
    public var isQuick: Bool
    /// False when the sun does not produce this window on this day (polar day or night): `start` and `end` are then only the day's
    /// start and mean nothing.
    public var hasWindow: Bool
    /// The place's zone is a guess from longitude, so `start` and `end` are an hour out in daylight time at worst: show the time as
    /// approximate, not as exact (`PlaceZone.Basis.estimate`).
    public var zoneIsEstimate: Bool

    public var timeZone: TimeZone { TimeZone(identifier: zoneIdentifier) ?? .gmt }
    public var isLowConfidence: Bool { confidence == .low }

    /// The zone abbreviation to put beside `start` ("PST"), or nil when the clock at the place reads the same as `reference`'s at that
    /// instant (offsets compared, not names). `reference` is the device's zone, which the view knows.
    public func zoneAbbreviation(comparedTo reference: TimeZone) -> String? { PlaceZone.abbreviation(of: timeZone, at: start, comparedTo: reference) }

    /// What the chip shows in the score's place.
    public enum State: Equatable, Sendable {
        /// "–" with a pulse: asked for, not answered.
        case loading
        /// "–" and the words "No forecast": nothing could score the window.
        case noForecast
        case scored
    }
    public var state: State { value != nil ? .scored : (isLoading ? .loading : .noForecast) }

    /// Whole calendar days from today to the window's day, today taken in the place's own zone at `now`: 0 today, 1 tomorrow,
    /// negative for a day already gone. The caller passes the clock; nothing here reads one.
    public func daysFromToday(now: Date) -> Int { LocalDay(now, in: timeZone).days(to: day) }

    public init(kind: LightWindowKind, start: Date, end: Date? = nil, day: LocalDay? = nil, value: Int?, band: LightBand? = nil,
                confidence: Confidence?, isLoading: Bool, zoneIdentifier: String, asOf: Date? = nil, source: SourceID? = nil,
                isStale: Bool = false, isQuick: Bool = false, hasWindow: Bool = true, zoneIsEstimate: Bool = false) {
        self.kind = kind
        self.start = start
        self.end = end ?? start
        self.day = day ?? LocalDay(start, in: TimeZone(identifier: zoneIdentifier) ?? .gmt)
        self.value = value
        self.band = band
        self.confidence = confidence
        self.isLoading = isLoading
        self.zoneIdentifier = zoneIdentifier
        self.asOf = asOf
        self.source = source
        self.isStale = isStale
        self.isQuick = isQuick
        self.hasWindow = hasWindow
        self.zoneIsEstimate = zoneIsEstimate
    }
}

extension LocalDay {
    /// Whole days from this day to `other` (calendar days, so a daylight-saving day counts as one).
    func days(to other: LocalDay) -> Int {
        let utc = TimeZone(identifier: "UTC")!
        return Int((other.noon(in: utc).timeIntervalSince(noon(in: utc)) / 86_400).rounded())
    }
}

/// The part of the Conditions stage Find uses, protocol-typed so tests and previews inject a fake. `ConditionsStore` is wrapped by
/// `StoreFindScores`.
@MainActor
public protocol FindScoreSource: AnyObject {
    /// What the slot has now. Reads observable state, so a model that reads it inside observation tracking hears about changes.
    func state(for placeID: UUID, day: LocalDay) -> ConditionsLoadState
    func request(_ place: Place, day: LocalDay, priority: ConditionsPriority)
    func setVisible(_ placeIDs: Set<UUID>)
    func cancel(_ placeID: UUID, day: LocalDay)
}

/// The real thing: the container's shared `ConditionsStore`.
@MainActor
public final class StoreFindScores: FindScoreSource {
    private let store: ConditionsStore
    public init(_ store: ConditionsStore) { self.store = store }

    public func state(for placeID: UUID, day: LocalDay) -> ConditionsLoadState { store.state(for: placeID, day: day) }
    public func setVisible(_ placeIDs: Set<UUID>) { store.setVisible(placeIDs) }

    public func request(_ place: Place, day: LocalDay, priority: ConditionsPriority) {
        // A slot that already has a complete report is not asked for again.
        if case .ready(let report) = store.state(for: place.id, day: day), report.tier == .complete { return }
        store.request(place, day: day, priority: priority)
    }

    public func cancel(_ placeID: UUID, day: LocalDay) {
        // Only an unfinished load is stopped; a report already held is kept.
        if case .loading = store.state(for: placeID, day: day) { store.cancel(placeID, day: day) }
    }
}

extension FindScore {
    /// The window a result's chip scores: the place's intent window if scored, else the best scored window of daytime light
    /// still to come. A night window never stands in for a daytime intent (the rule on `LightIntent`): once golden and blue
    /// hour have passed, the chip shows no number rather than the night's 0 (a bright moon scores a night window 0, which is
    /// true of astrophotography and says nothing about the light a result is being picked for). A place whose own intent is
    /// night is scored on night. With `kind` set, only that window answers: no other stands in for it.
    static func scoredWindow(_ r: SkyReport, intent: LightIntent, kind: LightWindowKind? = nil) -> (kind: LightWindowKind, score: SkyScore)? {
        if let kind {
            guard let w = r.daylight.window(kind), let s = w.assessment.skyScore else { return nil }
            return (kind, s)
        }
        if let w = r.daylight.headline(for: intent), let s = w.assessment.skyScore { return (w.kind, s) }
        guard intent != .night else { return nil }
        var best: (kind: LightWindowKind, score: SkyScore)?
        for w in r.daylight.windows.sorted(by: { $0.span.start < $1.span.start }) where w.kind.isDaytimeLight {
            guard let s = w.assessment.skyScore else { continue }
            if best == nil || s.value > best!.score.value { best = (w.kind, s) }
        }
        return best
    }

    static func headline(_ r: SkyReport, intent: LightIntent) -> HeadlineScore? {
        scoredWindow(r, intent: intent).map { ConditionsDerivation.score($0.score, kind: $0.kind, tier: r.tier) }
    }

    /// The sun's own geometry, for the windows of a day before any report has arrived (no weather, no network).
    static let engine = LightEngine(ephemeris: Astronomy())

    /// The windows that answer a target: the one `kind`, or the windows of the place's own intent.
    static func targetKinds(for place: Place, kind: LightWindowKind?) -> [LightWindowKind] {
        kind.map { [$0] } ?? place.defaultIntent.windows
    }

    /// How many days ahead "next" looks before it gives up and says today (the sun produces no such window in between).
    static let nextLookahead = 4

    /// "Next" (DESIGN.md E6): the first day, from today in the place's zone, on which the window has not ended at `now`. The
    /// window is `kind`, or the place's own intent window(s). Judged from the sun's geometry, so it needs no forecast and asks
    /// the store for one day only.
    static func nextDay(for place: Place, kind: LightWindowKind?, now: Date) -> LocalDay {
        let today = LocalDay(now, in: place.timeZone)
        let kinds = Set(targetKinds(for: place, kind: kind))
        for offset in 0..<nextLookahead {
            let day = today.adding(days: offset)
            if engine.windows(for: place, on: day).contains(where: { kinds.contains($0.kind) && $0.span.end > now }) { return day }
        }
        return today
    }

    /// The score for a slot of `day` (the place's today at `now` when nil): the window `kind` asks for, else the place's intent
    /// window if scored, else the best scored window left that day; with no number when the slot holds nothing that scores.
    /// Its times are the report's window when there is one, else the sun's geometry for that day, never the clock.
    @MainActor static func make(state: ConditionsLoadState?, place: Place, now: Date, day: LocalDay? = nil, kind: LightWindowKind? = nil,
                                zoneIsEstimate: Bool = false) -> FindScore? {
        let zone = place.timeZone
        let day = day ?? LocalDay(now, in: zone)
        let loading = state?.isLoading ?? true
        let report = state?.report
        if let report, let found = scoredWindow(report, intent: place.defaultIntent, kind: kind) {
            let span = report.daylight.window(found.kind)?.span ?? engine.sessionWindow(for: place, kind: found.kind, on: day)
            return FindScore(kind: found.kind, start: span?.start ?? day.start(in: zone), end: span?.end, day: day, value: found.score.value,
                             band: found.score.band, confidence: found.score.confidence, isLoading: false, zoneIdentifier: place.timeZoneIdentifier,
                             asOf: found.score.forecastFetchedAt, source: found.score.source, isStale: found.score.isStale,
                             isQuick: report.tier != .complete, hasWindow: span != nil, zoneIsEstimate: zoneIsEstimate)
        }
        // Nothing scorable. Say "loading" only while the store is still working on it; otherwise the chip shows no number and no spinner.
        let wanted = kind ?? place.defaultSession
        let span = report?.daylight.window(wanted)?.span ?? engine.sessionWindow(for: place, kind: wanted, on: day)
        return FindScore(kind: wanted, start: span?.start ?? day.start(in: zone), end: span?.end, day: day, value: nil, confidence: nil, isLoading: loading,
                         zoneIdentifier: place.timeZoneIdentifier, hasWindow: span != nil, zoneIsEstimate: zoneIsEstimate)
    }

    // MARK: The shared target (E6)

    /// The sun's windows at a point, as the week grid's `geometry` closure wants them.
    private static func geometry(_ probe: Place) -> (LocalDay) -> [(kind: LightWindowKind, span: TimeSpan)] {
        { day in engine.windows(for: probe, on: day).map { (kind: $0.kind, span: $0.span) } }
    }

    /// A place with nothing but a position and a zone, to ask the light engine about an area.
    static func probe(at center: Coordinate, zone: TimeZone) -> Place {
        Place(name: "", coordinate: center, timeZoneIdentifier: zone.identifier, category: .landscape, bestLight: [.sunset], origin: .user)
    }

    /// The next sunrise or sunset window that has not ended at `now`, at `center` in `zone`: its day and which window it is. The day is
    /// the first column of the week grid, found by the grid's own function (`ConditionsDerivation.week`, read for the first cell), so
    /// Results and the place card cannot disagree; the window is the one of that day, Sunrise or Sunset, that starts first and has not
    /// ended. Judged in `zone`, by `now`: nothing here reads a clock.
    static func nextLight(at center: Coordinate, zone: TimeZone, now: Date) -> (day: LocalDay, kind: LightWindowKind) {
        let probe = probe(at: center, zone: zone)
        let today = LocalDay(now, in: zone)
        let outlook = (0...ConditionsDerivation.weekStartReach).map { today.adding(days: $0) }
        let geometry = geometry(probe)
        let grid = ConditionsDerivation.week(place: probe, now: now, selectedDay: today, focus: nil, outlookDays: outlook, windows: [:], geometry: geometry)
        let day = grid.first?.cells.first?.day ?? today
        return (day, autoKind(on: day, probe: probe, now: now))
    }

    /// Which of Sunrise and Sunset the "next" window is on `day`: the one that starts first and has not ended at `now`; when both
    /// have ended (an earlier day) the evening one, the last of that day; when the sun makes neither, the morning one.
    static func autoKind(on day: LocalDay, probe: Place, now: Date) -> LightWindowKind {
        let windows = engine.windows(for: probe, on: day).filter { $0.kind == .goldenMorning || $0.kind == .goldenEvening }
        if let next = windows.filter({ $0.span.end > now }).min(by: { $0.span.start < $1.span.start }) { return next.kind }
        return windows.contains { $0.kind == .goldenEvening } ? .goldenEvening : .goldenMorning
    }

    /// The first day, from today at `center` in `zone`, on which `kind` has not ended at `now`.
    static func nextDay(of kind: LightWindowKind, at center: Coordinate, zone: TimeZone, now: Date) -> LocalDay {
        let probe = probe(at: center, zone: zone)
        let today = LocalDay(now, in: zone)
        for offset in 0..<nextLookahead {
            let day = today.adding(days: offset)
            if engine.windows(for: probe, on: day).contains(where: { $0.kind == kind && $0.span.end > now }) { return day }
        }
        return today
    }
}

extension FindScoreTarget {
    /// What this target comes to at `center` in `zone` by `now`. For the Results list that is the search area; for one place (a Home
    /// row) it is the place itself, so the same rule serves both.
    func resolve(center: Coordinate, zone: TimeZone, now: Date, zoneIsEstimate: Bool = false) -> ResolvedScoreTarget {
        let today = LocalDay(now, in: zone)
        func make(_ window: LightWindowKind?, _ day: LocalDay?, follows: Bool = false) -> ResolvedScoreTarget {
            ResolvedScoreTarget(window: window, day: day, dayOffset: day.map { today.days(to: $0) }, zoneIdentifier: day == nil ? nil : zone.identifier,
                                followsClock: follows, zoneIsEstimate: zoneIsEstimate)
        }
        let explicit: LocalDay? = switch day {
        case .next: nil
        case .today: today
        case .tomorrow: today.adding(days: 1)
        case .date(let d): d
        }
        switch window {
        case .placesOwn:
            return make(nil, explicit)
        case .kind(let kind):
            return make(kind, explicit ?? FindScore.nextDay(of: kind, at: center, zone: zone, now: now))
        case .nextLight:
            if let explicit {
                return make(FindScore.autoKind(on: explicit, probe: FindScore.probe(at: center, zone: zone), now: now), explicit, follows: true)
            }
            let next = FindScore.nextLight(at: center, zone: zone, now: now)
            return make(next.kind, next.day, follows: true)
        }
    }
}

extension FindModel {
    /// What the list says is on screen now (row ids). Their places are asked for first; call with the rows in view as the list
    /// scrolls. Before the first call the top of the list counts as visible.
    public func setVisibleResults(_ ids: Set<String>) {
        guard visibleResultIDs != ids else { return }
        visibleResultIDs = ids
        refreshScoreRequests()
    }

    /// The place a score id stands for, if it is a result, a local (Saved) match or the selected card.
    private func scorePlace(for id: String) -> Place? {
        if let d = raw.first(where: { $0.id == id }) { return placeForRow(d) }
        if let c = card, c.id == id { return c.place }
        return localMatches.first(where: { $0.id == id })?.place
    }

    // MARK: The target at the model's clock

    /// Where the search is, for judging "next": the centre of the area (else the map, else the first result, else you), and the zone
    /// there. Judged by `PlaceZone.resolve`: a catalogue place's zone near the centre, else the longitude estimate.
    func areaSpot() -> (center: Coordinate, zone: PlaceZone)? {
        guard let center = area?.region.center ?? region?.center ?? raw.first?.coordinate.value ?? location.current else { return nil }
        // A zone a source stated for a result near the centre is the area's; else the catalogue's or the longitude's at the model's clock.
        let stated = raw.compactMap { d in PlaceZone.stated(by: d).map { (zone: $0, metres: d.coordinate.value.distance(to: center)) } }.min { $0.metres < $1.metres }
        return (center, stated?.zone ?? PlaceZone.resolve(at: center, instant: now()))
    }

    /// The instant the rows' times are shown at: noon of the chosen day at the search area, else the model's clock.
    private func shownInstant() -> Date {
        guard let target = resolvedScoreTarget, let day = target.day, let id = target.zoneIdentifier, let zone = TimeZone(identifier: id) else { return now() }
        return day.noon(in: zone)
    }

    /// The window or day changed, or a search ended: the instant the times are shown at may have moved across a daylight-saving change, and
    /// with it whether neighbouring catalogue zones agree. Zones that rest on the catalogue or the longitude are worked out again.
    func updateZoneInstant() {
        let instant = shownInstant()
        guard instant != zoneInstant else { return }
        zoneInstant = instant
        refreshRowZones()
    }

    /// Works each row's zone out again where what it rests on may have changed: a later list can merge in a source that states a zone (or
    /// one that disagrees with the first), and the instant shown can move. A saved place's zone and a lookup's stay as they are. A score
    /// asked for in the old zone is let go, so it is asked for again in the new one.
    func refreshRowZones() {
        let instant = zoneInstant ?? now()
        for d in raw {
            guard let current = rowZones[d.id], current.basis != .library, current.basis != .lookup else { continue }
            let fresh = PlaceZone.stated(by: d) ?? PlaceZone.resolve(at: d.coordinate.value, name: d.name, instant: instant)
            guard fresh != current else { continue }
            rowZones[d.id] = fresh
            if var place = places[d.id] {
                place.timeZoneIdentifier = fresh.identifier
                places[d.id] = place
                if var c = card, c.place.id == place.id { c.place.timeZoneIdentifier = fresh.identifier; card = c }
            }
            if let target = scoreTargets[d.id] {
                scoreSource?.cancel(target.place.id, day: target.day)
                scoreTargets[d.id] = nil
                scoreValues[d.id] = nil
            }
        }
    }

    /// The target with a quick choice applied: Today or Tomorrow names the day when the day chip says "Next", as the old screens do.
    /// (With "Place's Own Window" the old per-place rule stays: `legacyDay(for:)`.)
    private func effectiveTarget(zone: TimeZone) -> FindScoreTarget {
        guard scoreTarget.day == .next, scoreTarget.window != .placesOwn, activeQuickChoice != nil else { return scoreTarget }
        let at = scoreDayOffset == 0 ? now() : now().addingTimeInterval(TimeInterval(scoreDayOffset) * 86_400)
        return FindScoreTarget(window: scoreTarget.window, day: .date(LocalDay(at, in: zone)))
    }

    /// What `scoreTarget` comes to now, for the chips and the foot ("Scores for Sunrise tomorrow, Tue, Dec 8"): one window and day for
    /// every row, judged at the search area in its zone by the model's clock. Computed on each read (a `TimelineView` re-reads it), so the
    /// day offset and the window never go stale. Nil before there is anything to judge it at.
    public var resolvedScoreTarget: ResolvedScoreTarget? {
        guard let spot = areaSpot() else { return nil }
        return effectiveTarget(zone: spot.zone.timeZone).resolve(center: spot.center, zone: spot.zone.timeZone, now: now(), zoneIsEstimate: spot.zone.isEstimate)
    }

    /// The old per-place rule: a quick choice names the day; otherwise the first day the place's window has not ended there.
    private func legacyDay(for place: Place, kind: LightWindowKind?) -> LocalDay {
        if activeQuickChoice != nil {
            let at = scoreDayOffset == 0 ? now() : now().addingTimeInterval(TimeInterval(scoreDayOffset) * 86_400)
            return LocalDay(at, in: place.timeZone)
        }
        return FindScore.nextDay(for: place, kind: kind, now: now())
    }

    /// The slot a place is scored for: one window and day for every row under the shared targets, each place's own under
    /// "Place's Own Window" with "Next".
    func scoreSlot(forID id: String, place: Place, resolved: ResolvedScoreTarget?) -> (day: LocalDay, kind: LightWindowKind?) {
        // A Saved row of Suggestions (and a place opened by name) shows that place's own window on its own next day whatever the Results
        // chips say (wireframe 04); only discovery rows share the target.
        if id.hasPrefix("place:") { return (FindScore.nextDay(for: place, kind: nil, now: now()), nil) }
        return scoreSlot(for: place, resolved: resolved)
    }

    func scoreSlot(for place: Place, resolved: ResolvedScoreTarget?) -> (day: LocalDay, kind: LightWindowKind?) {
        let kind = resolved?.window
        if let day = resolved?.day { return (day, kind) }
        return (legacyDay(for: place, kind: kind), kind)
    }

    private func zoneIsEstimate(of place: Place, id: String) -> Bool { rowZones[id]?.isEstimate ?? PlaceZone.isFixedOffset(place.timeZoneIdentifier) }

    /// Looks again at which window and day "next" means, now that the clock has moved (a window ended), and asks for the slots that
    /// changed. Call it from the minute tick of a screen that stays open; it does nothing when no tracked slot changed. The rows keep
    /// their order until the new scores have resolved (`sortPhase`).
    public func refreshScoreDays() {
        guard scoreSource != nil, !scoreTargets.isEmpty else { return }
        updateZoneInstant()
        let resolved = resolvedScoreTarget
        var moved = false
        for (id, target) in scoreTargets {
            let slot = scoreSlot(forID: id, place: target.place, resolved: resolved)
            guard slot.day != target.day || slot.kind != target.kind else { continue }
            scoreSource?.cancel(target.place.id, day: target.day)
            scoreTargets[id] = nil
            scoreValues[id] = nil
            moved = true
        }
        if moved {
            rebuildRows()
            refreshLocalMatchScores()
            beginSettleCycle()
        }
    }

    /// Asks the store for the places in view (and the selected one) at on-screen priority, once each per search, and tells it which
    /// places are on screen. Places not in view are not asked for at all, except that a sort needs every row's score, so under `sort`
    /// every row is asked for, as it arrives.
    func refreshScoreRequests() {
        guard let source = scoreSource else { return }
        var wanted: [String] = []
        if sort != nil {
            // The sort needs every row's score, and the rows already shown never move under the pointer, so rows are scored as they arrive.
            wanted = raw.map(\.id)
        } else if phase != .discovering {
            // While results stream in their order keeps changing, so only the selected place is asked for; the list is scored once settled.
            let inView = visibleResultIDs ?? Set(rows.prefix(configuration.scoreLeadCount).map(\.id))
            for row in rows where inView.contains(row.id) { wanted.append(row.id) }
        }
        for match in localMatches where !wanted.contains(match.id) { wanted.append(match.id) }
        if let selectedID, !wanted.contains(selectedID) { wanted.append(selectedID) }
        // A slot for a place that was in an earlier partial list and is not in the results any more is let go.
        let live = Set(raw.map(\.id)).union(localMatches.map(\.id)).union([selectedID].compactMap { $0 })
        for (id, target) in scoreTargets where !live.contains(id) && !id.hasPrefix("place:") {
            source.cancel(target.place.id, day: target.day)
            scoreTargets[id] = nil
            scoreValues[id] = nil
        }
        let resolved = resolvedScoreTarget
        var visibleIDs: Set<UUID> = []
        for id in wanted {
            guard let place = scorePlace(for: id) else { continue }
            visibleIDs.insert(place.id)
            if scoreTargets[id] == nil {
                let slot = scoreSlot(forID: id, place: place, resolved: resolved)
                scoreTargets[id] = ScoreTarget(place: place, day: slot.day, kind: slot.kind, zoneIsEstimate: zoneIsEstimate(of: place, id: id))
                source.request(place, day: slot.day, priority: .onScreen)
            }
        }
        if !visibleIDs.isEmpty { source.setVisible(visibleIDs) }
        observeScores()
    }

    /// A new search (or Clear): stop what this one started and forget its scores.
    func resetScores() {
        scoreGeneration += 1
        if let source = scoreSource { for t in scoreTargets.values { source.cancel(t.place.id, day: t.day) } }
        scoreTargets = [:]
        scoreValues = [:]
        visibleResultIDs = nil
        if cardScore != nil { cardScore = nil }
    }

    /// Reads every tracked slot under observation tracking, applies what it saw, and watches for the next change.
    private func observeScores() {
        guard let source = scoreSource, !scoreTargets.isEmpty else { return }
        scoreGeneration += 1
        watchScores(source, generation: scoreGeneration)
    }

    private func watchScores(_ source: any FindScoreSource, generation: Int) {
        guard scoreGeneration == generation, !scoreTargets.isEmpty else { return }
        let targets = scoreTargets
        let states = withObservationTracking({
            targets.mapValues { source.state(for: $0.place.id, day: $0.day) }
        }, onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, let source = self.scoreSource else { return }
                self.watchScores(source, generation: generation)
            }
        })
        applyScores(states, targets: targets)
    }

    private func applyScores(_ states: [String: ConditionsLoadState], targets: [String: ScoreTarget]) {
        let at = now()
        var changed: [String] = []
        for (id, state) in states {
            guard let target = targets[id] else { continue }
            let next = FindScore.make(state: state, place: target.place, now: at, day: target.day, kind: target.kind, zoneIsEstimate: target.zoneIsEstimate)
            if scoreValues[id] != next {
                scoreValues[id] = next
                changed.append(id)
            }
        }
        guard !changed.isEmpty else { return }
        for id in changed { refreshRow(id); refreshLocalMatch(id) }
        rebuildMapContent()
        if let id = selectedID, changed.contains(id) { cardScore = scoreValues[id] }
        scoresChanged()
    }
}

struct ScoreTarget: Equatable, Sendable {
    var place: Place
    var day: LocalDay
    /// The window asked for; nil is the place's own intent window.
    var kind: LightWindowKind? = nil
    /// The place's zone is the longitude guess: its score's times are marked approximate.
    var zoneIsEstimate = false
}

/// A source the test or preview drives by hand: it answers each request from a script (by place) and records what was asked.
@MainActor @Observable
public final class FakeFindScores: FindScoreSource {
    public struct Request: Equatable, Sendable {
        public var placeID: UUID
        public var day: LocalDay
        public var priority: ConditionsPriority
    }
    private struct Key: Hashable { var id: UUID; var day: LocalDay }
    private var states: [Key: ConditionsLoadState] = [:]
    @ObservationIgnored public private(set) var requests: [Request] = []
    @ObservationIgnored public private(set) var visibleSets: [Set<UUID>] = []
    @ObservationIgnored public private(set) var cancelled: [UUID] = []
    /// When set, a request is answered at once with this state (a preview or a test that wants scores without ticking).
    @ObservationIgnored public var script: (@MainActor (Place, LocalDay) -> ConditionsLoadState?)?

    public init() {}

    public func set(_ state: ConditionsLoadState, place: UUID, day: LocalDay) { states[Key(id: place, day: day)] = state }
    public func state(for placeID: UUID, day: LocalDay) -> ConditionsLoadState { states[Key(id: placeID, day: day)] ?? .idle }
    public func request(_ place: Place, day: LocalDay, priority: ConditionsPriority) {
        requests.append(Request(placeID: place.id, day: day, priority: priority))
        if let s = script?(place, day) { states[Key(id: place.id, day: day)] = s }
        else if states[Key(id: place.id, day: day)] == nil { states[Key(id: place.id, day: day)] = .loading(previous: nil) }
    }
    public func setVisible(_ placeIDs: Set<UUID>) { visibleSets.append(placeIDs) }
    public func cancel(_ placeID: UUID, day: LocalDay) { cancelled.append(placeID) }
}
