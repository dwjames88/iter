import Foundation
import IterCosts

/// Go's Tonight and Fuel modules and the Next Trip card's night line (DESIGN 7.1, 2.1, R11-5): pure builders over this model's last
/// recompute, which Go's modules call with the day or the leg they chose (no separate next-move model). Nothing here is kept, fetched or
/// written. They read only what the model publishes, so a view that calls one follows its recomputes.
extension TripCostsModel {
    /// Go ▸ Tonight: tonight's stay as booked, "Lodge at Whitefish Lake · WF-2231 · $189.00", "… · WF-2231 · 3 nights · $567.00"; on a
    /// night with no stay, `noPlaceToStay`. nil on the last day when no stay covers its night (7.1: "the module is absent"), for a day
    /// outside the trip, and before the first `update`. `arrival` and its zone are the plan's arrival there, which Go has;
    /// `arrivalIsAbout` says it is a forward-timed estimate (the day's `DayScheduleFacts.arriveIsAbout`), so it reads "about 5:19 PM".
    /// No default: every caller says which.
    public func tonight(dayIndex: Int, arrival: Date?, arrivalZone: TimeZone?, arrivalIsAbout: Bool) -> TonightValue? {
        guard bookedNights.indices.contains(dayIndex) else { return nil }
        let stay = bookedNights[dayIndex]
        guard stay != nil || dayIndex < bookedNights.count - 1 else { return nil }
        return TonightValue(title: CostsWords.tonight, booking: stay.map { booking($0, confirmation: true) }, noPlaceToStay: stay == nil,
                            arrival: arrival, arrivalZone: arrivalZone, arrivalIsAbout: arrivalIsAbout)
    }

    /// The Next Trip card's "Tonight" or "Tomorrow night" line (2.1): "Lodge at Whitefish Lake · $189.00", "… · 3 nights · $567.00",
    /// "No place to stay"; nil when the line is absent (the last day's night with no stay), for a day outside the trip, and before the
    /// first `update`.
    public func nightLine(dayIndex: Int) -> String? {
        guard bookedNights.indices.contains(dayIndex) else { return nil }
        if let stay = bookedNights[dayIndex] { return booking(stay, confirmation: false) }
        return dayIndex < bookedNights.count - 1 ? CostsWords.noPlaceToStay : nil
    }

    /// Go ▸ Fuel for the drive at `index` (`TripCostInputs.drives` order): the leg's fuel line exactly as its drive row shows it, "1.8 gal ·
    /// $5.58 at $3.098" (6.6), "5.5 gal · –" while its average is being found, and, as the one fuel figure on the screen, its source always,
    /// "Finding the regional price…" meanwhile. Whether the drive is an estimate is the tray's Facts' to say ("Drive · estimated", R11-9),
    /// from Go's live basis. `priceHere` is the Fuel stop's field, from `StopRoadModel.values`, when Go is at one: that model builds it and
    /// takes its edits. It is passed on where the road section offers it, by the one rule (`StopRoadModel.offersPriceHere(for:)`): on any
    /// trip that is not electric, so with no vehicle the module is the Choose Vehicle form with Price here beside it, per gallon with no
    /// grade (R18-14), and an electric vehicle is shown nothing gas-shaped, whatever the caller hands in. nil for an index with no drive.
    public func fuel(forDriveAt index: Int, priceHere: PriceFieldValue?) -> FuelModuleValue? {
        guard let inputs, driveFuel.indices.contains(index) else { return nil }
        let offered = StopRoadModel.offersPriceHere(for: inputs.vehicle) ? priceHere : nil
        guard let vehicle = inputs.vehicle else {
            return FuelModuleValue(title: CostsWords.fuel, line: nil, source: nil, sourceLines: [], spoken: nil, priceHere: offered,
                                   showsChooseVehicle: true)
        }
        let row = driveFuel[index], line = row.fuelLine ?? CostsText.unknown
        // His kWh price has no date to name (DESIGN 1.7), and an electric trip names no source anywhere (2.5, 2.12).
        let named = vehicle.kind != .electric, instant = now()
        let source = named ? CostsText.sourceText(prices[index].source, now: instant, timeZone: timeZone, locale: locale) : nil
        let sourceLines = named ? CostsText.sourceParts(prices[index].source, now: instant, timeZone: timeZone, locale: locale) : []
        // The drive row's sentence, then the source: the module always names it, the row only when its day has more than one source or
        // the average is being found, and then its sentence already ends with it. A drive still loading has no sentence of its own.
        let spoken = CostsWords.joinedSpoken([
            row.spoken ?? CostsWords.pairSpoken(label: CostsWords.fuel, value: CostsWords.spokenUnknown, caption: nil),
            row.sourceLine == nil ? source : nil,
        ])
        return FuelModuleValue(title: CostsWords.fuel, line: line, source: source, sourceLines: sourceLines, spoken: spoken,
                               priceHere: offered, showsChooseVehicle: false)
    }

    /// The one builder of a stay as booked (R11-5): its name, the confirmation on Go, the booking's own nights when more than one, and its
    /// whole total. It describes the booking, so a stay running past the trip's end still reads "3 nights · $567.00": the
    /// in-trip share is the Day pane's, Summary's and the Stay module's (7.1). A stay with no total shows none (2.1 acceptance 8:
    /// "Tomorrow night  Lodging in Page").
    func booking(_ stay: BookedNight, confirmation: Bool) -> String {
        CostsWords.joinedLine([stay.name, confirmation ? stay.confirmation : nil, stay.nights > 1 ? CostsText.nights(stay.nights) : nil,
                               stay.totalCents.map { CostsText.money(cents: $0, locale: locale) }])
    }
}

/// Words only Go's cost modules use: a word used in one place lives beside it.
extension CostsWords {
    /// Go ▸ Tonight's title (7.1).
    static let tonight = "Tonight"
    /// An estimated arrival as Tonight shows and says it, "about 5:19 PM" (2.5's "about", D3), around the time the view formatted.
    public static func aboutTime(_ time: String) -> String { "about \(time)" }
}
