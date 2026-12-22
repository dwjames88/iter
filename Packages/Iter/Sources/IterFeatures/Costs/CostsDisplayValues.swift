import Foundation
import IterCosts
import IterModel

// What the cost views take: plain values of strings already formatted with `CostsText` and `CostsWords`, and small enums, so a view
// does no arithmetic and formats nothing but clock times and durations (in IterScreens, with IterUI's `TimeText`). An unknown figure
// is "–" (`CostsText.unknown`) or a nil, never a 0.

/// A label over a value, with an optional caption under it, as `FactPairs.Fact` takes it once the kit has captions: "Fuel"
/// "$48.64" "15.7 gal". It maps one to one onto `Fact(label, value, caption:, captionIsAction:, spoken:)`.
public struct CostPairValue: Hashable, Sendable {
    public var label: String
    public var value: String
    public var caption: String?
    /// The caption is a button with the caption as its title: "Choose Vehicle" under a Fuel of "–" (DESIGN 2.5).
    public var captionIsAction: Bool
    /// What VoiceOver reads for the pair (`CostsWords.pairSpoken`). With `captionIsAction` it holds the label and value only: the kit reads
    /// the action as its own element.
    public var spoken: String

    public init(label: String, value: String, caption: String?, captionIsAction: Bool = false, spoken: String) {
        self.label = label
        self.value = value
        self.caption = caption
        self.captionIsAction = captionIsAction
        self.spoken = spoken
    }
}

/// The Gas price line of a level (DESIGN 2.5, 6.6): "Gas price" "EIA Rocky Mountain average, week of Jun 7", or "Gas prices" "2 sources".
public struct GasLineValue: Hashable, Sendable {
    public var label: String
    public var value: String
    /// "$3.199 was for Regular" when the line names one source and a price was passed over for its grade.
    public var gradeNote: String?
    /// The value counts sources, and tapping it opens Summary.
    public var opensSummary: Bool

    public init(label: String, value: String, gradeNote: String?, opensSummary: Bool) {
        self.label = label
        self.value = value
        self.gradeNote = gradeNote
        self.opensSummary = opensSummary
    }
}

/// An InlineValueField's content (DESIGN 4.6): Your price, Price here, the electricity price.
public struct PriceFieldValue: Hashable, Sendable {
    /// "Your price"; for a Fuel stop's Price here, the grade, "Regular" (`CostsText.gradeName`), or "Price here" on a trip with no
    /// vehicle yet: DESIGN's "Regular, per gallon" is this label with `unit` after the field.
    public var label: String
    /// "$3.098"; nil when nothing is typed.
    public var text: String?
    /// "Add", shown while `text` is nil.
    public var prompt: String
    /// "per gallon" or "per kWh", after the field.
    public var unit: String
    /// "entered Jun 11", or a Fuel stop's "Prices every leg from here to your next priced fuel stop".
    public var caption: String?
    public var showsUseAverages: Bool
    /// "Use $3.098 (last used)".
    public var suggestion: String?
    /// "Your $3.098 was for Regular".
    public var gradeNote: String?
    /// What VoiceOver reads, apart so the amount is read once (`CostsWords.priceFieldSpoken`): the label "Gas price", the value "3 dollars
    /// 9.8 cents per gallon" or, empty, "none entered, per gallon"; the system adds "text field".
    public var spokenLabel: String
    public var spokenValue: String
    /// Shown under the field while it has focus, before he types: what a price typed here would change, "Replaces the regional average
    /// on 4 legs" (`CostsWords.replacesRegionalAverage`). nil for every other field, and when no leg is on an average.
    public var focusCaption: String?

    public init(label: String, text: String?, prompt: String, unit: String, caption: String?, showsUseAverages: Bool, suggestion: String?,
                gradeNote: String?, spokenLabel: String, spokenValue: String, focusCaption: String? = nil) {
        self.label = label
        self.text = text
        self.prompt = prompt
        self.unit = unit
        self.caption = caption
        self.showsUseAverages = showsUseAverages
        self.suggestion = suggestion
        self.gradeNote = gradeNote
        self.spokenLabel = spokenLabel
        self.spokenValue = spokenValue
        self.focusCaption = focusCaption
    }
}

/// What a price field's commit did.
public enum PriceEntryResult: Hashable, Sendable {
    case saved
    /// Nothing was written; the field shows this under it ("Enter a price from $0.500 to $20.000") and keeps the old value.
    case invalid(String)

