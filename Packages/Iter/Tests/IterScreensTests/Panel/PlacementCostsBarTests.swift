import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// TC8 item 1: the Costs bar in the trip, between the header and the readiness line (DESIGN 2.5: "Header, Costs bar, Readiness line"; "an empty trip: no bar").
// What is asserted is what was built: the frames `TripView` reports for its bar, header pairs and readiness line when it is laid out at a width, the
// values it hands the bar (the cost model's, which the cost team's own tests pin), and the Add Price sequence with a fake scroll.

@MainActor @Suite("Placement: the Costs bar (item 1)", .serialized) struct PlacementCostsBarTests {
    private func canyon() async throws -> (f: PanelFixture, id: UUID) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        return (f, try #require(f.canyonCountry).id)
    }

    @Test func canyonCountryDrawsTheBarBetweenTheHeaderAndTheReadinessLine() async throws {
        let (f, id) = try await canyon()
        let p = try await TripScreenFrames.probe(f, id, width: 402)
        let bar = try #require(p.frame("trip.costsBar"), "no Costs bar: \(p.frames.keys.sorted())")
        let header = try #require(p.frame("header.pair.Distance.value")), readiness = try #require(p.frame("trip.readiness"))
        #expect(header.maxY <= bar.minY && bar.maxY <= readiness.minY, "header \(header), bar \(bar), readiness \(readiness)")
    }

    @Test func canyonCountrysBarReadsAsAcceptance10() async throws {
        // DESIGN 2.5 acceptance 10: no vehicle, nothing priced: Fuel "–" with Choose Vehicle as its caption, Lodging "–" with "2 nights · 2 unpriced",
        // Total "–", no Gas price line.
        let (f, id) = try await canyon()
        let model = try #require(f.models.costsModel(for: id))
        let bar = try #require(model.bar)
        #expect(bar.fuel.value == "–" && bar.fuel.caption == "Choose Vehicle" && bar.fuel.captionIsAction, "\(bar.fuel)")
        #expect(bar.lodging.value == "–" && bar.lodging.caption == "2 nights · 2 unpriced", "\(bar.lodging)")
        #expect(bar.total.value == "–" && bar.gasLine == nil, "\(bar.total) \(String(describing: bar.gasLine))")
    }

    @Test func theTripHandsTheBarThePriceFieldOnlyWithAVehicle() async throws {
        // With no vehicle the bar has no price line (frame 10), so the field is not drawn; the Choose Vehicle caption is Fuel's.
        let (f, id) = try await canyon()
        let p = try await TripScreenFrames.probe(f, id, width: 402)
        #expect(p.frame("trip.costsBar") != nil && p.frame("costs.yourPrice") == nil && p.frame("costs.gasLine") == nil)
    }

    @Test func anEmptyTripDrawsNoBar() async throws {
        let f = try PanelFixture()
        let record = f.container.library.trips.create(name: "Nothing yet", startDay: LocalDay(year: 2027, month: 3, day: 1), dayCount: 2)
        let build = f.models.buildModel(for: record.id)
        build.open()
        var turns = 0
        while build.header == nil && turns < 200_000 { await Task.yield(); turns += 1 }
        #expect(build.header != nil)
        #expect(try #require(f.models.costsModel(for: record.id)).bar == nil, "the model has no bar for a trip with no stops")
        let p = try await TripScreenFrames.probe(f, record.id, width: 402)
        #expect(p.frame("header.pair.Dates.value") != nil && p.frame("trip.costsBar") == nil, "\(p.frames.keys.sorted())")
    }

    // MARK: Add Price: scroll to the bar, then focus on the next turn

    private final class Log { var lines: [String] = [] }

    @Test func addPriceScrollsToTheBarAtOnceAndFocusesYourPriceOnTheNextTurn() async {
        let log = Log()
        let sequence = AddPriceSequence(scrollTo: { log.lines.append("scroll \($0)") }, focus: { log.lines.append("focus") })
        sequence.request()
        #expect(log.lines == ["scroll \(TripView.costsBarID)"], "the bar is brought into view first; the field is not focused in the same turn")
        await sequence.settle()
        #expect(log.lines == ["scroll \(TripView.costsBarID)", "focus"], "\(log.lines)")
    }

    @Test func aSecondRequestBeforeTheFocusStillFocusesOnce() async {
        let log = Log()
        let sequence = AddPriceSequence(scrollTo: { _ in log.lines.append("scroll") }, focus: { log.lines.append("focus") })
        sequence.request()
        sequence.request()
        await sequence.settle()
        #expect(log.lines == ["scroll", "scroll", "focus"], "each request scrolls; the field takes focus once: \(log.lines)")
    }

    @Test func theBarsIdIsTheOneItsProbeAndTheScrollUse() {
        #expect(TripView.costsBarID == "trip.costsBar")
    }
}
