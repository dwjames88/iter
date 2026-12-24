import AppKit
import MapKit
import SwiftUI
import Testing
import IterFeatures
import IterShell
@testable import Iter

/// The sidebar search field's keyboard focus in the real new-shell window (the operator, 24 Dec: "the search bar cannot be unselected"; the reference is
/// Apple's Maps on the Mac). The window is the harness's: far outside every display and never key, so nothing is shown and no focus is taken from anyone;
/// AppKit still gives the field an editor when it is made first responder, which is what "being edited" is here. Events go through `NSApp.sendEvent`, the
/// path the window's monitors see. What cannot be read headless, the caret and the focus ring, are hand-checks.
@MainActor
@Suite("Search focus (Mac)", .serialized, .timeLimit(.minutes(5))) struct Shell2SearchFocusTests {
    /// The window's search field: the first NSSearchField anywhere under the window frame (the field may sit in the sidebar or the toolbar).
    static func field(_ h: Window2Harness) -> NSSearchField? {
        var queue: [NSView] = [h.window.contentView?.superview ?? h.host]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let field = view as? NSSearchField { return field }
            queue.append(contentsOf: view.subviews)
        }
        return nil
    }

    static func isEditing(_ h: Window2Harness) -> Bool {
        guard let field = field(h), let editor = field.currentEditor() else { return false }
        return h.window.firstResponder === editor
    }

    static func map(_ h: Window2Harness) -> MKMapView? { h.views.compactMap { $0 as? MKMapView }.first }

    /// A counted number of turns of the main actor.
    static func turns(_ count: Int = 40) async { for _ in 0..<count { await Task.yield() } }

    /// A left click at a point of the content view (points from the top-left), through the application's event path.
    static func click(_ h: Window2Harness, at point: CGPoint) async {
        let location = h.host.convert(point, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: h.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
            else { Issue.record("could not make a mouse event"); return }
            NSApp.sendEvent(event)
        }
        await turns()
    }

    static func escape(_ h: Window2Harness) async {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: h.window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                           isARepeat: false, keyCode: 53) else { Issue.record("could not make a key event"); return }
        NSApp.sendEvent(event)
        await turns()
    }

    /// The window laid out, its sidebar there and its field found, the coordinator started.
    static func ready(_ h: Window2Harness) async throws -> NSSearchField {
        #expect(await h.wait { h.sidebarWidth > 0 }, "the window laid out")
        #expect(await h.wait { field(h) != nil }, "the sidebar's search field exists")
        await turns()
        return try #require(field(h))
    }

    static func centreOfMap(_ h: Window2Harness) throws -> CGPoint {
        let map = try #require(Self.map(h))
        let frame = h.frame(of: map)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    // MARK: What is there at launch

    @Test func atLaunchTheFieldHoldsNoFocusAndTheFactsAreRecorded() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "trip", "-IterTripDay", "2"])
        let field = try await Self.ready(h)
        let map = try #require(Self.map(h))
        var chain: [String] = []
        var view: NSView? = field
        while let current = view { chain.append(String(describing: type(of: current))); view = current.superview }
        print("probe[searchfocus] field frame \(h.frame(of: field)) ancestors \(chain.prefix(8))")
        print("probe[searchfocus] first responder at launch: \(String(describing: h.window.firstResponder.map { type(of: $0) })), map acceptsFirstResponder \(map.acceptsFirstResponder)")
        #expect(!Self.isEditing(h), "at launch (and with a trip open) the field has no caret and no focus ring")
    }

    @Test func theEventPathReachesTheWindowAClickInTheFieldTakesFocus() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        let frame = h.frame(of: field)
        await Self.click(h, at: CGPoint(x: frame.midX, y: frame.midY))
        print("probe[searchfocus] after a click in the field: editing \(Self.isEditing(h)), first responder \(String(describing: h.window.firstResponder.map { type(of: $0) }))")
        #expect(Self.isEditing(h), "control: a click in the field is the user's own focus, and the synthetic click is delivered")
    }

    // MARK: Leaving the field

    @Test func aClickOnTheMapEndsEditing() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        h.window.makeFirstResponder(field)
        await Self.turns()
        #expect(Self.isEditing(h), "the field is in use")
        await Self.click(h, at: try Self.centreOfMap(h))
        #expect(!Self.isEditing(h), "a click on the map ends editing, as in Apple's Maps")
    }

    @Test func aClickOnTheTripInspectorEndsEditingToo() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "trip"])
        let field = try await Self.ready(h)
        #expect(await h.wait { h.inspectorWidth > 0 })
        h.window.makeFirstResponder(field)
        await Self.turns()
        let inspectorLeft = h.host.bounds.width - h.inspectorWidth
        await Self.click(h, at: CGPoint(x: inspectorLeft + 8, y: h.host.bounds.height - 8))
        #expect(!Self.isEditing(h), "a click outside the field and its results, in the inspector's blank corner")
    }

    @Test func aClickBackInTheFieldAfterLeavingItFocusesItAgain() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        h.window.makeFirstResponder(field)
        await Self.click(h, at: try Self.centreOfMap(h))
        #expect(!Self.isEditing(h))
        let frame = h.frame(of: field)
        await Self.click(h, at: CGPoint(x: frame.midX, y: frame.midY))
        #expect(Self.isEditing(h), "a click in the field focuses it")
    }

    // MARK: Escape

    @Test func escapeWithTextClearsTheTextAndTheFieldStaysInUse() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        h.window.makeFirstResponder(field)
        await Self.turns()
        h.shell.models.find.text = "mesa"
        await Self.turns()
        await Self.escape(h)
        #expect(h.shell.models.find.text.isEmpty, "Escape with text clears it")
        #expect(Self.isEditing(h), "and the field stays in use for the next try")
    }

    @Test func escapeWithNoneEndsEditingAndClosesTheResults() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        h.window.makeFirstResponder(field)
        #expect(await h.wait { h.navigator.isSearching }, "focusing the field brings Suggestions up")
        #expect(h.shell.models.find.text.isEmpty)
        await Self.escape(h)
        #expect(!Self.isEditing(h), "Escape with none ends editing")
        #expect(!h.navigator.isSearching, "and closes the list: Home is back")
    }

    @Test func aSecondEscapeEndsWhatTheFirstLeft() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        h.window.makeFirstResponder(field)
        #expect(await h.wait { h.navigator.isSearching })
        h.shell.models.find.text = "mesa"
        await Self.turns()
        await Self.escape(h)
        #expect(Self.isEditing(h) && h.shell.models.find.text.isEmpty, "the first Escape cleared the text")
        await Self.escape(h)
        #expect(!Self.isEditing(h) && !h.navigator.isSearching, "the second ended the editing and closed the list")
    }

    // MARK: A result chosen, a trip opened

    @Test func choosingAResultEndsEditing() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        h.window.makeFirstResponder(field)
        #expect(await h.wait { h.navigator.isSearching })
        let place = try #require(h.shell.models.library.homePlaces.first).id
        h.navigator.showPlace(place)
        #expect(await h.wait { !Self.isEditing(h) }, "a card opened from the results takes the keyboard")
    }

    @Test func openingATripEndsEditing() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        h.window.makeFirstResponder(field)
        #expect(await h.wait { h.navigator.isSearching })
        let trip = try #require(h.shell.models.library.trips.first).id
        h.navigator.showTrip(trip)
        #expect(await h.wait { !Self.isEditing(h) }, "a trip that opens takes the keyboard")
    }

    // MARK: Focus the user asked for, and focus nobody asked for

    @Test func searchFromTheMenuBarFocusesTheField() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        _ = try await Self.ready(h)
        Shell2Commands.search(on: h.shell)
        #expect(await h.wait { Self.isEditing(h) }, "⌘F focuses the sidebar field")
    }

    @Test func focusNobodyAskedForIsTakenBackWhenTheWindowBecomesKey() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        h.window.makeFirstResponder(field)   // what the first key view or a default focus does
        await Self.turns()
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: h.window)
        await Self.turns()
        #expect(!Self.isEditing(h), "the window opens with no focus in the field")
        #expect(!h.navigator.isSearching, "and no Suggestions list left over from it")
    }

    @Test func focusTheUserGaveSurvivesTheWindowBecomingKey() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        let field = try await Self.ready(h)
        let frame = h.frame(of: field)
        await Self.click(h, at: CGPoint(x: frame.midX, y: frame.midY))
        #expect(Self.isEditing(h))
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: h.window)
        await Self.turns()
        #expect(Self.isEditing(h), "he put it there")
    }
}
