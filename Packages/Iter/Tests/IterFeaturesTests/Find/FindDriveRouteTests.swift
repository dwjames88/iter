import Foundation
import Testing
import IterModel
import IterSources
@testable import IterFeatures

/// DESIGN.md E18 and the accuracy rule: a row's drive time and road distance come from ONE route answer, never `eta` plus a second
/// request; the route's traffic and estimate flags reach the row as the router gave them; until it answers the row says so and
/// claims no road distance.
@MainActor
@Suite("FindModel: one route per row (E18)") struct FindDriveRouteTests {
    /// A route that follows no formula of the straight line: only the answer for that destination can produce both of its figures.
    private static func answer(traffic: Bool = false, estimate: Bool = false) -> @Sendable (Coordinate, Coordinate) -> Route? {
        { from, to in
            Route(path: [from, to], seconds: 600 + abs(to.latitude) * 10, meters: 1_000 + abs(to.longitude) * 100, isTrafficAware: traffic, isEstimate: estimate)
        }
    }

    @Test func eachRowRequestsOneRouteAndNeverAnEta() async throws {
        let routing = StrictRouting(answer: Self.answer())
        let r = try Rig(routing: routing)
        await r.search()
        #expect(await waitUntil { r.model.rows.allSatisfy { $0.drive?.basis.isRouted == true } })
        #expect(routing.etaCalls == 0, "the eta path is gone")
        #expect(routing.routeDestinations.count == r.model.rows.count && r.model.rows.count == 6, "one request per row, none for the distance")
        #expect(Set(routing.routeDestinations.map { "\($0.latitude),\($0.longitude)" }).count == 6)
    }

    @Test func timeAndDistanceOfARowAreTheTwoFiguresOfItsOwnRoute() async throws {
        let routing = StrictRouting(answer: Self.answer())
        let r = try Rig(routing: routing)
        await r.search()
        #expect(await waitUntil { r.model.rows.allSatisfy { $0.drive?.basis.isRouted == true } })
        for row in r.model.rows {
            let drive = try #require(row.drive)
            #expect(drive.seconds == 600 + abs(row.coordinate.latitude) * 10)
            #expect(drive.meters == 1_000 + abs(row.coordinate.longitude) * 100)
            #expect(drive.minutes == max(1, Int((600 + abs(row.coordinate.latitude) * 10) / 60 + 0.5)))
        }
    }

    @Test func theRoutesFlagsReachTheRowUnchanged() async throws {
        for (traffic, estimate, basis) in [(true, false, FindDriveBasis.liveTraffic), (false, false, .typicalTraffic), (false, true, .typicalTraffic),
                                           (true, true, .liveTraffic)] {
            let r = try Rig(routing: StrictRouting(answer: Self.answer(traffic: traffic, estimate: estimate)))
            await r.search()
            #expect(await waitUntil { r.model.rows.allSatisfy { $0.drive?.basis.isRouted == true } })
            for row in r.model.rows {
                #expect(row.drive?.basis == basis, "isTrafficAware \(traffic)")
                #expect(row.drive?.isEstimate == estimate, "isEstimate \(estimate)")
                #expect(row.drive?.isRoadRoute == !estimate)
            }
        }
    }

    @Test func untilTheRouterAnswersTheDriveIsAStraightLineEstimateWithNoRoadDistance() async throws {
        let r = try Rig(routing: FindFixtures.Routing(hangs: true))
        await r.search()
        #expect(await waitUntil { r.model.rows.contains { $0.isFetchingDrive } })
        for row in r.model.rows {
            let drive = try #require(row.drive)
            #expect(drive.basis == .straightLine && !drive.basis.isRouted && !drive.isRoadRoute)
            #expect(drive.meters == nil && drive.seconds == nil, "a straight-line figure is never put where a road distance goes")
            #expect(drive.minutes >= 1 && drive.text.hasPrefix("~") && drive.text.hasSuffix("straight-line"))
            #expect(row.distanceBasis == .fromYou && row.distanceKm != nil, "the row still has the straight-line distance, from you")
        }
    }

    @Test func aRouterThatCannotAnswerLeavesTheEstimateLabelledAndShowsNoZero() async throws {
        let r = try Rig(routing: StrictRouting(answer: { _, _ in nil }))
        await r.search()
        #expect(await waitUntil { r.model.rows.allSatisfy { !$0.isFetchingDrive } })
        #expect(r.model.rows.allSatisfy { $0.drive?.basis == .straightLine && $0.drive?.meters == nil && ($0.drive?.minutes ?? 0) >= 1 })
    }

    @Test func aRouteWithNoTimeIsNotAnAnswer() async throws {
        let r = try Rig(routing: StrictRouting(answer: { from, to in Route(path: [from, to], seconds: 0, meters: 0) }))
        await r.search()
        #expect(await waitUntil { r.model.rows.allSatisfy { !$0.isFetchingDrive } })
        #expect(r.model.rows.allSatisfy { $0.drive?.basis == .straightLine }, "never \"0 min\" or \"0 mi\"")
    }

    @Test func theOldScreensKeepGettingTheSameSecondsAsBefore() async throws {
        let routing = FindFixtures.Routing()
        let r = try Rig(routing: routing)
        await r.search()
        #expect(await waitUntil { r.model.rows.allSatisfy { $0.drive?.basis.isRouted == true } })
        for row in r.model.rows {
            // The old `eta` of the double: straight line times 1.3 at 70 km/h, plus a minute, to the nearest minute (at least one).
            let straight = FindFixtures.moab.distance(to: row.coordinate)
            let seconds = straight * 1.3 / (70_000.0 / 3600.0) + 60
            #expect(row.drive?.minutes == max(1, Int((seconds / 60).rounded())))
            #expect(row.drive?.text.hasSuffix("drive") == true)
        }
        #expect(routing.calls == 6, "the double counts route and eta alike, and eta delegates: still one call per row")
    }

    @Test func theDoublesDefaultRouteIsMarkedAnEstimate() async throws {
        let route = try await FindFixtures.Routing().route(from: FindFixtures.moab, to: FindFixtures.mesaArch, departing: nil)
        #expect(route.isEstimate && !route.isTrafficAware)
        let measured = try await FindFixtures.Routing(isTrafficAware: true, isEstimate: false).route(from: FindFixtures.moab, to: FindFixtures.mesaArch, departing: nil)
        #expect(!measured.isEstimate && measured.isTrafficAware)
    }
}

