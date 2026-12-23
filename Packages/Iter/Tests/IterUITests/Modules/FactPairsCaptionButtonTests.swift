import SwiftUI
import Testing

@testable import IterUI

/// A caption that is a button is never cut. In a column narrower than its title the title takes a second line, between its words (DESIGN 2.5: the Costs
/// bar's Fuel pair with no vehicle, "Choose Vehicle", on the Mac panel's 300 pt and the phone's widths). A one-line title in a column too narrow for it ended
/// in an ellipsis, "Choose Ve…". The measure is what the layout built: the button's frame, against the same button's frame where it has all the room it
/// wants (a render 1200 wide), and against the button of the longest word alone (so no word is broken).
@MainActor
@Suite("Fact pairs: an action caption in a narrow column")
struct FactPairsCaptionButtonTests {
    /// The Costs bar's no-vehicle pairs: Fuel with its button, Lodging with its line, Total.
    private func bar() -> some View {
        FactPairs([.init("Fuel", "–", caption: "Choose Vehicle", captionIsAction: true, spoken: "Fuel, no data"),
                   .init("Lodging", "–", caption: "2 nights · 2 unpriced", spoken: "Lodging, no data"),
                   .init("Total", "–")], columns: 3, onCaption: { _ in })
            .padding(.horizontal, 16)
    }

    private func button(_ title: String, width: CGFloat) async throws -> CGRect {
        let view = FactPairs([.init("Fuel", "–", caption: title, captionIsAction: true)], columns: 3, onCaption: { _ in }).padding(.horizontal, 16)
        return try await Measure.frames(view, width: width).rect("pair.Fuel.caption")
    }

    @Test func atThreeHundredPointsTheTitleTakesTwoLinesAndIsNotCut() async throws {
        let roomy = try await Measure.frames(bar(), width: 1_200).rect("pair.Fuel.caption")
        let narrow = try await Measure.frames(bar(), width: 300).rect("pair.Fuel.caption")
        // The same two words set as two whole lines with all the room they want: the button a title broken between its words has.
        let ideal = try await button("Choose\nVehicle", width: 1_200)
        #expect(roomy.height > 0 && narrow.width > 0)
        // Not cut: either the whole title fits on one line (the button is as wide as it wants to be) or it took a second line (the button is taller).
        #expect(narrow.width >= roomy.width - 0.5 || narrow.height >= roomy.height + 8, "one line, cut: roomy \(roomy), narrow \(narrow)")
        // In this column it does not fit on one line, so it took two.
        #expect(narrow.height >= roomy.height + 8, "the title wraps to a second line at 300 pt: roomy \(roomy), narrow \(narrow)")
        // Between its words only, no ellipsis: the button is exactly the one that "Choose" over "Vehicle", both whole, makes. A word broken or ended in "…" is
        // narrower or shorter than that.
        #expect(abs(narrow.width - ideal.width) < 0.5 && abs(narrow.height - ideal.height) < 0.5, "two whole lines: ideal \(ideal), at 300 pt \(narrow)")
    }

    @Test func whereItFitsItStaysOnOneLineAsItWas() async throws {
        let roomy = try await Measure.frames(bar(), width: 1_200).rect("pair.Fuel.caption")
        let wide = try await Measure.frames(bar(), width: 440).rect("pair.Fuel.caption")
        #expect(abs(wide.height - roomy.height) < 0.5 && abs(wide.width - roomy.width) < 0.5, "440 pt: one line, as it was: roomy \(roomy), 440 \(wide)")
    }
}
