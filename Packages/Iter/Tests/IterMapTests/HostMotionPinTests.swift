import CoreGraphics
import Foundation
import Testing
@testable import IterMap

/// IterMapTests whole failed on the candidate (twice) and once on my own head: `CameraResizeHostTests.aResizeIsNotTheUsersMoveAnd…`, "Mac,
/// wider: 281 pt to spare and the next zoom bucket would have fit". The pictures were the old zoom, centred in the new room: the fit had
/// been sent as an animation and measured on its way. Cause: the host fixture runs the camera unanimated by setting a process-wide switch
/// (`PlatformAccessibility.reduceMotionOverride`) when a `Host` is made and clearing it when one closes. Part 1's resize tests are `async`
/// and suspend while their host is open; the suites run side by side, so another test's host made and closed in those gaps cleared the
/// switch under them, and the rest of the test ran with the system's Reduce Motion (off here): animated. Alone the suite passes, whole it
/// depends on who runs in the gaps.
@MainActor
@Suite(.serialized) struct HostMotionPinTests {
    typealias Host = CameraFramingHostTests.Host
    let base = CameraFramingHostTests()

    func host() -> Host { Host(size: base.mac, insets: base.macInsets(inspector: 440)) }

    @Test func aHostThatClosesLeavesTheMapsOfTheHostsStillOpenUnanimated() {
        let first = host()
        #expect(PlatformAccessibility.reduceMotionOverride == true)
        let second = host()
        second.close()
        #expect(PlatformAccessibility.reduceMotionOverride == true, "the first host is still open: its commands must still run unanimated")
        first.close()
        #expect(PlatformAccessibility.reduceMotionOverride == nil, "the last one out gives the system's setting back")
    }

    @Test func aHostClosedTwiceIsCountedOnce() {
        let first = host(), second = host()
        second.close()
        second.close()
        #expect(PlatformAccessibility.reduceMotionOverride == true, "a second close of the same host does not take the first one's claim")
        first.close()
        #expect(PlatformAccessibility.reduceMotionOverride == nil)
    }

    @Test func aTestThatPinsWithoutAHostIsCountedWithTheHosts() {
        MotionPin.hold()
        let open = host()
        open.close()
        #expect(PlatformAccessibility.reduceMotionOverride == true, "a pin held by a test outlives a host that closes")
        MotionPin.release()
        #expect(PlatformAccessibility.reduceMotionOverride == nil)
    }
}
