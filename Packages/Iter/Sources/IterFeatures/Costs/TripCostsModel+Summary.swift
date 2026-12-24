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
        let driving = CostsText.drivingTotal(minutes: basis.driving.trip, locale: locale)
        let spokenFuel = CostsWords.spokenMoney(cents: costs.totals.fuelCents)
        let isOff = if case .off = regional { true } else { false }
        return SummaryCostValues(
            vehicleRow: vehicleRow(selected), vehicleRowLines: vehicleRowLines(selected), vehicleRowSpoken: vehicleRowSpoken(selected),
            showsChooseVehicle: vehicle == nil,
            economy: EconomyOption.options(for: vehicle, selected: selected, locale: locale),
            customEconomy: vehicle == nil || isElectric ? nil : .customEconomy(mpg: fields.customMPG, locale: locale),
            phevNote: costs.plugInHybridGasOnly ? CostsWords.costedOnGasOnly : nil,
            yourPrice: yourPrice(captioned: true), sources: sources,
            // Nothing gas-shaped for an electric vehicle: no average could price it, so its trip does not say they are off.
            regionalOff: isOff && !isElectric ? CostsWords.regionalOffSummary : nil,
            days: isEmpty ? [] : days,
            totals: StatRowValue(distance: tripDistance, drivingMinutes: basis.driving.trip, driving: driving, fuel: bar.fuel.value, fuelCaption: nil,
                                 lodging: bar.lodging.value, total: bar.total.value, totalCaption: lodgingOnly(totalCents),
                                 spoken: CostsWords.rowSpoken(CostsWords.tripTotalsRow, [
                                     (column: CostsWords.distance, value: spokenDistance),
                                     (column: CostsWords.driving, value: spokenDriving),
                                     (column: CostsWords.fuel, value: spokenFuel),
                                     (column: CostsWords.lodging, value: CostsWords.spokenMoney(cents: lodgingCents)),
                                     (column: CostsWords.total, value: CostsWords.joinedSpoken([CostsWords.spokenMoney(cents: totalCents),
                                                                                               lodgingOnly(totalCents)])),
                                 ])),
            legs: legRows,
            legTotals: StatRowValue(distance: tripDistance, drivingMinutes: basis.driving.trip, driving: driving, fuel: bar.fuel.value,
                                    fuelCaption: costs.totals.energyTenths.map { energy($0) }, lodging: nil, total: nil, totalCaption: nil,
                                    spoken: CostsWords.rowSpoken(CostsWords.total, [
                                        (column: CostsWords.distance, value: spokenDistance),
                                        (column: CostsWords.drive, value: spokenDriving),
                                        (column: CostsWords.fuel, value: CostsWords.joinedSpoken([
                                            spokenFuel, costs.totals.energyTenths.map { CostsWords.spokenEnergy(tenths: $0, unit: costs.unit) },
                                        ])),
                                    ])),
            lodging: lodgingRows, lodgingTotal: bar.lodging.value,
            lodgingTotalSpoken: CostsWords.pairSpoken(label: CostsWords.total, value: CostsWords.spokenMoney(cents: lodgingCents),
                                                      caption: nil),
            foot: isEmpty ? [] : foot(selected))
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

    /// "32 mpg", or his Custom figure to one decimal, "30.0 mpg"; nil while the chosen basis has no figure.
    func economyText(_ selected: FuelBasis) -> String? {
        guard let figure = mpg(selected) else { return nil }
        return selected == .custom ? CostsWords.customEconomy(CostsText.customMPG(figure, locale: locale))
            : CostsText.economy(figure, unit: .gallons, locale: locale)
    }

    /// "2023 Toyota Camry LE/SE · 32 mpg combined", "… · 30.0 mpg custom", "… · 25.0 kWh/100 mi", "Choose Vehicle". A basis with no
    /// figure yet (Custom before he types one) is named alone, "… · Custom".
    func vehicleRow(_ selected: FuelBasis) -> String {
        vehicle == nil ? CostsWords.chooseVehicle : CostsWords.joinedLine(vehicleRowLines(selected))
    }

    /// The row's two lines, the name over the economy (frame 16): one builder, so the one-line row is these joined.
    func vehicleRowLines(_ selected: FuelBasis) -> [String] {
        guard let vehicle else { return [] }
        if isElectric { return [vehicle.name, CostsText.economy(vehicle.kWhPer100Miles, unit: .kilowattHours, locale: locale)] }
        return [vehicle.name, economyText(selected).map { CostsWords.economyOnBasis($0, selected) } ?? selected.title]
    }

    /// The row in words (9): the Garage's own spoken figures (`CostsWords.Garage.spokenMPG`, `spokenKWh`), so a vehicle reads the same in
    /// Summary as in its Garage row: "2023 Toyota Camry LE/SE, 32 miles per gallon combined", "…, 27.5 miles per gallon custom",
    /// "Test EV, 25.0 kilowatt hours per 100 miles"; "…, Custom" before a figure; "–" figures as "no data".
    func vehicleRowSpoken(_ selected: FuelBasis) -> String {
        guard let vehicle else { return CostsWords.chooseVehicle }
        if isElectric {
            let figure = vehicle.kWhPer100Miles.map { CostsWords.Garage.spokenKWh($0.formatted(.number.precision(.fractionLength(1)).locale(locale))) }
            return CostsWords.joinedSpoken([vehicle.name, figure ?? CostsWords.spokenUnknown])
        }
        let economy = mpg(selected).map { figure in
            CostsWords.economyOnBasis(CostsWords.Garage.spokenMPG(selected == .custom ? CostsText.customMPG(figure, locale: locale)
                                                                                          : CostsText.mpg(figure, locale: locale)), selected)
        }
        return CostsWords.joinedSpoken([vehicle.name, economy ?? selected.title])
    }

    /// One row per source in use, in trip order, with the legs it prices (6.6). An electric vehicle names none (2.12: "Your price"
    /// "$0.160" "per kWh" only).
    var sources: [SourceRowValue] {
        guard !isElectric else { return [] }
        return FuelPriceResolver.groups(of: prices).compactMap { group in
            CostsText.sourceRow(group, now: now, timeZone: timeZone, locale: locale).map { row in
                // A fuel stop's passed-over price; the trip's own is the Your price field's note.
                let skipped = group.legs.joined().flatMap { prices[$0 - 1].skippedForGrade }.first { $0.origin != .trip }
                // The source and its date as one sentence, then the price and the legs in words (DESIGN 9: no "·", no "$").
                let spoken = CostsWords.joinedSpoken([
                    CostsText.sourceText(group.source, now: now, timeZone: timeZone, locale: locale),
                    CostsWords.spokenPrice(milli: group.priceMilli, unit: .gallons), CostsWords.spokenLegRanges(group.legs),
                    skipped.map { CostsWords.spokenSkipped($0) },
                ])
                return SourceRowValue(title: row.title, detail: row.detail, gradeNote: skipped.map { CostsText.skippedText($0, locale: locale) },
                                      spoken: spoken)
            }
        }
    }

    /// By Leg: "1 · Great Falls → Logan Pass", its distance, drive and fuel. The leg leaves from the layout's `fromName`, the name the
    /// three distances use; it goes to `basis.stopNames`, which the trip's plan fills with place names. A leg whose gallons are
    /// unknown (no vehicle, or loading) has "–" under its "–". Spoken as every StatTable row is (`CostsWords.rowSpoken`).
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
                // Being found, not absent: "–", as the drive row's "5.5 gal · –".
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
    /// "2 of 3 nights in this trip" for a stay that runs past it; unpriced, "no price" with Add Price. No arithmetic here.
    var lodgingRows: [LodgingRowValue] {
        basis.trip.stops.compactMap { stop in
            inputs.stays[stop.id].map { stay in
                LodgingRowValue(stopID: stop.id,
                                title: CostsWords.joinedLine([name(stop.id), CostsText.nights(stay.inTrip),
                                                              stay.cents.map { money($0) } ?? CostsWords.noPrice]),
                                line: CostsWords.joinedLine([name(stop.id), CostsText.nights(stay.inTrip)]),
                                amount: stay.cents.map { money($0) } ?? CostsText.unknown,
                                note: stay.inTrip < stay.nights ? CostsText.nightsInTrip(stay.inTrip, of: stay.nights) : nil,
                                showsAddPrice: stay.cents == nil,
                                spoken: CostsWords.joinedSpoken([
                                    name(stop.id), CostsText.nights(stay.inTrip),
                                    stay.cents.map { CostsWords.spokenMoney(cents: $0) } ?? CostsWords.noPrice,
                                    stay.inTrip < stay.nights ? CostsText.nightsInTrip(stay.inTrip, of: stay.nights) : nil,
                                ]))
            }
        }
    }

    /// The formula (2.12, and its electric form) while the economy is known, the EIA credit of each regional figure in use, the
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
