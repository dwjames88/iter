import Foundation
import IterModel

// V6 records <-> IterModel values. Pure conversions: relationships to other records (folder, place, trip) are the
// caller's job (the repositories), except where a read can follow them (a trip's stops and their places).

/// The JSON coding used for the `citationsJSON` and `horizonJSON` columns.
enum RecordJSON {
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func string<T: Encodable>(_ value: T) -> String {
        (try? encoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    static func value<T: Decodable>(_ type: T.Type, from json: String) -> T? {
        guard !json.isEmpty else { return nil }
        return try? decoder().decode(type, from: Data(json.utf8))
    }
}

/// The old rules for reading the stored transfer timings ("1:eveningBefore,3:eveningBefore"): entries that do not parse,
/// are for day 0 or past the last day, or are the trip's default (`morning` unless the trip has another) are ignored.
public enum TransferTimingsCodec {
    public static func parse(_ raw: String, dayCount: Int, default fallback: TransferTiming = .morning) -> [Int: TransferTiming] {
        var out: [Int: TransferTiming] = [:]
        for entry in raw.split(separator: ",") {
            let parts = entry.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let day = Int(parts[0]), day > 0, day < dayCount,
                  let timing = TransferTiming(rawValue: String(parts[1])), timing != fallback else { continue }
            out[day] = timing
        }
        return out
    }

    /// An entry this build cannot read: not a whole-number day and a timing it knows.
    static func isUnreadable(_ entry: Substring) -> Bool {
        let parts = entry.split(separator: ":", maxSplits: 1)
        return parts.count != 2 || Int(parts[0]) == nil || TransferTiming(rawValue: String(parts[1])) == nil
    }

    /// Only entries for days after the first that differ from the default, sorted by day.
    public static func encode(_ timings: [Int: TransferTiming], default fallback: TransferTiming = .morning) -> String {
        timings.filter { $0.key > 0 && $0.value != fallback }
            .sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value.rawValue)" }
            .joined(separator: ",")
    }
}

/// A trip's own day starts by day, stored like the transfer timings ("0:420,2:360", day:minutes): entries that do not
/// parse, are for a day outside the trip, or are not a time of day (0 to 1,439 minutes) are ignored.
public enum DayStartOverridesCodec {
    public static func parse(_ raw: String, dayCount: Int) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for entry in raw.split(separator: ",") {
            let parts = entry.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let day = Int(parts[0]), let minutes = Int(parts[1]), day >= 0, day < dayCount,
                  (0..<1440).contains(minutes) else { continue }
            out[day] = minutes
        }
        return out
    }

    /// An entry this build cannot read: not a whole-number day and a minute of the day (0 to 1439).
    static func isUnreadable(_ entry: Substring) -> Bool {
        let parts = entry.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, Int(parts[0]) != nil, let minutes = Int(parts[1]) else { return true }
        return !(0..<1440).contains(minutes)
    }

    /// Sorted by day; entries `parse` would ignore are left out.
    public static func encode(_ overrides: [Int: Int]) -> String {
        overrides.filter { $0.key >= 0 && (0..<1440).contains($0.value) }
            .sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value)" }
            .joined(separator: ",")
    }
}

enum Fallback {
    static let startDay = LocalDay(year: 1970, month: 1, day: 1)
}

/// A raw column holds what was stored. A value this build does not know reads as the column's fallback, and is written back
/// unchanged by any write whose typed value equals what the stored string reads as; a list is kept whole the same way. Only a write
/// that changes the value replaces the string, and a "day:value" list it rewrites still carries every entry this build cannot read for a
/// day the write did not change.
enum RawColumn {
    static func kept<Value: Equatable>(_ value: Value, over stored: String, reading: (String) -> Value,
                                       writing: (Value) -> String) -> String {
        reading(stored) == value ? stored : writing(value)
    }

    /// The days whose value differs between two readings of a "day:value" list.
    static func changedDays<Value: Equatable>(_ before: [Int: Value], _ after: [Int: Value]) -> Set<Int> {
        Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
    }

