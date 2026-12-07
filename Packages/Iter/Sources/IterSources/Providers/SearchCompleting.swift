import Foundation
import IterModel

// Search completions (DESIGN.md 1.6, E2). The protocol and its one value type; no adapter lives here. The MapKit adapter
// (`MKLocalSearchCompleter`) arrives in phase 3 in IterSourcesLive; the sample completer (`IterFeatures/Sample/`) conforms in
// phase 1; `FindModel` (E4) is fed by whichever the container holds.

/// One suggestion the completer offers while the user types: a place ("Mesa Arch Trailhead") or a query ("arches near me").
/// Pure value; nothing in it needs MapKit.
public struct SearchCompletion: Hashable, Sendable, Identifiable {
    /// What choosing the suggestion means (DESIGN.md 2.2): a `.place` resolves to a place and opens its card; a `.query` runs
    /// as a search and opens Results. The row for a query draws a magnifier and "Search Nearby" itself, so its `subtitle` is
    /// empty (an adapter blanks the platform's own).
    public enum Kind: String, Hashable, Sendable, CaseIterable {
        case place
        case query
    }

    /// Stable for a completion across `results` deliveries, so a list keeps its rows while the user types. The completer
    /// that produced the completion uses it to find what to resolve; callers treat it as opaque.
    public var id: String
    public var title: String
    public var subtitle: String
    /// The characters of `title` the typed fragment matched, to draw in bold. Ranges are in `Character` offsets from the
    /// start of `title` (not UTF-16 and not `String.Index`, so the value survives copies and encoding), ascending and
    /// non-overlapping. An adapter converts a platform's own ranges when it builds the value.
    public var titleHighlights: [Range<Int>]
    /// The same for `subtitle`.
    public var subtitleHighlights: [Range<Int>]
    public var kind: Kind

    public init(id: String, title: String, subtitle: String = "", titleHighlights: [Range<Int>] = [],
                subtitleHighlights: [Range<Int>] = [], kind: Kind = .place) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.titleHighlights = titleHighlights
        self.subtitleHighlights = subtitleHighlights
        self.kind = kind
    }

    /// A run of text and whether it is drawn highlighted.
    public struct Segment: Hashable, Sendable {
        public var text: String
        public var isHighlighted: Bool
        public init(text: String, isHighlighted: Bool) {
            self.text = text
            self.isHighlighted = isHighlighted
        }
    }

    /// `title` cut at the highlight ranges, in order, covering all of it. Ranges outside the text are clamped; overlapping or touching
    /// ranges become one run; empty runs are dropped. "Mesa Arch Trailhead" with `0..<4` gives "Mesa" (highlighted) and " Arch Trailhead".
    public var titleSegments: [Segment] { Self.segments(of: title, highlights: titleHighlights) }
    /// `subtitle` cut the same way.
    public var subtitleSegments: [Segment] { Self.segments(of: subtitle, highlights: subtitleHighlights) }

    /// The cut itself, for any text and `Character`-offset ranges.
    public static func segments(of text: String, highlights: [Range<Int>]) -> [Segment] {
        let characters = Array(text)
        let count = characters.count
        var clamped: [Range<Int>] = []
        for range in highlights.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let lower = min(max(range.lowerBound, clamped.last?.upperBound ?? 0), count)
            let upper = min(max(range.upperBound, lower), count)
            guard lower < upper else { continue }
            if let last = clamped.last, last.upperBound == lower { clamped[clamped.count - 1] = last.lowerBound..<upper } else { clamped.append(lower..<upper) }
        }
        var segments: [Segment] = []
        var cursor = 0
        for range in clamped {
            if cursor < range.lowerBound { segments.append(Segment(text: String(characters[cursor..<range.lowerBound]), isHighlighted: false)) }
            segments.append(Segment(text: String(characters[range]), isHighlighted: true))
            cursor = range.upperBound
        }
        if cursor < count { segments.append(Segment(text: String(characters[cursor..<count]), isHighlighted: false)) }
        return segments
    }
}

/// Whether the completer can answer right now (DESIGN.md 2.2, "Completer failed or throttled" and "Offline"). `results` can only
/// carry lists, so a failure has no way to speak on it; this is the one extra signal. A completer starts `.available`.
public enum CompletionAvailability: Hashable, Sendable {
    case available
    case unavailable(Reason)

    /// Why not. `FindModel` words each as DESIGN.md 2.2 does: `.failed` and `.throttled` read "Apple Maps suggestions are
    /// unavailable right now."; `.offline` reads "Offline. Suggestions come from your library."
    public enum Reason: String, Hashable, Sendable, CaseIterable {
        /// The request failed (the platform's completer reported an error).
        case failed
        /// The platform is limiting requests (MapKit's throttling).
        case throttled
        /// There is no network.
        case offline
    }

    public var isAvailable: Bool { self == .available }
}

/// Suggestions as the user types. Main-actor, like the model that drives it and like `MKLocalSearchCompleter`, which wants the
/// main thread. The only thing called per keystroke (DESIGN.md section 10: no added debounce, nothing resolved until chosen).
///
/// ```
/// completer.update(fragment: "mes", region: mapRegion)     // every keystroke; returns at once, never awaits
/// for await list in completer.results { model.completions = list }   // one consumer, started once
/// let places = try await completer.resolve(chosen)          // only when the user picks a row
/// ```
@MainActor
public protocol SearchCompleting: AnyObject {
    /// Tells the completer what has been typed and where the map is. Returns immediately; the answer arrives on `results`,
    /// when the completer has one. An empty or whitespace-only fragment publishes `[]` and cancels what was pending.
    /// `region` biases the suggestions toward the map; nil means no bias.
    func update(fragment: String, region: GeoRegion?)

    /// The suggestions for the latest fragment, in the order to show them. Each element is the whole current list (not a
    /// change to the last one), so the consumer replaces what it has. A completer that has nothing yet publishes nothing; it
    /// does not publish `[]` as a placeholder. The same stream is returned on every read and is meant for one consumer; it
    /// finishes only when the completer is released.
    var results: AsyncStream<[SearchCompletion]> { get }

    /// Turns a chosen suggestion into places: one request, made only now. A `.place` completion gives the place it names (one
    /// element, or several when the name is shared); a `.query` completion gives the places the query finds, nearest first.
    /// Throws `SourceError` only (the provider rule in ProviderProtocols.swift), and `CancellationError` when the calling
    /// task is cancelled. The `Place` values are unsaved candidates (`origin` says where they came from, `isSaved` is false).
    func resolve(_ completion: SearchCompletion) async throws -> [Place]

    /// Changes of `CompletionAvailability`, each element the new state (not a change to the last one). A completer publishes
    /// `.unavailable(_:)` when a request fails or is throttled, and `.available` again when a later one answers (before that
    /// answer's list goes out on `results`). The default never publishes, so a completer that cannot fail needs nothing: it
    /// stays `.available`. Like `results`, one consumer reads it.
    var availability: AsyncStream<CompletionAvailability> { get }
}

extension SearchCompleting {
    /// A stream that has already finished: this completer never reports a problem.
    public var availability: AsyncStream<CompletionAvailability> { AsyncStream { $0.finish() } }
}
