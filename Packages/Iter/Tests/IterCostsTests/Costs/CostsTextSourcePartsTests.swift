import Foundation
import Testing
import IterCosts

/// A source in its two lines (`CostsText.sourceParts`, DESIGN 4.4: "wrapped after its comma"), so a view stacks them and never splits
/// the sentence itself: a stop's name may hold a comma of its own. Joined with a space they are `sourceText`.
@Suite struct CostsTextSourcePartsTests {
    let en = Locale(identifier: "en_US")
    let denver = TimeZone(identifier: "America/Denver")!
    /// Sat Jun 12 2027, 7:30 AM MDT, the sample's clock; a price typed Fri Jun 11, 6:00 AM MDT (12:00 UTC); EIA's Monday, Jun 7.
    let now = Date(timeIntervalSince1970: 1_812_807_000)
    let typedAt = Date(timeIntervalSince1970: 1_812_715_200)
    let week = Date(timeIntervalSince1970: 1_812_326_400)

    func parts(_ source: LegPrice.Source) -> [String] { CostsText.sourceParts(source, now: now, timeZone: denver, locale: en) }
    func text(_ source: LegPrice.Source) -> String? { CostsText.sourceText(source, now: now, timeZone: denver, locale: en) }

    @Test func aNameWithACommaKeepsItWhole() {
        let moab = LegPrice.Source.fuelStop(stopID: UUID(), name: "Moab, Utah", setAt: typedAt)
        #expect(parts(moab) == ["Moab, Utah,", "entered Jun 11"])
        #expect(text(moab) == "Moab, Utah, entered Jun 11")
    }

    @Test func eachSourceInTwoLines() {
        let average = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: week)
        #expect(parts(.fuelStop(stopID: UUID(), name: "Libby", setAt: typedAt)) == ["Libby,", "entered Jun 11"])
        #expect(parts(.trip(setAt: typedAt)) == ["Your price,", "entered Jun 11"])
        #expect(parts(.regional(average, isStale: false)) == ["EIA Rocky Mountain average,", "week of Jun 7"])
        #expect(parts(.regional(average, isStale: true)) == ["EIA Rocky Mountain average,", "week of Jun 7, latest available"])
        #expect(parts(.pending) == ["Finding the regional price…"])
        #expect(parts(.none).isEmpty && text(.none) == nil)
    }

    /// The sentence is the parts joined with a space, for every kind of source: one is never out of step with the other. A consistency
    /// check only (`sourceText` is built from `sourceParts`, so a change to the words moves both); the literal tests above and the core's
    /// `CostsTextTests` pin the words.
    @Test func theSentenceIsThePartsJoined() {
        let average = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: week)
        let sources: [LegPrice.Source] = [.fuelStop(stopID: UUID(), name: "Libby", setAt: typedAt), .trip(setAt: typedAt),
                                          .regional(average, isStale: true), .pending]
        for source in sources {
            #expect(text(source) == parts(source).joined(separator: " "))
        }
        #expect(text(.regional(average, isStale: false)) == "EIA Rocky Mountain average, week of Jun 7")
        #expect(text(.pending) == "Finding the regional price…")
    }
}