    /// The refusal the field shows under it; nil when saved. The one reading of a result every price, figure and money field shares.
    public var message: String? {
        if case .invalid(let message) = self { return message }
        return nil
    }
}

/// The Costs bar (DESIGN 2.5): three pairs, the Gas price line and Your price. The trip has none when it has no stops. With no vehicle,
/// Fuel's caption is the Choose Vehicle button (`fuel.captionIsAction`), which pushes the Garage.
public struct CostsBarValues: Hashable, Sendable {
    public var fuel: CostPairValue
    public var lodging: CostPairValue
    public var total: CostPairValue
    /// nil with no vehicle, for an electric vehicle, and when no leg has a source to name.
    public var gasLine: GasLineValue?
    /// nil with no vehicle: the bar shows Choose Vehicle and no price field (DESIGN 2.5, frame 10). Summary and Trip Settings still take
    /// a price then.
    public var yourPrice: PriceFieldValue?

    public init(fuel: CostPairValue, lodging: CostPairValue, total: CostPairValue, gasLine: GasLineValue?, yourPrice: PriceFieldValue?) {
        self.fuel = fuel
        self.lodging = lodging
        self.total = total
        self.gasLine = gasLine
        self.yourPrice = yourPrice
    }
}

/// The header's cost pairs (DESIGN 2.5): Days "2 · 1 night", Distance "501.2 mi".
public struct TripHeaderCostValues: Hashable, Sendable {
    public var days: String
    public var distance: String

    public init(days: String, distance: String) {
        self.days = days
        self.distance = distance
    }
}

/// A Day pane's cost half (DESIGN 2.5); the schedule's half is `DayScheduleFacts`.
public struct DayCostValues: Hashable, Sendable, Identifiable {
    public var dayIndex: Int
    /// "267.8 mi".
    public var distance: String
    /// The Distance pair's value as VoiceOver reads it: "267.8 miles", "431.0 kilometers" (`CostsWords.spokenDistance`).
    public var distanceSpoken: String
    public var fuel: CostPairValue
    public var lodging: CostPairValue
    public var dayTotal: CostPairValue
    /// Only when the trip's priced legs have more than one source (R7-2).
    public var gasLine: GasLineValue?
    /// The "No place to stay" flag (a night before the last day that no stay covers).
    public var noPlaceToStay: Bool
    /// The "Drives estimated" line under the flags.
    public var drivesEstimated: Bool
    /// The Driving pair's minutes; nil while a drive is loading ("–"). Show `driving`, not these minutes formatted by the view.
    public var drivingMinutes: Int?
    /// The Driving pair's value, a sum of driving time: "5 h 14 min", "52 h 10 min", never days (`CostsText.drivingTotal`, R13-1); "–".
    public var driving: String
    /// "5 hours 14 minutes"; "no data" for "–".
    public var drivingSpoken: String
    /// What the fuel range check gives this day (DESIGN 6.7, R13-2, R14-2): one `.noFuelStop` per stretch whose range runs out on it, in trip
    /// order; on a day the check cannot vouch for, `.drivesEstimated(fuelRangeNotChecked: true)` when one of the day's own drives is not
    /// measured, else `.fuelRangeNotChecked`; [] with the check off, no vehicle, or nothing to say. The Day pane passes them to
    /// `DayPaneFlag.forDay(_:_:fuelRange:)`.
    public var fuelRangeFlags: [DayPaneFlag]

    public var id: Int { dayIndex }

    public init(dayIndex: Int, distance: String, distanceSpoken: String, fuel: CostPairValue, lodging: CostPairValue, dayTotal: CostPairValue,
                gasLine: GasLineValue?, noPlaceToStay: Bool, drivesEstimated: Bool, drivingMinutes: Int?, driving: String,
                drivingSpoken: String, fuelRangeFlags: [DayPaneFlag] = []) {
        self.dayIndex = dayIndex
        self.distance = distance
        self.distanceSpoken = distanceSpoken
        self.fuel = fuel
        self.lodging = lodging
        self.dayTotal = dayTotal
        self.gasLine = gasLine
        self.noPlaceToStay = noPlaceToStay
        self.drivesEstimated = drivesEstimated
        self.drivingMinutes = drivingMinutes
        self.driving = driving
        self.drivingSpoken = drivingSpoken
        self.fuelRangeFlags = fuelRangeFlags
    }
}

