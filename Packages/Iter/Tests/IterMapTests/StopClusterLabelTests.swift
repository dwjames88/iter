import Foundation
import IterFeatures
import Testing
@testable import IterMap

/// What a cluster of trip stops says (DESIGN.md 3.3): their numbers, never how many.
@Suite struct StopClusterLabelTests {
    func label(_ numbers: [Int], lodging: Bool = false, start: Bool = false) -> StopClusterLabel {
        StopClusterLabel(numbers: numbers, hasLodging: lodging, hasStart: start)
    }

    @Test func consecutiveNumbersAreARange() {
        #expect(label([3, 4, 5]).text == "3\u{2013}5")
        #expect(label([3, 4]).text == "3\u{2013}4")
        #expect(label([1, 2, 3, 4, 5, 6, 7, 8]).text == "1\u{2013}8")
        #expect(label([5, 3, 4]).text == "3\u{2013}5", "in any order")
    }

    @Test func otherNumbersAreListedUpToThree() {
        #expect(label([2, 7]).text == "2, 7")
        #expect(label([7, 2]).text == "2, 7")
        #expect(label([2, 5, 7]).text == "2, 5, 7")
        #expect(label([1, 2, 4]).text == "1, 2, 4", "not all consecutive: listed")
    }

    @Test func moreThanThreeAreTheFirstTwoAndHowManyMore() {
        #expect(label([2, 5, 7, 9]).text == "2, 5 +2")
        #expect(label([2, 3, 4, 9]).text == "2, 3 +2", "a run with a gap is not a range")
        #expect(label([2, 5, 7, 9, 11, 12]).text == "2, 5 +4")
    }

    @Test func aNumberIsNeverACount() {
        // Two stops, numbered 5 and 9, must not read as "2", and nine stops must not read as "9".
        #expect(label([5, 9]).text == "5, 9")
        #expect(!label([1, 2, 3, 4, 5, 6, 7, 8, 9]).text.contains("9 ") && label([1, 2, 3, 4, 5, 6, 7, 8, 9]).text == "1\u{2013}9")
    }

    @Test func aMemberWithoutANumberAddsItsSymbolOnceAfterTheNumbers() {
        let l = label([3, 4, 5], lodging: true)
        #expect(l.text == "3\u{2013}5" && l.symbols == ["bed.double.fill"])
        let both = label([2, 7], lodging: true, start: true)
        #expect(both.text == "2, 7" && both.symbols == ["bed.double.fill", "house.fill"])
        // Duplicated numbers (the same stop twice) count once.
        #expect(label([4, 4, 5]).text == "4\u{2013}5")
    }

    @Test func aClusterOfOnlyUnnumberedMembersIsTheSymbolAlone() {
        let only = label([], lodging: true)
        #expect(only.text.isEmpty && only.symbols == ["bed.double.fill"])
        let both = label([], lodging: true, start: true)
        #expect(both.text.isEmpty && both.symbols == ["bed.double.fill", "house.fill"])
        #expect(label([], start: true).symbols == ["house.fill"])
    }

    @Test func membersAreReadFromTheirRoles() {
        let l = StopClusterLabel(members: [(3, .stop), (0, .lodging), (4, .stop), (0, .start)])
        #expect(l == label([3, 4], lodging: true, start: true))
    }

    @Test func voiceOverReadsTheStopsNotACount() {
        #expect(label([3, 4, 5]).spoken == "Stops 3 to 5. Double-tap to zoom.")
        #expect(label([2, 7]).spoken == "Stops 2 and 7. Double-tap to zoom.")
        #expect(label([2, 5, 7]).spoken == "Stops 2, 5 and 7. Double-tap to zoom.")
        #expect(label([2, 5, 7, 9]).spoken == "Stops 2, 5 and 2 more. Double-tap to zoom.")
        #expect(label([3], lodging: true).spoken == "Stop 3, lodging. Double-tap to zoom.")
        #expect(label([], lodging: true, start: true).spoken == "lodging, start place. Double-tap to zoom.")
    }

    @MainActor @Test func theAccessibilityTitleOfTheContentIsTheSpokenLabel() {
        let content = PinContent(kind: .stopCluster(label([3, 4, 5]), otherDay: false))
        #expect(ClusterSummary.accessibilityTitle(for: content) == "Stops 3 to 5. Double-tap to zoom.")
    }
}
