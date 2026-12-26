import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// The owner's review (REVIEW-12 findings 6 and 7, 24 Dec): the stop card's Remove was the one filled main-colour button and did nothing, its More menu held
// items with empty closures, and Start Trip was `Button {}`. Nothing a user can press may do nothing. Remove from Trip is the stop card's last row, in the
// system's red and not filled; it takes the stop out through the library, as one undo step, and goes back to the trip. Start Trip starts Go where Go can start
// from a trip (the phone and the iPad) and is not drawn on the Mac's inspector.

@MainActor @Suite("Placement: no dead buttons", .serialized) struct PlacementNoDeadButtonsTests {
    private let us = TimelineLines.us

    @Test func removeFromTripTakesTheStopOutThroughTheLibraryAndUndoPutsItBack() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let undo = UndoManager()
        m.models.library.undoManager = undo
        let libby = try #require(m.build.stops.first { $0.name == "Libby" }, "Montana has Libby")
        let count = m.build.stops.count
        m.models.selectStop(trip: m.id, stop: libby.id)   // what a tap on the stop's row runs
        func open() -> Bool { (m.models.navigator.path + m.models.navigator.split.inspector).contains(.stop(trip: m.id, stop: libby.id)) }   // the phone pushes it, the Mac's inspector holds it
        #expect(open(), "the card is the pushed level")

        PlaceCardView.removeFromTrip(PlaceCardStop(trip: m.id, stop: libby.id), models: m.models)
        m.build.refreshIfChanged()
        #expect(!m.build.stops.contains { $0.id == libby.id } && m.build.stops.count == count - 1, "Libby is out of the trip")
        #expect(!open(), "the card is gone: back at the trip")
        #expect(undo.canUndo && undo.undoActionName == "Remove from Trip", "one undo step, \(undo.undoActionName)")

        undo.undo()
        m.build.refreshIfChanged()
        #expect(m.build.stops.contains { $0.id == libby.id } && m.build.stops.count == count, "undo puts the stop back")
    }

    @Test func aStopsCardEndsWithRemoveFromTripAndNoFilledRemoveTile() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let lodge = try #require(m.build.stops.first { $0.name == "Lodge at Whitefish Lake" })
        m.models.openStop(trip: m.id, stop: lodge.id)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: m.models, detent: .large, stop: PlaceCardStop(trip: m.id, stop: lodge.id)).environment(\.locale, us),
                                               width: 402, height: 6_000)
        let remove = try #require(p.frame("card.removeFromTrip"), "\(p.frames.keys.sorted())")
        let stay = try #require(p.frame("card.stay")), actions = try #require(p.frame("card.actions"))
        #expect(remove.minY >= stay.maxY - 0.5 && remove.minY >= actions.maxY, "Remove from Trip is last on the card, after Stay: \(remove), \(stay)")
        #expect(p.frame("card.actions").map { $0.width } != nil)
        #expect(remove.width >= 300, "the row spans the card: \(remove)")
        // A place opened from Find has no such row.
        let f = try PanelFixture()
        f.models.openPlace(try #require(f.mesaArch).id)
        let find = try await CostsSnapshot.frames(PlaceCardView(models: f.models, detent: .large).environment(\.locale, us), width: 402, height: 6_000)
        #expect(find.frame("card.removeFromTrip") == nil)
    }

    @Test func theWordsAreRemoveFromTripNotRemove() throws {
        let text = try String(contentsOf: Self.source("PlaceCardView.swift"), encoding: .utf8)
        #expect(text.contains("\"Remove from Trip\"") && !text.contains("emphasis: .prominent"), "the filled Remove tile is gone")
    }

    /// No control of the stop card or the trip screen has an empty action: `Button {}`, `Button(...) {}`, and an action tile with no closure.
    @Test(arguments: ["PlaceCardView.swift", "TripView.swift"]) func noEmptyActionsInTheFilesThatDrawThem(file: String) throws {
        let text = try String(contentsOf: Self.source(file), encoding: .utf8)
        var offenders: [String] = []
        for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let l = String(line)
            if l.trimmingCharacters(in: .whitespaces).hasPrefix("//") || l.trimmingCharacters(in: .whitespaces).hasPrefix("///") { continue }
            if l.contains("Button {}") || l.range(of: #"Button\([^)]*\) \{\}"#, options: .regularExpression) != nil
                || l.range(of: #"ActionTile\(.*\)\s*$"#, options: .regularExpression) != nil { offenders.append("\(file):\(n + 1) \(l.trimmingCharacters(in: .whitespaces))") }
        }
        #expect(offenders.isEmpty, "a control with no action: \(offenders)")
    }

    /// Start Trip is the host's: with a host that hosts Go (a snapshot to draw) the button's action hands over to Go; with none, the navigator does nothing.
    @Test func startTripOpensGoWhereAGoIsHosted() async throws {
        let f = try PanelFixture(goSample: .drivingMissed)
        #expect(f.models.navigator.root != .go)
        TripView.startTrip(models: f.models)
        #expect(f.models.navigator.root == .go, "Start Trip hands over to Go")
    }

    @Test func startTripIsDrawnOnlyWhereAHostSuppliesIt() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id   // its first day is tomorrow: Start Trip shows where it is offered
        func probe(offers: Bool) async throws -> LayoutProbe {
            let noop: @MainActor () -> Void = {}
            let action: (@MainActor () -> Void)? = offers ? noop : nil
            return try await CostsSnapshot.frames(TripView(models: f.models, tripID: id).environment(\.locale, us).environment(\.panelStartTrip, action), width: 402, height: 14_000)
        }
        let on = try await probe(offers: true), off = try await probe(offers: false)
        #expect(on.frame("header.startTrip") != nil, "offered: \(on.frames.keys.sorted())")
        #expect(off.frame("header.startTrip") == nil, "not offered: Start Trip is not drawn")
        #expect(off.frame("header.tripSettings") != nil, "Trip Settings takes its place on the name line")
    }

    private static func source(_ name: String) -> URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { url = url.deletingLastPathComponent() }   // the file, Panel, IterScreensTests, Tests: now Packages/Iter
        return url.appending(path: "Sources/IterScreens/Panel/\(name)")
    }
}
