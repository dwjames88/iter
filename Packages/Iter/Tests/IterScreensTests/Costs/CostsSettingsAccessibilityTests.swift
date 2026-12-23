import IterCosts
import IterFeatures
import IterModel
import SwiftUI
import Testing
@testable import IterScreens

/// The Trip Settings, This stop and Stay screens' spoken words, tested as values (DESIGN 9). The offscreen accessibility tree cannot be read on the build machine, so these
/// tests check what the views hand to VoiceOver: every price field is drawn from a `PriceFieldValue` whose `spokenLabel` and
/// `spokenValue` the kit gives VoiceOver as they are, and every chooser's and picker's rows from named values. They guard the models'
/// words and the sample, not the views: `fields(_:)` restates the page's choice of fields. The rows themselves are
/// hand-written views, not a list of row values; that each is one element read as its name and value is left to the
/// hosted suites.
extension CostsAccessibilityTests {
    /// The fields a Trip Settings page draws, as the page decides which to draw.
    private func fields(_ v: TripSettingsValues) -> [PriceFieldValue] {
        var fields = [v.yourPrice, v.nightlyBudget]
        if TripSettingsPage.showsCustomField(asked: false, basis: v.basis), !v.economy.isEmpty { fields.append(v.customEconomy) }
        return fields
    }

