import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterShell
@testable import Iter

/// Undo and Redo of library edits in the new iPhone shell (DESIGN section 8, Edit; 2.5 acceptance 6): the root hands the library the window's undo
/// manager when it appears, so a library edit registers on it and Undo takes it back and Redo puts it back. (A hosted iOS test runs in the xctest
/// process with the app's code loaded; shake to undo itself is a hand-check, not run.)
@MainActor
@Suite("Undo in the new shell (iPhone)", .serialized, .timeLimit(.minutes(3))) struct Shell2UndoHostTests {
    @Test func theRootGivesTheLibraryTheWindowsManagerAndAnEditCanBeUndoneAndRedone() async throws {
        let container = try AppContainer.live(options: LaunchOptions(arguments: Shell2Harness<SheetPanel>.sample), bundleID: "com.dwjames.iter.render", environment: [:])
        let old = IOSShell(container: container)
        let host = UIHostingController(rootView: Shell2Root(old: old))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }

        var arrived = false
        for _ in 0..<1_500 where !arrived {
            window.layoutIfNeeded()
            arrived = container.library.undoManager != nil
            if !arrived { try? await Task.sleep(for: .milliseconds(10)) }
        }
        #expect(arrived, "the root handed the library its window's undo manager")
        let manager = try #require(container.library.undoManager)
        let library = old.library
        let trip = try #require(library.trips.first)
        #expect(!manager.canUndo)
        library.renameTrip(trip.id, to: "Renamed on the phone")
        #expect(manager.canUndo, "the edit registered an undo step")
        manager.undo()
        #expect(container.library.trips.trip(id: trip.id)?.name == trip.name, "Undo takes it back")
        #expect(manager.canRedo)
        manager.redo()
        #expect(container.library.trips.trip(id: trip.id)?.name == "Renamed on the phone", "Redo puts it back")
    }
}
