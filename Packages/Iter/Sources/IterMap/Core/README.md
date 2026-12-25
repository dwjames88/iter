# IterMap/Core

The part of the map layer both platforms share (DESIGN.md section 3). It compiles for macOS and iOS. `IterMap/iOS` is the iOS
host; `IterMap/Mac`, `IterMap/Overlays` and `IterMap/Controls` (worker M2, after this branch merges) are added **without editing
any file in Core**. Everything below is the contract they build on.

## What is here

| File | What it is |
|---|---|
| `MapController.swift` (+ `+Camera`, `+Delegate`, `+Environment`) | The one `MKMapView` per `MapSession`, its delegate, and `sync()`: diffs the session onto the map. `MapController.shared(for:)` makes the controller once and returns it ever after; the `MKMapView` is made right after the window's first frame (`attach(_:)`, `loadMapView()`), and `sync()` does nothing until then |
| `MapHostView.swift`, `LaunchMarks.swift` | The view a window puts where the map goes (a quiet ground until the map is made and put in it), its colours, `AfterNextCommit` (the run-loop turn after the commit that carried the host), and the launch trace (`-IterMapLaunchTrace YES`) |
| `AnnotationFlattener.swift`, `AnnotationSpec.swift` | Layers + selection → `AnnotationSpec`s (which pin is drawn, which family it clusters with, what it ranks), and the diff by id |
| `PinClusterer.swift`, `ClusterEngine.swift` | The model-side clusterer (3.3 point 6): `PinClusterer` groups the places of a family whose pictures would collide, at one zoom bucket (pure, off the main thread if need be); `ClusterEngine` hands MapKit the groups near the camera, at most 250, as ordinary specs. MapKit clusters nothing: no view ever has a `clusteringIdentifier` |
| `Annotations.swift`, `AnnotationViews.swift` | `IterAnnotation` and `IterAnnotationView`, whose `image` is a cached bitmap. A cluster is an annotation like any other (its spec carries the ids of its members) |
| `PinContent.swift`, `PinArtwork.swift`, `PinPalette.swift`, `PinBitmapCache.swift`, `PinEnvironment.swift`, `PinMetrics.swift` | The pins of 3.2: SwiftUI artwork rendered once with `ImageRenderer`, cached by (kind, score, window, time text, state, scheme, contrast, size bucket), at most 600 |
| `MapOverlays.swift` | The overlay and extra-annotation extension points, and the registry that diffs overlays by id |
| `MapConfigurations.swift` | Mode → `MKMapConfiguration` (3.1) |
| `MapDebugHandle.swift` | The rig's handle: seed N pins, scripted pan, overlap check, statistics |

## Extension points for the Mac host, the overlays and the controls

1. **A host is a `MapHostView` that `MapController.shared(for: session).attach(_:)` puts the map in after the first frame.** On Mac: an `NSViewRepresentable` named `IterMapView`
   (the same name as the iOS one, under `#if os(macOS)`) whose `makeNSView` returns a `MapHostView` and whose `updateNSView` calls
   `controller.sync()`. Nothing else is needed: the controller observes the session itself. `MapController` is `public`; its
   `mapView`, `sync()` and `onPinMoved` are the host surface. Everything in `PlatformTypes.swift`, `PinEnvironment.swift` and
   `MapController+Environment.swift` already has its AppKit branch (appearance, Increase Contrast and Reduce Motion, the
   `additionalSafeAreaInsets` that place the Apple Maps mark, the frame-change notification that publishes the size).
