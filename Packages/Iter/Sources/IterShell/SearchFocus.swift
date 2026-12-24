import Foundation
import IterFeatures

/// What the Mac's sidebar search field does with keyboard focus, as Apple's own Maps does it (the operator, 24 Dec: "the search bar cannot be
/// unselected"). Pure rules first, so they are read and tested without a window; `SearchFocusCoordinator` (macOS) applies them to the field.

/// What Escape does in the field (DESIGN 2.2 acceptance 4 and 5): with text it clears the text and the field stays in use; with none it ends the
/// editing and the search with it, so a second Escape always closes the results.
public enum SearchEscapeAction: Equatable, Sendable {
    case clearText
    case endEditing

    public static func forText(isEmpty: Bool) -> SearchEscapeAction { isEmpty ? .endEditing : .clearText }
}

/// What a window shows of an open trip and a card, reduced to what decides whether the field gives its focus up: a trip or a card OPENED (a result
/// chosen, a pin, a library row) ends the editing; one that closes does not, because focusing the field itself closes a floating card.
public struct SearchFocusRelease: Equatable, Sendable {
    public var trip: UUID?
    public var card: UUID?

    public init(trip: UUID?, card: UUID?) {
        self.trip = trip
        self.card = card
    }

    /// The trip and the top card of the navigator's path (a place or a stop).
    @MainActor public init(_ navigator: AppNavigator) {
        trip = navigator.split.trip
        card = navigator.path.reversed().lazy.compactMap { route -> UUID? in
            switch route {
            case .place(let id): id
            case .stop(_, let stop): stop
            default: nil
            }
        }.first
    }

    /// True when `new` has a trip or a card that `old` did not have: something was opened.
    public static func opened(from old: SearchFocusRelease, to new: SearchFocusRelease) -> Bool {
        (new.trip != nil && new.trip != old.trip) || (new.card != nil && new.card != old.card)
    }
}
