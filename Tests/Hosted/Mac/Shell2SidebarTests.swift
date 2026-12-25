import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// The sidebar at its ideal width, and the place card docked into it (DESIGN.md 1.4: the free map under 620 pt).
///
/// What a hosted test cannot see: an offscreen window builds no accessibility tree, and the offscreen renderer draws none of the new
/// sidebar's content (Home, Results and the card all come out as the search field alone), so whether a docked card's pixels are drawn is
/// for a render on an unlocked Mac. What it can assert is that the card page exists, holds the card's place, and is the stack's top level.
@MainActor
@Suite(.serialized) struct Shell2SidebarTests {
    @Test(arguments: [CGSize(width: 761, height: 600), CGSize(width: 960, height: 640), CGSize(width: 1280, height: 820)])
    func theSidebarIsAtItsIdealWidthWhereTheWindowHasRoom(_ size: CGSize) async throws {
        let h = try Window2Harness(size, ["-IterPanel", "home"])
        #expect(Window2Layout.sidebar.ideal == 260, "DESIGN 1.4, REVIEW-12 section C: 240 / 260 / 320")
        #expect(await h.wait { h.sidebarWidth > 0 })
        #expect(h.sidebarWidth == Window2Layout.sidebar.ideal, "\(size): the sidebar is \(h.sidebarWidth) wide")
    }

    @Test func aDockedCardIsTheSidebarStacksTopLevelAndHoldsItsPlace() async throws {
        let h = try Window2Harness(CGSize(width: 761, height: 600), Shell2Tests.card)
        #expect(await h.wait { h.sidebarWidth > 0 && Window2Layout.docksCard(freeMapWidth: h.host.bounds.width - h.sidebarWidth) }, "761 less the sidebar is under 620 pt")
        #expect(await h.wait { h.card == nil }, "the card does not float")
        guard case .place(let id)? = Window2Layout.stackLevels(of: h.navigator.split.sidebar, docked: true).last else { Issue.record("no docked card level"); return }
        #expect(await h.wait { h.shell.models.find.card?.place.id == id }, "the page holds the card's place, so it is not the 'No place selected' state")
        #expect(h.shell.models.find.card?.name.isEmpty == false)
    }
}
