import CoreGraphics
import Foundation

/// What the pictures of the map cover around their coordinate, in points (DESIGN.md 3.2), for the camera rules: "visible" means the
/// whole picture lies inside the framing area with `spare` to spare, not that its coordinate does (3.6). `IterMap` draws the
/// pictures and owns their metrics; these are the room each needs, and `IterMapTests` hold the two to each other.
///
/// Each footprint is the widest the picture can be, including the cluster a place can be absorbed into. A cluster is drawn at its
/// seed, a member of it, and the framing area is convex, so a cluster whose members all clear the area by their own footprints
/// clears it too: the rules need to know no clusters.
public enum MapPicture {
    /// The room to spare between a picture and the edge of the framing area (3.6).
    public static let spare = 8.0

    /// A result: the plate 64 x 28 and its tail 6 above the anchor at the tail's tip, the halo, and the cluster capsule 58 x 28 centred
    /// on the coordinate.
    public static let result = MapEdgeInsets(top: 38, leading: 36, bottom: 18, trailing: 36)
    /// A saved place or own spot: the circle 28 and its halo, or the cluster circle 32.
    public static let saved = MapEdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)
    /// A trip stop: the circle 28, or the cluster capsule 32 high that names its stops, which is at most 120 wide with its halo.
    public static let stop = MapEdgeInsets(top: 20, leading: 60, bottom: 20, trailing: 60)
    /// The dropped pin: the circle 36 with its ring and halo.
    public static let dropped = MapEdgeInsets(top: 28, leading: 28, bottom: 28, trailing: 28)

    /// The footprint that holds each of `footprints`.
    public static func union(_ footprints: [MapEdgeInsets]) -> MapEdgeInsets {
        footprints.reduce(MapEdgeInsets.zero) {
            MapEdgeInsets(top: max($0.top, $1.top), leading: max($0.leading, $1.leading), bottom: max($0.bottom, $1.bottom),
                          trailing: max($0.trailing, $1.trailing))
        }
    }

    /// Any place that can be a member of a cluster.
    public static let anyPlace = union([result, saved, stop])

    /// `footprint` and `spare` more on every side: what a camera command keeps free beside the framing insets.
    public static func withSpare(_ footprint: MapEdgeInsets) -> MapEdgeInsets {
        MapEdgeInsets(top: footprint.top + spare, leading: footprint.leading + spare, bottom: footprint.bottom + spare,
                      trailing: footprint.trailing + spare)
    }
}
