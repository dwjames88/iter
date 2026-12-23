import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// A measurement, not a pin (the lead's ruling of 01:46Z, item 5): the Canyon Country bar with no vehicle on a 375 pt phone at xxxLarge, the largest text size
// before the pairs stack from accessibility1. For each part the bar reports, its frame at 375 pt is set against the frame the same part has with all the
// room it wants (the same bar laid out 1,500 pt wide): a part narrower than that is cut or wrapped. The lines it prints are the report; the test asserts only that it measured.

@MainActor @Suite("Placement: the no-vehicle bar at 375 pt and xxxLarge, measured", .serialized) struct PlacementNarrowTextTests {
    @Test func measureEveryPartOfTheBarAt375AndXXXLarge() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let costs = try #require(f.models.costsModel(for: id))
        let bar = try #require(costs.bar)
        func view() -> some View {
            CostsBar(bar, onOpenSummary: {}, onChooseVehicle: {}, onCommitPrice: { _ in .saved }, onUseAverages: {})
                .padding(.horizontal, 16).dynamicTypeSize(.xxxLarge)
        }
        let narrow = try await CostsSnapshot.frames(view(), width: 375, height: 600)
        let roomy = try await CostsSnapshot.frames(view(), width: 1_500, height: 600)
        let names = narrow.names(withPrefix: "pair.").sorted()
        #expect(!names.isEmpty, "the bar reported its pairs")
        for name in names {
            guard let n = narrow.frame(name), let r = roomy.frame(name) else { continue }
            let verdict = n.width < r.width - 0.5 ? (n.height > r.height + 4 ? "wraps to \(Int((n.height / r.height).rounded())) lines" : "CUT (narrower than it wants, one line)") : "whole"
            print("MEASURE xxxLarge 375 \(name): \(Int(n.width)) x \(Int(n.height)) pt against \(Int(r.width)) x \(Int(r.height)) wanted: \(verdict)")
        }
    }
}
