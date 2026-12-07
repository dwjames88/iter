import Foundation
import IterModel
import IterSources
import IterStore
import IterDiscovery

// Plain `Equatable` values the Find screens draw. Nothing here reads a clock or touches a service.

/// What the Find surface is doing.
public enum FindPhase: Equatable, Sendable {
    /// Nothing searched.
    case idle
    /// A typed place search (saved places and Apple Maps) is running.
    case lookingUp
    /// AI discovery is running (planning, resolving the area, or searching sources).
    case discovering
    case finished
    /// The run could not search at all; the text is ready to show.
    case failed(String)
    case cancelled
}

/// How one source row reads. The chip colours and symbols hang off this, not off the text.
public enum SourceChipState: Equatable, Sendable {
    case searching
    /// Still searching after longer than the slow threshold (Overpass queues for 30 s and answers 502 or 504 often).
    case slow
    case found(Int)
    case empty
    /// Failed or timed out: the source is down for this run.
    case down
    /// Cannot be used at all (no key, closed to new users, AI off).
    case unavailable
    /// Not asked, with a plain reason.
    case skipped
}

/// One row of the per-source list for a run.
public struct SourceChip: Equatable, Identifiable, Sendable {
    public var id: String
    public var sourceID: SourceID
    public var name: String
    public var role: SourceRole
    public var state: SourceChipState
    /// "OpenStreetMap: 14", "Reddit: needs your own Reddit API access; ...", "OpenStreetMap: still searching (slow)".
    public var text: String
    /// The plain reason for unavailable, skipped and down rows; nil otherwise.
    public var reason: String?

    public init(id: String, sourceID: SourceID, name: String, role: SourceRole, state: SourceChipState, text: String, reason: String? = nil) {
        self.id = id
        self.sourceID = sourceID
        self.name = name
        self.role = role
        self.state = state
        self.text = text
        self.reason = reason
    }

    /// True while the source can still add results.
    public var isWorking: Bool { state == .searching || state == .slow }
    /// True when the row counts toward "sources done of total" (unavailable and skipped sources are not asked).
    public var isAsked: Bool { state != .unavailable && state != .skipped }

    static func make(_ status: SourceStatus, slow: Bool) -> SourceChip {
        let state: SourceChipState
        var reason: String?
        var text = status.summary
        switch status.state {
        case .searching:
            state = slow ? .slow : .searching
            if slow { text = "\(status.name): still searching (slow)"; reason = "Waiting longer than usual; other sources are not held up." }
        case .found(let n): state = .found(n)
        case .empty: state = .empty
        case .failed:
            state = .down
            reason = status.summary.replacingOccurrences(of: "\(status.name): ", with: "")
        case .timedOut:
            state = .down
            reason = "Timed out"
        case .skipped(let why): state = .skipped; reason = why
        case .unavailable(let why): state = .unavailable; reason = why
        }
        return SourceChip(id: status.id, sourceID: status.source, name: status.name, role: status.role, state: state, text: text, reason: reason)
    }
}

/// "3 of 7 sources done, 4 s".
public struct FindProgress: Equatable, Sendable {
    public var done: Int
    public var total: Int
    public var elapsed: TimeInterval
    public var isRunning: Bool

    public init(done: Int = 0, total: Int = 0, elapsed: TimeInterval = 0, isRunning: Bool = false) {
        self.done = done
        self.total = total
        self.elapsed = elapsed
        self.isRunning = isRunning
    }

    /// 0...1, nil until a source has been asked.
    public var fraction: Double? { total > 0 ? Double(done) / Double(total) : nil }
}

/// The area a run searched, for the map outline and the sentence under the field.
public struct FindArea: Equatable, Sendable {
    public var name: String?
    public var region: GeoRegion
    /// The real outline when a boundary source had one; empty otherwise (the map draws the box).
    public var outline: [[Coordinate]]
    public var hasRealBoundary: Bool
    /// "Outline from OpenStreetMap", "Box of 30 km around the town", "The map area you were looking at".
    public var basisText: String
    public var citation: Citation?

