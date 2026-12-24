import Foundation
import Observation
import IterModel
import IterSources
import IterSky
import IterAstro
import IterConditions

/// Conditions for any `Place` (BLUEPRINT §8): the selected day's windows with scores, reasons and confidence, when to go over
/// the coming days, the ten-day outlook, the light timeline, the sun and moon compass with a scrubbable time, hourly weather,
/// the nearest station's report, alerts, smoke, aurora, terrain, the second-source comparison, named gaps and sources.
///
/// Built on the shared `ConditionsStore` (through `ConditionsFeed`), so the same loads serve every screen. A score appears
/// fast and improves: the model keeps the score on screen while a better one loads and never falls back to an empty state in
/// between (`scoreRevision` changes when the shown score is replaced, so the screen can cross-fade). Each published property
/// is assigned only when it changed, so a view that reads one thing is not invalidated by another.
@MainActor @Observable
public final class ConditionsModel {
    // MARK: Identity

    public let place: Place
    /// The day shown. Setting it loads that day (a cached report shows at once) and moves the compass to it.
    public var selectedDay: LocalDay {
        didSet { if selectedDay != oldValue { dayChanged() } }
    }
    /// The time the compass shows. Clamped to the selected day; scrub it and `compass` follows.
    public var scrubTime: Date {
        didSet {
            let clamped = clampToDay(scrubTime)
            if clamped != scrubTime { scrubTime = clamped; return }
            if scrubTime != oldValue { updateCompass() }
        }
    }

    // MARK: Honest state

    public internal(set) var status: ConditionsStatus = .loading
    /// True while the store is loading something for the selected day (a refresh, or a better tier on its way).
    public internal(set) var isUpdating = false

    // MARK: The score

    /// The header chip's score. Never nil between a quick score and the better one that replaces it.
    public internal(set) var headline: HeadlineScore?
    /// What `headline` was before the last replacement, for the cross-fade.
    public internal(set) var previousHeadline: HeadlineScore?
    /// Increments each time the shown score is replaced by a different one (a better tier arrived, a refresh changed it).
    public internal(set) var scoreRevision = 0
    public internal(set) var windows: [WindowDetail] = []

    // MARK: Looking ahead

    public internal(set) var outlook: [OutlookRow] = []
    public internal(set) var whenToGo: WhenToGo?
    /// The window the user chose in the week grid, on whatever day is selected; nil until one is chosen (the card then shows the
    /// place's own window). The headline follows it.
    public internal(set) var selectedWindow: LightWindowKind?
    /// The windows of every outlook day whose report is held, the week grid's only input besides astronomy. Not a request: the
    /// outlook the model already asks for fills it.
    var weekWindows: [LocalDay: [LightWindow]] = [:]
    /// The tier of each report in `weekWindows`: a cell is final (`.ready`) only from a `.complete` one.
    var weekTiers: [LocalDay: ForecastTier] = [:]

    /// Light this week (E15): sunrise, sunset and night across seven days, each cell with its score, confidence, window time and
    /// load state, and which cell is next. Read from the reports the store holds; reading it asks for nothing and moves no day.
    /// A score from a report that is not complete yet is `.provisional`, so `.ready` means final (`WeekCell.Load`).
    /// Computed from the model's clock on each read, so the next cell and the day offsets never go stale. A read costs about
    /// 0.25 ms in a debug build once each day's astronomy is solved (that part is cached by day, `geometry(for:)`).
    public var week: [WeekRow] {
        ConditionsDerivation.week(place: place, now: now(), selectedDay: selectedDay, focus: selectedWindow ?? headline?.kind, outlookDays: outlookDays,
                                  windows: weekWindows, tiers: weekTiers, geometry: { self.geometry(for: $0) })
    }

    // MARK: The day

    public internal(set) var timeline: LightTimeline
    public internal(set) var compassDay: CompassDay
    public internal(set) var compass: CompassReadout
    public internal(set) var hours: [HourRow] = []

