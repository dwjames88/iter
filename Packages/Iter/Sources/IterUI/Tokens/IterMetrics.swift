import SwiftUI

private func d(_ name: String) -> CGFloat { CGFloat(TokenValues.dimension(name)) }

/// 8-pt spacing scale. `xs` (4) is only for hairline-tight pairs; `md` (12) and `xxs` (2) stay for old code and are not used in new layout.
public enum IterSpace {
    public static let xxs = d("space/xxs")
    public static let xs = d("space/xs")
    public static let sm = d("space/sm")
    public static let md = d("space/md")
    public static let lg = d("space/lg")
    /// The standard macOS sheet margin (20).
    public static let sheet = d("space/sheet")
    public static let xl = d("space/xl")
    public static let xxl = d("space/xxl")
}

/// The invisible layout grid: lanes, insets and row heights (see Design/HIERARCHY.md).
public enum IterGrid {
    public static let unit = d("grid/unit")
    public static let inset = d("grid/inset")
    public static let laneGap = d("grid/lane/gap")
    public static let disclosureLane = d("grid/lane/disclosure")
    /// Mac only: a one-line and a two-line sidebar row (28 and 40, which the system list sets).
    public static let sidebarRowSingle = d("grid/row/single")
    public static let sidebarRowDouble = d("grid/row/double")
    /// iOS rows.
    public static let rowTouch = d("grid/row/touch")
}

/// What is left of the old chip tokens: the map pin label's shadow and scale, and the score under which a chip gets a
/// hairline. The chip's own sizes are `ScoreChipMetrics` (DESIGN 4.1); `IterChip` is the same type under its Figma name.
public enum IterEvent {
    public static let pinShadowRadius = d("event/pinShadowRadius")
    public static let pinShadowRadiusSelected = d("event/pinShadowRadiusSelected")
    /// A scale factor, stored as a dimension token.
    public static let pinScaleSelected = d("event/pinScaleSelected")
    public static let hairlineBelowScore = d("event/hairlineBelowScore")
}

public typealias IterChip = IterEvent

/// Debug layout-grid overlay opacities (ratios stored as dimension tokens).
public enum IterDebug {
    public static let gridOpacity = Double(TokenValues.dimension("debug/gridOpacity"))
    public static let laneOpacity = Double(TokenValues.dimension("debug/laneOpacity"))
}

public enum IterRadius {
    public static let badge = d("radius/badge")
    public static let control = d("radius/control")
    public static let card = d("radius/card")
    /// A module's corner: a fixed content shape inside a system panel (16 iOS, 12 Mac).
    public static let module = platform(ios: "radius/module/ios", mac: "radius/module/mac")
}

/// A token that has an iOS and a Mac value (`<name>/ios`, `<name>/mac`), read for the platform this is compiled for.
func platform(ios: String, mac: String) -> CGFloat {
    #if os(macOS)
    d(mac)
    #else
    d(ios)
    #endif
}

/// Modules, the timeline and the light bar (DESIGN 5.3).
public enum IterModuleMetrics {
    /// Padding on all four sides of every module. Module heights are minimums.
    public static let padding = platform(ios: "module/padding/ios", mac: "module/padding/mac")
}

public enum IterTimelineMetrics {
    /// From the end of the time lane to the spine's centre.
    public static let spineGap = platform(ios: "timeline/spineGap/ios", mac: "timeline/spineGap/mac")
    /// From the spine's centre to the content.
    public static let contentGap = platform(ios: "timeline/contentGap/ios", mac: "timeline/contentGap/mac")
}

public enum IterLightBarMetrics {
    public static let height = platform(ios: "lightBar/height/ios", mac: "lightBar/height/mac")
}

public enum IterSize {
    public static let badgeHeightCompact = d("size/badge/heightCompact")
    public static let badgeHeight = d("size/badge/height")
    public static let badgeHeightLarge = d("size/badge/heightLarge")
    public static let badgeMinWidth = d("size/badge/minWidth")
    public static let mapPin = d("size/mapPin")
    public static let mapPinSelected = d("size/mapPinSelected")
    public static let hitTargetMac = d("size/hitTargetMac")
    public static let hitTargetTouch = d("size/hitTargetTouch")
    /// The pointer or touch target for the platform this is compiled for.
    public static let hitTargetPlatform = platform(ios: "size/hitTargetTouch", mac: "size/hitTargetMac")
    /// Map plates (DESIGN 5.3). Pins are drawn by the map layer; the sizes live here so the chip and the pin agree.
    public static let pinPlate = CGSize(width: d("size/pinPlate/width"), height: d("size/pinPlate/height"))
    public static let clusterPlate = CGSize(width: d("size/clusterPlate/width"), height: d("size/clusterPlate/height"))
    public static let legDirection = d("size/legDirection")
    /// The selected result plate: 96 wide with a 24-hour clock, 112 with a 12-hour clock.
    public static func pinPlateSelected(twelveHour: Bool) -> CGSize {
        CGSize(width: d(twelveHour ? "size/pinPlateSelected/width12" : "size/pinPlateSelected/width24"), height: d("size/pinPlateSelected/height"))
    }
    public static let iconSmall = d("size/icon/small")
    public static let iconMedium = d("size/icon/medium")
    public static let iconLarge = d("size/icon/large")
    public static let confidenceMark = d("size/confidenceMark")
    public static let imageStripHeight = d("size/imageStripHeight")
    public static let lightRingSmall = d("size/lightRing/small")
    public static let lightRingMedium = d("size/lightRing/medium")
    public static let lightRingLarge = d("size/lightRing/large")

    public static let timelineHeight = d("chart/timelineHeight")
    public static let timelineAxisHeight = d("chart/timelineAxisHeight")
    public static let arcHeight = d("chart/arcHeight")
    public static let arcMarker = d("chart/arcMarker")
    public static let hourlyTintHeight = d("chart/hourlyTintHeight")
    public static let windowMinWidth = d("chart/windowMinWidth")

    public static let sidebarMin = d("layout/sidebarMin")
    public static let sidebarIdeal = d("layout/sidebarIdeal")
    public static let sidebarMax = d("layout/sidebarMax")
    public static let listMin = d("layout/listMin")
    public static let listIdeal = d("layout/listIdeal")
    public static let listMax = d("layout/listMax")
    public static let listColumnMin = d("layout/listColumnMin")
    public static let detailMin = d("layout/detailMin")
    public static let inspectorMin = d("layout/inspectorMin")
    public static let inspectorIdeal = d("layout/inspectorIdeal")
    public static let inspectorMax = d("layout/inspectorMax")
    public static let imageRequestWidth = d("layout/imageRequestWidth")
    public static let mainWindowMinWidth = d("layout/windowMinWidth")
    public static let windowMinHeight = d("layout/windowMinHeight")
}

public enum IterStroke {
    public static let hairline = d("stroke/hairline")
    public static let thin = d("stroke/thin")
    public static let regular = d("stroke/regular")
    public static let thick = d("stroke/thick")
    public static let route = d("stroke/route")
    public static let routeInactive = d("stroke/routeInactive")
    public static let routeCasing = d("stroke/routeCasing")
    public static let dashLength = d("stroke/dashLength")
    public static let dashGap = d("stroke/dashGap")
    public static let focusRingWidth = d("stroke/focusRingWidth")
    public static let focusRingOffset = d("stroke/focusRingOffset")
}
