import Foundation
import IterFeatures
import IterModel
import MapKit
import QuartzCore

/// Running `CameraCommand`s (DESIGN.md 3.6). The session decided; this only carries it out, once per serial, unanimated under
/// Reduce Motion (G33).
///
/// **Where a camera lands.** A map with a window measures its camera in `visibleArea`, the view less its safe area (the Mac) or its
/// layout margins (the phone), which is where the shell has MapKit put the Apple Maps mark: `setCenter` puts a coordinate at the
/// middle of that area, and `setVisibleMapRect(_:edgePadding:)` fits inside it and takes its padding from its edges. The session's
/// framing insets are measured from the edges of the view (the sidebar, the inspector and the sheet are over the map, which fills the
/// window), so giving them to MapKit as padding took the sidebar off twice: on the Mac a pad of 668 beside a visible area that began
/// at 652 was wider than the view, and the fit landed anywhere (`docs/redesign/MAP-PERF.md`, "C2"). Nothing here gives MapKit a
/// padding. Every camera is worked out in the view's own points, from the visible area as MapKit reports it, and handed to MapKit as
/// the exact rect that fills that area.
extension MapController {
    func run(_ command: CameraCommand, in session: MapSession) {
        guard command.serial > executedSerial else { return }
        // A map with no size yet cannot frame anything. The command stays pending and runs when the size arrives.
        guard !mapView.bounds.isEmpty else { return }
        executedSerial = command.serial
        let animated = !PlatformAccessibility.reduceMotion
        func begin() {
            statistics.commandsRun += 1
            moveTracker.began(serial: command.serial, now: CACurrentMediaTime())
        }
        CameraTrace.log("run #\(command.serial) \(command.reason) \(command.action) map \(mapView.bounds.size) framing \(CameraTrace.text(session.insets.framing)) visible area \(CameraTrace.text(visibleArea())) before \(CameraTrace.text(mapView.region))")
        switch command.action {
        case .setRegion(let region):
            begin()
            mapView.setRegion(MapKitBridge.region(region), animated: animated)
        case .fit(let fit):
            guard let rect = fitTarget(fit, session: session) else { return }
            begin()
            mapView.setVisibleMapRect(rect, edgePadding: .none, animated: animated)
        case .setCenter(let coordinate):
            begin()
            mapView.setCenter(MapKitBridge.coordinate(coordinateToCentre(on: coordinate)), animated: animated)
        case .follow(let mode):
            begin()
            mapView.setUserTrackingMode(MapKitBridge.trackingMode(mode), animated: animated)
        case .zoom(let factor):
            begin()
            changeCamera(animated: animated) { $0.centerCoordinateDistance = max(50, $0.centerCoordinateDistance * factor) }
        case .setHeading(let heading):
            begin()
            changeCamera(animated: animated) { $0.heading = heading }
        case .setPitch(let pitch):
            begin()
            changeCamera(animated: animated) { $0.pitch = pitch }
        }
    }

    private var isRightToLeft: Bool {
        #if canImport(UIKit)
        mapView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        #else
        mapView.userInterfaceLayoutDirection == .rightToLeft
        #endif
    }

    private func changeCamera(animated: Bool, _ change: (MKMapCamera) -> Void) {
        guard let camera = mapView.camera.copy() as? MKMapCamera else { return }
        change(camera)
        mapView.setCamera(camera, animated: animated)
    }

    /// The size arrived or changed: tell the session, and run any command that was waiting for a size.
    func sizeChanged() {
        cameraMoved()
        guard let session else { return }
        publishViewport(to: session)
        scheduleSync()
    }

    // MARK: Where MapKit measures the camera