    private func expectSpoken(_ field: PriceFieldValue, _ state: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!field.spokenLabel.isEmpty && !field.spokenValue.isEmpty, "\(state): \(field.label)", sourceLocation: sourceLocation)
        #expect(!field.spokenValue.contains(CostsText.unknown), "\(state): a dash is spoken \"no data\", not read", sourceLocation: sourceLocation)
    }

    /// Each field says what it prices and its amount, in every state the references draw: "Gas price" or "Electricity price", "Custom
    /// economy", "Nightly budget". An electric trip's one price is its Your price, spoken "Electricity price".
    @Test func everyFieldTheSheetDrawsSaysWhatItIsAndItsAmount() {
        let states: [(String, TripSettingsModel)] = [("montana", CostsSettingsSample.montanaLoop().settings()),
                                                     ("no vehicle", CostsSettingsSample.noVehicle().settings()),
                                                     ("off", CostsSettingsSample.off().settings()),
                                                     ("premium", CostsSettingsSample.premium().settings()),
                                                     ("electric", CostsSettingsSample.electric().settings()),
                                                     ("plug-in hybrid", CostsSettingsSample.plugInHybrid().settings())]
        for (state, model) in states {
            for field in fields(model.values) { expectSpoken(field, state) }
        }
        let premium = CostsSettingsSample.premium().settings().values
        #expect(premium.yourPrice.spokenLabel == "Gas price" && premium.nightlyBudget.spokenLabel == "Nightly budget")
        #expect(premium.customEconomy.spokenLabel == "Custom economy" && premium.customEconomy.spokenValue == "27.5 miles per gallon")
        #expect(CostsSettingsSample.electric().settings().values.yourPrice.spokenLabel == "Electricity price")
        #expect(premium.yourPrice.spokenValue == "3 dollars 19.9 cents per gallon", "R12-8's one form of a gas price")
        #expect(premium.nightlyBudget.spokenValue == "200 dollars a night", "a filled budget says its unit")
        // An empty field is spoken one way, "none entered" and the field's unit (`CostsWords.noneEntered(_:)`).
        let montana = CostsSettingsSample.montanaLoop().settings().values
        #expect(montana.yourPrice.spokenValue == "none entered, per gallon")
        #expect(montana.customEconomy.spokenValue == "none entered, miles per gallon")
        #expect(montana.nightlyBudget.spokenValue == "none entered, a night")
    }

    /// Price here is named by what it prices, its amount the value; the stay's Total price says its amount with its basis.
    @Test func priceHereAndTotalPriceAreSpokenFromTheirValues() throws {
        for (state, model) in [("libby", CostsSettingsSample.montanaLoop().road(.libby)), ("typed", CostsSettingsSample.libbyTyped().road(.libby))] {
            expectSpoken(try #require(model.values?.priceHere, "\(state)"), state)
        }
        let whitefish = try #require(CostsSettingsSample.stay(totalCents: 18_900).stay().values)
        expectSpoken(whitefish.total, "whitefish")
        #expect(whitefish.total.spokenLabel == "Total price" && whitefish.total.spokenValue.contains("per night"))
        let uneven = try #require(CostsSettingsSample.stay(nights: 3, totalCents: 50_000).stay().values)
        #expect(uneven.total.spokenValue.contains("for 3 nights"), "got \(uneven.total.spokenValue)")
        let unpriced = try #require(CostsSettingsSample.stay(totalCents: nil).stay().values)
        expectSpoken(unpriced.total, "unpriced")
        // An empty field is "none entered"; "no price" is only an unpriced leg or stay read as a row.
        let libby = try #require(CostsSettingsSample.montanaLoop().road(.libby).values?.priceHere)
        #expect(libby.spokenValue == "none entered, per gallon")
        #expect(unpriced.total.spokenValue == "none entered, per night", "one night")
        let unpricedNights = try #require(CostsSettingsSample.stay(nights: 3, totalCents: nil).stay().values)
        #expect(unpricedNights.total.spokenValue == "none entered, for 3 nights", "more than one night")
    }

    /// The driving limit's stepper is read in words at every step: "8 hours", not "8 h"; "No limit" as itself.
    @Test func theDrivingLimitIsSpokenInWordsAtEveryStep() {
        let english = CostsSettingsSample.english
        for limit in TripSettingsModel.drivingLimits {
            let spoken = TripSettingsPage.limitSpoken(limit)
            #expect(!spoken.isEmpty, "\(limit)")
            if case .minutes = limit {
                #expect(spoken != TripSettingsPage.limitText(limit, locale: english), "\(limit) is read as drawn: \(spoken)")
            }
        }
    }

    /// Every choice a picker or chooser offers has a name, and every drill-in row a value in words: the start places, the folders, the
    /// days' starts ("None", "Day 2"), the Garage's rows and their Edit buttons, the roles, the grades, the economy segments, the two
    /// transfer timings, the sheet's Cancel and Done, the question Cancel asks with its two answers, and the three words a row that opens a
    /// page says. The words only: which row is given which hint is the view's, which a package test cannot read (HC-4E-R5 checks it).
    @Test func everyChoiceHasAName() throws {
        let montana = CostsSettingsSample.montanaLoop()
        let v = montana.settings().values
        #expect(!v.startPlaces.isEmpty && v.startPlaces.allSatisfy { !$0.name.isEmpty })
        #expect(!v.folders.isEmpty && v.folders.allSatisfy { !$0.name.isEmpty })
        #expect(!v.overridesSummary.isEmpty && CostsSettingsSample.premium().settings().values.overridesSummary == "Day 2")
        let garage = CostsSettingsSample.twoVehicles().settings().values.vehicleRows
        #expect(garage.count == 2 && garage.allSatisfy { !$0.title.isEmpty && !$0.detail.isEmpty && !$0.spoken.isEmpty })
        let camry = try #require(garage.first)
        #expect(CostsWords.Garage.edit == "Edit" && GarageEditButton.spoken(camry) == "Edit 2023 Toyota Camry LE/SE",
                "each Edit button shows the word and is read with its vehicle's name")
        #expect(!v.economy.isEmpty && v.economy.allSatisfy { !$0.segmentTitle.isEmpty })
        #expect(!v.fuelGrades.isEmpty && v.fuelGrades.allSatisfy { !CostsText.gradeName($0).isEmpty })
        #expect(TransferTiming.allCases.allSatisfy { !CostsWords.transferTiming($0).isEmpty })
        #expect(CostsWords.cancel == "Cancel" && CostsWords.done == "Done", "the sheet's two buttons")
        #expect(CostsWords.opensStartPlaces == "Opens the places to start from" && CostsWords.opensDayStarts == "Opens each day's start"
                && CostsWords.opensVehicles == "Opens the vehicles to choose from", "each row that opens a page says what it opens")
        #expect(CostsWords.discardChangesTitle == "Discard Changes?" && CostsWords.discardChanges == "Discard Changes"
                && CostsWords.keepEditing == "Keep Editing", "what Cancel asks when something was changed or typed")
        let roles = try #require(montana.road(.libby).values?.roles)
        #expect(roles == StopRole.allCases && roles.allSatisfy { !$0.title.isEmpty })
    }
}
