import Foundation
import IterCosts

/// The words of the cost screens that are not figures, in DESIGN's words (the section is named on each group), and the spoken forms of
/// DESIGN 9. English literals, as `CostsText`'s are: no string catalogue yet. A word DESIGN does not give is asked for, not added.
public enum CostsWords {
    // The pairs (2.5: "Driving" is a total of driving time, "Drive" is one leg).
    public static let fuel = "Fuel"
    public static let lodging = "Lodging"
    public static let total = "Total"
    public static let dayTotal = "Day total"
    /// Summary's Days totals row, shown and spoken by this one word (2.12, frames 16 and 17; a row is spoken by the word it shows).
    public static let tripTotalsRow = "Trip"
    public static let distance = "Distance"
    public static let driving = "Driving"
    public static let drive = "Drive"
    public static let stops = "Stops"
    public static let leave = "Leave"
    public static let arrive = "Arrive"
    public static let arriveAbout = "Arrive about"

    // The price and the vehicle (2.5 Costs bar, 4.4, 6.3 "One word per thing", "Words settled").
    public static let yourPrice = "Your price"
    /// The trip's Summary level (2.12): its title, the Mac's menu item, and the Costs bar's foot row that opens it (one
    /// thing, one word).
    public static let summary = "Summary"
    public static let addPrompt = "Add"
    public static let useAverages = "Use Averages"
    // Undo names of the trip's cost settings, shared by the trip-cost model and Trip Settings. Clearing a typed price
    // is `useAverages`.
    public static let changeGasPrice = "Change Gas Price"
    public static let changeElectricityPrice = "Change Electricity Price"
    public static let changeVehicle = "Change Vehicle"
    public static let changeEconomy = "Change Economy"
    public static let chooseVehicle = "Choose Vehicle"
    public static let addPrice = "Add Price"
    public static let drivesEstimated = "drives estimated"
    /// A Total's caption with no vehicle chosen, where the Total is the Lodging alone: it tells this Total apart from a partly priced
    /// trip's, whose Total is "–" with no caption. Spoken with the total: "Total, 189 dollars, lodging only".
    public static let lodgingOnly = "lodging only"
    /// An unpriced leg's, and an unpriced stay's.
    public static let noPrice = "no price"
    /// The Custom economy field's refusal (Trip Settings and Summary), from `EconomyInput`'s own bounds, in the shape of
    /// `CostsText.priceRangeMessage`: "Enter mpg from 1.0 to 200.0".
    public static func customMPGRangeMessage(locale: Locale = .current) -> String {
        let range = EconomyInput.tenthsRange
        return "Enter mpg from \(CostsText.customMPG(Double(range.lowerBound) / 10, locale: locale)) to "
            + "\(CostsText.customMPG(Double(range.upperBound) / 10, locale: locale))"
    }
    /// The Custom economy field's unit and spoken words (Trip Settings and Summary; DESIGN 2.12, 2.13, 9).
    public static let mpgUnit = "mpg"
    public static let customEconomySpokenLabel = "Custom economy"
    /// "27.5 miles per gallon"; with no figure, the one empty-field sentence, "none entered, miles per gallon" (`noneEntered(_:)`).
    public static func customEconomySpokenValue(_ figure: String?) -> String {
        figure.map { "\($0) miles per gallon" } ?? noneEntered("miles per gallon")
    }
    /// A sum of money refused (a stay's total, the nightly budget), from `MoneyInput`'s own bound: "Enter an amount up to
    /// $10,000,000,000.00".
    public static func moneyRangeMessage(locale: Locale = .current) -> String {
        "Enter an amount up to \(CostsText.money(cents: MoneyInput.maxCents, locale: locale))"
    }
    /// 2.12.
    public static let regionalOffSummary = "Regional averages are off until their source is enabled"
    /// 2.13.
    public static let regionalOffSettings = "Off until their source is enabled"
    /// 6.6.
    public static let findingRegionalPrice = "Finding the regional price…"

    // Flags and notes (2.5, 2.12).
    public static let noPlaceToStay = "No place to stay"
    public static let costedOnGasOnly = "Costed on gas only."

    // A Fuel stop's Price here (2.4, 2a).
    public static let priceHereCaptionEmpty = "Prices every leg from here to your next priced fuel stop"

    /// "Entered Jun 11 · used on 2 legs": `entered` is `CostsText.entered`'s stamp, capitalised to open the caption.
    public static func priceHereCaptionTyped(entered: String, legs: Int) -> String {
        "\(entered.prefix(1).uppercased())\(entered.dropFirst()) · used on \(legs) \(legs == 1 ? "leg" : "legs")"
    }

