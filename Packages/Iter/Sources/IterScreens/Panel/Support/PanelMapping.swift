import Foundation
import IterFeatures
import IterGoActivity
import IterModel
import IterSky
import IterUI

/// Model values onto the kit's plain values (the kit takes values and knows no model). One place, so a chip on Home, a row in Results
/// and the header of a place card are built the same way and cannot disagree.
@MainActor
enum PanelMapping {
    // MARK: Chips

    /// A score is dashed when its confidence is low or it comes from a forecast that is not complete yet, a quick forecast that the full one
    /// will replace (DESIGN 4.1, D12). The one rule, for the chips and the week cells; what "provisional" is for each value is below.
    static func isDashed(isLowConfidence: Bool, isProvisional: Bool) -> Bool { isLowConfidence || isProvisional }

    /// The chip's state flags: loading ("–" and a pulse), no forecast (card fill, en dash), dashed (`isDashed`) and stale (the clock badge).
    /// `isProvisional` is for a caller that knows more than the score does (the place card's headline tier).
    static func chipState(_ s: FindScore, isProvisional: Bool = false) -> ScoreChip.State {
        var state: ScoreChip.State = []
        switch s.state {
        case .loading: state.insert(.loading)
        case .noForecast: state.insert(.noForecast)
        case .scored: break
        }
        if !s.hasWindow, s.value == nil { state.insert(.noForecast) }
        if s.value != nil, isDashed(isLowConfidence: s.isLowConfidence, isProvisional: s.isProvisional || isProvisional) { state.insert(.lowConfidence) }
        if s.isStale, s.value != nil { state.insert(.stale) }
        return state
    }

    static func level(_ c: Confidence?) -> ConfidenceLevel? {
        switch c {
        case .low?: .low
        case .medium?: .medium
        case .high?: .high
        case nil: nil
        }
    }

    static func band(_ b: LightBand?) -> ScoreBand? { b.flatMap { ScoreBand(rawValue: $0.rawValue) } }

    /// The Go snapshot's mirrors of the engine's enums, case by case (a new case is a compile error here, not a silent mismatch).
    static func band(_ b: GoBand?) -> ScoreBand? {
        switch b {
        case .poor?: .poor
        case .fair?: .fair
        case .good?: .good
        case .great?: .great
        case .epic?: .epic
        case nil: nil
        }
    }

    static func level(_ c: GoConfidence) -> ConfidenceLevel {
        switch c {
        case .low: .low
        case .medium: .medium
        case .high: .high
        }
    }

    /// The caption under a chip: the day word when the window's day is not today in the place's zone ("tonight" for a night window),
    /// then the zone's abbreviation when the place's clock differs from the device's at that instant, or the offset of an estimated zone
    /// (DESIGN 4.1, "Changes after the value workers" 2).
    static func caption(_ s: FindScore, device: TimeZone, now: Date, locale: Locale) -> ChipCaption {
        let today = LocalDay(now, in: s.timeZone)
        let night = s.kind == .night
        let word: String? = (s.day != today || night) ? TimeText.dayWord(s.day, today: today, isNight: night, locale: locale) : nil
        return ChipCaption.make(dayWord: word, zoneAbbreviation: s.zoneAbbreviation(comparedTo: device), zoneIsEstimate: s.zoneIsEstimate,
                                zone: s.timeZone, start: s.start, locale: locale)
    }

    static func chip(_ s: FindScore, device: TimeZone, now: Date, locale: Locale, isProvisional: Bool = false) -> PlaceRowView.Chip {
        PlaceRowView.Chip(kind: s.kind, time: s.start, zone: s.timeZone, score: s.value, state: chipState(s, isProvisional: isProvisional), band: band(s.band),
                          confidence: level(s.confidence), caption: caption(s, device: device, now: now, locale: locale))
    }

    // MARK: The week grid

    /// A cell of the week grid from the model's. A provisional cell (a score from an earlier forecast tier) keeps its number and is drawn with
    /// the low-confidence dash until the full forecast replaces it (DESIGN 2.4 "Quick forecast"); only a cell with no answer yet is loading.
    static func weekCell(_ c: WeekCell) -> WeekGrid.Cell {
        WeekGrid.Cell(score: c.score, isLowConfidence: isDashed(isLowConfidence: c.isLowConfidence, isProvisional: c.isProvisional), isLoading: c.load == .loading, confidence: level(c.confidence))
    }

    // MARK: Light bars

    /// The place card's bar: the day's sun events, read off the windows the engine gave (blue morning starts at civil dawn, golden morning
    /// ends with the sun 6° up, golden evening starts with it 6° down, blue evening ends at civil dusk).
    static func lightBarDay(_ t: LightTimeline, zone: TimeZone) -> LightBar.Day {
        func span(_ kind: LightWindowKind) -> TimeSpan? { t.windows.first { $0.kind == kind }?.span }
        return LightBar.Day(start: t.dayStart, end: t.dayEnd, zone: zone, civilDawn: span(.blueMorning)?.start, sunrise: t.sunrise,
                            goldenMorningEnd: span(.goldenMorning)?.end, goldenEveningStart: span(.goldenEvening)?.start, sunset: t.sunset,
                            civilDusk: span(.blueEvening)?.end)
    }

