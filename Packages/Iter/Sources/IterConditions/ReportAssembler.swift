import Foundation
import IterModel
import IterSources
import IterSky
import IterAstro

/// Everything a job has collected so far. `nil` means "has not arrived"; `.none` means "arrived empty, with reasons".
struct JobParts: Sendable {
    /// Forecast candidates in preference order (forecast kind first, then smoke and aerosol).
    var candidates: [SourceDescriptor] = []
    var forecasts: [SourceID: DataState<HourlySeries>] = [:]
    /// Why a source gave nothing (or only an old cached value).
    var failures: [SourceID: [NoDataReason]] = [:]
    /// Sources whose near-term (first) step has resolved, and those whose last step has.
    var nearDone: Set<SourceID> = []
    var fullDone: Set<SourceID> = []
    /// The day is over: no forecast is fetched or scored.
    var pastDay = false

    var observations: DataState<[Sourced<WeatherObservation>]>?
    var stationReports: DataState<[Sourced<StationReport>]>?
    var alerts: DataState<[WeatherAlert]>?
    var aurora: DataState<AuroraOutlook>?
    var smokeAnalysis: DataState<SmokeAnalysis>?
    var horizon: DataState<HorizonProfile>?
    var bortle: Double?
    var seeing: Double?
    var bortleReasons: [NoDataReason]?
    var seeingReasons: [NoDataReason]?

    var pending: [PendingPart] = []
}

/// Turns a job's parts (and a pack entry, when offline) into a `SkyReport`. Pure: the caller supplies `now`.
struct ReportAssembler: Sendable {
    let registry: SourceRegistry
    let ephemeris: any Ephemeris
    let configuration: ConditionsConfiguration

    static let expectedFields: [HourlyField] = [.cloudTotal, .cloudLow, .cloudMid, .cloudHigh, .precipChance, .visibilityKm,
                                                .rhPercent, .windMs, .smokeUgm3]