    public init(name: String?, region: GeoRegion, outline: [[Coordinate]], hasRealBoundary: Bool, basisText: String, citation: Citation?) {
        self.name = name
        self.region = region
        self.outline = outline
        self.hasRealBoundary = hasRealBoundary
        self.basisText = basisText
        self.citation = citation
    }

    static func make(_ r: ResolvedArea) -> FindArea {
        let basis: String
        switch r.basis {
        case .currentLocation(let km): basis = "Within \(Int(km.rounded())) km of you"
        case .visibleMap: basis = "The map area you were looking at"
        case .boundary(let name, _): basis = "Outline of \(name)" + (r.boundaryCitation.map { " from \($0.title)" } ?? "")
        case .box(let km, let why): basis = "Box of \(Int(km.rounded())) km (\(why)); no outline"
        case .geocodedRegion: basis = "The region Apple Maps gives for it; no outline"
        default: basis = "Area box, no outline found"
        }
        return FindArea(name: r.area.name ?? r.geocodedName, region: r.area.region, outline: r.area.boundary?.rings ?? [],
                        hasRealBoundary: r.hasRealBoundary, basisText: basis, citation: r.boundaryCitation)
    }
}

/// Where a result's time comes from. Never presented as a drive until a router has answered.
public enum FindDriveBasis: Equatable, Sendable {
    /// A router answer whose traffic flag was not stated. The model never produces it from a `Route` any more (it says
    /// `.typicalTraffic` or `.liveTraffic`); it stays so values built by older code keep compiling.
    case drive
    /// Straight-line distance at a typical road speed. Labelled "straight-line" (DESIGN.md: "about 25 min"). Only before a router
    /// has answered.
    case straightLine
    /// A router answer computed without live traffic (`Route.isTrafficAware` false): "Typical traffic" (DESIGN.md 6.3).
    case typicalTraffic
    /// A router answer computed with live traffic (`Route.isTrafficAware` true): "With traffic" (DESIGN.md 6.3).
    case liveTraffic

    /// True once a router has answered, whatever the traffic.
    public var isRouted: Bool { self != .straightLine }
}

/// A drive: time and road distance from ONE router answer (`Route`), or, before the router answers, the straight-line estimate.
public struct DriveTime: Equatable, Sendable {
    public var basis: FindDriveBasis
    public var minutes: Int
    /// The route's road distance in metres (DESIGN.md E18). Nil before a router has answered: a straight-line figure is never put
    /// here, so nothing can show it as a road distance.
    public var meters: Double?
    /// The route's drive time in seconds, unrounded; `minutes` is this rounded. Nil before a router has answered.
    public var seconds: TimeInterval?
    /// The router itself said the route is a straight-line guess (`Route.isEstimate`): the drive reads "Estimated · no road route",
    /// or "Sample" in sample mode. Carried as the router gave it.
    public var isEstimate: Bool

    public init(basis: FindDriveBasis, minutes: Int, meters: Double? = nil, seconds: TimeInterval? = nil, isEstimate: Bool = false) {
        self.basis = basis
        self.minutes = minutes
        self.meters = meters
        self.seconds = seconds
        self.isEstimate = isEstimate
    }

    /// The drive a router answered: time, distance and both flags from the one `Route`.
    public init(route: Route) {
        self.init(basis: route.isTrafficAware ? .liveTraffic : .typicalTraffic, minutes: Self.minutes(route.seconds), meters: route.meters,
                  seconds: route.seconds, isEstimate: route.isEstimate)
    }

    /// The straight-line figure before any router answer: 1.3 times the straight line at 70 km/h, the same assumption `Leg.estimate`
    /// makes. No distance (see `meters`).
    init(straightLineKm km: Double) {
        self.init(basis: .straightLine, minutes: Self.minutes(km * 1000 * 1.3 / (70_000.0 / 3600.0)))
    }

    /// Whole minutes, at least 1, to the nearest.
    static func minutes(_ seconds: TimeInterval) -> Int { max(1, Int((seconds / 60).rounded())) }