    /// The part of the view MapKit's `visibleMapRect` covers, in the view's points: what MapKit centres on and fits into. Read from
    /// the map, by projecting that rect's corners, because which margins it takes off (the safe area, the layout margins, both) is
    /// MapKit's and differs by platform and by how the view is hosted; where the map is turned or tilted, that rect is a bounding box
    /// and not the area, and the view less its safe area stands in.
    func visibleArea() -> CGRect {
        let bounds = mapView.bounds
        let camera = mapView.camera
        let rect = mapView.visibleMapRect
        if abs(camera.heading) < 0.01, camera.pitch < 0.01, !rect.isNull, rect.size.width > 0, rect.size.height > 0 {
            let a = point(of: MKMapPoint(x: rect.minX, y: rect.minY)), b = point(of: MKMapPoint(x: rect.maxX, y: rect.maxY))
            let area = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
            if area.width > 1, area.height > 1, area.width.isFinite, area.height.isFinite { return area }
        }
        let safe = mapView.safeAreaInsets
        return CGRect(x: bounds.minX + safe.left, y: bounds.minY + safe.top, width: bounds.width - safe.left - safe.right, height: bounds.height - safe.top - safe.bottom)
    }

    /// How far in from each edge of the view MapKit's own visible area is, plus the 16 pt margin and, on the trailing side, the control
    /// column (`MapViewport.free`), to the half point so that a hair's difference is not a change. Leading and trailing, mirrored for
    /// right-to-left layouts.
    func freeInsets() -> MapEdgeInsets {
        let b = mapView.bounds, v = visibleArea()
        func half(_ x: CGFloat) -> Double { (Double(max(0, x)) * 2).rounded() / 2 }
        let margin = MapInsetsPolicy.framingMargin, controls = MapInsetsPolicy.controlColumn(cell: MapInsetsPolicy.platformCell)
        let (left, right) = (half(v.minX - b.minX), half(b.maxX - v.maxX))
        let leading = isRightToLeft ? right : left, trailing = isRightToLeft ? left : right
        return MapEdgeInsets(top: half(v.minY - b.minY) + margin, leading: leading + margin, bottom: half(b.maxY - v.maxY) + margin,
                             trailing: trailing + margin + controls)
    }

    func point(of p: MKMapPoint) -> CGPoint { mapView.convert(p.coordinate, toPointTo: mapView) }

    /// The coordinate to hand `setCenter` so that `coordinate` ends at the middle of the view, which is where the session's pans mean to
    /// put it (`MapSession.reveal`): `setCenter` puts its coordinate at the middle of `visibleArea`, and the map slides as it is.
    private func coordinateToCentre(on coordinate: Coordinate) -> Coordinate {
        let bounds = mapView.bounds, area = visibleArea()
        let shift = CGPoint(x: area.midX - bounds.midX, y: area.midY - bounds.midY)
        guard abs(shift.x) > 0.5 || abs(shift.y) > 0.5 else { return coordinate }
        let p = mapView.convert(MapKitBridge.coordinate(coordinate), toPointTo: mapView)
        return MapKitBridge.coordinate(mapView.convert(CGPoint(x: p.x + shift.x, y: p.y + shift.y), toCoordinateFrom: mapView))
    }

    /// The camera as `SettledCamera` compares it. Nil where the map cannot say: tilted (the scale along a row is not the camera's), or
    /// a point it cannot place. The scale is read at screen points that are the same whatever the view's size.
    func settledCamera() -> SettledCamera? {
        let camera = mapView.camera, b = mapView.bounds
        guard camera.pitch < 0.5, b.width > 1, b.height > 1 else { return nil }
        let left = mapView.convert(CGPoint(x: 20, y: 20), toCoordinateFrom: mapView), right = mapView.convert(CGPoint(x: 120, y: 20), toCoordinateFrom: mapView)
        let view = mapView.convert(CGPoint(x: b.midX, y: b.midY), toCoordinateFrom: mapView), area = mapView.centerCoordinate
        guard [left, right, view, area].allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else { return nil }
        let (a, c, v, m) = (MKMapPoint(left), MKMapPoint(right), MKMapPoint(view), MKMapPoint(area))
        let apart = hypot(c.x - a.x, c.y - a.y)
        guard apart > 0 else { return nil }
        return SettledCamera(viewMiddle: CGPoint(x: v.x, y: v.y), areaMiddle: CGPoint(x: m.x, y: m.y), pointsPerMapPoint: 100 / apart,
                             heading: camera.heading, pitch: camera.pitch)
    }

