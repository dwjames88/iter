#if os(macOS)
import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterScreens
@testable import IterShell

/// The Mac's sidebar list (REVIEW-12 section C) drawn in a plain AppKit window: the Library as the system's sidebar `List`, a trip opening to its days. What is read is AppKit's: the table's rows
/// and the scroll view's frame, the way `SidebarPushedLevelTests` reads a pushed level.
@MainActor
@Suite("Sidebar library (Mac)", .serialized, .timeLimit(.minutes(6))) struct SidebarLibraryTests {
    private final class HiddenWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    struct Host: View {
        let shell: Shell2
        var body: some View {
            SidebarLibrary(models: shell.models, selection: Binding(get: { shell.sidebarSelection }, set: { shell.select($0) }))
                .frame(width: 260, height: 700)
        }
    }

    struct Found { var rows: Int; var shownHeight: CGFloat; var selected: Int }

    /// The sidebar's table after `change`, once SwiftUI has laid out (counted turns).
    static func read(_ shell: Shell2, after change: (() -> Void)? = nil) async -> Found {
        _ = NSApplication.shared
        let window = HiddenWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(shell: shell))
        window.setFrame(NSRect(x: -30_000, y: -30_000, width: 260, height: 700), display: false)
        window.orderBack(nil)
        defer { window.orderOut(nil); window.close() }
        let host = window.contentView!
        func settle() async { for _ in 0..<80 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(10)) } }
        await settle()
        if let change { change(); await settle() }
        var table: NSTableView?
        var queue: [NSView] = [host]
        while !queue.isEmpty { let v = queue.removeFirst(); if let t = v as? NSTableView { table = t; break }; queue.append(contentsOf: v.subviews) }
        guard let table else { return Found(rows: 0, shownHeight: 0, selected: -1) }
        let shown: NSView = table.enclosingScrollView ?? table
        return Found(rows: table.numberOfRows, shownHeight: host.convert(shown.bounds, from: shown).height, selected: table.selectedRow)
    }

    @Test func theLibraryIsASystemListWithRowsAndAHeight() async throws {
        let shell = try ShellFixture.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }
        let found = await Self.read(shell)
        #expect(found.rows > 3, "Trips, Saved Places and their rows: \(found)")
        #expect(found.shownHeight > 300, "the list has the column to itself: \(found)")
        #expect(found.selected == -1, "nothing is selected with no trip open: \(found)")
    }

    @Test func anOpenTripOpensToItsDaysAndTheSidebarHighlightsIt() async throws {
        let shell = try ShellFixture.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }
        let before = await Self.read(shell)
        let trip = try #require(shell.models.library.trips.first { $0.name == "Canyon Country" } ?? shell.models.library.trips.first)
        let days = trip.dayCount
        let after = await Self.read(shell) { shell.select(.trip(trip.id)) }
        #expect(after.rows == before.rows + days, "one row for each day under the open trip: \(before) then \(after)")
        #expect(after.selected >= 0, "the trip's row is the selected one: \(after)")
    }

    @Test func aChosenDayIsTheSelectedRow() async throws {
        let shell = try ShellFixture.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }
        let trip = try #require(shell.models.library.trips.first { $0.name == "Canyon Country" } ?? shell.models.library.trips.first)
        let overview = await Self.read(shell) { shell.select(.trip(trip.id)) }
        let day = await Self.read(shell) { shell.select(.day(trip: trip.id, day: 2)) }
        #expect(day.rows == overview.rows, "the days stay listed: \(overview) then \(day)")
        #expect(day.selected == overview.selected + 3, "the third day is three rows under the trip: \(overview) then \(day)")
    }

    @Test func aTripOpenedAtLaunchShowsItsDaysFromTheFirstDraw() async throws {
        let shell = try ShellFixture.shell(["-IterPanel", "trip", "-IterTripDay", "2"])
        defer { shell.navigator.closeTrip() }
        let found = await Self.read(shell)
        let trip = try #require(shell.navigator.split.trip)
        let row = try #require(shell.models.library.trips.first { $0.id == trip })
        let home = await Self.read(try ShellFixture.shell(["-IterPanel", "home"]))
        #expect(found.rows == home.rows + row.dayCount, "the days are listed: \(home) then \(found)")
        #expect(found.selected > 0, "and day 2 is selected: \(found)")
    }
}
#endif
