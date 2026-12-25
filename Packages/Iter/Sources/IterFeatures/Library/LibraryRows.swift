import Foundation
import IterModel
import IterStore

/// A trip as one sidebar or list row: plain values, `Equatable`, so a row that did not change does not redraw.
public struct TripRow: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var startDay: LocalDay
    public var dayCount: Int
    public var stopCount: Int
    /// The first few place names, in trip order, for a subtitle ("Horseshoe Bend, Monument Valley, ...").
    public var placeNames: [String]
    public var folderID: UUID?
    public var isPinned: Bool
    public var updatedAt: Date

    /// The last day of the trip.
    public var endDay: LocalDay { startDay.adding(days: dayCount - 1) }

    /// Whole days from `today` to the trip's first day: 0 starts today, 1 tomorrow (the row's trailing "today", "tomorrow" or date,
    /// DESIGN.md 2.1); negative once it has started. `LibraryModel.today` is the day for the model's clock and zone.
    public func daysUntilStart(from today: LocalDay) -> Int { today.days(to: startDay) }
}

/// A folder with how many items it holds.
public struct FolderRow: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: FolderKind
    public var count: Int
    public var isPinned: Bool
}

/// A saved or own place as one row. `score` and `drive` are filled only for rows a screen has said are on view
/// (`LibraryModel.setVisiblePlaces(_:)`, DESIGN.md E19); every other row has none, which is not the same as no forecast.
public struct PlaceRow: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var locality: String
    public var category: PlaceCategory
    public var coordinate: Coordinate
    public var origin: PlaceOrigin
    /// The catalogue slug, for curated places.
    public var curatedID: String?
    public var folderID: UUID?
    public var isPinned: Bool
    public var updatedAt: Date
    /// The place is saved to Saved Places (an own spot's record is saved too: `origin == .user` tells them apart, and Home keeps
    /// those under See All).
    public var isSaved: Bool = true
    /// The score of the place's own window on its next day (or the day `LibraryModel.scoreTarget` names): "58", "–" while loading,
    /// the no-forecast style when nothing could score it. Nil: not asked for (the row is not on view, or no scoring is wired).
    public var score: FindScore? = nil
    /// The drive from where you are. Time and distance come from one route; until the router answers it is the straight-line
    /// estimate (`basis == .straightLine`, "about 25 min", no distance). Nil: the row is not on view, or there is no location.
    public var drive: DriveTime? = nil
}

/// What an import did, in counts a toast can say ("Added 2 trips, updated 1").
public struct ImportSummary: Equatable, Sendable {
    public var formatVersion: Int
    /// The file's trips were all added as new copies (always for a v1 file, and for "Import as Copy").
    public var asCopy: Bool
    public var tripsAdded: Int
    public var tripsUpdated: Int
    public var tripsRemoved: Int
    public var placesAdded: Int
    public var foldersAdded: Int
    /// Trips and stops whose `costs` in the file this build could not read: each was read as having none. Counts only.
    public var tripsWithUnreadableCosts = 0
    public var stopsWithUnreadableCosts = 0
    /// Of those, the ones already here, which kept their own costs. A trip added as new, or a copy, had none to keep.
    public var tripsThatKeptTheirCosts = 0
    public var stopsThatKeptTheirCosts = 0

    /// Nothing changed (the file was already in the library).
    public var isEmpty: Bool {
        tripsAdded + tripsUpdated + tripsRemoved + placesAdded + foldersAdded == 0
    }
}

/// A library export ready to hand to a save panel or share sheet.
public struct ExportedLibrary: Sendable {
    public var data: Data
    public var suggestedFileName: String
}

/// What the Next Trip card counts to and says about the trip's first stop (DESIGN.md 2.1: "Leave in" with a start place, else "First
/// stop in"; "First stop · 3:44 PM tomorrow" over the stop's name). Every time is the scheduler's own number for the trip's first stop
/// (`StopSchedule`), the same one the builder shows, so the two cannot disagree.
public struct NextTripStart: Equatable, Sendable {
    /// What the countdown counts to.
    public enum Counts: Equatable, Sendable {
        /// "Leave in": the trip has a start place, and the first stop's `StopSchedule.leaveBy` is known.
        case leave
        /// "First stop in": no start place, so it counts to `StopSchedule.arriveBy`, when you must be at the first stop.
        case firstStop
    }

    public var tripID: UUID
    public var stopID: UUID
    public var placeID: UUID
    /// "Horseshoe Bend".
    public var stopName: String
    /// The first stop's own zone: its times are read there ("3:44 PM", then the day word against the model's clock).
    public var zoneIdentifier: String
    /// `StopSchedule.arriveBy` of the first stop: set-up time minus the walk-in; a fixed arrival overrides it. The "park by" time.
    public var arriveBy: Date?
    /// `StopSchedule.leaveBy` of the first stop: arrival minus the drive and the safety margin. Nil with no start place, and with a start
    /// place until a drive time is known.
    public var leaveBy: Date?
    public var counts: Counts
    /// The instant the countdown counts to: `leaveBy` for `.leave`, `arriveBy` for `.firstStop`. Nil when the scheduler has no time.
    public var target: Date?
    /// `leaveBy` rests on a straight-line estimate of the drive from the start place (the routed leg lives in the builder's drive cache,
    /// not here), so the card should say "about".
    public var driveIsEstimate: Bool

    /// Seconds from `now` to `target`, negative once it has passed; nil without a target. The caller passes the clock (a `TimelineView`
    /// reads the model's), so nothing here reads one.
    public func secondsRemaining(at now: Date) -> TimeInterval? { target.map { $0.timeIntervalSince(now) } }

    /// Whole minutes remaining, rounded down: "21 h 24 min" is 1284 (a countdown does not round up to a minute that has not come).
    public func minutesRemaining(at now: Date) -> Int? { secondsRemaining(at: now).map { Int(($0 / 60).rounded(.down)) } }

    /// Days from today to the first stop's arrival, both read in the stop's zone: 1 is "tomorrow".
    public func arrivalDayOffset(now: Date) -> Int? {
        guard let arriveBy else { return nil }
        let zone = TimeZone(identifier: zoneIdentifier) ?? .gmt
        return LocalDay(now, in: zone).days(to: LocalDay(arriveBy, in: zone))
    }
}
