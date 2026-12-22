import Foundation
import Observation
import IterModel
import IterSources
import IterStore
import IterDiscovery

/// The Find stage (BLUEPRINT §7 and §2): one search field, a typed lookup of saved places and Apple Maps, AI discovery that
/// streams sources and places, Search Here over the visible map, feature searches, filters and ordering, and the place card
/// for what is selected.
///
/// State is per property so a view that reads one thing is not invalidated by another; rows, chips and map content are
/// `Equatable` values computed here, off any view body. Every run and every follow-up (drive times, Look Around, time
/// zone) is a structured task under a generation guard: a late answer from a superseded run is dropped.
@MainActor @Observable
public final class FindModel {
    // MARK: Observable state

    /// The search field. Setting it refreshes `suggestions`, `localMatches` and `tripMatches` in the same call (no frame between), and
    /// hands the text to the completer, with no added debounce (DESIGN.md E4, section 10).
    public var text: String = "" {
        didSet { if text != oldValue { textChanged() } }
    }
    public internal(set) var suggestions: FindSuggestions = .none
    public internal(set) var phase: FindPhase = .idle {
        didSet { if oldValue == .lookingUp, phase == .finished { recordPendingQuery(count: matches.count) } }
    }
    /// Typed-lookup matches: your saved places first, then Apple Maps.
    public internal(set) var matches: [PlaceMatch] = []
    /// The per-source list for the current discovery run, including sources that cannot be used (Reddit, Google).
    public internal(set) var chips: [SourceChip] = []
    public internal(set) var progress = FindProgress()
    /// "Basic search: AI unavailable (Apple Intelligence is turned off)"; nil when the on-device model planned the query.
    public internal(set) var planLabel: String?
    public internal(set) var isBasicSearch = false
    public internal(set) var area: FindArea?
    /// True when the strict pass found few places and related subjects were added.
    public internal(set) var widened = false
    /// Places the engine found and verification dropped (for the "why fewer?" line).
    public internal(set) var droppedCount = 0
    public internal(set) var rows: [FindRow] = []
    public internal(set) var kindFilters: [KindFilter] = []
    public internal(set) var mapContent: FindMapContent = .empty
    public internal(set) var selectedID: String?
    public internal(set) var card: PlaceCard?
    public internal(set) var lookAround: LookAroundAvailability = .unknown
    /// The selected place's Sky Index score for the card's header chip; nil when no scoring is wired or nothing is selected.
    public internal(set) var cardScore: FindScore?
    /// Set when Search Here is asked with no map region to search.
    public internal(set) var notice: String?

    // MARK: Suggestions (DESIGN.md 2.2, E4)

    /// The completer's rows for the typed text, in its order, with any that duplicate a Saved row dropped. Empty until the completer
    /// answers (nothing spins), when the text is blank, when there is no completer, and while it is unavailable.
    public internal(set) var completions: [SearchCompletion] = []
    /// Your saved places that match the typed text, at once, best match first, each with its score when one is wired. At most
    /// `maxLocalMatches`.
    public internal(set) var localMatches: [PlaceMatch] = []
    /// Your trips that match the typed text, soonest first. At most `maxLocalMatches`.
    public internal(set) var tripMatches: [TripMatch] = []
    /// Set while the completer cannot answer: the `footnote` line of Suggestions (DESIGN.md 2.2, "States"). Saved rows and the Ask
    /// and Coordinates rows stay.
    public internal(set) var completionNotice: CompletionNotice?
    /// The most Saved rows (places, and again trips) one entry shows.
    public static let maxLocalMatches = 6
    /// The Recents list of Home; nil when the container made none. Searches that finish and places opened from a completion go in.
    @ObservationIgnored public let recents: RecentSearches?

    /// What a search the user typed is called in Recents, until it finishes.
    @ObservationIgnored var pendingRecent: String?
    @ObservationIgnored let completer: (any SearchCompleting)?
    @ObservationIgnored let gridReference: any GridReferenceProvider
    @ObservationIgnored var rawCompletions: [SearchCompletion] = []
    /// How many lists the completer has handed over, whatever became of them: the signal a test waits on to know a list was dealt with.
    @ObservationIgnored var completionListsReceived = 0
    @ObservationIgnored var completionTasks: [Task<Void, Never>] = []
    @ObservationIgnored var completionOpenGeneration = 0
    @ObservationIgnored var libraryIndex: (revision: Int, places: [Place])?

    // MARK: Window, day and order of the results (DESIGN.md 2.3)