    /// A road figure: a router answered and did not call its route an estimate.
    public var isRoadRoute: Bool { basis.isRouted && !isEstimate }

    /// "25 min drive", "~25 min straight-line", "1 h 5 min drive".
    public var text: String {
        let m = minutes >= 60 ? "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min") : "\(minutes) min"
        return basis.isRouted ? "\(m) drive" : "~\(m) straight-line"
    }
}

/// How well the light suits the place. Discovered places have no facing, so this is honestly unknown for them.
public struct LightSuit: Equatable, Sendable {
    public var facingKnown: Bool
    /// 0...1 when known.
    public var value: Double?
    public var note: String
    public init(facingKnown: Bool, value: Double? = nil, note: String) {
        self.facingKnown = facingKnown
        self.value = value
        self.note = note
    }
    /// "Light suit unknown: no facing" for a place with none.
    public var text: String { facingKnown ? note : "Light suit unknown: no facing" }
}

public enum DistanceBasis: Equatable, Sendable {
    case fromYou
    case fromAreaCentre
}

/// One result in the list. Equatable, so a list that is handed the same row does not redraw.
public struct FindRow: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// "Waterfall, Viewpoint".
    public var kindsText: String
    public var kinds: [FeatureKind]
    public var coordinate: Coordinate
    public var why: String?
    public var whyIsModelWritten: Bool
    public var verification: Verification
    /// "Confirmed by 3 sources" / "One source: OpenStreetMap".
    public var verificationLabel: String
    public var sourceNames: [String]
    public var photo: LicensedPhoto?
    public var photoCount: Int
    public var distanceKm: Double?
    public var distanceBasis: DistanceBasis
    public var drive: DriveTime?
    public var lightSuit: LightSuit
    public var isSaved: Bool
    /// True while a router answer is on its way for this row.
    public var isFetchingDrive: Bool
    /// Today's Sky Index for the place, nil when scoring is not wired. Loads lazily, rows in view first.
    public var score: FindScore? = nil
    /// The place's time zone and how it was learned. A time on this row whose zone `isEstimate` is shown as approximate.
    public var zone: PlaceZone? = nil

    /// "23 km from you", "23 km from the search centre".
    public var distanceText: String? {
        guard let km = distanceKm else { return nil }
        let v = km < 10 ? String(format: "%.1f", km) : "\(Int(km.rounded()))"
        return "\(v) km " + (distanceBasis == .fromYou ? "from you" : "from the search centre")
    }
}

/// One kind in the filter list.
public struct KindFilter: Equatable, Identifiable, Sendable {
    public var kind: FeatureKind
    public var count: Int
    public var isOn: Bool
    public var id: String { kind.rawValue }
    public var title: String { count == 1 ? kind.singularName.capitalized : kind.pluralName.capitalized }
}

/// A typed-search match: one of the owner's saved places or an Apple Maps result.
public struct PlaceMatch: Equatable, Identifiable, Sendable {
    public enum Origin: Equatable, Sendable { case saved, appleMaps }
    public var id: String
    public var name: String
    public var subtitle: String
    public var coordinate: Coordinate
    public var origin: Origin
    public var place: Place
    /// The `Character` ranges of `name` the typed text matched, to draw bold (`FindModel.localMatches`; empty for a lookup match).
    public var nameHighlights: [Range<Int>] = []
    /// The same for `subtitle`.
    public var subtitleHighlights: [Range<Int>] = []
    /// The place's score for the Saved row's second line and compact chip (DESIGN.md 2.2); nil until asked for or when no scoring
    /// is wired.
    public var score: FindScore? = nil
}

/// One of your trips that matches the typed text (the Saved section of Suggestions, DESIGN.md 2.2).
public struct TripMatch: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var startDay: LocalDay
    public var dayCount: Int
    public var stopCount: Int
    /// The `Character` ranges of `name` the typed text matched.
    public var nameHighlights: [Range<Int>]

    /// The last day of the trip.
    public var endDay: LocalDay { startDay.adding(days: max(0, dayCount - 1)) }
}