    /// The forecast's hourly rows from the hour `instant` is in onward, in order: the rest of that day's, then the next day's when the
    /// feed already holds that day's state, and fewer when it does not; none when it holds nothing for `instant`'s own day. Each row as
    /// `hours` builds it. A read of what is held: it asks for nothing (at most the store makes its empty slot for a day, as every reader
    /// does) and changes nothing of the model (`hours` stays the selected day's).
    public func hours(from instant: Date) -> [HourRow] {
        let zone = place.timeZone, day = LocalDay(instant, in: zone), next = day.adding(days: 1)
        guard let report = feed.state(for: place.id, day: day).report else { return [] }
        let rows = ConditionsDerivation.hours(report, day: day, zone: zone)
            + ConditionsDerivation.hours(feed.state(for: place.id, day: next).report, day: next, zone: zone)
        return rows.filter { $0.time.addingTimeInterval(3600) > instant }
    }

    /// The light timeline of `day` at the place: the selected day's is `timeline`; another day's is read from what the feed holds (its
    /// report fills the clouds and the windows' scores) and is the sun's astronomy alone when the feed holds nothing for it. A read: it asks
    /// for nothing and changes nothing of the model.
    public func timeline(for day: LocalDay) -> LightTimeline {
        ConditionsDerivation.timeline(report: feed.state(for: place.id, day: day).report, place: place, day: day, ephemeris: ephemeris)
    }

    // MARK: Around the place

    public internal(set) var observation: StationObservation?
    public internal(set) var alerts: [AlertRow] = []
    public internal(set) var smoke = SmokeInfo(density: nil, nearSurfaceMaxUgm3: nil, nearSurfaceSource: nil, opticalDepthMax: nil, notes: [])
    public internal(set) var aurora: AuroraInfo?
    public internal(set) var horizon = HorizonInfo(load: .loading, profile: nil, tallestDegrees: nil, shortened: [])
    public internal(set) var comparison: ComparisonInfo?
    public internal(set) var gaps: [GapRow] = []

    // MARK: Provenance

    public internal(set) var sourceLines: [ProvenanceLine] = []
    /// Where each figure of the selected day came from, before the clock is applied (E16).
    var freshnessFacts: [SourceFact] = []
    public internal(set) var attributions: [AttributionText] = []
    /// "Forecast from 06:29, offline" when the forecast is not fresh because there is no network.
    public internal(set) var offlineNote: String?
    public internal(set) var generatedAt: Date?

    /// One fact per figure the card shows (cloud by level, visibility, wind, precipitation, the nearby observation, the forecast and
    /// the rest), each with the source's name, the model run or observation time at the place, its age and staleness on the model's
    /// clock, and its origin with the engine's military flag (E16). Computed on each read so an age is never older than the clock.
    public var freshness: [FreshnessFact] { ConditionsDerivation.freshness(freshnessFacts, now: now(), zone: place.timeZone) }

    /// `freshness` grouped by origin tier, military first (the Sources module).
    public var freshnessGroups: [FreshnessGroup] { ConditionsDerivation.groups(freshness) }

    /// The fact for one figure, if a source supplied it.
    public func freshness(for subject: FreshnessFact.Subject) -> FreshnessFact? { freshness.first { $0.subject == subject } }

    /// The fact for the figure a score contributor was measured from ("Why 58": every row names its source); nil for one with no
    /// single source, such as the moon.
    public func freshness(forFactor factor: LightContributor.Factor) -> FreshnessFact? {
        let all = freshness
        for subject in ConditionsDerivation.subjects(for: factor) { if let f = all.first(where: { $0.subject == subject }) { return f } }
        return nil
    }

    // MARK: Now

    public internal(set) var live: LiveConditions?
    public internal(set) var liveLoad: LiveLoad = .idle

    // MARK: Internals

