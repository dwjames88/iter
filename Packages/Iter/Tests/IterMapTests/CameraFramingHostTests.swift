import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// A count of claims on a switch that is cleared when the last claim goes: the host tests' unanimated camera
/// (`PlatformAccessibility.reduceMotionOverride`, a process-wide switch). Every host and every test that wants it claims it. A test that
/// suspends while its host is open (the resize tests `await`) shares the process with other suites' hosts, which are made and closed in the
/// gaps, and a switch cleared by the first of them to close left the rest of the test animated (the candidate's whole-bundle failures,
/// `HostMotionPinTests`). The sink is a parameter so the clearing can be tested on a counter of its own.
@MainActor final class MotionClaims {
    private(set) var count = 0
    private let sink: (Bool?) -> Void

    init(sink: @escaping (Bool?) -> Void) { self.sink = sink }

    func hold() {
        count += 1
        sink(true)
    }

    func release() {
        count = max(0, count - 1)
        if count == 0 { sink(nil) }
    }
}

@MainActor enum MotionPin {
    static let shared = MotionClaims { PlatformAccessibility.reduceMotionOverride = $0 }
    static func hold() { shared.hold() }
    static func release() { shared.release() }
}

/// The camera on a real `MKMapView` in a window (never shown): where a fit lands, and what moves the camera afterwards.
///
/// A map in a window measures its camera in `MapController.visibleArea`, the view less its safe area or layout margins, which is what
/// MapKit does in the app; a map in no window ignores them. So every test hosts the map in a window and gives it the same insets the
/// shells give (`MapInsetsPolicy`): the phone's mark margin as layout margins, the Mac's sidebar, card and inspector as additional
/// safe-area insets. The framing area is the view less the session's framing insets, and a fit must put the pictures, as the map
/// draws them, inside it with `MapPicture.fitRoom` (40 pt) to spare on every side, centred, and tight (`CameraFit`). What only pans, or
/// skips a fit, keeps `MapPicture.spare` (8 pt).
@MainActor
@Suite(.serialized) struct CameraFramingHostTests {
    // MARK: Hosting

    @MainActor final class Host {
        let session = MapSession()
        let controller: MapController
        let size: CGSize
        #if canImport(UIKit)
        let window: UIWindow
        #else
        let window: NSWindow
        #endif

        /// `systemSafeArea` is the phone's own (the status bar and the home indicator), which a test window does not have.
        /// `declaresInsets` false leaves the session without its insets, as an app's is until its shell has measured the surfaces over the
        /// map: the map has a size and a camera, and no command can run yet.
        init(size: CGSize, insets: MapInsets, systemSafeArea: MapEdgeInsets = .zero, declaresInsets: Bool = true) {
            self.size = size
            MotionPin.hold()
            controller = MapController(session: session, showsUserLocation: false)
            for e in IterMapStandard.extensions() { controller.install(e) }
            #if canImport(UIKit)
            window = UIWindow(frame: CGRect(origin: .zero, size: size))
            let vc = UIViewController()
            vc.additionalSafeAreaInsets = UIEdgeInsets(top: systemSafeArea.top, left: systemSafeArea.leading, bottom: systemSafeArea.bottom, right: systemSafeArea.trailing)
            window.rootViewController = vc
            vc.view.addSubview(controller.mapView)
            controller.mapView.frame = CGRect(origin: .zero, size: size)
            window.isHidden = false
            #else
            window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = controller.mapView
            controller.mapView.frame = CGRect(origin: .zero, size: size)
            #endif
            session.framingSettleInterval = .zero
            if declaresInsets { setInsets(insets) }
            controller.sizeChanged()
            spin(0.2)
        }

        private var isClosed = false

        func close() {
            guard !isClosed else { return }
            isClosed = true
            controller.tearDown()
            MotionPin.release()
        }

        func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

        /// The shell gives the session its insets; the map applies the mark's to MapKit and lays out.
        func setInsets(_ insets: MapInsets) {
            session.setInsets(insets)
            controller.sync()
            spin(0.1)
        }

        /// Runs what the session sent and lets the map settle where it is: in a window MapKit tells the delegate, which tells the session
        /// when the camera stops, as in the app.
        func run() {
            controller.sync()
            settle()
        }

        func settle() {
            spin(0.2)
            controller.cameraMoved()
            controller.sync()
        }

        /// The user drags the map: a change MapKit reports that no command made.
        func userMovesTheMap() {
            let map = controller.mapView
            map.setCenter(CLLocationCoordinate2D(latitude: map.centerCoordinate.latitude + 0.01, longitude: map.centerCoordinate.longitude), animated: false)
            settle()
        }

