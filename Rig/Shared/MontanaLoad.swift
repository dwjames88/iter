#if DEBUG || ITER_RIG
import Foundation
import IterFeatures

/// `-IterSeedTrip montana`: the Montana Loop of SAMPLE-DATA section 6 (frames 15 to 20), seeded into an in-memory library. Compiled into
/// Debug and `ITER_RIG` builds only, and refuses a file store (`MontanaSample.seedIfRequested`), so it can never write into a real
/// library. The seeding and its tests are in IterFeatures (`Sample/MontanaSample.swift`); this is the rig's one call and its log line.
///
/// | Switch | Effect |
/// |---|---|
/// | `-IterSeedTrip montana` | the trip "Montana Loop" (Jun 12 to 13, 2027), Kootenai Falls in it, and the sample router answering its five drives with the fixture's figures |
/// | `-IterSeedTrip YES` | the Canyon Country sample, which the container seeds itself (`LaunchOptions.seedTrip`) |
///
/// Use it with `-IterNow 2027-06-12T07:30:00-06:00 -IterInMemoryStore YES -IterSampleDataEnabled YES` (the scripts add the last two).
/// The costs store's half (the Camry, the lodge's price and booking, Kootenai Falls' Skip) is seeded when the container has a costs store; the line says which.
@MainActor
enum MontanaLoad {
    /// Seeds the trip if the switch is present. Call after the container is built and before any model reads the library.
    static func seedIfRequested(_ container: AppContainer) {
        switch MontanaSample.seedIfRequested(container) {
        case .notRequested:
            return
        case .refused(let why):
            print("iter-rig: \(why)")
        case .seeded(_, let costs):
            let what = costs ? "with its vehicle, prices and Skip" : "trip only: this container has no costs store, so the vehicle, prices and Skip are not seeded"
            print("iter-rig: seeded the \(MontanaSample.tripName) (\(what))")
        }
        fflush(stdout)
    }
}
#endif
