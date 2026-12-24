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

    /// The frames of the caption button and of its title at `width`, for a caption `title`.
    private func button(_ title: String, width: CGFloat, typeSize: DynamicTypeSize? = nil) async throws -> (button: CGRect, title: CGRect) {
        let view = FactPairs([.init("Fuel", "–", caption: title, captionIsAction: true)], columns: 3, onCaption: { _ in }).padding(.horizontal, 16)
        let probe = try await Measure.frames(view, width: width, typeSize: typeSize)
        return (probe.rect("pair.Fuel.caption"), probe.rect("pair.Fuel.caption.title"))
    }

    /// Whether the pairs were drawn as the grid (a label per column) or stacked as rows (every label at the leading edge).
    private func isGrid(_ p: LayoutProbe) -> Bool {
        Set(["Fuel", "Lodging", "Total"].compactMap { p.frame("pair.\($0).label")?.minX.rounded() }).count == 3
    }

    @Test func atThreeHundredPointsTheTitleTakesTwoLinesAndIsNotCut() async throws {
        let roomy = try await Measure.frames(bar(), width: 1_200).rect("pair.Fuel.caption")
        let narrowProbe = try await Measure.frames(bar(), width: 300)
        let narrow = narrowProbe.rect("pair.Fuel.caption"), title = narrowProbe.rect("pair.Fuel.caption.title")
        // The same two words set as two whole lines with all the room they want: what a title broken between its words looks like.
        let ideal = try await button("Choose\nVehicle", width: 1_200)
        #expect(roomy.height > 0 && narrow.width > 0)
        // Not cut: either the whole title fits on one line (the button is as wide as it wants to be) or it took a second line (the button is taller).
        #expect(narrow.width >= roomy.width - 0.5 || narrow.height >= roomy.height + 8, "one line, cut: roomy \(roomy), narrow \(narrow)")
        // In this column it does not fit on one line, so it took two, as tall as the two whole lines make it.
        #expect(abs(narrow.height - ideal.button.height) < 0.5, "two lines: ideal \(ideal.button), at 300 pt \(narrow)")
        // Between its words only, no ellipsis: a title that wraps takes the room it was offered (the frame of a wrapped Text is its proposal), so it is never
        // narrower than its longest whole word, "Choose" (a word that did not fit would make it narrower, and break or end in an ellipsis); and it is two lines
        // high, as the two whole lines are (a word broken onto a third line would make it taller).
        #expect(title.width >= ideal.title.width - 0.5 && abs(title.height - ideal.title.height) < 0.5, "whole words: ideal title \(ideal.title), at 300 pt \(title)")
    }

    @Test func whereItFitsItStaysOnOneLineAsItWas() async throws {
        let roomy = try await Measure.frames(bar(), width: 1_200).rect("pair.Fuel.caption")
        let wide = try await Measure.frames(bar(), width: 440).rect("pair.Fuel.caption")
        #expect(abs(wide.height - roomy.height) < 0.5 && abs(wide.width - roomy.width) < 0.5, "440 pt: one line, as it was: roomy \(roomy), 440 \(wide)")
    }

    // MARK: The longest word is never broken: the pairs stack where a column cannot hold it (the lead's ruling of 07:02Z, 24 Dec)

    #if os(iOS)
    /// On the phone at 375 pt and xxxLarge three columns cannot hold "Choose": the bar read "Choos / e Ve…" (bar-375-xxxlarge-ios.png). The pairs stack, with the
    /// button whole. (On the Mac a column's least width is its longest word's, so no width breaks one there; the invariant below covers it.)
    @Test func onThePhoneAt375AndXXXLargeThePairsStack() async throws {
        let p = try await Measure.frames(bar(), width: 375, typeSize: .xxxLarge)
        let ideal = try await button("Choose\nVehicle", width: 2_400, typeSize: .xxxLarge)
        #expect(!isGrid(p), "stacked: every label at the leading edge")
        #expect(p.rect("pair.Fuel.caption.title").width >= ideal.title.width - 0.5, "no word is broken")
    }
    #endif

    /// Where the grid holds every word it stays the grid: the Mac panel's 300, the phones' 375 and 402, the inspector's 440, at the default size.
    @Test(arguments: [CGFloat(300), 375, 402, 440]) func whereTheWordsFitTheGridStaysTheGrid(width: CGFloat) async throws {
        let p = try await Measure.frames(bar(), width: width)
        #expect(isGrid(p), "\(width) pt at the default size is the grid")
    }

    /// A bar with no action caption is the grid at any width: nothing to measure, nothing changes.
    @Test func aBarWithNoActionCaptionNeverStacksForAWord() async throws {
        let plain = FactPairs([.init("Fuel", "$48.64", caption: "15.7 gal"), .init("Lodging", "–", caption: "2 nights · 2 unpriced"), .init("Total", "–")],
                              columns: 3, onCaption: { _ in }).padding(.horizontal, 16)
        let p = try await Measure.frames(plain, width: 150)
        #expect(isGrid(p))
    }

    /// The rule as an invariant over the widths and text sizes the app draws at: whichever form is drawn, the button's title holds its words whole. On the phone
    /// at 375 pt and xxxLarge a three-column grid cannot (the bar read "Choos / e Ve…"), and the pairs stack.
    @Test(arguments: [CGFloat(300), 375, 402, 440], [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility3])
    func noWidthOrTextSizeBreaksAWord(width: CGFloat, size: DynamicTypeSize) async throws {
        let p = try await Measure.frames(bar(), width: width, typeSize: size)
        let title = p.rect("pair.Fuel.caption.title")
        let ideal = try await button("Choose\nVehicle", width: 2_400, typeSize: size)
        #expect(title.width >= ideal.title.width - 0.5, "\(width) pt at \(size): the title is \(title.width) wide, its whole words need \(ideal.title.width) (\(isGrid(p) ? "grid" : "stacked"))")
        if size >= .accessibility1 { #expect(!isGrid(p), "from accessibility1 the pairs stack, as they always have") }
    }
}
