import Foundation
import Observation
import IterFeatures
import IterScreens

/// What the root of the open trip's content column shows (DESIGN 1.4, REVIEW-12 section C): the trip's overview, or the page of the day selected in the sidebar. A stop or the Add Stop
/// page is not a root page: it is pushed over one of these in the column's own stack (`PanelPathSplit.inspector`), and the system's Back returns to it.
///
/// The trip it is about is kept with it, so a page chosen for one trip never shows for another: a different trip, or none, puts the overview back (`tripChanged`).
@MainActor @Observable
public final class TripColumn {
    public enum Page: Equatable, Sendable { case overview, day }

    public private(set) var page = Page.overview
    /// An Add Price on a day's page has asked the overview for its Fuel box (REVIEW-12: "a drive row's Add Price jumps there"); the overview scrolls to it and says so (`priceShown`).
    public private(set) var wantsPrice = false
    /// The trip `page` was chosen for.
    public private(set) var trip: UUID?

    public init() {}

    public func show(_ page: Page, of trip: UUID) {
        self.page = page
        self.trip = trip
    }

    /// Add Price: the trip's overview, with the Fuel box asked for.
    public func showPrice(of trip: UUID) {
        show(.overview, of: trip)
        wantsPrice = true
    }

    public func priceShown() { wantsPrice = false }

    /// The open trip changed to `new` (a different one, or none). A page chosen for another trip is over.
    public func tripChanged(to new: UUID?) {
        guard new != trip else { return }
        trip = new
        page = .overview
        wantsPrice = false
    }
}

extension Shell2 {
    /// The page the open trip's content column shows at its root.
    public var tripPage: TripColumn.Page {
        guard let trip = navigator.split.trip, column.trip == trip else { return .overview }
        return column.page
    }

    /// What the sidebar highlights: a place whose card is open in the sidebar's stack, else the open trip (its overview), else the selected day of the open trip.
    public var sidebarSelection: SidebarItem? {
        if case .place(let id)? = navigator.split.sidebar.last { return .place(id) }
        guard let trip = navigator.split.trip else { return nil }
        guard tripPage == .day else { return .trip(trip) }
        return .day(trip: trip, day: models.buildModel(for: trip).selectedDay ?? 0)
    }

    /// A drive row's Add Price, or the day page's: the trip's overview (what the column had pushed over its root goes) with its Fuel box asked for. A trip not open is opened.
    public func showPrice(trip: UUID) {
        navigator.showTrip(trip)
        column.showPrice(of: trip)
    }

    /// A choice in the sidebar. A trip opens at its overview, a day opens its trip (if another is open, that one closes: one trip is open at a time) on that day's page, a place opens
    /// its card. Whatever the column had pushed over its root page (a stop, Add Stop) goes: the choice is a different page.
    public func select(_ item: SidebarItem?) {
        switch item {
        case nil: break
        case .trip(let id):
            navigator.showTrip(id)
            column.show(.overview, of: id)
        case .day(let trip, let day):
            navigator.showTrip(trip)
            models.buildModel(for: trip).selectDay(day)
            column.show(.day, of: trip)
        case .place(let id):
            models.openPlace(id)
            navigator.showPlace(id)
        }
    }
}