    /// Which light window and day the score chips ask for (E6): the window chip and the day chip. The default, `.nextLight`, is the next
    /// sunrise or sunset window that has not ended at the model's clock, one window for every row so their scores compare (at 6:20 PM:
    /// Sunrise, tomorrow). `resolvedScoreTarget` says what it comes to. Setting a different target forgets the scores held and asks
    /// again, so no chip ever shows the old window's number; the rows keep their order until the new scores have resolved.
    public var scoreTarget: FindScoreTarget = .nextLight {
        didSet { if scoreTarget != oldValue { scoreTargetChanged() } }
    }

    /// The Results header's Sort menu (DESIGN.md 2.3). The default is Best Light. Changing it re-sorts in one step once what it needs
    /// has resolved (at once for Nearest). Nil keeps the engine's own order (Popular, Unique or Mixed: `ordering`) and each place's own
    /// window, which is what the old Find screens show.
    public var sort: FindSort? = .bestLight {
        didSet { if sort != oldValue { sortChanged() } }
    }

    /// `.ordering` while rows are in the engine's order with loading chips; `.sorted` once the order was set in one step. Rows never
    /// reorder one by one as scores or routes arrive.
    public internal(set) var sortPhase: FindSortPhase = .ordering
    /// True when the order on screen differs from what the sort would give now (a score changed after the order was set, a row arrived):
    /// the "Sort Now" link. Only ever true in `.sorted`.
    public internal(set) var isOrderStale = false
    /// How long a sort waits for scores (or routes) before it orders with what it has: a short, bounded wait after the search ends.
    @ObservationIgnored public var sortSettleWait: Duration = .seconds(2)
    /// How that wait passes: a sleep. A test replaces it with a signal it controls, so no test waits for real seconds.
    @ObservationIgnored public var sortSettleDelay: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }

    @ObservationIgnored var orderIDs: [String] = []
    @ObservationIgnored var settleTask: Task<Void, Never>?
    @ObservationIgnored var settleGeneration = 0
    /// The time zone of each found place and how it was learned (the row's `zone`).
    @ObservationIgnored var rowZones: [String: PlaceZone] = [:]
    /// The instant times on the rows are shown at (the middle of the chosen day at the search area), which decides whether neighbouring
    /// catalogue zones agree (`PlaceZone.resolve`); nil until a search ends, then the model's clock.
    @ObservationIgnored var zoneInstant: Date?

    // MARK: Collaborators and internals

    /// Asked once per search, so a container that rebuilds its engine from current preferences is always read fresh.
    @ObservationIgnored let runnerFactory: @MainActor () -> any DiscoveryRunning
    @ObservationIgnored let placeSearch: any PlaceSearchProvider
    @ObservationIgnored let geocoder: any Geocoder
    @ObservationIgnored let routing: any RoutingProvider
    @ObservationIgnored let streetLevel: (any StreetLevelImageryProvider)?
    @ObservationIgnored let library: LibraryStore
    @ObservationIgnored let preferences: Preferences
    @ObservationIgnored let location: any LocationProviding
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let configuration: FindConfiguration
    /// The shared Conditions stage, for each result's score. Nil: results carry no score.
    @ObservationIgnored let scoreSource: (any FindScoreSource)?
    /// The once-only notices (the pin tip, the first-run guide). The container sets its own; tests and previews get a throwaway.
    @ObservationIgnored public var notices: OneTimeNotices = .ephemeral()
    /// Days after today that scores are asked for: 1 after the Tomorrow quick choice, 0 otherwise.
    @ObservationIgnored var scoreDayOffset = 0
    /// The quick choice the current results came from; nil for a typed or Search Here search.
    public internal(set) var activeQuickChoice: FindQuickChoice?
    /// Your own spots: drop, drag, Adjust Location, coordinates and readouts.
    @ObservationIgnored public let spots: OwnSpotEditor

    @ObservationIgnored var region: GeoRegion?
    @ObservationIgnored var viewportWidth: Double = 0
    @ObservationIgnored var lastBucket: Int?
    @ObservationIgnored var raw: [DiscoveredPlace] = []
    @ObservationIgnored var rawStatuses: [SourceStatus] = []
    @ObservationIgnored var firstSeen: [String: TimeInterval] = [:]
    @ObservationIgnored var startedAt: TimeInterval = 0
    @ObservationIgnored var stoppedAt: TimeInterval?
    @ObservationIgnored var selectedKinds: Set<FeatureKind> = []
    /// The router's answer for each row that has one: time, distance and both flags from the one `Route` (E18).
    @ObservationIgnored var driveRoutes: [String: Route] = [:]
    @ObservationIgnored var driveFailed: Set<String> = []
    @ObservationIgnored var fetchingDrive: Set<String> = []
    @ObservationIgnored var places: [String: Place] = [:]
    @ObservationIgnored var zoneResolved: Set<String> = []
    @ObservationIgnored var zoneTasks: [String: Task<Void, Never>] = [:]

    @ObservationIgnored var scoreTargets: [String: ScoreTarget] = [:]
    @ObservationIgnored var scoreValues: [String: FindScore] = [:]
    @ObservationIgnored var visibleResultIDs: Set<String>?
    @ObservationIgnored var scoreGeneration = 0

    @ObservationIgnored var runGeneration = 0
    @ObservationIgnored var lookupGeneration = 0
    @ObservationIgnored var selectionGeneration = 0
    @ObservationIgnored var runTask: Task<Void, Never>?
    @ObservationIgnored var lookupTask: Task<Void, Never>?
    @ObservationIgnored var tickTask: Task<Void, Never>?
    @ObservationIgnored let routeQueue: RouteQueue
    @ObservationIgnored var lookTask: Task<Void, Never>?

    public convenience init(discovery: any DiscoveryRunning, placeSearch: any PlaceSearchProvider, geocoder: any Geocoder, routing: any RoutingProvider,
                streetLevel: (any StreetLevelImageryProvider)?, magnetic: any MagneticModelProvider, gridReference: any GridReferenceProvider,
                library: LibraryStore, preferences: Preferences, location: any LocationProviding,
                now: @escaping @Sendable () -> Date, configuration: FindConfiguration = FindConfiguration(),
                scores: (any FindScoreSource)? = nil, completer: (any SearchCompleting)? = nil, recents: RecentSearches? = nil) {
        self.init(discoveryFactory: { discovery }, placeSearch: placeSearch, geocoder: geocoder, routing: routing, streetLevel: streetLevel,
                  magnetic: magnetic, gridReference: gridReference, library: library, preferences: preferences, location: location, now: now,
                  configuration: configuration, scores: scores, completer: completer, recents: recents)
    }

    public init(discoveryFactory: @escaping @MainActor () -> any DiscoveryRunning, placeSearch: any PlaceSearchProvider, geocoder: any Geocoder, routing: any RoutingProvider,
                streetLevel: (any StreetLevelImageryProvider)?, magnetic: any MagneticModelProvider, gridReference: any GridReferenceProvider,
                library: LibraryStore, preferences: Preferences, location: any LocationProviding,
                now: @escaping @Sendable () -> Date, configuration: FindConfiguration = FindConfiguration(),
                scores: (any FindScoreSource)? = nil, completer: (any SearchCompleting)? = nil, recents: RecentSearches? = nil) {
        self.scoreSource = scores
        self.completer = completer
        self.recents = recents
        self.gridReference = gridReference
        self.runnerFactory = discoveryFactory
        self.placeSearch = placeSearch
        self.geocoder = geocoder
        self.routing = routing
        self.routeQueue = RouteQueue(routing: routing, width: configuration.driveTimeConcurrency)
        self.streetLevel = streetLevel
        self.library = library
        self.preferences = preferences
        self.location = location
        self.now = now
        self.configuration = configuration
        self.spots = OwnSpotEditor(library: library, geocoder: geocoder, magnetic: magnetic, grid: gridReference, now: now)
        refreshLibraryPins()
        startCompletionStreams()
    }

    // MARK: Suggestions

    static func suggestions(for text: String, grid: (any GridReferenceProvider)? = nil) -> FindSuggestions {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .none }
        return FindSuggestions(lookup: t, ask: FindIntent.classify(t) == .ask ? t : nil, feature: FeatureAreaQuery.parse(t), askText: t,
                               coordinate: Self.coordinate(in: t, grid: grid))
    }

    /// The Coordinates row's pin: a latitude and longitude (or an Apple Maps link) through the existing parser, or an MGRS reference
    /// through the grid provider. MGRS is tried only for text that looks like one (letters and digits, no word of plain letters
    /// after the first), so a place name never pays for it.
    static func coordinate(in text: String, grid: (any GridReferenceProvider)?) -> Coordinate? {
        if let c = CoordinateParser.parse(text) { return c }
        guard let grid, text.count >= 5, text.contains(where: \.isNumber), text.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " }) else { return nil }
        return try? grid.coordinate(fromMGRS: text)
    }

    private func textChanged() {
        suggestions = Self.suggestions(for: text, grid: gridReference)
        rebuildLocalMatches()
        completer?.update(fragment: text, region: region)
        if suggestions.lookup == nil {
            rawCompletions = []
            if !completions.isEmpty { completions = [] }
        } else {
            rebuildCompletions()
        }
    }

    // MARK: Map region

    /// The visible map region, for Search Here and to bias lookups. Reading never moves the map.
    public var mapRegion: GeoRegion? {
        get { region }
        set { region = newValue }
    }

    /// The map settled at `region` (debounced by the view) with this width in points. Regroups clusters only when the zoom
    /// bucket changed; panning inside a bucket does no work.
    public func setViewport(region newRegion: GeoRegion, width: Double) {
        region = newRegion
        viewportWidth = width
        let bucket = FindPinClusterer.zoomBucket(region: newRegion, viewportWidth: width)
        if bucket != lastBucket {
            lastBucket = bucket
            rebuildMapContent()
        }
    }

    // MARK: Running

    /// Return in the field. "<feature> in <area>" goes through discovery; anything else is a lookup of your saved places
    /// and Apple Maps. Blank text does nothing.
    public func submit() {
        let s = suggestions
        guard let query = s.lookup else { return }
        if s.feature != nil { runDiscovery(query) } else { lookUp(query) }
        pendingRecent = query
    }

    /// The Ask Iter suggestion: run the text as an AI discovery search whatever it looks like.
    public func askIter() {
        guard let query = suggestions.lookup else { return }
        runDiscovery(query)
        pendingRecent = query
    }

    /// Search Here: discovery over the visible map region. Never moves the map. The field's text says what to look for
    /// (a feature, keywords); an area it names is replaced by the map's.
    public func searchHere() {
        guard let region else {
            notice = "Move the map to the area you want to search."
            return
        }
        notice = nil
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        runDiscovery(Self.hereQuery(from: t), region: region)
    }

    static func hereQuery(from text: String) -> String {
        guard !text.isEmpty else { return "photo spots in this area" }
        let plan = BasicQueryParser.parse(text, hasMapRegion: true)
        let what = plan.features.map(\.pluralName) + plan.keywords.filter { k in !plan.features.contains { $0.synonyms.contains(k.lowercased()) } }
        return what.isEmpty ? "\(text) in this area" : what.joined(separator: " ") + " in this area"
    }

    /// Stops the run and ignores anything it still sends. What arrived stays on screen, marked as stopped.
    public func cancel() {
        pendingRecent = nil
        runGeneration += 1
        lookupGeneration += 1
        runTask?.cancel(); runTask = nil
        lookupTask?.cancel(); lookupTask = nil
        stopTicking()
        cancelDriveTimes()
        if phase == .discovering || phase == .lookingUp { stoppedAt = configuration.monotonic() }
        if phase == .discovering || phase == .lookingUp { phase = .cancelled }
        progress.isRunning = false
        rebuildChips()
    }

    /// Clears the field and everything a search left.
    public func clear() {
        cancel()
        text = ""
        resetResults()
        phase = .idle
        notice = nil
        activeQuickChoice = nil
        scoreDayOffset = 0
        deselect()
    }

    func resetResults() {
        settleTask?.cancel()
        settleTask = nil
        settleGeneration += 1
        orderIDs = []
        rowZones = [:]
        zoneInstant = nil
        sortPhase = .ordering
        isOrderStale = false
        raw = []
        rawStatuses = []
        firstSeen = [:]
        driveRoutes = [:]
        driveFailed = []
        fetchingDrive = []
        selectedKinds = []
        matches = []
        chips = []
        progress = FindProgress()
        planLabel = nil
        isBasicSearch = false
        area = nil
        widened = false
        droppedCount = 0
        rows = []
        kindFilters = []
        resetScores()
        rebuildMapContent()
    }

    func runDiscovery(_ query: String, region searchRegion: GeoRegion? = nil, quick: FindQuickChoice? = nil) {
        cancel()
        resetResults()
        activeQuickChoice = quick
        scoreDayOffset = quick?.dayOffset ?? 0
        notice = nil
        runGeneration += 1
        let mine = runGeneration
        phase = .discovering
        startedAt = configuration.monotonic()
        stoppedAt = nil
        progress = FindProgress(isRunning: true)
        let saved = library.places.savedValues()
        let request = DiscoveryRequest(
            text: query, mapRegion: searchRegion ?? region, currentLocation: location.current, ordering: preferences.ordering,
            preferenceText: preferences.preferenceText.isEmpty ? nil : preferences.preferenceText,
            library: saved.map { LibraryReference(name: $0.name, coordinate: $0.coordinate) }, maxResults: preferences.resultCap)
        let stream = runnerFactory().run(request)
        startTicking(generation: mine)
        runTask = Task { [weak self] in
            for await event in stream {
                guard let self, self.runGeneration == mine, !Task.isCancelled else { return }
                self.apply(event)
            }
            guard let self, self.runGeneration == mine, self.phase == .discovering else { return }
            self.finishRun()
        }
    }

    private func apply(_ event: DiscoveryEvent) {
        switch event {
        case .planReady(_, let origin):
            planLabel = origin.label
            isBasicSearch = origin.isBasic
        case .areaResolved(let resolved):
            area = FindArea.make(resolved)
            rebuildMapContent()
        case .statusChanged(let s):
            upsert(s)
            rebuildChips()
        case .partial(let list):
            raw = list
            refreshRowZones()
            rebuildRows()
            refreshSelectedCard()
        case .finished(let result):
            raw = result.places
            refreshRowZones()
            rawStatuses = []
            for s in result.statuses { upsert(s) }
            planLabel = result.planOrigin.label
            isBasicSearch = result.planOrigin.isBasic
            area = result.area.map(FindArea.make) ?? area
            widened = result.widened
            droppedCount = result.dropped.count
            if let failure = result.failure { phase = .failed(failure.description) } else { phase = .finished }
            finishRun()
            refreshSelectedCard()
        }
    }

    private func finishRun() {
        if phase == .discovering { phase = .finished }
        stopTicking()
        stoppedAt = stoppedAt ?? configuration.monotonic()
        progress.isRunning = false
        rebuildChips()
        updateZoneInstant()
        rebuildRows()
        if phase == .finished {
            recordPendingQuery(count: rows.count)
            startDriveTimes()
            // A search that ended after the order was already set (by the bounded wait) does not order again: that would move rows the
            // user may be looking at. Only an order still waiting begins its cycle here.
            if sortPhase == .ordering { beginSettleCycle() }
        }
    }

    private func upsert(_ s: SourceStatus) {
        if firstSeen[s.id] == nil { firstSeen[s.id] = configuration.monotonic() }
        if let i = rawStatuses.firstIndex(where: { $0.id == s.id }) {
            if case .searching = s.state, case .searching = rawStatuses[i].state {} else if case .searching = s.state { firstSeen[s.id] = configuration.monotonic() }
            rawStatuses[i] = s
        } else {
            rawStatuses.append(s)
        }
    }

    // MARK: Ticking (elapsed time and slow sources)

    private func startTicking(generation: Int) {
        tickTask?.cancel()
        let tick = configuration.tick
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: tick)
                guard let self, !Task.isCancelled, self.runGeneration == generation else { return }
                self.rebuildChips()
            }
        }
    }

    func stopTicking() {
        tickTask?.cancel()
        tickTask = nil
    }

    /// Rebuilds the source list and the progress line from the raw statuses and the clock.
    func rebuildChips() {
        let t = configuration.monotonic()
        let slowSeconds = configuration.slowAfter.timeInterval
        let stopped = phase == .cancelled
        var out: [SourceChip] = []
        for s in rawStatuses {
            let waited = t - (firstSeen[s.id] ?? t)
            var chip = SourceChip.make(s, slow: waited >= slowSeconds)
            if stopped, chip.isWorking {
                chip.state = .skipped
                chip.text = "\(s.name): stopped"
                chip.reason = "You stopped the search before it answered."
            }
            out.append(chip)
        }
        // Working and answered sources first, then the ones that cannot be used, so the useful rows lead.
        let order: (SourceChip) -> Int = { c in c.state == .unavailable ? 2 : (c.state == .skipped ? 1 : 0) }
        out = out.enumerated().sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }.map(\.element)
        if out != chips { chips = out }
        let asked = out.filter(\.isAsked)
        let p = FindProgress(done: asked.filter { !$0.isWorking }.count, total: asked.count,
                             elapsed: startedAt == 0 ? 0 : max(0, (stoppedAt ?? t) - startedAt), isRunning: phase == .discovering)
        if p != progress { progress = p }
    }
}

extension Duration {
    var timeInterval: TimeInterval { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