    /// `written`, this build's entries, followed by every stored entry it cannot read, unchanged and in stored order, so a second write
    /// keeps them where they are. One whose day is among `changed` is replaced by his value for that day; one with no day number stays.
    static func carrying(_ written: String, over stored: String, unreadable: (Substring) -> Bool, changed: Set<Int>) -> String {
        let carried = stored.split(separator: ",").filter { entry in
            guard unreadable(entry) else { return false }
            guard let day = Int(entry.split(separator: ":", maxSplits: 1).first ?? "") else { return true }
            return !changed.contains(day)
        }
        return ([Substring(written)] + carried).filter { !$0.isEmpty }.joined(separator: ",")
    }

    /// A "day:value" list without the entries for days at or past `dayCount`, every other entry as stored (one whose day does not read
    /// as a number stays too).
    static func trimmed(_ stored: String, toDays dayCount: Int) -> String {
        stored.split(separator: ",", omittingEmptySubsequences: false).filter { entry in
            guard let day = Int(entry.split(separator: ":", maxSplits: 1).first ?? "") else { return true }
            return day < dayCount
        }.joined(separator: ",")
    }
}

// MARK: - Place

extension PlaceRecord {
    /// The value form. `folderID` follows the relationship.
    public func value() -> Place {
        Place(id: id, curatedID: curatedID, externalID: externalID, name: name, locality: locality,
              coordinate: Coordinate(latitude: latitude, longitude: longitude), timeZoneIdentifier: timeZoneIdentifier,
              category: PlaceCategory(rawValue: categoryRaw) ?? .landscape,
              bestLight: bestLightRaw.split(separator: ",").compactMap { BestLight(rawValue: String($0)) },
              facing: facing, blurb: blurb, notes: notes, walkInMinutes: walkInMinutes, elevationMeters: elevationMeters,
              popularity: popularity, tags: tagsRaw.split(separator: ",").map(String.init),
              origin: PlaceOrigin(rawValue: originRaw) ?? .user, isSaved: isSaved, folderID: folder?.id,
              sortOrder: sortOrder, isPinned: isPinned, pinnedAt: pinnedAt, createdAt: createdAt, updatedAt: updatedAt,
              sources: sourcesRaw.split(separator: ",").map { SourceID(String($0)) },
              citations: RecordJSON.value([Citation].self, from: citationsJSON) ?? [],
              verification: Verification(rawValue: verificationRaw), discoveredAt: discoveredAt,
              horizon: RecordJSON.value(HorizonProfile.self, from: horizonJSON))
    }

    /// Writes every stored scalar of `place` into this record (not `id`, not the folder or stops relationships).
    public func apply(_ place: Place) {
        applyContent(place)
        isSaved = place.isSaved
        sortOrder = place.sortOrder
        isPinned = place.isPinned
        pinnedAt = place.pinnedAt
        createdAt = place.createdAt
        updatedAt = place.updatedAt
    }

    /// The content a source or the catalogue describes (name, position, light, provenance), not the library metadata
    /// (saved, pinned, filing, order, timestamps).
    public func applyContent(_ place: Place) {
        curatedID = place.curatedID
        externalID = place.externalID
        name = place.name
        locality = place.locality
        latitude = place.coordinate.latitude
        longitude = place.coordinate.longitude
        timeZoneIdentifier = place.timeZoneIdentifier
        categoryRaw = RawColumn.kept(place.category, over: categoryRaw, reading: { PlaceCategory(rawValue: $0) ?? .landscape }) { $0.rawValue }
        bestLightRaw = RawColumn.kept(place.bestLight, over: bestLightRaw,
                                      reading: { $0.split(separator: ",").compactMap { BestLight(rawValue: String($0)) } }) {
            $0.map(\.rawValue).joined(separator: ",")
        }
        facing = place.facing
        blurb = place.blurb
        notes = place.notes
        walkInMinutes = place.walkInMinutes
        elevationMeters = place.elevationMeters
        popularity = place.popularity
        tags = place.tags
        originRaw = RawColumn.kept(place.origin, over: originRaw, reading: { PlaceOrigin(rawValue: $0) ?? .user }) { $0.rawValue }
        sourcesRaw = RawColumn.kept(place.sources, over: sourcesRaw, reading: { $0.split(separator: ",").map { SourceID(String($0)) } }) {
            $0.map(\.rawValue).joined(separator: ",")
        }
        citationsJSON = place.citations.isEmpty ? "" : RecordJSON.string(place.citations)
        verificationRaw = RawColumn.kept(place.verification, over: verificationRaw, reading: { Verification(rawValue: $0) }) {
            $0?.rawValue ?? ""
        }
        discoveredAt = place.discoveredAt
        horizonJSON = place.horizon.map { RecordJSON.string($0) } ?? ""
    }
}

