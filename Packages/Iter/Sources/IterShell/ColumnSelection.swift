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
    /// A stop's road section asked for the vehicle chooser, which the Mac does not have as a page: the overview shows the Vehicle row's pop-up instead (`vehicleShown`).
    public private(set) var wantsVehicle = false
    /// The trip `page` was chosen for.
    public private(set) var trip: UUID?
    /// A launch state asked for Summary (`-IterPanel summary`): the overview is shown, and a render waits for its figures.
    public var summaryAsked: UUID?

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

    /// The vehicle chooser asked for: the trip's overview, with the Vehicle row's pop-up asked for.
    public func showVehicleChooser(of trip: UUID) {
        show(.overview, of: trip)
        wantsVehicle = true
    }

    public func vehicleShown() { wantsVehicle = false }

    /// The open trip changed to `new` (a different one, or none). A page chosen for another trip is over.
    public func tripChanged(to new: UUID?) {
        guard new != trip else { return }
        trip = new
        page = .overview
        wantsPrice = false
        wantsVehicle = false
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

    /// The vehicle chooser asked for (a stop's Choose Vehicle pushes `.tripVehicle`, a page the Mac does not have): the overview, what the column had pushed popped, with the Vehicle row's pop-up asked for.
    public func showVehicleChooser(trip: UUID) {
        navigator.showTrip(trip)
        column.showVehicleChooser(of: trip)
    }

    /// The top of the content column's stack changed. The Mac has no vehicle-chooser page and no Summary page, so what pushes one (a stop's road section; the `-IterPanel vehicle` and `summary` launch states) is answered with the overview, and for the chooser its Vehicle row's pop-up.
    public func columnTopChanged(to top: PanelRoute?) {
        switch top {
        case .tripVehicle(let asked)?: showVehicleChooser(trip: asked)
        case .tripSummary(let asked)?:   // Summary is the overview's: the same page, with its figures asked for before a shot is taken (`Shell2.isContentReady`)
            column.summaryAsked = asked
            select(.trip(asked))
        default: break
        }
    }

    /// The search field took focus with a found place's card open in the sidebar: the card closes (its level is popped, as Back does) instead of sitting under Suggestions, so Return then shows one
    /// Results page (RV2-M1). Nothing else is touched: with no card on top, it does nothing.
    public func closeCardForSearch() {
        guard case .place(let id)? = navigator.split.sidebar.last else { return }
        navigator.back(from: .place(id))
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
