import Foundation
import Testing
import IterSources

/// The value type of E2 (`IterSources/Providers/SearchCompleting.swift`): its segments are what Suggestions draws bold.
@Suite("SearchCompletion") struct SearchCompletionTests {
    @Test func defaultsArePlaceWithNoHighlights() {
        let c = SearchCompletion(id: "x", title: "Mesa Arch")
        #expect(c.kind == .place && c.subtitle.isEmpty && c.titleHighlights.isEmpty && c.subtitleHighlights.isEmpty)
        #expect(c.titleSegments == [.init(text: "Mesa Arch", isHighlighted: false)])
        #expect(c.subtitleSegments.isEmpty)
    }

    @Test func segmentsCoverTheTextInOrder() {
        let s = SearchCompletion.segments(of: "Mesa Arch Trailhead", highlights: [0..<4, 5..<9])
        #expect(s.map(\.text) == ["Mesa", " ", "Arch", " Trailhead"])
        #expect(s.map(\.isHighlighted) == [true, false, true, false])
        #expect(s.map(\.text).joined() == "Mesa Arch Trailhead")
    }

    @Test func rangesAreClampedSortedAndMerged() {
        #expect(SearchCompletion.segments(of: "Arch", highlights: [2..<40, 0..<3, 7..<9, 1..<1]) == [.init(text: "Arch", isHighlighted: true)])
        #expect(SearchCompletion.segments(of: "Arch", highlights: [2..<3, 0..<1]).map(\.text) == ["A", "r", "c", "h"])
        #expect(SearchCompletion.segments(of: "Arch", highlights: [0..<2, 2..<4]) == [.init(text: "Arch", isHighlighted: true)])
    }

    @Test func offsetsCountCharactersNotUTF16Units() {
        let s = SearchCompletion.segments(of: "🏜️ Arch", highlights: [2..<6])
        #expect(s.last == .init(text: "Arch", isHighlighted: true))
        #expect(s.map(\.text).joined() == "🏜️ Arch")
    }

    @Test func aHighlightPastTheEndIsDropped() {
        #expect(SearchCompletion.segments(of: "Arch", highlights: [9..<12]) == [.init(text: "Arch", isHighlighted: false)])
        #expect(SearchCompletion.segments(of: "", highlights: [0..<3]).isEmpty)
    }

    @Test func valuesCompareAndHashByContent() {
        let a = SearchCompletion(id: "1", title: "A", titleHighlights: [0..<1], kind: .query)
        #expect(a == SearchCompletion(id: "1", title: "A", titleHighlights: [0..<1], kind: .query))
        #expect(Set([a, a]).count == 1)
        #expect(SearchCompletion.Kind.allCases == [.place, .query])
    }
}
