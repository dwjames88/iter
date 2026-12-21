import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterConditions
import IterGoActivity
import IterModel
import IterSources
@testable import IterScreens

/// The sample the panel screens are drawn from: sample mode at the fixed clock of docs/redesign/wireframes/SAMPLE-DATA.md (Mon 7 Dec 2026,
/// 6:20 PM in Moab, `2026-12-07T18:20:00-07:00`) with the device in Moab (38.5733, −109.5498), an in-memory store and the seeded trip.
/// Every screen is bound to a `PanelModels` made here, and nothing reads the wall clock.
@MainActor
struct PanelFixture {
    static let denver = TimeZone(identifier: "America/Denver")!
    nonisolated static let clock = Date(timeIntervalSince1970: 1_796_692_800)
    static let args = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                       "-IterNow", "2026-12-07T18:20:00-07:00"]
    static let fast = FindConfiguration(slowAfter: .seconds(6), tick: .seconds(3600), driveTimeCount: 10, driveTimeConcurrency: 2, lookupTimeout: .seconds(2))

    let container: AppContainer
    let models: PanelModels
    var navigator: AppNavigator { models.navigator }
    var find: FindModel { models.find }

    /// `empty` leaves the library with nothing in it (no seeded trip, no sample places). `scoresNeverAnswer` gives Home a score source that
    /// never answers, so its chips are really loading (DESIGN 2.1 States).
    init(empty: Bool = false, goSample: GoSample? = nil, scoresNeverAnswer: Bool = false) throws {
        let arguments = empty ? ["-IterInMemoryStore", "YES", "-IterLocation", "38.5733,-109.5498", "-IterNow", "2026-12-07T18:20:00-07:00"] : Self.args
            + (goSample.map { ["-IterGoSample", $0.rawValue] } ?? [])
        container = try AppContainer.live(options: LaunchOptions(arguments: arguments), bundleID: "com.dwjames.iter.render", environment: [:])
        let library: LibraryModel? = scoresNeverAnswer
            ? LibraryModel(library: container.library, now: container.now, timeZone: Self.denver, scores: SilentScores(), routing: nil, location: nil) : nil
        models = PanelModels(container: container, navigator: AppNavigator(), find: container.makeFindModel(configuration: Self.fast), library: library, deviceZone: Self.denver)
    }

    /// Canyon Country's build model with a router that never answers: every leg's drive is being worked out (DESIGN 2.5 States).
    func stallDrives() -> BuildModel? {
        guard let trip = canyonCountry else { return nil }
        let model = BuildModel(tripID: trip.id, library: container.library, conditions: StoreConditions(container.conditions), packs: container.conditionsService,
                               routing: SilentRouting(), now: container.now, legStore: nil, isSampleData: true)
        model.selectDay(models.openingDay(of: model, now: models.now))
        models.builds[trip.id] = model
        return model
    }

    var canyonCountry: TripRow? { models.library.trips.first { $0.name == "Canyon Country" } }
    var mesaArch: PlaceRow? { models.library.homePlaces.first { $0.name == "Mesa Arch" } }

    /// The card's conditions with every report the sample feed holds read at the near-term tier: the state between the first answers and the
    /// full forecast, in which every score is provisional (`WeekCell.isProvisional`, `HeadlineScore.tier == .nearTerm`) and the numbers are
    /// still the sample's. Installed for `place`, and started.
    func installProvisionalConditions(for place: Place) -> ConditionsModel {
        let feed = NearTermFeed(base: StoreConditionsFeed(store: container.conditions, service: container.conditionsService))
        let model = ConditionsModel(place: place, feed: feed, now: { Self.clock })
        models.conditions[place.id] = model
        model.start()
        return model
    }

    /// The card's conditions with a live reading in them: 64 now against the forecast's 58 (the sample has no live score of its own). Installed for
    /// `place`, started, and its live load done.
    func installLiveConditions(for place: Place) async -> ConditionsModel {
        let feed = LiveReadingFeed(base: StoreConditionsFeed(store: container.conditions, service: container.conditionsService))
        let model = ConditionsModel(place: place, feed: feed, now: { Self.clock })
        models.conditions[place.id] = model
        model.start()
        await model.loadLive()
        return model
    }

    // MARK: Waiting for what a screen shows

    /// Polls the main actor until `condition` holds or `limit` passes. The limit is a bound, not a pace: another test can hold the main actor for
    /// many seconds. A condition that holds returns at once.
    static func wait(_ limit: Duration = .seconds(120), _ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    /// Every slot of `rows` holds the complete forecast (a quick one scores a few points differently; the sheet's numbers are complete).
    func scoresAreComplete(_ rows: [(id: UUID, day: LocalDay?)]) -> Bool {
        !rows.isEmpty && rows.allSatisfy { row in
            guard let day = row.day, case .ready(let report) = container.conditions.state(for: row.id, day: day) else { return false }
            return report.tier == .complete
        }
    }

    /// Home: the five rows on screen with their scores and drives.
    func settleHome() async -> Bool {
        let library = models.library
        library.setVisiblePlaces(Set(library.homePlaces.map(\.id)))
        return await Self.wait(.seconds(60)) {
            scoresAreComplete(library.homePlaces.map { ($0.id, $0.score?.day) }) && library.homePlaces.allSatisfy { $0.drive != nil }
        }
    }

    /// Results for "viewpoints near Canyonlands": two rows, sorted, scored and with their drives.
    func settleResults() async -> Bool {
        find.text = "viewpoints near Canyonlands"
        find.submit()
        return await Self.wait(.seconds(60)) {
            find.phase == .finished && find.rows.count == 2 && find.rows.allSatisfy { $0.drive != nil && $0.score?.isQuick == false } && find.sortPhase == .sorted
                && scoresAreComplete(find.rows.map { row in (find.scoreTargets[row.id]?.place.id ?? UUID(), row.score?.day) })
        }
    }

    /// The place card for Mesa Arch, opened from `from` (Home's saved place, or the result row), with its week and its sky in.
    func settlePlaceCard(fromResults: Bool) async -> Bool {
        if fromResults {
            guard await settleResults(), let row = find.rows.first(where: { $0.name == "Mesa Arch" }) else { return false }
            find.select(row.id)
        } else {
            guard let place = mesaArch else { return false }
            models.openPlace(place.id)
        }
        guard let card = find.card else { return false }
        let conditions = models.conditionsModel(for: card.place)
        conditions.beginViewing()
        models.follow(conditions)
        return await Self.wait(.seconds(60)) {
            conditions.status == .complete && conditions.headline != nil && !conditions.hours.isEmpty && find.cardScore?.value != nil
                && scoresAreComplete(conditions.outlookDays.map { (card.place.id, $0) })
        }
    }

    /// Canyon Country opened: its rows, its drives and its forecasts in.
    func settleTrip() async -> Bool {
        guard let trip = canyonCountry else { return false }
        let model = models.buildModel(for: trip.id)
        model.open()
        return await Self.wait(.seconds(60)) {
            !model.rows.isEmpty && !model.isLoadingDrives && model.conditionsProgress.isComplete
                && model.rows.allSatisfy { $0.drive.map { $0.state == .ready } ?? true }
        }
    }

    /// Thursday, Dec 10: day 3, the day wireframe 06 draws.
    func selectThursday() {
        guard let trip = canyonCountry else { return }
        models.buildModel(for: trip.id).selectDay(2)
    }
}