    // The Garage and the vehicle sheet (2.14).
    public static let noVehicles = "No vehicles yet"
    public static let noVehiclesDetail = "Add one to see fuel costs."
    /// The button, and its undo name.
    public static let addVehicle = "Add Vehicle"
    // The Garage's other undo names.
    public static let editVehicle = "Edit Vehicle"
    public static let deleteVehicle = "Delete Vehicle"
    public static let setDefaultVehicle = "Set Default Vehicle"
    public static let enterManually = "Enter Manually"
    public static let vehicleDataUnreadable = "Vehicle data could not be read"
    /// The grade row's label, in the vehicle form (2.14) and in Trip Settings (2.13).
    public static let fuelGrade = "Fuel grade"
    /// The button above the iOS number and decimal pads that ends typing, in every cost view (the kit's InlineValueField, the vehicle form).
    public static let done = "Done"
    /// A sheet's leading button (2.8): the vehicle sheet's and Trip Settings' screens'.
    public static let cancel = "Cancel"
    /// An empty field, spoken (DESIGN 9): nothing typed is not "no price" or "no data". Every empty field says it one way, followed
    /// by its unit: the price field's "none entered, per gallon", the vehicle form's "none entered, miles per gallon".
    public static let noneEntered = "none entered"
    public static func noneEntered(_ unit: String) -> String { noneEntered + ", " + unit }
    /// 2.14, 2.12 Foot.
    public static let epaCredit = "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."

    // Trip Settings (2.13).
    public static let morningOf = "Morning Of"
    public static let eveningBefore = "Evening Before"
    public static let timeZonesNote = "Times are shown in each stop's own time zone."

    // A stop's card (2.4, 2a and 2b).
    public static let skipThisStop = "Skip this stop"
    public static let removeBooking = "Remove Booking"

    // A sheet left with changes typed (Trip Settings, the vehicle form). The house has no confirmation of this kind yet.
    public static let discardChangesTitle = "Discard Changes?"
    public static let discardChanges = "Discard Changes"
    public static let keepEditing = "Keep Editing"

    // Spoken (DESIGN 9). Each sentence follows its section's example word for word in its form.

    /// What VoiceOver says for a figure shown as "–": the cost core's `CostsText.unknownSpoken`, "no data", the kit's word for a missing
    /// value (IterUI's `CloudBars`), so the trip speaks as the rest of the app does. Ours: DESIGN 9 gives none.
    public static let spokenUnknown = CostsText.unknownSpoken

    /// A pair, label then value then caption (9): "Fuel, 48 dollars 64 cents, 15.7 gallons". It only joins: the parts come spoken
    /// already (`spokenMoney`, `spokenEnergy`, `spokenDistance`, `spokenDuration`).
    public static func pairSpoken(label: String, value: String, caption: String?) -> String {
        [label, value, caption].compactMap { $0 }.joined(separator: ", ")
    }

    /// "48 dollars 64 cents", "189 dollars", "5 cents"; `spokenUnknown` for nil.
    public static func spokenMoney(cents: Int?) -> String {
        cents.map { dollarsAndCents($0 / 100, centTenths: $0 % 100 * 10) } ?? spokenUnknown
    }

    /// "15.7 gallons", "125.3 kilowatt hours"; `spokenUnknown` without a figure or a vehicle.
    public static func spokenEnergy(tenths: Int?, unit: EnergyUnit?) -> String {
        guard let tenths, let unit else { return spokenUnknown }
        return "\(tenths / 10).\(tenths % 10) \(unit == .gallons ? "gallons" : "kilowatt hours")"
    }

    /// A price in words, the one form (DESIGN 9): "3 dollars 9.8 cents per gallon", "3 dollars 19.9 cents per gallon",
    /// "16 cents per kilowatt hour". Every spoken price of ours is this: a price field's value, a drive row's fuel line, By Leg's
    /// fuel cell, a source row, a passed-over price, the Fuel module. The tenth of a cent stays in figures ("9.8"), as DESIGN writes it.
    public static func spokenPrice(milli: Int, unit: EnergyUnit) -> String {
        "\(dollarsAndCents(milli / 1000, centTenths: milli % 1000)) per \(unitWord(unit))"
    }

    /// A drive row's fuel line (4.4, 9): "Fuel 5.5 gallons, 17 dollars 4 cents, at 3 dollars 9.8 cents per gallon", then `source` where the
    /// row shows one; "Fuel 5.5 gallons, no price" for a leg with none. A leg whose average is still being found is the model's own
    /// sentence, "Fuel 5.5 gallons, no data, Finding the regional price…", not this one. nil where the row has no fuel line, as for
    /// `CostsText.driveFuel`.
    public static func driveFuelSpoken(_ leg: LegCosts, unit: EnergyUnit?, source: String?) -> String? {
        guard let tenths = leg.energyTenths, let unit else { return nil }
        let amount = "\(fuel) \(spokenEnergy(tenths: tenths, unit: unit))"
        guard let cents = leg.fuelCents, let milli = leg.priceMilli else { return ["\(amount), \(noPrice)", source].compactMap { $0 }.joined(separator: ", ") }
        let line = "\(amount), \(spokenMoney(cents: cents)), at \(spokenPrice(milli: milli, unit: unit))"
        return [line, source].compactMap { $0 }.joined(separator: ", ")
    }