    @ObservationIgnored let feed: any ConditionsFeed
    @ObservationIgnored let ephemeris: any Ephemeris
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let outlookDayCount: Int
    @ObservationIgnored let sourceName: (SourceID) -> String
    @ObservationIgnored private var geometryCache: [LocalDay: [(kind: LightWindowKind, span: TimeSpan)]] = [:]
    @ObservationIgnored var trackTask: Task<Void, Never>?
    @ObservationIgnored var trackGeneration = 0
    @ObservationIgnored var isTracking = false
    @ObservationIgnored var viewers = 0
    @ObservationIgnored var liveGeneration = 0
    @ObservationIgnored var outlookRequested = false
    @ObservationIgnored var shownDay: LocalDay?
    @ObservationIgnored var report: SkyReport?

    /// - Parameter sourceName: the name to show for a source id. The default is the source catalogue's, and the built-in sample
    ///   source's; a report carries ids, not names.
    public init(place: Place, feed: any ConditionsFeed, ephemeris: any Ephemeris = Astronomy(), now: @escaping @Sendable () -> Date,
                outlookDays: Int = 10, selectedDay: LocalDay? = nil, sourceName: @escaping (SourceID) -> String = ConditionsModel.catalogueName) {
        self.place = place
        self.feed = feed
        self.ephemeris = ephemeris
        self.now = now
        self.sourceName = sourceName
        self.outlookDayCount = max(1, outlookDays)
        let today = LocalDay(now(), in: place.timeZone)
        let day = selectedDay ?? today
        self.selectedDay = day
        let start = Self.initialScrub(place: place, day: day, now: now(), ephemeris: ephemeris)
        scrubTime = start
        timeline = ConditionsDerivation.timeline(report: nil, place: place, day: day, ephemeris: ephemeris)
        compassDay = ConditionsDerivation.compassDay(place: place, day: day, ephemeris: ephemeris)
        compass = ConditionsDerivation.readout(at: start, place: place, ephemeris: ephemeris)
    }

    // MARK: Lifecycle

    /// The screen appeared: load the selected day at on-screen priority, then watch the store.
    public func start() {
        feed.request(place, day: selectedDay, priority: .onScreen)
        track()
    }

    /// The screen went away: stop watching. Loads already running keep filling the cache.
    public func stop() {
        trackGeneration += 1
        isTracking = false
        trackTask?.cancel()
        trackTask = nil
        liveGeneration += 1
    }

    /// A view that shows this model appeared. Views share the model: it starts for the first one and stops when the last one goes
    /// away, so a hidden summary stops tracking and two views never fight over it. Every call is balanced by `endViewing()`.
    public func beginViewing() {
        viewers += 1
        if viewers == 1 { start() }
    }

    /// The matching call for `beginViewing()`: the last viewer leaving stops tracking.
    public func endViewing() {
        viewers = max(0, viewers - 1)
        if viewers == 0 { stop() }
    }

    /// How many views are showing the model (tests).
    public var viewerCount: Int { viewers }

    /// Reloads the selected day whatever is cached; the score on screen stays until the new one arrives.
    public func refresh() {
        feed.refresh(place, day: selectedDay, priority: .onScreen)
    }

    // MARK: Days

    /// The days of the outlook: today at the place, then the next nine.
    public var outlookDays: [LocalDay] {
        let today = LocalDay(now(), in: place.timeZone)
        return (0..<outlookDayCount).map { today.adding(days: $0) }
    }

    public func select(day: LocalDay) { selectedDay = day }

    /// Chooses a cell of the week grid: selects its day (which asks for it at on-screen priority, once) and scrubs the compass to its
    /// window, and the headline shows that window. A cell with no data can be chosen; the card then says why it has no score.
    public func select(_ cell: WeekCell) {
        selectedWindow = cell.kind
        if cell.day == selectedDay { apply(readStates()) } else { selectedDay = cell.day }
        scrub(toWindow: cell.kind)
    }

    /// The name the app shows for a source: the catalogue's, the built-in sample source's, else the id itself.
    public nonisolated static func catalogueName(_ id: SourceID) -> String {
        if id == SampleConditions.sourceID { return SampleConditions.descriptor.name }
        return SourceCatalogue.descriptor(id)?.name ?? id.rawValue
    }

