import Foundation
import Observation

/// The last ten searches and opened places, most recent first (DESIGN.md E5; MAPS-PARITY 3, item 21). Kept in `UserDefaults` as
/// one JSON value under one key: no schema change, nothing in the library store. Swiping a row away is `remove(_:)`, "Clear" is
/// `clear()`; both are written at once, so a recent removed does not come back after a relaunch.
///
/// Nothing here reads the wall clock: the date of an entry comes from the clock the model was given.
@MainActor @Observable
public final class RecentSearches {
    /// Ten (MAPS-PARITY 3, item 21).
    public static let capacity = 10
    public static let defaultKey = "iter.recentSearches.v1"

    public enum Kind: String, Codable, Sendable {
        /// Text the user searched for ("viewpoints near Canyonlands"); `resultCount` says how many places it found.
        case query
        /// A place the user opened from a suggestion ("Dead Horse Point").
        case place
    }

    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public var kind: Kind
        /// The query or the place's name, as it was typed or shown.
        public var text: String
        /// For a query: how many places the search found ("2 places · today"). Nil when it was not counted (and always for a place).
        public var resultCount: Int?
        /// When it was searched or opened, by the model's clock.
        public var date: Date

        /// The same text is the same entry, whatever its kind and case: recording it again moves it to the top.
        public var id: String { RecentSearches.key(for: text) }

        public init(kind: Kind, text: String, resultCount: Int? = nil, date: Date) {
            self.kind = kind
            self.text = text
            self.resultCount = resultCount
            self.date = date
        }

        /// Whole calendar days from the entry's day to `now`'s, in `timeZone`: 0 is today. The caller passes the clock.
        public func daysAgo(now: Date, timeZone: TimeZone = .current) -> Int {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let then = calendar.startOfDay(for: date), today = calendar.startOfDay(for: now)
            return calendar.dateComponents([.day], from: then, to: today).day ?? 0
        }
    }

    /// Most recent first, at most `capacity`.
    public private(set) var entries: [Entry]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String
    @ObservationIgnored private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - defaults: where the list lives. The app's own defaults on a real store; a throwaway suite in sample mode and tests.
    ///   - seed: searches to start with, most recent first (sample mode's two, `SampleRecents`). They go in once: when nothing has been
    ///     stored under `key` and no seed has been planted before, so an entry the user swipes away stays away.
    ///   - now: the clock; the seed's entries are dated from it, one minute apart.
    public init(defaults: UserDefaults, key: String = RecentSearches.defaultKey, seed: [(text: String, resultCount: Int?)] = [],
                now: @escaping @Sendable () -> Date) {
        self.defaults = defaults
        self.key = key
        self.now = now
        let stored = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) }
        if let stored {
            entries = Array(stored.prefix(Self.capacity))
        } else if !seed.isEmpty, !defaults.bool(forKey: key + ".seeded") {
            let at = now()
            entries = seed.enumerated().map { Entry(kind: .query, text: $1.text, resultCount: $1.resultCount, date: at.addingTimeInterval(-60 * Double($0))) }
            defaults.set(true, forKey: key + ".seeded")
            save()
        } else {
            entries = []
        }
    }

    /// What sample mode puts in Recents when the clock is fixed (`LaunchOptions.seedsSampleRecents`): `SampleRecents.queries` in order,
    /// each with the count its search finds in the sample catalogue where that is known. "viewpoints near Canyonlands" finds two places
    /// (SAMPLE-DATA.md section 2; a test runs the search and compares). "Dead Horse Point" is a name typed into the field; the count
    /// of that lookup is not fixed by the sample sheet, so it carries none and its row says only when.
    public static var sampleSeed: [(text: String, resultCount: Int?)] {
        SampleRecents.queries.map { ($0, sampleCounts[$0]) }
    }
    static let sampleCounts: [String: Int] = ["viewpoints near Canyonlands": 2]

    // MARK: Changing

    /// Puts `entry` first. The same text recorded before is replaced, not repeated; the list never holds more than ten. A blank text
    /// records nothing.
    public func record(_ entry: Entry) {
        let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var recorded = entry
        recorded.text = text
        entries.removeAll { $0.id == recorded.id }
        entries.insert(recorded, at: 0)
        if entries.count > Self.capacity { entries.removeLast(entries.count - Self.capacity) }
        save()
    }

    /// A search the user ran, by the model's clock.
    public func record(query: String, resultCount: Int?) { record(Entry(kind: .query, text: query, resultCount: resultCount, date: now())) }

    /// A place the user opened, by the model's clock.
    public func record(place name: String) { record(Entry(kind: .place, text: name, date: now())) }

    /// Swipe to delete.
    public func remove(_ entry: Entry) { remove(id: entry.id) }

    public func remove(id: String) {
        guard entries.contains(where: { $0.id == id }) else { return }
        entries.removeAll { $0.id == id }
        save()
    }

    /// "Clear" over the list.
    public func clear() {
        guard !entries.isEmpty else { return }
        entries = []
        save()
    }

    // MARK: Storage

    private func save() {
        // An empty list is stored as an empty list (not removed), so "stored nothing" stays different from "cleared".
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: key) }
    }

    nonisolated static func key(for text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
