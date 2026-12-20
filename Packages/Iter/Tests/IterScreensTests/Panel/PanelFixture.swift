import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterGoActivity
import IterModel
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

    /// `empty` leaves the library with nothing in it (no seeded trip, no sample places).
    init(empty: Bool = false, goSample: GoSample? = nil) throws {
        let arguments = empty ? ["-IterInMemoryStore", "YES", "-IterLocation", "38.5733,-109.5498", "-IterNow", "2026-12-07T18:20:00-07:00"] : Self.args
            + (goSample.map { ["-IterGoSample", $0.rawValue] } ?? [])
        container = try AppContainer.live(options: LaunchOptions(arguments: arguments), bundleID: "com.dwjames.iter.render", environment: [:])
        let navigator = AppNavigator()
        models = PanelModels(container: container, navigator: navigator, find: container.makeFindModel(configuration: Self.fast), deviceZone: Self.denver)
    }

    var canyonCountry: TripRow? { models.library.trips.first { $0.name == "Canyon Country" } }
    var mesaArch: PlaceRow? { models.library.homePlaces.first { $0.name == "Mesa Arch" } }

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
            find.phase == .finished && find.rows.count == 2 && find.rows.allSatisfy { $0.drive != nil } && find.sortPhase == .sorted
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
