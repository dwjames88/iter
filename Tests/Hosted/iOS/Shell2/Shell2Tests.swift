import MapKit
import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterMap
import IterModel
import IterScreens
import IterShell
@testable import Iter

/// `-IterShell new`, hosted in an offscreen window that is never made key (as the other hosted tests do). The shell is built from the
/// launch switches a render passes, so the states below are the ones the key screens are drawn in.
@MainActor
final class Shell2Harness<Content: View> {
    static var sample: [String] {
        ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
         "-IterNow", "2026-12-07T18:20:00-07:00", "-IterShell", "new"]
    }

    let shell: Shell2
    let host: UIHostingController<Content>
    let window: UIWindow
    var navigator: AppNavigator { shell.navigator }

    init(_ size: CGSize, switches: [String], regularWidth: Bool = false, content: (Shell2) -> Content) throws {
        let container = try AppContainer.live(options: LaunchOptions(arguments: Self.sample + switches), bundleID: "com.dwjames.iter.render", environment: [:])
        shell = Shell2(container: container)
        host = UIHostingController(rootView: content(shell))
        if regularWidth { host.traitOverrides.horizontalSizeClass = .regular }
        window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
    }

    deinit { MainActor.assumeIsolated { window.isHidden = true } }

    /// Polls the main actor until `condition` holds; the limit is a bound, not a pace.
    func wait(_ seconds: Double = 5, _ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end, !condition() {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    func descendants<V: UIView>(_ type: V.Type, of root: UIView? = nil) -> [V] {
        func collect(_ view: UIView) -> [V] { (view as? V).map { [$0] } ?? [] + view.subviews.flatMap(collect) }
        let roots: [UIView] = root.map { [$0] } ?? ([window] + presented.map(\.view))
        return roots.flatMap(collect)
    }

    /// The controllers of a type behind the views of the hosted tree (SwiftUI keeps its own, such as a stack's navigation controller, as the
    /// owner of a view rather than as a child).
    func controllers<C: UIViewController>(_ type: C.Type) -> [C] {
        func collect(_ view: UIView) -> [UIViewController] { ((view.next as? UIViewController).map { [$0] } ?? []) + view.subviews.flatMap(collect) }
        let roots: [UIView] = [window] + presented.map(\.view)
        var seen = Set<ObjectIdentifier>()
        return roots.flatMap(collect).compactMap { $0 as? C }.filter { seen.insert(ObjectIdentifier($0)).inserted }
    }

    /// The pages of the sheet's navigation stack, root first.
    var navigation: UINavigationController? { controllers(UINavigationController.self).first }
    var pages: [UIViewController] { navigation?.viewControllers ?? [] }

    /// Every presented controller's view, from the root down.
    var presented: [UIViewController] {
        var out: [UIViewController] = []
        var next = host.presentedViewController
        while let controller = next { out.append(controller); next = controller.presentedViewController }
        return out
    }
}

typealias PhoneHarness = Shell2Harness<PhoneShell2>
typealias PanelHarness = Shell2Harness<SheetPanel>
typealias MapHarness = Shell2Harness<Shell2Map>

extension Shell2Harness where Content == SheetPanel {
    /// The sheet's content on its own, in the window: a presented sheet is not drawn offscreen, a hosted view is.
    convenience init(_ switches: [String] = []) throws {
        try self.init(CGSize(width: 402, height: 874), switches: switches) { SheetPanel(shell: $0) }
    }
}

extension Shell2Harness where Content == PhoneShell2 {
    static var screen: CGSize { CGSize(width: 402, height: 874) }

    convenience init(_ switches: [String] = []) throws {
        try self.init(Self.screen, switches: switches) { PhoneShell2(shell: $0) }
    }

    var sheet: UISheetPresentationController? { host.presentedViewController?.sheetPresentationController }

    /// The detent the sheet has settled on. A custom detent and the lowest one read as small.
    var sheetDetent: PanelDetent {
        switch sheet?.selectedDetentIdentifier {
        case .medium?: .medium
        case .large?: .large
        default: .small
        }
    }

    var maps: [MKMapView] { descendants(MKMapView.self) }

    /// What UIKit does when the user's drag ends on another detent: the controller changes its selection, then tells its delegate.
    func drag(to detent: UISheetPresentationController.Detent.Identifier) {
        guard let sheet else { return }
        sheet.selectedDetentIdentifier = detent
        sheet.delegate?.sheetPresentationControllerDidChangeSelectedDetentIdentifier?(sheet)
    }

}

/// Set from a preference's change callback.
private final class Height: @unchecked Sendable { var value: CGFloat = 0 }

@MainActor
@Suite(.serialized) struct Shell2PhoneTests {
    // MARK: One map

    @Test func oneMapStaysBehindEveryPanelStateAndDetent() async throws {
        let h = try PhoneHarness(["-IterPanel", "home"])
        #expect(await h.wait { h.sheet != nil && h.maps.count == 1 && MapDebugHandle.current != nil })
        let map = try #require(h.maps.first)
        let id = UUID()
        #expect(MapDebugHandle.current?.mapView === map && MapDebugHandle.current?.session === h.shell.session)

        func check(_ state: String) {
            #expect(h.maps.count == 1 && h.maps.first === map && MapDebugHandle.current?.mapView === map, "\(state): the map is the same one")
        }
        h.navigator.beginSearch();               try await Task.sleep(for: .milliseconds(300)); check("suggestions")
        h.navigator.showResults();               try await Task.sleep(for: .milliseconds(300)); check("results")
        h.navigator.showPlace(id);               try await Task.sleep(for: .milliseconds(300)); check("place")
        h.navigator.back(); h.navigator.clearSearch(); h.navigator.showTrip(id)
        try await Task.sleep(for: .milliseconds(300)); check("trip")
        h.navigator.startGo();                   try await Task.sleep(for: .milliseconds(300)); check("go")
        for detent in [PanelDetent.large, .medium, .small] {
            h.navigator.detent = detent;         try await Task.sleep(for: .milliseconds(500)); check("detent \(detent)")
        }
    }

    // MARK: The sheet's detent and the navigator's

    @Test(arguments: [PanelDetent.small, .medium, .large]) func theSheetOpensAtTheLaunchSwitchAndFollowsTheNavigator(_ launch: PanelDetent) async throws {
        let h = try PhoneHarness(["-IterPanel", "home", "-IterSheetDetent", launch.rawValue])
        #expect(await h.wait { h.sheet != nil })
        #expect(await h.wait { h.sheetDetent == launch }, "the sheet opens at \(launch)")
        #expect(h.navigator.detent == launch)
        let other: PanelDetent = launch == .large ? .medium : .large
        h.navigator.detent = other
        #expect(await h.wait { h.sheetDetent == other }, "the navigator moves the sheet")
    }

    @Test func theNavigatorFollowsADraggedSheet() async throws {
        let h = try PhoneHarness(["-IterPanel", "home", "-IterSheetDetent", "medium"])
        #expect(await h.wait { h.sheet != nil && h.sheetDetent == .medium })
        h.drag(to: .large)
        #expect(await h.wait { h.navigator.detent == .large }, "a drag to large writes the navigator")
        h.drag(to: .medium)
        #expect(await h.wait { h.navigator.detent == .medium })
        #expect(h.navigator.path.isEmpty, "dragging the sheet never navigates")
    }

    // MARK: The six launch states

    @Test func eachLaunchPanelReachesItsScreen() async throws {
        let states: [(panel: String, depth: Int, isScreen: (PanelScreen) -> Bool)] = [
            ("home", 1, { $0 == .home }), ("suggest", 1, { $0 == .suggestions }), ("results", 1, { $0 == .results }),
            ("trip", 2, { if case .trip = $0 { true } else { false } }), ("go", 1, { $0 == .goTray }),
        ]
        for state in states {
            // The Go tray is drawn only where a Go is hosted: the sample's snapshot is one.
            let go = state.panel == "go" ? ["-IterGoSample", "drivingMissed"] : []
            let h = try PanelHarness(["-IterPanel", state.panel] + go + ["-IterFindQuery", "arch"])
            let screen = PanelScreen(root: h.navigator.root, top: h.navigator.top)
            #expect(state.isScreen(screen), "\(state.panel) draws \(screen)")
            #expect(await h.wait { h.pages.count == state.depth }, "\(state.panel): \(h.pages.count) pages, expected \(state.depth)")
        }
    }

    /// `-IterPanel go` with no Go behind it is Home, not a tray with no way back (26 Dec; the package copy is IterShellTests' Shell2Tests).
    @Test func theGoLaunchPanelWithNoGoBehindItIsHome() async throws {
        let h = try PanelHarness(["-IterPanel", "go", "-IterFindQuery", "arch"])
        #expect(PanelScreen(root: h.navigator.root, top: h.navigator.top) == .home)
        #expect(await h.wait { h.pages.count == 1 }, "Home is the one page: \(h.pages.count) pages")
    }

    @Test func thePlaceCardIsPushedOverResults() async throws {
        let h = try PanelHarness(["-IterPanel", "place", "-IterFindQuery", "viewpoints near Canyonlands", "-IterFindSelect", "saved"])
        guard case .place = h.navigator.top else { Issue.record("no place card"); return }
        #expect(h.navigator.path.count == 2 && h.navigator.path.first == .results)
        #expect(await h.wait { h.pages.count == 2 }, "Results is the root page, the card is pushed")
    }

    // MARK: The stack and the navigator, both ways

    @Test func aPushAndASystemBackKeepTheNavigatorAndTheStackInStep() async throws {
        let h = try PanelHarness(["-IterPanel", "home"])
        #expect(await h.wait { h.pages.count == 1 })
        let place = try #require(h.shell.models.library.homePlaces.first?.id)
        h.navigator.showPlace(place)
        #expect(await h.wait { h.pages.count == 2 }, "a push on the navigator pushes the stack")
        let navigation = try #require(h.navigation)
        navigation.popViewController(animated: false)   // the back button and the edge swipe end here
        #expect(await h.wait { h.navigator.path.isEmpty }, "a system back pops the navigator's path")
        #expect(h.pages.count == 1)
        h.navigator.showPlace(place)
        h.navigator.back()
        #expect(await h.wait { h.pages.count == 1 }, "a pop on the navigator pops the stack")
    }

    // MARK: The Go tray's height reaches the shell

    @Test func theGoTraysPublishedHeightReachesAnAncestorOfTheSheetsStack() async throws {
        let box = Height()
        let h = try Shell2Harness(CGSize(width: 402, height: 874), switches: ["-IterPanel", "go", "-IterGoSample", "leaveSoon"]) { shell in
            SheetPanel(shell: shell).onPreferenceChange(GoTrayHeightKey.self) { box.value = $0 }
        }
        #expect(await h.wait { box.value > 0 }, "the tray has been measured and published through the navigation stack")
        #expect(box.value == box.value.rounded(.up) && box.value <= 280, "a whole number of points, at most 280: \(box.value)")
        #expect(h.navigator.root == .go)
    }

    // MARK: The map's insets follow the sheet

    @Test func theFramingInsetFollowsTheSheetAtSmallAndMediumAndStopsAtLarge() {
        // The measured tops of an iPhone 17 Pro (874 pt, home indicator 34): small rests at 140.5 above the bottom edge.
        var resting = SheetResting()
        let safe = MapEdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0)
        func insets(_ top: CGFloat, _ detent: PanelDetent, lowest: CGFloat = 104) -> MapInsets {
            resting.insets(top: top, detent: detent, lowest: lowest, screenHeight: 874, safe: safe)
        }
        #expect(insets(140.5, .small).framing.bottom == 140.5 + 16, "small: the sheet's top and the 16 pt margin")
        #expect(insets(437, .medium).framing.bottom == 437 + 16, "medium: the same")
        let large = insets(812, .large)
        #expect(large.framing.bottom == 437 + 16, "large keeps the last medium area, it does not grow with the sheet")
        // The mark does not follow the sheet up: 10 pt above small's top, less the 8 pt MapKit pads the mark's ink inside its margin and the safe area UIKit adds back.
        #expect(large.mark.bottom == 140.5 + 10 - MapInsetsPolicy.markInkPadding - 34 && insets(437, .medium).mark.bottom == large.mark.bottom)
    }

    @Test func goHasItsOwnLowestRestingPosition() {
        var resting = SheetResting()
        let safe = MapEdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0)
        _ = resting.insets(top: 140.5, detent: .small, lowest: 104, screenHeight: 874, safe: safe)
        let go = resting.insets(top: 240.5, detent: .small, lowest: 204, screenHeight: 874, safe: safe)
        #expect(go.mark.bottom == 240.5 + 10 - MapInsetsPolicy.markInkPadding - 34, "the mark sits above the Go tray, not above Home's small sheet")
        let raised = resting.insets(top: 437, detent: .medium, lowest: 204, screenHeight: 874, safe: safe)
        #expect(raised.mark.bottom == go.mark.bottom)
    }
}