/// A drive row's fuel lines (DESIGN 4.4), for the kit's drive row.
public struct DriveFuelValue: Hashable, Sendable, Identifiable {
    /// The stop the drive arrives at.
    public var toStopID: UUID
    /// "5.5 gal · $17.04 at $3.098", or "5.5 gal · no price"; nil with no vehicle or while the drive loads.
    public var fuelLine: String?
    /// "Libby, entered Jun 11", only when the sources differ inside the row's day, and "Finding the regional price…" while the leg's
    /// average is found: the source on one line, and the sentence VoiceOver reads.
    public var sourceLine: String?
    /// The same source in its two lines, for a column narrower than `sourceLine` (DESIGN 4.4: "wrapped after its comma"): ["Libby,",
    /// "entered Jun 11"], ["Moab, Utah,", "entered Jun 11"]; one line while it is found; [] with no source line. Stack them; never split
    /// `sourceLine` (`CostsText.sourceParts`).
    public var sourceLines: [String]
    public var showsAddPrice: Bool
    /// The row's spoken fuel part (`CostsWords.driveFuelSpoken`); nil when the row has no fuel line.
    public var spoken: String?

    public var id: UUID { toStopID }

    public init(toStopID: UUID, fuelLine: String?, sourceLine: String?, sourceLines: [String], showsAddPrice: Bool, spoken: String?) {
        self.toStopID = toStopID
        self.fuelLine = fuelLine
        self.sourceLine = sourceLine
        self.sourceLines = sourceLines
        self.showsAddPrice = showsAddPrice
        self.spoken = spoken
    }
}

/// One Economy choice in Summary (DESIGN 2.12): "Combined" "32", "Highway" "39", "Custom"; the title is `FuelBasis.title`.
public struct EconomyOption: Hashable, Sendable, Identifiable {
    public var basis: FuelBasis
    public var title: String
    /// The vehicle's figure ("32"); nil for Custom, whose figure is the field's.
    public var value: String?
    public var isSelected: Bool

    public var id: FuelBasis { basis }

    /// The segment's title, the choice with its figure: "Combined 32", "Highway 39", "Custom" (DESIGN 2.12, 2.13).
    public var segmentTitle: String { [title, value].compactMap { $0 }.joined(separator: " ") }

    public init(basis: FuelBasis, title: String, value: String?, isSelected: Bool) {
        self.basis = basis
        self.title = title
        self.value = value
        self.isSelected = isSelected
    }

    /// The Economy choices for a vehicle, the one builder Summary and Trip Settings share (DESIGN 2.12, 2.13): Combined and Highway with
    /// the vehicle's figures ("32", "39"), Custom with none (its figure is the field's). [] for an electric vehicle, which is costed per
    /// kWh, and with no vehicle: the row is hidden rather than offering choices that move nothing.
    public static func options(for vehicle: Vehicle?, selected: FuelBasis, locale: Locale) -> [EconomyOption] {
        guard let vehicle, vehicle.kind != .electric else { return [] }
        return FuelBasis.allCases.map { basis in
            let figure: Double? = switch basis {
            case .combined: vehicle.combinedMPG
            case .highway: vehicle.highwayMPG
            case .custom: nil
            }
            return EconomyOption(basis: basis, title: basis.title, value: basis == .custom ? nil : CostsText.mpg(figure, locale: locale),
                                 isSelected: basis == selected)
        }
    }
}

extension PriceFieldValue {
    /// The Custom economy field, the one builder Trip Settings and Summary share (DESIGN 2.12, 2.13): "Custom" [27.5] "mpg", one decimal
    /// always (`CostsText.customMPG`); empty, with the prompt, before he types a figure.
    public static func customEconomy(mpg: Double?, locale: Locale) -> PriceFieldValue {
        let figure = mpg.map { CostsText.customMPG($0, locale: locale) }
        return PriceFieldValue(label: FuelBasis.custom.title, text: figure, prompt: CostsWords.addPrompt, unit: CostsWords.mpgUnit, caption: nil,
                               showsUseAverages: false, suggestion: nil, gradeNote: nil, spokenLabel: CostsWords.customEconomySpokenLabel,
                               spokenValue: CostsWords.customEconomySpokenValue(figure))
    }
}