2. **Overlays.** Conform a class to `MapOverlayProviding` (in `MapOverlays.swift`) and register it from a `MapExtension` (below).
   `overlaySpecs(for:)` returns `MapOverlaySpec`s: a stable `id`, a `level`, an `order` (bottom to top within the level, the order
   of 3.4), a `revision` (anything `Hashable` that changes exactly when the drawing must) and a `make` closure. The registry diffs by
   id: an unchanged revision is not touched; a changed one is removed and put back with everything above it in its level, so the
   stacking holds. `renderer(for:)` returns the `MKOverlayRenderer` of the overlays it made. Set `dependsOnSettledCamera` for light
   lines and imagery timestamps, which are asked again when the camera settles and never during a gesture. The context carries the
   layers, the selection, the mode, the `PinEnvironment` (scheme and contrast, for the renderer's colours) and the settled region.
   The leg direction mark and the leg, light-direction and cluster labels are **annotations**, made by Core from `MapLayers` (3.2);
   overlays are the lines, polygons and tiles.
3. **How an extension reaches the map.** Core cannot name types that do not exist yet, and nothing in Swift registers a type by being
   compiled. So the shells hand extensions to the host: `IterMapView(session:extensions:)` (iOS, and M2's Mac host takes the same
   parameter) installs each `MapExtension` once per `identifier` through `controller.install(_:)`, on every update pass, so building
   the list in a view body is safe. M2 publishes one `public` function returning the standard set (route, area, daylight, imagery,
   light lines, and so on, each a `MapExtension` whose `install(in:)` calls `controller.register(overlayProvider:)`), and the shells
   pass it. Until then the host takes none and the map draws pins only. `MapExtension` and `MapController` are the only things a
   shell sees; providers, specs and bitmaps stay internal to the module.
4. **Extra annotations.** `MapAnnotationProviding` + `register(annotationProvider:)`, same diff, same bitmaps. For furniture later
   phases add. `PinContent.Kind` is the closed list of looks; add a case there (and its artwork in `PinArtwork`) if a new look is
   needed: that is the one place Core would change.
5. **Controls** (the glass cluster) act through `MapSession` only: `locationButtonTapped()`, `zoomIn()`, `zoomOut()`,
   `resetNorth()`, `toggle3D()`, and read `tracking`, `heading`, `pitch`, `mode`. They never reach the map view. The compass needle
   rotates by `session.heading`.
6. **Insets.** Shells call `session.setInsets(MapInsets(mark:, framing:))`. `mark` is what MapKit places the Apple Maps mark and
   Legal link by (the controller applies it: layout margins on iOS, additional safe-area insets on Mac); `framing` is the rectangle
   the camera frames inside, measured from the edges of the view (the sidebar, inspector and sheet are over the map). **The camera
   never gives `framing` to MapKit as padding**: MapKit measures inside its own visible area (the view less its safe area and
   layout margins), so the controller reads that area and works every camera out in the view's own points
   (`MapController.fitTarget`), framing inside the larger of `framing` and what MapKit leaves out (`MapSession.framingInsets`).
   Zero means zero: pass the margins you want on every side. `-IterMapCameraTrace YES` logs the size, the insets, each command and
   where the camera settled (`CameraTrace`).
7. **Selection both ways.** Panel → `session.select(_:from: .panel)`; the map writes `session.select(_:from: .map)` on a tap and
   `clearSelection()` on a tap on empty map. Clusters are not selectable: a tap calls `session.clusterTapped(members:)`.
8. **Dragging an own spot (Mac).** Specs for own spots carry `isDraggable` on macOS; when the drag ends the controller calls
   `onPinMoved(selection, coordinate)`.
9. **Mac gestures that MapKit does not report** (scroll wheel zoom is reported as a region change like any other): the controller
   classifies a camera move as the user's when no `CameraCommand` and no tracking mode caused it (`ProgrammaticMoveTracker`), so no
   gesture recognisers are needed on either platform.

## Rules this folder keeps

- No private API of any kind: no selector looked up by name, no key-value access to underscore-prefixed properties, no glass
  variant. The phase 1 gate greps this folder for those patterns and must find nothing.
- No SwiftUI `Map`. No value in an update pass that changes every pass.
- Pins are content: solid plates, no glass, no material (G1). The pin artwork never reads the SwiftUI environment; the palette
  arrives as a value so a cached bitmap is for exactly one scheme and contrast.
- Nothing moves the camera except a `CameraCommand` from `MapSession` (DESIGN.md 3.6, a closed list).