    /// What the view shows, as a region: what the session's projection (`MapProjection`) expects for the view's whole size.
    func wholeViewRegion() -> MKCoordinateRegion {
        let b = mapView.bounds
        let c = [CGPoint(x: b.minX, y: b.minY), CGPoint(x: b.maxX, y: b.maxY), CGPoint(x: b.midX, y: b.midY)].map {
            mapView.convert($0, toCoordinateFrom: mapView)
        }
        guard c.allSatisfy({ CLLocationCoordinate2DIsValid($0) && abs($0.latitude) < 85 }) else { return mapView.region }
        var lon = c[1].longitude - c[0].longitude
        if lon < 0 { lon += 360 }
        return MKCoordinateRegion(center: c[2], span: MKCoordinateSpan(latitudeDelta: abs(c[0].latitude - c[1].latitude), longitudeDelta: lon))
    }

    // MARK: Framing

    /// The framing area in the view's points: the view less the session's framing insets (`MapSession.framingInsets`), mirrored for
    /// right-to-left layouts.
    func framingArea(_ session: MapSession) -> CGRect {
        let f = session.framingInsets, size = mapView.bounds.size
        let (left, right) = isRightToLeft ? (f.trailing, f.leading) : (f.leading, f.trailing)
        return CGRect(x: left, y: f.top, width: size.width - left - right, height: size.height - f.top - f.bottom)
    }

    /// One thing a fit frames: a coordinate in map points and what is drawn round it, in points: a picture's bitmap round its anchor,
    /// or nothing for a point.
    struct FitItem {
        var x: Double
        var y: Double
        var left = 0.0, right = 0.0, up = 0.0, down = 0.0
    }

    /// The pictures of the places at `fit.pictures` as the camera draws them at `bucket`, and the fit's other points: the things whose
    /// extent the fit holds inside the framing area.
    func fitItems(_ fit: CameraFit, bucket: Int, turned: Bool) -> [FitItem] {
        var items: [FitItem] = []
        var covered = Set<Coordinate>()
        for picture in clustering.pictures(bucket: bucket, turned: turned, at: Set(fit.pictures)) {
            let pin = renderedPin(for: picture.content)
            let size = pin.image.size
            items.append(FitItem(x: picture.point.x, y: picture.point.y, left: Double(pin.inkLeft), right: Double(pin.inkRight),
                                 up: Double(pin.anchor.y), down: Double(size.height - pin.anchor.y)))
            covered.formUnion(picture.covers)
        }
        for c in fit.coordinates where !covered.contains(c) {
            let p = MKMapPoint(MapKitBridge.coordinate(c))
            items.append(FitItem(x: p.x, y: p.y))
        }
        return items
    }

    /// The width and height the items cover at `scale` points per map point.
    static func extent(of items: [FitItem], at scale: Double) -> (minX: Double, maxX: Double, minY: Double, maxY: Double) {
        var e = (minX: Double.infinity, maxX: -Double.infinity, minY: Double.infinity, maxY: -Double.infinity)
        for i in items {
            e.minX = min(e.minX, scale * i.x - i.left)
            e.maxX = max(e.maxX, scale * i.x + i.right)
            e.minY = min(e.minY, scale * i.y - i.up)
            e.maxY = max(e.maxY, scale * i.y + i.down)
        }
        return e
    }

    /// How many zoom buckets (a quarter of a level each) a fit may be zoomed out from the one its coordinates alone would fill the area
    /// at: twenty zoom levels, past which nothing is framed.
    static let maximumFitBuckets = 80