    /// The windows the sun gives on `day` at the place, with no weather: the astronomy under every cell. Cached by day.
    func geometry(for day: LocalDay) -> [(kind: LightWindowKind, span: TimeSpan)] {
        if let known = geometryCache[day] { return known }
        let solved = LightEngine(ephemeris: ephemeris).windows(for: place, on: day)
        geometryCache[day] = solved
        return solved
    }

    private func dayChanged() {
        feed.request(place, day: selectedDay, priority: .onScreen)
        scrubTime = Self.initialScrub(place: place, day: selectedDay, now: now(), ephemeris: ephemeris)
        compassDay = ConditionsDerivation.compassDay(place: place, day: selectedDay, ephemeris: ephemeris)
        updateCompass()
        // A day we already hold shows at once; a day we do not shows as loading (nothing, never the other day's score).
        apply(readStates())
        if isTracking { track() }
    }

    // MARK: Compass

    /// Moves the scrubbed time to the middle of a window.
    public func scrub(toWindow kind: LightWindowKind) {
        if let w = windows.first(where: { $0.kind == kind }) { scrubTime = w.span.midpoint }
        else if let s = timeline.windows.first(where: { $0.kind == kind }) { scrubTime = s.span.midpoint }
    }

    public func scrubToNow() { scrubTime = now() }

    private func updateCompass() {
        let next = ConditionsDerivation.readout(at: scrubTime, place: place, ephemeris: ephemeris)
        if next != compass { compass = next }
    }

    func clampToDay(_ t: Date) -> Date {
        let zone = place.timeZone
        let start = selectedDay.start(in: zone), end = selectedDay.adding(days: 1).start(in: zone)
        return min(max(t, start), end)
    }

    /// Now, when the selected day is today; else the day's sunset (or solar noon when the sun does not set).
    static func initialScrub(place: Place, day: LocalDay, now: Date, ephemeris: any Ephemeris) -> Date {
        let zone = place.timeZone
        let start = day.start(in: zone), end = day.adding(days: 1).start(in: zone)
        if now >= start && now < end { return now }
        let sun = ephemeris.sunEvents(on: day, at: place.coordinate, in: zone)
        return sun.sunset ?? sun.solarNoon
    }

    // MARK: Now

    /// Current conditions for "Now": the nearest observation, the nowcast and the current forecast hour.
    public func loadLive() async {
        liveGeneration += 1
        let mine = liveGeneration
        liveLoad = .loading
        let result = await feed.live(for: place)
        guard mine == liveGeneration else { return }
        live = result
        liveLoad = .ready
    }

    // MARK: Tracking the store

    private func readStates() -> [LocalDay: ConditionsLoadState] {
        var out: [LocalDay: ConditionsLoadState] = [:]
        for day in Set(outlookDays + [selectedDay]) { out[day] = feed.state(for: place.id, day: day) }
        return out
    }

    /// Reads every tracked slot under observation tracking, applies what it saw at once, and watches for the next change.
    private func track() {
        trackGeneration += 1
        isTracking = true
        trackTask?.cancel()
        observeOnce(trackGeneration)
    }