/// One source of Summary's Vehicle and Price block, on two lines (DESIGN 2.12, R8-4).
public struct SourceRowValue: Hashable, Sendable {
    /// "EIA Rocky Mountain average · $3.098".
    public var title: String
    /// "week of Jun 7 · legs 1–5".
    public var detail: String
    public var gradeNote: String?
    /// The row read whole, in words: "EIA Rocky Mountain average, week of Jun 7, 3 dollars 9.8 cents per gallon, legs 1 to 5".
    public var spoken: String

    public init(title: String, detail: String, gradeNote: String?, spoken: String) {
        self.title = title
        self.detail = detail
        self.gradeNote = gradeNote
        self.spoken = spoken
    }
}

/// A totals row of a StatTable (DESIGN 4.6): Summary's Days totals, or By Leg's.
public struct StatRowValue: Hashable, Sendable {
    public var distance: String
    /// Driving (Days) or Drive (By Leg) in minutes; nil: "–". Show `driving`.
    public var drivingMinutes: Int?
    /// The totals row's Driving or Drive cell, a sum of driving time: "10 h 17 min", "52 h 10 min", never days (`CostsText.drivingTotal`,
    /// R13-1); "–". `spoken` says it in words.
    public var driving: String
    public var fuel: String
    /// By Leg's gallons ("15.7 gal"); nil for the Days row.
    public var fuelCaption: String?
    /// nil where the table has no Lodging column (By Leg).
    public var lodging: String?
    /// nil where the table has no Total column (By Leg).
    public var total: String?
    /// Under the Days table's Total with no vehicle chosen, "lodging only", as the Costs bar's Total; nil otherwise, and on By Leg.
    public var totalCaption: String?
    /// The row read whole (`CostsWords.rowSpoken` with header `CostsWords.total`).
    public var spoken: String

    public init(distance: String, drivingMinutes: Int?, driving: String, fuel: String, fuelCaption: String?, lodging: String?, total: String?,
                totalCaption: String?, spoken: String) {
        self.distance = distance
        self.drivingMinutes = drivingMinutes
        self.driving = driving
        self.fuel = fuel
        self.fuelCaption = fuelCaption
        self.lodging = lodging
        self.total = total
        self.totalCaption = totalCaption
        self.spoken = spoken
    }
}

/// One row of By Leg (DESIGN 2.12).
public struct LegRowValue: Hashable, Sendable {
    /// "1 · Great Falls → Logan Pass".
    public var title: String
    public var distance: String
    /// The Drive column's minutes, formatted by the view; nil: "–".
    public var driveMinutes: Int?
    /// "$17.04", or "–".
    public var fuel: String
    /// "5.5 gal at $3.098", or "no price".
    public var fuelCaption: String
    /// The row read whole (`CostsWords.rowSpoken` with header `CostsWords.legSpoken`).
    public var spoken: String

    public init(title: String, distance: String, driveMinutes: Int?, fuel: String, fuelCaption: String, spoken: String) {
        self.title = title
        self.distance = distance
        self.driveMinutes = driveMinutes
        self.fuel = fuel
        self.fuelCaption = fuelCaption
        self.spoken = spoken
    }
}

/// One stay in Summary's Lodging section (DESIGN 2.12).
public struct LodgingRowValue: Hashable, Sendable, Identifiable {
    /// The lodging stop, for Add Price (the host opens its Stay module).
    public var stopID: UUID
    /// "Lodge at Whitefish Lake · 1 night · $189.00", or "… · 1 night · no price".
    public var title: String
    /// The same row in two columns (DESIGN frame 17): the stay's text, "Lodge at Whitefish Lake · 1 night", and its amount, "$189.00",
    /// which sits in the right-hand column over the Lodging total; "–" for an unpriced stay (`spoken` says "no price").
    public var line: String
    public var amount: String
    /// "2 of 3 nights in this trip", in secondary text.
    public var note: String?
    /// The stay has no price: an Add Price button, as an unpriced leg has.
    public var showsAddPrice: Bool
    /// The row read whole, in words: "Lodge at Whitefish Lake, 2 nights, 378 dollars, 2 of 3 nights in this trip"; "…, 1 night, no price".
    public var spoken: String

    public var id: UUID { stopID }

    public init(stopID: UUID, title: String, line: String, amount: String, note: String?, showsAddPrice: Bool, spoken: String) {
        self.stopID = stopID
        self.title = title
        self.line = line
        self.amount = amount
        self.note = note
        self.showsAddPrice = showsAddPrice
        self.spoken = spoken
    }
}

