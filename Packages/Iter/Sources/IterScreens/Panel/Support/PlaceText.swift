import Foundation
import IterAstro
import IterFeatures
import IterModel
import IterSky
import IterUI

/// The words of the place card's modules (DESIGN 2.4, 6.1, 6.4): built from the model's values, with the kit's formats. No number is typed
/// here; a line that needs a value the model does not have is nil and the module leaves it out. Every switch over a model enum is
/// exhaustive, with no `default:`, so a new case is a compile error that points here.
enum PlaceText {
    // MARK: Windows

    static func isMorning(_ kind: LightWindowKind) -> Bool {
        switch kind {
        case .blueMorning, .goldenMorning: true
        case .goldenEvening, .blueEvening, .night: false
        }
    }

    /// What the skyline takes of a window: the same figure a stop's terrain line gives, computed by the one rule (`BuildTerrainNote`, D1): Mesa
    /// Arch on Thursday, 7:25 AM to 7:34 AM, is 9 min, and the engine's 493 s is not rounded on its own.
    static func terrain(_ w: WindowDetail) -> BuildTerrainNote? {
        BuildTerrainNote(window: w.span, effective: w.effectiveSpan, lostSeconds: w.terrainLostSeconds)
    }

    /// When the light ends, in the form of module 3: "golden until 8:05 AM" for a sunrise window, "until sunset 4:56 PM" for golden hour, and
    /// with a ridge on the evening side "direct light until 4:46 PM" (the terrain-adjusted end, DESIGN 6.4).
    static func lightEnds(_ w: WindowDetail, zone: TimeZone, locale: Locale) -> String {
        let end = TimeText.time(w.span.end, in: zone, locale: locale)
        switch w.kind {
        case .goldenMorning:
            return String(localized: "golden until \(end)", locale: locale, comment: "Next light: a sunrise window's end")
        case .goldenEvening:
            if terrain(w) != nil {
                let direct = TimeText.time(w.effectiveEnd, in: zone, locale: locale)
                return String(localized: "direct light until \(direct)", locale: locale, comment: "Next light: a golden hour cut by a ridge")
            }
            return String(localized: "until sunset \(end)", locale: locale, comment: "Next light: golden hour's end is sunset")
        case .blueMorning:
            return String(localized: "until sunrise \(end)", locale: locale, comment: "Next light: morning blue hour ends at sunrise")
        case .blueEvening, .night:
            return String(localized: "until \(end)", locale: locale, comment: "Next light: a window's end")
        }
    }

    /// The terrain line, only when the skyline changes the window: "Sun clears the ridge at 7:32 AM, 8 min after sunrise" for a morning
    /// window (the effective start) or "Sun goes behind the ridge at 4:46 PM, 10 min before sunset" for an evening one (the effective end).
    static func terrainLine(_ w: WindowDetail, zone: TimeZone, locale: Locale) -> String? {
        guard let note = terrain(w), let effective = w.effectiveSpan else { return nil }
        let shown = TimeText.shortDuration(TimeInterval(note.minutes) * 60, locale: locale)
        switch note.side {
        case .start:
            let at = TimeText.time(effective.start, in: zone, locale: locale)
            return String(localized: "Sun clears the ridge at \(at), \(shown) after sunrise", locale: locale, comment: "Next light: the ridge delays the first direct light")
        case .end:
            let at = TimeText.time(effective.end, in: zone, locale: locale)
            return String(localized: "Sun goes behind the ridge at \(at), \(shown) before sunset", locale: locale, comment: "Next light: the ridge ends the direct light early")
        }
    }

    /// Module 3's foot while the score is a quick forecast, on one line: "Quick forecast from MET Norway", and in a sample run "Quick forecast ·
    /// Sample data", which has no other sources loading to speak of (DESIGN 2.4 States, L3).
    static func quickFoot(sourceName: String, isSample: Bool, locale: Locale) -> String {
        let quick = StatusWord.quickForecast.text(locale: locale)
        return (isSample ? "\(quick) · \(sourceName)" : String(localized: "\(quick) from \(sourceName)", locale: locale)).brokenOnlyAtDots
    }