    func assemble(place: Place, day: LocalDay, parts: JobParts, pack: PackEntry?, now: Date) -> SkyReport {
        let engine = LightEngine(ephemeris: ephemeris)
        let windows = engine.windows(for: place, on: day)
        let zone = place.timeZone
        let focus = TimeSpan(start: windows.map(\.span.start).min() ?? day.start(in: zone),
                             end: windows.map(\.span.end).max() ?? day.adding(days: 1).start(in: zone))

        // 1. The composite forecast.
        let inputs = parts.candidates.map { CompositeInput(descriptor: $0, state: parts.forecasts[$0.id] ?? .none([])) }
        let composite = CompositeForecast.build(inputs, focus: focus, smokeOnly: configuration.smokeOnlyOpticalDepth, now: now)
        var forecast: DataState<HourlySeries>
        var fieldProvenance: [FieldProvenance] = composite?.fieldProvenance ?? []
        var comparison: ForecastComparison?
        var opticalDepth = composite?.smokeOpticalDepth
        var ttl = Freshness.defaultTTL
        var usedPack = false

        var forecastReasons: [NoDataReason] = []
        if let composite {
            forecast = composite.state
            if let c = composite.comparison {
                comparison = ForecastComparison(source: c.descriptor.id, sourceName: c.descriptor.name, series: c.sourced.value,
                                                provenance: c.sourced.provenance,
                                                maxCloudDifference: composite.maxCloudDifference(against: c.sourced.value))
            }
            ttl = max(1800, composite.contributing.map { $0.cacheTTL.timeInterval }.min() ?? Freshness.defaultTTL)
        } else {
            if parts.pastDay {
                forecastReasons = []
            } else if parts.candidates.isEmpty {
                forecastReasons = registry.gaps(kind: .forecast, at: place.coordinate)
            } else {
                for d in parts.candidates { forecastReasons.append(contentsOf: parts.forecasts[d.id]?.reasons ?? []) }
                forecastReasons.append(contentsOf: parts.failures.values.flatMap { $0 })
                forecastReasons = Self.unique(forecastReasons)
            }
            forecast = .none(forecastReasons)
            let offline = forecastReasons.contains { if case .offline = $0 { true } else { false } }
            if offline, let pack, let packed = pack.report.forecast.value, let prov = pack.report.forecast.provenance {
                let age = Duration.interval(max(0, now.timeIntervalSince(prov.fetchedAt)))
                forecast = .stale(Sourced(value: packed, provenance: prov), age: age)
                fieldProvenance = pack.report.fieldProvenance
                comparison = pack.report.comparison
                opticalDepth = pack.report.smoke.opticalDepth
                ttl = pack.report.forecastTTL
                usedPack = true
            }
        }

        // 2. The other parts, with the pack standing in for anything offline.
        func part<T: Sendable>(_ own: DataState<T>?, _ packed: DataState<T>) -> DataState<T> {
            guard let own else { return .none([]) }
            if case .none(let reasons) = own, reasons.contains(where: { if case .offline = $0 { true } else { false } }),
               let v = packed.sourced {
                usedPack = true
                return .stale(v, age: .interval(max(0, now.timeIntervalSince(v.provenance.fetchedAt))))
            }
            return own
        }
        let observations = part(parts.observations, pack?.report.observations ?? .none([]))
        let stationReports = part(parts.stationReports, pack?.report.stationReports ?? .none([]))
        let alerts = part(parts.alerts, pack?.report.alerts ?? .none([]))
        let aurora = part(parts.aurora, pack?.report.aurora ?? .none([]))
        let smokeAnalysis = part(parts.smokeAnalysis, pack?.report.smoke.analysis ?? .none([]))
        var horizon = part(parts.horizon, pack?.report.horizon ?? .none([]))
        if horizon.value == nil, let own = place.horizon {
            horizon = .fresh(Sourced(value: own, provenance: Provenance(source: .terrariumTiles, fetchedAt: place.updatedAt,
                                                                          licence: LicenceTag(key: LicenceKey.terrainTiles, mayStore: true))))
        }

        // 3. Score every window of the day.
        var skyInputs: ForecastSkyInputs?
        if let hourly = forecast.value, let prov = forecast.provenance {
            skyInputs = ForecastSkyInputs(hourly: hourly, provenance: prov, ttl: ttl, horizon: horizon.value, aurora: aurora.value,
                                          bortle: parts.bortle, seeing: parts.seeing,
                                          spreadSeries: comparison.map { [$0.series] } ?? [])
        }
        let daylight = engine.dayLight(for: place, on: day, inputs: skyInputs, unavailable: forecast.reasons, now: now)

        // 4. Smoke.
        var nearSurface: Double?
        if let series = forecast.value {
            nearSurface = series.hours.filter { $0.time < focus.end && $0.time.addingTimeInterval(3600) > focus.start }.compactMap(\.smokeUgm3).max()
        }
        let smoke = SmokeReport(analysis: smokeAnalysis, nearSurfaceMaxUgm3: nearSurface,
                                nearSurfaceSource: forecast.value?.fieldSources[.smokeUgm3], opticalDepth: opticalDepth)

        // 5. Tier.
        let tier: ForecastTier
        if parts.pending.isEmpty {
            tier = .complete
        } else if parts.candidates.allSatisfy({ parts.nearDone.contains($0.id) }) {
            tier = .nearTerm
        } else {
            tier = .quick
        }

        var report = SkyReport(
            placeID: place.id, coordinate: place.coordinate, timeZoneIdentifier: place.timeZoneIdentifier, day: day, generatedAt: now,
            tier: tier, loading: parts.pending, forecast: forecast, fieldProvenance: fieldProvenance, comparison: comparison,
            forecastTTL: ttl, daylight: daylight, observations: observations, stationReports: stationReports, alerts: alerts,
            smoke: smoke, aurora: aurora, horizon: horizon, bortle: parts.bortle, seeing: parts.seeing, gaps: [],
            provenanceLines: [], attributionKeys: [], pack: usedPack ? pack.map { PackServing(tripID: $0.tripID, builtAt: $0.builtAt) } : nil,
            offlineNote: nil)
        report.gaps = gaps(for: report, parts: parts, forecastReasons: forecastReasons, place: place)
        report.provenanceLines = lines(for: report, now: now)
        report.attributionKeys = attributionKeys(for: report)
        report.offlineNote = offlineNote(for: report, parts: parts, zone: zone)
        return report
    }

