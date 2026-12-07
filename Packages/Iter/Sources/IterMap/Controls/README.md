# IterMap/Mac, Overlays, Controls

What the shells use from here (DESIGN.md 3.4 to 3.7). Core's contract is in `Core/README.md`.

| Folder | What it gives a shell |
|---|---|
| `Mac/` | `IterMapView(session:extensions:)` for macOS: an `NSViewRepresentable` over the session's one `MKMapView` (the same API as the iOS host). |
| `Overlays/` | `IterMapStandard.extensions()`: the weather imagery, the searched area, the route (with Go's driven part) and the light-direction lines, as `MapExtension`s. Pass the list to the host; it installs each once. Leg direction marks and leg labels are Core's annotations. |
| `Controls/` | `MapControlCluster(session:)` (custom glass cluster 1 of 2), `MapInsetsPolicy` (the inset arithmetic of 3.7), `mapSurface(_:)`, `mapSurfaceSpace()` and `publishesMacMapInsets(to:)` (read the surfaces' real frames). |

## The rules a shell must keep

1. **`MapInsets.mark` is what is added to the system's safe area, not the total.** On the Mac `additionalSafeAreaInsets` adds to the
   map's own safe area, which already holds the toolbar; on iPhone UIKit adds the safe area to the layout margins, so 104 set as the
   bottom margin reads back as 138 with a 34 pt home indicator. Measured in the probe on both. `MapInsetsPolicy.mac` and `.phone`
   take the container's real safe area and subtract it. Do not set `mark` by hand.
2. **The Mac mark follows the insets** (checked in `build/m2` captures: sidebar 320 plus a 360 card put the Apple Maps mark and the
   Legal link at x = 692, right of the card). The fallback of 3.7 (end the map at the sidebar's edge) is not needed.
3. The map ignores the safe area (it draws under the toolbar); **the control cluster does not** (it sits 12 under the toolbar, 8 under
   the status bar) and adds `mark.top`, `mark.trailing` and, on the Mac, `mark.bottom`.
4. Annotations draw over the mark and the Legal link when the user pans a pin under them; only the insets keep them clear at rest.
5. No glass on glass: the cells inside the capsules are plain buttons. No private API; `grep` for it finds nothing in this tree.

## The probe

`-IterMapProbe YES` (render copy and Debug builds; `Rig/Shared/MapProbe.swift`) shows only this layer. Switches are listed at the top of that file.
