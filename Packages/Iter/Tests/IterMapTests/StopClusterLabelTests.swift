import Foundation
import IterFeatures
import Testing
@testable import IterMap

/// What a cluster of trip stops says (DESIGN.md 3.3): their numbers, never how many.
@Suite struct StopClusterLabelTests {
    func label(_ numbers: [Int], lodging: Bool = false, start: Bool = false, bridges: [Int] = []) -> StopClusterLabel {
        StopClusterLabel(numbers: numbers, hasLodging: lodging, hasStart: start, bridges: bridges)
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

    @Test func aMemberWithoutANumberThatSitsInTheClusterBridgesTheRange() {
        // The sample trip's numbers on the map are 1, 3, 4, 6, 7, 8, 9 with beds at 2 and 5.
        let four = StopClusterLabel(members: [(4, .stop), (5, .lodging), (6, .stop), (7, .stop), (8, .stop), (9, .stop)])
        #expect(four.text == "4\u{2013}9" && four.symbols == ["bed.double.fill"], "4, bed, 6 to 9 reads 4 to 9 and a bed")
        let one = StopClusterLabel(members: [(1, .stop), (2, .lodging), (3, .stop)])
        #expect(one.text == "1\u{2013}3" && one.symbols == ["bed.double.fill"])
        let home = StopClusterLabel(members: [(0, .start), (1, .stop), (2, .stop)])
        #expect(home.text == "1\u{2013}2" && home.symbols == ["house.fill"])
        // Two beds and a start place, all inside.
        let all = StopClusterLabel(members: [(1, .stop), (2, .lodging), (3, .stop), (4, .stop), (5, .lodging), (6, .stop)])
        #expect(all.text == "1\u{2013}6")
    }

    @Test func aGapWhoseStopIsNotInTheClusterStillBreaksTheRange() {
        #expect(StopClusterLabel(members: [(4, .stop), (7, .stop)]).text == "4, 7")
        // The bed is stop 5, in the cluster; stop 6 is not: 4 and 7 are not consecutive.
        #expect(StopClusterLabel(members: [(4, .stop), (5, .lodging), (7, .stop)]).text == "4, 7")
        #expect(StopClusterLabel(members: [(4, .stop), (5, .lodging), (7, .stop)]).symbols == ["bed.double.fill"])
        // A bed beside a single number is no range.
        #expect(StopClusterLabel(members: [(4, .stop), (5, .lodging)]).text == "4")
        // The lodging bridges only the number it stands for.
        #expect(StopClusterLabel(members: [(4, .stop), (6, .lodging), (7, .stop)]).text == "4, 7")
    }

    @Test func membersAreReadFromTheirRoles() {
        let l = StopClusterLabel(members: [(3, .stop), (0, .lodging), (4, .stop), (0, .start)])
        #expect(l == label([3, 4], lodging: true, start: true, bridges: [0]))
    }

    @Test func voiceOverReadsTheStopsNotACount() {
        #expect(label([3, 4, 5]).spoken == "Stops 3 to 5. Double-tap to zoom.")
        #expect(label([2, 7]).spoken == "Stops 2 and 7. Double-tap to zoom.")
        #expect(label([2, 5, 7]).spoken == "Stops 2, 5 and 7. Double-tap to zoom.")
        #expect(label([2, 5, 7, 9]).spoken == "Stops 2, 5 and 2 more. Double-tap to zoom.")
        #expect(label([3], lodging: true).spoken == "Stop 3, with lodging. Double-tap to zoom.")
        #expect(label([3, 4, 5], lodging: true).spoken == "Stops 3 to 5, with lodging. Double-tap to zoom.")
        #expect(label([2, 7], lodging: true, start: true).spoken == "Stops 2 and 7, with lodging and start place. Double-tap to zoom.")
        let bridged = StopClusterLabel(members: [(4, .stop), (5, .lodging), (6, .stop), (7, .stop), (8, .stop), (9, .stop)])
        #expect(bridged.spoken == "Stops 4 to 9, with lodging. Double-tap to zoom.")
        #expect(label([], lodging: true, start: true).spoken == "lodging, start place. Double-tap to zoom.")
    }

    @MainActor @Test func theAccessibilityTitleOfTheContentIsTheSpokenLabel() {
        let content = PinContent(kind: .stopCluster(label([3, 4, 5]), otherDay: false))
        #expect(ClusterSummary.accessibilityTitle(for: content) == "Stops 3 to 5. Double-tap to zoom.")
    }
}