// MARK: - Folder

extension FolderRecord {
    public func value() -> Folder {
        Folder(id: id, name: name, kind: FolderKind(rawValue: kindRaw) ?? .trips, sortOrder: sortOrder,
               createdAt: createdAt, updatedAt: updatedAt, isPinned: isPinned, pinnedAt: pinnedAt)
    }

    /// Writes every stored scalar of `folder` (not `id`, not the relationships).
    public func apply(_ folder: Folder) {
        name = folder.name
        kindRaw = RawColumn.kept(folder.kind, over: kindRaw, reading: { FolderKind(rawValue: $0) ?? .trips }) { $0.rawValue }
        sortOrder = folder.sortOrder
        createdAt = folder.createdAt
        updatedAt = folder.updatedAt
        isPinned = folder.isPinned
        pinnedAt = folder.pinnedAt
    }
}

// MARK: - Stop and Trip

extension StopRecord {
    /// nil only if the place is missing (a broken link); such a stop is left out of the trip, as the old `plan` did.
    public func value() -> Stop? {
        guard let place else { return nil }
        return Stop(id: id, place: place.value(), dayIndex: dayIndex,
                    session: LightWindowKind(rawValue: sessionRaw) ?? .goldenEvening,
                    setUpBufferMinutes: setUpBufferMinutes, note: note, driveNote: driveNote,
                    dwellMinutes: dwellMinutes, fixedArrival: LocalTime(iso: fixedArrivalISO),
                    kind: StopKind(rawValue: kindRaw) ?? .light, costs: costs)
    }

    /// Writes every stored scalar of `stop` (not `id`, not the trip or place relationships). `sortOrder` is the stop's
    /// position, which the caller decides (a `Stop` value carries only its day and its place in the array).
    public func apply(_ stop: Stop, sortOrder: Double) {
        dayIndex = stop.dayIndex
        self.sortOrder = sortOrder
        sessionRaw = RawColumn.kept(stop.session, over: sessionRaw, reading: { LightWindowKind(rawValue: $0) ?? .goldenEvening }) { $0.rawValue }
        setUpBufferMinutes = stop.setUpBufferMinutes
        note = stop.note
        driveNote = stop.driveNote
        dwellMinutes = stop.dwellMinutes
        fixedArrival = stop.fixedArrival
        kindRaw = RawColumn.kept(stop.kind, over: kindRaw, reading: { StopKind(rawValue: $0) ?? .light }) { $0.rawValue }
        if let costs = stop.costs { self.costs = costs }
    }

    /// The V6 columns as one value. A charging stop is written without a typed price (`StoredStopCosts.droppingPriceAtCharge()`).
    public var costs: StoredStopCosts {
        get {
            StoredStopCosts(roleRaw: roleRaw, isSkipped: isSkipped, stayNights: stayNights, stayTotalCents: stayTotalCents,
                            stayURL: stayURL, stayConfirmation: stayConfirmation, stayNotes: stayNotes, stayMapItemID: stayMapItemID,
                            fuelPriceMilli: fuelPriceMilli, fuelPriceSetAt: fuelPriceSetAt, fuelPriceGradeRaw: fuelPriceGradeRaw)
        }
        set {
            let kept = newValue.droppingPriceAtCharge()
            roleRaw = kept.roleRaw
            isSkipped = kept.isSkipped
            stayNights = kept.stayNights
            stayTotalCents = kept.stayTotalCents
            stayURL = kept.stayURL
            stayConfirmation = kept.stayConfirmation
            stayNotes = kept.stayNotes
            stayMapItemID = kept.stayMapItemID
            fuelPriceMilli = kept.fuelPriceMilli
            fuelPriceSetAt = kept.fuelPriceSetAt
            fuelPriceGradeRaw = kept.fuelPriceGradeRaw
        }
    }
}

