import Foundation
import Testing
import IterModel
import IterPlan
@testable import IterTripAI

// Order, cap and spread, and an order that is set once.

private let key = LegKey(UUID(), UUID())

private func row(_ name: String, along: Int, minutes: Int, kind: AlongKind = .fuel, routed: Bool = false, seconds: Double = 0) -> AlongRow {
    let detour = Detour(basis: routed ? .routed : .estimated, minutes: minutes, tenths: routed ? Tenths(miles: 1, kilometers: 2) : nil)
    let facts = AlongFacts(legIndex: 0, legKey: key, dayIndex: 0, drivenOnDay: 0, fromName: "A", toName: "B", crossTrackMeters: 1_000,
                           alongMeters: along, legFraction: 0.5, estimate: detour, addedSeconds: seconds)
    return AlongRow(candidate: candidate(name, c(47, -111), kinds: [kind]), facts: facts, detour: detour)
}

@Suite struct AlongRankerOrder {
    /// Five gas stations within 10 km and one 150 km on, cap 3: the two least-detour stations of the cluster and
    /// the far one, in Least Detour order.
    @Test func theSpreadKeepsTwoOfAClusterAndReachesTheFarStation() {
        let cluster = (1...5).map { row("Station \($0)", along: 100_000 + 2_500 * ($0 - 1), minutes: $0) }
        let far = row("Far Station", along: 250_000, minutes: 6)
        let ranking = AlongRanker.rank(cluster + [far], order: .leastDetour, cap: 3, maxDetourMinutes: nil)
        #expect(ranking.rows.map(\.id) == ["Station 1", "Station 2", "Far Station"])
        #expect(ranking.total == 6 && ranking.isCapped)
    }

    /// The places left under the cap are filled from the skipped rows in order; the rows shown stay in the sort's order.
    @Test func skippedRowsFillTheRestInOrder() {
        let cluster = (1...5).map { row("Station \($0)", along: 100_000 + 2_500 * ($0 - 1), minutes: $0) }
        #expect(AlongRanker.rank(cluster, order: .leastDetour, cap: 4, maxDetourMinutes: nil).rows.map(\.id) == ["Station 1", "Station 2", "Station 3", "Station 4"])
        // The spread counts a kind against its own kind only.
        let mixed = cluster.prefix(3) + [row("Cafe", along: 101_000, minutes: 4, kind: .food)]
        #expect(AlongRanker.rank(Array(mixed), order: .leastDetour, cap: 3, maxDetourMinutes: nil).rows.map(\.id) == ["Station 1", "Station 2", "Cafe"])
    }

    /// Least Detour: the minutes, then along the route, then name. A routed −1 and an estimated 0 both read "On the way"; they sort
    /// by the minutes computed, so the −1 comes first even though it lies further along.
    @Test func leastDetourOrdersByTheMinutesComputedThenRouteThenName() {
        let rows = [row("Bravo", along: 50_000, minutes: 3), row("Alpha", along: 50_000, minutes: 3), row("Early", along: 10_000, minutes: 3),
                    row("Routed", along: 90_000, minutes: -1, routed: true), row("Estimated", along: 80_000, minutes: 0)]
        #expect(AlongRanker.rank(rows, order: .leastDetour, cap: 20, maxDetourMinutes: nil).rows.map(\.id) == ["Routed", "Estimated", "Early", "Alpha", "Bravo"])
    }

    /// Two rows that show the same 4 min go by what their split adds in seconds before the route: 230 s at 10 km before 260 s
    /// at 5 km, so the order never contradicts the figures and is the same whatever order the rows arrived in.
    @Test func aTieInShownMinutesGoesToTheSmallerSplit() {
        let near = row("Near", along: 5_000, minutes: 4, seconds: 260), far = row("Far", along: 10_000, minutes: 4, seconds: 230)
        for rows in [[near, far], [far, near]] {
            #expect(AlongRanker.rank(rows, order: .leastDetour, cap: 8, maxDetourMinutes: nil).rows.map(\.candidate.name) == ["Far", "Near"])
        }
        #expect(AlongRanker.rank([near, far], order: .routeOrder, cap: 8, maxDetourMinutes: nil).rows.map(\.candidate.name) == ["Near", "Far"])
    }

    @Test func routeOrderFollowsTheRoad() {
        let rows = [row("Third", along: 90_000, minutes: 1), row("First", along: 10_000, minutes: 9), row("Second", along: 50_000, minutes: 5)]
        #expect(AlongRanker.rank(rows, order: .routeOrder, cap: 20, maxDetourMinutes: nil).rows.map(\.id) == ["First", "Second", "Third"])
    }

