import Foundation

/// The Mac window's title (DESIGN 2.10: "Iter" is never shown; the title is the context, "Search" or the open trip's name; DESIGN 0.1 retires the stage name
/// "Find"). The system truncates a long name.
public enum Shell2WindowTitle {
    public static func text(tripName: String?, locale: Locale) -> String {
        tripName ?? String(localized: "Search", locale: locale, comment: "The Mac window's title when no trip is open (DESIGN 2.10)")
    }
}