/// Go on the map (7.1): the layers the Go sample gives, the next stop selected, and the one camera command that frames you and it.
@MainActor
@Suite(.serialized) struct Shell2GoMapTests {
    @Test func enteringGoDrawsYouTheLegAndTheSelectedNextStopAndFramesThemOnce() async throws {
        let h = try MapHarness(CGSize(width: 402, height: 874), switches: ["-IterPanel", "go", "-IterGoSample", "leaveSoon"]) { Shell2Map(shell: $0) }
        let session = h.shell.session
        #expect(await h.wait { session.layers.go != nil }, "Go's layers are on the map")
        let go = try #require(session.layers.go)
        let stop = try #require(session.layers.trip?.stops.first)
        #expect(stop.name == "Mesa Arch" && go.nextStop == stop.coordinate && go.you != nil && go.remainingPath.count == 2)
        #expect(session.layers.saved.isEmpty && session.layers.results.isEmpty)

        // The next stop is selected at once; the framing is held by the session until the shell has given the map its insets, which the
        // sheet does on the phone.
        #expect(await h.wait { session.selection == .stop(tripID: stop.tripID, stopID: stop.stopID) }, "the next stop is the selected stop")
        #expect(session.command == nil, "no camera command runs before the shell has set the map's insets")
        session.setInsets(MapInsetsPolicy.pad(sidebarWidth: 0, inspectorWidth: 0))
        #expect(await h.wait { session.command != nil }, "the held framing runs once they are set")
        let command = try #require(session.command)
        let serial = command.serial
        h.navigator.detent = .medium
        try await Task.sleep(for: .milliseconds(300))
        #expect(session.command?.serial == serial, "no second command: following and reframing are phase 2's")
    }
}
