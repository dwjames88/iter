import Foundation
import IterModel
import IterSources
import IterStore
import IterDiscovery

// Rows, filters, ordering and map content for Find. Everything here is a pure rebuild of values from `raw`, the
// preferences, the location and the drive times that have arrived; no network and no refetch.

extension FindModel {
    /// Popular, Unique or Mixed. Changing it re-orders the places already found; nothing is fetched again.
    public var ordering: DiscoveryOrdering {
        get { preferences.ordering }
        set {
            guard newValue != preferences.ordering else { return }
            preferences.ordering = newValue
            rebuildRows()
        }
    }

    // MARK: Filters

    public func toggleKind(_ kind: FeatureKind) {
        if selectedKinds.contains(kind) { selectedKinds.remove(kind) } else { selectedKinds.insert(kind) }
        rebuildRows()
    }

    public func clearKindFilters() {
        guard !selectedKinds.isEmpty else { return }
        selectedKinds = []
        rebuildRows()
    }

    // MARK: Rows

    /// The places in the order for the current preference: strict matches first, then the ordering's score, then name.
    func orderedPlaces() -> [DiscoveredPlace] {
        let ordering = preferences.ordering
        return raw.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if x.rank.matchTier != y.rank.matchTier { return x.rank.matchTier < y.rank.matchTier }
            let sx = x.rank.score(for: ordering), sy = y.rank.score(for: ordering)
            if abs(sx - sy) > 1e-9 { return sx > sy }
            return a.offset < b.offset
        }.map(\.element)
    }

    func rebuildRows() {
        let ordered = displayedPlaces()
        var counts: [FeatureKind: Int] = [:]
        for p in ordered { for k in Set(p.featureKinds) { counts[k, default: 0] += 1 } }
        let filters = FeatureKind.allCases.compactMap { k in counts[k].map { KindFilter(kind: k, count: $0, isOn: selectedKinds.contains(k)) } }
        if filters != kindFilters { kindFilters = filters }
        let shown = selectedKinds.isEmpty ? ordered : ordered.filter { !selectedKinds.isDisjoint(with: $0.featureKinds) }
        let next = shown.map(makeRow)
        if next != rows { rows = next }
        rebuildMapContent()
        refreshScoreRequests()
        // The first rows of a search start the wait for the order; one cycle runs at a time.
        if sort != nil, sortPhase == .ordering, hasRowsToOrder, settleTask == nil { beginSettleCycle() }
        refreshOrderStale()
    }

    /// Rebuilds one row (a drive time arrived, a place was saved) without touching the others.
    func refreshRow(_ id: String) {
        guard let i = rows.firstIndex(where: { $0.id == id }), let d = raw.first(where: { $0.id == id }) else { return }
        let row = makeRow(d)
        if row != rows[i] { rows[i] = row }
    }

    var sourceNames: [SourceID: String] {
        var out: [SourceID: String] = [:]
        for s in rawStatuses { out[s.source] = s.name }
        return out
    }

    func name(of source: SourceID, in names: [SourceID: String]) -> String {
        names[source] ?? SourceCatalogue.descriptor(source)?.name ?? source.rawValue
    }

    func makeRow(_ d: DiscoveredPlace) -> FindRow {
        let names = sourceNames
        let (km, basis) = distance(of: d)
        return FindRow(
            id: d.id, name: d.name, kindsText: d.featureKinds.map { $0.singularName.capitalized }.joined(separator: ", "),
            kinds: d.featureKinds, coordinate: d.coordinate.value, why: d.why?.text, whyIsModelWritten: d.why?.isModelWritten ?? false,
            verification: d.verification, verificationLabel: verificationLabel(d, names: names),
            sourceNames: d.sources.map { name(of: $0, in: names) }, photo: d.photos.first, photoCount: d.photoCount,
            distanceKm: km, distanceBasis: basis, drive: driveTime(id: d.id, km: km, basis: basis), lightSuit: lightSuit(of: d),
            isSaved: library.places.isSaved(placeForRow(d)), isFetchingDrive: fetchingDrive.contains(d.id), score: scoreValues[d.id],
            zone: rowZones[d.id])
    }

    func distance(of d: DiscoveredPlace) -> (Double?, DistanceBasis) {
        if let you = location.current { return (you.distance(to: d.coordinate.value) / 1000, .fromYou) }
        return (d.distanceKm, .fromAreaCentre)
    }

    /// The drive once the router answered: time, road distance and the traffic and estimate flags, all from the one `Route`. Before
    /// that, a straight-line estimate, labelled so, with no distance, and only from you.
    func driveTime(id: String, km: Double?, basis: DistanceBasis) -> DriveTime? {
        if let route = driveRoutes[id] { return DriveTime(route: route) }
        guard basis == .fromYou, let km else { return nil }
        // The same assumption `Leg.estimate` makes: 1.3 times the straight line at 70 km/h.
        return DriveTime(straightLineKm: km)
    }

    func lightSuit(of d: DiscoveredPlace) -> LightSuit {
        if let v = d.rank.lightSuit.value { return LightSuit(facingKnown: true, value: v, note: d.rank.lightSuit.note) }
        return LightSuit(facingKnown: false, value: nil, note: d.rank.lightSuit.note)
    }

    func verificationLabel(_ d: DiscoveredPlace, names: [SourceID: String]) -> String {
        switch d.verification {
        case .confirmed: "Confirmed by \(max(2, d.sources.count)) sources"
        case .singleSource: "One source: " + (d.sources.first.map { name(of: $0, in: names) } ?? "unknown")
        case .userPlaced: "Placed by you"
        }
    }

    // MARK: Map content

    /// Re-reads the library's saved and own places for the map.
    public func refreshLibraryPins() {
        rebuildMapContent()
    }

    func rebuildMapContent() {
        var singles: [FindPin] = []
        // Library places: yours never cluster; saved ones are few enough to stay single.
        for p in library.places.savedValues() {
            singles.append(FindPin(id: "place:\(p.id.uuidString)", coordinate: p.coordinate, title: p.name, kind: p.origin == .user ? .own : .saved))
        }
        for m in matches { singles.append(FindPin(id: m.id, coordinate: m.coordinate, title: m.name, kind: .match)) }
        let resultPins = rows.enumerated().map { FindPin(id: $0.element.id, coordinate: $0.element.coordinate, title: $0.element.name, kind: .result(rank: $0.offset + 1), score: $0.element.score) }
        let grouped = FindPinClusterer.cluster(resultPins.map { ($0.id, $0.coordinate) }, region: region, viewportWidth: viewportWidth)
        let single = Set(grouped.singles)
        singles += resultPins.filter { single.contains($0.id) }
        let next = FindMapContent(pins: singles, clusters: grouped.clusters, outline: area?.outline ?? [], areaRegion: area?.region)
        if next != mapContent { mapContent = next }
    }
}

