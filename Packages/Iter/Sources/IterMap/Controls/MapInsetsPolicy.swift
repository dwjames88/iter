import Foundation
import IterFeatures

/// The two inset sets of DESIGN.md 3.7 worked out from the surfaces over the map, as pure arithmetic. A shell measures its surfaces
/// (a `GeometryReader` on each, never a constant) and asks here what to give `MapSession.setInsets(_:)`.
///
/// `mark` is what MapKit places the Apple Maps mark and the Legal link by; `framing` is the camera's edge padding and the rectangle
/// the camera rules test against: the same rectangle less 16 on every side, and less the control column on the trailing side.
public enum MapInsetsPolicy {
    /// The gap between the framing area and whatever is over the map (3.7).
    public static let framingMargin = 16.0
    /// The gap between the control cluster and the edge of the visible map (3.5).
    public static let controlEdgeGap = 12.0
    /// The width of the control column, edge gap included: where a pin must not sit under a control.
    public static func controlColumn(cell: Double) -> Double { cell + controlEdgeGap }

    /// The cell of the control stack: 44 on iPhone and iPad, 36 on the Mac (3.5).
    public static var platformCell: Double {
        #if os(macOS)
        MapControlMetrics.macCell
        #else
        MapControlMetrics.touchCell
        #endif
    }

    // MARK: Mac

    /// What is over the Mac map, from the real frames: the toolbar's height, the sidebar's width, the floating card's width (zero when
    /// it is not showing) and the inspector's width.
    public struct MacSurfaces: Equatable, Sendable {
        public var toolbarHeight: Double
        public var sidebarWidth: Double
        public var cardWidth: Double
        public var inspectorWidth: Double

        public init(toolbarHeight: Double = 0, sidebarWidth: Double = 0, cardWidth: Double = 0, inspectorWidth: Double = 0) {
            self.toolbarHeight = toolbarHeight
            self.sidebarWidth = sidebarWidth
            self.cardWidth = cardWidth
            self.inspectorWidth = inspectorWidth
        }
    }

    /// The card floats 12 pt from the sidebar's edge and is 360 wide; the mark sits to its right, 12 beyond it (3.7).
    public static let cardGap = 12.0

    /// Mac (3.7). The surfaces' insets, as the distance from the window's edge to the free map, are `absolute`; the framing area is
    /// that less 16 and less the control column.
    ///
    /// **`mark` is what is added to the system's own safe area, not the total.** `additionalSafeAreaInsets` adds to the safe area the
    /// map view already has, and a map under a full-size toolbar already has the toolbar in it (measured in the probe: the title bar's
    /// 32 pt is in `safeAreaInsets` before anything is added, and adding "toolbar height" again put the scale and the mark 32 pt too
    /// far in). So `mark` is `absolute` less `systemSafeArea`, never below zero. Pass the container's real safe area
    /// (`publishesMacMapInsets` reads it for you); with none (the default) the mark is the total, which is right for a map in a plain
    /// view.
    public static func mac(_ surfaces: MacSurfaces, systemSafeArea: MapEdgeInsets = .zero, cell: Double = MapControlMetrics.macCell) -> MapInsets {
        let leading = surfaces.sidebarWidth + (surfaces.cardWidth > 0 ? surfaces.cardWidth + cardGap : 0)
        let absolute = MapEdgeInsets(top: max(surfaces.toolbarHeight, systemSafeArea.top), leading: max(leading, systemSafeArea.leading),
                                     bottom: systemSafeArea.bottom, trailing: max(surfaces.inspectorWidth, systemSafeArea.trailing))
        let mark = MapEdgeInsets(top: max(0, absolute.top - systemSafeArea.top), leading: max(0, absolute.leading - systemSafeArea.leading),
                                 bottom: max(0, absolute.bottom - systemSafeArea.bottom),
                                 trailing: max(0, absolute.trailing - systemSafeArea.trailing))
        let framing = MapEdgeInsets(top: absolute.top + framingMargin, leading: absolute.leading + framingMargin,
                                    bottom: absolute.bottom + framingMargin,
                                    trailing: absolute.trailing + framingMargin + controlColumn(cell: cell))
        return MapInsets(mark: mark, framing: framing)
    }

    // MARK: iPhone

