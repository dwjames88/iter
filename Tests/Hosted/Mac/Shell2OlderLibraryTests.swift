import AppKit
import MapKit
import Observation
import SwiftUI
import Testing
import IterFeatures
import IterShell
import IterStore
@testable import Iter

/// "Updating Your Library" on the Mac (DESIGN 2.11, R19-12) through the app's own launch: a COPY of the committed version 5 fixture, in a scratch
/// folder under the temporary directory, opened by `MacLaunch.begin` with no test opener, so the line that hands the gate's signal to
/// `AppContainer.openLive` is the one tested. The window goes from its ground to Updating (never through Opening: the 0.5 s is held and never
/// passes) and then to the library, whose saved costs store is the library's own. The real store is never named.
/// Runs in the render copy only, while the screen is locked (RULES-W1 D).
@MainActor
@Suite("Updating Your Library (Mac)", .serialized, .timeLimit(.minutes(3))) struct Shell2OlderLibraryTests {
    typealias Release = Shell2LaunchTests.Release
    typealias LaunchWindow = Shell2LaunchTests.LaunchWindow

    /// Every phase the gate shows, in order, read after each change.
    @MainActor final class Phases {
        private let gate: LaunchGate<AppShell>
        private(set) var seen: [LaunchGate<AppShell>.Kind]
        init(_ gate: LaunchGate<AppShell>) {
            self.gate = gate
            seen = [gate.kind]
            watch()
        }
        private func watch() {
            withObservationTracking { _ = gate.kind } onChange: { [weak self] in
                Task { @MainActor in
                    guard let self else { return }
                    if self.seen.last != self.gate.kind { self.seen.append(self.gate.kind) }
                    self.watch()
                }
            }
        }
    }

    /// The committed version 5 fixture's files, read from the source tree this test file is in (the hosted bundle carries no fixtures).
    static var fixtureFolder: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Packages/Iter/Tests/IterStoreTests/Fixtures/stores/v5", directoryHint: .isDirectory)
    }

    /// A copy of the fixture in a fresh folder: `<folder>/Library/Iter.store` (+ -wal, -shm). Returns the folder and the store's path.
    static func scratchLibrary() throws -> (folder: URL, store: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "iter-mac-updating-\(UUID().uuidString)", directoryHint: .isDirectory)
        let library = folder.appending(path: "Library", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            let from = fixtureFolder.appending(path: "Iter.store" + suffix)
            guard FileManager.default.fileExists(atPath: from.path) else { continue }
            try FileManager.default.copyItem(at: from, to: library.appending(path: "Iter.store" + suffix))
        }
        return (folder, library.appending(path: "Iter.store"))
    }

    static func options(store: URL) -> LaunchOptions {
        LaunchOptions(arguments: ["Iter", "-IterStorePath", store.path, "-IterSampleDataEnabled", "YES"])
    }

    @Test func aVersion5LibraryShowsUpdatingWithNoWaitAndThenHomeThroughMacLaunchBegin() async throws {
        try Snapshot.requireRenderHost()
        let (folder, store) = try Self.scratchLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        try #require(FileManager.default.fileExists(atPath: store.path), "the committed version 5 fixture is in the source tree")
        let gate = LaunchGate<AppShell>()
        let delay = Release()   // the 0.5 s: held, so Opening can never show
        let phases = Phases(gate)
        MacLaunch.begin(gate, after: { await delay.wait() }, options: Self.options(store: store), bundleID: Snapshot.renderBundleID, environment: [:])
        let window = LaunchWindow(gate)
        await gate.settled()
        #expect(gate.kind == .ready)
        #expect(await window.turns { !window.maps.isEmpty && !window.splits.isEmpty }, "Home: the map and the library")
        #expect(phases.seen == [.starting, .updating, .ready], "the ground, Updating with no wait, then the library: \(phases.seen)")
        let container = try #require(gate.ready?.container)
        #expect(container.costsStore is LibraryCostsStore, "his library has the saved costs store")
        #expect(container.library.trips.all().count == 5, "the fixture's five trips are there")
        #expect(try StoreSchemaDetector.detectOnCopy(storeURL: store, scratchDirectory: folder) == .v6, "and it was upgraded")
        delay.open()
    }

    /// The window while the upgrade is under way: one spinner on the page, no map and no library behind it. The open is held after the
    /// opener's signal, so the window can be read in the Updating phase; the signal is the app's own (`gate.olderLibrarySignal`).
    @Test func theWindowHoldsOnlyTheUpdatingPageWhileTheUpgradeRuns() async throws {
        try Snapshot.requireRenderHost()
        let (folder, store) = try Self.scratchLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = LaunchGate<AppShell>()
        let delay = Release(), hold = Release()
        let options = Self.options(store: store)
        MacLaunch.begin(gate, after: { await delay.wait() }, openContainer: {
            let container = try await AppContainer.openLive(options: options, bundleID: Snapshot.renderBundleID, environment: [:],
                                                            whenOlderLibrary: gate.olderLibrarySignal)
            await hold.wait()   // the upgrade is done; the page stays until the test lets it go
            return container
        })
        let window = LaunchWindow(gate)
        #expect(await window.turns { gate.kind == .updating })
        #expect(await window.turns { window.spinners.count == 1 }, "the Updating page shows one spinner")
        #expect(window.spinners.first?.isIndeterminate == true, "indeterminate, no percentage")
        #expect(window.maps.isEmpty && window.splits.isEmpty, "no map and no library view behind the page")
        #expect(gate.ready == nil)
        hold.open()
        await gate.settled()
        #expect(gate.kind == .ready)
        #expect(await window.turns { window.spinners.isEmpty && !window.maps.isEmpty }, "the page is gone and the library is there")
        delay.open()
    }
}