// MARK: Is this result already yours?

extension FindModel {
    /// How near a found place must be to a saved one of the same name to be the same place: the radius the discovery pipeline merges
    /// same-named candidates within (`DiscoveryMerger.sameNameRadiusMeters`, 1,500 m). That symbol and the name rule beside it
    /// (`DiscoveryNames.key`) are internal to IterDiscovery, so the rule is restated here: the same folded name AND within this
    /// distance, never either alone (the merger's separate "any name within 60 m" arm is left out on purpose).
    static let samePlaceRadiusMeters = 1_500.0

    /// A name as the pipeline compares it: no bracketed note, no case, accents or punctuation, apostrophes dropped, single spaces
    /// (`DiscoveryNames.tokens`). Unlike the pipeline it does not equate a kind marker ("Mt." and "Mount"), so it can miss a match and
    /// never invents one.
    static func comparableName(_ name: String) -> String {
        var text = name
        while let open = text.firstIndex(of: "("), let close = text[open...].firstIndex(of: ")") { text.removeSubrange(open...close) }
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        var words: [String] = []
        var current = ""
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) { current.unicodeScalars.append(scalar) }
            else if scalar == "'" || scalar == "\u{2019}" { continue }
            else if !current.isEmpty { words.append(current); current = "" }
        }
        if !current.isEmpty { words.append(current) }
        return words.joined(separator: " ")
    }

    /// The saved (or own) place with this name within `samePlaceRadiusMeters` of `coordinate`; the nearest when several qualify.
    func savedPlace(matching name: String, at coordinate: Coordinate) -> Place? {
        let wanted = Self.comparableName(name)
        guard !wanted.isEmpty else { return nil }
        var best: (place: Place, metres: Double)?
        for place in savedPlacesForSuggestions() where Self.comparableName(place.name) == wanted {
            let metres = place.coordinate.distance(to: coordinate)
            guard metres <= Self.samePlaceRadiusMeters, best == nil || metres < best!.metres else { continue }
            best = (place, metres)
        }
        return best?.place
    }
}

