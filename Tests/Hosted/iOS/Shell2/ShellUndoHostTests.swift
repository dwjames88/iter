import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterModel
import IterScreens
import IterShell
@testable import Iter

/// Undo in the new iPhone and iPad shells, from the window's manager to a finger (DESIGN section 8, Edit; the real-tap rig's flows 5, 5b, 5c: after Move to Day or Remove from Trip nothing
/// undid the edit, no shake brought an alert, and no control a finger could reach said Undo). A hosted iOS test runs in the xctest process with no keyboard and no shake: what is read here is
/// the manager the window's responder chain finds, the first responder and its key commands, and the toast. Shake and ⌘Z themselves are the rig's.
@MainActor
@Suite("Undo in the new shells (iPhone and iPad)", .serialized, .timeLimit(.minutes(3))) struct ShellUndoHostTests {
    // MARK: Rigs

    private static func container() throws -> AppContainer {
        try AppContainer.live(options: LaunchOptions(arguments: Shell2Harness<SheetPanel>.sample), bundleID: "com.dwjames.iter.render", environment: [:])
    }

    /// Polls the main actor until `condition` holds; the limit is a bound, not a pace.
    private static func settle(_ window: UIWindow? = nil, _ seconds: Double = 30, _ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end, !condition() {
            window?.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// The trip's stops by day, as the timeline shows them.
    private static func stopsByDay(_ build: BuildModel) -> [Int: [UUID]] {
        var out: [Int: [UUID]] = [:]
        for row in build.rows { if case .stop(let stop) = row.kind { out[row.day, default: []].append(stop.id) } }
        return out
    }

    /// Canyon Country on its own models over the container's library (the library is the one the shell's models hold), opened and with its rows.
    private struct Rig {
        let container: AppContainer
        let models: PanelModels
        let build: BuildModel
        let tripID: UUID
        let day: Int
        let toDay: Int
        let stop: UUID
    }

    private static func rig() async throws -> Rig {
        let container = try container()
        let models = PanelModels(container: container, navigator: AppNavigator(), locale: container.options.clockLocale)
        let trip = try #require(models.library.trips.first { $0.name == SampleLibrary.tripName })
        let build = models.buildModel(for: trip.id)
        build.open()
        #expect(await settle { stopsByDay(build).values.contains { $0.count >= 2 } && build.dayItems.count >= 2 }, "the trip's rows: \(stopsByDay(build).mapValues(\.count))")
        let byDay = stopsByDay(build)
        let day = try #require(byDay.keys.sorted().first { (byDay[$0]?.count ?? 0) >= 2 })
        let toDay = try #require(build.dayItems.map(\.index).first { $0 != day })
        return Rig(container: container, models: models, build: build, tripID: trip.id, day: day, toDay: toDay, stop: try #require(byDay[day]?.first))
    }

    /// What `TripEditActions` does for Move to Day: the library's move in a group of its own that carries the menu's word.
    private static func moveToDay(_ rig: Rig, on manager: UndoManager) {
        manager.beginUndoGrouping()
        rig.build.moveStop(rig.stop, toDay: rig.toDay, index: nil)
        manager.setActionName("Move to Day")
        manager.endUndoGrouping()
    }

    // MARK: 1. Is the library's manager the one in the window's responder chain?

    /// The new root hands the library the window's manager: the one `UIWindow.undoManager` and the hosting controller answer with, which UIKit's shake and keyboard undo find. An edit made through the
    /// library registers on it, and the window's manager takes it back.
    @Test func aMoveMadeInTheNewShellIsOnTheWindowsOwnManagerAndItsUndoPutsTheStopBack() async throws {
        let rig = try await Self.rig()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let host = UIHostingController(rootView: Shell2Root(old: IOSShell(container: rig.container)))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }

        let library = rig.container.library   // the store: the manager is its own
        #expect(await Self.settle(window) { window.undoManager != nil && library.undoManager === window.undoManager }, "the library's manager is the window's: library \(String(describing: library.undoManager)), window \(String(describing: window.undoManager))")
        let manager = try #require(window.undoManager)
        #expect(manager === host.undoManager, "the hosting controller's chain ends at the same manager")
        #expect(!manager.canUndo)

        let before = Self.stopsByDay(rig.build)
        Self.moveToDay(rig, on: manager)
        #expect(manager.canUndo && manager.undoActionName == "Move to Day", "the edit is a step on the window's manager: \(manager.undoActionName)")
        #expect(await Self.settle(window) { Self.stopsByDay(rig.build) != before }, "the stop moved")
        manager.undo()
        #expect(await Self.settle(window) { Self.stopsByDay(rig.build) == before }, "undoing from the window's manager puts the stop back: \(Self.stopsByDay(rig.build).mapValues(\.count)) against \(before.mapValues(\.count))")
        #expect(manager.canRedo)
    }

    // MARK: 2. The responder shake and ⌘Z find

    private final class Held: @unchecked Sendable { var undo: ShellUndo? }

    private static func panel(_ held: Held) throws -> Shell2Harness<AnyView> {
        try Shell2Harness(CGSize(width: 402, height: 874), switches: ["-IterPanel", "home"]) { shell in
            let undo = ShellUndo(library: shell.models.library)
            held.undo = undo
            return AnyView(SheetPanel(shell: shell).environment(\.shellUndo, undo))
        }
    }

    /// The panel has one invisible responder, in the key window it is first responder, its undo manager is the library's, and its key commands are ⌘Z and ⇧⌘Z, which undo and redo the library's last step.
    @Test func thePanelHasAFirstResponderCarryingTheLibrarysManagerAndTheTwoKeyCommands() async throws {
        let held = Held()
        let h = try Self.panel(held)
        h.window.makeKeyAndVisible()   // the xctest process's own offscreen window: UIKit gives a first responder only in the key window
        #expect(await h.wait { h.descendants(UndoRouteView.self).count == 1 }, "one route in the panel: \(h.descendants(UndoRouteView.self).count)")
        let route = try #require(h.descendants(UndoRouteView.self).first)
        #expect(await h.wait { route.isFirstResponder }, "the route holds the focus, so the shake and the keyboard find its manager")
        let library = h.shell.models.library
        #expect(route.undoManager === library.undoManager && library.undoManager != nil)

        let commands = route.keyCommands ?? []
        #expect(commands.map(\.input) == ["z", "z"] && commands.map(\.modifierFlags) == [.command, [.command, .shift]], "⌘Z and ⇧⌘Z: \(commands.map { "\(String(describing: $0.input)) \($0.modifierFlags)" })")

        let trip = try #require(library.trips.first)
        let store = h.shell.models.container.library   // read at once: the library model follows a change a turn later
        #expect(!route.canPerformAction(#selector(UndoRouteView.undoStep), withSender: nil), "nothing to undo yet")
        library.renameTrip(trip.id, to: "Renamed by a hardware keyboard")
        #expect(route.canPerformAction(#selector(UndoRouteView.undoStep), withSender: nil), "an edit can be undone")
        route.undoStep()   // what ⌘Z runs
        #expect(store.trips.trip(id: trip.id)?.name == trip.name, "⌘Z takes the rename back")
        #expect(route.canPerformAction(#selector(UndoRouteView.redoStep), withSender: nil))
        route.redoStep()   // ⇧⌘Z
        #expect(store.trips.trip(id: trip.id)?.name == "Renamed by a hardware keyboard", "⇧⌘Z puts it back")
    }

    /// A text input keeps its own focus and its own undo: the route never takes the focus from a field that holds it, and takes it back when the field lets go.
    @Test func theRouteNeverTakesTheFocusFromAFieldAndTakesItBackWhenTheFieldLetsGo() async throws {
        let held = Held()
        let h = try Self.panel(held)
        h.window.makeKeyAndVisible()
        #expect(await h.wait { h.descendants(UndoRouteView.self).count == 1 })
        let route = try #require(h.descendants(UndoRouteView.self).first)
        #expect(await h.wait { route.isFirstResponder })

        let field = UITextField(frame: CGRect(x: 0, y: 0, width: 100, height: 30))
        h.window.rootViewController?.view.addSubview(field)
        #expect(field.becomeFirstResponder(), "the field takes the focus")
        #expect(!route.isFirstResponder && field.isFirstResponder)
        #expect(!route.claim() && field.isFirstResponder, "asked again while the field is being edited, the route leaves it alone")
        #expect(held.undo != nil)

        field.resignFirstResponder()
        NotificationCenter.default.post(name: UITextField.textDidEndEditingNotification, object: field)   // what UIKit posts when editing ends (no keyboard here)
        #expect(await h.wait { route.isFirstResponder }, "the field let go, and the route has the focus again")
    }

    /// The pad's window carries the route (and the toast over it). The phone's panel is a presented sheet, which a hosted window does not lay out, so its route is read in the panel hosted on its
    /// own (above); `SheetPanel` is what the sheet holds.
    @Test func thePadWindowCarriesOneRoute() async throws {
        let held = Held()
        let pad = try Shell2Harness(CGSize(width: 1180, height: 820), switches: ["-IterPanel", "home"], regularWidth: true) { shell in
            let undo = ShellUndo(library: shell.models.library)
            held.undo = undo
            return AnyView(PadShell2(shell: shell).environment(\.shellUndo, undo))
        }
        pad.window.makeKeyAndVisible()
        #expect(await pad.wait(15) { pad.descendants(UndoRouteView.self).count == 1 }, "the pad's window carries one route: \(pad.descendants(UndoRouteView.self).count)")
        let route = try #require(pad.descendants(UndoRouteView.self).first)
        #expect(await pad.wait(15) { route.isFirstResponder }, "and it holds the focus")
    }

    // MARK: 3. A finger: the old shell's toast after an undoable edit

    /// After an undoable edit the toast offers Undo, named by the step ("Move to Day"), with the old toast's own timing; its Undo puts the stop back and closes it; undoing from elsewhere
    /// (a shake, ⌘Z) and redoing put up no toast of their own.
    @Test func aMoveShowsTheToastItsUndoPutsTheStopBackAndAnUndoFromElsewhereShowsNone() async throws {
        let rig = try await Self.rig()
        let manager = UndoManager()   // as the window's is: grouped by the run loop's events
        rig.models.library.undoManager = manager
        let undo = ShellUndo(library: rig.models.library)
        #expect(rig.models.library.undoManager === manager, "the toast leaves a manager that is there")
        let before = Self.stopsByDay(rig.build)
        Self.moveToDay(rig, on: manager)
        #expect(await Self.settle { undo.toast.current != nil }, "the toast is up after the edit")
        #expect(undo.toast.current?.message == "Move to Day")
        #expect(await Self.settle { Self.stopsByDay(rig.build) != before })

        undo.toast.undo()   // the toast's Undo button
        #expect(undo.toast.current == nil, "Undo closes the toast")
        #expect(await Self.settle { Self.stopsByDay(rig.build) == before }, "and puts the stop back: \(Self.stopsByDay(rig.build).mapValues(\.count)) against \(before.mapValues(\.count))")

        manager.redo()   // ⇧⌘Z, or Redo in a shake's alert
        for _ in 0..<20 { await Task.yield() }
        #expect(undo.toast.current == nil, "a redo is not an edit")
        manager.undo()
        for _ in 0..<20 { await Task.yield() }
        #expect(undo.toast.current == nil, "an undo from elsewhere is not an edit")
    }

    /// With no window manager yet the toast gives the library one of its own (the old toast's rule, kept), so an edit is never lost for want of a manager.
    @Test func theToastIsTheOldShellsOwn() async throws {
        let library = PanelModels(container: try Self.container(), navigator: AppNavigator(), locale: .init(identifier: "en_US")).library
        let undo = ShellUndo(library: library)
        #expect(library.undoManager != nil, "with no window manager yet, the toast gives the library one of its own, so an edit is never lost for want of a manager")
        library.renameTrip(try #require(library.trips.first).id, to: "Renamed")
        #expect(await Self.settle { undo.toast.current != nil }, "an edit made before any window manager arrived still shows the toast")
        #expect(undo.toast.current?.message.isEmpty == false)
    }
}