    /// Re-scores a stored report with a later `now` (a pack served long after it was built). Parts are kept as they were.
    func rescored(_ stored: SkyReport, place: Place, now: Date, pack: PackServing?) -> SkyReport {
        var r = stored
        func age(_ p: Provenance?) -> Duration { .interval(max(0, now.timeIntervalSince(p?.fetchedAt ?? now))) }
        func stale<T: Sendable>(_ s: DataState<T>) -> DataState<T> { s.asStale(age: age(s.provenance)) }
        r.forecast = stale(r.forecast)
        r.observations = stale(r.observations)
        r.stationReports = stale(r.stationReports)
        r.alerts = stale(r.alerts)
        r.aurora = stale(r.aurora)
        r.horizon = stale(r.horizon)
        r.smoke.analysis = stale(r.smoke.analysis)
        r.generatedAt = now
        r.pack = pack
        r.tier = .complete
        r.loading = []
        let inputs: ForecastSkyInputs? = r.forecast.value == nil ? nil : r.forecastInputs
        r.daylight = LightEngine(ephemeris: ephemeris).dayLight(for: place, on: r.day, inputs: inputs, unavailable: r.forecast.reasons, now: now)
        r.provenanceLines = lines(for: r, now: now)
        r.offlineNote = r.forecast.provenance.map { "Forecast from \(Self.clock($0.fetchedAt, r.timeZone)), offline" }
        return r
    }

    // MARK: Gaps

    private func gaps(for r: SkyReport, parts: JobParts, forecastReasons: [NoDataReason], place: Place) -> [ConditionsGap] {
        var out: [ConditionsGap] = []
        let forecastPending = parts.pending.contains { if case .forecast = $0 { true } else { false } }
        if r.forecast.value == nil {
            if !forecastPending, !parts.pastDay, !forecastReasons.isEmpty { out.append(ConditionsGap(subject: .forecast, reasons: forecastReasons)) }
        } else if !forecastPending, let series = r.forecast.value {
            let failureReasons = Self.unique(parts.failures.values.flatMap { $0 })
            for f in Self.expectedFields where series.fieldSources[f] == nil {
                if f == .precipChance, series.fieldSources[.precipMm] != nil { continue }
                let kind: DataKind = f == .smokeUgm3 ? .smoke : .forecast
                var reasons = registry.gaps(kind: kind, at: place.coordinate)
                if reasons.contains(.notProvidedBySource) == false { reasons.append(contentsOf: failureReasons) }
                reasons = Self.unique(reasons)
                out.append(ConditionsGap(subject: .field(f), reasons: reasons.isEmpty ? [.notProvidedBySource] : reasons))
            }
        }
        if r.bortle == nil, let reasons = parts.bortleReasons { out.append(ConditionsGap(subject: .lightPollution, reasons: reasons)) }
        if r.seeing == nil, let reasons = parts.seeingReasons { out.append(ConditionsGap(subject: .seeing, reasons: reasons)) }
        func add<T: Sendable>(_ s: DataState<T>, _ subject: GapSubject) {
            if case .none(let reasons) = s, !reasons.isEmpty { out.append(ConditionsGap(subject: subject, reasons: reasons)) }
        }
        add(r.observations, .observations)
        add(r.alerts, .alerts)
        add(r.aurora, .aurora)
        add(r.smoke.analysis, .smokeAnalysis)
        add(r.horizon, .horizon)
        return out
    }

    // MARK: Provenance lines

    func sourceName(_ id: SourceID) -> String {
        registry.sources.first { $0.descriptor.id == id }?.descriptor.name ?? SourceCatalogue.descriptor(id)?.name ?? id.rawValue
    }

    private func describe(_ p: Provenance, grid: Bool) -> String {
        var text = sourceName(p.source)
        if let m = p.model, !m.isEmpty, !text.localizedCaseInsensitiveContains(m) { text += " (\(m))" }
        if let issued = p.issuedAt { text += ", run \(Self.runHour(issued))Z" }
        if grid, let d = p.distanceKm { text += String(format: ", %.1f km grid point", d) }
        text += Self.militaryNote(p.origin)
        return text
    }