/// Summary (DESIGN 2.12), in its sections' order.
public struct SummaryCostValues: Hashable, Sendable {
    /// "2023 Toyota Camry LE/SE · 32 mpg combined", "… · 27.5 mpg custom"; "Choose Vehicle" with no vehicle. The row pushes the Garage.
    public var vehicleRow: String
    /// The same row as two lines, the name over the economy and its basis (DESIGN frame 16, R12-9), so a narrow row never wraps inside
    /// either: ["2023 Toyota Camry LE/SE", "32 mpg combined"], ["Test EV", "25.0 kWh/100 mi"], ["…", "Custom"] before a figure. [] with
    /// no vehicle: the Choose Vehicle form has no row lines.
    public var vehicleRowLines: [String]
    /// The row in words, units spelled (DESIGN 9): "2023 Toyota Camry LE/SE, 32 miles per gallon combined", "Test EV, 25.0 kilowatt hours
    /// per 100 miles"; "Choose Vehicle" with no vehicle, the button's own words.
    public var vehicleRowSpoken: String
    public var showsChooseVehicle: Bool
    /// `EconomyOption.options`, as Trip Settings'; [] hides the row (an electric vehicle, or none).
    public var economy: [EconomyOption]
    /// The Custom field beside the choices (`PriceFieldValue.customEconomy`, as Trip Settings'): "27.5" "mpg", nil text before a figure.
    /// nil when there are no choices (`economy` is [], an electric vehicle or none): a field that cannot be drawn is not handed over
    /// to the view.
    public var customEconomy: PriceFieldValue?
    /// "Costed on gas only." for a plug-in hybrid.
    public var phevNote: String?
    public var yourPrice: PriceFieldValue
    public var sources: [SourceRowValue]
    /// "Regional averages are off until their source is enabled".
    public var regionalOff: String?
    public var days: [DayCostValues]
    public var totals: StatRowValue
    public var legs: [LegRowValue]
    public var legTotals: StatRowValue
    public var lodging: [LodgingRowValue]
    /// Equal to the Costs bar's Lodging.
    public var lodgingTotal: String
    /// The Lodging total read whole: "Total, 189 dollars"; "Total, no data" for a dash.
    public var lodgingTotalSpoken: String
    /// The formula, the EIA credit, the EPA credit, each its own line.
    public var foot: [String]

    public init(vehicleRow: String, vehicleRowLines: [String], vehicleRowSpoken: String, showsChooseVehicle: Bool, economy: [EconomyOption], customEconomy: PriceFieldValue?, phevNote: String?,
                yourPrice: PriceFieldValue, sources: [SourceRowValue], regionalOff: String?, days: [DayCostValues], totals: StatRowValue,
                legs: [LegRowValue], legTotals: StatRowValue, lodging: [LodgingRowValue], lodgingTotal: String,
                lodgingTotalSpoken: String, foot: [String]) {
        self.vehicleRow = vehicleRow
        self.vehicleRowLines = vehicleRowLines
        self.vehicleRowSpoken = vehicleRowSpoken
        self.showsChooseVehicle = showsChooseVehicle
        self.economy = economy
        self.customEconomy = customEconomy
        self.phevNote = phevNote
        self.yourPrice = yourPrice
        self.sources = sources
        self.regionalOff = regionalOff
        self.days = days
        self.totals = totals
        self.legs = legs
        self.legTotals = legTotals
        self.lodging = lodging
        self.lodgingTotal = lodgingTotal
        self.lodgingTotalSpoken = lodgingTotalSpoken
        self.foot = foot
    }
}

/// One vehicle in the Garage's list (DESIGN 2.14), and in Trip Settings' vehicle chooser.
public struct GarageRowValue: Hashable, Sendable, Identifiable {
    public var id: UUID
    /// "2023 Toyota Camry LE/SE".
    public var title: String
    /// "32 mpg combined · 28 city · 39 highway · Regular", or "25.5 kWh/100 mi · 272 mi range".
    public var detail: String
    public var isDefault: Bool
    /// The row read as one element (DESIGN 9): "2023 Toyota Camry LE/SE, 32 miles per gallon combined, 28 city, 39 highway, Regular,
    /// Default vehicle". `GarageModel.row(_:locale:)` builds it with the rest.
    public var spoken: String

    public init(id: UUID, title: String, detail: String, isDefault: Bool, spoken: String) {
        self.id = id
        self.title = title
        self.detail = detail
        self.isDefault = isDefault
        self.spoken = spoken
    }
}

