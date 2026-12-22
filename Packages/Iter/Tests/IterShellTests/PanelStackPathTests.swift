import Foundation
import SwiftUI
import Testing
import IterFeatures
@testable import IterShell

/// The rules a stack of panel levels is drawn by (DESIGN.md 2.2): Suggestions and Results at its foot are the root page, the rest are pushes.
@MainActor
@Suite("Panel stack path") struct PanelStackPathTests {
    final class Box { var levels: [PanelRoute]; init(_ levels: [PanelRoute]) { self.levels = levels } }

    let place = PanelRoute.place(UUID())

    @Test func suggestionsAndResultsAtTheFootAreTheRootPageDrawnInPlace() {
        #expect(PanelStackPath.inPlace([]) == 0 && PanelStackPath.rootLevel([]) == nil)
        #expect(PanelStackPath.inPlace([.suggestions]) == 1 && PanelStackPath.rootLevel([.suggestions]) == .suggestions)
        #expect(PanelStackPath.inPlace([.suggestions, .results]) == 2 && PanelStackPath.rootLevel([.suggestions, .results]) == .results)
        #expect(PanelStackPath.inPlace([.results, place]) == 1 && PanelStackPath.rootLevel([.results, place]) == .results, "a card over Results is a push")
        #expect(PanelStackPath.inPlace([place, .results]) == 0 && PanelStackPath.rootLevel([place, .results]) == nil, "only the foot counts")
        #expect(PanelStackPath.inPlace([.allTrips]) == 0)
    }

    @Test func theBindingHoldsThePushesAndWritesThemBehindTheLevelsDrawnInPlace() {
        let box = Box([.results, place])
        let levels = Binding(get: { box.levels }, set: { box.levels = $0 })
        let pushed = PanelStackPath.pushed(levels)
        #expect(pushed.wrappedValue == [place])
        pushed.wrappedValue = []
        #expect(box.levels == [.results], "a pop leaves the root page's level")
        pushed.wrappedValue = [.allTrips, place]
        #expect(box.levels == [.results, .allTrips, place], "a push goes after it")
    }

    @Test func withNoLevelDrawnInPlaceEveryLevelIsAPush() {
        let box = Box([])
        let pushed = PanelStackPath.pushed(Binding(get: { box.levels }, set: { box.levels = $0 }))
        pushed.wrappedValue = [place]
        #expect(box.levels == [place] && pushed.wrappedValue == [place])
    }
}