    // MARK: Results rows

    /// A result's third line: its kind and sources, led by "Low confidence · " while its score is low; while it is quick, "Quick forecast · Arch" with
    /// no source count until the score is final, so the line ends whole. A dashed chip always has its reason beside it (DESIGN 2.3, 4.3, L2). The
    /// saved place's bookmark leads. The Mac's rows leave the count of sources to the Sources popover (`countsSources`).
    static func resultDetail(_ row: FindRow, countsSources: Bool = true, locale: Locale) -> PlaceRowView.Detail {
        if row.score?.isQuick == true {
            return PlaceRowView.Detail(String(localized: "Quick forecast · \(row.kindsText)", locale: locale, comment: "A result row's third line while its score is a quick forecast"), isSaved: row.isSaved)
        }
        let text = countsSources ? RowText.resultDetail(kind: row.kindsText, sourceCount: row.sourceNames.count, locale: locale) : row.kindsText
        return PlaceRowView.Detail(text, isSaved: row.isSaved,
                                   isLowConfidence: row.score?.isLowConfidence ?? false)
    }

    /// A row's chip before any forecast has answered: the window's symbol and time with "–" for the score, redacted with the row.
    static var placeholderChip: PlaceRowView.Chip {
        PlaceRowView.Chip(kind: .goldenMorning, time: Date(timeIntervalSince1970: 0), zone: .gmt, score: nil, state: [.loading], band: nil)
    }

    // MARK: Drives

    /// `PlaceRowView.Figure` from a `DriveTime`: routed means a router answered and did not call its route an estimate. A drive whose
    /// seconds are unknown uses its whole minutes. Never 0.
    static func figure(_ d: DriveTime?) -> PlaceRowView.Figure? {
        guard let d else { return nil }
        return PlaceRowView.Figure(seconds: d.seconds ?? TimeInterval(d.minutes * 60), meters: d.meters, isRouted: d.basis.isRouted, isEstimate: d.isEstimate)
    }

    // MARK: Words

    /// "3 sources in 2 s": Results' foot, how many sources answered and how long the search took (DESIGN 2.3).
    static func searched(sources: Int, elapsed: TimeInterval, locale: Locale) -> String {
        String(localized: "\(InflectedCount.sources(sources, locale: locale)) in \(TimeText.elapsed(elapsed, locale: locale))", locale: locale,
               comment: "Results foot: how many sources answered and how long it took, e.g. 3 sources in 2 s")
    }

    /// "Dec 8 – 11 · 9 stops": a trip's dates and stops, on Home and in Suggestions.
    static func tripLine(startDay: LocalDay, endDay: LocalDay, stops: Int, today: LocalDay, locale: Locale) -> String {
        "\(TimeText.dateRange(from: startDay, to: endDay, today: today, locale: locale)) · \(InflectedCount.stops(stops, locale: locale))"
    }

    /// "Sunrise 7:24 AM tomorrow" (a window's name, its start and its day word): the line that stands for a compact chip.
    static func windowLine(_ s: FindScore, now: Date, locale: Locale) -> String {
        let name = LightText.name(s.kind)
        let t = TimeText.time(s.start, in: s.timeZone, locale: locale)
        let today = LocalDay(now, in: s.timeZone)
        var line = "\(name) \(t)"
        if s.day != today || s.kind == .night { line += " " + TimeText.dayWord(s.day, today: today, isNight: s.kind == .night, locale: locale) }
        // A place whose clock is a guess says the offset it is shown in: the only honest thing to say.
        if s.zoneIsEstimate { line += " " + TimeText.gmtOffset(s.timeZone, at: s.start) }
        return line
    }

    /// "Tomorrow 7:24 AM": the day and the time of a window, the day first, for a row whose chip's symbol already names the window (the Mac sidebar's saved places). VoiceOver reads
    /// `windowLine` in its place.
    static func dayTimeLine(_ s: FindScore, now: Date, locale: Locale) -> String {
        let day = TimeText.dayWord(s.day, today: LocalDay(now, in: s.timeZone), isNight: s.kind == .night, locale: locale)
        var line = "\(day.prefix(1).uppercased(with: locale))\(day.dropFirst()) \(TimeText.time(s.start, in: s.timeZone, locale: locale))"
        if s.zoneIsEstimate { line += " " + TimeText.gmtOffset(s.timeZone, at: s.start) }   // as in `windowLine`
        return line
    }

    /// The kind symbol of a result: its first feature kind's, else the landscape category's.
    static func symbol(kinds: [FeatureKind]) -> CategorySymbol {
        kinds.first.map { CategorySymbol.symbol($0) } ?? CategorySymbol.symbol(PlaceCategory.landscape)
    }
}

// MARK: - Provisional

// What "provisional" means for each value the Panel draws: a score from a forecast the full one will replace (DESIGN 4.1, D12). Decided here,
// once per value type; `WeekCell.isProvisional` is the model's own.
extension FindScore { var isProvisional: Bool { isQuick } }
extension HeadlineScore { var isProvisional: Bool { tier != .complete } }
extension BuildStop { var isProvisional: Bool { scoreIsImproving } }