/// One trim in the vehicle picker (DESIGN 2.14).
public struct TrimRowValue: Hashable, Sendable, Identifiable {
    /// "2.5 L, 4 cyl, Automatic (S8), FWD".
    public var title: String
    /// "28 city · 39 highway · 32 combined · Regular".
    public var detail: String
    public var entry: EPAEntry
    /// The row read as one element (DESIGN 9: "a picker row reads its level"), units in words: "Trim, 2.5 L, 4 cyl, Automatic (S8), FWD,
    /// 28 miles per gallon city, 39 highway, 32 combined, Regular". `VehiclePickerModel` builds it with the rest.
    public var spoken: String

    /// The EPA id, never the title: two trims of one model can share a title.
    public var id: Int { entry.epaID }

    public init(title: String, detail: String, entry: EPAEntry, spoken: String) {
        self.title = title
        self.detail = detail
        self.entry = entry
        self.spoken = spoken
    }
}

/// Go's Tonight module (DESIGN 7.1): the stay as booked, which differs on purpose from the Day pane's share.
public struct TonightValue: Hashable, Sendable {
    /// "Tonight".
    public var title: String
    /// "Lodge at Whitefish Lake · WF-2231 · $189.00", "… · WF-2231 · 3 nights · $567.00" (DESIGN 7.1); nil with no stay.
    public var booking: String?
    public var noPlaceToStay: Bool
    /// The plan's arrival there, which Go supplies; the view formats it in `arrivalZone`.
    public var arrival: Date?
    public var arrivalZone: TimeZone?
    /// The arrival is a forward-timed estimate (a flexible stop's, 2.5 "Arrive about", D3; `DayScheduleFacts.arriveIsAbout`): the view
    /// shows and says it as "about 5:19 PM" (`CostsWords.aboutTime`).
    public var arrivalIsAbout: Bool

    public init(title: String, booking: String?, noPlaceToStay: Bool, arrival: Date?, arrivalZone: TimeZone?, arrivalIsAbout: Bool) {
        self.title = title
        self.booking = booking
        self.noPlaceToStay = noPlaceToStay
        self.arrival = arrival
        self.arrivalZone = arrivalZone
        self.arrivalIsAbout = arrivalIsAbout
    }
}

/// Go's Fuel module (DESIGN 7.1): the next leg's fuel, always with its source (6.6).
public struct FuelModuleValue: Hashable, Sendable {
    /// "Fuel".
    public var title: String
    /// "1.8 gal · $5.58 at $3.098"; nil with no vehicle.
    public var line: String?
    /// "EIA Rocky Mountain average, week of Jun 7": the source on one line, and the sentence VoiceOver reads.
    public var source: String?
    /// The same in its two lines, for a narrow tray (`CostsText.sourceParts`, as `DriveFuelValue.sourceLines`); [] with no source.
    public var sourceLines: [String]
    /// The module read whole, the drive row's own sentence then the source (a gas price is spoken one way, and a view never
    /// reads the drawn line aloud): "Fuel 1.8 gallons, 5 dollars 58 cents, at 3 dollars 9.8 cents per gallon, EIA Rocky Mountain average,
    /// week of Jun 7"; "Fuel, no data, …" while the drive loads; nil with no vehicle (Choose Vehicle says itself).
    public var spoken: String?
    /// At a Fuel stop: its Price here field.
    public var priceHere: PriceFieldValue?
    public var showsChooseVehicle: Bool

    public init(title: String, line: String?, source: String?, sourceLines: [String], spoken: String?, priceHere: PriceFieldValue?,
                showsChooseVehicle: Bool) {
        self.title = title
        self.line = line
        self.source = source
        self.sourceLines = sourceLines
        self.spoken = spoken
        self.priceHere = priceHere
        self.showsChooseVehicle = showsChooseVehicle
    }
}

/// A stop's road section, module 2a's part that is ours (DESIGN 2.4): Price here, the three distances, Kind, Skip this stop.
public struct StopRoadValues: Hashable, Sendable {
    public var role: StopRole
    /// The Kind menu: every role, `StopRole.allCases` in 2.4's order (Charge after Fuel).
    public var roles: [StopRole]
    public var isSkipped: Bool
    /// "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls".
    public var threeDistances: String?
    /// A Fuel stop's field, on a trip that is not electric (with no vehicle yet too, labelled "Price here" with no grade); nil for every
    /// other role (never at a Charge stop) and with an electric vehicle.
    public var priceHere: PriceFieldValue?
    /// A Fuel or Charge stop with no vehicle: Choose Vehicle, as the Costs bar does (at a Fuel stop, beside Price here).
    public var showsChooseVehicle: Bool
    /// "Does not count as a refill for this trip's vehicle": a Fuel stop on an electric trip, or a Charge stop on a trip whose vehicle
    /// takes fuel (`RefillKind.of`); nil otherwise, and with no vehicle. The text is read as it is shown.
    public var refillNote: String?

