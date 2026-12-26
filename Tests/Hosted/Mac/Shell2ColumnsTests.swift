import AppKit
import MapKit
import SwiftUI
import Testing
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// The window in three columns (DESIGN 1.4, REVIEW-12 section C), as a person moves through it: a trip in the sidebar, one of its days, a stop in the content column, and Back. What a hosted
/// test can read is AppKit's: the split view's columns, the sidebar's table and which row is selected, the scroll views of the content column and their heights, the window's title and
/// subtitle. A click cannot be sent here; each step runs what the click runs (`Shell2.select`, the row's button, `navigator.back(from:)`).
@MainActor
@Suite("Three columns (Mac)", .serialized, .timeLimit(.minutes(6))) struct Shell2ColumnsTests {
    static let full = Shell2Tests.full

    /// The sidebar's list, its rows and the one that is selected.
    static func sidebarTable(_ h: Window2Harness) -> NSTableView? {
        guard let column = h.splits.first?.arrangedSubviews.first else { return nil }
        var queue: [NSView] = [column]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let table = view as? NSTableView { return table }
            queue.append(contentsOf: view.subviews)
        }
        return nil
    }

    /// The scroll views of the content column that are on screen: between the sidebar and the map, with their frame and what they scroll.
    static func contentScrollViews(_ h: Window2Harness) -> [(frame: CGRect, document: CGFloat)] {
        let right = h.detailFrame.minX, left = h.sidebarWidth + 100
        return h.views.compactMap { view -> (CGRect, CGFloat)? in
            guard let scroll = view as? NSScrollView, let doc = scroll.documentView else { return nil }
            let frame = h.frame(of: scroll)
            return frame.maxX > left && frame.maxX <= right + 1 ? (frame, doc.frame.height) : nil
        }
    }

    static func contentIsDrawn(_ h: Window2Harness) -> Bool { contentScrollViews(h).contains { $0.frame.height > 200 && $0.document > 200 } }

    static func describe(_ h: Window2Harness) -> String {
        "sidebar \(Int(h.sidebarWidth)), content \(Int(h.contentWidth)), map \(Int(h.detailFrame.width)); content scroll views \(contentScrollViews(h).map { "\(Int($0.frame.width))x\(Int($0.frame.height)) doc \(Int($0.document))" })"
    }

    @Test func theColumnsAreTheSidebarTheTripAndTheMap() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "home"])
        #expect(await h.wait { h.sidebarWidth == Window2Layout.sidebar.ideal }, "\(Self.describe(h))")
        #expect(h.splits.first?.arrangedSubviews.count == 3, "sidebar, content column, map")
        #expect(h.contentWidth == 0, "no trip open: the column is 0 wide and the map has the window beside the sidebar")
        #expect(h.shell.sidebarSelection == nil)
        let trip = try #require(h.shell.models.library.trips.first { $0.name == "Canyon Country" } ?? h.shell.models.library.trips.first).id
        h.shell.select(.trip(trip))
        #expect(await h.wait { h.contentWidth == Window2Layout.content.ideal }, "choosing a trip in the sidebar opens its column: \(Self.describe(h))")
        #expect(abs(h.detailFrame.width - (Self.full.width - h.sidebarWidth - h.contentWidth)) <= 2, "the map is what the two columns leave: \(h.detailFrame.width)")
    }

    @Test func aTripIsSelectedThenItsDayThenAStopAndBackReturnsToTheDay() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "home"])
        let trip = try #require(h.shell.models.library.trips.first { $0.name == "Canyon Country" } ?? h.shell.models.library.trips.first).id
        #expect(await h.wait { h.sidebarWidth > 0 })
        let before = Self.sidebarTable(h)?.numberOfRows ?? 0

        // The trip: its overview in the content column, its row selected, its days listed under it.
        h.shell.select(.trip(trip))
        #expect(await h.wait { Self.contentIsDrawn(h) }, "the trip's page is drawn in the content column: \(Self.describe(h))")
        let table = try #require(Self.sidebarTable(h))
        let dayCount = try #require(h.shell.models.library.trips.first { $0.id == trip }).dayCount
        #expect(await h.wait { table.numberOfRows == before + dayCount }, "the open trip lists its \(dayCount) days under it: \(table.numberOfRows) rows, was \(before)")
        let tripRow = table.selectedRow
        #expect(tripRow >= 0, "the trip's row is the selected one")
        #expect(h.window.title == h.shell.models.library.trips.first { $0.id == trip }?.name, "the window's title is the trip")
        let subtitle = h.window.subtitle
        #expect(subtitle.contains("days"), "the subtitle carries the days: \"\(subtitle)\"")
        #expect(h.shell.tripPage == .overview)

        // A day: the day's row is the selected one and the column shows the day's page.
        h.shell.select(.day(trip: trip, day: 2))
        #expect(await h.wait { table.selectedRow == tripRow + 3 }, "day 3 is selected, three rows under the trip: row \(table.selectedRow), trip at \(tripRow)")
        #expect(h.shell.tripPage == .day && h.shell.models.buildModel(for: trip).selectedDay == 2)
        #expect(await h.wait { Self.contentIsDrawn(h) }, "the day's page is drawn: \(Self.describe(h))")

        // A stop: pushed in the content column's own stack; the sidebar keeps the day selected and the map keeps its column.
        let stop = try #require(h.shell.models.buildModel(for: trip).stops.first { _ in true }).id
        h.shell.models.selectStop(trip: trip, stop: stop)
        #expect(await h.wait { h.navigator.split.inspector.last == .stop(trip: trip, stop: stop) })
        #expect(await h.wait { Self.contentIsDrawn(h) }, "the stop's page is drawn in the column: \(Self.describe(h))")
        #expect(table.selectedRow == tripRow + 3, "the sidebar still shows day 3")
        #expect(h.contentWidth == Window2Layout.content.ideal && h.sidebarWidth == Window2Layout.sidebar.ideal, "no column moved: \(Self.describe(h))")
        #expect(h.maps.count == 1, "one map")

        // Back: the day's page again, the trip still open.
        h.navigator.back(from: .stop(trip: trip, stop: stop))
        #expect(await h.wait { h.navigator.split.inspector.isEmpty && Self.contentIsDrawn(h) }, "Back is the day's page: \(Self.describe(h))")
        #expect(h.shell.tripPage == .day && h.navigator.split.trip == trip)
        #expect(table.selectedRow == tripRow + 3)

        // The trip's row again: the overview.
        h.shell.select(.trip(trip))
        #expect(await h.wait { table.selectedRow == tripRow && h.shell.tripPage == .overview }, "the overview: row \(table.selectedRow)")
        #expect(await h.wait { Self.contentIsDrawn(h) })
    }

    @Test func aTripOpenedAtLaunchOnADayShowsThatDaySelected() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "trip", "-IterTripDay", "2"])
        #expect(await h.wait { h.contentWidth == Window2Layout.content.ideal })
        let trip = try #require(h.navigator.split.trip)
        #expect(h.shell.tripPage == .day && h.shell.sidebarSelection == .day(trip: trip, day: 1))
        let table = try #require(Self.sidebarTable(h))
        #expect(await h.wait { table.selectedRow > 0 }, "day 2's row is selected from the first frame: row \(table.selectedRow)")
        #expect(await h.wait { Self.contentIsDrawn(h) }, "\(Self.describe(h))")
    }

    @Test func aTripOpenedAtLaunchOnAStopPushesItOverItsDay() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "trip", "-IterOpenStop", "3"])
        #expect(await h.wait { h.contentWidth == Window2Layout.content.ideal })
        let trip = try #require(h.navigator.split.trip)
        let stop = try #require(h.shell.models.buildModel(for: trip).stops.dropFirst(2).first).id
        #expect(h.navigator.split.inspector == [.stop(trip: trip, stop: stop)])
        #expect(await h.wait { Self.contentIsDrawn(h) }, "\(Self.describe(h))")
        #expect(h.shell.tripPage == .day)
    }

    /// Evidence for a person to open, not a pixel comparison: the whole window drawn offscreen at 1280x820 with the Montana Loop open on Day 2 and with no trip open, to build/c5/ (untracked).
    /// The map draws blank offscreen; the sidebar's glass is a flat fill. What the picture is for is the columns: what is in each and where.
    @Test func theWindowIsDrawnOffscreenWithTheMontanaLoopOnDay2AndWithNoTripOpen() async throws {
        for (name, switches) in [("columns-montana-day2", ["-IterPanel", "trip", "-IterTripDay", "2"]), ("columns-no-trip", ["-IterPanel", "home"])] {
            let (app, shell) = try Window2Harness.make(switches, montana: true)
            let image = try await Snapshot.renderImage(MainWindow2(app: app, shell: shell), appearance: .light, size: Self.full, settle: .seconds(2), chrome: .titled)
            let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try data.write(to: try Shell2SettingsPictureTests.folder().appendingPathComponent("\(name).png"))
        }
    }

    /// A day page's Add Price (a drive row's, the day's): the overview, with the stop popped and the Fuel box asked for, which the overview takes once the trip's figures are there.
    @Test func anAddPriceOnADayPageShowsTheOverviewAtItsFuelBox() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "trip", "-IterTripDay", "2", "-IterOpenStop", "3"])
        let trip = try #require(h.navigator.split.trip)
        #expect(await h.wait { Self.contentIsDrawn(h) }, "\(Self.describe(h))")
        #expect(!h.navigator.split.inspector.isEmpty, "a stop is pushed over the day")
        h.navigator.addPrice(trip: trip)
        #expect(await h.wait { h.shell.tripPage == .overview && h.navigator.split.inspector.isEmpty }, "the overview, the stop popped")
        #expect(await h.wait(30) { !h.shell.column.wantsPrice }, "the overview scrolled to its Fuel box and took the request")
        #expect(await h.wait { Self.contentIsDrawn(h) }, "\(Self.describe(h))")
    }

    /// The Vehicle row's pop-up is taken when `-IterPanel vehicle` asks for it, and presents while the window is not key (the picture tool never makes it key: a popover is a window of its own, which a
    /// picture of the main window does not hold).
    @Test func thePopupOfTheVehicleRowPresentsInAWindowThatIsNotKey() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "vehicle"])
        #expect(!h.window.isKeyWindow, "the stage: the hosted window is never key")
        #expect(await h.wait(15) { h.shell.tripPage == .overview && !h.shell.column.wantsVehicle }, "the overview took the request for the pop-up")
        let isPopover: @MainActor (NSWindow) -> Bool = { "\(type(of: $0))".contains("Popover") }
        let presented = await h.wait(15) { NSApp.windows.contains(where: isPopover) }
        print("probe[popover] windows: \(NSApp.windows.map { "\(type(of: $0)) visible \($0.isVisible) key \($0.isKeyWindow)" })")
        #expect(presented, "a pop-up window is up with the hosted window not key: \(NSApp.windows.map { "\(type(of: $0))" })")
    }

    @Test func theToolbarHasTripSettingsAndOpeningItShowsTheSheet() async throws {
        let h = try Window2Harness(Self.full, ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        #expect(await h.wait { h.toolbarLabels.contains("Trip Settings") }, "the labelled button: \(h.toolbarLabels)")
        let open = try #require(Shell2Commands.tripSettings(for: h.shell), "a trip is open in a container with a costs store")
        open()
        #expect(h.navigator.panelSheet == .tripSettings(tripID: trip))
        #expect(await h.wait { h.window.attachedSheet != nil }, "the sheet is on the window")
    }
}
