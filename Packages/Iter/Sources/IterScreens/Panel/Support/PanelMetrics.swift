import SwiftUI
import IterUI

/// Where a panel screen is drawn (DESIGN 1: one set of views, adapting to the container it is given).
public enum PanelPresentation: Sendable, Hashable {
    /// The iPhone sheet (and iPad Slide Over): 16 pt margins, 44 pt touch rows.
    case sheet
    /// The Mac and iPad sidebar column: the same content as a sidebar list, rows 28 or 40 high on the Mac. The trip inspector (Mac, iPad)
    /// draws the same way: no view differs in it.
    case sidebar

    public static var platform: PanelPresentation {
        #if os(macOS)
        .sidebar
        #else
        .sheet
        #endif
    }
}

extension PanelPresentation {
    /// The width of a row's symbol and the gap after it: a circle (36, scaled with the text) and 12 in the sheet; the bare 16 pt symbol and 8 in a
    /// sidebar. Every row's text starts after both, and so does the Ask Iter row's.
    func symbolWidth(circle: CGFloat) -> CGFloat { self == .sheet ? circle : PanelMetrics.sidebarSymbol }
    var symbolGap: CGFloat { self == .sheet ? PanelMetrics.symbolGap : PanelMetrics.sidebarGap }
}

extension PanelPresentation {
    /// The air under the Go tray's facts: 4 in the sheet, which already keeps the home indicator's area clear, and 16 on the Mac and iPad
    /// (DESIGN 7.1, L4). The Mac's margin is 12, but its tray keeps the 16 the iPad's does.
    var goTrayBottom: CGFloat { self == .sheet ? 4 : 16 }
}

public extension EnvironmentValues {
    @Entry var panelPresentation: PanelPresentation = .platform

    /// What the trip header's Start Trip does, which only a host that hosts a Go controller for its window can supply: nil (the default) draws no Start Trip, and the name
    /// line holds Trip Settings, as for a trip that starts later. No host supplies it in the new shell today: nothing there can run a trip, and the button once swapped the
    /// trip for an empty "No trip running" tray with no way back (found 26 Dec). The button and its action are one value, so one cannot be drawn without the other.
    @Entry var panelStartTrip: (@MainActor () -> Void)? = nil

    /// What the trip level's Share circle does, which the host supplies: nil (the default) draws no Share on the trip's bar, because nothing answers it yet (a trip's Share is
    /// Send to iPhone and Export…, the Mac commands' work); a host that supplies the action turns the circle on and touches no layout, as `panelStartTrip` does for Start Trip.
    @Entry var panelTripShare: (@MainActor (UUID) -> Void)? = nil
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

    /// How far a small control's tappable area reaches past its drawing on each side, so a 20 pt line has a `target`-high area
    /// (`panelHitArea()`).
    static var hitSlop: CGFloat { (target - 20) / 2 }

    /// The circle that carries a row's symbol, and the gap after it: every row's text starts `symbolCircle + symbolGap` after the margin,
    /// and so does the Ask Iter row's (DESIGN 4.3).
    static let symbolCircle: CGFloat = 36
    static let symbolGap: CGFloat = 12

    /// In a sidebar a row's symbol is bare, 16 wide with 8 after it (DESIGN 4.3).
    static let sidebarSymbol: CGFloat = 16
    static let sidebarGap: CGFloat = 8

    /// A recent search in the sheet: 48 high (DESIGN 2.1).
    static let recentRowHeight: CGFloat = 48

    /// The air above and below a suggestion row's two lines (rows are 52 and 56 high at the default size).
    static let suggestionAir: CGFloat = 4

    /// The Ask Iter row (DESIGN 2.2): 60 high, corner 14, 12 of padding after its text.
    static let askRowHeight: CGFloat = 60
    static let askCorner: CGFloat = 14
    static let askTrailing: CGFloat = 12

    /// A symbol's slot in a line of text: wide enough for the confidence bars and the ridge symbol, so the words after them align.
    static let iconSlot: CGFloat = 20
    /// The gap between two columns of a module (Sky at the window, Sun and Moon).
    static let columnGap: CGFloat = 12

    /// A section's list header (footnote semibold) and a one-line state note (sample data, offline) are this high.
    static let listHeaderHeight: CGFloat = 28
    static let noteHeight: CGFloat = 26

    /// The leave-by arithmetic's least width as a popover (Mac, iPad).
    static let arithmeticPopoverWidth: CGFloat = 280
    /// The Why popover's width on the Mac.
    static let whyPopoverWidth: CGFloat = 340
    /// The Add Stop list as a popover over its row (Mac, iPad): 400 wide (a place's name, its score chip and the check on one line each) and 440 high, about six place rows and the header.
    static let addStopPopover = CGSize(width: 400, height: 440)
    /// An hour's column in Hour by hour: its padding and the corner of its shade.
    static let hourColumnInset: CGFloat = 6
    static let hourColumnCorner: CGFloat = 8
    /// A pushed level's bar: the circles and 4 pt of air.
    static var barHeight: CGFloat { circle + 4 }
    /// Hour by hour's least height.
    static let hoursHeight: CGFloat = 96
    /// The cloud bars keep at least this much width beside the values (Sky at the window stays two columns while they have it).
    static let cloudBarsMinWidth: CGFloat = 150
    /// Navigate, Resume and Close are 124 × 44; Start Trip is 112 × 44 (DESIGN 7.1, 2.5).
    static let trayButtonWidth: CGFloat = 124
    static let startTripWidth: CGFloat = 112
    /// The Go tray's small detent never grows past this (DESIGN 7.1); beyond it the facts row moves to the medium detent.
    static let goTrayCap: CGFloat = 280

    /// A panel narrower than this is the docked Mac card or Slide Over: tiles go two by two, labels drop to symbols (DESIGN 2.4).
    static let narrowBelow: CGFloat = 300

    /// The least width of a labelled action tile on the Mac's place card; where four do not get it, the row is the compact one.
    static let actionTileMin: CGFloat = 72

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

    /// Sun and Moon's least height 138 [104]; Sky at the window's 198 [134] (DESIGN 2.4; on the Mac 20 less than its 154, which held the source line).
    static var sunMoonHeight: CGFloat {
        #if os(macOS)
        104
        #else
        138
        #endif
    }
    static var skyHeight: CGFloat {
        #if os(macOS)
        134
        #else
        198
        #endif
    }
}