/// What Return would run for the current text, and the Ask Iter suggestion beside it.
public struct FindSuggestions: Equatable, Sendable {
    /// The query for the local lookup (saved places and Apple Maps); nil for blank text.
    public var lookup: String?
    /// Set when the text reads like a request ("waterfalls near Lone Pine at sunrise"): the Ask Iter row.
    public var ask: String?
    /// Set when the text is "<feature> in <area>": Return runs it as a discovery search.
    public var feature: FeatureAreaQuery?
    /// The Ask Iter row's text (DESIGN.md 2.2, row 1): every non-blank entry, trimmed. `ask` above stays the old "reads like a
    /// request" signal the old screens use.
    public var askText: String? = nil
    /// The pin the Coordinates row offers (row 4): set when the text parses as a latitude and longitude or an Apple Maps link.
    /// An MGRS reference parses through `FindModel`'s grid provider and lands here too.
    public var coordinate: Coordinate? = nil
    public static let none = FindSuggestions(lookup: nil, ask: nil, feature: nil)
}

/// What the Suggestions list says about Apple Maps' completer when it cannot answer (DESIGN.md 2.2, "States").
public enum CompletionNotice: Equatable, Sendable {
    /// The completer failed or is being throttled.
    case unavailable
    /// There is no network.
    case offline

    /// The `footnote` line, word for word.
    public var text: String {
        switch self {
        case .unavailable: "Apple Maps suggestions are unavailable right now."
        case .offline: "Offline. Suggestions come from your library."
        }
    }
}

/// Which light window and day the score chips ask for (DESIGN.md E6; the Results chips "Sunrise" and "Tomorrow"): the two menus of
/// the chip row, as values. `FindModel.resolvedScoreTarget` says what they mean at the model's clock; the words come from the kit.
public struct FindScoreTarget: Equatable, Sendable {
    /// The window chip's menu.
    public enum Window: Equatable, Sendable {
        /// The default: the next sunrise or sunset window that has not ended, one window for every row, judged at the search area
        /// (at 6:20 PM that is tomorrow's sunrise). It is the rule the week grid uses for its first column
        /// (`ConditionsDerivation.week`), and the chip reads whatever window that comes to.
        case nextLight
        /// "Place's Own Window": each row's own intent window (sunrise for a sunrise place), on its own next day unless a day is chosen.
        case placesOwn
        /// One window for every row: `.goldenMorning` is Sunrise, `.goldenEvening` Sunset, `.night` Night.
        case kind(LightWindowKind)
    }

    /// The day chip's menu.
    public enum Day: Equatable, Sendable {
        /// "Next": the first day, from today at the search area, on which the window has not ended.
        case next
        case today
        case tomorrow
        /// A date picked in the calendar (a calendar day, read at each place).
        case date(LocalDay)
    }

    public var window: Window
    public var day: Day

    public init(window: Window = .nextLight, day: Day = .next) {
        self.window = window
        self.day = day
    }

    /// One window kind on one day, the way the first version of this type spelled it: nil `kind` is the place's own window, nil `day`
    /// is "next".
    public init(day: LocalDay? = nil, kind: LightWindowKind?) {
        self.init(window: kind.map { .kind($0) } ?? .placesOwn, day: day.map { .date($0) } ?? .next)
    }

    /// Each place's own window on its own next day: the Home rows' target (DESIGN.md 2.1), and what the old Find screens ask for.
    public static let next = FindScoreTarget(window: .placesOwn, day: .next)
    /// The Results default: the next sunrise or sunset window that has not ended, for every row.
    public static let nextLight = FindScoreTarget()
}