    /// The scale (points per map point) a fit may not exceed: the one at which the box round its coordinates, grown to at least
    /// `minimumSpanMeters` across about its middle, fills `room`.
    static func fitCap(_ fit: CameraFit, room: CGRect) -> Double {
        let points = fit.coordinates.map { MKMapPoint(MapKitBridge.coordinate($0)) }
        let box = points.dropFirst().reduce(MKMapRect(origin: points[0], size: MKMapSize(width: 0, height: 0))) { $0.union(MKMapRect(origin: $1, size: MKMapSize(width: 0, height: 0))) }
        let minimum = fit.minimumSpanMeters * MKMapPointsPerMeterAtLatitude(MKMapPoint(x: box.midX, y: box.midY).coordinate.latitude)
        let width = max(box.width, minimum), height = max(box.height, minimum)
        return min(Double(room.width) / width, Double(room.height) / height)
    }

    /// The camera for `fit`, as the rect to hand `setVisibleMapRect` with no padding; nil when there is nothing to frame, no room, or
    /// (`onlyIfNeeded`) the pictures are in the framing area already.
    ///
    /// **The solution.** What the pictures are depends on the zoom (a stop that stands alone at one zoom is inside a wider capsule at
    /// the next), and the zoom depends on what the pictures are. It is solved on the clusterer's own levels and not by reserving room
    /// for the worst case, which zooms out, which merges stops into the very capsules it made room for:
    /// 1. The most the coordinates alone allow: the zoom at which the box round them (at least `minimumSpanMeters` across) fills the
    ///    room, the framing area less `MapPicture.fitRoom` all round. The zoom bucket that falls in is the first tried.
    /// 2. In a bucket, the pictures are the clusterer's groups at that bucket (`ClusterEngine.pictures`) with the bitmaps the map
    ///    draws them with, so what is measured is what is drawn. If they fit the room at the bucket's finest zoom, the answer is the
    ///    largest zoom in the bucket at which they do: the extent of fixed pictures is a convex function of the zoom, so it is found by
    ///    bisection. If they do not, the next coarser bucket is tried, and its groups are measured in their turn.
    /// 3. The camera is then placed so that the union of the pictures is centred in the framing area.
    ///
    /// It stops at the first bucket that fits, which is the finest zoom at which what is drawn fits (buckets are tried from the finest
    /// down, and within a bucket the pictures do not change), after at most `maximumFitBuckets` buckets. After it, the pictures as
    /// drawn lie inside the room, and in the dimension that decides the zoom they are within the bisection's tolerance of its edges,
    /// unless the next bucket up fits only by a jump in what is drawn, in which case the slack is what that jump leaves.
    func fitTarget(_ fit: CameraFit, session: MapSession) -> MKMapRect? {
        let area = framingArea(session)
        let room = area.insetBy(dx: MapPicture.fitRoom, dy: MapPicture.fitRoom)
        guard room.width > 1, room.height > 1, !fit.coordinates.isEmpty else { return nil }
        let turned = abs(mapView.camera.heading) > 0.5 || mapView.camera.pitch > 0.5
        // Visible, for the skip, is the rule's own 8 pt and not the room a fit leaves: pictures that are in need no move.
        let visibleRoom = area.insetBy(dx: MapPicture.spare, dy: MapPicture.spare)
        if fit.onlyIfNeeded, picturesAreInside(fit, room: visibleRoom) {
            CameraTrace.log("fit skipped: the pictures are inside \(CameraTrace.text(visibleRoom)) already")
            return nil
        }
        let cap = Self.fitCap(fit, room: room)
        let top = PinClusterer.bucket(pointsPerMapPoint: cap)

        var chosen: (scale: Double, items: [FitItem])?
        var tried = 0
        for bucket in stride(from: top, to: top - Self.maximumFitBuckets, by: -1) {
            tried += 1
            let items = fitItems(fit, bucket: bucket, turned: turned)
            // The bucket's upper edge less a thousandth: the map's own camera, which reads its scale back from MapKit, must land in this
            // bucket and not the next, or what is drawn there is not what was measured here.
            let low = PinClusterer.scale(ofBucket: bucket), high = min(cap, PinClusterer.scale(ofBucket: bucket + 1) * 0.999)
            guard low <= high else { continue }
            func fits(_ s: Double) -> Bool {
                let e = Self.extent(of: items, at: s)
                return e.maxX - e.minX <= Double(room.width) + 0.01 && e.maxY - e.minY <= Double(room.height) + 0.01
            }
            guard fits(low) else { continue }
            var (lo, hi) = (low, high)
            if fits(hi) { lo = hi } else {
                for _ in 0..<40 {
                    let mid = (lo + hi) / 2
                    if fits(mid) { lo = mid } else { hi = mid }
                }
            }
            chosen = (lo, items)
            break
        }
        // No zoom fits the room (a room narrower than the smallest picture of the trip: the first pass of a window whose inspector has not yet
        // taken its width, 3.6 "Before the map is ready"): nothing is framed and the camera stays. The fit stays on its way, because no settle
        // carries its serial (`MapSession.framingIsComing`), and is solved again when the framing area changes. Falling back to the coarsest
        // zoom tried put the map on the whole world, and the settle there was taken for the fit's own.
        guard let (scale, items) = chosen else {
            CameraTrace.log("fit not solvable: no zoom of \(tried) buckets from \(top) holds \(fit.coordinates.count) points in the room \(CameraTrace.text(room))")
            return nil
        }
        let e = Self.extent(of: items, at: scale)
        // Screen = scale x map point + shift, with the middle of the pictures at the middle of the framing area.
        let shift = CGPoint(x: Double(area.midX) - (e.minX + e.maxX) / 2, y: Double(area.midY) - (e.minY + e.maxY) / 2)
        let visible = visibleArea()
        let rect = MKMapRect(x: (Double(visible.minX) - Double(shift.x)) / scale, y: (Double(visible.minY) - Double(shift.y)) / scale,
                             width: Double(visible.width) / scale, height: Double(visible.height) / scale)
        CameraTrace.log("fit \(items.count) items, \(tried) buckets from \(top), scale \(scale), room \(CameraTrace.text(room)) pictures \(CameraTrace.text(CGRect(x: shift.x + e.minX, y: shift.y + e.minY, width: e.maxX - e.minX, height: e.maxY - e.minY))) visible \(CameraTrace.text(visible))")
        return rect
    }

