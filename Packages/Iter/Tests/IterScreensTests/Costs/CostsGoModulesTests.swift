import Foundation
import IterCosts
import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The kit writes "3:14 PM" with a narrow no-break space; a test reads it as a plain space.
private func plainText(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

private let english = Locale(identifier: "en_US")

@MainActor
private func tonight(_ value: TonightValue, today: LocalDay = TonightSamples.today, onOpenStay: (() -> Void)? = nil) -> TonightModule {
    TonightModule(value, deviceZone: TonightSamples.deviceZone, today: today, onOpenStay: onOpenStay)
}

/// Go's Tonight and Fuel show the trip-cost model's values unchanged (DESIGN 7.1, R11-5, R12-3, R12-5), equal to what the Day pane,
/// Summary, the Stay module and the drive row show for the same stay or drive. Expected strings are DESIGN's and SAMPLE-DATA 6's. Each test
/// names its breakage.
extension CostsViewTests {
    // MARK: Tonight

    /// 7.1: "Lodge at Whitefish Lake · WF-2231 · $189.00" and the plan's arrival, about 3:14 PM (the lodge is flexible, timed forward: day
    /// 1's facts say so, and its Day pane reads "Arrive about"); one night, so the booking's total is the Day pane's Lodging and Summary's
    /// row. Breaks if the view rewords the booking or loses the arrival or its "about".
    @Test func tonightShowsTheBookingAndTheArrival() throws {
        let sample = CostsSettingsSample.montanaLoop()
        let value = try #require(TonightSamples.whitefish())
        #expect(value.title == "Tonight" && value.booking == "Lodge at Whitefish Lake · WF-2231 · $189.00" && !value.noPlaceToStay)
        #expect(sample.montana.schedule[0].arriveIsAbout && value.arrivalIsAbout, "the day's estimate reaches Tonight")
        #expect(tonight(value).arrival(locale: english).map(plainText) == "Arrive about 3:14 PM")
        #expect(sample.costs.days[0].lodging.value == "$189.00")
        #expect(sample.costs.summary?.lodging.first?.title == "Lodge at Whitefish Lake · 1 night · $189.00")
    }

    /// A stay running past the trip's end is described as booked, "3 nights · $567.00" (R12-5), while the Day pane shows the
    /// night's $189.00, Summary the 2 nights inside the trip, and the Stay module the same booking ($567.00, 3 nights). Breaks if Tonight
    /// shows the in-trip share, or the booking and the Stay module disagree.
    @Test func tonightDescribesTheBookingPastTheTripsEnd() throws {
        let sample = CostsSettingsSample.stay(nights: 3, totalCents: 56_700)
        let value = try #require(TonightSamples.threeNights())
        #expect(value.booking == "Lodge at Whitefish Lake · WF-2231 · 3 nights · $567.00")
        #expect(sample.costs.days[0].lodging.value == "$189.00")
        #expect(sample.costs.summary?.lodging.first?.title == "Lodge at Whitefish Lake · 2 nights · $378.00")
        let stay = try #require(sample.stay().values)
        #expect(stay.nights == 3 && stay.total.text == "$567.00" && stay.confirmation == "WF-2231")
        #expect(stay.inTripNote == "2 of 3 nights in this trip")
    }

    /// An unpriced stay shows its name alone (2.1 acceptance 8), never "no price". Breaks if the view adds a price word.
    @Test func tonightUnpricedIsTheNameAlone() throws {
        let value = try #require(TonightSamples.unpriced())
        #expect(value.booking == "Lodge at Whitefish Lake · WF-2231" && !value.noPlaceToStay)
        #expect(tonight(value).spoken(locale: english).contains("no price") == false)
    }

    /// Canyon Country's Thursday has no stay: "No place to stay", in the Day pane's words, and the module opens nothing (Find a Place to
    /// Stay is phase 3's). Breaks if a night with no stay is tappable or worded differently from the Day pane.
    @Test func tonightWithNoPlaceToStay() throws {
        let none = TonightSamples.noPlaceToStay()
        let value = try #require(none.value)
        #expect(value.noPlaceToStay && value.booking == nil)
        let module = tonight(value, today: none.today, onOpenStay: {})
        #expect(!module.opensStay)
        #expect(plainText(module.spoken(locale: english)) == "Tonight. No place to stay. Arrive 2:54 PM")
        #expect(CostsWords.noPlaceToStay == "No place to stay")
    }

    /// A tap opens the stop's card at its Stay module, only where the host gives somewhere to go. Breaks if the module is a button with
    /// nothing to do.
    @Test func tonightOpensTheStayOnlyWithAHost() throws {
        let value = try #require(TonightSamples.whitefish())
        #expect(tonight(value, onOpenStay: {}).opensStay)
        #expect(!tonight(value).opensStay)
    }

    /// Where Tonight opens the stay it shows it can: a trailing chevron at the card's trailing edge, and the hint "Opens the stay"; with
    /// nowhere to go, or on a night with no stay, neither. Breaks if the module is a button with no visible sign of it, or shows the sign
    /// where a tap does nothing.
    @Test func tonightShowsWhereItOpensTheStay() async throws {
        let whitefish = try #require(TonightSamples.whitefish())
        let opens = tonight(whitefish, onOpenStay: {})
        let frames = try await CostsSnapshot.frames(opens, width: 375)
        let card = try #require(frames.frame("go.tonight")), chevron = try #require(frames.frame("go.tonight.chevron"))
        #expect(chevron.maxX <= card.maxX && chevron.maxX > card.maxX - 40 && chevron.midY > card.minY && chevron.midY < card.maxY,
                "the chevron trails the card: \(chevron) in \(card)")
        #expect(opens.hint == "Opens the stay")
        let none = TonightSamples.noPlaceToStay()
        let noStay = tonight(try #require(none.value), today: none.today, onOpenStay: {})
        let noStayFrames = try await CostsSnapshot.frames(noStay, width: 375)
        #expect(noStayFrames.frame("go.tonight.chevron") == nil && noStay.hint == nil, "a night with no stay opens nothing")
        let unhosted = tonight(whitefish)
        let unhostedFrames = try await CostsSnapshot.frames(unhosted, width: 375)
        #expect(unhostedFrames.frame("go.tonight.chevron") == nil && unhosted.hint == nil, "with nowhere to go, no sign of going")
    }

    /// The chevron stands at the card's trailing edge whichever way the stay and its arrival are laid out. With the chevron's place taken the
    /// arrival sits under the stay at all three widths here (measured: at 440 a short booking, its arrival and their gaps need about the 375 pt
    /// the line is offered, so the stacked form is drawn); an arrival beside the stay keeps the chevron at the edge as well. Breaks if the
    /// lines hug their text and the chevron follows them into the card.
    @Test func tonightsChevronStandsAtTheCardsTrailingEdge() async throws {
        let whitefish = try #require(TonightSamples.whitefish()), threeNights = try #require(TonightSamples.threeNights())
        for (value, width) in [(whitefish, CGFloat(440)), (threeNights, 375), (whitefish, 375)] {
            let frames = try await CostsSnapshot.frames(tonight(value, onOpenStay: {}), width: width)
            let card = try #require(frames.frame("go.tonight")), chevron = try #require(frames.frame("go.tonight.chevron"))
            #expect(card.maxX - chevron.maxX <= IterModuleMetrics.padding + 0.5, "at \(width): \(chevron) in \(card)")
        }
    }

    /// The arrival after midnight carries its weekday, as every time on another date does (6.1, `CostsFormat.time`). Breaks if Tonight
    /// formats the time itself.
    @Test func tonightsArrivalOnTheNextDateNamesItsDay() throws {
        var value = try #require(TonightSamples.whitefish())
        value.arrival = Date(timeIntervalSince1970: 1_812_871_800)   // Sun, Jun 13, 2027, 1:30 AM MDT
        #expect(tonight(value).arrival(locale: english).map(plainText) == "Arrive about 1:30 AM Sun")
    }

    /// "about" exactly when the arrival is an estimate: Montana's lodge "Arrive about 3:14 PM", the same value marked exact "Arrive 3:14
    /// PM", Canyon Country's Thursday (a fixed arrival) "Arrive 2:54 PM". Breaks if Tonight drops "about" or always says it.
    @Test func tonightSaysAboutOnlyForAnEstimate() throws {
        var value = try #require(TonightSamples.whitefish())
        #expect(tonight(value).arrival(locale: english).map(plainText) == "Arrive about 3:14 PM")
        value.arrivalIsAbout = false
        #expect(tonight(value).arrival(locale: english).map(plainText) == "Arrive 3:14 PM")
        let none = TonightSamples.noPlaceToStay()
        let thursday = try #require(none.value)
        #expect(!thursday.arrivalIsAbout)
        #expect(tonight(thursday, today: none.today).arrival(locale: english).map(plainText) == "Arrive 2:54 PM")
    }

    // MARK: Fuel

    /// SAMPLE-DATA 6, the drive from Logan Pass: the drive row's own line and, as the one fuel figure on Go, its source on one line and in
    /// its two (6.6). Breaks if the line differs from the drive row's or the view splits the source itself.
    @Test func fuelShowsTheDrivesLineAndItsSource() throws {
        let value = try #require(FuelSamples.average())
        #expect(value.title == "Fuel" && value.line == "1.8 gal · $5.58 at $3.098")
        #expect(value.line == CostsSettingsSample.montanaLoop().costs.driveFuel[1].fuelLine, "the drive row's line")
        #expect(value.source == "EIA Rocky Mountain average, week of Jun 7")
        #expect(value.sourceLines == ["EIA Rocky Mountain average,", "week of Jun 7"])
        let module = FuelModule(value, onChooseVehicle: {})
        #expect(module.spokenLine == value.spoken && module.priceField == nil && !value.showsChooseVehicle)
    }

    /// At Libby, a Fuel stop with its own $3.199: the line priced by it, "Libby, entered Jun 11", and Price here, which shows only when the
    /// host gives the field and somewhere to send it. Breaks if Price here shows with no commit, or the source is not the stop's.
    @Test func fuelAtAFuelStopOffersPriceHere() throws {
        let value = try #require(FuelSamples.atLibby(typed: true))
        #expect(value.line == "3.3 gal · $10.56 at $3.199" && value.source == "Libby, entered Jun 11")
        #expect(value.sourceLines == ["Libby,", "entered Jun 11"])
        let field = try #require(value.priceHere)
        #expect(field.label == "Regular" && field.text == "$3.199" && field.caption == "Entered Jun 11 · used on 2 legs")
        #expect(FuelModule(value, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }).priceField == field)
        #expect(FuelModule(value, onChooseVehicle: {}).priceField == nil)
    }

    /// On the Fuel stop's own card, `ThisStopRoadSection` carries Price here; the card's Fuel module is built with no field, so one card has
    /// one field. Breaks if the module draws a second field there.
    @Test func fuelOnAFuelStopsCardLeavesPriceHereToTheStop() throws {
        let sample = CostsSettingsSample.libbyTyped()
        let card = try #require(sample.costs.fuel(forDriveAt: 3, priceHere: nil))
        #expect(FuelModule(card, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }).priceField == nil)
        #expect(sample.road(.libby).values?.priceHere != nil, "the stop's own section has the field")
    }

    /// A leg whose regional price is being fetched: "5.5 gal · –" over "Finding the regional price…", nothing to add (R12-3). Breaks if the
    /// module offers a price there.
    @Test func fuelWhileTheAverageIsFound() throws {
        let value = try #require(FuelSamples.finding())
        #expect(value.line == "5.5 gal · –" && value.source == "Finding the regional price…")
        #expect(value.sourceLines == ["Finding the regional price…"] && value.priceHere == nil && !value.showsChooseVehicle)
    }

    /// No vehicle: Choose Vehicle and no line. Breaks if a figure is shown without a vehicle.
    @Test func fuelWithNoVehicleChoosesOne() throws {
        let value = try #require(FuelSamples.noVehicle())
        #expect(value.showsChooseVehicle && value.line == nil && value.source == nil && value.sourceLines.isEmpty)
        #expect(FuelModule(value, onChooseVehicle: {}).spokenLine == nil)
        #expect(CostsWords.chooseVehicle == "Choose Vehicle")
    }

    /// Price here is offered at a Fuel stop wherever the trip is not electric (R19-5): with no vehicle the model hands on the stop's own
    /// field ("Price here", per gallon, no grade) beside Choose Vehicle, and the module draws both; with an electric vehicle it drops
    /// whatever the host passes, and the module draws none. Breaks if a gas Price here shows under an electric line, or the field is lost
    /// beside Choose Vehicle.
    @Test func fuelOffersPriceHereWhereverTheTripIsNotElectric() throws {
        let none = try #require(FuelSamples.noVehicle(atLibby: true))
        let field = try #require(none.priceHere, "with no vehicle, Libby's field is handed on")
        #expect(none.showsChooseVehicle && none.line == nil)
        #expect(field.label == "Price here" && field.unit == "per gallon" && field.text == nil)
        #expect(FuelModule(none, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }).priceField == field)
        let gas = try #require(FuelSamples.libbyField())
        let electric = try #require(FuelSamples.electric(priceHere: gas).value)
        #expect(electric.priceHere == nil && FuelModule(electric, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }).priceField == nil)
    }

    /// "Price here" is read once. With no vehicle the field's own label is "Price here" (per gallon, no grade), so the module draws no
    /// header over it, as the stop's road section does (R19-5); with a vehicle the label is the grade and the module's header stays over it.
    /// Counted from what is drawn: the header's probe, and the field's own label probe (which is the text `PriceFieldValue.label` says).
    /// Breaks if the header is drawn over a row that carries the same words, or is lost over a grade.
    @Test func fuelDrawsPriceHereOnce() async throws {
        func drawn(_ value: FuelModuleValue) async throws -> (header: Bool, label: String?, count: Int) {
            let module = FuelModule(value, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }, onClearPriceHere: {})
            let frames = try await CostsSnapshot.frames(module, width: 375)
            let field = try #require(value.priceHere), header = frames.frame("go.fuel.priceHereHeader") != nil
            #expect(frames.frame("go.fuel.field.label") != nil, "the field's label is drawn")
            return (header, field.label, (header ? 1 : 0) + (field.label == CostsWords.priceHere ? 1 : 0))
        }
        let none = try await drawn(try #require(FuelSamples.noVehicle(atLibby: true)))
        #expect(none.label == "Price here" && !none.header && none.count == 1, "no vehicle: \(none)")
        let graded = try await drawn(try #require(FuelSamples.atLibby(typed: true)))
        #expect(graded.label == "Regular" && graded.header && graded.count == 1, "a grade: \(graded)")
        let untyped = try await drawn(try #require(FuelSamples.atLibby(typed: false)))
        #expect(untyped.label == "Regular" && untyped.header, "a grade, nothing typed: \(untyped)")
    }

    /// DESIGN 9: Go's controls are at least the platform's minimum target (`IterSize.hitTargetPlatform`: 44 on iOS, 28 on the Mac), laid
    /// out at 375: Tonight as a whole (a button only where it opens the stay), Choose Vehicle, Price here's box and Clear. Breaks if a
    /// target shrinks below the minimum or a night with no stay becomes a button.
    @Test func goModulesTargetsAreAtLeastTheMinimum() async throws {
        let minimum = IterSize.hitTargetPlatform - 0.5
        let whitefish = try #require(TonightSamples.whitefish())
        let tonightFrames = try await CostsSnapshot.frames(tonight(whitefish, onOpenStay: {}), width: 375)
        let card = try #require(tonightFrames.frame("go.tonight"))
        #expect(card.height >= minimum && card.width >= minimum, "Tonight \(card)")
        let none = TonightSamples.noPlaceToStay()
        let noStay = try await CostsSnapshot.frames(tonight(try #require(none.value), today: none.today, onOpenStay: {}), width: 375)
        #expect(noStay.frame("go.tonight") == nil, "a night with no stay is not a button")
        let choose = try await CostsSnapshot.frames(FuelModule(try #require(FuelSamples.noVehicle()), onChooseVehicle: {}), width: 375)
        let button = try #require(choose.frame("go.fuel.chooseVehicle"))
        #expect(button.height >= minimum && button.width >= minimum, "Choose Vehicle \(button)")
        let libby = FuelModule(try #require(FuelSamples.atLibby(typed: true)), onChooseVehicle: {}, onCommitPriceHere: { _ in .saved },
                               onClearPriceHere: {})
        let price = try await CostsSnapshot.frames(libby, width: 375)
        let box = try #require(price.frame("go.fuel.field.box")), clear = try #require(price.frame("go.fuel.clear"))
        #expect(box.height >= minimum, "Price here's box \(box)")
        #expect(clear.height >= minimum && clear.width >= minimum, "Clear \(clear)")
    }

    /// An electric vehicle: the drive row's line and no source (nothing gas-shaped, R12-5). Breaks if a gas source shows.
    @Test func fuelForAnElectricVehicleNamesNoSource() throws {
        let electric = FuelSamples.electric()
        let value = try #require(electric.value)
        #expect(value.line != nil && value.line == electric.driveLine)
        #expect(value.source == nil && value.sourceLines.isEmpty)
    }
}

/// Go's Tonight and Fuel are one element each (DESIGN 9), read as sentences from the values; their controls are their words.
extension CostsAccessibilityTests {
    /// Tonight is one sentence, "Tonight. Lodge at Whitefish Lake · WF-2231 · $189.00. Arrive about 3:14 PM", a button where it opens the
    /// stay.
    /// Breaks if the sentence drops the booking or the arrival.
    @Test func tonightIsOneSentence() throws {
        let value = try #require(TonightSamples.whitefish())
        #expect(plainText(tonight(value, onOpenStay: {}).spoken(locale: english))
                == "Tonight. Lodge at Whitefish Lake · WF-2231 · $189.00. Arrive about 3:14 PM")
    }

    /// Fuel's line is read as the model's one sentence, the price in words in R12-8's one form and the source after it ("Fuel 1.8 gallons, 5
    /// dollars 58 cents, at 3 dollars 9.8 cents per gallon, EIA Rocky Mountain average, week of Jun 7"), never as the drawn "$3.098";
    /// Price here is the kit's field, "Gas price", "3 dollars 19.9 cents per gallon"; Choose Vehicle and Clear are their words. Breaks if
    /// the module reads the drawn text, or the superseded "a gallon" comes back.
    @Test func fuelReadsTheModelsSentence() throws {
        let value = try #require(FuelSamples.average())
        let spoken = try #require(value.spoken)
        #expect(spoken.contains("3 dollars 9.8 cents") && spoken.hasSuffix("EIA Rocky Mountain average, week of Jun 7") && !spoken.contains("$"),
                "\(spoken)")
        #expect(spoken.contains("3 dollars 9.8 cents per gallon") && !spoken.contains("a gallon"), "R12-8's one form: \(spoken)")
        #expect(spoken == "Fuel 1.8 gallons, 5 dollars 58 cents, at 3 dollars 9.8 cents per gallon, EIA Rocky Mountain average, week of Jun 7")
        #expect(FuelModule(value, onChooseVehicle: {}).spokenLine == spoken)
        let field = try #require(FuelSamples.atLibby(typed: true)?.priceHere)
        #expect(field.spokenLabel == "Gas price" && field.spokenValue == "3 dollars 19.9 cents per gallon")
        #expect(CostsWords.clearPrice == "Clear" && CostsWords.priceHere == "Price here")
    }
}
