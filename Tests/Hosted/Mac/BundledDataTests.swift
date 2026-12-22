import Foundation
import Testing
import IterModel
import IterFeatures

/// The trip-cost data the app ships with, found and read inside the built app's own process (BUILD-PLAN wave 2R, E2; R11-8). The EPA
/// catalogue (`Resources/EPA`) and the Census state outlines (`Resources/Regions`) live in the package's resource bundle,
/// `Iter_IterCosts.bundle`, which has to sit inside `Iter.app` (on the Mac in `Contents/Resources`) or the app has neither. A package
/// test reads the copy beside the package build, so it cannot say; a hosted test's `Bundle.main` is the app.
///
/// What this does not prove: the EPA catalogue is not read inside the app's process by any test. It is present in the app's bundle (the
/// second test), and its reader is tested at package level only (`IterCostsTests`) until IterFeatures has a caller of `EPACatalog`.
@Suite struct BundledDataTests {
    /// `Bundle.main`'s own resource tree: the app, never the test bundle.
    static var appResources: URL { Bundle.main.resourceURL ?? Bundle.main.bundleURL }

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

        // The copy the module opened is the app's. (The test bundle holds a copy of its own too, which the module's accessor never looks at:
        // it tries `Bundle.main.resourceURL` first, and a missing app copy would stop the app, not fall back to that one.)
        let appCopy = Self.appResources.appending(path: "Iter_IterCosts.bundle", directoryHint: .isDirectory).resolvingSymlinksInPath().path
        let opened = Bundle.allBundles.map { $0.bundleURL.resolvingSymlinksInPath().path }.filter { $0.hasSuffix("/Iter_IterCosts.bundle") }
        #expect(!opened.isEmpty, "the module's bundle has been opened by now")
        #expect(opened.allSatisfy { $0 == appCopy }, "only the app's copy is open: \(opened)")
    }

    /// The app's own resource tree holds the bundle with the EPA catalogue and the state outlines, each file not empty; byte counts
    /// are not pinned: the data is refreshed.
    @Test func theResourceBundleIsInsideTheApp() throws {
        let app = Bundle.main.bundleURL.standardizedFileURL.path
        #expect(app.hasSuffix(".app"), "Bundle.main is the app the tests are hosted in, not the test bundle: \(app)")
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