    private func lines(for r: SkyReport, now: Date) -> [ProvenanceLine] {
        var out: [ProvenanceLine] = []
        func age(_ p: Provenance) -> TimeInterval? {
            guard r.forecast.isStale else { return nil }
            return max(0, now.timeIntervalSince(p.fetchedAt))
        }
        for group in SourceFact.figureGroups where group.inTextLines {
            let (label, fields) = (group.label, group.fields)
            let provs = fields.compactMap { f in r.fieldProvenance.first { $0.field == f } }
            guard let first = provs.first else { continue }
            if label == "Cloud cover", let layers = r.fieldProvenance.first(where: { [.cloudLow, .cloudMid, .cloudHigh].contains($0.field) }),
               layers.provenance.source == first.provenance.source {
                continue
            }
            var text = describe(first.provenance, grid: true)
            let others = Self.unique(provs.map(\.provenance.source)).filter { $0 != first.provenance.source }
            if !others.isEmpty { text += " and " + others.map(sourceName).joined(separator: " and ") }
            let later = Self.unique(provs.flatMap(\.contributors)).filter { $0 != first.provenance.source && !others.contains($0) }
            if !later.isEmpty { text += ", then " + later.map(sourceName).joined(separator: " and ") + " for later hours" }
            out.append(ProvenanceLine(label: label, text: text, staleAge: age(first.provenance)))
        }
        if let od = r.smoke.opticalDepth {
            out.append(ProvenanceLine(label: "Smoke optical depth", text: describe(od.provenance, grid: true)))
        }
        if let c = r.comparison { out.append(ProvenanceLine(label: "Compared with", text: c.sourceName)) }
        if let o = r.observations.value?.first {
            var text = sourceName(o.provenance.source)
            if let n = o.value.stationName { text += ", \(n)" }
            if let d = o.provenance.distanceKm { text += String(format: ", %.0f km", d) }
            let minutes = Int(max(0, now.timeIntervalSince(o.value.time)) / 60)
            text += ", \(minutes) min old" + Self.militaryNote(o.provenance.origin)
            out.append(ProvenanceLine(label: "Observed", text: text, staleAge: r.observations.isStale ? TimeInterval(minutes * 60) : nil))
        }
        if let p = r.alerts.provenance { out.append(ProvenanceLine(label: "Alerts", text: sourceName(p.source), staleAge: r.alerts.isStale ? max(0, now.timeIntervalSince(p.fetchedAt)) : nil)) }
        if let p = r.aurora.provenance { out.append(ProvenanceLine(label: "Aurora", text: sourceName(p.source), staleAge: r.aurora.isStale ? max(0, now.timeIntervalSince(p.fetchedAt)) : nil)) }
        if let p = r.smoke.analysis.provenance { out.append(ProvenanceLine(label: "Smoke analysis", text: sourceName(p.source))) }
        if let p = r.horizon.provenance { out.append(ProvenanceLine(label: "Horizon", text: sourceName(p.source))) }
        return out
    }

    private func attributionKeys(for r: SkyReport) -> [String] {
        var provs: [Provenance] = r.fieldProvenance.map(\.provenance)
        provs.append(contentsOf: [r.comparison?.provenance, r.smoke.opticalDepth?.provenance, r.alerts.provenance, r.aurora.provenance,
                                  r.smoke.analysis.provenance, r.horizon.provenance, r.forecast.provenance].compactMap { $0 })
        provs.append(contentsOf: (r.observations.value ?? []).map(\.provenance))
        provs.append(contentsOf: (r.stationReports.value ?? []).map(\.provenance))
        return Self.unique(provs.map(\.licence.key)).filter { $0 != LicenceKey.none }
    }

    private func offlineNote(for r: SkyReport, parts: JobParts, zone: TimeZone) -> String? {
        guard r.forecast.isStale, let prov = r.forecast.provenance else { return nil }
        let offline = r.pack != nil || parts.failures.values.joined().contains { if case .offline = $0 { true } else { false } }
        return offline ? "Forecast from \(Self.clock(prov.fetchedAt, zone)), offline" : nil
    }

    // MARK: Helpers

    /// ", military-origin (US Army) via NOAA Aviation Weather Center" for data a military organisation produced; nothing otherwise.
    static func militaryNote(_ origin: SourceOrigin?) -> String {
        guard let origin, origin.tier == .military else { return "" }
        return ", " + origin.label.prefix(1).lowercased() + origin.label.dropFirst()
    }

    static func unique<T: Hashable>(_ items: [T]) -> [T] {
        var seen = Set<T>()
        return items.filter { seen.insert($0).inserted }
    }

    static func runHour(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return String(format: "%02d", cal.component(.hour, from: date))
    }