        /// The framing area in the view's points.
        var area: CGRect { controller.framingArea(session) }
        /// What a fit leaves free all round, and what "visible" asks of a pin.
        var room: CGRect { area.insetBy(dx: MapPicture.fitRoom, dy: MapPicture.fitRoom) }
        var visibleRoom: CGRect { area.insetBy(dx: MapPicture.spare, dy: MapPicture.spare) }

        /// The union of the pictures of the places that cluster, as the map draws them: where its own projection puts each coordinate,
        /// less its bitmap's anchor.
        func pictures(_ include: (String) -> Bool = { _ in true }) -> CGRect {
            controller.drawnFrames(requiredOnly: false).filter { include($0.id) }.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        }

        /// `pictures`, as a fit counts them: the ink of each bitmap, not the transparent margins of a selected pin's name block.
        func inkPictures(_ include: (String) -> Bool = { _ in true }) -> CGRect {
            controller.drawnInk().filter { include($0.id) }.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        }

        func isStop(_ id: String) -> Bool { id.hasPrefix("stop:") || id.hasSuffix(":stop") || id.hasSuffix(":stopOtherDay") }
        func isResult(_ id: String) -> Bool { id.hasPrefix("result:") || id.hasSuffix(":result") }

        /// The ground one point covers, in metres, along the view's width: for "the zoom did not change".
        var metersPerPoint: Double {
            let map = controller.mapView
            let a = map.convert(CGPoint(x: 0, y: 100), toCoordinateFrom: map), b = map.convert(CGPoint(x: 100, y: 100), toCoordinateFrom: map)
            return MapKitBridge.coordinate(a).distance(to: MapKitBridge.coordinate(b)) / 100
        }
    }

    let phone = CGSize(width: 402, height: 874)
    let mac = CGSize(width: 1280, height: 820)

    /// The phone with the sheet at `sheetTop` points above the bottom edge (94 is the small detent): the status bar over the top, the
    /// home indicator under, the control column on the right.
    func phoneInsets(sheetTop: Double = 94) -> MapInsets {
        MapInsetsPolicy.phone(.init(lowestRestingDetent: 84, sheetInset: 10, currentTop: sheetTop), systemSafeArea: Self.phoneSafeArea)
    }

    static let phoneSafeArea = MapEdgeInsets(top: 59, bottom: 34)

    /// The Mac's insets as the shell gives them, with the system's own safe area (toolbar, sidebar, inspector) in the mark, as the
    /// app's map has it in `safeAreaInsets`.
    func macInsets(card: Double = 0, inspector: Double = 0) -> MapInsets {
        MapInsetsPolicy.mac(.init(toolbarHeight: 52, sidebarWidth: 280, cardWidth: card, inspectorWidth: inspector))
    }

    /// The sample trip of the app (`Fixtures.appTrip`).
    func appTrip() -> TripLayer { Fixtures.appTrip() }

    /// The part of the framing area's room the pictures leave, and where their middle is against the area's.
    func report(_ h: Host, _ pictures: CGRect, _ what: String) -> (slack: Double, off: CGPoint) {
        let room = h.room
        let slackX = Double(room.width - pictures.width), slackY = Double(room.height - pictures.height)
        let off = CGPoint(x: pictures.midX - h.area.midX, y: pictures.midY - h.area.midY)
        print("camera-fit: \(what): pictures \(pictures) in room \(room): slack \(slackX) x \(slackY), off centre \(off)")
        return (min(slackX, slackY), off)
    }

    /// Whether the pictures at the finest end of the next zoom bucket up would still fit the room, at a zoom the fit may go to: if they
    /// do not, the fit is as tight as the clustering lets it be (what is drawn changes at a bucket's edge, so a zoom between the two does
    /// not exist). A fit never zooms in past `fitCap`, where the box round its coordinates alone fills the room: a cluster's picture can
    /// be narrower than the places in it, so a bucket past the cap may fit as drawn and still not be one the fit may use (seen on iOS
    /// 27.2: trip 6 of the random trips, on the phone, with the room 40 pt in: 70 pt loose, the next bucket's scale 0.000290 against
    /// a cap of 0.000266).
    func nextBucketFits(_ h: Host, _ fit: CameraFit) -> Bool {
        let bucket = h.controller.clusterCamera()!.key.bucket + 1
        let scale = PinClusterer.scale(ofBucket: bucket), cap = MapController.fitCap(fit, room: h.room)
        let e = MapController.extent(of: h.controller.fitItems(fit, bucket: bucket, turned: false), at: scale)
        let fits = scale <= cap && e.maxX - e.minX <= Double(h.room.width) + 0.01 && e.maxY - e.minY <= Double(h.room.height) + 0.01
        print("camera-fit: next bucket \(bucket): scale \(scale), the cap \(cap), extent \(e.maxX - e.minX) x \(e.maxY - e.minY) in \(h.room.size): fits \(fits)")
        return fits
    }