    public init(role: StopRole, roles: [StopRole], isSkipped: Bool, threeDistances: String?, priceHere: PriceFieldValue?,
                showsChooseVehicle: Bool, refillNote: String?) {
        self.role = role
        self.roles = roles
        self.isSkipped = isSkipped
        self.threeDistances = threeDistances
        self.priceHere = priceHere
        self.showsChooseVehicle = showsChooseVehicle
        self.refillNote = refillNote
    }
}

/// The Stay module, 2b (DESIGN 2.4). No address and no phone: those are Map Data, shown by the system place card (change 2).
public struct StayValues: Hashable, Sendable {
    /// 1 to 30.
    public var nights: Int
    /// "Sat, Jun 12 → Sun, Jun 13 · 1 night".
    public var datesLine: String
    /// "2 of 3 nights in this trip" when the stay runs past the trip.
    public var inTripNote: String?
    /// The Total price field: its text "$189.00" (nil when unpriced) and, as its unit, "$189.00 per night" or "$500.00 for 3 nights"
    /// ("" when unpriced).
    public var total: PriceFieldValue
    public var confirmation: String
    /// The Booking link as he typed it.
    public var bookingURL: String
    /// The link it opens: an http or https address with a host; nil for anything else.
    public var bookingLink: URL?
    public var notes: String
    /// "Over your $200.00 a night budget by $12.00", "… by $36.00 for 3 nights".
    public var budgetWarning: String?
    /// The stay has a Place ID: More from Apple Maps shows.
    public var hasMapItem: Bool
    /// Remove Booking would remove something (a total, the confirmation, the link or the notes; the nights are not the booking).
    public var hasBooking: Bool

    public init(nights: Int, datesLine: String, inTripNote: String?, total: PriceFieldValue, confirmation: String,
                bookingURL: String, bookingLink: URL?, notes: String, budgetWarning: String?, hasMapItem: Bool, hasBooking: Bool) {
        self.nights = nights
        self.datesLine = datesLine
        self.inTripNote = inTripNote
        self.total = total
        self.confirmation = confirmation
        self.bookingURL = bookingURL
        self.bookingLink = bookingLink
        self.notes = notes
        self.budgetWarning = budgetWarning
        self.hasMapItem = hasMapItem
        self.hasBooking = hasBooking
    }
}

/// Trip Settings' draft (DESIGN 2.13), section by section, as `TripSettingsModel` holds it.
public struct TripSettingsValues: Hashable, Sendable {
    /// A choice by id and name, a trip folder or a start place; a nil id is none.
    public struct Folder: Hashable, Sendable, Identifiable {
        public var id: UUID?
        public var name: String

        public init(id: UUID?, name: String) {
            self.id = id
            self.name = name
        }
    }

