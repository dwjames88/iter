import Foundation
import IterModel
import IterSources
import IterStore

/// The `SearchCompleting` for sample mode (DESIGN.md E20): it completes from the curated catalogue's names and answers in the
/// same turn as the keystroke, so Suggestions is deterministic offline. The header over its rows reads "Sample Places".
///
/// - A fragment is split into words; a place matches when every word begins some word of its name or locality ("arch" finds
///   "Mobius Arch, Alabama Hills" and, through "Arches National Park", "Delicate Arch"). The matched letters are the
///   `titleHighlights` and `subtitleHighlights`: typing "mesa" gives "Mesa Arch" with only "Mesa" bold.
/// - Places come first, best match first (the title's first word, then any title word, then the subtitle), nearer to the map's
///   `region` first among equals; then up to two `.query` completions from the feature words ("arches" for "arch", which the
///   view draws with "Search Nearby").
/// - It knows nothing of the library, so a saved place the user also has comes back here too; `FindModel` keeps the Saved rows
///   and drops the duplicate (E4).
/// - `resolve` gives the catalogue place for a `.place` completion and the places of that feature, nearest first, for a
///   `.query`. No request, no delay, no failure.
@MainActor
public final class SampleCompleter: SearchCompleting {
    /// The most place rows and query rows one fragment returns.
    public static let maxPlaces = 6
    public static let maxQueries = 2

    public let results: AsyncStream<[SearchCompletion]>
    private let continuation: AsyncStream<[SearchCompletion]>.Continuation
    private let catalogue: [Place]
    private var region: GeoRegion?

    /// - Parameter catalogue: the places to complete from (the curated catalogue by default).
    public init(catalogue: [Place] = CuratedSpots.all) {
        self.catalogue = catalogue
        // The consumer wants the latest list only.
        (results, continuation) = AsyncStream.makeStream(of: [SearchCompletion].self, bufferingPolicy: .bufferingNewest(1))
    }

    deinit { continuation.finish() }

    public func update(fragment: String, region: GeoRegion?) {
        self.region = region
        continuation.yield(completions(for: fragment, region: region))
    }

    public func resolve(_ completion: SearchCompletion) async throws -> [Place] {
        switch completion.kind {
        case .place:
            guard let place = catalogue.first(where: { Self.placeID(for: $0) == completion.id }) else { throw SourceError.noSource }
            return [place]
        case .query:
            guard let kind = FeatureKind.allCases.first(where: { Self.queryID(for: $0) == completion.id }) else { throw SourceError.noSource }
            let found = catalogue.filter { SampleDiscovery.featureKinds(of: $0).contains(kind) }
            return Self.nearestFirst(found, to: region)
        }
    }

    // MARK: Completions (pure)

    /// The completions for a fragment, as `update` publishes them. Empty for an empty or whitespace-only fragment.
    public func completions(for fragment: String, region: GeoRegion?) -> [SearchCompletion] {
        let wanted = Self.words(of: fragment).map { Self.fold($0.text) }
        guard !wanted.isEmpty else { return [] }

        struct Hit { var place: Place; var completion: SearchCompletion; var rank: Int; var order: Int }
        var hits: [Hit] = []
        for (order, place) in catalogue.enumerated() {
            guard let match = Self.match(wanted, title: place.name, subtitle: place.locality) else { continue }
            hits.append(Hit(place: place, completion: SearchCompletion(
                id: Self.placeID(for: place), title: place.name, subtitle: place.locality, titleHighlights: match.title,
                subtitleHighlights: match.subtitle, kind: .place), rank: match.rank, order: order))
        }
        let centre = region?.center
        hits.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if let centre {
                let da = a.place.coordinate.distance(to: centre), db = b.place.coordinate.distance(to: centre)
                if da != db { return da < db }
            }
            return a.order < b.order
        }
        let places = hits.prefix(Self.maxPlaces).map(\.completion)

        var queries: [SearchCompletion] = []
        if wanted.count == 1, let word = wanted.first {
            for kind in FeatureKind.allCases where queries.count < Self.maxQueries {
                let plural = kind.pluralName
                guard Self.fold(plural).hasPrefix(word) || Self.fold(kind.singularName).hasPrefix(word) else { continue }
                queries.append(SearchCompletion(id: Self.queryID(for: kind), title: plural, subtitle: "",
                                                titleHighlights: [0..<min(word.count, plural.count)], kind: .query))
            }
        }
        return places + queries
    }

    static func placeID(for place: Place) -> String { "sample:place:" + (place.curatedID ?? place.id.uuidString) }
    static func queryID(for kind: FeatureKind) -> String { "sample:query:" + kind.rawValue }

    // MARK: Matching

    /// The words of `text` with their `Character` offsets: runs of letters and digits.
    private static func words(of text: String) -> [(text: String, start: Int)] {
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

    private static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Matches every wanted word against the title's words, then the subtitle's, each word used once. Nil when one has no home.
    /// Rank 0: the title's first word starts with the first wanted word and all matched in the title; 1: all in the title; 2: some
    /// in the subtitle.
    private static func match(_ wanted: [String], title: String, subtitle: String) -> (title: [Range<Int>], subtitle: [Range<Int>], rank: Int)? {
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

    private static func nearestFirst(_ places: [Place], to region: GeoRegion?) -> [Place] {
        guard let centre = region?.center else { return places }
        return places.sorted { $0.coordinate.distance(to: centre) < $1.coordinate.distance(to: centre) }
    }
}

/// What sample mode puts in Recents when the clock is fixed (`LaunchOptions.seedsSampleRecents`), most recent first.
public enum SampleRecents {
    public static let queries = ["viewpoints near Canyonlands", "Dead Horse Point"]
}
