#if os(macOS)
import CoreGraphics
import SwiftUI
import Testing
import Vision
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

/// The Mac place card's order: five modules about the light, then one closed disclosure, More About This Place, that holds Now (when there is a
/// reading), Worth Knowing, Why This Place and Sources.
@MainActor @Suite("Place card: the modules and More About This Place on the Mac", .serialized) struct PlaceCardMoreTests {
    private let us = TimelineLines.us
    private static let light = ["card.nextLight", "card.week", "card.sky", "card.hours", "card.sunMoon"]
    private static let about = ["card.now", "card.worthKnowing", "card.whyPlace", "card.sources"]

    private func settled() async throws -> PanelFixture {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let conditions = f.models.conditionsModel(for: try #require(f.find.card?.place))
        #expect(await PanelFixture.wait { conditions.observation != nil })
        return f
    }

    private func frames(_ card: PlaceCardView, width: CGFloat = 260) async throws -> LayoutProbe {
        try await CostsSnapshot.frames(card.environment(\.locale, us), width: width, height: 4_000)
    }

    /// Top to bottom, none over another.
    private func inOrder(_ names: [String], _ p: LayoutProbe) -> Bool {
        let f = names.compactMap { p.frame($0) }
        return f.count == names.count && zip(f, f.dropFirst()).allSatisfy { $0.maxY <= $1.minY + 0.5 }
    }

    /// Whether the card draws it: a module with nothing to say is not laid out, or reports an empty frame.
    private func draws(_ name: String, _ p: LayoutProbe) -> Bool { p.frame(name).map { $0.height > 0 } ?? false }

    /// The words the card draws, read from its picture.
    private func text(_ card: PlaceCardView) async throws -> String {
        let image = try await Snapshot.image(card.environment(\.locale, us), appearance: .light, size: CGSize(width: 380, height: 2_400))
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    @Test func fiveModulesThenOneClosedDisclosure() async throws {
        let f = try await settled(), p = try await frames(PlaceCardView(models: f.models))
        #expect(inOrder(["card.actions"] + Self.light + ["card.more"], p), "\(p.frames)")
        #expect(!Self.about.contains { draws($0, p) }, "closed: \(p.names(withPrefix: "card."))")
        let more = try #require(p.frame("card.more")), row = try #require(p.frame("card.moreRow"))
        #expect(more.height < 1.5 * row.height && row.height >= PanelMetrics.target, "the row alone, a target high: \(more), \(row)")
    }

    @Test func openItHoldsNowWorthKnowingWhyThisPlaceAndSources() async throws {
        let f = try await settled(), p = try await frames(PlaceCardView(models: f.models, showsMore: true))
        #expect(inOrder(Self.light + ["card.moreRow"] + Self.about, p) && Self.about.allSatisfy { draws($0, p) }, "\(p.frames)")
        let more = try #require(p.frame("card.more")), sources = try #require(p.frame("card.sources"))
        #expect(more.contains(sources.insetBy(dx: 1, dy: 1)), "inside the disclosure: \(more), \(sources)")
        #expect(try #require(p.frame("card.worthKnowing")).width == p.frame("card.week")?.width, "its modules are as wide as the others")
    }

    @Test func withNoReadingThereIsNoNow() async throws {
        let f = try PanelFixture()
        let place = try #require(f.mesaArch)
        f.models.openPlace(place.id)
        f.models.conditions[place.id] = ConditionsModel(place: try #require(f.find.card).place, feed: StalledFeed(), now: { PanelFixture.clock })
        let p = try await frames(PlaceCardView(models: f.models, showsMore: true))
        #expect(!draws("card.now", p) && draws("card.worthKnowing", p) && draws("card.whyPlace", p), "\(p.names(withPrefix: "card."))")
    }

    @Test func aStopsCardKeepsItsModulesAfterTheActionsAndRemoveLast() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id, stop = try #require(f.models.buildModel(for: id).stops.first { $0.name == "Lodging in Moab" })
        f.models.openStop(trip: id, stop: stop.id)
        let p = try await frames(PlaceCardView(models: f.models, stop: PlaceCardStop(trip: id, stop: stop.id)), width: 380)
        #expect(inOrder(["card.actions", "card.thisStop", "card.stay", "card.timing", "card.nextLight", "card.week", "card.more", "card.removeFromTrip"], p), "\(p.frames)")
    }

    @Test func theClosedCardsTextHasNoFormulaOfWhereItsFiguresComeFrom() async throws {
        let f = try await settled(), text = try await text(PlaceCardView(models: f.models))
        #expect(text.contains("Light This Week") && text.contains("Sun and Moon") && text.contains("More About This Place"), "the picture was read: \(text)")
        for word in ["MGRS", "computed on device", "World Magnetic Model", "Worth Knowing", "Sources"] { #expect(!text.localizedCaseInsensitiveContains(word), "\(word) in \(text)") }
    }
}
#endif
