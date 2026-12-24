import Foundation
import IterModel

// Typed views of the raw-string record columns, for the repositories and their callers. The conversions to and from
// the model values live in `Mapping/`; these are the small accessors the old records had.

extension PlaceRecord {
    public var origin: PlaceOrigin {
        get { PlaceOrigin(rawValue: originRaw) ?? .user }
        set { originRaw = RawColumn.kept(newValue, over: originRaw, reading: { PlaceOrigin(rawValue: $0) ?? .user }) { $0.rawValue } }
    }

    /// A category this build does not know reads as Landscape and is kept until the category is changed.
    public var category: PlaceCategory {
        get { PlaceCategory(rawValue: categoryRaw) ?? .landscape }
        set { categoryRaw = RawColumn.kept(newValue, over: categoryRaw, reading: { PlaceCategory(rawValue: $0) ?? .landscape }) { $0.rawValue } }
    }

    /// An entry this build does not know is left out of the reading and kept, with the whole list, until the list is changed.
    public var bestLight: [BestLight] {
        get { bestLightRaw.split(separator: ",").compactMap { BestLight(rawValue: String($0)) } }
        set {
            bestLightRaw = RawColumn.kept(newValue, over: bestLightRaw,
                                          reading: { $0.split(separator: ",").compactMap { BestLight(rawValue: String($0)) } }) {
                $0.map(\.rawValue).joined(separator: ",")
            }
        }
    }

    public var tags: [String] {
        get { tagsRaw.split(separator: ",").map(String.init) }
        set { tagsRaw = RawColumn.kept(newValue, over: tagsRaw, reading: { $0.split(separator: ",").map(String.init) }) { $0.joined(separator: ",") } }
    }

    public var coordinate: Coordinate {
        get { Coordinate(latitude: latitude, longitude: longitude) }
        set { latitude = newValue.latitude; longitude = newValue.longitude }
    }
}

extension StopRecord {
    public var session: LightWindowKind {
        get { LightWindowKind(rawValue: sessionRaw) ?? .goldenEvening }
        set { sessionRaw = RawColumn.kept(newValue, over: sessionRaw, reading: { LightWindowKind(rawValue: $0) ?? .goldenEvening }) { $0.rawValue } }
    }

    public var kind: StopKind {
        get { StopKind(rawValue: kindRaw) ?? .light }
        set { kindRaw = RawColumn.kept(newValue, over: kindRaw, reading: { StopKind(rawValue: $0) ?? .light }) { $0.rawValue } }
    }

    public var fixedArrival: LocalTime? {
        get { LocalTime(iso: fixedArrivalISO) }
        set { fixedArrivalISO = RawColumn.kept(newValue, over: fixedArrivalISO, reading: { LocalTime(iso: $0) }) { $0?.iso ?? "" } }
    }
}

extension TripRecord {
    /// The stops of one day, in order.
    public func orderedStops(onDay day: Int) -> [StopRecord] { orderedStops.filter { $0.dayIndex == day } }

    /// The timing of the transfer into `day`: the day's own choice, else the trip's default; Morning Of for the first day and for a day
    /// at or past the trip's day count, which the trip's value (holding no default) also reads as Morning Of.
    public func transferTiming(intoDay day: Int) -> TransferTiming {
        day > 0 && day < dayCount ? (transferTimings[day] ?? transferTimingDefault) : .morning
    }
}

extension FolderRecord {
    public var kind: FolderKind {
        get { FolderKind(rawValue: kindRaw) ?? .trips }
        set { kindRaw = RawColumn.kept(newValue, over: kindRaw, reading: { FolderKind(rawValue: $0) ?? .trips }) { $0.rawValue } }
    }
}
