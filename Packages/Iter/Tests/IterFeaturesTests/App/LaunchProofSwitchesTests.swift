import Foundation
import Testing
@testable import IterFeatures

/// `-IterTripDay <n>` and `-IterOpenStop <n>` (the proof switches): 1-based, as "Day 2" and a stop's plate read. A value that is not a number, or is
/// under 1, is ignored like every other switch's unknown value; a value past the trip's end is ignored where it is applied (`Shell2ProofSwitchesTests`).
@Suite("Proof switches") struct LaunchProofSwitchesTests {
    @Test func theDayAndTheStopParseAsOneBasedNumbers() {
        let options = LaunchOptions(arguments: ["-IterPanel", "trip", "-IterTripDay", "2", "-IterOpenStop", "3"])
        #expect(options.tripDay == 2 && options.openStop == 3)
        #expect(options.panel == .trip, "the other switches are as they were")
    }

    @Test func aValueThatIsNotAPositiveNumberIsIgnored() {
        for bad in ["0", "-1", "two", "", "1.5"] {
            let options = LaunchOptions(arguments: ["-IterTripDay", bad, "-IterOpenStop", bad])
            #expect(options.tripDay == nil && options.openStop == nil, "\(bad)")
        }
        #expect(LaunchOptions(arguments: ["-IterTripDay"]).tripDay == nil, "a switch with no value")
        #expect(LaunchOptions(arguments: ["-IterOpenStop"]).openStop == nil)
    }

    @Test func absentMeansNil() {
        let options = LaunchOptions(arguments: ["-IterPanel", "trip"])
        #expect(options.tripDay == nil && options.openStop == nil)
        #expect(LaunchOptions().tripDay == nil && LaunchOptions().openStop == nil)
    }
}