/// The sample feed with every ready report marked as the near-term tier, as it is until the full forecast arrives.
@MainActor
final class NearTermFeed: ConditionsFeed {
    let base: any ConditionsFeed
    init(base: any ConditionsFeed) { self.base = base }

    func state(for placeID: UUID, day: LocalDay) -> ConditionsLoadState {
        switch base.state(for: placeID, day: day) {
        case .ready(var report): report.tier = .nearTerm; return .ready(report)
        case .loading(var previous): previous?.tier = .nearTerm; return .loading(previous: previous)
        case .idle: return .idle
        }
    }
    func request(_ place: Place, day: LocalDay, priority: ConditionsPriority) { base.request(place, day: day, priority: priority) }
    func refresh(_ place: Place, day: LocalDay, priority: ConditionsPriority) { base.refresh(place, day: day, priority: priority) }
    func cancel(_ placeID: UUID, day: LocalDay) { base.cancel(placeID, day: day) }
    func live(for place: Place) async -> LiveConditions { await base.live(for: place) }
}

/// The sample feed with a live reading that has a score: 64 now, the forecast alone 58.
@MainActor
final class LiveReadingFeed: ConditionsFeed {
    let base: any ConditionsFeed
    init(base: any ConditionsFeed) { self.base = base }

    func state(for placeID: UUID, day: LocalDay) -> ConditionsLoadState { base.state(for: placeID, day: day) }
    func request(_ place: Place, day: LocalDay, priority: ConditionsPriority) { base.request(place, day: day, priority: priority) }
    func refresh(_ place: Place, day: LocalDay, priority: ConditionsPriority) { base.refresh(place, day: day, priority: priority) }
    func cancel(_ placeID: UUID, day: LocalDay) { base.cancel(placeID, day: day) }
    func live(for place: Place) async -> LiveConditions {
        var live = await base.live(for: place)
        live.reading.score = 64
        live.reading.forecastScore = 58
        return live
    }
}

/// A score source that never answers: every slot stays loading.
@MainActor
final class SilentScores: FindScoreSource {
    func state(for placeID: UUID, day: LocalDay) -> ConditionsLoadState { .loading(previous: nil) }
    func request(_ place: Place, day: LocalDay, priority: ConditionsPriority) {}
    func setVisible(_ placeIDs: Set<UUID>) {}
    func cancel(_ placeID: UUID, day: LocalDay) {}
}

/// A router that never answers: a drive stays "being worked out".
struct SilentRouting: RoutingProvider {
    var descriptor: SourceDescriptor { SampleRouting().descriptor }
    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route { try await Task.sleep(for: .seconds(3600)); throw CancellationError() }
    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA { try await Task.sleep(for: .seconds(3600)); throw CancellationError() }
}