    /// The sheet's resting positions, for the phone (3.7).
    public struct PhoneSheet: Equatable, Sendable {
        /// The height of the sheet at the lowest resting detent of the panel's current root (Home, Go): the mark sits above it.
        public var lowestRestingDetent: Double
        /// The gap between the sheet and the screen's bottom edge.
        public var sheetInset: Double
        /// The sheet's top now, as a distance up from the screen's bottom edge: the camera frames above it at small and medium.
        public var currentTop: Double

        public init(lowestRestingDetent: Double, sheetInset: Double, currentTop: Double) {
            self.lowestRestingDetent = lowestRestingDetent
            self.sheetInset = sheetInset
            self.currentTop = currentTop
        }
    }

    /// The mark's gap above the sheet's lowest resting position (G36: 10 pt above).
    public static let markGapAboveSheet = 10.0

    /// How far MapKit pads the Apple Maps mark's ink inside the bottom margin it is given: the margin is where MapKit's own views
    /// for the mark end, and the ink ends 8 pt above that (the logo's own padding). Measured with the probe (`-IterMapProbeMark YES`,
    /// `docs/redesign/map-perf/ink.py`), a margin of 104 on a map with the sheet stand-in's top at 94:
    /// - iPhone 17 Pro, iOS 26.5: ink 112.0 pt above the bottom edge, 8.0 above the margin;
    /// - iPhone Duo, iOS 27.2: ink 112.0, 8.0 above the margin;
    /// - iPad, iOS 26.5: the logo's view ends 101 and the Legal link's 114 above the bottom for that margin, as on both phones (the
    ///   ink is the same 8 inside it; the iPad shot's own ink column is crossed by map labels, so it cannot be read from pixels).
    /// Three runtimes agree, so it is a constant, taken off the margin: the ink then sits `markGapAboveSheet` above the sheet.
    public static let markInkPadding = 8.0

    /// iPhone (3.7): the mark's ink sits 10 pt above the sheet's lowest resting position, that is `lowestRestingDetent + sheetInset +
    /// 10` up from the screen's bottom edge (104 on Home, 204 in Go); MapKit pads the ink 8 pt inside the margin it is given
    /// (`markInkPadding`), so the margin is 96 on Home and 196 in Go. It changes only when the root or the text size changes, and does
    /// not follow the sheet upward, so the mark is covered only while the sheet is raised. The framing area is the map above the
    /// sheet's current top, less 16 on every side, less the control stack's column on the trailing side.
    ///
    /// **`mark` is what is added to the system's safe area, not the total**: UIKit adds the safe area to a view's layout margins, so
    /// 104 set on a map with a 34 pt home-indicator inset is a margin of 138 (measured in the probe: `directionalLayoutMargins.bottom`
    /// read back 138 and the mark sat 34 pt above where 3.7 puts it). So `mark.bottom` is the distance less the ink's padding and less
    /// the safe area's bottom, never below zero. Pass the container's real safe area; with none, `mark` is the total.
    public static func phone(_ sheet: PhoneSheet, systemSafeArea: MapEdgeInsets = .zero, cell: Double = MapControlMetrics.touchCell) -> MapInsets {
        let bottom = sheet.lowestRestingDetent + sheet.sheetInset + markGapAboveSheet
        let mark = MapEdgeInsets(top: 0, leading: 0, bottom: max(0, bottom - markInkPadding - systemSafeArea.bottom), trailing: 0)
        let framing = MapEdgeInsets(top: systemSafeArea.top + framingMargin, leading: systemSafeArea.leading + framingMargin,
                                    bottom: max(sheet.currentTop, bottom - markGapAboveSheet) + framingMargin,
                                    trailing: systemSafeArea.trailing + framingMargin + controlColumn(cell: cell))
        return MapInsets(mark: mark, framing: framing)
    }

    // MARK: iPad

    /// iPad, regular (3.7): leading = the sidebar's width when it shows, trailing = the inspector's when it shows. The framing area is
    /// the map between them less 16 and the control column.
    public static func pad(sidebarWidth: Double, inspectorWidth: Double, cell: Double = MapControlMetrics.touchCell) -> MapInsets {
        let mark = MapEdgeInsets(top: 0, leading: sidebarWidth, bottom: 0, trailing: inspectorWidth)
        let framing = MapEdgeInsets(top: framingMargin, leading: mark.leading + framingMargin, bottom: framingMargin,
                                    trailing: mark.trailing + framingMargin + controlColumn(cell: cell))
        return MapInsets(mark: mark, framing: framing)
    }
}
