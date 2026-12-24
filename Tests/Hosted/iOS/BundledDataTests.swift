import Foundation
import Testing
import IterModel
import IterFeatures

/// The trip-cost data the app ships with, found and read inside the built app's own process (BUILD-PLAN wave 2R, E2; R11-8). The EPA
/// catalogue (`Resources/EPA`) and the Census state outlines (`Resources/Regions`) live in the package's resource bundle,
/// `Iter_IterCosts.bundle`, which has to sit inside `Iter.app` (on iOS beside the executable) or the app has neither. A package
/// test reads the copy beside the package build, so it cannot say; a hosted test runs the app's own code.
///
/// What this does not prove: the EPA catalogue is not read inside the app's process by any test. It is present in the app's bundle (the
/// second test), and its reader is tested at package level only (`IterCostsTests`) until IterFeatures has a caller of `EPACatalog`.
@Suite struct BundledDataTests {
    /// The app: the bundle holding the code of the app's own modules. The iOS hosted bundle is run by `simctl spawn ... xctest` with the
    /// app's code loaded from `Iter.app` (scripts/test-ios.sh), so `Bundle.main` here is the test runner's, not the app's; the module that
    /// reads the data (IterCosts) is linked into the same image as `AppContainer`, and finds its resource bundle from it.
    static var app: Bundle { Bundle(for: AppContainer.self) }
    /// The app's own resource tree (on iOS the app's top level).
    static var appResources: URL { app.resourceURL ?? app.bundleURL }

    /// A leg's regional price comes from the state its start lies in, and the cost model finds that state in `StateOutlines`' table, which
    /// is found through the module's own bundle accessor: the `Iter_IterCosts.bundle` that the second test finds in the app. Read through
    /// public API only (the hosted target cannot import IterCosts, and `@testable import IterFeatures` does not resolve on the Mac). The
    /// Montana sample's five legs leave from Montana (four) and Idaho, all in EIA's Rocky Mountain region, whose seeded average prices them; a
    /// leg that leaves from Spokane is in Washington, which that average does not cover, so it has no price. A table that was not found
    /// leaves every leg without a price, and a constant answer cannot give both.
    @MainActor @Test func theStateOutlinesAreReadInsideTheApp() throws {
        let montana = CostsPreviewData.montana()
        let now = montana.now
        let container = try AppContainer.test(now: { now })   // the sample's clock, so the seeded week is this week
        func fuelLines(_ basis: TripCostBasis) -> [String?] {
            let store = InMemoryCostsStore(now: { now }, seed: montana.seed)
            let model = container.makeTripCostsModel(tripID: montana.trip.id, store: store, regional: .seeded([montana.seededAverage]),
                                                     timeZone: TimeZone(identifier: "America/Denver")!, locale: Locale(identifier: "en_US"),
                                                     undoManager: nil)   // the test writes nothing, so it has no window and no undo
            model?.update(basis)
            return model?.driveFuel.map(\.fuelLine) ?? []
        }

        let sample = fuelLines(montana.basis)
        #expect(sample.count == 5)
        #expect(sample.allSatisfy { $0?.hasSuffix(" at $3.098") == true }, "Montana and Idaho legs take the Rocky Mountain average: \(sample)")

        var fromSpokane = montana.basis
        fromSpokane.legStarts[4] = Coordinate(latitude: 47.65878, longitude: -117.42605)
        let moved = fuelLines(fromSpokane)
        #expect(Array(moved.prefix(4)) == Array(sample.prefix(4)))
        #expect((moved.last ?? nil)?.hasSuffix(" no price") == true, "a leg that leaves Washington takes no Rocky Mountain price: \(moved)")

        // The copy the module opened is the app's. (A test bundle may hold a copy of its own, which the module's accessor never looks at: it
        // tries `Bundle.main.resourceURL`, then the folder of the bundle holding its own code, which is the app's; with no copy in either
        // it stops, and does not fall back to the test bundle's.)
        let appCopy = Self.appResources.appending(path: "Iter_IterCosts.bundle", directoryHint: .isDirectory).resolvingSymlinksInPath().path
        let opened = Bundle.allBundles.map { $0.bundleURL.resolvingSymlinksInPath().path }.filter { $0.hasSuffix("/Iter_IterCosts.bundle") }
        #expect(!opened.isEmpty, "the module's bundle has been opened by now")
        #expect(opened.allSatisfy { $0 == appCopy }, "only the app's copy is open: \(opened)")
    }

    /// The app's own resource tree holds the bundle with the EPA catalogue and the state outlines, each file not empty; byte counts
    /// are not pinned: the data is refreshed.
    @Test func theResourceBundleIsInsideTheApp() throws {
        let app = Self.app.bundleURL.standardizedFileURL.path
        #expect(app.hasSuffix(".app"), "the code under test comes from Iter.app, not from the test runner or the test bundle: \(app)")
        let bundleURL = Self.appResources.appending(path: "Iter_IterCosts.bundle", directoryHint: .isDirectory)
        #expect(bundleURL.standardizedFileURL.path.hasPrefix(app + "/"), "\(bundleURL.path) is inside \(app)")
        // Its files sit in its own resource folder: `Contents/Resources` in a macOS bundle, the top level in an iOS one.
        let deep = bundleURL.appending(path: "Contents/Resources", directoryHint: .isDirectory)
        let root = FileManager.default.fileExists(atPath: deep.path) ? deep : bundleURL

        func files(in folder: String) throws -> [URL] {
            try FileManager.default.contentsOfDirectory(at: root.appending(path: folder, directoryHint: .isDirectory),
                                                        includingPropertiesForKeys: [.fileSizeKey])
        }
        func size(_ url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }

        let regions = try files(in: "Regions")
        #expect(regions.contains { $0.lastPathComponent == "state-outlines.bin" }, "the state outlines table")
        #expect(regions.allSatisfy { size($0) > 0 }, "no Regions file is empty")

        let epa = try files(in: "EPA")
        let yearsFile = try #require(epa.first { $0.lastPathComponent == "years.json" }, "the catalogue's list of years")
        #expect(epa.allSatisfy { size($0) > 0 }, "no EPA file is empty")
        let years = try JSONDecoder().decode([Int].self, from: Data(contentsOf: yearsFile))
        #expect(!years.isEmpty)
        for year in years {
            #expect(epa.contains { $0.lastPathComponent == "\(year).json.lzfse" }, "the catalogue's file for \(year)")
        }
    }
}
