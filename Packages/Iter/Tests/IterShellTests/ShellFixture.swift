import Foundation
import Testing
import IterFeatures
import IterModel
@testable import IterShell

/// The sample the shells launch on: sample mode at the fixed clock of docs/redesign/wireframes/SAMPLE-DATA.md, an in-memory store and the
/// seeded trip, with the launch switches a render adds.
@MainActor
enum ShellFixture {
    static let sample = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                         "-IterNow", "2026-12-07T18:20:00-07:00", "-IterShell", "new"]

    static func options(_ switches: [String] = []) -> LaunchOptions { LaunchOptions(arguments: sample + switches) }

    static func shell(_ switches: [String] = []) throws -> Shell2 {
        Shell2(container: try AppContainer.live(options: options(switches), bundleID: "com.dwjames.iter.render", environment: [:]))
    }
}
