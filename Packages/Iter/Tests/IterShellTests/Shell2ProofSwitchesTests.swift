import Foundation
import Testing
import IterFeatures
import IterModel
@testable import IterShell

/// `-IterTripDay` and `-IterOpenStop` applied by the shell at launch (item 8): the trip opens on the day asked for (1-based, as "Day 2" reads) and the
/// card of the trip's nth stop (1-based, as its plate reads) is opened on top of it. A value the trip does not have is ignored.
@MainActor
@Suite("Shell2 proof switches") struct Shell2ProofSwitchesTests {
    static let trip = ["-IterPanel", "trip"]

    @Test func theTripOpensOnTheDayAskedFor() throws {
        let plain = try ShellFixture.shell(Self.trip)
        let shell = try ShellFixture.shell(Self.trip + ["-IterTripDay", "2"])
        #expect(shell.openTrip?.selectedDay == 1, "Day 2 reads index 1")
        #expect(plain.openTrip?.selectedDay != 1, "and without the switch it is the day the trip opens on")
        let last = try #require(shell.openTrip?.trip?.dayCount)
        #expect(last >= 3, "the sample trip runs several days")
        #expect(try ShellFixture.shell(Self.trip + ["-IterTripDay", "\(last)"]).openTrip?.selectedDay == last - 1, "the last day")
    }

    @Test func aDayTheTripDoesNotHaveIsIgnored() throws {
        let plain = try ShellFixture.shell(Self.trip)
        let past = try ShellFixture.shell(Self.trip + ["-IterTripDay", "99"])
        #expect(past.openTrip?.selectedDay == plain.openTrip?.selectedDay)
    }

    @Test func theNthStopsCardIsOpenedOnTheTrip() throws {
        let shell = try ShellFixture.shell(Self.trip + ["-IterOpenStop", "3"])
        let trip = try #require(shell.navigator.split.trip)
        let stops = try #require(shell.openTrip).stops
        let third = try #require(stops.count >= 3 ? stops[2] : nil)
        #expect(shell.navigator.split.inspector == [.stop(trip: trip, stop: third.id)], "the third stop's card is on top of its trip")
        #expect(shell.models.find.card?.place.id == third.placeID, "and the card is that stop's place")
    }

    @Test func aStopThatDoesNotExistIsIgnored() throws {
        let shell = try ShellFixture.shell(Self.trip + ["-IterOpenStop", "99"])
        #expect(shell.navigator.split.inspector.isEmpty)
        #expect(shell.navigator.split.trip != nil, "the trip is open all the same")
    }

    @Test func theSwitchesOnlyActWithThePanelOnTheTrip() throws {
        let home = try ShellFixture.shell(["-IterPanel", "home", "-IterOpenStop", "2", "-IterTripDay", "2"])
        #expect(home.navigator.split.trip == nil && home.navigator.path.isEmpty)
    }

    @Test func theDayAndTheStopTogether() throws {
        let shell = try ShellFixture.shell(Self.trip + ["-IterTripDay", "2", "-IterOpenStop", "1"])
        #expect(shell.openTrip?.selectedDay == 1, "the day asked for stays selected")
        #expect(shell.navigator.split.inspector.count == 1, "and the first stop's card is open")
    }
}