    private func observeOnce(_ generation: Int) {
        guard isTracking, trackGeneration == generation else { return }
        let (changes, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let states = withObservationTracking({ self.readStates() }, onChange: { signal.yield(()); signal.finish() })
        apply(states)
        trackTask = Task { [weak self] in
            for await _ in changes { break }
            guard let self, !Task.isCancelled else { return }
            self.observeOnce(generation)
        }
    }

    func apply(_ states: [LocalDay: ConditionsLoadState]) {
        let selectedState = states[selectedDay]
        let isLoading = selectedState?.isLoading ?? false
        if isUpdating != isLoading { isUpdating = isLoading }
        if let r = selectedState?.report {
            applyReport(r)
            if !outlookRequested { requestOutlook() }
        } else if shownDay != selectedDay {
            // A different day with nothing yet: loading, with no score and no leftovers from the other day.
            clearContent()
        }
        applyOutlook(states)
    }

    private func requestOutlook() {
        outlookRequested = true
        for day in outlookDays where day != selectedDay { feed.request(place, day: day, priority: .background) }
    }

    private func applyOutlook(_ states: [LocalDay: ConditionsLoadState]) {
        let today = LocalDay(now(), in: place.timeZone)
        let rows = outlookDays.map { ConditionsDerivation.outlookRow(day: $0, today: today, selected: selectedDay, state: states[$0]) }
        if rows != outlook { outlook = rows }
        var held: [LocalDay: [LightWindow]] = [:]
        var tiers: [LocalDay: ForecastTier] = [:]
        for day in outlookDays { if let report = states[day]?.report { held[day] = report.daylight.windows; tiers[day] = report.tier } }
        if held != weekWindows { weekWindows = held }
        if tiers != weekTiers { weekTiers = tiers }
        let best = ConditionsDerivation.whenToGo(rows)
        if best != whenToGo { whenToGo = best }
    }

    private func applyReport(_ r: SkyReport) {
        report = r
        shownDay = r.day
        let at = now()
        set(\.status, ConditionsDerivation.status(r, now: at))
        // The score: keep what is shown until a different one arrives, then bump the revision so the screen can cross-fade.
        let next = ConditionsDerivation.headline(r, intent: place.defaultIntent, focus: selectedWindow)
        if let next {
            // Only a change the eye can see counts: a better tier with the same score and window just updates quietly.
            if let old = headline, old.value != next.value || old.kind != next.kind || old.confidence != next.confidence {
                previousHeadline = old
                scoreRevision += 1
            }
            if headline != next { headline = next }
        } else if headline != nil, r.tier == .complete, case .none = r.forecast {
            // The better answer says there is no forecast at all: stop showing a score the data no longer supports.
            previousHeadline = headline
            headline = nil
            scoreRevision += 1
        }
        set(\.windows, ConditionsDerivation.windows(r))
        set(\.timeline, ConditionsDerivation.timeline(report: r, place: place, day: r.day, ephemeris: ephemeris))
        set(\.hours, ConditionsDerivation.hours(r, day: r.day, zone: place.timeZone))
        set(\.observation, ConditionsDerivation.observation(r, now: at))
        set(\.alerts, ConditionsDerivation.alerts(r))
        set(\.smoke, ConditionsDerivation.smoke(r))
        set(\.aurora, ConditionsDerivation.aurora(r))
        set(\.horizon, ConditionsDerivation.horizon(r))
        set(\.comparison, ConditionsDerivation.comparison(r))
        set(\.gaps, ConditionsDerivation.gaps(r))
        set(\.sourceLines, r.provenanceLines)
        set(\.freshnessFacts, r.sourceFacts(sourceName: sourceName))
        set(\.attributions, r.attributions)
        set(\.offlineNote, r.offlineNote)
        set(\.generatedAt, r.generatedAt)
    }

    private func clearContent() {
        report = nil
        shownDay = nil
        set(\.status, .loading)
        if headline != nil { previousHeadline = headline; headline = nil; scoreRevision += 1 }
        set(\.windows, [])
        set(\.timeline, ConditionsDerivation.timeline(report: nil, place: place, day: selectedDay, ephemeris: ephemeris))
        set(\.hours, [])
        set(\.observation, nil)
        set(\.alerts, [])
        set(\.smoke, SmokeInfo(density: nil, nearSurfaceMaxUgm3: nil, nearSurfaceSource: nil, opticalDepthMax: nil, notes: []))
        set(\.aurora, nil)
        set(\.horizon, HorizonInfo(load: .loading, profile: nil, tallestDegrees: nil, shortened: []))
        set(\.comparison, nil)
        set(\.gaps, [])
        set(\.sourceLines, [])
        set(\.freshnessFacts, [])
        set(\.attributions, [])
        set(\.offlineNote, nil)
        set(\.generatedAt, nil)
    }

    private func set<V: Equatable>(_ path: ReferenceWritableKeyPath<ConditionsModel, V>, _ value: V) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }
}
