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

    /// The suites run side by side, so the process's switch can be held by another suite's host at any moment: what a test can say about
    /// it is "still on while I hold a claim", and about the count, relative to where it started.
    @Test func aHostThatClosesLeavesTheMapsOfTheHostsStillOpenUnanimated() {
        let claims = MotionPin.shared.count
        let first = host()
        #expect(PlatformAccessibility.reduceMotionOverride == true)
        let second = host()
        second.close()
        #expect(PlatformAccessibility.reduceMotionOverride == true, "the first host is still open: its commands must still run unanimated")
        #expect(MotionPin.shared.count == claims + 1)
        first.close()
        #expect(MotionPin.shared.count == claims, "and its own claim goes when it closes")
    }

    @Test func aHostClosedTwiceIsCountedOnce() {
        let claims = MotionPin.shared.count
        let first = host(), second = host()
        second.close()
        second.close()
        #expect(PlatformAccessibility.reduceMotionOverride == true, "a second close of the same host does not take the first one's claim")
        #expect(MotionPin.shared.count == claims + 1)
        first.close()
        #expect(MotionPin.shared.count == claims)
    }

    @Test func aTestThatPinsWithoutAHostIsCountedWithTheHosts() {
        let claims = MotionPin.shared.count
        MotionPin.hold()
        let open = host()
        open.close()
        #expect(PlatformAccessibility.reduceMotionOverride == true, "a pin held by a test outlives a host that closes")
        #expect(MotionPin.shared.count == claims + 1)
        MotionPin.release()
        #expect(MotionPin.shared.count == claims)
    }

    /// The clearing itself, on a counter of its own: the switch goes back to the system's only when the last claim goes.
    @Test func theSwitchIsClearedOnlyWhenTheLastClaimGoes() {
        var sunk: [Bool?] = []
        let claims = MotionClaims { sunk.append($0) }
        claims.hold()
        claims.hold()
        claims.release()
        #expect(sunk == [true, true], "one claim is left: not cleared")
        claims.release()
        #expect(sunk == [true, true, nil] && claims.count == 0, "the last one out clears it")
        claims.release()
        #expect(claims.count == 0, "a release with no claim left is nothing")
    }
}
