import IterCosts
import IterModel

/// The words only Trip Settings (DESIGN 2.13), a stop's This stop module (2.4, 2a) and its Stay module (2b) use, in the order their rows
/// appear. Words more than one package uses are `CostsWords`' own ("Fuel grade" is `CostsWords.fuelGrade`); the kind change's undo name
/// is the house's (`StoreActionNames`). A view reads these and spells none itself.
extension CostsWords {
    // MARK: Trip Settings (2.13)

    public static let tripSettings = "Trip Settings"

    public static let tripSection = "Trip"
    public static let nameRow = "Name"
    public static let startDateRow = "Start date"
    public static let daysRow = "Days"
    public static let startPlaceRow = "Start place"
    /// VoiceOver's hint on the Start place row: what it opens, as the house says it ("Opens the vehicle").
    public static let opensStartPlaces = "Opens the places to start from"
    public static let noStartPlace = "None: the first stop"
    /// The Start place chooser's two find rows, when the host supplies them (DESIGN 2.13, word for word); the ellipsis is one
    /// character.
    public static let currentLocation = "Current Location"
    public static let searchPlaces = "Search…"
    /// The filter field of Start place's list: the Add Stop list's own words.
    public static let filterStartPlaces = "Search Saved Places"
    public static let folderRow = "Folder"
    public static let noFolder = "None"

    /// Change Dates' warning (`IterScreens/Library/Sheets.swift:161`): "3 stops will move to Day 1, the new last day. You can undo this."
    public static func stopsMoved(_ count: Int, toDay day: Int) -> String {
        "\(count) \(count == 1 ? "stop" : "stops") will move to Day \(day), the new last day. You can undo this."
    }

    public static let eachDaySection = "Each day"
    public static let dayStartRow = "Day start"
    public static let differentStartRow = "Different start on a day"
    /// VoiceOver's hint on that row: what it opens.
    public static let opensDayStarts = "Opens each day's start"

    /// That row's value, from the overridden days' indexes: "None", "Day 2", "Days 2 and 5", "3 days".
    public static func overridesSummary(dayIndexes: [Int]) -> String {
        let days = dayIndexes.sorted().map { $0 + 1 }
        switch days.count {
        case 0: return "None"
        case 1: return "Day \(days[0])"
        case 2: return "Days \(days[0]) and \(days[1])"
        default: return "\(days.count) days"
        }
    }
    public static let tripDefault = "Trip default"
    public static let latestArrivalRow = "Latest arrival"
    public static let drivingLimitRow = "Driving limit"
    /// The Driving limit's last step. The other steps are durations, which the view writes as the Day pane does ("8 h 30 min").
    public static let noLimit = "No limit"
    public static let newAreaRow = "Drive into a new area"

    /// "Morning Of", "Evening Before".
    public static func transferTiming(_ timing: TransferTiming) -> String {
        switch timing {
        case .morning: morningOf
        case .eveningBefore: eveningBefore
        }
    }

    public static let vehicleSection = "Vehicle and fuel"
    public static let vehicleRow = "Vehicle"
    /// VoiceOver's hint on the Vehicle row: what it opens.
    public static let opensVehicles = "Opens the vehicles to choose from"
    public static let economyRow = "Economy"
    public static let regionalAveragesRow = "Regional averages"

    public static let nightlyBudgetRow = "Nightly budget"
    /// The Nightly budget field's spoken unit, the one its own sentence says ("Over your $200.00 a night budget", `CostsText.overBudget`):
    /// "200 dollars a night"; empty, "none entered, a night" (`noneEntered(_:)`).
    public static let aNight = "a night"
    public static func nightlyBudgetSpoken(cents: Int?) -> String {
        cents.map { "\(spokenMoney(cents: $0)) \(aNight)" } ?? noneEntered(aNight)
    }

    public static let shownInSection = "Shown in"
    public static let unitsRow = "Units"
    public static let miles = "Miles"
    public static let kilometers = "Kilometers"
    public static let timeFormatRow = "Time format"
    public static let twelveHour = "12-hour"
    public static let twentyFourHour = "24-hour"
    public static let changeInSettings = "Change in Settings"
    public static let timeZonesRow = "Time zones"

    // MARK: This stop (2.4, 2a)

    public static let thisStop = "This stop"
    public static let priceHere = "Price here"
    public static let clearPrice = "Clear"
    public static let kindRow = "Kind"

    public static let skipStop = "Skip Stop"
    public static let unskipStop = "Unskip Stop"
    public static let changePriceHere = "Change Price Here"

    // MARK: Stay (2.4, 2b)

    public static let stay = "Stay"
    public static let nightsRow = "Nights"
    public static let totalPriceRow = "Total price"

    /// The Total price field's spoken value with the line beside it (`CostsText.stayPrice`'s rule), since the field's unit is not spoken:
    /// "189 dollars per night"; "567 dollars, 189 dollars per night"; "500 dollars for 3 nights". Empty, the one empty-field sentence with
    /// the unit its filled form speaks for these nights (`noneEntered(_:)`): "none entered, per night" for one night, "none entered, for 3
    /// nights" for more. "no price" is an unpriced stay read as a row, never this field.
    public static func stayTotalSpoken(totalCents: Int?, nights: Int) -> String {
        guard let total = totalCents else { return noneEntered(nights > 1 ? "for \(CostsText.nights(nights))" : perNight) }
        guard nights >= 1, total % nights == 0 else { return "\(spokenMoney(cents: total)) for \(CostsText.nights(nights))" }
        let each = "\(spokenMoney(cents: total / nights)) \(perNight)"
        return nights == 1 ? each : "\(spokenMoney(cents: total)), \(each)"
    }
    /// A stay's price for one night, spoken, as `CostsText.stayPrice` writes it.
    public static let perNight = "per night"
    public static let confirmationRow = "Confirmation"
    public static let bookingLinkRow = "Booking link"
    public static let notesRow = "Notes"
    public static let moreFromAppleMaps = "More from Apple Maps"
    /// The labelled link beside the Booking link (DESIGN 2.4 2b names the field, not its action), and what VoiceOver says for it.
    public static let openLink = "Open"
    public static let openLinkSpoken = "Open booking link"

    public static let changeNights = "Change Nights"
    public static let changeTotalPrice = "Change Total Price"
    public static let changeConfirmation = "Change Confirmation"
    public static let changeBookingLink = "Change Booking Link"
    public static let changeNotes = "Change Notes"
}
