import Foundation
import IterCosts
import IterModel
import IterPlan

/// Summary (DESIGN 2.12): the Vehicle and Price block, the Day panes with their totals row, By Leg, Lodging and the foot. Its totals are
/// the Costs bar's values, so the two never disagree.
extension TripCostsFrame {
    func summary(days: [DayCostValues], bar: CostsBarValues) -> SummaryCostValues {
        // 2.12 States: "An empty trip: Vehicle and Price only".
        let isEmpty = basis.trip.stops.isEmpty
        let selected = fields.fuelBasis ?? .combined
        let tripDistance = distance(costs.totals.tenthsOfMiles, costs.totals.tenthsOfKilometers)
        let spokenDistance = CostsWords.spokenDistance(tenths: shownTenths(costs.totals.tenthsOfMiles, costs.totals.tenthsOfKilometers),
                                                       unit: unit)
        let spokenDriving = CostsWords.spokenDuration(minutes: basis.driving.trip)
        let spokenFuel = CostsWords.spokenMoney(cents: costs.totals.fuelCents)
        let isOff = if case .off = regional { true } else { false }
        return SummaryCostValues(
            vehicleRow: vehicleRow(selected), showsChooseVehicle: vehicle == nil, economy: economy(selected),
            customText: fields.customMPG.map { CostsText.customMPG($0, locale: locale) },
            phevNote: costs.plugInHybridGasOnly ? CostsWords.costedOnGasOnly : nil,
            yourPrice: yourPrice(captioned: true), sources: sources,
            regionalOff: isOff ? CostsWords.regionalOffSummary : nil,
            days: isEmpty ? [] : days,
            totals: StatRowValue(distance: tripDistance, drivingMinutes: basis.driving.trip, fuel: bar.fuel.value, fuelCaption: nil,
                                 lodging: bar.lodging.value, total: bar.total.value,
                                 spoken: CostsWords.rowSpoken(CostsWords.total, [
                                     (column: CostsWords.distance, value: spokenDistance),
                                     (column: CostsWords.driving, value: spokenDriving),
                                     (column: CostsWords.fuel, value: spokenFuel),
                                     (column: CostsWords.lodging, value: CostsWords.spokenMoney(cents: lodgingCents)),
                                     (column: CostsWords.total, value: CostsWords.spokenMoney(cents: totalCents)),
                                 ])),
            legs: legRows,
            legTotals: StatRowValue(distance: tripDistance, drivingMinutes: basis.driving.trip, fuel: bar.fuel.value,
                                    fuelCaption: costs.totals.energyTenths.map { energy($0) }, lodging: nil, total: nil,
                                    spoken: CostsWords.rowSpoken(CostsWords.total, [
                                        (column: CostsWords.distance, value: spokenDistance),
                                        (column: CostsWords.drive, value: spokenDriving),
                                        (column: CostsWords.fuel, value: CostsWords.joinedSpoken([
                                            spokenFuel, costs.totals.energyTenths.map { CostsWords.spokenEnergy(tenths: $0, unit: costs.unit) },
                                        ])),
                                    ])),
            lodging: lodgingRows, lodgingTotal: bar.lodging.value, foot: isEmpty ? [] : foot(selected))
    }

    /// The tenths `distance` shows, for the spoken form.
    func shownTenths(_ miles: Int?, _ kilometers: Int?) -> Int? { unit == .miles ? miles : kilometers }

    /// The vehicle's figure the trip is costed at, as the core picks it (`FuelSettings.MPGBasis`).
    func mpg(_ choice: FuelBasis) -> Double? {
        switch choice {
        case .combined: vehicle?.combinedMPG
        case .highway: vehicle?.highwayMPG
        case .custom: fields.customMPG
        }
    }

    /// "32 mpg", or his Custom figure to one decimal, "30.0 mpg" (lead 03:34Z S6); nil while the chosen basis has no figure.
    func economyText(_ selected: FuelBasis) -> String? {
        guard let figure = mpg(selected) else { return nil }
        return selected == .custom ? CostsWords.customEconomy(CostsText.customMPG(figure, locale: locale))
            : CostsText.economy(figure, unit: .gallons, locale: locale)
    }

    /// "2023 Toyota Camry LE/SE · 32 mpg combined", "… · 30.0 mpg custom" (H11e), "… · 25.0 kWh/100 mi", "Choose Vehicle". A basis with no
    /// figure yet (Custom before he types one) is named alone, "… · Custom" (REVIEW-TC3A N4).
    func vehicleRow(_ selected: FuelBasis) -> String {
        guard let vehicle else { return CostsWords.chooseVehicle }
        if isElectric {
            return CostsWords.joinedLine([vehicle.name, CostsText.economy(vehicle.kWhPer100Miles, unit: .kilowattHours, locale: locale)])
        }
        return CostsWords.joinedLine([vehicle.name, economyText(selected).map { CostsWords.economyOnBasis($0, selected) } ?? selected.title])
    }

    /// Combined 32, Highway 39, Custom (its figure is the field's). An electric vehicle is costed per kWh, so it has no choice.
    func economy(_ selected: FuelBasis) -> [EconomyOption] {
        guard vehicle != nil, !isElectric else { return [] }
        return FuelBasis.allCases.map { choice in
            EconomyOption(basis: choice, title: choice.title, value: choice == .custom ? nil : CostsText.mpg(mpg(choice), locale: locale),
                          isSelected: choice == selected)
        }
    }