/// What a `FindScoreTarget` comes to at the model's clock, for the chips and the foot line ("Scores for Sunrise tomorrow, Tue, Dec 8").
/// Nothing in it is a wall-clock read: it is computed from the clock the model was given, at the search area, in its zone.
public struct ResolvedScoreTarget: Equatable, Sendable {
    /// The window every row is scored on: `.goldenMorning` reads "Sunrise", `.goldenEvening` "Sunset". Nil: each row's own window.
    public var window: LightWindowKind?
    /// The day every row is scored on. Nil: each row's own next day.
    public var day: LocalDay?
    /// Whole days from today to `day` in `zoneIdentifier` (0 today, 1 tomorrow); nil when `day` is nil.
    public var dayOffset: Int?
    /// The zone `day` was judged in: the search area's.
    public var zoneIdentifier: String?
    /// The window follows the clock (the "next" default) rather than a choice: the chip may change as the clock passes a window's end.
    public var followsClock: Bool
    /// The area's zone is a guess from longitude (`PlaceZone.Basis.estimate`), so the day may be off at the edge of a window.
    public var zoneIsEstimate: Bool
}

/// The three sorts of the Results header menu (DESIGN.md 2.3). `FindModel.sort`; nil there keeps the engine's own order.
public enum FindSort: String, CaseIterable, Sendable {
    /// The default: the score for the target window, highest first; a tie goes to the shorter drive, then the name; a row with no
    /// score is last.
    case bestLight
    /// Straight-line distance, nearest first (from you, else from the centre of the search).
    case nearest
    /// The router's time, shortest first; a row with no route is last.
    case shortestDrive
}

/// Where the displayed order of the rows stands (`FindModel.sortPhase`).
public enum FindSortPhase: Equatable, Sendable {
    /// Rows are in the engine's order, with loading chips: scores (or routes) for the sort are still on their way, up to the bounded
    /// wait. Nothing is reordered in this phase.
    case ordering
    /// The order was set in one step when everything the sort needs had resolved, failed or the wait passed. Rows that arrive later
    /// are placed by the sort without moving the rows above them; a score that changes later moves nothing (`isOrderStale` says so).
    case sorted
}

/// A time zone for a place and how it was learned, so a screen can mark a time that rests on a guess (DESIGN.md 6.3).
public struct PlaceZone: Equatable, Sendable {
    public enum Basis: String, Sendable {
        /// A source stated it: a MapKit map item's own `timeZone`, carried through the discovery pipeline (`DiscoveredPlace.sourceTimeZoneIdentifier`).
        /// The only basis that is a source's word about this very place before it is opened.
        case source
        /// The place is one of your saved places (or your own spot) and this is the zone stored with it.
        case library
        /// The place is a catalogue place (the same name, within the pipeline's same-place radius): the catalogue's zone.
        case catalogue
        /// Catalogue places within `TimeZoneEstimate.curatedRadiusMeters` lend their zone, and every one of them keeps the same clock as the
        /// nearest at the instant shown (a place between two zones does not qualify: `resolve`).
        case nearCatalogue
        /// A reverse lookup on selection stated it (MapKit's map item zone): the source's own word.
        case lookup
        /// None of those: a fixed offset from the longitude (`Etc/GMT+7`). Wrong by an hour in daylight time, so times are marked.
        case estimate
    }
    public var identifier: String
    public var basis: Basis

    public init(identifier: String, basis: Basis) {
        self.identifier = identifier
        self.basis = basis
    }

    public var timeZone: TimeZone { TimeZone(identifier: identifier) ?? .gmt }
    /// True only for the longitude guess: a time in this zone is shown as approximate, never as exact.
    public var isEstimate: Bool { basis == .estimate }

    /// A fixed offset (`Etc/GMT+7`, `GMT-0700`) is what an estimate looks like, wherever it came from.
    static func isFixedOffset(_ identifier: String) -> Bool { identifier.hasPrefix("Etc/GMT") || identifier.hasPrefix("GMT") }

