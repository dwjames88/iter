import Foundation
import IterCosts
import IterModel

/// A day flag's words, composed in one place for every reader: the Day pane shows them and VoiceOver speaks them, and Siri
/// says them, so what is heard about a day cannot differ between the two. The caller gives its own way of writing a time, for each kind
/// of time a flag carries: `instant`, a schedule time in its zone (No rest's two times), and `wallTime`, a setting's time printed as set
/// (Leaves before, Arrives after). Only the flags' `CostsWords` templates are used, with `CostsText.drivingTotal` (and its spoken twin)
/// for the driving limit and the tenths and whole distance texts for the fuel range warning, which names the refill the trip's vehicle
/// takes (`RefillKind`): "No fuel stop for …" or "No charging stop for …". No wording of its own.
extension DayPaneFlag {
    /// What the Day pane shows: the title (a danger or warning StatusLabel, or the note in secondary text) and, for No rest, its one line
    /// under it. "No fuel stop for 312.4 mi · range about 290 mi"; a stretch holding an estimated drive is a bound, in whole units,
    /// "No fuel stop for at least 312 mi · range about 290 mi". `locale` groups the figures.
    public func shown(instant: (Date, TimeZone) -> String, wallTime: (LocalTime) -> String,
                      locale: Locale) -> (title: String, detail: String?) {
        switch self {
        case .doesNotFit:
            return (title: CostsWords.doesNotFit, detail: nil)
        case .noRest(let rest):
            return (title: CostsWords.noRest, detail: Self.noRestLine(rest, instant))
        case .leavesBeforeDayStart(let start):
            return (title: CostsWords.leavesBefore(wallTime(start)), detail: nil)
        case .overDrivingLimit(let minutes):
            return (title: CostsWords.overDriving(CostsText.drivingTotal(minutes: minutes, locale: locale)), detail: nil)
        case .noFuelStop(.measured(let tenths), let range, let unit, let refill):
            let stretch = CostsText.distance(miles: tenths, kilometers: tenths, unit: unit, locale: locale)
            let rangeText = CostsText.distance(whole: range, unit: unit, locale: locale)
            switch refill {
            case .fuel: return (title: CostsWords.noFuelStop(measured: stretch, range: rangeText), detail: nil)
            case .charge: return (title: CostsWords.noChargingStop(measured: stretch, range: rangeText), detail: nil)
            }
        case .noFuelStop(.atLeast(let whole), let range, let unit, let refill):
            let stretch = CostsText.distance(whole: whole, unit: unit, locale: locale)
            let rangeText = CostsText.distance(whole: range, unit: unit, locale: locale)
            switch refill {
            case .fuel: return (title: CostsWords.noFuelStop(atLeast: stretch, range: rangeText), detail: nil)
            case .charge: return (title: CostsWords.noChargingStop(atLeast: stretch, range: rangeText), detail: nil)
            }
        case .arrivesAfterLatest(let latest):
            return (title: CostsWords.arrivesAfter(wallTime(latest)), detail: nil)
        case .noPlaceToStay:
            return (title: CostsWords.noPlaceToStay, detail: nil)
        case .drivesEstimated(let notChecked):
            return (title: CostsWords.drivesEstimatedNote(fuelRangeNotChecked: notChecked), detail: nil)
        case .fuelRangeNotChecked:
            return (title: CostsWords.fuelRangeNotCheckedNote, detail: nil)
        }
    }

    /// The flag as one spoken sentence (DESIGN 9), for VoiceOver on the pane and for Siri: "No rest, Arrives 9:00 AM, after the 8:00 AM day
    /// start"; "Over 8 hours of driving"; "No fuel stop for at least 312 miles, range about 290 miles"; "Drives estimated, fuel range not
    /// checked". The times are the caller's, as for `shown`.
    public func spoken(instant: (Date, TimeZone) -> String, wallTime: (LocalTime) -> String) -> String {
        switch self {
        case .doesNotFit:
            return CostsWords.doesNotFit
        case .noRest(let rest):
            return CostsWords.flagSpoken(CostsWords.noRest, Self.noRestLine(rest, instant))
        case .leavesBeforeDayStart(let start):
            return CostsWords.leavesBefore(wallTime(start))
        case .overDrivingLimit(let minutes):
            return CostsWords.overDriving(CostsText.drivingTotalSpoken(minutes: minutes))
        case .noFuelStop(.measured(let tenths), let range, let unit, let refill):
            let stretch = CostsWords.spokenDistance(tenths: tenths, unit: unit), rangeText = CostsWords.spokenDistance(whole: range, unit: unit)
            switch refill {
            case .fuel: return CostsWords.noFuelStopSpoken(measured: stretch, range: rangeText)
            case .charge: return CostsWords.noChargingStopSpoken(measured: stretch, range: rangeText)
            }
        case .noFuelStop(.atLeast(let whole), let range, let unit, let refill):
            let stretch = CostsWords.spokenDistance(whole: whole, unit: unit), rangeText = CostsWords.spokenDistance(whole: range, unit: unit)
            switch refill {
            case .fuel: return CostsWords.noFuelStopSpoken(atLeast: stretch, range: rangeText)
            case .charge: return CostsWords.noChargingStopSpoken(atLeast: stretch, range: rangeText)
            }
        case .arrivesAfterLatest(let latest):
            return CostsWords.arrivesAfter(wallTime(latest))
        case .noPlaceToStay:
            return CostsWords.noPlaceToStay
        case .drivesEstimated(let notChecked):
            return CostsWords.drivesEstimatedNoteSpoken(fuelRangeNotChecked: notChecked)
        case .fuelRangeNotChecked:
            return CostsWords.fuelRangeNotCheckedNoteSpoken
        }
    }

    /// No rest's line, its two times written by the caller in the previous stop's zone.
    private static func noRestLine(_ rest: NoRest, _ instant: (Date, TimeZone) -> String) -> String {
        CostsWords.noRestLine(freed: rest.freed, at: instant(rest.freedAt, rest.zone), against: rest.against,
                              at: instant(rest.againstAt, rest.zone))
    }
}