    /// One row per source in use, in trip order, with the legs it prices (6.6). An electric vehicle names none (2.12: "Your price"
    /// "$0.160" "per kWh" only).
    var sources: [SourceRowValue] {
        guard !isElectric else { return [] }
        return FuelPriceResolver.groups(of: prices).compactMap { group in
            CostsText.sourceRow(group, now: now, timeZone: timeZone, locale: locale).map { row in
                // A fuel stop's passed-over price; the trip's own is the Your price field's note (REVIEW-TC3A N1).
                let skipped = group.legs.joined().flatMap { prices[$0 - 1].skippedForGrade }.first { $0.origin != .trip }
                return SourceRowValue(title: row.title, detail: row.detail, gradeNote: skipped.map { CostsText.skippedText($0, locale: locale) })
            }
        }
    }

    /// By Leg: "1 · Great Falls → Logan Pass", its distance, drive and fuel. The leg leaves from the layout's `fromName`, the name the
    /// three distances use; it goes to `basis.stopNames`, which B2 fills with place names (REVIEW-TC3A N11). A leg whose gallons are
    /// unknown (no vehicle, or loading) has "–" under its "–". Spoken by TC3-0's recipe (its API section 3).
    var legRows: [LegRowValue] {
        drives.indices.map { index in
            let drive = drives[index], leg = costs.legs[index], to = name(drive.toStopID)
            let minutes = basis.driving.perLeg.indices.contains(index) ? basis.driving.perLeg[index] : nil
            let caption: String, spokenFuel: String
            if leg.energyTenths == nil {
                caption = CostsText.unknown
                spokenFuel = CostsWords.spokenUnknown
            } else if let cents = leg.fuelCents, let milli = leg.priceMilli, let energyUnit = costs.unit {
                caption = CostsWords.atPrice(energy(leg.energyTenths), CostsText.price(milli: milli, locale: locale))
                spokenFuel = CostsWords.joinedSpoken([
                    CostsWords.spokenMoney(cents: cents),
                    CostsWords.atPrice(CostsWords.spokenEnergy(tenths: leg.energyTenths, unit: energyUnit),
                                       CostsWords.spokenPrice(milli: milli, unit: energyUnit)),
                ])
            } else if prices[index].source == .pending {
                // Being found, not absent: "–", as the drive row's "5.5 gal · –" (REVIEW-TC3D S1).
                caption = CostsText.unknown
                spokenFuel = CostsWords.spokenUnknown
            } else {
                caption = CostsWords.noPrice
                spokenFuel = CostsWords.joinedSpoken([CostsWords.spokenMoney(cents: nil), CostsWords.noPrice])
            }
            let spokenDistance = CostsWords.spokenDistance(tenths: shownTenths(leg.tenthsOfMiles, leg.tenthsOfKilometers), unit: unit)
            return LegRowValue(title: CostsWords.legTitle(index + 1, from: drive.fromName, to: to),
                               distance: distance(leg.tenthsOfMiles, leg.tenthsOfKilometers), driveMinutes: minutes,
                               fuel: money(leg.fuelCents), fuelCaption: caption,
                               spoken: CostsWords.rowSpoken(CostsWords.legSpoken(index + 1, from: drive.fromName, to: to), [
                                   (column: CostsWords.distance, value: spokenDistance),
                                   (column: CostsWords.drive, value: CostsWords.spokenDuration(minutes: minutes)),
                                   (column: CostsWords.fuel, value: spokenFuel),
                               ]))
        }
    }

    /// One row per stay, in trip order, with the core's own count (`TripCostInputs.stays`): the nights inside the trip and their cents,
    /// "2 of 3 nights in this trip" for a stay that runs past it; unpriced, "no price" with Add Price (H11f). No arithmetic here.
    var lodgingRows: [LodgingRowValue] {
        basis.trip.stops.compactMap { stop in
            inputs.stays[stop.id].map { stay in
                LodgingRowValue(stopID: stop.id,
                                title: CostsWords.joinedLine([name(stop.id), CostsText.nights(stay.inTrip),
                                                              stay.cents.map { money($0) } ?? CostsWords.noPrice]),
                                note: stay.inTrip < stay.nights ? CostsText.nightsInTrip(stay.inTrip, of: stay.nights) : nil,
                                showsAddPrice: stay.cents == nil)
            }
        }
    }

    /// The formula (2.12; the electric one is ours, H11g) while the economy is known, the EIA credit of each regional figure in use, the
    /// EPA credit.
    func foot(_ selected: FuelBasis) -> [String] {
        guard let vehicle else { return [] }
        let figure = isElectric ? vehicle.kWhPer100Miles.map { CostsText.economy($0, unit: .kilowattHours, locale: locale) }
            : economyText(selected)
        var credits: [String] = []
        for case .regional(let average, _) in prices.map(\.source) {
            let credit = CostsText.eiaCredit(average, now: now, locale: locale)
            if !credits.contains(credit) { credits.append(credit) }
        }
        return [figure.map { CostsWords.formula($0, electric: isElectric) }].compactMap { $0 } + credits
            + (vehicle.epaID == nil ? [] : [CostsWords.epaCredit])
    }
}