    /// The zone of a found place whose source stated none: a catalogue place's own zone, else the zone of the catalogue places within 150 km
    /// when they all keep the same clock as the nearest at `instant` (the instant the time is shown at, so Phoenix and Denver agree in
    /// December and not in July), else the longitude estimate. `name` lets an exact catalogue match say so.
    @MainActor static func resolve(at coordinate: Coordinate, name: String? = nil, instant: Date) -> PlaceZone {
        let near = CuratedSpots.all.map { (spot: $0, metres: $0.coordinate.distance(to: coordinate)) }
            .filter { $0.metres <= TimeZoneEstimate.curatedRadiusMeters }.sorted { $0.metres < $1.metres }
        if let name, let same = near.first(where: { $0.metres <= FindModel.samePlaceRadiusMeters && FindModel.comparableName(name) == FindModel.comparableName($0.spot.name) }) {
            return PlaceZone(identifier: same.spot.timeZoneIdentifier, basis: .catalogue)
        }
        if let nearest = near.first, let zone = TimeZone(identifier: nearest.spot.timeZoneIdentifier) {
            let offset = zone.secondsFromGMT(for: instant)
            let agree = near.allSatisfy { TimeZone(identifier: $0.spot.timeZoneIdentifier)?.secondsFromGMT(for: instant) == offset }
            if agree { return PlaceZone(identifier: nearest.spot.timeZoneIdentifier, basis: .nearCatalogue) }
        }
        return PlaceZone(identifier: OwnSpotEditor.estimatedTimeZone(at: coordinate), basis: .estimate)
    }

    /// The zone a source stated for a found place, if `TimeZone(identifier:)` accepts it (the pipeline checks too; this is the last guard).
    static func stated(by place: DiscoveredPlace) -> PlaceZone? {
        guard let id = place.sourceTimeZoneIdentifier, let zone = TimeZone(identifier: id) else { return nil }
        return PlaceZone(identifier: zone.identifier, basis: .source)
    }

    /// The zone abbreviation to show beside a time ("PST"), or nil when the clock there reads the same as the clock in `reference` at
    /// that instant. Compares offsets, not names: Phoenix and Denver agree in December and differ in July.
    public func abbreviation(at instant: Date, comparedTo reference: TimeZone) -> String? {
        Self.abbreviation(of: timeZone, at: instant, comparedTo: reference)
    }

    public static func abbreviation(of zone: TimeZone, at instant: Date, comparedTo reference: TimeZone) -> String? {
        guard zone.secondsFromGMT(for: instant) != reference.secondsFromGMT(for: instant) else { return nil }
        return zone.abbreviation(for: instant) ?? zone.identifier
    }
}

/// A pin on the Find map. Values only; the view maps them to annotations.
public struct FindPin: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A discovery result at this rank (1 = best).
        case result(rank: Int)
        case saved
        /// One of the owner's own spots. Never clusters, and can be dragged.
        case own
        case match
    }
    public var id: String
    public var coordinate: Coordinate
    public var title: String
    public var kind: Kind
    /// A result's score for the chip the map shows on the selected and top pins; nil until one is known.
    public var score: FindScore? = nil
    public var isMovable: Bool { kind == .own }
}

/// A cluster of nearby result pins at the current zoom.
public struct FindCluster: Equatable, Identifiable, Sendable {
    public var id: String
    public var coordinate: Coordinate
    public var count: Int
    public var memberIDs: [String]
}

/// Everything the map draws for Find, computed off the view's body.
public struct FindMapContent: Equatable, Sendable {
    /// Pins that stand alone (every own spot is here).
    public var pins: [FindPin]
    public var clusters: [FindCluster]
    public var outline: [[Coordinate]]
    public var areaRegion: GeoRegion?
    public static let empty = FindMapContent(pins: [], clusters: [], outline: [], areaRegion: nil)
}

/// A trip in the Add to Trip list.
public struct TripChoice: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var dayCount: Int
    public var stopCount: Int
}

/// Whether Look Around covers the selected place; the card shows the satellite fallback when it does not.
public enum LookAroundAvailability: Equatable, Sendable {
    case unknown
    case checking
    case available
    /// No coverage, or no provider: show the satellite view instead.
    case satelliteFallback
}

/// A citation as the card lists it.
public struct CardCitation: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var sourceName: String
    public var url: URL?
    public var licence: String?
}