    /// A price field as VoiceOver reads it (DESIGN 9: label "Gas price", value "3 dollars 9.8 cents per gallon", then the TextField's
    /// "text field"): the value is `spokenPrice`. The field takes both apart (`.accessibilityLabel`, `.accessibilityValue`) so the
    /// amount is read once. Empty, the value is "none entered, per gallon": nothing typed is not "no price", which is an
    /// unpriced leg's or stay's word alone.
    public static func priceFieldSpoken(milli: Int?, unit: EnergyUnit) -> (label: String, value: String) {
        (unit == .gallons ? "Gas price" : "Electricity price",
         milli.map { spokenPrice(milli: $0, unit: unit) } ?? noneEntered("per \(unitWord(unit))"))
    }

    /// The trip's Your price field's caption while it has focus: a typed trip price takes over every leg a regional average
    /// prices now (6.6's order: a Fuel stop's own price outranks it and keeps its legs, and a leg still being found is not counted).
    /// "Replaces the regional average on 4 legs", "… on 1 leg"; nil when no leg is on an average. The trip's cost model and Trip
    /// Settings both call it, over the prices they show.
    public static func replacesRegionalAverage(_ prices: [LegPrice]) -> String? {
        let legs = prices.filter { if case .regional = $0.source { true } else { false } }.count
        return legs == 0 ? nil : "Replaces the regional average on \(legs) \(legs == 1 ? "leg" : "legs")"
    }

    /// A StatTable row read whole (DESIGN 9: a table with row and column headers, each totals row read by the word it shows): the row's header, then
    /// each column's header and its value in words. "Total, Distance 501.2 miles, Driving 10 hours 17 minutes, Fuel 48 dollars 64 cents,
    /// Lodging 189 dollars, Total 237 dollars 64 cents". The values come spoken already, a dash as `spokenUnknown`.
    public static func rowSpoken(_ header: String, _ cells: [(column: String, value: String)]) -> String {
        ([header] + cells.map { "\($0.column) \($0.value)" }).joined(separator: ", ")
    }

    /// A By Leg row's header (2.12), shown "1 · Great Falls → Logan Pass": "Leg 1, Great Falls to Logan Pass".
    public static func legSpoken(_ number: Int, from: String, to: String) -> String {
        "Leg \(number), \(from) to \(to)"
    }

    /// "175.0 miles", "1,050.3 kilometers": the cost core's one spoken distance (`CostsText.distanceSpoken(tenths:unit:)`);
    /// `spokenUnknown` for nil.
    public static func spokenDistance(tenths: Int?, unit: DistanceUnit) -> String {
        tenths.map { CostsText.distanceSpoken(tenths: $0, unit: unit) } ?? spokenUnknown
    }

    /// `CostsText.distance(whole:unit:locale:)` in words: "290 miles", "1 mile", "1,050 kilometers", "0 miles", grouped as the screen
    /// shows it (`CostsText.distanceSpoken(whole:unit:)`).
    public static func spokenDistance(whole: Int, unit: DistanceUnit) -> String {
        CostsText.distanceSpoken(whole: whole, unit: unit)
    }

    /// "10 hours 17 minutes", "1 hour", "7 minutes" (9: "Drive 1 hour 20 minutes"); `spokenUnknown` for nil.
    public static func spokenDuration(minutes: Int?) -> String {
        minutes.map(CostsText.drivingTotalSpoken) ?? spokenUnknown
    }

    /// "3 dollars 9.8 cents", "17 dollars 4 cents", "16 cents", "189 dollars": a part that is 0 is left out; both 0 is "0 dollars".
    private static func dollarsAndCents(_ dollars: Int, centTenths: Int) -> String {
        let cents = centTenths % 10 == 0 ? "\(centTenths / 10)" : "\(centTenths / 10).\(centTenths % 10)"
        return [dollars > 0 || centTenths == 0 ? "\(dollars) \(dollars == 1 ? "dollar" : "dollars")" : nil,
                centTenths > 0 ? "\(cents) \(centTenths == 10 ? "cent" : "cents")" : nil].compactMap { $0 }.joined(separator: " ")
    }

    private static func unitWord(_ unit: EnergyUnit) -> String { unit == .gallons ? "gallon" : "kilowatt hour" }
}
