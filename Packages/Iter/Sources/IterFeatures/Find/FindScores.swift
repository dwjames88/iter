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

    public var timeZone: TimeZone { TimeZone(identifier: zoneIdentifier) ?? .gmt }
    public var isLowConfidence: Bool { confidence == .low }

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
                isStale: Bool = false, isQuick: Bool = false, hasWindow: Bool = true) {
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
    @MainActor static func make(state: ConditionsLoadState?, place: Place, now: Date, day: LocalDay? = nil, kind: LightWindowKind? = nil) -> FindScore? {
        let zone = place.timeZone
        let day = day ?? LocalDay(now, in: zone)
        let loading = state?.isLoading ?? true
        let report = state?.report
        if let report, let found = scoredWindow(report, intent: place.defaultIntent, kind: kind) {
            let span = report.daylight.window(found.kind)?.span ?? engine.sessionWindow(for: place, kind: found.kind, on: day)
            return FindScore(kind: found.kind, start: span?.start ?? day.start(in: zone), end: span?.end, day: day, value: found.score.value,
                             band: found.score.band, confidence: found.score.confidence, isLoading: false, zoneIdentifier: place.timeZoneIdentifier,
                             asOf: found.score.forecastFetchedAt, source: found.score.source, isStale: found.score.isStale,
                             isQuick: report.tier != .complete, hasWindow: span != nil)
        }
        // Nothing scorable. Say "loading" only while the store is still working on it; otherwise the chip shows no number and no spinner.
        let wanted = kind ?? place.defaultSession
        let span = report?.daylight.window(wanted)?.span ?? engine.sessionWindow(for: place, kind: wanted, on: day)
        return FindScore(kind: wanted, start: span?.start ?? day.start(in: zone), end: span?.end, day: day, value: nil, confidence: nil, isLoading: loading,
                         zoneIdentifier: place.timeZoneIdentifier, hasWindow: span != nil)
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

    /// The place and day a score id stands for, if it is a result, a local (Saved) match or the selected card.
    private func scoreTarget(for id: String) -> (place: Place, day: LocalDay)? {
        let place: Place
        if let d = raw.first(where: { $0.id == id }) { place = placeForRow(d) }
        else if let c = card, c.id == id { place = c.place }
        else if let m = localMatches.first(where: { $0.id == id }) { place = m.place }
        else { return nil }
        return (place, scoreDay(for: place))
    }

    /// The day a place is scored for. A day set on `scoreTarget` is used as it is. Otherwise a quick choice (Today, Tomorrow) keeps
    /// the day it names, as the old screens do; otherwise it is "next": the first day the window has not ended in the place's zone.
    func scoreDay(for place: Place) -> LocalDay {
        if let day = scoreTarget.day { return day }
        if activeQuickChoice != nil {
            let at = scoreDayOffset == 0 ? now() : now().addingTimeInterval(TimeInterval(scoreDayOffset) * 86_400)
            return LocalDay(at, in: place.timeZone)
        }
        return FindScore.nextDay(for: place, kind: scoreTarget.kind, now: now())
    }

    /// Looks again at which day "next" means, now that the clock has moved (a window ended), and asks for the slots that changed.
    /// Call it from the minute tick of a screen that stays open; it does nothing when no tracked day changed.
    public func refreshScoreDays() {
        guard scoreSource != nil, !scoreTargets.isEmpty else { return }
        var moved = false
        for (id, target) in scoreTargets {
            let day = scoreDay(for: target.place)
            guard day != target.day else { continue }
            scoreSource?.cancel(target.place.id, day: target.day)
            scoreTargets[id] = nil
            scoreValues[id] = nil
            moved = true
        }
        if moved { rebuildRows(); refreshLocalMatchScores() }
    }

    /// Asks the store for the places in view (and the selected one) at on-screen priority, once each per search, and tells it which
    /// places are on screen. Places not in view are not asked for at all.
    func refreshScoreRequests() {
        guard let source = scoreSource else { return }
        var wanted: [String] = []
        // While results stream in their order keeps changing, so only the selected place is asked for; the list is scored once settled.
        if phase != .discovering {
            let inView = visibleResultIDs ?? Set(rows.prefix(configuration.scoreLeadCount).map(\.id))
            for row in rows where inView.contains(row.id) { wanted.append(row.id) }
        }
        for match in localMatches where !wanted.contains(match.id) { wanted.append(match.id) }
        if let selectedID, !wanted.contains(selectedID) { wanted.append(selectedID) }
        var visibleIDs: Set<UUID> = []
        for id in wanted {
            guard let target = scoreTarget(for: id) else { continue }
            visibleIDs.insert(target.place.id)
            if scoreTargets[id] == nil {
                scoreTargets[id] = ScoreTarget(place: target.place, day: target.day, kind: scoreTarget.kind)
                source.request(target.place, day: target.day, priority: .onScreen)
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
            let next = FindScore.make(state: state, place: target.place, now: at, day: target.day, kind: target.kind)
            if scoreValues[id] != next {
                scoreValues[id] = next
                changed.append(id)
            }
        }
        guard !changed.isEmpty else { return }
        for id in changed { refreshRow(id); refreshLocalMatch(id) }
        rebuildMapContent()
        if let id = selectedID, changed.contains(id) { cardScore = scoreValues[id] }
    }
}

struct ScoreTarget: Equatable, Sendable {
    var place: Place
    var day: LocalDay
    /// The window asked for; nil is the place's own intent window.
    var kind: LightWindowKind? = nil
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