    // MARK: Why (module 3a)

    /// What the rows of "Why 58" measure: "Averages over the window, 7:24 AM to 8:05 AM", the scored window's own start and end as displayed.
    static func whyCaption(_ w: WindowDetail, zone: TimeZone, locale: Locale) -> String {
        String(localized: "Averages over the window, \(TimeText.time(w.span.start, in: zone, locale: locale)) to \(TimeText.time(w.span.end, in: zone, locale: locale))", locale: locale)
    }

    struct Factor { var name: String; var symbol: String; var value: String }

    /// One contributor as a row of "Why 58": its name, its symbol and the measured value ("High and mid cloud · 45%").
    static func factor(_ c: LightContributor, locale: Locale) -> Factor {
        let pct = NumberText.percent(c.value, locale: locale)
        switch c.factor {
        case .lowCloud: return Factor(name: String(localized: "Low cloud", locale: locale), symbol: "cloud.fill", value: pct)
        case .midHighCloud: return Factor(name: String(localized: "High and mid cloud", locale: locale), symbol: "cloud", value: pct)
        case .totalCloud: return Factor(name: String(localized: "Cloud cover", locale: locale), symbol: "cloud", value: pct)
        case .clearSky: return Factor(name: String(localized: "Clear sky", locale: locale), symbol: "sun.max", value: pct)
        case .precipitation:
            return Factor(name: String(localized: "Rain chance", locale: locale), symbol: "cloud.rain", value: pct)
        case .visibility:
            return Factor(name: String(localized: "Visibility", locale: locale), symbol: "eye", value: TimeText.distance(kilometers: c.value, locale: locale))
        case .moonlight: return Factor(name: String(localized: "Moonlight", locale: locale), symbol: "moon.fill", value: pct)
        case .darkSky: return Factor(name: String(localized: "Dark sky", locale: locale), symbol: "moon.stars", value: pct)
        case .wind: return Factor(name: String(localized: "Wind", locale: locale), symbol: "wind", value: NumberText.wind(metersPerSecond: c.value, locale: locale))
        case .aerosol: return Factor(name: String(localized: "Haze", locale: locale), symbol: "smoke", value: "")
        case .fog: return Factor(name: String(localized: "Fog risk", locale: locale), symbol: "cloud.fog", value: "")
        case .humidity: return Factor(name: String(localized: "Humidity", locale: locale), symbol: "humidity", value: "\(Int(c.value.rounded()))%")
        case .terrain: return Factor(name: String(localized: "Ridge on the horizon", locale: locale), symbol: "mountain.2", value: "")
        case .milkyWay: return Factor(name: String(localized: "Milky Way core", locale: locale), symbol: "sparkles", value: "\(Int(c.value.rounded()))°")
        case .transparency: return Factor(name: String(localized: "Transparency", locale: locale), symbol: "circle.dotted", value: pct)
        case .lightPollution: return Factor(name: String(localized: "Light pollution", locale: locale), symbol: "building.2", value: "")
        case .seeing: return Factor(name: String(localized: "Seeing", locale: locale), symbol: "scope", value: "")
        }
    }

