import Foundation
import Testing
import IterModel
import IterSources
@testable import IterFeatures

// What the map draws for a drive (DESIGN.md 3.4 "Route", acceptance 3.8 item 6): a drive with a road path is drawn along the road, solid; a
// drive that is only a straight segment, whatever its time says, is the estimated form, dashed, so it can never be mistaken for a route.
// The map's flag (`BuildMapLeg.isEstimate`, "drawn straight and dashed") is not the drive's (`Leg.isEstimate`, "the time is a guess"):
// every caption, the Costs bar and the rows keep reading the drive's.

/// The fixture's figures with a bent road path of many points: what the live provider answers.
private final class RoadRouting: RoutingProvider, @unchecked Sendable {
    let descriptor = MontanaRouting().descriptor
    let base = MontanaRouting()
    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        var route = try await base.route(from: from, to: to, departing: departing)
        route.path = (0..<30).map { i in
            let t = Double(i) / 29, bend = sin(t * .pi) * 0.08
            return Coordinate(latitude: from.latitude + (to.latitude - from.latitude) * t + (to.longitude - from.longitude) * bend,
                              longitude: from.longitude + (to.longitude - from.longitude) * t - (to.latitude - from.latitude) * bend)
        }
        return route
    }
    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA { try await base.eta(from: from, to: to, departing: departing) }
}

@MainActor
@Suite("The map's leg style follows the road geometry") struct BuildMapLegStyleTests {
    @Test func aDriveAnsweredWithItsRoadIsDrawnAlongTheRoadAndSolid() async throws {
        let trip = try MontanaTrip()
        trip.routingOverride = RoadRouting()
        let model = trip.model()
        #expect(await trip.load(model))
        let legs = model.mapContent.legs
        #expect(legs.count == 5)
        #expect(legs.allSatisfy { !$0.isEstimate }, "a drive with a road path is a route")
        #expect(legs.allSatisfy { $0.path.count > 2 }, "and its drawn path follows the road, not the segment between the ends: \(legs.map(\.path.count))")
        let layer = try #require(ModelLayers.trip(of: model))
        #expect(layer.legs.map(\.path) == legs.map(\.path) && layer.legs.allSatisfy { !$0.isEstimated }, "the map layer is given the same path, solid")
    }

    @Test func aRoutedDriveWithOnlyItsTwoEndsIsTheDashedStraightFormWhateverItsTimeSays() async throws {
        let trip = try MontanaTrip()   // the fixture's router: routed figures, a two-point path
        let model = trip.model()
        #expect(await trip.load(model))
        let legs = model.mapContent.legs
        #expect(legs.count == 5)
        #expect(legs.allSatisfy { $0.isEstimate }, "a straight segment is the estimated form, drawn dashed")
        let layer = try #require(ModelLayers.trip(of: model))
        #expect(layer.legs.allSatisfy { $0.isEstimated })
        // What the drive says does not change: the times are routed, so no row, header, day pane or caption calls them an estimate.
        #expect(model.header?.drivingIncludesEstimate == false)
        #expect(model.driveRows.allSatisfy { !$0.isEstimate })
        #expect(model.dayHeaders().count == 2 && model.dayHeaders().allSatisfy { !$0.hasEstimatedDrive })
    }

    @Test func aDriveNotAnsweredYetIsTheDashedEstimateAndItsCaptionsSayEstimate() async throws {
        let trip = try MontanaTrip()
        let held = FakeRouting()
        held.hold()
        trip.routingOverride = held
        let model = trip.model()
        model.open()
        model.refreshIfChanged()
        let legs = model.mapContent.legs
        #expect(legs.count == 5 && legs.allSatisfy { $0.isEstimate })
        #expect(model.header?.drivingIncludesEstimate == true)
        held.release()
    }

    /// A leg names the two stops it joins (the start place for the first), so the map matches its ends to stops exactly and not by the nearest
    /// stop within 300 m of a road's end: a road's own first point can be farther than that from the stop it leaves (24 December, the owner's
    /// Montana picture, where the Logan Pass drive was matched to no stop).
    @Test func aLegNamesTheStopsItJoins() async throws {
        let trip = try MontanaTrip()
        let model = trip.model()
        #expect(await trip.load(model))
        let layer = try #require(ModelLayers.trip(of: model))
        let start = try #require(layer.stops.first { $0.role == .start })
        let stops = layer.stops.filter { $0.role != .start }.sorted { $0.number < $1.number }
        #expect(layer.legs.count == 5)
        #expect(layer.legs.first?.fromStopID == start.stopID, "the first drive leaves from the start place")
        for leg in layer.legs {
            let ends = try #require(layer.endStops(of: leg))
            #expect(ends.from.stopID == leg.fromStopID && ends.to.stopID == leg.toStopID)
        }
        // The fixture's drives, in order: start to the first stop, and each stop to the next that is not skipped.
        let order = [start] + stops
        #expect(layer.legs.map(\.toStopID).compactMap { $0 }.count == 5)
        #expect(Set(layer.legs.compactMap(\.fromStopID)).isSubset(of: Set(order.map(\.stopID))))
    }
}