    /// Whether every picture of `fit` (its points, if it has no pictures) is wholly inside `room` as the map draws them now.
    func picturesAreInside(_ fit: CameraFit, room: CGRect) -> Bool {
        guard let camera = clusterCamera() else { return false }
        let pictures = clustering.pictures(bucket: camera.key.bucket, turned: camera.key.turned, at: Set(fit.pictures))
        for picture in pictures {
            let pin = renderedPin(for: picture.content)
            let p = point(of: picture.point)
            let frame = CGRect(x: p.x - pin.inkLeft, y: p.y - pin.anchor.y, width: pin.inkLeft + pin.inkRight, height: pin.image.size.height)
            if frame.minX < room.minX - 0.5 || frame.maxX > room.maxX + 0.5 || frame.minY < room.minY - 0.5 || frame.maxY > room.maxY + 0.5 { return false }
        }
        let covered = Set(pictures.flatMap(\.covers))
        // What has no picture is a point; the points of a fit that has pictures (a leg's road) are not what "visible" asks about.
        for c in (fit.pictures.isEmpty ? fit.points : fit.pictures) where !covered.contains(c) {
            let p = mapView.convert(MapKitBridge.coordinate(c), toPointTo: mapView)
            if p.x < room.minX - 0.5 || p.x > room.maxX + 0.5 || p.y < room.minY - 0.5 || p.y > room.maxY + 0.5 { return false }
        }
        return true
    }
}