    /// A note in words ("The ridge delays direct light by 8 min").
    static func note(_ n: SkyNote, kind: LightWindowKind, locale: Locale) -> String {
        switch n {
        case .missing(let input):
            return String(localized: "No \(ConditionsText.input(input)) data", locale: locale)
        case .persistence:
            return String(localized: "Beyond the forecast: the last forecast day is carried forward.", locale: locale)
        case .precipitationFromAmount:
            return String(localized: "Rain is judged from the forecast amount.", locale: locale)
        case .stale(let age):
            return String(localized: "The forecast is \(TimeText.shortDuration(age, locale: locale)) old.", locale: locale)
        case .sourceSpread(let low, let high):
            return String(localized: "Sources differ on cloud: \(NumberText.percent(low, locale: locale)) to \(NumberText.percent(high, locale: locale)).", locale: locale)
        case .terrainEndsWindowEarly(let by):
            let d = TimeText.shortDuration(by, locale: locale)
            return isMorning(kind)
                ? String(localized: "The ridge delays direct light by \(d).", locale: locale)
                : String(localized: "The ridge ends direct light \(d) early.", locale: locale)
        case .transparencyFromProxy:
            return String(localized: "Transparency is estimated, not measured.", locale: locale)
        case .clampedLow: return String(localized: "The score was raised to 0.", locale: locale)
        case .clampedHigh: return String(localized: "The score was lowered to 100.", locale: locale)
        case .observationTooOld: return String(localized: "The nearest observation is too old to count.", locale: locale)
        case .observationTooFar: return String(localized: "The nearest observation is too far away to count.", locale: locale)
        case .observationDistanceUnknown: return String(localized: "The distance to the nearest observation is unknown.", locale: locale)
        case .noObservation: return String(localized: "No observation was available.", locale: locale)
        }
    }

    // MARK: Sky at the window (module 6)

    /// A sentence for one contributor that moved the score: what it means for the light. Nil for a neutral one.
    private static func sentence(_ c: LightContributor, locale: Locale) -> String? {
        switch (c.factor, c.effect) {
        case (_, .neutral): return nil
        case (.midHighCloud, .helps): return String(localized: "High cloud should catch colour.", locale: locale)
        case (.midHighCloud, .hurts): return String(localized: "Thick cloud aloft may mute the colour.", locale: locale)
        case (.lowCloud, .helps): return String(localized: "Low cloud is light, so the horizon should stay open.", locale: locale)
        case (.lowCloud, .hurts): return String(localized: "Low cloud may block the horizon.", locale: locale)
        case (.totalCloud, .helps), (.clearSky, .helps): return String(localized: "The sky is mostly clear.", locale: locale)
        case (.totalCloud, .hurts), (.clearSky, .hurts): return String(localized: "Heavy cloud may hide the sun.", locale: locale)
        case (.precipitation, .helps): return String(localized: "Rain is unlikely.", locale: locale)
        case (.precipitation, .hurts): return String(localized: "Rain is possible.", locale: locale)
        case (.visibility, .helps): return String(localized: "Visibility is good.", locale: locale)
        case (.visibility, .hurts): return String(localized: "Low visibility may flatten the view.", locale: locale)
        case (.aerosol, .helps): return String(localized: "The air is clean.", locale: locale)
        case (.aerosol, .hurts): return String(localized: "Haze may soften the light.", locale: locale)
        case (.wind, .helps): return String(localized: "Wind is light.", locale: locale)
        case (.wind, .hurts): return String(localized: "Wind may shake long exposures.", locale: locale)
        case (.terrain, .helps): return String(localized: "The skyline is clear of the sun.", locale: locale)
        case (.terrain, .hurts): return String(localized: "A ridge on the horizon delays the light.", locale: locale)
        case (.moonlight, .helps), (.moonlight, .hurts): return String(localized: "The moon is up.", locale: locale)
        case (.darkSky, .helps), (.darkSky, .hurts): return String(localized: "The sky is dark.", locale: locale)
        case (.fog, .helps), (.fog, .hurts): return String(localized: "Fog is possible.", locale: locale)
        case (.humidity, .helps), (.humidity, .hurts): return String(localized: "Humidity matters tonight.", locale: locale)
        case (.milkyWay, .helps), (.milkyWay, .hurts): return String(localized: "The Milky Way core is up.", locale: locale)
        case (.transparency, .helps), (.transparency, .hurts): return String(localized: "Transparency is a factor.", locale: locale)
        case (.lightPollution, .helps), (.lightPollution, .hurts): return String(localized: "Light pollution is a factor.", locale: locale)
        case (.seeing, .helps), (.seeing, .hurts): return String(localized: "Seeing is a factor.", locale: locale)
        }
    }