    // Trip
    public var name: String
    /// Done is enabled (the name is not empty).
    public var canFinish: Bool
    public var startDay: LocalDay
    public var dayCount: Int
    /// "3 stops will move to Day 1, the new last day. You can undo this."
    public var stopsMovedWarning: String?
    /// "None: the first stop", or the place's name.
    public var startPlaceText: String
    /// The Start place row's choices: none first ("None: the first stop"), then the trip's stops' places and the saved places.
    public var startPlaces: [Folder]
    /// The chosen one among `startPlaces`; nil is none.
    public var startPlaceID: UUID?
    public var folders: [Folder]
    public var folderID: UUID?
    // Each day
    public var dayStart: LocalTime
    /// A day's own start, by day index; a day absent here takes the trip's ("Trip default").
    public var overrides: [Int: LocalTime]
    /// The "Different start on a day" row's value: "None", "Day 2", "Days 2 and 5", "3 days".
    public var overridesSummary: String
    public var latestArrivalOn: Bool
    public var latestArrival: LocalTime
    public var drivingLimit: DrivingLimit
    public var transferTimingDefault: TransferTiming
    // Vehicle and fuel
    /// The vehicle's name, or "Choose Vehicle".
    public var vehicleText: String
    public var vehicleRows: [GarageRowValue]
    /// The row the trip is costed on; nil with none.
    public var vehicleID: UUID?
    public var basis: FuelBasis
    /// The Economy row's choices (`EconomyOption.options`, as Summary's); [] hides the row (an electric vehicle, or none).
    public var economy: [EconomyOption]
    /// The Custom field beside the choices (`PriceFieldValue.customEconomy`): "27.5" "mpg", nil text before a figure is typed.
    public var customEconomy: PriceFieldValue
    /// "Costed on gas only." (`CostsWords.costedOnGasOnly`) for a plug-in hybrid; nil otherwise.
    public var phevNote: String?
    /// The effective grade; nil when `fuelGrades` is empty (an electric vehicle, or none).
    public var fuelGrade: Vehicle.FuelGrade?
    /// What the Fuel grade row offers, `Vehicle.Kind.fuelGrades` of the costing vehicle; [] hides the row (electric, or no vehicle).
    public var fuelGrades: [Vehicle.FuelGrade]
    public var yourPrice: PriceFieldValue
    /// "EIA Rocky Mountain average, week of Jun 7", or "Off until their source is enabled".
    public var regionalRows: [String]
    // Lodging
    /// The Nightly budget field: its text "$200.00", nil with no budget.
    public var nightlyBudget: PriceFieldValue
    // Shown in
    /// "Miles" or "Kilometers".
    public var unitsText: String
    /// "12-hour" or "24-hour".
    public var timeFormatText: String
    /// "Times are shown in each stop's own time zone."
    public var timeZonesNote: String
    // Route (R12-1): shown only where the host says the routing uses them
    public var avoidTolls: Bool
    public var avoidHighways: Bool
    /// The Fuel range check row (6.7) for the draft's vehicle; nil with no vehicle, which hides it.
    public var fuelRange: FuelRangeRowValue?

    public init(name: String, canFinish: Bool, startDay: LocalDay, dayCount: Int, stopsMovedWarning: String?, startPlaceText: String,
                startPlaces: [Folder], startPlaceID: UUID?,
                folders: [Folder], folderID: UUID?, dayStart: LocalTime, overrides: [Int: LocalTime],
                overridesSummary: String, latestArrivalOn: Bool,
                latestArrival: LocalTime, drivingLimit: DrivingLimit, transferTimingDefault: TransferTiming, vehicleText: String,
                vehicleRows: [GarageRowValue], vehicleID: UUID?, basis: FuelBasis, economy: [EconomyOption], customEconomy: PriceFieldValue, phevNote: String?,
                fuelGrade: Vehicle.FuelGrade?, fuelGrades: [Vehicle.FuelGrade], yourPrice: PriceFieldValue, regionalRows: [String], nightlyBudget: PriceFieldValue,
                unitsText: String, timeFormatText: String, timeZonesNote: String, avoidTolls: Bool = false, avoidHighways: Bool = false,
                fuelRange: FuelRangeRowValue? = nil) {
        self.name = name
        self.canFinish = canFinish
        self.startDay = startDay
        self.dayCount = dayCount
        self.stopsMovedWarning = stopsMovedWarning
        self.startPlaceText = startPlaceText
        self.startPlaces = startPlaces
        self.startPlaceID = startPlaceID
        self.folders = folders
        self.folderID = folderID
        self.dayStart = dayStart
        self.overrides = overrides
        self.overridesSummary = overridesSummary
        self.latestArrivalOn = latestArrivalOn
        self.latestArrival = latestArrival
        self.drivingLimit = drivingLimit
        self.transferTimingDefault = transferTimingDefault
        self.vehicleText = vehicleText
        self.vehicleRows = vehicleRows
        self.vehicleID = vehicleID
        self.basis = basis
        self.economy = economy
        self.customEconomy = customEconomy
        self.phevNote = phevNote
        self.fuelGrade = fuelGrade
        self.fuelGrades = fuelGrades
        self.yourPrice = yourPrice
        self.regionalRows = regionalRows
        self.nightlyBudget = nightlyBudget
        self.unitsText = unitsText
        self.timeFormatText = timeFormatText
        self.timeZonesNote = timeZonesNote
        self.avoidTolls = avoidTolls
        self.avoidHighways = avoidHighways
        self.fuelRange = fuelRange
    }
}
