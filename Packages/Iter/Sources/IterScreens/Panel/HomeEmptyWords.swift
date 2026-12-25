import Foundation

/// The empty library's sentence (DESIGN 3.1, "First launch, empty library"). On the iPhone and the iPad it ends with the touch gesture that drops a pin. The Mac has no touch,
/// and its own gesture for the same thing (DESIGN: Control-click the map, Drop Pin; ⇧⌘D) is not built yet (the Add menu's Drop Pin is disabled, Shell2Commands), so the Mac
/// says only what it can do.
enum HomeEmptyWords {
    static var deviceHasTouch: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    static func description(touch: Bool, locale: Locale) -> String {
        touch ? String(localized: "Plan a trip, search for a place, or touch and hold the map to drop a pin.", locale: locale,
                       comment: "Empty library: the iPhone and iPad sentence")
              : String(localized: "Plan a trip or search for a place.", locale: locale, comment: "Empty library: the Mac sentence (no touch, no drop-pin gesture yet)")
    }
}
