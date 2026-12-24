import Foundation
import SwiftData
import IterModel
@testable import IterStore

/// Writes values as a V5 build stored them: the frozen V5 classes in a plain container, no migration plan. A `Trip`'s and a
/// `Stop`'s `costs` are not written: V5 has no such columns.
enum V5Writer {
    /// Returns the container, so that a caller can keep its connection open while it copies the store's files (`V5toV6Tests.writeV5Copy`).
    @discardableResult
    static func write(trips: [Trip], places: [Place] = [], folders: [Folder] = [], to url: URL,
                      extra: (ModelContext) -> Void = { _ in }) throws -> ModelContainer {
        let schema = Schema(versionedSchema: IterSchemaV5.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        let context = ModelContext(container)
        var folderRecords: [UUID: IterSchemaV5.FolderRecord] = [:]
        for folder in folders {
            let record = IterSchemaV5.FolderRecord(id: folder.id)
            context.insert(record)
            record.name = folder.name
            record.kindRaw = folder.kind.rawValue
            record.sortOrder = folder.sortOrder
            record.createdAt = folder.createdAt
            record.updatedAt = folder.updatedAt
            record.isPinned = folder.isPinned
            record.pinnedAt = folder.pinnedAt
            folderRecords[folder.id] = record
        }
        var placeRecords: [UUID: IterSchemaV5.PlaceRecord] = [:]
        for place in places + trips.flatMap({ $0.stops.map(\.place) }) where placeRecords[place.id] == nil {
            let record = IterSchemaV5.PlaceRecord(id: place.id)
            context.insert(record)
            record.curatedID = place.curatedID
            record.originRaw = place.origin.rawValue
            record.externalID = place.externalID
            record.name = place.name
            record.locality = place.locality
            record.latitude = place.coordinate.latitude
            record.longitude = place.coordinate.longitude
            record.timeZoneIdentifier = place.timeZoneIdentifier
            record.categoryRaw = place.category.rawValue
            record.bestLightRaw = place.bestLight.map(\.rawValue).joined(separator: ",")
            record.facing = place.facing
            record.blurb = place.blurb
            record.notes = place.notes
            record.walkInMinutes = place.walkInMinutes
            record.elevationMeters = place.elevationMeters
            record.popularity = place.popularity
            record.tagsRaw = place.tags.joined(separator: ",")
            record.isSaved = place.isSaved
            record.createdAt = place.createdAt
            record.updatedAt = place.updatedAt
            record.folder = place.folderID.flatMap { folderRecords[$0] }
            record.sortOrder = place.sortOrder
            record.isPinned = place.isPinned
            record.pinnedAt = place.pinnedAt
            record.sourcesRaw = place.sources.map(\.rawValue).joined(separator: ",")
            record.citationsJSON = place.citations.isEmpty ? "" : RecordJSON.string(place.citations)
            record.verificationRaw = place.verification?.rawValue ?? ""
            record.discoveredAt = place.discoveredAt
            record.horizonJSON = place.horizon.map { RecordJSON.string($0) } ?? ""
            placeRecords[place.id] = record
        }
        for trip in trips {
            let record = IterSchemaV5.TripRecord(id: trip.id)
            context.insert(record)
            record.name = trip.name
            record.startDayISO = trip.startDay.iso
            record.dayCount = trip.dayCount
            record.notes = trip.notes
            record.createdAt = trip.createdAt
            record.updatedAt = trip.updatedAt
            record.folder = trip.folderID.flatMap { folderRecords[$0] }
            record.sortOrder = trip.sortOrder
            record.isPinned = trip.isPinned
            record.pinnedAt = trip.pinnedAt
            record.transferTimingsRaw = TransferTimingsCodec.encode(trip.transferTimings)
            record.startPlaceID = trip.startPlaceID
            record.timeZonePolicyRaw = trip.timeZonePolicy.rawValue
            var perDay: [Int: Int] = [:]
            for stop in trip.stops {
                let stopRecord = IterSchemaV5.StopRecord(id: stop.id)
                context.insert(stopRecord)
                let index = perDay[stop.dayIndex, default: 0]
                perDay[stop.dayIndex] = index + 1
                stopRecord.dayIndex = stop.dayIndex
                stopRecord.sortOrder = Double(index)
                stopRecord.sessionRaw = stop.session.rawValue
                stopRecord.setUpBufferMinutes = stop.setUpBufferMinutes
                stopRecord.note = stop.note
                stopRecord.driveNote = stop.driveNote
                stopRecord.dwellMinutes = stop.dwellMinutes
                stopRecord.fixedArrivalISO = stop.fixedArrival?.iso ?? ""
                stopRecord.kindRaw = stop.kind.rawValue
                stopRecord.trip = record
                stopRecord.place = placeRecords[stop.place.id]
            }
        }
        extra(context)
        try context.save()
        return container
    }
}
