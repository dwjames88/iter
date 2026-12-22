import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The vehicle form at large text sizes (DESIGN 9: rows grow, nothing truncates). The offscreen accessibility tree cannot be read on the
/// build machine (the kit's sentinel test says so), so what VoiceOver reads is the models' own sentences (`GarageRowValue.spoken`,
/// `Level.spoken`), tested with the models; here, what the layout does with them is measured.
extension CostsAccessibilityTests {
    /// Side by side at the standard sizes, a figure's label over its field from `accessibility1`, so neither is squeezed.
    @Test func aFiguresLabelGoesOverItsFieldAtAccessibilitySizes() async throws {
        let label = "form.label.\(VehicleFormModel.Field.combined.title)", entry = "form.entry.combined"
        let sizes: [(DynamicTypeSize, stacked: Bool)] = [(.large, false), (.accessibility3, true)]
        for (size, stacked) in sizes {
            let view = VehicleFormContent(form: GarageSamples.form(GarageSamples.camry), onDelete: {}).environment(\.dynamicTypeSize, size)
            let probe = try await CostsSnapshot.frames(view, width: 375, height: 2000)
            let top = try #require(probe.frame(label), "\(size)"), field = try #require(probe.frame(entry), "\(size)")
            if stacked {
                #expect(top.maxY <= field.minY + 0.5, "\(size): label \(top) over field \(field)")
            } else {
                #expect(top.minY < field.maxY && field.minY < top.maxY, "\(size): label \(top) beside field \(field)")
            }
        }
    }
}