    /// The pictures are inside the room, centred, and tight: no more than 24 pt to spare where the zoom is decided, unless the next zoom
    /// bucket up (a quarter of a level, where the clustering changes) does not fit (`fit` says what was asked).
    func expectFramed(_ h: Host, _ pictures: CGRect, _ what: String, fit: CameraFit? = nil) {
        #expect(!pictures.isNull, "\(what): nothing is drawn")
        let room = h.room.insetBy(dx: -0.75, dy: -0.75)
        #expect(room.contains(pictures), "\(what): the pictures \(pictures) are not inside the framing area with 40 pt to spare \(h.room)")
        let (slack, off) = report(h, pictures, what)
        if slack > 24, let fit {
            #expect(!nextBucketFits(h, fit), "\(what): \(slack) pt to spare and the next zoom bucket would have fit")
        } else {
            #expect(slack <= 24, "\(what): \(slack) pt to spare in the dimension that decides the zoom; it should be 24 at most")
        }
        #expect(slack >= -0.75)
        #expect(abs(off.x) <= 1.5 && abs(off.y) <= 1.5, "\(what): the pictures are \(off) off the middle of the framing area")
    }

    // MARK: C1: a trip fills the framing area

    @Test func aTripOnThePhoneFillsTheFramingAreaAndIsCentredInIt() {
        let h = Host(size: phone, insets: phoneInsets(), systemSafeArea: Self.phoneSafeArea)
        defer { h.close() }
        h.session.layers.trip = appTrip()
        h.session.tripOpened()
        h.run()
        expectFramed(h, h.pictures(h.isStop), "the app's trip on the phone, small sheet")
    }

