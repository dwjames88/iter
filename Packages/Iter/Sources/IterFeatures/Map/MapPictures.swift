import CoreGraphics
import Foundation

/// The room a camera rule keeps between a picture and the edge of the framing area (DESIGN.md 3.6: "visible means the whole picture"),
/// and the room a fit leaves.
///
/// The pictures themselves are not sized here. `IterMap` draws them and the host measures what it drew: a fit (`CameraFit`) is solved
/// against the real pictures at the zoom it ends on, so there is no table of sizes to keep equal to the artwork. The one size the
/// session knows is a selected pin's (`MapSession.selectedFootprint`), for the rules that pan to reveal it (3, 4 and 5).
public enum MapPicture {
    /// The room to spare between a picture and the edge of the framing area for a pin to count as visible (3.6): what the rules that
    /// only pan (3, 4, 5) ask for, and what the skip in rule 7 is judged on.
    public static let spare = 8.0

    /// The room a fit leaves between the union of its pictures and every edge of the framing area (3.6). A fit is the view the user is
    /// shown, not only the least camera that keeps a pin on screen: fitted to `spare` the pictures sat against the control column and
    /// the Apple Maps mark.
    public static let fitRoom = 40.0

    /// The footprint that holds each of `footprints`.
    public static func union(_ footprints: [MapEdgeInsets]) -> MapEdgeInsets {
        footprints.reduce(MapEdgeInsets.zero) {
            MapEdgeInsets(top: max($0.top, $1.top), leading: max($0.leading, $1.leading), bottom: max($0.bottom, $1.bottom),
                          trailing: max($0.trailing, $1.trailing))
        }
    }

    /// `footprint` and `spare` more on every side.
    public static func withSpare(_ footprint: MapEdgeInsets) -> MapEdgeInsets {
        MapEdgeInsets(top: footprint.top + spare, leading: footprint.leading + spare, bottom: footprint.bottom + spare,
                      trailing: footprint.trailing + spare)
    }
}