extension TripRecord {
    /// Stops ordered by `(dayIndex, sortOrder, id.uuidString)`, exactly like the old `orderedStops`.
    public var orderedStops: [StopRecord] {
        (stops ?? []).sorted {
            ($0.dayIndex, $0.sortOrder, $0.id.uuidString) < ($1.dayIndex, $1.sortOrder, $1.id.uuidString)
        }
    }

    public var startDay: LocalDay {
        get { LocalDay(iso: startDayISO) ?? Fallback.startDay }
        set { startDayISO = RawColumn.kept(newValue, over: startDayISO, reading: { LocalDay(iso: $0) ?? Fallback.startDay }) { $0.iso } }
    }

    public var transferTimings: [Int: TransferTiming] {
        get { TransferTimingsCodec.parse(transferTimingsRaw, dayCount: dayCount, default: transferTimingDefault) }
        set {
            let value = newValue.filter { $0.key > 0 && $0.key < dayCount && $0.value != transferTimingDefault }
            let stored = transferTimingsRaw
            let before = TransferTimingsCodec.parse(stored, dayCount: dayCount, default: transferTimingDefault)
            transferTimingsRaw = RawColumn.kept(value, over: stored, reading: { _ in before }) {
                RawColumn.carrying(TransferTimingsCodec.encode($0, default: transferTimingDefault), over: stored,
                                   unreadable: TransferTimingsCodec.isUnreadable, changed: RawColumn.changedDays(before, $0))
            }
        }
    }

    /// Every arriving day whose timing is not Morning Of, whatever the default: the list the trip's value and its file carry.
    var transferTimingsAgainstMorning: [Int: TransferTiming] {
        var out: [Int: TransferTiming] = [:]
        for day in 1..<max(dayCount, 1) where transferTiming(intoDay: day) != .morning { out[day] = transferTiming(intoDay: day) }
        return out
    }

    /// Takes a list that gives every arriving day's timing against Morning Of (a day not listed is Morning Of) and keeps, for each
    /// day, only a choice that differs from this trip's default.
    func setTransferTimings(againstMorning timings: [Int: TransferTiming]) {
        var choices: [Int: TransferTiming] = [:]
        for day in 1..<max(dayCount, 1) where (timings[day] ?? .morning) != transferTimingDefault { choices[day] = timings[day] ?? .morning }
        transferTimings = choices
    }

    /// As `Trip.transferTimingDefault`.
    public var transferTimingDefault: TransferTiming {
        transferTimingDefaultRaw.flatMap(TransferTiming.init(rawValue:)) ?? .morning
    }

    /// Day starts for days past the last are not kept, as transfer timings are not.
    public var dayStartOverrides: [Int: Int] {
        get { DayStartOverridesCodec.parse(dayStartOverridesRaw, dayCount: dayCount) }
        set {
            let stored = dayStartOverridesRaw, before = DayStartOverridesCodec.parse(stored, dayCount: dayCount)
            dayStartOverridesRaw = RawColumn.kept(newValue.filter { $0.key < dayCount }, over: stored, reading: { _ in before }) {
                RawColumn.carrying(DayStartOverridesCodec.encode($0), over: stored, unreadable: DayStartOverridesCodec.isUnreadable,
                                   changed: RawColumn.changedDays(before, $0))
            }
        }
    }

