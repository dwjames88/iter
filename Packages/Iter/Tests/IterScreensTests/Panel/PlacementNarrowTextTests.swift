import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// A measurement, not a pin (the lead's ruling of 01:46Z, item 5): the Canyon Country bar with no vehicle on a 375 pt phone at xxxLarge, the largest text size before
// the pairs stack from accessibility1. Each part the bar reports (a pair's label and value, the Choose Vehicle button and its title) is set against the same part
// laid out 1,500 pt wide, where it has all the room it wants; a label or value narrower than that is cut. The button's title is set against the same two words
// as two whole lines. The report is written as a known issue so it prints in the log of a simulator run and never fails it; the test asserts only that it measured.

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
        let ideal = try await CostsSnapshot.frames(FactPairs([.init("Fuel", "–", caption: "Choose\nVehicle", captionIsAction: true)], columns: 3, onCaption: { _ in })
            .padding(.horizontal, 16).dynamicTypeSize(.xxxLarge), width: 1_500, height: 600)
        var lines: [String] = []
        for name in narrow.names(withPrefix: "pair.").filter({ $0.hasSuffix(".label") || $0.hasSuffix(".value") }).sorted() {
            guard let n = narrow.frame(name), let r = roomy.frame(name) else { continue }
            lines.append("\(name): \(Int(n.width)) x \(Int(n.height)) pt, wanted \(Int(r.width)) x \(Int(r.height)): \(n.width < r.width - 0.5 ? "CUT" : "whole")")
        }
        if let button = narrow.frame("pair.Fuel.caption"), let title = narrow.frame("pair.Fuel.caption.title"),
           let wanted = roomy.frame("pair.Fuel.caption"), let whole = ideal.frame("pair.Fuel.caption.title"), let wholeButton = ideal.frame("pair.Fuel.caption") {
            let twoLines = abs(button.height - wholeButton.height) < 0.5
            let wordsWhole = title.width >= whole.width - 0.5 && abs(title.height - whole.height) < 0.5
            let verdict: String
            let oneLineTitle: Bool = roomy.frame("pair.Fuel.caption.title").map { title.width >= $0.width - 0.5 && abs(title.height - $0.height) < 0.5 } ?? false
            if button.width >= wanted.width - 0.5 { verdict = "one line, whole" }
            else if oneLineTitle { verdict = "one line, whole (the bezel's side padding is tighter)" }
            else if twoLines && wordsWhole { verdict = "two lines, words whole" }
            else { verdict = "CUT or a word broken (title \(title), two whole lines \(whole))" }
            let sizes = "title \(Int(title.width)) x \(Int(title.height)), \(Int(button.width)) x \(Int(button.height)) pt, wanted \(Int(wanted.width)) x \(Int(wanted.height)) on one line, \(Int(wholeButton.width)) x \(Int(wholeButton.height)) as two whole lines"
            lines.append("Choose Vehicle button: " + sizes + ": " + verdict)
        } else {
            lines.append("Choose Vehicle button: no frame reported")
        }
        // The bar itself, drawn at 375 pt and xxxLarge, for looking at: build/tc8/bar-375-xxxlarge-ios.png (on the simulator), bar-375-xxxlarge.png (on the Mac).
        var repo = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { repo = repo.deletingLastPathComponent() }
        let folder = repo.appending(path: "build/tc8", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The same bar at accessibility1, where the pairs have always stacked, beside it for comparing.
        for (name, size) in [("bar-375-xxxlarge", DynamicTypeSize.xxxLarge), ("bar-375-accessibility1", .accessibility1)] {
            let drawn = CostsBar(bar, onOpenSummary: {}, onChooseVehicle: {}, onCommitPrice: { _ in .saved }, onUseAverages: {}).padding(.horizontal, 16).dynamicTypeSize(size)
            let image = try await Snapshot.image(drawn.frame(width: 375, alignment: .topLeading), appearance: .light, size: CGSize(width: 375, height: 560))
            try Snapshot.write(image, to: folder.appending(path: "\(name)\(Snapshot.suffix).png"))
        }
        // The lead's ruling of 07:02Z, 24 Dec: the Choose Vehicle title holds its words whole, so where the grid cannot hold them the pairs stack. (The report above is
        // kept as the failure's message.)
        let report: String = lines.joined(separator: " | ")
        let title = try #require(narrow.frame("pair.Fuel.caption.title"), "\(narrow.frames.keys.sorted())")
        let whole = try #require(ideal.frame("pair.Fuel.caption.title"))
        #expect(title.width >= whole.width - 0.5, "a word is broken at 375 pt and xxxLarge: the title is \(title.width) wide, its whole words need \(whole.width): \(report)")
        #expect(!lines.isEmpty, "the bar reported its parts")
    }
}