    @Test func aTripOnTheMacWithTheInspectorFillsTheFreeMapAndIsCentredInIt() {
        let h = Host(size: mac, insets: macInsets(inspector: 440))
        defer { h.close() }
        #expect(abs(h.controller.visibleArea().minX - 280) < 1 && abs(h.controller.visibleArea().maxX - 840) < 1,
                "setup: MapKit measures the camera in the free map, x 280 to 840: \(h.controller.visibleArea())")
        h.session.layers.trip = appTrip()
        h.session.tripOpened()
        h.run()
        expectFramed(h, h.pictures(h.isStop), "the app's trip on the Mac, inspector open")
    }

    /// The stopping rule of `fitTarget`: the pictures it measured at the zoom it chose are the pictures the map draws at that zoom.
    @Test func theFitEndsOnAZoomWhoseDrawnPicturesAreTheOnesItMeasured() {
        for (name, size, insets) in [("phone", phone, phoneInsets()), ("Mac", mac, macInsets(inspector: 440))] {
            let h = Host(size: size, insets: insets, systemSafeArea: name == "phone" ? Self.phoneSafeArea : .zero)
            defer { h.close() }
            let trip = appTrip()
            h.session.layers.trip = trip
            h.session.tripOpened()
            h.run()
            guard case .fit(let fit)? = h.session.command?.action else { Issue.record("expected a fit"); return }
            let camera = h.controller.clusterCamera()!
            let items = h.controller.fitItems(fit, bucket: camera.key.bucket, turned: false)
            let scale = camera.pointsPerMapPoint
            let e = MapController.extent(of: items, at: scale)
            let drawn = h.pictures(h.isStop)
            #expect(abs((e.maxX - e.minX) - Double(drawn.width)) < 1.5 && abs((e.maxY - e.minY) - Double(drawn.height)) < 1.5,
                    "\(name): measured \(e.maxX - e.minX) x \(e.maxY - e.minY), drawn \(drawn.size)")
        }
    }

    /// Trips of every shape, on both: always inside, centred, and never more than 24 pt of slack where the zoom is decided unless the
    /// next zoom bucket up would not fit.
    @Test func manyTripsAreFramedTightAndInside() {
        var rng = SplitMix64(seed: 0xCA3E_2026)
        for round in 0..<8 {
            let n = 3 + Int(Double.unit(&rng) * 9)
            let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", 8000 + round))!
            let spread = 0.15 + Double.unit(&rng) * 1.4
            let stops = (0..<n).map { i in
                StopPin(tripID: id, stopID: UUID(), coordinate: Coordinate(latitude: 38.0 + (Double.unit(&rng) - 0.5) * spread,
                                                                            longitude: -109.7 + (Double.unit(&rng) - 0.5) * spread * 1.2),
                        name: "S", number: i + 1, role: i % 4 == 3 ? .lodging : .stop, day: i / 4)
            }
            let trip = TripLayer(tripID: id, activeDay: 0, stops: stops, legs: [])
            for (name, size, insets) in [("phone", phone, phoneInsets()), ("Mac", mac, macInsets(inspector: 440))] {
                let h = Host(size: size, insets: insets, systemSafeArea: name == "phone" ? Self.phoneSafeArea : .zero)
                defer { h.close() }
                h.session.layers.trip = trip
                h.session.tripOpened()
                h.run()
                guard case .fit(let fit)? = h.session.command?.action else { Issue.record("expected a fit"); return }
                expectFramed(h, h.pictures(h.isStop), "trip \(round) of \(n) stops, spread \(String(format: "%.2f", spread)), \(name)", fit: fit)
            }
        }
    }

    // MARK: A fit leaves room

    /// The owner's shot: two results on the Mac sat 32 / 28 / 81 / 35 pt from the free map's edges, a plate against the control column and
    /// one above the Apple Maps mark. A fit now leaves `MapPicture.fitRoom` between the pictures and every edge of the framing area, on a
    /// search, a trip and a leg alike, on both platforms.
    @Test func aFitLeavesFortyPointsOfTheFramingAreaOnEverySide() {
        #expect(MapPicture.fitRoom == 40 && MapPicture.spare == 8)
        func expectRoom(_ h: Host, _ p: CGRect, _ what: String) {
            let a = h.area
            let margins = [("left", p.minX - a.minX), ("top", p.minY - a.minY), ("right", a.maxX - p.maxX), ("bottom", a.maxY - p.maxY)]
            for (side, m) in margins { #expect(m >= MapPicture.fitRoom - 0.75, "\(what): \(m) pt from the framing area's \(side) edge, not 40") }
            print("camera-room: \(what): margins to the framing area \(margins.map { "\($0.0) \($0.1)" })")
        }
        let results = [Fixtures.result(UUID(), rank: 1, at: Coordinate(latitude: 38.4708, longitude: -109.7405)),
                       Fixtures.result(UUID(), rank: 2, at: Coordinate(latitude: 38.389, longitude: -109.8677))]
        for (name, size, insets) in [("phone", phone, phoneInsets()), ("Mac", mac, macInsets())] {
            let h = Host(size: size, insets: insets, systemSafeArea: name == "phone" ? Self.phoneSafeArea : .zero)
            defer { h.close() }
            h.session.layers.results = results
            h.session.searchSubmitted(search: 1)
            h.run()
            expectRoom(h, h.pictures(h.isResult), "\(name): two results")
            expectFramed(h, h.pictures(h.isResult), "\(name): two results")
        }
        let h = Host(size: mac, insets: macInsets(inspector: 440))
        defer { h.close() }
        h.session.layers.trip = appTrip()
        h.session.tripOpened()
        h.run()
        expectRoom(h, h.pictures(h.isStop), "Mac: the app's trip, inspector open")
    }

    /// "Visible" stays 8 pt wherever a rule only asks whether a picture is in: the skip in rule 7 (a day whose pictures are all in is not
    /// framed) is judged on `MapPicture.spare`, not on the 40 pt a fit that does run leaves. A stop 20 pt inside the framing area is in,
    /// so the day is left; one 4 pt inside is cut by the 8 pt, so the day is framed, and leaves 40.
    @Test func aDaysFitIsSkippedOnEightPointsAndNotOnTheFortyAFitLeaves() {
        for (inside, moves) in [(20.0, false), (4.0, true)] {
            let h = Host(size: mac, insets: macInsets())
            defer { h.close() }
            let map = h.controller.mapView
            map.setRegion(MKCoordinateRegion(center: MapKitBridge.coordinate(Fixtures.moab), span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.45)), animated: false)
            h.settle()
            let id = UUID()
            func put(atX x: Double) {
                let c = MapKitBridge.coordinate(map.convert(CGPoint(x: x, y: h.area.midY), toCoordinateFrom: map))
                h.session.layers.trip = TripLayer(tripID: id, activeDay: 0, stops: [StopPin(tripID: id, stopID: UUID(), coordinate: c, name: "S", number: 1, role: .stop, day: 0)], legs: [])
                h.controller.sync()
            }
            put(atX: h.area.minX + 80)
            let reach = h.area.minX + 80 - h.pictures(h.isStop).minX   // how far the stop's picture reaches left of its coordinate
            put(atX: h.area.minX + inside + reach)
            let edge = h.pictures(h.isStop).minX - h.area.minX
            #expect(abs(edge - inside) < 1, "setup: the picture's left edge is \(edge) pt inside the framing area, not \(inside)")
            let commands = h.controller.statistics.commandsRun
            h.session.tripDayChosen(0)
            h.run()
            #expect(h.controller.statistics.commandsRun == commands + (moves ? 1 : 0), "inside by \(inside): the day is \(moves ? "framed" : "left alone")")
            if moves {
                let p = h.pictures(h.isStop)   // one stop: the zoom is the closest a fit goes, so the slack is not the point here
                #expect(h.room.insetBy(dx: -0.75, dy: -0.75).contains(p), "the day's stop \(p) is inside the room \(h.room)")
                #expect(abs(p.midX - h.area.midX) <= 1.5 && abs(p.midY - h.area.midY) <= 1.5, "and centred in the framing area \(h.area): \(p)")
            }
        }
    }

    /// `fitCap` is the oracle of `nextBucketFits` and the ceiling of every fit, so its values are pinned here against numbers worked out
    /// by hand, not against the function. Map points: the world is 2^28 = 268,435,456 map points wide for 360 degrees, so a degree of
    /// longitude is 2^28 / 360 = 745,654.04 map points at every latitude (x is linear in longitude). The metre is the one input taken from
    /// MapKit: `MKMapPointsPerMeterAtLatitude(38.5733)` (Moab) = 8.5920 map points to the metre, which is 0.28% above the 8.5677 of a
    /// spherical earth (2^28 / (2 pi 6,378,137 m cos 38.5733 degrees), cos = 0.781811): MapKit does not use the spherical figure, so it is
    /// asserted below, within 1e-4, and the caps follow from it. The 1,100 m minimum span is then 1,100 x 8.5920 = 9,451.2 map points,
    /// and a cap is the room's size in points over the size in map points that must fill it, whichever dimension is the tighter.
    /// - A lone coordinate (the box is a point, so the minimum decides in both dimensions), in the phone's 234 x 604.5 room at the small
    ///   sheet: 234 / 9,451.2 = 0.0247586 (the height would allow 604.5 / 9,451.2 = 0.0639598). The ground in view is then 1,100 m
    ///   across the room's 234 pt.
    /// - Two coordinates 0.5 degrees of longitude apart at the same latitude (the box is 0.5 x 745,654.04 = 372,827.02 map points wide
    ///   and has no height, so its own width decides and the height falls to the minimum), in the Mac's 840 x 656 room:
    ///   840 / 372,827.02 = 0.00225306 (the height would allow 656 / 9,451.2 = 0.0694103). This one needs no metre at all.
    /// - A box smaller than the minimum (two places 100 m apart) is grown to it about its middle, so it caps the same as the lone one.
    /// - A minimum of 2,200 m halves the lone cap (0.0123793) and leaves the wide box alone.
    @Test func theFitCapIsTheScaleAtWhichTheBoxOrTheMinimumSpanFillsTheRoom() {
        func rel(_ a: Double, _ b: Double) -> Double { abs(a - b) / b }
        #expect(rel(MKMapPointsPerMeterAtLatitude(38.5733), 8.5920) < 1e-4, "MapKit's metres to map points, the one input")
        #expect(abs(MKMapPointsPerMeterAtLatitude(38.5733) / 8.5677 - 1) < 0.005, "and it is within half a percent of the spherical earth")
        let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
        let phoneRoom = CGRect(x: 56, y: 118, width: 234, height: 604.5)
        let lone = MapController.fitCap(CameraFit(pictures: [moab]), room: phoneRoom)
        #expect(rel(lone, 0.0247586) < 1e-4, "the minimum span decides: \(lone)")
        let neighbours = MapController.fitCap(CameraFit(pictures: [moab, Coordinate(latitude: 38.5733 + 100 / 111_195.0, longitude: -109.5498)]), room: phoneRoom)
        #expect(rel(neighbours, 0.0247586) < 1e-3, "two places 100 m apart cap like one: \(neighbours)")
        let macRoom = CGRect(x: 40, y: 40, width: 840, height: 656)
        let edge = [Coordinate(latitude: 38.5733, longitude: -109.5), Coordinate(latitude: 38.5733, longitude: -109.0)]
        let wide = MapController.fitCap(CameraFit(pictures: edge), room: macRoom)
        #expect(rel(wide, 0.00225306) < 1e-5, "the box's own width decides: \(wide)")
        // A different minimum moves only the cases it decides.
        let twice = MapController.fitCap(CameraFit(pictures: [moab], minimumSpanMeters: 2_200), room: phoneRoom)
        #expect(rel(twice, 0.0123793) < 1e-4)
        let wideTwice = MapController.fitCap(CameraFit(pictures: edge, minimumSpanMeters: 2_200), room: macRoom)
        #expect(rel(wideTwice, 0.00225306) < 1e-5)
    }

    // MARK: C2: where a fit lands

    /// The card case of the evidence: the card floats over x 292 to 652, so MapKit's visible area is 652 to 1280 and the framing insets
    /// begin at 668. Given to MapKit as padding they came to 712 from the visible area's edge, past the view's 1280; nothing is given as
    /// padding now.
    @Test func withTheCardFloatingTheResultsAreFramedInTheMapItLeavesAndNeitherIsLost() {
        let h = Host(size: mac, insets: macInsets(card: 360))
        defer { h.close() }
        let visible = h.controller.visibleArea()
        #expect(abs(visible.minX - 652) < 1 && abs(visible.maxX - 1280) < 1, "setup: MapKit's visible area is the map right of the card: \(visible)")
        #expect(h.area.minX == 668, "setup: the framing insets begin at 668")
        h.session.layers.results = [Fixtures.result(UUID(), rank: 1, at: Coordinate(latitude: 38.4708, longitude: -109.7405)),
                                    Fixtures.result(UUID(), rank: 2, at: Coordinate(latitude: 38.389, longitude: -109.8677))]
        h.session.searchSubmitted(search: 1)
        h.run()
        #expect(h.controller.statistics.commandsRun >= 1)
        expectFramed(h, h.pictures(h.isResult), "two results, the card floating")
        let view = CGRect(origin: .zero, size: h.size)
        for frame in h.controller.drawnFrames(requiredOnly: false) { #expect(view.contains(frame.frame), "\(frame.id) at \(frame.frame) is off the view") }
        // MapKit's own rect is the one that was asked for: no padding was added to it.
        let requested = h.controller.visibleArea()
        #expect(abs(requested.width - visible.width) < 1, "the camera moved, the area MapKit measures in did not")
    }

    /// The iPhone's medium sheet: its top is at half the screen, the framing area is above it, and the mark's margin (96 at the
    /// bottom) is beside it. The framing insets' bottom (437 + 16) is far more than the margin: as padding on top of MapKit's own
    /// bottom margin the area was gone.
    @Test func withTheSheetAtMediumAGoFramesTheLegAndNotThreeHundredKilometres() {
        let h = Host(size: phone, insets: phoneInsets(sheetTop: 437), systemSafeArea: Self.phoneSafeArea)
        defer { h.close() }
        let trip = appTrip()
        let you = Coordinate(latitude: 38.5733, longitude: -109.5498)
        let next = Coordinate(latitude: 38.4708, longitude: -109.7405)   // about 20 km away
        h.session.layers.trip = trip
        h.session.layers.go = GoLayer(you: you, nextStop: next)
        h.session.goStarted()
        _ = h.session.goPositionChanged(you: you, nextStop: next, now: Date(timeIntervalSinceReferenceDate: 1000))
        h.run()
        let leg = you.distance(to: next)
        let across = h.metersPerPoint * Double(h.size.width)
        #expect(across < leg * 8, "the view is \(Int(across / 1000)) km wide for a leg of \(Int(leg / 1000)) km")
        let room = h.room.insetBy(dx: -0.75, dy: -0.75)
        let p = h.controller.mapView.convert(MapKitBridge.coordinate(next), toPointTo: h.controller.mapView)
        #expect(room.contains(p), "the next stop at \(p) is inside the framing area \(h.room)")
        let q = h.controller.mapView.convert(MapKitBridge.coordinate(you), toPointTo: h.controller.mapView)
        #expect(room.contains(q), "you at \(q) are inside \(h.room)")
    }

    @Test func aSelectionPansAndNeverZoomsWhenTheCardFloatsOverIt() {
        let h = Host(size: mac, insets: macInsets())
        defer { h.close() }
        let map = h.controller.mapView
        map.setRegion(MKCoordinateRegion(center: MapKitBridge.coordinate(Fixtures.moab), span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.45)), animated: false)
        h.settle()
        // A result under where the card will be, x 292 to 652, and one to the right of it; both well inside the framing area.
        let id = UUID()
        let at = { (x: Double, y: Double) in MapKitBridge.coordinate(map.convert(CGPoint(x: x, y: y), toCoordinateFrom: map)) }
        let target = at(450, 400)
        h.session.layers.results = [Fixtures.result(id, rank: 1, at: target), Fixtures.result(UUID(), rank: 2, at: at(1000, 300))]
        h.session.searchSubmitted(search: 1)
        h.run()
        h.session.select(.place(id), from: .panel)
        h.run()
        let before = h.metersPerPoint
        let commands = h.controller.statistics.commandsRun
        // The card floats over the left of the map: x 292 to 652.
        h.setInsets(macInsets(card: 360))
        h.run()
        let after = h.metersPerPoint
        #expect(h.controller.statistics.commandsRun == commands + 1, "the card covers the pin: one move")
        #expect(abs(after - before) / before < 0.001, "a selection is revealed by a pan: the scale went from \(before) to \(after) metres a point")
        let p = map.convert(MapKitBridge.coordinate(target), toPointTo: map)
        let footprint = MapPicture.withSpare(h.session.selectedFootprint)
        let area = h.area
        #expect(p.x - footprint.leading >= area.minX - 1 && p.x + footprint.trailing <= area.maxX + 1, "the pin at \(p) and its name are inside \(area)")
        #expect(p.x > 450, "it was panned right, clear of the card")
    }

    @Test func anInsetChangeAppliesTheFramingAgainAndAGestureEndsIt() {
        let h = Host(size: mac, insets: macInsets(inspector: 440))
        defer { h.close() }
        h.session.layers.trip = appTrip()
        h.session.tripOpened()
        h.run()
        expectFramed(h, h.pictures(h.isStop), "the trip, inspector open")
        // The inspector closes: the framing area widens and the trip is framed in it.
        h.setInsets(macInsets())
        h.run()
        expectFramed(h, h.pictures(h.isStop), "the trip, inspector closed")
        // The user drags the map; the card then floats. The camera stays where the user put it.
        h.userMovesTheMap()
        let commands = h.controller.statistics.commandsRun
        let centre = h.controller.mapView.centerCoordinate
        h.setInsets(macInsets(card: 360))
        h.run()
        #expect(h.controller.statistics.commandsRun == commands, "no command after the user moved the map")
        #expect(abs(h.controller.mapView.centerCoordinate.latitude - centre.latitude) < 1e-6)
    }

    /// The iPad: the inspector is a column in the map's safe area and its shell gives the session no inset for it, so the trip was
    /// framed across the whole view, partly under the inspector (`ipad-trip.png`).
    @Test func aSystemColumnTheShellDidNotCountIsNotFramedUnder() {
        let size = CGSize(width: 1032, height: 1376)
        let h = Host(size: size, insets: MapInsets(mark: MapEdgeInsets(trailing: 400), framing: MapEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 72)))
        defer { h.close() }
        let visible = h.controller.visibleArea()
        #expect(abs(visible.maxX - 632) < 1, "setup: MapKit leaves the 400 pt column out: \(visible)")
        h.session.layers.trip = appTrip()
        h.session.tripOpened()
        h.run()
        let columnEdge = 632 - 16 - MapInsetsPolicy.controlColumn(cell: MapInsetsPolicy.platformCell)
        #expect(abs(Double(h.area.maxX) - columnEdge) < 0.01, "the framing area ends before the column, its margin and the controls: \(h.area)")
        expectFramed(h, h.pictures(h.isStop), "the trip on the iPad with the inspector open")
        // The inspector goes: nothing of the shell's changes, MapKit's area does, and the trip is framed again in the wider one.
        h.session.setInsets(MapInsets(mark: .zero, framing: h.session.insets.framing))
        h.controller.sync()
        h.run()
        expectFramed(h, h.pictures(h.isStop), "the trip on the iPad, inspector closed")
        #expect(h.pictures(h.isStop).maxX > 632, "it uses the room")
    }

    @Test func aFitSentWhileTheAreaIsTooSmallRunsWhenItIsUsable() {
        let h = Host(size: phone, insets: phoneInsets(), systemSafeArea: Self.phoneSafeArea)
        defer { h.close() }
        let tiny = MapInsets(mark: h.session.insets.mark, framing: MapEdgeInsets(top: 59, leading: 16, bottom: 874 - 59 - 80, trailing: 72))
        h.setInsets(tiny)
        #expect(!h.session.isFramingAreaUsable)
        h.session.layers.trip = appTrip()
        h.session.tripOpened()
        h.run()
        #expect(h.controller.statistics.commandsRun == 0, "not run into 80 pt")
        h.setInsets(phoneInsets())
        h.run()
        #expect(h.controller.statistics.commandsRun == 1)
        expectFramed(h, h.pictures(h.isStop), "the trip, once the area is usable")
    }

    // MARK: Rule 2 and 7: skipped when already visible

    @Test func resultsThatAreAlreadyInsideAreNotFramedAndOnesThatAreCutAre() {
        let h = Host(size: phone, insets: phoneInsets(), systemSafeArea: Self.phoneSafeArea)
        defer { h.close() }
        h.controller.mapView.setRegion(MKCoordinateRegion(center: MapKitBridge.coordinate(Fixtures.moab), span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.15)), animated: false)
        h.settle()
        // Two results near each other, 30 pt inside the left edge of the framing area (a chip reaches 36 to the left): both coordinates
        // are in the framing area, and their cluster is cut by the edge.
        let left = h.area.minX + 30
        let coordinates = [CGPoint(x: left, y: 300), CGPoint(x: left + 20, y: 310)].map {
            MapKitBridge.coordinate(h.controller.mapView.convert($0, toCoordinateFrom: h.controller.mapView))
        }
        h.session.layers.results = coordinates.enumerated().map { i, c in Fixtures.result(UUID(), rank: i + 1, at: c) }
        h.controller.sync()
        #expect(h.pictures(h.isResult).minX < h.area.minX, "setup: a picture crosses the framing area's edge")
        let commands = h.controller.statistics.commandsRun
        h.session.searchSubmitted(search: 1)
        h.run()
        #expect(h.controller.statistics.commandsRun == commands + 1, "a coordinate on screen is not a pin on screen: the camera moves")
        expectFramed(h, h.pictures(h.isResult), "the two results")
        // Asked again for the same results (a return to a list that is framed), nothing is sent and it does not move.
        h.session.searchSubmitted(search: 1)
        h.run()
        #expect(h.controller.statistics.commandsRun == commands + 1)
    }

    /// The evidence of 21 December: at the first launch camera (60 km round you) the two sample results are on screen already, and rule 2
    /// used to skip the move, leaving the Mac's two plates small in a corner and the phone's one "2" cluster. A search always frames.
    @Test func aSearchWhoseResultsAreVisibleAlreadyStillFramesThemTight() {
        let a = Coordinate(latitude: 38.4708, longitude: -109.7405), b = Coordinate(latitude: 38.389, longitude: -109.8677)
        for (name, size, insets) in [("phone", phone, phoneInsets()), ("Mac", mac, macInsets())] {
            let h = Host(size: size, insets: insets, systemSafeArea: name == "phone" ? Self.phoneSafeArea : .zero)
            defer { h.close() }
            h.session.firstLaunch(storedRegion: nil, userLocation: Fixtures.moab)
            h.run()
            h.session.layers.results = [Fixtures.result(UUID(), rank: 1, at: a), Fixtures.result(UUID(), rank: 2, at: b)]
            h.controller.sync()
            let view = CGRect(origin: .zero, size: h.size)
            let before = h.controller.drawnFrames(requiredOnly: false).filter { h.isResult($0.id) }.map(\.frame)
            #expect(!before.isEmpty && before.allSatisfy { h.visibleRoom.contains($0) }, "\(name), setup: what the first camera draws of the results is inside the framing area \(before)")
            #expect(view.contains(before.reduce(CGRect.null) { $0.union($1) }))
            let commands = h.controller.statistics.commandsRun
            h.session.searchSubmitted(search: 1)
            h.run()
            #expect(h.controller.statistics.commandsRun == commands + 1, "\(name): the camera moves though every result was visible")
            expectFramed(h, h.pictures(h.isResult), "\(name): the two results, framed from the first launch camera")
            #expect(h.controller.drawnFrames(requiredOnly: false).filter { h.isResult($0.id) }.count == 2, "\(name): two plates, not one cluster")
        }
    }

    // MARK: F6

    @Test func aTripFitSentBeforeTheFirstLayoutFramesEveryStopsPictureAfterIt() {
        MotionPin.hold()
        defer { MotionPin.release() }
        let session = MapSession()
        let c = MapController(session: session, showsUserLocation: false)
        defer { c.tearDown() }
        session.layers.trip = appTrip()
        session.tripOpened()                           // before the map has a size or its insets
        c.sync()
        #expect(c.statistics.commandsRun == 0)
        c.mapView.frame = CGRect(origin: .zero, size: phone)
        c.sizeChanged()
        c.sync()
        #expect(c.statistics.commandsRun == 0, "a size is not enough")
        session.setInsets(phoneInsets())
        c.sync()
        #expect(c.statistics.commandsRun == 1)
    }

    @Test func aSecondCommandSentMeanwhileReplacesTheFirstAndRunsOnce() {
        MotionPin.hold()
        defer { MotionPin.release() }
        let session = MapSession()
        let c = MapController(session: session, showsUserLocation: false)
        defer { c.tearDown() }
        session.zoomIn()
        session.zoomOut()
        session.setInsets(phoneInsets())
        c.mapView.frame = CGRect(origin: .zero, size: phone)
        c.sizeChanged()
        c.sync()
        #expect(c.statistics.commandsRun == 1, "the zoom in was replaced by the zoom out, not run as well")
    }
}
