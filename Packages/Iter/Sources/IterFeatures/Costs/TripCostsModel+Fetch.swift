import Foundation
import IterCosts
import IterSources

/// The EIA weekly averages (DESIGN 6.6, R9-2). The model asks only while open and only for a grade EIA publishes; the provider decides
/// whether asking means a request (FuelPriceProviding: a week is fresh for 7 days, 6 h after a failure, 60 s offline), so the model
/// never polls and keeps no clock of its own.
extension TripCostsModel {
    /// The averages the resolver is given, and whether one is still to come. Off is off: none, and none awaited. Live, a grade not yet
    /// answered is awaited, open or closed (REVIEW-TC3A S7): its legs read "Finding the regional price…", never "–" with Add Price, until
    /// an answer comes, which only an open model asks for. Electricity has no series, so an electric vehicle awaits nothing.
    func regionalFigures(for vehicle: Vehicle?) -> (averages: [RegionalAverage], isFetching: Bool) {
        switch regional {
        case .off: return ([], false)
        case .seeded(let averages): return (averages, false)
        case .live:
            guard let vehicle, vehicle.kind != .electric, let effectiveGrade = FuelPriceGrade(rawValue: vehicle.fuelGrade.rawValue) else {
                return (fetched, false)
            }
            return (fetched, !answered.contains(effectiveGrade))
        }
    }

    /// Asks once per opening and effective grade: recomputes while the question is out start nothing, and a new grade replaces it.
    func fetchIfNeeded(for vehicle: Vehicle?) {
        guard isOpen, case .live(let provider) = regional, let vehicle, vehicle.kind != .electric, vehicle.fuelGrade != askedGrade,
              let grade = FuelPriceGrade(rawValue: vehicle.fuelGrade.rawValue) else { return }
        askedGrade = vehicle.fuelGrade
        fetchTask?.cancel()
        fetchTask = Task { [weak self] in
            let answer = await provider.prices(for: grade)
            guard !Task.isCancelled else { return }
            self?.received(answer, for: grade)
        }
    }

    func cancelFetch() {
        fetchTask?.cancel()
        fetchTask = nil
        askedGrade = nil
    }

    /// Keeps the answer for the grade asked and nothing else: a leg never takes another grade's figure (6.6). An empty answer leaves none
    /// for it, so its legs read "–" with Add Price, never an older or a made-up price; the resolver drops a figure past day 35.
    func received(_ answer: [FuelPrice], for grade: FuelPriceGrade) {
        fetchTask = nil
        answered.insert(grade)
        let figures = answer.compactMap { price -> RegionalAverage? in
            guard price.grade == grade, let area = EIAArea(rawValue: price.area.rawValue),
                  let fuel = Vehicle.FuelGrade(rawValue: price.grade.rawValue) else { return nil }
            return RegionalAverage(area: area, grade: fuel, priceMilli: price.priceMilli, week: price.week, published: price.published)
        }
        fetched = fetched.filter { $0.grade.rawValue != grade.rawValue } + figures
        recompute()
    }
}
