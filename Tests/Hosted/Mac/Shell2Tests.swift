import AppKit
import MapKit
import SwiftUI
import Testing
import IterFeatures
import IterMap
import IterModel
import IterScreens
import IterShell
@testable import Iter

/// A window that is never constrained to a display, never key and never main (the snapshot harness's, which is private to it).
private final class HiddenWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// `-IterShell new` hosted in a titled window far outside every display, never key: nothing is shown and focus is never taken.
@MainActor
final class Window2Harness {
    static let sample = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                         "-IterNow", "2026-12-07T18:20:00-07:00", "-IterShell", "new"]

    let shell: Shell2
    let app: AppShell
    let window: NSWindow
    var navigator: AppNavigator { shell.navigator }
    /// How many times the window asked for the Settings window (the app's own opener is replaced, so no test opens a real one).
    private(set) var settingsOpened = 0

    /// The app shell and the window's models for the launch switches of a render.
    static func make(_ switches: [String], montana: Bool = false) throws -> (AppShell, Shell2) {
        var arguments = sample + switches
        if montana, let seed = arguments.firstIndex(of: "-IterSeedTrip") { arguments[seed + 1] = "montana" }   // the Montana Loop, seeded by AppShell, instead of Canyon Country
        let container = try AppContainer.live(options: LaunchOptions(arguments: arguments), bundleID: Snapshot.renderBundleID, environment: [:])
        let defaults = UserDefaults(suiteName: "iter.shell2.tests.\(UUID().uuidString)")!
        let app = AppShell(container: container, smoke: SmokeSwitches(arguments: []),
                           updates: UpdateController(updater: nil, defaults: defaults, presentsWindow: false))
        return (app, Shell2(container: container))
    }

    init(_ size: CGSize = CGSize(width: 1280, height: 820), _ switches: [String] = []) throws {
        let (app, shell) = try Self.make(switches)
        self.shell = shell
        self.app = app
        window = HiddenWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.toolbarStyle = .unified
        app.settingsOpener = { [weak self] in self?.settingsOpened += 1 }
        window.contentView = NSHostingView(rootView: MainWindow2(app: app, shell: shell))
        window.setFrame(NSRect(x: -30_000, y: -30_000, width: size.width, height: size.height), display: false)
        window.orderBack(nil)
    }

    deinit { MainActor.assumeIsolated { window.orderOut(nil); window.close() } }

    var host: NSView { window.contentView! }

    /// A view's frame in the window's content space: points from the top-left, as the layout is drawn.
    func frame(of view: NSView) -> CGRect { host.convert(view.bounds, from: view) }

    /// Every view under the window's content, breadth first, leaving the map's own subviews out.
    var views: [NSView] {
        var out: [NSView] = [], queue: [NSView] = [host]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            out.append(view)
            if !(view is MKMapView) { queue.append(contentsOf: view.subviews) }
        }
        return out
    }

    /// The window's split view: the sidebar, the content column and the map (the detail), three arranged subviews.
    var splits: [NSSplitView] { views.compactMap { $0 as? NSSplitView } }

    /// What the system gives the column at `index` of a split view (zero while it is collapsed).
    private func width(_ index: Int, of split: NSSplitView?) -> CGFloat {
        guard let split, split.arrangedSubviews.indices.contains(index) else { return 0 }
        let item = split.arrangedSubviews[index]
        return split.isSubviewCollapsed(item) ? 0 : frame(of: item).width
    }
    var sidebarWidth: CGFloat { width(0, of: splits.first) }
    /// The content column's own width. The system draws its view from the window's edge, under the sidebar while that shows, so the sidebar's width comes off; 0 while no trip is open.
    var contentWidth: CGFloat { max(0, width(1, of: splits.first) - sidebarWidth) }
    /// The map's column.
    var detailFrame: CGRect {
        guard let split = splits.first, split.arrangedSubviews.indices.contains(2) else { return .zero }
        return frame(of: split.arrangedSubviews[2])
    }

    /// The floating card: the shallowest view in the detail that is the card's width and tall.
    var card: CGRect? {
        views.map(frame(of:)).first { abs($0.width - Window2Layout.cardWidth) < 0.5 && $0.height > 200 && $0.minX >= sidebarWidth }
    }

    /// The Apple Maps logo and the legal link: the map's small views along its bottom edge.
    var markFrames: [CGRect] {
        guard let map = maps.first else { return [] }
        return map.subviews.map { frame(of: $0) }.filter { $0.height < 60 && $0.minY > map.bounds.height - 60 }
    }

    /// Polls the main actor until `condition` holds; the limit is a bound, not a pace.
    func wait(_ seconds: Double = 8, _ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end, !condition() {
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    func descendants<V: NSView>(_ type: V.Type, of root: NSView? = nil) -> [V] {
        func collect(_ view: NSView) -> [V] { ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap(collect) }
        guard let root = root ?? window.contentView?.superview else { return [] }
        return collect(root)
    }

    var maps: [MKMapView] { descendants(MKMapView.self) }

    /// The toolbar's items in order, spacers as "·".
    var toolbarLabels: [String] {
        (window.toolbar?.items ?? []).compactMap { $0.itemIdentifier == .space ? "·" : $0.itemIdentifier == .flexibleSpace || $0.label.isEmpty ? nil : $0.label }
    }
}

@MainActor
@Suite(.serialized) struct Shell2Tests {
    static let query = ["-IterFindQuery", "viewpoints near Canyonlands"]
    static let card = ["-IterPanel", "place", "-IterFindSelect", "saved"] + query
    static let full = CGSize(width: 1280, height: 820)

    // MARK: One map

    @Test func oneMapStaysUnderEveryPanelState() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "home"])
        #expect(await h.wait { h.maps.count == 1 && MapDebugHandle.current?.session === h.shell.session })
        let map = try #require(h.maps.first)
        func check(_ state: String) async throws {
            try await Task.sleep(for: .milliseconds(400))
            #expect(h.maps.count == 1 && h.maps.first === map && MapDebugHandle.current?.mapView === map, "\(state): the window has the one map it started with, not \(h.maps.map { "\(type(of: $0)) \($0.frame)" })")
        }
        let library = h.shell.models.library
        let place = try #require(library.homePlaces.first?.id)
        let trip = try #require(library.trips.first?.id)
        h.navigator.beginSearch();    try await check("suggestions")
        h.navigator.showResults();    try await check("results")
        h.navigator.showPlace(place); try await check("the floating card")
        h.navigator.back(); h.navigator.clearSearch(); h.navigator.showTrip(trip)
        try await check("the trip in the content column")
        let stop = try #require(h.shell.models.buildModel(for: trip).stopIDs.first)
        h.navigator.showStop(trip: trip, stop: stop); try await check("a stop in the content column")
        h.navigator.endGo(); h.navigator.startGo();   try await check("go")
        h.window.setContentSize(NSSize(width: 800, height: 700)); try await check("a narrow window, card docked")
    }

    // MARK: Go on the map

    @Test func goDrawsYouTheLegAndTheSelectedNextStopOnTheMacsMapAsOnThePhones() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "go", "-IterGoSample", "leaveSoon"])
        let session = h.shell.session
        #expect(await h.wait { session.layers.go != nil }, "Go's layers are on the map")
        let go = try #require(session.layers.go)
        let stop = try #require(session.layers.trip?.stops.first)
        #expect(stop.name == "Mesa Arch" && go.nextStop == stop.coordinate && go.you != nil && go.remainingPath.count == 2)
        #expect(session.layers.saved.isEmpty && session.layers.results.isEmpty)
        #expect(await h.wait { session.selection == .stop(tripID: stop.tripID, stopID: stop.stopID) }, "the next stop is the selected stop")
        #expect(await h.wait { session.command != nil }, "and the map is framed: the session ran the held command once the window had given it its insets")
    }

    // MARK: The launch states

    @Test func eachLaunchPanelReachesItsScreen() throws {
        let states: [(panel: String, screen: (PanelScreen) -> Bool)] = [
            ("home", { $0 == .home }), ("suggest", { $0 == .suggestions }), ("results", { $0 == .results }),
            ("place", { if case .place = $0 { true } else { false } }),
            ("trip", { if case .trip = $0 { true } else { false } }), ("go", { $0 == .goTray }),
        ]
        for state in states {
            let container = try AppContainer.live(options: LaunchOptions(arguments: Window2Harness.sample + ["-IterPanel", state.panel] + Self.query),
                                                  bundleID: Snapshot.renderBundleID, environment: [:])
            let shell = Shell2(container: container)
            let screen = PanelScreen(root: shell.navigator.root, top: shell.navigator.top)
            #expect(state.screen(screen), "\(state.panel) draws \(screen)")
        }
    }

    // MARK: The trip

    @Test func aTripOpensInTheContentColumnAndTheSidebarKeepsTheLibraryWithItSelected() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "trip"])
        let split = h.navigator.split
        let trip = try #require(split.trip)
        #expect(await h.wait { h.contentWidth == Window2Layout.content.ideal }, "the content column is open at its ideal width: \(h.contentWidth)")
        #expect(h.sidebarWidth == Window2Layout.sidebar.ideal, "beside the sidebar, which keeps its own")
        #expect(h.navigator.path == [.trip(trip)] && split.sidebar.isEmpty, "one trip on the path, none of it the sidebar's")
        let levels = Window2Layout.stackLevels(of: split.sidebar, docked: false)
        #expect(levels.isEmpty && PanelScreen(root: h.navigator.root, top: PanelStackPath.rootLevel(levels)) == .home, "the sidebar's stack draws the Library")
        #expect(h.shell.sidebarSelection == .trip(trip), "and the Library highlights this trip")
        #expect(Window2Layout.floatingCard(in: split.sidebar, docked: false) == nil)
        #expect(h.window.title == h.shell.models.library.trips.first { $0.id == trip }?.name, "the window is titled by the trip")
        // A stop's card is pushed inside the content column's own stack, and nothing of it reaches the sidebar.
        let stop = try #require(h.shell.models.buildModel(for: trip).stopIDs.first)
        h.navigator.showStop(trip: trip, stop: stop)
        #expect(h.navigator.split.inspector == [.stop(trip: trip, stop: stop)] && h.navigator.split.sidebar.isEmpty)
        #expect(h.contentWidth == Window2Layout.content.ideal && h.sidebarWidth == Window2Layout.sidebar.ideal)
    }

    @Test func theSidebarStepsAsideWhileATripIsOpenInAWindowUnder1040AndComesBack() async throws {
        let h = try Window2Harness(CGSize(width: 960, height: 700), ["-IterPanel", "trip"])
        #expect(await h.wait { h.contentWidth > 0 && h.sidebarWidth == 0 }, "the content column opened, so the sidebar went away")
        #expect(h.toolbarLabels.first == "Show Sidebar", "and the toolbar offers it back")
        h.navigator.path = []
        #expect(await h.wait { h.sidebarWidth == Window2Layout.sidebar.ideal }, "closing the trip closes the content column and restores the sidebar")
        #expect(h.contentWidth == 0 && h.toolbarLabels.first == "Hide Sidebar")
    }

    @Test func closingTheTripGivesTheMapTheWindowAndOpeningItTakesTheColumn() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "trip"])
        #expect(await h.wait { h.contentWidth == Window2Layout.content.ideal })
        let withTrip = h.detailFrame.width
        #expect(abs(withTrip - (Self.full.width - h.sidebarWidth - Window2Layout.content.ideal)) <= 2, "the map is what the two columns leave: \(withTrip)")
        h.navigator.closeTrip()
        #expect(await h.wait { h.contentWidth == 0 }, "no trip, no column")
        #expect(await h.wait { abs(h.detailFrame.width - (Self.full.width - h.sidebarWidth)) <= 2 }, "the map has the window beside the sidebar: \(h.detailFrame.width)")
        #expect(h.shell.sidebarSelection == nil, "and the Library has nothing selected")
        h.shell.select(.trip(try #require(h.shell.models.library.trips.first?.id)))
        #expect(await h.wait { h.contentWidth == Window2Layout.content.ideal }, "choosing a trip in the sidebar opens the column again")
    }

    // MARK: A search made while a trip is open (R11)

    @Test func aSearchMadeWithATripOpenShowsItsResultsInTheSidebarAndTheTripStaysInTheContentColumn() async throws {
        let h = try Window2Harness(CGSize(width: 1728, height: 1117), ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        let place = try #require(h.shell.models.library.homePlaces.first?.id)
        #expect(await h.wait { h.contentWidth == Window2Layout.content.ideal && h.sidebarWidth == Window2Layout.sidebar.ideal })
        h.shell.models.find.text = "viewpoints near Canyonlands"
        h.navigator.beginSearch()
        h.navigator.submitSearch(h.shell.models.find)
        var split = h.navigator.split
        #expect(h.navigator.path == [.trip(trip), .results] && split.sidebar == [.results] && split.trip == trip && split.inspector.isEmpty)
        #expect(PanelScreen(root: h.navigator.root, top: PanelStackPath.rootLevel(Window2Layout.stackLevels(of: split.sidebar, docked: false))) == .results,
                "the sidebar's stack draws Results")
        #expect(await h.wait { h.shell.models.find.phase == .finished && h.shell.session.layers.trip?.tripID == trip && !h.shell.session.layers.results.isEmpty },
                "the map shows the trip and the results together")
        #expect(h.contentWidth == Window2Layout.content.ideal, "the trip is still in the content column")
        #expect(h.window.title == h.shell.models.library.trips.first { $0.id == trip }?.name, "and still titles the window")
        // A card opened from a result floats over the map, and its Close pops it and nothing of the content column's.
        h.navigator.showPlace(place)
        split = h.navigator.split
        #expect(split.sidebar == [.results, .place(place)] && split.trip == trip && split.inspector.isEmpty)
        #expect(await h.wait { h.card != nil })
        h.navigator.back(from: .place(place))
        #expect(h.navigator.path == [.trip(trip), .results])
        // A stop's card in the content column and the sidebar's Back: each stack pops its own.
        let stop = try #require(h.shell.models.buildModel(for: trip).stopIDs.first)
        h.navigator.showStop(trip: trip, stop: stop)
        #expect(h.navigator.split.sidebar == [.results] && h.navigator.split.inspector == [.stop(trip: trip, stop: stop)])
        h.navigator.back(from: .results)
        #expect(h.navigator.path == [.trip(trip), .stop(trip: trip, stop: stop)])
    }

    @Test func aCardThatCannotFloatIsPushedInTheContentColumnsStackWhileTheSidebarIsHidden() async throws {
        let h = try Window2Harness(CGSize(width: 960, height: 700), ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        let place = try #require(h.shell.models.library.homePlaces.first?.id)
        #expect(await h.wait { h.contentWidth > 0 && h.sidebarWidth == 0 }, "960 pt with a trip open: the sidebar steps aside")
        h.navigator.showPlace(place)
        #expect(await h.wait { h.navigator.cardsInInspector }, "the free map is under 620 pt, so the card cannot float and the sidebar is hidden")
        #expect(h.navigator.split.inspector == [.place(place)] && h.navigator.split.sidebar.isEmpty, "the card is the content column's, not the hidden sidebar's")
        #expect(h.card == nil, "nothing floats over the map")
        h.navigator.back(from: .place(place))
        #expect(h.navigator.path == [.trip(trip)])
        h.navigator.path = []
        #expect(await h.wait { h.sidebarWidth == Window2Layout.sidebar.ideal && !h.navigator.cardsInInspector }, "closing the trip brings the sidebar back")
    }

    // MARK: The card

    @Test func theCardFloatsAtItsOffsetsBelowTheToolbarAndAboveTheWindowsBottom() async throws {
        let h = try Window2Harness(Self.full, Self.card)
        #expect(await h.wait { h.card != nil })
        let card = try #require(h.card)
        let toolbar = h.host.safeAreaInsets.top
        #expect(toolbar > 0)
        #expect(h.sidebarWidth == Window2Layout.sidebar.ideal)
        #expect(card.minX == h.detailFrame.minX + 12, "12 pt from the map's leading edge")
        #expect(card.minY == toolbar + 12, "12 pt under the toolbar")
        #expect(card.width == 360, "360 wide")
        #expect(card.maxY == h.host.bounds.height - 12, "as tall as the window allows: 12 pt above its bottom")
    }

    @Test func theCardDocksUnder620PtOfFreeMapAndUndocksWhenTheWindowGrows() async throws {
        let h = try Window2Harness(CGSize(width: 900, height: 820), Self.card)
        #expect(await h.wait { h.card != nil }, "900 − 260 = 640 pt of free map: floating")
        h.window.setContentSize(NSSize(width: 860, height: 820))   // 600 pt of free map
        #expect(await h.wait { h.card == nil }, "docked: the card is not over the map")
        #expect(Window2Layout.stackLevels(of: h.navigator.split.sidebar, docked: true).last.map { if case .place = $0 { true } else { false } } == true,
                "it is the sidebar stack's top level instead")
        #expect(await h.wait { h.shell.session.insets.mark.leading == 0 }, "no card over the map, so no card in the mark's inset")
        h.window.setContentSize(NSSize(width: 900, height: 820))
        #expect(await h.wait { h.card != nil }, "undocked again")
        #expect(h.navigator.path.count == 2, "docking never changes the path")
    }

    @Test func theDockingRuleIsTheFreeMapAgainst620() {
        #expect(!Window2Layout.docksCard(freeMapWidth: 620) && Window2Layout.docksCard(freeMapWidth: 619.5))
        #expect(!Window2Layout.docksCard(freeMapWidth: 0), "a map not measured yet docks nothing, so a launch with a card does not push it")
        #expect(Window2Layout.sidebarVisibility(hasContent: true, windowWidth: 1039) == .doubleColumn, "the system's word for the sidebar away")
        #expect(Window2Layout.sidebarVisibility(hasContent: true, windowWidth: 1040) == .all)
        #expect(Window2Layout.sidebarVisibility(hasContent: false, windowWidth: 800) == .all, "closing the trip brings the sidebar back")
        let place = PanelRoute.place(UUID())
        #expect(Window2Layout.floatingCard(in: [.results, place], docked: false) != nil && Window2Layout.floatingCard(in: [.results, place], docked: true) == nil)
        #expect(Window2Layout.stackLevels(of: [.results, place], docked: false) == [.results] && Window2Layout.stackLevels(of: [.results, place], docked: true) == [.results, place])
    }

    // MARK: The map's insets and the Apple Maps mark

    @Test func theMapsInsetsAreTheCardsAndTheToolbarsOnlyAndTheMarkSitsInTheFreeMap() async throws {
        // The map is the detail column, beside the sidebar and the content column and not under them: what is over it is the toolbar and the floating card.
        let h = try Window2Harness(CGSize(width: 1728, height: 1117), ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        h.navigator.path = [.results, .place(try #require(h.shell.models.library.homePlaces.first?.id)), .trip(trip)]
        #expect(await h.wait { h.card != nil && h.contentWidth > 0 && h.shell.session.insets.mark.leading > 0 })
        let card = try #require(h.card), map = try #require(h.maps.first)
        let toolbar = h.host.safeAreaInsets.top
        let sidebar = h.sidebarWidth, content = h.contentWidth
        #expect(sidebar == 260 && content == 380 && card.width == 360)
        let insets = h.shell.session.insets
        #expect(insets.mark == MapEdgeInsets(top: 0, leading: card.width + 12, bottom: 0, trailing: 0),
                "the system holds the toolbar and nothing else; the card is what the mark's inset adds")
        #expect(insets.framing == MapEdgeInsets(top: toolbar + 16, leading: card.width + 12 + 16, bottom: 16, trailing: 16 + 36 + 12),
                "the camera frames in the free map: right of the card, under the toolbar, less 16, and the control column")
        #expect(map.safeAreaInsets.left == card.width + 12 && map.safeAreaInsets.right == 0 && map.safeAreaInsets.top == toolbar,
                "no column is in the map's safe area: \(map.safeAreaInsets)")
        let mark = try #require(h.markFrames.min { $0.minX < $1.minX })
        #expect(mark.minX >= card.maxX && mark.minX >= h.detailFrame.minX, "the Apple Maps mark is right of the card, not under it or the columns")
        #expect(h.markFrames.allSatisfy { $0.maxX <= h.host.bounds.width }, "and inside the window")
    }

    @Test func withNothingOverTheMapTheMarkStaysClearOfTheSidebar() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "home"])
        #expect(await h.wait { h.maps.count == 1 && h.shell.session.insets != .zero })
        #expect(h.shell.session.insets.mark == .zero && h.shell.session.insets.framing == MapEdgeInsets(top: h.host.safeAreaInsets.top + 16, leading: 16, bottom: 16, trailing: 16 + 36 + 12),
                "the map is its own column: nothing in its safe area but the toolbar")
        let mark = try #require(h.markFrames.min { $0.minX < $1.minX })
        #expect(mark.minX >= h.sidebarWidth)
    }

    /// The map is centred on the trip between the columns: the visible map is the detail column, so the framing the camera was given and the map's own bounds agree, from the first frame.
    @Test func theFirstFramingOfATripIsMadeInTheMapThatIsSeen() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "trip", "-IterOpenStop", "2"])
        #expect(await h.wait { h.contentWidth == Window2Layout.content.ideal && h.shell.session.insets != .zero })
        let map = try #require(h.maps.first)
        #expect(abs(h.frame(of: map).minX - h.detailFrame.minX) <= 1 && abs(h.frame(of: map).width - h.detailFrame.width) <= 2, "the map fills the detail column: \(h.frame(of: map)) in \(h.detailFrame)")
        #expect(h.shell.session.insets.framing.leading == 16 && h.shell.session.insets.framing.trailing == 16 + 36 + 12, "no column is counted: the map starts where the columns end")
    }

    // MARK: The toolbar (2.10)

    @Test func theToolbarHoldsAddAndShareAndTripSettingsNeedsATrip() async throws {
        let find = try Window2Harness(Self.full, ["-IterPanel", "home"])
        #expect(await find.wait { find.toolbarLabels.contains("Add") })
        #expect(find.toolbarLabels.filter { $0 != "·" } == ["Hide Sidebar", "Add", "Share…"], "the sidebar button, then Add and Share")
        #expect(find.toolbarLabels.suffix(3) == ["Add", "·", "Share…"], "two groups, a fixed space between")
        #expect(find.window.title == "Search", "DESIGN 2.10: the title is the context, \"Search\" with no trip open; 0.1 retires the stage name \"Find\"")
        let trip = try Window2Harness(Self.full, ["-IterPanel", "trip"])
        #expect(await trip.wait { trip.toolbarLabels.contains("Trip Settings") })
        #expect(trip.toolbarLabels.suffix(5) == ["Trip Settings", "·", "Add", "·", "Share"], "in a trip: Trip Settings, Add, and Share as a menu: \(trip.toolbarLabels)")
        #expect(!trip.toolbarLabels.contains { $0.contains("Inspector") }, "the inspector's button is gone")
    }

    // MARK: The keyboard

    @Test func escapeClosesTheFloatingCardToTheListItCameFrom() async throws {
        let h = try Window2Harness(Self.full, Self.card)
        #expect(await h.wait { h.card != nil })
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: h.window.windowNumber,
                                                   context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        #expect(h.host.performKeyEquivalent(with: escape), "Esc is a key equivalent of the card's Close button")
        #expect(await h.wait { h.card == nil })
        #expect(h.navigator.path == [.results], "one level back, to Results")
    }

    @Test func theSidebarTheCardAndTheContentColumnEachHoldKeyboardTargets() async throws {
        let h = try Window2Harness(CGSize(width: 1728, height: 1117), ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        h.navigator.path = [.results, .place(try #require(h.shell.models.library.homePlaces.first?.id)), .trip(trip)]
        #expect(await h.wait { h.card != nil && h.contentWidth > 0 })
        let card = try #require(h.card)
        let search = try #require(h.views.compactMap { $0 as? NSSearchField }.first)
        #expect(h.frame(of: search).maxX <= h.sidebarWidth, "the sidebar's field is in the sidebar")
        #expect(search.acceptsFirstResponder && h.window.makeFirstResponder(search), "and takes focus")
        // The focus rings the system draws for each control that can take focus, by region.
        let targets = h.views.filter { "\(type(of: $0))".contains("FocusRingView") }.map { h.frame(of: $0) }
        #expect(targets.contains { $0.maxX <= h.sidebarWidth }, "the sidebar's rows")
        #expect(targets.contains { card.contains($0) }, "the card's Share and Close")
        #expect(targets.contains { $0.minX >= h.sidebarWidth && $0.maxX <= h.detailFrame.minX }, "the content column's days and stops")
    }
}
