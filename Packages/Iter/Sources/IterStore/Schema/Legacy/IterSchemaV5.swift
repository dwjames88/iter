import Foundation
import SwiftData

/// Version 5 of the store, frozen: the rebuild's models as they stood before V6 (the shape of a store the rebuild has opened).
/// Never edit these; they exist so SwiftData can read a V5 store and migrate it to `IterSchemaV6`. Entity names come from the
/// class names, the same as the live V6 classes, which is what keeps V5 to V6 a lightweight change.
public enum IterSchemaV5: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(5, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [PlaceRecord.self, TripRecord.self, StopRecord.self, FolderRecord.self,
         TripRunRecord.self, StopVisitRecord.self, DeletionRecord.self, SyncPeerRecord.self]
    }

    @Model
    final class FolderRecord {
        var id: UUID = UUID()
        var name: String = ""
        var kindRaw: String = "trips"
        var sortOrder: Double = 0
        var createdAt: Date = Date.now
        var updatedAt: Date = Date.now
        var isPinned: Bool = false
        var pinnedAt: Date?
        var parent: FolderRecord?

        @Relationship(deleteRule: .nullify, inverse: \FolderRecord.parent)
        var children: [FolderRecord]?
        @Relationship(deleteRule: .nullify, inverse: \TripRecord.folder)
        var trips: [TripRecord]?
        @Relationship(deleteRule: .nullify, inverse: \PlaceRecord.folder)
        var places: [PlaceRecord]?

        init(id: UUID = UUID()) {
            self.id = id
        }
    }

    @Model
    final class PlaceRecord {
        var id: UUID = UUID()
        var curatedID: String?
        var originRaw: String = "user"
        var externalID: String?
        var name: String = ""
        var locality: String = ""
        var latitude: Double = 0
        var longitude: Double = 0
        var timeZoneIdentifier: String = "UTC"
        var categoryRaw: String = "landscape"
        var bestLightRaw: String = ""
        var facing: Double?
        var blurb: String = ""
        var notes: String = ""
        var walkInMinutes: Int?
        var elevationMeters: Double?
        var popularity: Int = 50
        var tagsRaw: String = ""
        var isSaved: Bool = false
        var createdAt: Date = Date.now
        var updatedAt: Date = Date.now
        var folder: FolderRecord?
        var sortOrder: Double = 0
        var isPinned: Bool = false
        var pinnedAt: Date?
        var sourcesRaw: String = ""
        var citationsJSON: String = ""
        var verificationRaw: String = ""
        var discoveredAt: Date?
        var horizonJSON: String = ""

        @Relationship(deleteRule: .nullify, inverse: \StopRecord.place)
        var stops: [StopRecord]?

        init(id: UUID = UUID()) {
            self.id = id
        }
    }

    @Model
    final class TripRecord {
        var id: UUID = UUID()
        var name: String = ""
        var startDayISO: String = ""
        var dayCount: Int = 1
        var notes: String = ""
        var createdAt: Date = Date.now
        var updatedAt: Date = Date.now
        var folder: FolderRecord?
        var sortOrder: Double = 0
        var isPinned: Bool = false
        var pinnedAt: Date?
        var transferTimingsRaw: String = ""
        var startPlaceID: UUID?
        var timeZonePolicyRaw: String = "spot"

        @Relationship(deleteRule: .cascade, inverse: \StopRecord.trip)
        var stops: [StopRecord]?

        init(id: UUID = UUID()) {
            self.id = id
        }
    }

    @Model
    final class StopRecord {
        var id: UUID = UUID()
        var dayIndex: Int = 0
        var sortOrder: Double = 0
        var sessionRaw: String = "goldenEvening"
        var setUpBufferMinutes: Int = 20
        var note: String = ""
        var driveNote: String = ""
        var dwellMinutes: Int = 0
        var fixedArrivalISO: String = ""
        var kindRaw: String = "light"

        var trip: TripRecord?
        var place: PlaceRecord?

        init(id: UUID = UUID()) {
            self.id = id
        }
    }

    @Model
    final class TripRunRecord {
        var id: UUID = UUID()
        var tripID: UUID = UUID()
        var stateRaw: String = "armed"
        var startedAt: Date?
        var endedAt: Date?
        var currentStopID: UUID?
        var updatedAt: Date = Date.now

        init(id: UUID = UUID()) {
            self.id = id
        }
    }

    @Model
    final class StopVisitRecord {
        var id: UUID = UUID()
        var runID: UUID = UUID()
        var stopID: UUID = UUID()
        var statusRaw: String = "pending"
        var departedForAt: Date?
        var arrivedAt: Date?
        var leftAt: Date?
        var plannedLeaveBy: Date?
        var plannedArrival: Date?
        var updatedAt: Date = Date.now

        init(id: UUID = UUID()) {
            self.id = id
        }
    }

    @Model
    final class DeletionRecord {
        var id: UUID = UUID()
        var entityRaw: String = ""
        var entityID: UUID = UUID()
        var deletedAt: Date = Date.now

        init(id: UUID = UUID()) {
            self.id = id
        }
    }

    @Model
    final class SyncPeerRecord {
        var id: UUID = UUID()
        var peerName: String = ""
        var lastSyncAt: Date?
        var lastSentToken: String = ""
        var pairingKeyRef: String = ""

        init(id: UUID = UUID()) {
            self.id = id
        }
    }
}