// MARK: Suggestions (E4)

extension FindModel {
    /// The saved places (yours too), read again only when the library changed, so a keystroke does no fetch.
    func savedPlacesForSuggestions() -> [Place] {
        if let index = libraryIndex, index.revision == library.revision { return index.places }
        let places = library.places.savedValues()
        libraryIndex = (library.revision, places)
        return places
    }

    /// Rebuilds the Saved rows from the typed text, in the same call as the keystroke. Scores already held are kept on the rows that
    /// stay; the rest are asked for.
    func rebuildLocalMatches() {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else {
            if !localMatches.isEmpty { localMatches = [] }
            if !tripMatches.isEmpty { tripMatches = [] }
            return
        }
        var hits: [(match: PlaceMatch, rank: Int)] = []
        let here = location.current
        for place in savedPlacesForSuggestions() {
            guard let found = SuggestionMatcher.match(typed, title: place.name, subtitle: place.locality) else { continue }
            let id = "place:\(place.id.uuidString)"
            hits.append((PlaceMatch(id: id, name: place.name, subtitle: place.locality.isEmpty ? "Saved place" : place.locality,
                                    coordinate: place.coordinate, origin: .saved, place: place, nameHighlights: found.title,
                                    subtitleHighlights: found.subtitle, score: scoreValues[id]), found.rank))
        }
        // Better match first, then pinned (as on Home), then nearer to you, then by name.
        hits.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.match.place.isPinned != b.match.place.isPinned { return a.match.place.isPinned }
            if let here {
                let (da, db) = (a.match.coordinate.distance(to: here), b.match.coordinate.distance(to: here))
                if da != db { return da < db }
            }
            switch a.match.name.localizedStandardCompare(b.match.name) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            case .orderedSame: return a.match.id < b.match.id
            }
        }
        let places = hits.prefix(Self.maxLocalMatches).map(\.match)
        if places != localMatches { localMatches = places }

        var trips: [TripMatch] = []
        for trip in library.trips.all() {
            guard let found = SuggestionMatcher.match(typed, title: trip.name, subtitle: "") else { continue }
            trips.append(TripMatch(id: trip.id, name: trip.name, startDay: trip.startDay, dayCount: trip.dayCount,
                                   stopCount: trip.orderedStops.count, nameHighlights: found.title))
        }
        trips.sort { ($0.startDay, $0.name, $0.id.uuidString) < ($1.startDay, $1.name, $1.id.uuidString) }
        let tripRows = Array(trips.prefix(Self.maxLocalMatches))
        if tripRows != tripMatches { tripMatches = tripRows }
        refreshScoreRequests()
    }

    /// One Saved row's score changed.
    func refreshLocalMatch(_ id: String) {
        guard let i = localMatches.firstIndex(where: { $0.id == id }) else { return }
        let score = scoreValues[id]
        if localMatches[i].score != score { localMatches[i].score = score }
    }

    func refreshLocalMatchScores() {
        for i in localMatches.indices {
            let score = scoreValues[localMatches[i].id]
            if localMatches[i].score != score { localMatches[i].score = score }
        }
    }

    /// The completer's rows without any that repeat a Saved place (same name, and a subtitle that agrees or is missing), and none at
    /// all while it is unavailable. A `.query` completion is never a duplicate. Order is the completer's.
    func rebuildCompletions() {
        let kept: [SearchCompletion]
        if completionNotice != nil || suggestions.lookup == nil {
            kept = []
        } else {
            let saved = savedPlacesForSuggestions()
            kept = rawCompletions.filter { completion in
                guard completion.kind == .place else { return true }
                return !saved.contains { SuggestionMatcher.isSame(completion: completion, place: $0) }
            }
        }
        if kept != completions { completions = kept }
    }

    // MARK: The completer's two streams

    func startCompletionStreams() {
        guard let completer else { return }
        let results = completer.results
        let availability = completer.availability
        completionTasks = [
            Task { [weak self] in
                for await list in results {
                    guard let self else { return }
                    self.receive(list)
                }
            },
            Task { [weak self] in
                for await state in availability {
                    guard let self else { return }
                    self.completerChanged(state)
                }
            },
        ]
    }

    private func receive(_ list: [SearchCompletion]) {
        completionListsReceived += 1
        // A list that lands after the field was cleared is for text that is gone.
        guard suggestions.lookup != nil else { return }
        rawCompletions = list
        rebuildCompletions()
    }

    private func completerChanged(_ state: CompletionAvailability) {
        let next: CompletionNotice? = switch state {
        case .available: nil
        case .unavailable(.offline): .offline
        case .unavailable(.failed), .unavailable(.throttled): .unavailable
        }
        if next != completionNotice { completionNotice = next }
        if next != nil { rawCompletions = [] }
        rebuildCompletions()
    }

    // MARK: Choosing a completion

    /// Tapping a completion row: a place resolves (one request) and opens its card with a pin on the map; a query runs as a search
    /// over the visible map and goes to Results. Returns at once; `open(_:)` is the same thing to await.
    public func select(_ completion: SearchCompletion) {
        Task { [weak self] in await self?.open(completion) }
    }

    /// `select(_:)`, awaitable. A newer choice, a clear or a cancel supersedes it. A completion with no completer behind it, or one
    /// the completer cannot resolve, leaves `notice` saying so and changes nothing else.
    public func open(_ completion: SearchCompletion) async {
        guard let completer else { return }
        completionOpenGeneration += 1
        let mine = completionOpenGeneration
        switch completion.kind {
        case .query:
            text = completion.title
            if region != nil {
                searchHere()
            } else {
                lookUp(completion.title)
            }
            pendingRecent = completion.title
        case .place:
            do {
                let places = try await completer.resolve(completion)
                guard mine == completionOpenGeneration, let first = places.first else {
                    if mine == completionOpenGeneration { notice = "That place could not be found." }
                    return
                }
                cancel()
                resetResults()
                notice = nil
                matches = places.map { place in
                    PlaceMatch(id: "place:\(place.id.uuidString)", name: place.name, subtitle: place.locality.isEmpty ? completion.subtitle : place.locality,
                               coordinate: place.coordinate, origin: .appleMaps, place: place)
                }
                phase = .finished
                rebuildMapContent()
                selectPlace(first)
                recents?.record(place: completion.title)
            } catch {
                if mine == completionOpenGeneration { notice = "Apple Maps could not open that place right now." }
            }
        }
    }

    // MARK: Score target and recents

    func scoreTargetChanged() {
        updateZoneInstant()
        resetScores()
        for i in localMatches.indices where localMatches[i].score != nil { localMatches[i].score = nil }
        rebuildRows()
        beginSettleCycle()
    }

    /// A typed search finished: it goes into Recents with the number of places it found.
    func recordPendingQuery(count: Int) {
        guard let query = pendingRecent else { return }
        pendingRecent = nil
        recents?.record(query: query, resultCount: count)
    }
}
