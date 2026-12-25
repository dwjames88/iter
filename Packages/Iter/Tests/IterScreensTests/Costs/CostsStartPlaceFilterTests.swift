import Foundation
import Testing
import IterFeatures
@testable import IterScreens

/// Start place's list is filtered by what he types (DESIGN 2.13, R12-7): with no words every row, None first; with words the saved places whose
/// name holds them, the way the system matches, and no None row; words that match nothing leave no row. The list holds the trip's places and
/// the saved ones; a place found by a map search is saved first, and then is one of them.
@Suite struct CostsStartPlaceFilterTests {
    typealias Row = TripSettingsValues.Folder
    let none = Row(id: nil, name: CostsWords.noStartPlace)
    let kalispell = Row(id: UUID(), name: "Kalispell")
    let libby = Row(id: UUID(), name: "Libby, Montana")
    let cafe = Row(id: UUID(), name: "Caf\u{E9} Kalispell Center")

    @Test func noWordsLeaveEveryRowWithNoneFirst() {
        let rows = [none, kalispell, libby]
        #expect(StartPlaceChooser.visible(rows, filter: "") == rows)
        #expect(StartPlaceChooser.visible(rows, filter: "  \n ") == rows, "spaces are no words")
    }

    @Test func wordsLeaveTheMatchingPlacesAndNoNoneRow() {
        let rows = [none, kalispell, libby, cafe]
        #expect(StartPlaceChooser.visible(rows, filter: "Kalispell") == [kalispell, cafe])
        #expect(StartPlaceChooser.visible(rows, filter: "kali") == [kalispell, cafe], "case aside, and a part of a word")
        #expect(StartPlaceChooser.visible(rows, filter: "cafe") == [cafe], "accents aside")
        #expect(StartPlaceChooser.visible(rows, filter: " libby ") == [libby], "spaces around the words are no words")
    }

    @Test func wordsThatMatchNothingLeaveNoRow() {
        #expect(StartPlaceChooser.visible([none, kalispell], filter: "Zzyzx").isEmpty)
        #expect(StartPlaceChooser.visible([none], filter: "none").isEmpty, "the None row is never a match")
    }

    @Test func theWordsAreTheAddStopListsOwn() {
        #expect(CostsWords.filterStartPlaces == "Search Saved Places")
    }
}