/// The place card for the selected result, typed match or own spot.
public struct PlaceCard: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable { case discovered, saved, own, match }
    public var id: String
    public var kind: Kind
    public var name: String
    public var locality: String
    public var why: String?
    public var whyIsModelWritten: Bool
    public var sourceNames: [String]
    public var verification: Verification?
    public var verificationLabel: String?
    public var citations: [CardCitation]
    public var photo: LicensedPhoto?
    public var distanceText: String?
    public var drive: DriveTime?
    public var lightSuit: LightSuit
    public var isSaved: Bool
    public var coordinate: Coordinate
    /// What Save, Add to Trip and Open in Maps act on.
    public var place: Place
    public var isOwn: Bool { kind == .own }
}

/// Matching typed text against a title and a subtitle, the way the Suggestions list does for your saved places and trips, and the
/// way the sample completer does for the catalogue: every typed word must begin a different word of the title, or failing that of the
/// subtitle. Ranges are `Character` offsets, the form `SearchCompletion.titleHighlights` uses.
enum SuggestionMatcher {
    /// The words of `text` (runs of letters and digits) with their `Character` offsets.
    static func words(of text: String) -> [(text: String, start: Int)] {
        var out: [(String, Int)] = []
        var current = "", start = 0
        for (offset, character) in text.enumerated() {
            if character.isLetter || character.isNumber {
                if current.isEmpty { start = offset }
                current.append(character)
            } else if !current.isEmpty {
                out.append((current, start)); current = ""
            }
        }
        if !current.isEmpty { out.append((current, start)) }
        return out
    }

    static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Rank 0: the first typed word begins the title's first word and every word matched in the title; 1: all matched in the title;
    /// 2: some matched in the subtitle. Nil when a typed word has no home.
    static func match(_ typed: String, title: String, subtitle: String) -> (title: [Range<Int>], subtitle: [Range<Int>], rank: Int)? {
        let wanted = words(of: typed).map { fold($0.text) }
        guard !wanted.isEmpty else { return nil }
        let titleWords = words(of: title).map { (fold($0.text), $0.start) }
        let subtitleWords = words(of: subtitle).map { (fold($0.text), $0.start) }
        var usedTitle = Set<Int>(), usedSubtitle = Set<Int>()
        var titleRanges: [Range<Int>] = [], subtitleRanges: [Range<Int>] = []
        var firstWordLeads = false
        for (index, word) in wanted.enumerated() {
            if let i = titleWords.indices.first(where: { !usedTitle.contains($0) && titleWords[$0].0.hasPrefix(word) }) {
                usedTitle.insert(i)
                titleRanges.append(titleWords[i].1..<(titleWords[i].1 + word.count))
                if index == 0 && i == 0 { firstWordLeads = true }
            } else if let i = subtitleWords.indices.first(where: { !usedSubtitle.contains($0) && subtitleWords[$0].0.hasPrefix(word) }) {
                usedSubtitle.insert(i)
                subtitleRanges.append(subtitleWords[i].1..<(subtitleWords[i].1 + word.count))
            } else {
                return nil
            }
        }
        let rank = subtitleRanges.isEmpty ? (firstWordLeads ? 0 : 1) : 2
        return (titleRanges.sorted { $0.lowerBound < $1.lowerBound }, subtitleRanges.sorted { $0.lowerBound < $1.lowerBound }, rank)
    }

    /// A completion repeats a saved place when the titles are the same (case and accents aside) and the subtitles do not disagree: one
    /// is empty, or one holds the other ("Canyonlands National Park, UT" and "Canyonlands National Park, UT, United States").
    static func isSame(completion: SearchCompletion, place: Place) -> Bool {
        guard fold(completion.title).trimmingCharacters(in: .whitespaces) == fold(place.name).trimmingCharacters(in: .whitespaces) else { return false }
        let a = fold(completion.subtitle).trimmingCharacters(in: .whitespaces), b = fold(place.locality).trimmingCharacters(in: .whitespaces)
        return a.isEmpty || b.isEmpty || a.contains(b) || b.contains(a)
    }
}