    static func clock(_ date: Date, _ zone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

extension DataState {
    /// The sourced value, fresh or stale.
    var sourced: Sourced<Value>? {
        switch self {
        case .fresh(let s), .stale(let s, _): s
        case .none: nil
        }
    }
}

// MARK: - Where each figure came from, as values (E16)

/// A source by id and by the name the app shows for it.
public struct SourceRef: Hashable, Sendable {
    public var id: SourceID
    public var name: String

    public init(id: SourceID, name: String) {
        self.id = id
        self.name = name
    }
}

/// One figure of a `SkyReport` and where it came from, as values and not as a sentence: the source and its name, the model
/// run (or the observation time), when it was fetched, who produced it, and whether that producer is military. The text lines
/// in `SkyReport.provenanceLines` are written from the same provenance, so the two cannot disagree.
///
/// Nothing here depends on the clock: an age is `now - fetchedAt` (or `now - issuedAt` for an observation) and the caller
/// supplies `now`. A figure no source supplied has no fact at all.
public struct SourceFact: Hashable, Sendable {
    /// The figure. One fact per subject at most.
    public enum Subject: String, CaseIterable, Hashable, Sendable {
        /// The composite forecast as a whole: the source of total cloud, dated by its oldest contributor.
        case forecast
        case cloudLayers, cloudCover, precipitation, visibility, humidity, wind, smoke, aerosol
        case smokeOpticalDepth
        /// The second forecast the first is compared with.
        case comparison
        /// The nearest station's report (else the nearest observation).
        case observation
        case alerts, aurora, smokeAnalysis, horizon
    }

    /// What the age of a fact counts from.
    public enum AgeBasis: Hashable, Sendable {
        /// From the moment it was fetched (forecasts, alerts, aurora, smoke, terrain).
        case fetched
        /// From the moment it was observed (`issuedAt`).
        case observed
    }

    public var subject: Subject
    /// "Cloud layers", "Observed": the words the text lines use for it.
    public var label: String
    public var source: SourceRef
    /// The model ("HRRR") when the datum's provenance names one.
    public var model: String?
    /// Who produced it and who served it, exactly as the datum's provenance says. Never filled in from a name or from the
    /// source's descriptor (a civil station served by a military-capable feed is not military).
    public var origin: SourceOrigin?
    /// The model run, or the observation time.
    public var issuedAt: Date?
    public var fetchedAt: Date
    /// Grid point or station distance from the place.
    public var distanceKm: Double?
    /// The station's name and id for an observation.
    public var detail: String?
    /// Other sources that supplied another field of the same figure (the cloud-layer figure takes low, mid and high).
    public var alsoFrom: [SourceRef]
    /// Lesser sources that supplied only later hours of the figure.
    public var laterHoursFrom: [SourceRef]
    public var ageBasis: AgeBasis
    /// Older than this and the data is stale: the report's forecast time to live, or the 90 minutes after which an
    /// observation carries no weight. Nil when the engine sets no clock limit (it still says so through `isStaleInEngine`).
    public var staleAfter: TimeInterval?
    /// The engine served it from a cache past its time to live (`DataState.stale`).
    public var isStaleInEngine: Bool
    /// The engine's military flag for the datum: `origin.tier == .military`, or a station the adapter marked military when the
    /// datum carries no origin (data recorded before origins existed).
    public var isMilitary: Bool

    public init(subject: Subject, label: String, source: SourceRef, model: String? = nil, origin: SourceOrigin? = nil, issuedAt: Date? = nil,
                fetchedAt: Date, distanceKm: Double? = nil, detail: String? = nil, alsoFrom: [SourceRef] = [], laterHoursFrom: [SourceRef] = [],
                ageBasis: AgeBasis = .fetched, staleAfter: TimeInterval? = nil, isStaleInEngine: Bool = false, isMilitary: Bool? = nil) {
        self.subject = subject
        self.label = label
        self.source = source
        self.model = model
        self.origin = origin
        self.issuedAt = issuedAt
        self.fetchedAt = fetchedAt
        self.distanceKm = distanceKm
        self.detail = detail
        self.alsoFrom = alsoFrom
        self.laterHoursFrom = laterHoursFrom
        self.ageBasis = ageBasis
        self.staleAfter = staleAfter
        self.isStaleInEngine = isStaleInEngine
        self.isMilitary = isMilitary ?? (origin?.tier == .military)
    }

    /// The forecast figures: which hourly fields make each one, in the order a card lists them. `inTextLines` is whether the
    /// older text lines (`SkyReport.provenanceLines`) carry that figure.
    static let figureGroups: [(subject: Subject, label: String, fields: [HourlyField], inTextLines: Bool)] = [
        (.cloudLayers, "Cloud layers", [.cloudLow, .cloudMid, .cloudHigh], true),
        (.cloudCover, "Cloud cover", [.cloudTotal], true),
        (.precipitation, "Precipitation", [.precipChance, .precipMm], true),
        (.visibility, "Visibility", [.visibilityKm], true),
        (.humidity, "Humidity", [.rhPercent, .dewpointC], true),
        (.wind, "Wind", [.windMs, .gustMs], true),
        (.smoke, "Smoke", [.smokeUgm3], true),
        (.aerosol, "Aerosol", [.aod550], false),
    ]
}

extension SkyReport {
    /// Where every figure this report holds came from. `sourceName` turns a source id into the name to show (the registry's
    /// name where the caller has a registry). Only figures a source supplied appear.
    public func sourceFacts(sourceName: (SourceID) -> String) -> [SourceFact] {
        func ref(_ id: SourceID) -> SourceRef { SourceRef(id: id, name: sourceName(id)) }
        var out: [SourceFact] = []

        // The forecast as a whole, then each figure.
        if let p = forecast.provenance {
            out.append(SourceFact(subject: .forecast, label: "Forecast", source: ref(p.source), model: p.model, origin: p.origin, issuedAt: p.issuedAt,
                                  fetchedAt: p.fetchedAt, distanceKm: p.distanceKm, staleAfter: forecastTTL, isStaleInEngine: forecast.isStale))
        }
        for group in SourceFact.figureGroups {
            let provs = group.fields.compactMap { f in fieldProvenance.first { $0.field == f } }
            guard let first = provs.first else { continue }
            let head = first.provenance.source
            let others = ReportAssembler.unique(provs.map(\.provenance.source)).filter { $0 != head }
            let later = ReportAssembler.unique(provs.flatMap(\.contributors)).filter { $0 != head && !others.contains($0) }
            let p = first.provenance
            out.append(SourceFact(subject: group.subject, label: group.label, source: ref(head), model: p.model, origin: p.origin, issuedAt: p.issuedAt,
                                  fetchedAt: p.fetchedAt, distanceKm: p.distanceKm, alsoFrom: others.map(ref), laterHoursFrom: later.map(ref),
                                  staleAfter: forecastTTL, isStaleInEngine: forecast.isStale))
        }
        if let od = smoke.opticalDepth {
            let p = od.provenance
            out.append(SourceFact(subject: .smokeOpticalDepth, label: "Smoke optical depth", source: ref(p.source), model: p.model, origin: p.origin,
                                  issuedAt: p.issuedAt, fetchedAt: p.fetchedAt, distanceKm: p.distanceKm, staleAfter: forecastTTL, isStaleInEngine: forecast.isStale))
        }
        if let c = comparison {
            let p = c.provenance
            out.append(SourceFact(subject: .comparison, label: "Compared with", source: ref(c.source), model: p.model, origin: p.origin, issuedAt: p.issuedAt,
                                  fetchedAt: p.fetchedAt, distanceKm: p.distanceKm, staleAfter: forecastTTL, isStaleInEngine: forecast.isStale))
        }

        // The nearby observation: the nearest station report, else the first observation, as the card shows it.
        if let nearest = stationReports.value?.min(by: { $0.value.distanceKm < $1.value.distanceKm }) {
            let s = nearest.value, p = nearest.provenance
            let name = s.stationName.map { "\($0) (\(s.stationID))" } ?? s.stationID
            out.append(SourceFact(subject: .observation, label: "Observed", source: ref(p.source), model: p.model, origin: p.origin, issuedAt: s.observedAt,
                                  fetchedAt: p.fetchedAt, distanceKm: s.distanceKm, detail: name, ageBasis: .observed,
                                  staleAfter: LiveSkyIndex.observationLifetime, isStaleInEngine: stationReports.isStale,
                                  isMilitary: s.isMilitary || p.origin?.tier == .military))
        } else if let first = observations.value?.first {
            let o = first.value, p = first.provenance
            out.append(SourceFact(subject: .observation, label: "Observed", source: ref(p.source), model: p.model, origin: p.origin, issuedAt: o.time,
                                  fetchedAt: p.fetchedAt, distanceKm: p.distanceKm, detail: o.stationName, ageBasis: .observed,
                                  staleAfter: LiveSkyIndex.observationLifetime, isStaleInEngine: observations.isStale))
        }

        func add<T: Sendable>(_ subject: SourceFact.Subject, _ label: String, _ state: DataState<T>) {
            guard let p = state.provenance else { return }
            out.append(SourceFact(subject: subject, label: label, source: ref(p.source), model: p.model, origin: p.origin, issuedAt: p.issuedAt,
                                  fetchedAt: p.fetchedAt, distanceKm: p.distanceKm, isStaleInEngine: state.isStale))
        }
        add(.alerts, "Alerts", alerts)
        add(.aurora, "Aurora", aurora)
        add(.smokeAnalysis, "Smoke analysis", smoke.analysis)
        add(.horizon, "Horizon", horizon)
        return out
    }
}