    /// The summary of module 6: one or two short sentences from the two strongest contributors, built on the device.
    static func skySummary(_ w: WindowDetail, locale: Locale) -> String? {
        let strongest = w.contributors.filter { $0.effect != .neutral }.sorted { abs($0.points) > abs($1.points) }.prefix(2)
        let sentences = strongest.compactMap { sentence($0, locale: locale) }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    // MARK: Moon

    static func moonWord(_ name: MoonPhase.Name, locale: Locale) -> String {
        switch name {
        case .new: String(localized: "new", locale: locale)
        case .waxingCrescent: String(localized: "waxing crescent", locale: locale)
        case .firstQuarter: String(localized: "first quarter", locale: locale)
        case .waxingGibbous: String(localized: "waxing gibbous", locale: locale)
        case .full: String(localized: "full", locale: locale)
        case .waningGibbous: String(localized: "waning gibbous", locale: locale)
        case .lastQuarter: String(localized: "last quarter", locale: locale)
        case .waningCrescent: String(localized: "waning crescent", locale: locale)
        }
    }

    // MARK: Sources and stations

    /// "NOAA HRRR · run 5:00 PM · 42 min ago" for a forecast and "KCNY · 18 min ago" for an observation (the age counts from the fetch
    /// for the first and from the observation for the second, DESIGN 6.1); "Stale, as of 6:29 AM" in place of the age when it is old.
    static func sourceLine(_ f: FreshnessFact, now: Date, zone: TimeZone, locale: Locale) -> String {
        let observed = f.ageBasis == .observed
        let at = observed ? (f.issuedAt ?? f.fetchedAt) : f.fetchedAt
        if f.isStale { return "\(f.displayName) · \(DataText.staleText(asOf: at, now: now, in: zone, locale: locale))" }
        return DataText.sourceLine(source: f.displayName, run: observed ? nil : f.issuedAt, fetchedAt: at, now: now, in: zone, locale: locale)
    }

    /// The Sources module's rows: one per distinct source, with the labels of the figures it supplies, in the order the facts come, under the source
    /// line (name, run, age) of the first of them (DESIGN 2.4 module 12). A sample run is one row, over everything it supplies.
    static func sourceRows(_ facts: [FreshnessFact]) -> [(fact: FreshnessFact, supplies: [String])] {
        var rows: [(fact: FreshnessFact, supplies: [String])] = []
        for f in facts {
            if let i = rows.firstIndex(where: { $0.fact.displayName == f.displayName }) { rows[i].supplies.append(f.label) } else { rows.append((f, [f.label])) }
        }
        return rows
    }

    /// The Now module's line: "Canyonlands Field (KCNY) · 24 mi · 18 min ago"; a military airfield adds the engine's own origin label.
    static func stationLine(_ o: StationObservation, now: Date, zone: TimeZone, locale: Locale) -> String {
        let name = o.stationName ?? ""
        let id = o.stationID.flatMap { name.contains($0) || name.contains("(") ? nil : "(\($0))" }
        var parts = [[o.stationName, id].compactMap { $0 }.joined(separator: " ")]
        if o.isMilitary { parts.append(o.originLabel) }
        if let km = o.distanceKm { parts.append(TimeText.distance(kilometers: km, locale: locale)) }
        parts.append(DataText.sourceAge(of: o.observedAt, now: now, in: zone, locale: locale))
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What the skyline does to a window, for Worth knowing: "The ridge delays direct light until 7:32 AM" (the effective start) or
    /// "The ridge ends direct light at 4:45 PM" (the effective end).
    static func horizonLine(_ s: HorizonInfo.Shortened, zone: TimeZone, locale: Locale) -> String {
        if isMorning(s.kind) {
            return String(localized: "The ridge delays direct light until \(TimeText.time(s.effective.start, in: zone, locale: locale))", locale: locale)
        }
        return String(localized: "The ridge ends direct light at \(TimeText.time(s.effective.end, in: zone, locale: locale))", locale: locale)
    }

    // MARK: Drive and facts

    /// A drive in full (6.1): routed "38 min · 28 mi · Typical traffic"; a guess "about 38 min · straight-line estimate". Nil: no drive.
    static func driveInFull(_ d: DriveTime?, locale: Locale) -> String? {
        guard let d else { return nil }
        let seconds = d.seconds ?? TimeInterval(d.minutes * 60)
        if d.isRoadRoute {
            let duration = TimeText.shortDuration(max(seconds, 60), locale: locale)
            let basis: String
            switch d.basis {
            case .liveTraffic: basis = StatusWord.withTraffic.text(locale: locale)
            case .typicalTraffic, .drive, .straightLine: basis = StatusWord.typicalTraffic.text(locale: locale)
            }
            if let meters = d.meters { return "\(duration) · \(TimeText.roadDistance(meters: meters, locale: locale)) · \(basis)" }
            return "\(duration) · \(basis)"
        }
        return String(localized: "\(TimeText.estimate(max(seconds, 60), locale: locale)) · straight-line estimate", locale: locale)
    }

    /// The header's facts line (DESIGN 2.4 module 1): "Desert · about 38 min drive · Saved" from the library, "Arch · about 38 min drive · Single source"
    /// from a result (the kind and the verification are the result's). A place you made says so; a saved place says Saved only when no search
    /// verified it.
    static func factsLine(_ card: PlaceCard, result: FindRow?, locale: Locale) -> String {
        let kind = result?.kindsText ?? LightText.name(card.place.category)
        let word: String?
        if card.isOwn {
            word = card.verificationLabel
        } else if card.isSaved && result == nil {
            word = StatusWord.saved.text(locale: locale)
        } else {
            switch card.verification {
            case .confirmed?: word = StatusWord.confirmed(sources: max(2, card.sourceNames.count)).text(locale: locale)
            case .singleSource?: word = StatusWord.singleSource.text(locale: locale)
            case .userPlaced?: word = String(localized: "Placed by you", locale: locale)
            case nil: word = nil
            }
        }
        return [kind, driveInFacts(card.drive, locale: locale), word].compactMap { $0 }.joined(separator: " · ")
    }

    /// The drive part of the header's facts line: "38 min drive · 28 mi" when routed, "about 38 min drive" otherwise (6.1).
    static func driveInFacts(_ d: DriveTime?, locale: Locale) -> String? {
        guard let d else { return nil }
        let seconds = max(d.seconds ?? TimeInterval(d.minutes * 60), 60)
        let drive = RowText.driveFigure(seconds: seconds, isEstimate: !d.isRoadRoute, locale: locale)
        if d.isRoadRoute, let meters = d.meters { return "\(drive) · \(TimeText.roadDistance(meters: meters, locale: locale))" }
        return drive
    }

    /// Elevation in the region's unit: "1,860 m" or "6,102 ft".
    static func elevation(_ meters: Double, locale: Locale) -> String {
        if locale.usesMiles {
            let feet = Measurement(value: meters, unit: UnitLength.meters).converted(to: .feet).value
            return String(localized: "\(Int(feet.rounded()).formatted(.number.locale(locale))) ft", locale: locale)
        }
        return String(localized: "\(Int(meters.rounded()).formatted(.number.locale(locale))) m", locale: locale)
    }
}

extension String {
    /// A day word that stands alone, not in a sentence ("Tomorrow" at a trip's trailing edge, under a chip or at the end of a card's first line): on the Mac it starts with a capital, where
    /// it is drawn. The phone and the iPad draw the word as it is.
    var asStandaloneValue: String {
        #if os(macOS)
        capitalizedFirst
        #else
        self
        #endif
    }
}
