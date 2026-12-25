import Foundation
import Testing
import IterFeatures
import IterScreens
@testable import IterShell

/// Selection in the Mac's three columns (REVIEW-12 section C), without a window: what the sidebar highlights, what a choice in it does, and which page the content column's root shows.
/// The trip's days are the sample's (Canyon Country: four days).
@MainActor
@Suite("Column selection", .serialized) struct ColumnSelectionTests {
    static func shell(_ switches: [String] = []) throws -> (Shell2, UUID) {
        let shell = try ShellFixture.shell(switches)
        let trip = try #require(shell.models.library.trips.first { $0.name == "Canyon Country" } ?? shell.models.library.trips.first).id
        return (shell, trip)
    }

    @Test func nothingIsSelectedWithNoTripOpen() throws {
        let (shell, _) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        #expect(shell.sidebarSelection == nil)
        #expect(shell.tripPage == .overview)
    }

    @Test func choosingATripOpensItAtItsOverview() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        shell.select(.trip(trip))
        #expect(shell.navigator.split.trip == trip)
        #expect(shell.tripPage == .overview)
        #expect(shell.sidebarSelection == .trip(trip), "the sidebar highlights the trip")
    }

    @Test func choosingADayOpensItsTripOnThatDaysPage() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        shell.select(.day(trip: trip, day: 2))
        #expect(shell.navigator.split.trip == trip)
        #expect(shell.tripPage == .day)
        #expect(shell.models.buildModel(for: trip).selectedDay == 2, "the trip's selected day is the one chosen")
        #expect(shell.sidebarSelection == .day(trip: trip, day: 2), "the sidebar highlights the day")
    }

    @Test func choosingAnotherDayMovesTheSelectionAndKeepsTheTripOpen() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        shell.select(.day(trip: trip, day: 1))
        shell.select(.day(trip: trip, day: 3))
        #expect(shell.sidebarSelection == .day(trip: trip, day: 3))
        #expect(shell.navigator.path == [.trip(trip)], "one trip level, nothing pushed")
    }

    @Test func theTripRowAfterADayReturnsToTheOverview() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        shell.select(.day(trip: trip, day: 2))
        shell.select(.trip(trip))
        #expect(shell.tripPage == .overview && shell.sidebarSelection == .trip(trip))
        #expect(shell.models.buildModel(for: trip).selectedDay == 2, "the day stays selected under the overview: the map keeps its day")
    }

    @Test func aStopIsPushedOverTheRootPageAndBackReturnsToIt() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        shell.select(.day(trip: trip, day: 0))
        let stop = try #require(shell.models.buildModel(for: trip).stops.first).id
        shell.models.selectStop(trip: trip, stop: stop)
        #expect(shell.navigator.split.inspector == [.stop(trip: trip, stop: stop)], "the stop is the column's pushed level")
        #expect(shell.tripPage == .day && shell.sidebarSelection == .day(trip: trip, day: 0), "the day stays highlighted under its stop")
        shell.navigator.back(from: .stop(trip: trip, stop: stop))
        #expect(shell.navigator.split.inspector.isEmpty && shell.tripPage == .day, "Back is the day's page again")
        #expect(shell.navigator.split.trip == trip, "and the trip is still open")
    }

    @Test func choosingARowWhileAStopIsOpenPopsToThatPage() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        shell.select(.day(trip: trip, day: 0))
        let stop = try #require(shell.models.buildModel(for: trip).stops.first).id
        shell.models.selectStop(trip: trip, stop: stop)
        shell.select(.day(trip: trip, day: 1))
        #expect(shell.navigator.split.inspector.isEmpty, "the stop goes: the choice is a different page")
        #expect(shell.sidebarSelection == .day(trip: trip, day: 1))
        shell.models.selectStop(trip: trip, stop: stop)
        shell.select(.trip(trip))
        #expect(shell.navigator.split.inspector.isEmpty && shell.tripPage == .overview)
    }

    @Test func aPageChosenForOneTripNeverShowsForAnother() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        let other = try #require(shell.models.library.trips.first { $0.id != trip }?.id)
        shell.select(.day(trip: trip, day: 2))
        shell.navigator.showTrip(other)   // another trip opens by some other road (the Next Trip card, a pin)
        #expect(shell.tripPage == .overview, "the day page was for the first trip")
        shell.column.tripChanged(to: other)
        shell.navigator.showTrip(trip)
        #expect(shell.tripPage == .overview, "and coming back to it is its overview, not a stale day")
    }

    @Test func anAddPriceOnADaysPageIsTheOverviewWithTheFuelBoxAskedForOnce() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        shell.select(.day(trip: trip, day: 2))
        let stop = try #require(shell.models.buildModel(for: trip).stops.first).id
        shell.models.selectStop(trip: trip, stop: stop)
        #expect(shell.navigator.split.inspector.last == .stop(trip: trip, stop: stop))
        shell.showPrice(trip: trip)
        #expect(shell.tripPage == .overview && shell.navigator.split.inspector.isEmpty, "the overview, with the stop popped")
        #expect(shell.column.wantsPrice, "the Fuel box is asked for")
        #expect(shell.sidebarSelection == .trip(trip))
        shell.column.priceShown()
        #expect(!shell.column.wantsPrice, "taken once")
    }

    @Test func aTripThatClosesPutsTheOverviewBack() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        shell.select(.day(trip: trip, day: 2))
        shell.navigator.closeTrip()
        shell.column.tripChanged(to: nil)
        #expect(shell.sidebarSelection == nil && shell.tripPage == .overview)
        shell.navigator.showTrip(trip)
        #expect(shell.tripPage == .overview)
    }

    @Test func aPlaceCardOpenInTheSidebarIsWhatTheSidebarHighlights() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        let place = try #require(shell.models.library.homePlaces.first).id
        shell.select(.trip(trip))
        shell.select(.place(place))
        #expect(shell.sidebarSelection == .place(place))
        #expect(shell.navigator.split.trip == trip, "the trip stays open under it")
        #expect(shell.models.find.card?.place.id == place, "the card is that place's")
    }

    // MARK: The launch switches

    @Test func theTripDaySwitchOpensTheDaysPage() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "trip", "-IterTripDay", "2"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        #expect(shell.navigator.split.trip == trip)
        #expect(shell.tripPage == .day)
        #expect(shell.models.buildModel(for: trip).selectedDay == 1)
        #expect(shell.sidebarSelection == .day(trip: trip, day: 1))
    }

    @Test func aTripLaunchWithNoDayOpensTheOverview() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "trip"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        #expect(shell.tripPage == .overview && shell.sidebarSelection == .trip(trip))
    }

    @Test func theOpenStopSwitchPushesTheStopOverItsDay() throws {
        let (shell, trip) = try Self.shell(["-IterPanel", "trip", "-IterOpenStop", "3"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        let stop = try #require(shell.models.buildModel(for: trip).stops.dropFirst(2).first)
        #expect(shell.navigator.split.inspector == [.stop(trip: trip, stop: stop.id)])
        #expect(shell.tripPage == .day, "a stop sits over a day's page")
    }
}
