import Foundation
import IterModel
@testable import IterUI

/// The numbers of `docs/redesign/wireframes/SAMPLE-DATA.md`, as plain values for the component snapshots: Mon 7 Dec 2026,
/// 6:20 PM in Moab, and Canyon Country on Thu 10 Dec.
enum Sample {
    static let denver = TimeZone(identifier: "America/Denver")!
    static let pacific = TimeZone(identifier: "America/Los_Angeles")!
    static let today = LocalDay(year: 2026, month: 12, day: 7)
    static let now = at(7, 18, 20)

    /// An instant in Moab, `day` of December 2026.
    static func at(_ day: Int, _ h: Int, _ m: Int, _ s: Int = 0) -> Date {
        LocalDay(year: 2026, month: 12, day: day).at(hour: h, minute: m, in: denver).addingTimeInterval(Double(s))
    }

    static func chip(_ kind: LightWindowKind, _ time: Date, _ score: Int?, zone: TimeZone = denver, state: ScoreChip.State = [],
                     band: ScoreBand? = nil, confidence: ConfidenceLevel? = nil, caption: ChipCaption? = nil) -> PlaceRowView.Chip {
        PlaceRowView.Chip(kind: kind, time: time, zone: zone, score: score, state: state, band: band, confidence: confidence, caption: caption)
    }

    /// The caption of a window tomorrow in the device's zone.
    static let tomorrow = ChipCaption(dayWord: "tomorrow")
    /// A zone's offset is an estimate: `Etc/GMT+7`, the fixed offset of a longitude guess.
    static let guessedZone = TimeZone(identifier: "Etc/GMT+7")!

    static let mesaChip = chip(.goldenMorning, at(8, 7, 24), 58, band: .good, confidence: .high, caption: tomorrow)
    static let delicateChip = chip(.goldenEvening, at(8, 16, 14), 31, band: .poor, confidence: .high, caption: tomorrow)
    static let goblinChip = chip(.goldenEvening, at(8, 16, 20), 46, band: .fair, confidence: .medium, caption: tomorrow)
    static let horseshoeChip = chip(.goldenMorning, at(8, 7, 26), 85, band: .great, confidence: .high, caption: tomorrow)
    static let tunnelChip = chip(.goldenEvening, LocalDay(year: 2026, month: 12, day: 8).at(hour: 15, minute: 59, in: pacific), 58,
                                 zone: pacific, band: .good, confidence: .low, caption: ChipCaption(dayWord: "tomorrow", zoneAbbreviation: "PST"))

    /// The light-bar day at Mesa Arch on Tue 8 Dec: civil dawn 6:54, sunrise 7:24, +6° 8:05, +6° 4:17 PM, sunset 4:58, dusk 5:28.
    static func lightDay(_ d: Int = 8) -> LightBar.Day {
        let start = LocalDay(year: 2026, month: 12, day: d).start(in: denver)
        return LightBar.Day(start: start, end: start.addingTimeInterval(86_400), zone: denver, civilDawn: at(d, 6, 54), sunrise: at(d, 7, 24),
                            goldenMorningEnd: at(d, 8, 5), goldenEveningStart: at(d, 16, 17), sunset: at(d, 16, 58), civilDusk: at(d, 17, 28))
    }
}
