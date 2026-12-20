import SwiftUI
import IterUI

/// Where a panel screen is drawn (DESIGN 1: one set of views, adapting to the container it is given).
public enum PanelPresentation: Sendable, Hashable {
    /// The iPhone sheet (and iPad Slide Over): 16 pt margins, 44 pt touch rows.
    case sheet
    /// The Mac and iPad sidebar column: the same content as a sidebar list, rows 28 or 40 high on the Mac.
    case sidebar
    /// The trip inspector (Mac, iPad): the same views at 380 to 560 pt.
    case inspector

    public static var platform: PanelPresentation {
        #if os(macOS)
        .sidebar
        #else
        .sheet
        #endif
    }
}

public extension EnvironmentValues {
    @Entry var panelPresentation: PanelPresentation = .platform
}

/// The panel's own numbers (DESIGN 2): margins 16 on the iPhone and iPad, 12 on the Mac.
enum PanelMetrics {
    static var margin: CGFloat {
        #if os(macOS)
        12
        #else
        16
        #endif
    }

    /// The top row: 48 high, the field filling it, then 8, then a 44 circle (28 on the Mac).
    static var topRowHeight: CGFloat {
        #if os(macOS)
        36
        #else
        48
        #endif
    }
    static var fieldHeight: CGFloat {
        #if os(macOS)
        28
        #else
        44
        #endif
    }
    static var circle: CGFloat {
        #if os(macOS)
        28
        #else
        44
        #endif
    }

    /// The touch target of anything small: 44 on iOS, 28 on the Mac (DESIGN 9).
    static var target: CGFloat { IterSize.hitTargetPlatform }

    /// A panel narrower than this is the docked Mac card or Slide Over: tiles go two by two, labels drop to symbols (DESIGN 2.4).
    static let narrowBelow: CGFloat = 300

    /// Next light's least height: 184 [142] pt, and 22 [16] more with the terrain line (DESIGN 2.4 module 3).
    static func nextLightHeight(hasTerrain: Bool) -> CGFloat {
        #if os(macOS)
        142 + (hasTerrain ? 16 : 0)
        #else
        184 + (hasTerrain ? 22 : 0)
        #endif
    }

    /// Why opens as a popover from its link on the Mac and as a disclosure under Next light on the iPhone and iPad (DESIGN 2.4 module 3a).
    static var whyIsPopover: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// Sun and Moon's least height 138 [104]; Sky at the window's 198 [154] (DESIGN 2.4).
    static var sunMoonHeight: CGFloat {
        #if os(macOS)
        104
        #else
        138
        #endif
    }
    static var skyHeight: CGFloat {
        #if os(macOS)
        154
        #else
        198
        #endif
    }
}
