#if os(macOS)
import AppKit
import Testing
@testable import IterShell

/// The coordinator against a plain AppKit window: a search field beside a "map" (a view that, like the map, does not accept first responder) and another
/// text field. The events are the coordinator's own entry points (`mouseDown`, `mouseUp`, `escapePressed`, `settleLaunch`); that the window's monitors
/// reach them is the hosted Mac suite's. The window is far outside every display and never key.
@MainActor
@Suite("Search focus coordinator (Mac)", .serialized, .timeLimit(.minutes(2))) struct SearchFocusCoordinatorTests {
    private final class HiddenWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    /// A view that takes no first responder, as the map does.
    private final class Inert: NSView {
        override var acceptsFirstResponder: Bool { false }
    }

    @MainActor final class Log {
        var text = ""
        var cleared = 0
        var ended = 0
    }

    @MainActor private final class Rig {
        let window: NSWindow
        let field = NSSearchField(frame: NSRect(x: 10, y: 360, width: 180, height: 24))
        let price = NSTextField(frame: NSRect(x: 220, y: 360, width: 120, height: 24))
        let map = Inert(frame: NSRect(x: 200, y: 0, width: 400, height: 340))
        let log = Log()
        let coordinator: SearchFocusCoordinator

        /// `neutral`: nobody has focus. A plain window does not start that way: AppKit gives the first key view, the search field, the focus when the window is ordered in.
        init(neutral: Bool = true) {
            _ = NSApplication.shared
            window = HiddenWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let content = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            content.addSubview(field)
            content.addSubview(price)
            content.addSubview(map)
            window.contentView = content
            window.setFrame(NSRect(x: -30_000, y: -30_000, width: 600, height: 400), display: false)
            window.orderBack(nil)
            let log = log
            coordinator = SearchFocusCoordinator(window: window, actions: .init(
                text: { log.text }, clearText: { log.cleared += 1; log.text = "" }, endSearch: { log.ended += 1 }))
            if neutral { window.makeFirstResponder(nil) }
        }

        deinit { MainActor.assumeIsolated { window.orderOut(nil); window.close() } }

        /// The centre of a view, in window coordinates (the content view is not flipped here).
        func centre(of view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }

        /// A counted number of turns of the main actor, for what the coordinator does "after the click".
        func turns(_ count: Int = 10) async { for _ in 0..<count { await Task.yield() } }
    }

    @Test func theFieldIsFoundAndOnlyItsOwnEditorCountsAsEditing() throws {
        let rig = Rig()
        #expect(rig.coordinator.searchField === rig.field)
        #expect(!rig.coordinator.isEditing)
        rig.window.makeFirstResponder(rig.price)
        #expect(!rig.coordinator.isEditing, "another text field's editor is not the search field")
        #expect(rig.window.makeFirstResponder(rig.field), "the hidden window gives its field an editor")
        #expect(rig.coordinator.isEditing)
        rig.coordinator.endEditing()
        #expect(!rig.coordinator.isEditing)
    }

    // MARK: A click outside

    @Test func aClickOnTheMapEndsEditingOnceTheClickIsOver() async throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        #expect(rig.coordinator.isEditing)
        rig.coordinator.mouseDown(atWindowPoint: rig.centre(of: rig.map))
        #expect(rig.coordinator.isEditing, "not while the click is down: a row that is clicked must still be there to receive it")
        rig.coordinator.mouseUp()
        await rig.turns()
        #expect(!rig.coordinator.isEditing, "the field no longer holds the keyboard")
        #expect(rig.window.firstResponder === rig.window, "the window is its own first responder: no caret, no focus ring")
    }

    @Test func aClickInsideTheFieldKeepsEditingAndIsTheUsersOwnFocus() async throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        rig.coordinator.mouseDown(atWindowPoint: rig.centre(of: rig.field))
        rig.coordinator.mouseUp()
        await rig.turns()
        #expect(rig.coordinator.isEditing)
        #expect(rig.coordinator.userFocusedSearch)
    }

    @Test func aClickOnAnotherTextFieldLeavesThatFieldItsFocus() async throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        rig.coordinator.mouseDown(atWindowPoint: rig.centre(of: rig.price))
        rig.window.makeFirstResponder(rig.price)   // what AppKit does with the click itself
        rig.coordinator.mouseUp()
        await rig.turns()
        #expect(rig.price.currentEditor() != nil && rig.window.firstResponder === rig.price.currentEditor(), "the price field keeps what the click gave it")
        #expect(!rig.coordinator.isEditing)
    }

    @Test func aClickWhileTheFieldIsNotBeingEditedChangesNothing() async throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.price)
        rig.coordinator.mouseDown(atWindowPoint: rig.centre(of: rig.map))
        rig.coordinator.mouseUp()
        await rig.turns()
        #expect(rig.window.firstResponder === rig.price.currentEditor(), "another field's focus is not the search field's to take")
    }

    @Test func aMouseUpWithNoClickDownBeforeItDoesNothing() async throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        rig.coordinator.mouseUp()
        await rig.turns()
        #expect(rig.coordinator.isEditing)
    }

    // MARK: Escape

    @Test func escapeWithTextClearsItAndKeepsEditing() throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        rig.log.text = "mesa"
        #expect(rig.coordinator.escapePressed(), "handled: the event is consumed")
        #expect(rig.log.cleared == 1 && rig.log.ended == 0)
        #expect(rig.coordinator.isEditing, "the field stays in use for the next try")
    }

    @Test func escapeWithNoneEndsEditingAndTheSearch() throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        rig.log.text = ""
        #expect(rig.coordinator.escapePressed())
        #expect(rig.log.ended == 1 && rig.log.cleared == 0)
        #expect(!rig.coordinator.isEditing)
    }

    @Test func aSecondEscapeEndsWhatTheFirstLeft() throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        rig.log.text = "mesa"
        #expect(rig.coordinator.escapePressed() && rig.coordinator.isEditing && rig.log.text.isEmpty)
        #expect(rig.coordinator.escapePressed())
        #expect(!rig.coordinator.isEditing && rig.log.ended == 1)
    }

    @Test func escapeOutsideTheFieldIsNotTheCoordinatorsAndIsLeftAlone() throws {
        let rig = Rig()
        #expect(!rig.coordinator.escapePressed(), "not editing: the event goes on to whoever wants it (a card's Esc closes it)")
        rig.window.makeFirstResponder(rig.price)
        #expect(!rig.coordinator.escapePressed())
        #expect(rig.log.cleared == 0 && rig.log.ended == 0)
    }

    // MARK: Launch and the user's own focus

    @Test func aWindowOpensWithItsFirstFieldFocusedAndTheSettlingTakesItBack() async throws {
        let rig = Rig(neutral: false)
        #expect(rig.coordinator.isEditing, "AppKit's own behaviour, the defect the operator met: the window opens with the search field in use and nobody asked for it")
        rig.coordinator.settleLaunch()
        await rig.turns()
        #expect(!rig.coordinator.isEditing && rig.window.firstResponder === rig.window, "the window opens with no caret and no focus ring in the field")
    }

    @Test func focusAtLaunchThatNobodyAskedForIsTakenBack() async throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)   // what a default focus does later
        rig.coordinator.settleLaunch()
        await rig.turns()
        #expect(!rig.coordinator.isEditing, "the window opens with no caret and no focus ring in the field")
    }

    @Test func focusTheUserAskedForSurvivesTheSettling() async throws {
        let rig = Rig()
        rig.coordinator.focusField()
        #expect(rig.coordinator.isEditing && rig.coordinator.userFocusedSearch, "⌘F and the Search button focus the field")
        rig.coordinator.settleLaunch()
        await rig.turns()
        #expect(rig.coordinator.isEditing)
    }

    @Test func aClickInTheFieldBeforeTheSettlingIsAlsoTheUsers() async throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        rig.coordinator.mouseDown(atWindowPoint: rig.centre(of: rig.field))
        rig.coordinator.settleLaunch()
        await rig.turns()
        #expect(rig.coordinator.isEditing)
    }

    @Test func aFirstClickInTheFieldIsTheUsersOwnEvenWhenItWasNotInUseBefore() async throws {
        let rig = Rig()   // neutral: the field is not in use
        #expect(!rig.coordinator.isEditing)
        rig.coordinator.mouseDown(atWindowPoint: rig.centre(of: rig.field))
        #expect(rig.coordinator.userFocusedSearch, "the click that starts the editing is flagged, so coming back to the window never takes the focus away")
        rig.window.makeFirstResponder(rig.field)   // what AppKit does with the click
        rig.coordinator.mouseUp()
        rig.coordinator.windowBecameKey()
        await rig.turns()
        #expect(rig.coordinator.isEditing)
    }

    @Test func onlyTheFirstTimeTheWindowBecomesKeyIsLaunch() async throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.field)
        rig.coordinator.windowBecameKey()
        await rig.turns()
        #expect(!rig.coordinator.isEditing, "the first time: launch's default focus is taken back")
        rig.window.makeFirstResponder(rig.field)   // the keyboard (Tab) puts it back in the field later
        rig.coordinator.windowBecameKey()
        await rig.turns()
        #expect(rig.coordinator.isEditing, "a later return to the window leaves the field as it is")
    }

    @Test func endingEditingWhenNothingIsBeingEditedIsHarmless() throws {
        let rig = Rig()
        rig.window.makeFirstResponder(rig.price)
        rig.coordinator.endEditing()
        #expect(rig.window.firstResponder === rig.price.currentEditor(), "only the search field's editing is ended")
    }
}
#endif
