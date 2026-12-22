#if canImport(AppKit)
import AppKit
import SwiftUI
import Testing
@testable import IterScreens

/// The first scroll view a process hosts. AppKit posts `NSScroller.preferredScrollerStyleDidChangeNotification` when the first `NSScrollView`
/// of a process is created and hands every scroll view that exists then the machine's real style, past the getter the harness replaces
/// (see `ScrollerStyleOverride.prime` in `Snapshot.swift`). On a Mac that prefers legacy scroll bars the first render of a process used to
/// get the 17 pt gutter anyway: `builder-panel-light` was 544,778 pixels off, and the first call of `ScrollerStyleTests` measured 283 pt.
///
/// THIS TEST CAN BE RED ONLY IF IT IS THE FIRST SCROLL VIEW OF ITS PROCESS, AND ONLY ON A MAC THAT PREFERS LEGACY SCROLL BARS. No test can make
/// itself first in a `swift test` process (the order is not the file's), and no test can make a machine prefer legacy: simulating it
/// (`ScrollerBehaviour.simulating`) changes what the replaced getter says, not the real style AppKit hands out. In a whole run it is a
/// plain check that a hosted scroll view reports overlay. To reproduce the old failure, on a machine whose "Show scroll bars" is "Always" or
/// that has a mouse connected (the machine note in a failed comparison reads "legacy"), run this suite alone:
///
///     cd Packages/Iter && swift test -j 2 --filter 'IterScreensTests\.ScrollerFirstRenderTests'
///
/// or `ScrollerStyleTests` alone, or `BuilderPanelSnapshotTests/ready` alone, which is also the first render of its process.
@MainActor @Suite("Snapshot harness: the first scroll view", .serialized) struct ScrollerFirstRenderTests {
    private final class Seen: @unchecked Sendable {
        var scrollView: NSView?
        var width: CGFloat = 0
    }

    private struct ViewGrabber: NSViewRepresentable {
        let seen: Seen
        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            seen.scrollView = view
            return view
        }
        func updateNSView(_ view: NSView, context: Context) {}
    }

    private func list(_ seen: Seen) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(0..<60, id: \.self) { i in
                    HStack { Text(verbatim: "Row \(i)"); Spacer(); Text(verbatim: "\(i)") }
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background { if i == 0 { ViewGrabber(seen: seen) } }
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("canvas")).maxX } action: { if i == 0 { seen.width = $0 } }
                }
            }
        }
        .coordinateSpace(name: "canvas")
    }

    @Test func theFirstScrollViewARenderHostsIsOverlayAndKeepsTheWholeWidth() async throws {
        let seen = Seen()
        _ = try await Snapshot.image(list(seen), appearance: .light, size: CGSize(width: 300, height: 400))
        let scrollView = try #require(seen.scrollView?.enclosingScrollView, "the list's NSScrollView")
        #expect(scrollView.scrollerStyle == .overlay,
                "the scroll view the render hosted reports \(scrollView.scrollerStyle == .legacy ? "legacy" : "overlay") scrollers: AppKit's first-scroll-view style update reached it past the harness's override")
        #expect(seen.width == 300, "the list has the whole width (283 would be the 17 pt legacy gutter)")
    }
}
#endif
