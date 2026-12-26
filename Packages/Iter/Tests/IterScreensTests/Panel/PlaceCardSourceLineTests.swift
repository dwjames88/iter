#if os(macOS)
import SwiftUI
import Testing
import Vision
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

/// Where the Mac place card says where a figure comes from: not in Next Light and Sky while all is well (Why and Sources say it), and there when the
/// forecast is stale or quick; the notes of Coordinates and Declination are their rows' tooltips, not text.
@MainActor @Suite("Place card: source lines on the Mac", .serialized) struct PlaceCardSourceLineTests {
    private let us = TimelineLines.us
    private let width: CGFloat = 260 - 2 * PanelMetrics.margin

    private func nextLight(_ c: ConditionsModel, _ now: Date) -> NextLightModule {
        NextLightModule(conditions: c, now: now, isNarrow: true, isSample: true, showsWhy: .constant(false))
    }

    /// The words a view draws, read from its picture.
    private func text(_ view: some View, width: CGFloat? = nil, height: CGFloat = 320) async throws -> String {
        let image = try await Snapshot.image(view.environment(\.locale, us), appearance: .light, size: CGSize(width: width ?? self.width, height: height))
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private func settled() async throws -> (f: PanelFixture, conditions: ConditionsModel) {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        return (f, f.models.conditionsModel(for: try #require(f.find.card?.place)))
    }

    @Test func theRoutineSourceIsInWhyAndSourcesAndNotInNextLightAndSky() async throws {
        let (f, c) = try await settled(), now = f.models.now
        let next = try await text(nextLight(c, now)), sky = try await text(SkyAtWindowModule(conditions: c, now: now))
        #expect(next.contains("Why 58") && !next.contains("Sample data") && !next.contains("just now"), "\(next)")
        #expect(sky.contains("Temperature") && !sky.contains("Sample data") && !sky.contains("just now"), "\(sky)")
        let why = try await text(WhyModule(conditions: c, now: now), width: PanelMetrics.whyPopoverWidth, height: 520), sources = try await text(SourcesModule(conditions: c, now: now))
        #expect(why.contains("Sample data") && sources.contains("Sample data"), "\(why)\n\(sources)")
    }

    @Test func aStaleForecastSaysSoWhereItDid() async throws {
        let (f, c) = try await settled(), now = f.models.now
        c.headline?.isStale = true
        for i in c.freshnessFacts.indices { c.freshnessFacts[i].isStaleInEngine = true }
        let next = try await text(nextLight(c, now)), sky = try await text(SkyAtWindowModule(conditions: c, now: now))
        #expect(next.contains("Stale, as of") && sky.contains("Stale, as of"), "\(next)\n\(sky)")
    }

    @Test func aQuickForecastSaysSoWhereItDid() async throws {
        let (f, _) = try await settled()
        let quick = f.installProvisionalConditions(for: try #require(f.find.card?.place))
        #expect(await PanelFixture.wait { quick.headline?.isProvisional == true })
        let next = try await text(nextLight(quick, f.models.now))
        #expect(next.contains(/Quick forecast . Sample data/), "\(next)")
    }

    @Test func theNotesOfCoordinatesAndDeclinationAreNotDrawn() async throws {
        let (f, c) = try await settled(), card = try #require(f.find.card)
        let worth = WorthKnowingModule(card: card, score: nil, conditions: c, readout: f.find.spots.readout(for: card.coordinate, elevationMeters: nil))
        let words = try await text(worth, height: 480)
        #expect(words.contains("Coordinates") && words.contains("Declination") && !words.contains("MGRS") && !words.contains("device"), "\(words)")
    }
}
#endif
