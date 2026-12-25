import CoreGraphics
import Foundation
import IterModel
import Testing
@testable import IterFeatures

/// The map's follow-up: a selected pin is "visible" only as a whole picture inside the framing area with 8 pt to spare (3.6 rules 3 to
/// 5); a fit is a `CameraFit` the host solves against the pictures, leaving 40 pt all round (`CameraFramingHostTests`); a command sent before the map can run
/// it is held and then sent; and a framing is applied again when the framing area changes, until the user moves the map (C2).
@MainActor
@Suite struct MapSessionFramingTests {
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
    static let region = GeoRegion(center: moab, latitudeDelta: 0.391, longitudeDelta: 0.25)
    static let viewport = MapViewport(width: 400, height: 800)
    /// The sheet at its small detent under the map, the status bar over it, and the control column on the right: the framing area is
    /// x 16 to 330 and y 60 to 500.
    static let framing = MapEdgeInsets(top: 60, leading: 16, bottom: 300, trailing: 70)

    func laidOut() -> MapSession {
        let s = MapSession()
        s.viewportChanged(Self.viewport)
        s.setInsets(MapInsets(mark: MapEdgeInsets(bottom: 104), framing: Self.framing))
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false))
        return s
    }

    /// The coordinate `x`, `y` points from the view's top-leading corner.
    func at(_ x: Double, _ y: Double) -> Coordinate {
        MapProjection(region: Self.region, viewport: Self.viewport).coordinate(at: CGPoint(x: x, y: y))
    }

    func result(_ c: Coordinate, rank: Int = 1) -> ResultPin {
        ResultPin(placeID: UUID(), coordinate: c, name: "P", rank: rank, score: 50, window: .goldenEvening)
    }

    // MARK: A selected pin needs its whole picture inside

    @Test func aSelectedPinMustBeInsideWithTheRoomToSpare() {
        // A pan asks for 8 pt; the 40 pt a fit leaves is not what "visible" means (the pin at 97 is in, though 97 is under 88 + 40).
        #expect(MapPicture.spare == 8 && MapPicture.fitRoom == 40)
        let s = laidOut()
        let id = UUID()
        // The selected footprint's trailing room is 88: 8 more makes 96, so a pin 90 from the framing's right edge is panned.
        s.layers.results = [ResultPin(placeID: id, coordinate: at(330 - 90, 250), name: "P", rank: 1, score: 50, window: .goldenEvening)]
        s.select(.place(id), from: .map)
        #expect(s.command?.reason == .pinTapped)
        let s2 = laidOut()
        s2.layers.results = [ResultPin(placeID: id, coordinate: at(330 - 97, 250), name: "P", rank: 1, score: 50, window: .goldenEvening)]
        s2.select(.place(id), from: .map)
        #expect(s2.command == nil)
    }

    // MARK: The fits ask for pictures

    @Test func aSearchAsksForTheResultsPicturesAndFramesThemWhereverTheyAre() async throws {
        let s = laidOut()
        s.framingSettleInterval = .milliseconds(20)
        let a = at(100, 200), b = at(200, 300)   // both inside the framing area already
        s.layers.results = [result(a), result(b, rank: 2)]
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        #expect(s.command?.reason == .searchSubmitted)
        guard case .fit(let fit)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(fit.pictures == [a, b] && fit.points.isEmpty, "the pictures of the results, which the host measures as drawn")
        #expect(!fit.onlyIfNeeded, "rule 2: always, visible already or not")
    }

    @Test func openingATripAsksForEveryStopsPictureAndEveryLegsRoad() throws {
        let s = laidOut()
        s.layers.trip = trip()
        s.tripOpened()
        guard case .fit(let fit)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(fit.pictures == s.layers.trip!.stops.map(\.coordinate))
        #expect(fit.points == s.layers.trip!.legs.flatMap(\.path))
        #expect(!fit.onlyIfNeeded, "rule 6 frames the trip once, whatever is on screen")
    }

    @Test func choosingADayAsksForItsStopsAndOnlyIfTheyAreNotInsideAlready() throws {
        let s = laidOut()
        s.layers.trip = trip()
        s.tripDayChosen(0)
        guard case .fit(let fit)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(fit.onlyIfNeeded && fit.pictures == s.layers.trip!.stops.map(\.coordinate))
    }

    @Test func aLegAsksForTheStopsAtItsEndsAndItsRoad() throws {
        let s = laidOut()
        var t = trip()
        t.legs[0].fromStopID = t.stops[0].stopID
        t.legs[0].toStopID = t.stops[1].stopID
        s.layers.trip = t
        s.legChosen("0")
        guard case .fit(let fit)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(fit.pictures == [t.stops[0].coordinate, t.stops[1].coordinate] && fit.points == t.legs[0].path)
    }

    // MARK: C7: a search frames its results, once

    /// A session with a search's results arriving one at a time: `arrive` adds a result and makes the shells' call. Nothing is framed
    /// until the results have held still for the settle, which these tests make long enough to be clear of the gaps between results.
    func searching(settle: Duration = .milliseconds(300)) -> MapSession {
        let s = laidOut()
        s.framingSettleInterval = settle
        return s
    }

    func arrive(_ s: MapSession, _ c: Coordinate) {
        s.layers.results.append(result(c, rank: s.layers.results.count + 1))
        s.searchSubmitted(search: 1)
    }

    func framedPictures(_ command: CameraCommand?) -> [Coordinate] {
        if case .fit(let fit)? = command?.action { fit.pictures } else { [] }
    }

    @Test func twoResultsArrivingOneAfterTheOtherGiveOneMoveFramingBoth() async throws {
        let s = searching()
        let a = at(100, 200), b = at(200, 300)
        arrive(s, a)
        try await Task.sleep(for: .milliseconds(160))   // the second result, as in the shells' trace
        #expect(s.command == nil, "the first result alone is not framed: the results have not held still")
        arrive(s, b)
        #expect(s.command == nil)
        await s.framingSettled()
        let move = try #require(s.command)
        #expect(move.serial == 1 && s.releasedCommands == [move], "one move, not two")
        #expect(move.reason == .searchSubmitted && framedPictures(move) == [a, b], "and it frames both")
    }

    @Test func aThirdResultAfterTheMoveIsASecondMoveFramingThree() async throws {
        let s = searching(settle: .milliseconds(30))
        let a = at(100, 200), b = at(200, 300), c = at(250, 100)
        arrive(s, a)
        arrive(s, b)
        await s.framingSettled()
        let first = try #require(s.command)
        #expect(framedPictures(first) == [a, b])
        arrive(s, c)   // while the framing holds: a later change to the results frames again, after the same settle
        #expect(s.command == first)
        await s.framingSettled()
        #expect(s.command?.serial == first.serial + 1 && framedPictures(s.command) == [a, b, c])
        await s.framingSettled()
        #expect(s.command?.serial == first.serial + 1, "and no more")
    }

    @Test func aChangeOfTheFramingAreaWhileTheResultsWaitIsStillOneMoveInTheNewArea() async throws {
        let s = searching(settle: .milliseconds(60))
        arrive(s, at(100, 200))
        s.setInsets(inset(bottom: 400))
        await s.framingSettled()
        #expect(s.command?.serial == 1 && s.releasedCommands.count == 1)
    }

    @Test func theSameResultsAgainWhileTheFramingHoldsSendNothing() async throws {
        // Back from a place card to a results list that is framed.
        let s = searching(settle: .milliseconds(30))
        arrive(s, at(100, 200))
        arrive(s, at(200, 300))
        await s.framingSettled()
        let framed = try #require(s.command)
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        #expect(s.command == framed)
    }

    @Test func aResultThatArrivesAfterTheUsersGestureMovesNothing() async throws {
        let s = searching(settle: .milliseconds(30))
        arrive(s, at(100, 200))
        arrive(s, at(200, 300))
        await s.framingSettled()
        let framed = try #require(s.command)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        arrive(s, at(250, 100))   // the same search's late result: it adds to what was framed
        await s.framingSettled()
        #expect(s.command == framed, "the map is where the user put it")
    }

    @Test func aGestureWhileTheResultsWaitDropsTheMoveAndALateResultStillMovesNothing() async throws {
        let s = searching(settle: .milliseconds(60))
        arrive(s, at(100, 200))
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        await s.framingSettled()
        #expect(s.command == nil)
        arrive(s, at(200, 300))
        await s.framingSettled()
        #expect(s.command == nil)
    }

    @Test func afterAGestureAnotherSearchOrANarrowerOneFramesAgain() async throws {
        let s = searching(settle: .milliseconds(30))
        let a = at(100, 200), b = at(200, 300)
        arrive(s, a)
        arrive(s, b)
        await s.framingSettled()
        let first = try #require(s.command)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        // Another search: results that do not hold the ones framed.
        let d = at(150, 150), e = at(60, 400)
        s.layers.results = [result(d), result(e, rank: 2)]
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        #expect(s.command?.serial == first.serial + 1 && framedPictures(s.command) == [d, e])
        // A filter that narrowed the results: a subset is not a late result either.
        let second = try #require(s.command)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        s.layers.results = [result(d)]
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        #expect(s.command?.serial == second.serial + 1 && framedPictures(s.command) == [d])
    }

    @Test func noResultsFrameNothingAndForgetWhatWasFramed() async throws {
        let s = searching(settle: .milliseconds(30))
        let a = at(100, 200), b = at(200, 300)
        arrive(s, a)
        arrive(s, b)
        await s.framingSettled()
        let first = try #require(s.command)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        s.layers.results = []
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        #expect(s.command == first, "nothing to frame")
        // Nothing is remembered now, so results that contain the old ones are a search of their own.
        s.layers.results = [result(a), result(b, rank: 2), result(at(250, 100), rank: 3)]
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        #expect(s.command?.serial == first.serial + 1 && framedPictures(s.command).count == 3)
    }

    @Test func aSearchWhoseResultsAreAlreadyInsideTheFramingAreaStillAsksForTheFit() async throws {
        let s = searching(settle: .milliseconds(20))
        s.layers.results = [result(at(150, 250)), result(at(170, 270), rank: 2)]
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        guard case .fit(let fit)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(!fit.onlyIfNeeded)
    }

    @Test func aSearchAfterATripWasFramedFramesItsResults() async throws {
        // A results framing does not hold once a trip has been framed over it: the next call is a search of its own.
        let s = searching(settle: .milliseconds(30))
        arrive(s, at(100, 200))
        await s.framingSettled()
        s.layers.trip = trip()
        s.tripOpened()
        await s.framingSettled()
        let tripFit = try #require(s.command)
        #expect(tripFit.reason == .tripOpened)
        s.layers.results = [result(at(300, 300))]
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        #expect(s.command?.reason == .searchSubmitted && s.command?.serial == tripFit.serial + 1)
    }

    // MARK: F6: a command waits for a map that can run it

    func trip() -> TripLayer {
        let id = UUID()
        let a = StopPin(tripID: id, stopID: UUID(), coordinate: Self.moab, name: "A", number: 1, day: 0)
        let b = StopPin(tripID: id, stopID: UUID(), coordinate: Coordinate(latitude: 38.62, longitude: -109.52), name: "B", number: 2, day: 0)
        return TripLayer(tripID: id, activeDay: 0, stops: [a, b], legs: [LegValue(id: "0", day: 0, path: [a.coordinate, b.coordinate], durationText: "9 min")])
    }

    @Test func aFitSentBeforeTheFirstLayoutLandsAfterIt() throws {
        let s = MapSession()
        s.layers.trip = trip()
        s.tripOpened()
        #expect(s.command == nil && s.releasedCommands.isEmpty && !s.isMapReady, "nothing can run before the map has a size")
        s.viewportChanged(Self.viewport)
        #expect(s.command == nil, "a size is not enough: the insets decide where the trip is framed")
        s.setInsets(MapInsets(mark: .zero, framing: Self.framing))
        #expect(s.isMapReady)
        let command = try #require(s.command)
        #expect(command.reason == .tripOpened)
        guard case .fit(let fit) = command.action else { Issue.record("expected a fit"); return }
        #expect(fit.pictures == s.layers.trip!.stops.map(\.coordinate))
        #expect(s.releasedCommands == [command])
    }

    @Test func theInsetsFirstAndThenTheSizeAlsoReleases() throws {
        let s = MapSession()
        s.layers.trip = trip()
        s.tripOpened()
        s.setInsets(MapInsets(mark: .zero, framing: Self.framing))
        #expect(s.command == nil)
        s.viewportChanged(Self.viewport)
        #expect(s.command?.reason == .tripOpened)
    }

    @Test func noInsetsAtAllIsDeclaredWithZeroInsets() {
        // A map with nothing over it still says so: `setInsets(.zero)` is the declaration, and it releases.
        let s = MapSession()
        s.firstLaunch(storedRegion: Self.region, userLocation: nil)
        s.viewportChanged(Self.viewport)
        #expect(s.command == nil)
        s.setInsets(.zero)
        #expect(s.command?.reason == .firstLaunch)
    }

    @Test func aSecondCommandOfTheSameReasonSentMeanwhileReplacesTheFirst() throws {
        let s = MapSession()
        let first = trip()
        s.layers.trip = first
        s.tripOpened()
        var second = trip()
        second.stops[1].coordinate = Coordinate(latitude: 38.9, longitude: -109.2)
        s.layers.trip = second
        s.tripOpened()
        s.viewportChanged(Self.viewport)
        s.setInsets(MapInsets(mark: .zero, framing: Self.framing))
        #expect(s.releasedCommands.count == 1, "the first was replaced, not run as well")
        guard case .fit(let fit)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(fit.pictures.contains(Coordinate(latitude: 38.9, longitude: -109.2)), "it is the second command that runs")
    }

    @Test func zoomsSentMeanwhileCollapseToTheLatest() {
        let s = MapSession()
        s.zoomIn()
        s.zoomOut()
        s.viewportChanged(Self.viewport)
        s.setInsets(.zero)
        #expect(s.releasedCommands.map(\.action) == [.zoom(distanceFactor: 2)])
    }

    @Test func commandsOfDifferentReasonsAreReleasedInOrderAndAWholeCameraCommandUndoesTheEarlierOnes() {
        let s = MapSession()
        s.firstLaunch(storedRegion: Self.region, userLocation: nil)   // a whole camera
        s.zoomIn()                                                    // relative to a camera a later fit replaces
        s.layers.trip = trip()
        s.tripOpened()                                                // a whole camera
        s.rotate(to: 90)                                              // relative: kept, after the fit
        s.viewportChanged(Self.viewport)
        s.setInsets(.zero)
        #expect(s.releasedCommands.map(\.reason) == [.tripOpened, .viewCommand])
        #expect(s.releasedCommands.map(\.serial) == s.releasedCommands.map(\.serial).sorted())
        #expect(s.command == s.releasedCommands.last)
    }

    @Test func onceTheMapIsReadyACommandGoesStraightOut() {
        let s = laidOut()
        s.zoomIn()
        #expect(s.command?.action == .zoom(distanceFactor: 0.5))
        #expect(s.releasedCommands == [s.command!])
    }

    // MARK: C2: a framing holds until the user moves the map

    /// A session with a trip framed, that waits `settle` for the framing area to hold still.
    func framed(settle: Duration = .milliseconds(30)) -> MapSession {
        let s = laidOut()
        s.framingSettleInterval = settle
        s.layers.trip = trip()
        s.tripOpened()
        // The host ran the fit and the map settled on it, which says so with the fit's serial (`CameraChange.commandSerial`): the framing is
        // applied and no longer on its way. (Without it the fit is still on its way, which is the case `MapSessionOnItsWayTests` pins.)
        if let fit = s.command { s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false, commandSerial: fit.serial)) }
        return s
    }

    func inset(bottom: Double) -> MapInsets { MapInsets(mark: .zero, framing: MapEdgeInsets(top: 60, leading: 16, bottom: bottom, trailing: 70)) }

    @Test func aDragThroughTwentyInsetsMovesTheCameraOnceAfterTheAreaHoldsStill() async throws {
        let s = framed()
        let first = try #require(s.command)
        for i in 1...20 { s.setInsets(inset(bottom: 300 + Double(i) * 8)) }   // the sheet's top, followed every few points
        #expect(s.command == first, "nothing moves while the area is still changing")
        await s.framingSettled()
        let again = try #require(s.command)
        #expect(again.serial == first.serial + 1, "one command, not twenty")
        #expect(again.reason == .tripOpened && again.action == first.action, "the same framing, now against the new area")
        await s.framingSettled()
        #expect(s.command == again, "and no more")
    }

    @Test func aNewFramingReplacesTheOldOne() async throws {
        let s = framed()
        s.layers.results = [result(at(100, 200))]
        s.searchSubmitted(search: 1)
        await s.framingSettled()
        let search = try #require(s.command)
        s.setInsets(inset(bottom: 400))
        await s.framingSettled()
        #expect(s.command?.reason == .searchSubmitted && s.command?.action == search.action && s.command?.serial == search.serial + 1)
    }

    @Test func theUsersOwnGestureEndsTheFraming() async throws {
        let s = framed()
        let first = try #require(s.command)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        s.setInsets(inset(bottom: 400))
        await s.framingSettled()
        #expect(s.command == first, "the user moved the map: no change of the area moves it back")
        // A new framing command is a new framing.
        s.tripOpened()
        s.setInsets(inset(bottom: 300))
        await s.framingSettled()
        #expect(s.command?.reason == .tripOpened && s.command?.serial == first.serial + 2)
    }

    @Test func aGestureDuringTheWaitCancelsIt() async throws {
        let s = framed()
        let first = try #require(s.command)
        s.setInsets(inset(bottom: 400))
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        await s.framingSettled()
        #expect(s.command == first)
    }

    @Test func anotherCommandThatMovesTheCameraEndsTheFraming() async throws {
        let s = framed()
        s.zoomIn()
        let zoom = try #require(s.command)
        s.setInsets(inset(bottom: 400))
        await s.framingSettled()
        #expect(s.command == zoom, "the zoom moved the camera off the framing")
    }

    @Test func theFirstLaunchCameraFramesNothingAndIsNeverAppliedAgain() async throws {
        let s = laidOut()
        s.framingSettleInterval = .milliseconds(30)
        s.firstLaunch(storedRegion: nil, userLocation: Self.moab)
        let launch = try #require(s.command)
        s.setInsets(inset(bottom: 400))
        await s.framingSettled()
        #expect(s.command == launch, "dragging the sheet on Home with nothing shown leaves the map alone (3.6)")
    }

    @Test func nothingFramedAndNothingSelectedMovesNothingWhenTheSheetIsDragged() async throws {
        let s = laidOut()
        s.framingSettleInterval = .milliseconds(30)
        s.setInsets(inset(bottom: 480))
        await s.framingSettled()
        #expect(s.command == nil)
    }

    @Test func aSelectedPinIsRevealedByAPanAndNeverRefitted() async throws {
        let s = framed()
        let stop = s.layers.trip!.stops[0]
        s.select(.stop(tripID: stop.tripID, stopID: stop.stopID), from: .map)
        let before = s.command
        s.setInsets(inset(bottom: 640))   // the sheet rises over the stop
        #expect(s.command?.reason == .panelChanged, "rule 5, at once")
        guard case .setCenter? = s.command?.action else { Issue.record("a pan, never a zoom or a fit"); return }
        let pan = s.command
        await s.framingSettled()
        #expect(s.command == pan && s.command != before, "and the framing is not applied on top of it")
    }

    @Test func aFramingOfWhatIsNoLongerShownIsDropped() async throws {
        let s = framed()
        let first = try #require(s.command)
        s.layers.trip = nil   // the trip was closed
        s.setInsets(inset(bottom: 400))
        await s.framingSettled()
        #expect(s.command == first)
    }

    @Test func aFramingAreaTooSmallToFrameAnythingDefersTheFitUntilItIsUsable() throws {
        let s = laidOut()
        // The sheet pulled to large with no area kept for it: 60 high.
        s.setInsets(inset(bottom: 800 - 60 - 60))
        #expect(!s.isFramingAreaUsable)
        s.layers.trip = trip()
        s.tripOpened()
        #expect(s.command == nil && s.releasedCommands.isEmpty, "held, not run into 60 pt")
        s.zoomIn()
        #expect(s.command?.reason == .viewCommand, "only the fit waits")
        s.setInsets(inset(bottom: 300))
        #expect(s.isFramingAreaUsable)
        #expect(s.command?.reason == .tripOpened, "applied to the area as soon as it is usable")
    }

    @Test func theLeastUsableAreaIsOneHundredAndTwentyPointsEachWay() {
        let s = laidOut()
        s.setInsets(MapInsets(mark: .zero, framing: MapEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 400 - 119)))
        #expect(!s.isFramingAreaUsable, "119 wide")
        s.setInsets(MapInsets(mark: .zero, framing: MapEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 400 - 120)))
        #expect(s.isFramingAreaUsable, "120 wide, 800 high")
        s.setInsets(MapInsets(mark: .zero, framing: MapEdgeInsets(top: 0, leading: 0, bottom: 800 - 119, trailing: 0)))
        #expect(!s.isFramingAreaUsable, "119 high")
    }

    @Test func theMapBeingResizedAppliesTheFramingAgainToo() async throws {
        let s = framed()
        let first = try #require(s.command)
        s.viewportChanged(MapViewport(width: 600, height: 800))   // the window was widened
        await s.framingSettled()
        #expect(s.command?.serial == first.serial + 1 && s.command?.reason == .tripOpened)
    }

    // MARK: What the system has put over the map is covered whatever the shell passed

    @Test func theCameraFramesInsideWhatMapKitLeavesOutEvenWhenTheShellDidNotCountIt() async throws {
        // The iPad's inspector is a column in the map's safe area; its shell gives the session no inset for it.
        let s = MapSession()
        s.framingSettleInterval = .zero
        s.setInsets(MapInsets(mark: .zero, framing: MapEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 72)))
        s.viewportChanged(MapViewport(width: 1032, height: 1376, free: MapEdgeInsets(top: 102, leading: 16, bottom: 36, trailing: 472)))
        #expect(s.framingInsets == MapEdgeInsets(top: 102, leading: 16, bottom: 36, trailing: 472), "the larger of the shell's and the system's, edge by edge")
        // A shell that counts more keeps what it counts.
        s.setInsets(MapInsets(mark: .zero, framing: MapEdgeInsets(top: 16, leading: 340, bottom: 500, trailing: 72)))
        #expect(s.framingInsets == MapEdgeInsets(top: 102, leading: 340, bottom: 500, trailing: 472))
        // The inspector opening changes MapKit's area and no inset of the shell's: the framing is applied again all the same.
        s.layers.trip = trip()
        s.tripOpened()
        let first = try #require(s.command)
        s.viewportChanged(MapViewport(width: 1032, height: 1376, free: MapEdgeInsets(top: 102, leading: 16, bottom: 36, trailing: 72)))
        #expect(s.command?.serial == first.serial + 1 && s.command?.reason == .tripOpened)
    }
}
