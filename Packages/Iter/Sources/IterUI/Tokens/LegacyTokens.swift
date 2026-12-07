import SwiftUI

// What the old screens still read and DESIGN.md section 5 removes from `Design/tokens.json`.
//
// The old app's screens (IterScreens, the Mac and iOS shells, the widgets) keep compiling and rendering until phase 2
// deletes them. They read these names; the values below are the old ones, kept in code and not in the registry, so the
// design's token file holds the redesign and nothing else. Nothing new may use anything in this file. Phase 2 deletes the
// file with the last old screen.

public extension IterFont {
    static let titleSpot = legacy(.title, .semibold, .serif)
    static let titleSection = legacy(.title2, .semibold)
    static let bodyEmphasis = legacy(.body, .semibold)
    static let callout = legacy(.callout, .regular)
    static let secondary = legacy(.subheadline, .regular)
    static let moduleTitle = legacy(.subheadline, .semibold)
    static let captionStrong = legacy(.caption, .semibold)
    static let scoreLarge = legacy(.largeTitle, .semibold, mono: true)
    static let scoreMedium = legacy(.title3, .semibold, mono: true)
    static let scoreBadge = legacy(.caption, .semibold, mono: true)
    static let time = legacy(.body, .regular, mono: true)
    static let timeSmall = legacy(.footnote, .regular, mono: true)

    private static func legacy(_ style: TextStyleName, _ weight: FontWeightName, _ design: FontDesignName = .standard,
                               mono: Bool = false) -> Font {
        var f = Font.system(style.textStyle, design: design.swiftUI, weight: weight.swiftUI)
        if mono { f = f.monospacedDigit() }
        return f
    }
}

public extension IterEvent {
    /// The old low-confidence fade. Low confidence is a dashed outline and a word now (DESIGN 4.1).
    static let lowConfidenceOpacity = 0.85
}

public extension IterRadius {
    /// The old floating-panel corner. Panels use `ConcentricRectangle` now (DESIGN 5.3).
    static let panel: CGFloat = 16
}

public extension IterSize {
    /// The old control heights. Controls use `controlSize` now.
    static let controlHeight: CGFloat = 28
    static let controlHeightLarge: CGFloat = 36
    /// The old name of `hitTargetMac`.
    static let hitTarget: CGFloat = hitTargetMac
}

public extension IterGrid {
    /// The old row heights, 32 and 48, which the old screens lay their rows out with. The registry's `grid/row/single` and
    /// `grid/row/double` are the Mac sidebar's 28 and 40 now (`sidebarRowSingle`, `sidebarRowDouble`).
    static let rowSingle: CGFloat = 32
    static let rowDouble: CGFloat = 48
}