    /// The V6 columns as one value. Set it after `dayCount`.
    public var costs: StoredTripCosts {
        get {
            StoredTripCosts(vehicleID: vehicleID, fuelBasisRaw: fuelBasisRaw, customMPG: customMPG, gasPriceMilli: gasPriceMilli,
                            gasPriceSetAt: gasPriceSetAt, gasPriceGradeRaw: gasPriceGradeRaw, electricityPriceMilli: electricityPriceMilli,
                            dayStartMinutes: dayStartMinutes, dayStartOverrides: dayStartOverrides,
                            drivingLimitMinutes: drivingLimitMinutes, latestArrivalMinutes: latestArrivalMinutes,
                            fuelGradeRaw: fuelGradeRaw, transferTimingDefaultRaw: transferTimingDefaultRaw,
                            nightlyBudgetCents: nightlyBudgetCents, avoidTolls: avoidTolls, avoidHighways: avoidHighways,
                            fuelReservePercent: fuelReservePercent)
        }
        set {
            vehicleID = newValue.vehicleID
            fuelBasisRaw = newValue.fuelBasisRaw
            customMPG = newValue.customMPG
            gasPriceMilli = newValue.gasPriceMilli
            gasPriceSetAt = newValue.gasPriceSetAt
            gasPriceGradeRaw = newValue.gasPriceGradeRaw
            electricityPriceMilli = newValue.electricityPriceMilli
            dayStartMinutes = newValue.dayStartMinutes
            dayStartOverrides = newValue.dayStartOverrides
            drivingLimitMinutes = newValue.drivingLimitMinutes
            latestArrivalMinutes = newValue.latestArrivalMinutes
            fuelGradeRaw = newValue.fuelGradeRaw
            transferTimingDefaultRaw = newValue.transferTimingDefaultRaw
            nightlyBudgetCents = newValue.nightlyBudgetCents
            avoidTolls = newValue.avoidTolls
            avoidHighways = newValue.avoidHighways
            fuelReservePercent = newValue.fuelReservePercent
        }
    }

    /// The value form: stops in order, a stop whose place is nil dropped.
    public func value() -> Trip {
        Trip(id: id, name: name, startDay: startDay, dayCount: dayCount, stops: orderedStops.compactMap { $0.value() },
             notes: notes, transferTimings: transferTimingsAgainstMorning, folderID: folder?.id, sortOrder: sortOrder,
             isPinned: isPinned, pinnedAt: pinnedAt, createdAt: createdAt, updatedAt: updatedAt,
             startPlaceID: startPlaceID, timeZonePolicy: TimeZonePolicy(rawValue: timeZonePolicyRaw) ?? .spot, costs: costs)
    }

    /// Writes every stored scalar of `trip` (not `id`, not the folder or stops relationships).
    /// Used by imports, with values read from a file. A `Trip` made by hand carries default costs (`Trip.init`), and applying it
    /// replaces every cost column; pass `costs: nil` to leave them.
    public func apply(_ trip: Trip) {
        name = trip.name
        startDay = trip.startDay
        dayCount = trip.dayCount
        notes = trip.notes
        createdAt = trip.createdAt
        updatedAt = trip.updatedAt
        sortOrder = trip.sortOrder
        isPinned = trip.isPinned
        pinnedAt = trip.pinnedAt
        startPlaceID = trip.startPlaceID
        timeZonePolicyRaw = RawColumn.kept(trip.timeZonePolicy, over: timeZonePolicyRaw,
                                           reading: { TimeZonePolicy(rawValue: $0) ?? .spot }) { $0.rawValue }
        if let costs = trip.costs { self.costs = costs }
        // Against the default the trip now has: the file's when its costs were read, else this device's.
        setTransferTimings(againstMorning: trip.transferTimings)
    }
}

// MARK: - Vehicle

extension VehicleRecord {
    public func value() -> StoredVehicle {
        StoredVehicle(id: id, name: name, year: year, make: make, model: model, trim: trim, kindRaw: kindRaw, fuelGradeRaw: fuelGradeRaw,
                      cityMPG: cityMPG, highwayMPG: highwayMPG, combinedMPG: combinedMPG, kWhPer100Miles: kWhPer100Miles,
                      rangeMiles: rangeMiles, tankGallons: tankGallons, epaID: epaID, isDefault: isDefault, createdAt: createdAt,
                      updatedAt: updatedAt)
    }

    /// Writes every stored scalar of `vehicle` (not `id`).
    public func apply(_ vehicle: StoredVehicle) {
        name = vehicle.name
        year = vehicle.year
        make = vehicle.make
        model = vehicle.model
        trim = vehicle.trim
        kindRaw = vehicle.kindRaw
        fuelGradeRaw = vehicle.fuelGradeRaw
        cityMPG = vehicle.cityMPG
        highwayMPG = vehicle.highwayMPG
        combinedMPG = vehicle.combinedMPG
        kWhPer100Miles = vehicle.kWhPer100Miles
        rangeMiles = vehicle.rangeMiles
        tankGallons = vehicle.tankGallons
        epaID = vehicle.epaID
        isDefault = vehicle.isDefault
        createdAt = vehicle.createdAt
        updatedAt = vehicle.updatedAt
    }
}
