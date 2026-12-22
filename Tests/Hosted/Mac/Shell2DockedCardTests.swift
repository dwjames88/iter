import AppKit
import MapKit
import SwiftUI
import Testing
import IterFeatures
import IterShell
@testable import Iter

/// The docked place card (the shell pass's N1): in a 761 × 600 window the free map is under 620 pt and the card docks as the sidebar stack's
/// top level; it was seen drawn empty. An offscreen window builds no accessibility tree and SwiftUI draws text itself, so the facts a test can read
/// are AppKit's: the scroll views of the sidebar column, how tall each one is on screen and how tall what it scrolls is. A scroll view with a
/// content and no height of its own is a card with nothing shown. The probe prints the sidebar column's AppKit tree for the docked card, for a
/// card that docks after the window was wide, for one pushed after launch, and for Home (read the log); the tests pin the one fact that
/// separates drawn from empty.
///
/// What is established (the probe's log, build/logs/probe2.txt and probe3.txt in the J1 worktree): with a card docked, in either way of getting
/// there, the card's `PlatformContainer` is 300 x 0 at y = 652 (the column's bottom edge), its `HostingScrollView` 300 x 0 over a 1140 pt document, the
/// bar's two buttons sit at y = 622 where a zero-height box centred on 652 would put them, and nothing is animating (`animationKeys` empty, the
/// presented frame equal to the model's), eight seconds on. Home, the floating card and a wide window's Home are full height. What is NOT
/// established: whether a window on a display is in that state. A control push (See All over Home at 1440 x 900) realised no second scroll view in
/// the same harness at all, so a level pushed into the sidebar stack of a hidden window is not trustworthy here; a stack rebuilt when the card docks
/// (`.id(docksCard)` on the NavigationStack) changed nothing and was not kept. The picture that would settle it, `scripts/shot-mac.sh` at 761 x 600 with
/// a place open, needs an unlocked screen: not run. The tests are known issues until then: one that starts to pass fails ("known issue not recorded").
@MainActor
@Suite("Docked card (Mac)", .serialized, .timeLimit(.minutes(3))) struct Shell2DockedCardTests {
    static let knownIssue: Comment = "N1 (the shell pass): the docked card's container is 300 x 0 at the column's bottom, its scroll view 300 x 0 over a 1140 document. Not yet explained or fixed; see this suite's doc comment"

    struct Fact {
        var depth: Int; var type: String; var frame: CGRect; var document: CGRect?
        var hidden: Bool; var alpha: CGFloat; var animations: [String]; var shown: CGRect?
    }

    /// The views under the first split view's first arranged subview (the sidebar column), depth first.
    static func sidebarFacts(_ h: Window2Harness) -> [Fact] {
        guard let split = h.splits.first, let column = split.arrangedSubviews.first else { return [] }
        var out: [Fact] = []
        func walk(_ view: NSView, _ depth: Int) {
            guard depth <= 14 else { return }
            let layer = view.layer
            out.append(Fact(depth: depth, type: String(describing: type(of: view)), frame: h.frame(of: view),
                            document: (view as? NSScrollView)?.documentView?.frame, hidden: view.isHidden, alpha: view.alphaValue,
                            animations: layer?.animationKeys() ?? [], shown: layer?.presentation().map { CGRect(origin: $0.frame.origin, size: $0.frame.size) }))
            for sub in view.subviews where !(sub is MKMapView) { walk(sub, depth + 1) }
        }
        walk(column, 0)
        return out
    }

    static func dump(_ label: String, _ facts: [Fact]) {
        print("probe[\(label)] \(facts.count) views in the sidebar column")
        for fact in facts {
            let doc = fact.document.map { " document=\(Int($0.width))x\(Int($0.height))" } ?? ""
            let shown = fact.shown.map { " presented=\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? ""
            let flags = (fact.hidden ? " HIDDEN" : "") + (fact.alpha < 1 ? " alpha=\(fact.alpha)" : "") + (fact.animations.isEmpty ? "" : " animating=\(fact.animations)")
            print("probe[\(label)] \(String(repeating: " ", count: fact.depth))\(fact.type) \(Int(fact.frame.minX)),\(Int(fact.frame.minY)) \(Int(fact.frame.width))x\(Int(fact.frame.height))\(doc)\(shown)\(flags)")
        }
    }

    /// The scroll views of the sidebar column that have something to scroll.
    static func scrollers(_ facts: [Fact]) -> [Fact] { facts.filter { ($0.document?.height ?? 0) > 100 } }

    /// What is on screen: some scroll view in the column that has a content and is itself tall enough to show it.
    static func isDrawn(_ facts: [Fact]) -> Bool { scrollers(facts).contains { $0.frame.height > 100 } }

    /// The card's own scroll view (its content is taller than Home's, which scrolls about 480 pt here) is drawn: it has a height to show it on.
    static func cardIsDrawn(_ facts: [Fact]) -> Bool { facts.contains { ($0.document?.height ?? 0) > 600 && $0.frame.height > 100 } }

    @Test func aDockedCardIsDrawnInTheSidebarNotEmpty() async throws {
        let h = try Window2Harness(CGSize(width: 761, height: 600), ["-IterPanel", "place"])
        #expect(await h.wait { h.sidebarWidth > 0 }, "the window laid out")
        #expect(await h.wait { h.shell.models.find.card != nil }, "the card has its place")
        let drawn = await h.wait { Self.cardIsDrawn(Self.sidebarFacts(h)) }
        let facts = Self.sidebarFacts(h)
        Self.dump("docked at launch 761x600", facts)
        #expect(h.shell.navigator.split.sidebar.last != nil, "the card is the sidebar's top level, docked")
        withKnownIssue(Self.knownIssue) {
            #expect(drawn, "the docked card's scroll view has a content and a height to show it on: it is drawn, not empty")
        }
    }

    @Test func aCardThatDocksAfterTheWindowWasWideIsDrawn() async throws {
        let h = try Window2Harness(CGSize(width: 1440, height: 900), ["-IterPanel", "place"])
        #expect(await h.wait { h.sidebarWidth > 0 })
        #expect(await h.wait { h.shell.models.find.card != nil })
        _ = await h.wait { Self.isDrawn(Self.sidebarFacts(h)) }
        Self.dump("floating 1440x900", Self.sidebarFacts(h))
        h.window.setContentSize(CGSize(width: 761, height: 600))
        let drawn = await h.wait { Window2Layout.docksCard(freeMapWidth: h.host.bounds.width - h.sidebarWidth) && Self.cardIsDrawn(Self.sidebarFacts(h)) }
        Self.dump("docked after narrowing to 761x600", Self.sidebarFacts(h))
        withKnownIssue(Self.knownIssue) {
            #expect(drawn, "narrowing the window docks the card, and the docked card is drawn")
        }
    }

    @Test func aCardPushedAfterLaunchIntoTheNarrowWindowIsDrawn() async throws {
        let h = try Window2Harness(CGSize(width: 761, height: 600), ["-IterPanel", "home"])
        #expect(await h.wait { h.sidebarWidth > 0 })
        let homeDrawn = await h.wait { Self.isDrawn(Self.sidebarFacts(h)) }
        Self.dump("home 761x600", Self.sidebarFacts(h))
        #expect(homeDrawn, "Home draws in the narrow window, as the control for the probe")
        let place = try #require(h.shell.models.library.homePlaces.first?.id)
        h.navigator.showPlace(place)
        #expect(await h.wait { h.navigator.split.sidebar.last == .place(place) })
        let drawn = await h.wait { Self.cardIsDrawn(Self.sidebarFacts(h)) }
        Self.dump("place pushed after launch 761x600", Self.sidebarFacts(h))
        withKnownIssue(Self.knownIssue) {
            #expect(drawn, "a card pushed after launch is drawn")
        }
    }

    /// A control, not a pin: any level pushed into the sidebar stack of a window that has no card at all (See All over Home, at a wide size). If a
    /// push stays at its first frame here too, a hidden window does not run the stack's transition, and the docked card is one more push.
    @Test func aControlPushInAWideWindow() async throws {
        let h = try Window2Harness(CGSize(width: 1440, height: 900), ["-IterPanel", "home"])
        #expect(await h.wait { h.sidebarWidth > 0 })
        _ = await h.wait { Self.isDrawn(Self.sidebarFacts(h)) }
        h.navigator.path = [.allTrips]
        let drawn = await h.wait { Self.sidebarFacts(h).contains { $0.type.contains("HostingScrollView") && $0.frame.height > 100 && $0.frame.minY < 1 } && h.navigator.path == [.allTrips] }
        Self.dump("control: See All pushed at 1440x900", Self.sidebarFacts(h))
        _ = drawn
    }
}