    /// Best Light: his light score, highest first, as Find's Best Light; a row with no score after every row with one; a tie in
    /// Least Detour's order (Dock's 3 min before Mill's 6). A score that arrives after the order is set moves nothing: the order is
    /// stale (Sort Now).
    @Test func bestLightOrdersByScoreThenLeastDetour() {
        let rows = [row("Mill", along: 10_000, minutes: 6), row("Bend", along: 30_000, minutes: 2), row("Gap", along: 50_000, minutes: 1),
                    row("Dock", along: 70_000, minutes: 3)]
        let scores: [AlongRow.ID: Double] = ["Mill": 80, "Bend": 95, "Dock": 80]
        let ranking = AlongRanker.rank(rows, order: .bestLight, cap: 8, maxDetourMinutes: nil, lightScores: scores)
        #expect(ranking.rows.map(\.id) == ["Bend", "Dock", "Mill", "Gap"])
        let shown = ranking.rows.map(\.id)
        #expect(!AlongRanker.isStale(shown: shown, rows: rows, order: .bestLight, cap: 8, maxDetourMinutes: nil, lightScores: scores))
        #expect(AlongRanker.isStale(shown: shown, rows: rows, order: .bestLight, cap: 8, maxDetourMinutes: nil,
                                    lightScores: scores.merging(["Gap": 99]) { a, _ in a }))
        // With no scores at all it is Least Detour's order.
        #expect(AlongRanker.rank(rows, order: .bestLight, cap: 8, maxDetourMinutes: nil).rows.map(\.id)
                == AlongRanker.rank(rows, order: .leastDetour, cap: 8, maxDetourMinutes: nil).rows.map(\.id))
    }

    /// Route Order's ties, along the same point of the route: the minutes each row shows ("On the way" is 0 whatever was computed,
    /// so a routed −1 and an estimated 0 tie), then the name.
    @Test func routeOrderBreaksATieByTheMinutesShownThenTheName() {
        let rows = [row("Five", along: 10_000, minutes: 5), row("Bravo", along: 10_000, minutes: 2), row("Alpha", along: 10_000, minutes: 2),
                    row("Zed", along: 10_000, minutes: -1, routed: true), row("Echo", along: 10_000, minutes: 0)]
        #expect(AlongRanker.rank(rows, order: .routeOrder, cap: 20, maxDetourMinutes: nil).rows.map(\.id)
                == ["Echo", "Zed", "Alpha", "Bravo", "Five"])
    }

    /// Best Light reads a score that is not a finite number as no score: last, in Least Detour's order among the unscored.
    @Test func aScoreThatIsNotANumberCountsAsNone() {
        let rows = [row("Mill", along: 10_000, minutes: 6), row("Bend", along: 30_000, minutes: 2), row("Gap", along: 50_000, minutes: 1),
                    row("Dock", along: 70_000, minutes: 3)]
        let scores: [AlongRow.ID: Double] = ["Mill": .nan, "Bend": 95, "Dock": .infinity]
        #expect(AlongRanker.rank(rows, order: .bestLight, cap: 8, maxDetourMinutes: nil, lightScores: scores).rows.map(\.id)
                == ["Bend", "Gap", "Dock", "Mill"])
    }

    /// min(20, the preference): a cap of 50 still shows 20; "Showing 20 of 30".
    @Test func neverMoreThanTwentyRows() {
        let rows = (0..<30).map { row("Place \($0)", along: 50_000 * $0, minutes: $0 % 7) }
        let ranking = AlongRanker.rank(rows, order: .leastDetour, cap: 50, maxDetourMinutes: nil)
        #expect(ranking.rows.count == 20 && ranking.total == 30)
        #expect(AlongRanker.rank(rows, order: .leastDetour, cap: -3, maxDetourMinutes: nil).rows.isEmpty)
    }

    /// "Within 10 minutes" drops every row over 10 as shown (an "On the way" −1 is 0); a routed detour that lands over the
    /// limit on a shown row marks it and makes the order stale, and moves nothing.
    @Test func theDetourLimitIsApplied() {
        let rows = [row("Five", along: 10_000, minutes: 5), row("Ten", along: 20_000, minutes: 10), row("Eleven", along: 30_000, minutes: 11),
                    row("Way", along: 40_000, minutes: -1, routed: true)]
        let ranking = AlongRanker.rank(rows, order: .leastDetour, cap: 8, maxDetourMinutes: 10)
        #expect(ranking.rows.map(\.id) == ["Way", "Five", "Ten"] && ranking.total == 3)
        #expect(AlongRanker.rank(rows, order: .leastDetour, cap: 8, maxDetourMinutes: nil).total == 4)
        var landed = rows[1]
        landed.detour = Detour(basis: .routed, minutes: 12, tenths: Tenths(miles: 41, kilometers: 66))
        #expect(landed.isOver(maxDetourMinutes: 10) && !rows[1].isOver(maxDetourMinutes: 10) && !landed.isOver(maxDetourMinutes: nil))
        #expect(AlongRanker.isStale(shown: ranking.rows.map(\.id), rows: [rows[3], rows[0], landed], order: .leastDetour, cap: 8,
                                    maxDetourMinutes: 10))
        #expect(AlongWords.overDetourLimit(10, locale: Locale(identifier: "en_US")) == "Over your 10\u{00A0}min limit")
        #expect(AlongWords.overDetourLimitSpoken(10) == "Over your 10 minute limit")
    }

    /// A routed detour that lands after the order is set moves no row; it makes the order stale (Sort Now).
    @Test func aLateRoutedDetourMakesTheOrderStaleAndMovesNothing() {
        let first = row("Near", along: 10_000, minutes: 2), second = row("Later", along: 60_000, minutes: 4)
        let shown = AlongRanker.rank([first, second], order: .leastDetour, cap: 8, maxDetourMinutes: nil).rows.map(\.id)
        #expect(shown == ["Near", "Later"])
        var landed = second
        landed.detour = Detour(basis: .routed, minutes: 0, tenths: Tenths(miles: -1, kilometers: -2))
        #expect(AlongRanker.isStale(shown: shown, rows: [first, landed], order: .leastDetour, cap: 8, maxDetourMinutes: nil))
        #expect(!AlongRanker.isStale(shown: shown, rows: [first, second], order: .leastDetour, cap: 8, maxDetourMinutes: nil))
    }
}
