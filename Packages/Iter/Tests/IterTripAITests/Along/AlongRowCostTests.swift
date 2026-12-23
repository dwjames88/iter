import Testing
import IterModel
import IterPlan
@testable import IterTripAI

/// What a corridor search costs when every row is figured as its confirmation would be: one scheduler pass a row, from one shared
/// baseline. Measured, never asserted: the builder copies the printed line into its report.
@Suite struct AlongRowCost {
    /// The longest trip the app allows, 60 days of three stops each (invented: a snake of 180 places across 7.5° of latitude, drives
    /// of about 60 km, routed with straight road lines, 30 min at each), and 500 candidates along it, each up to 7.5 km off. Three runs
    /// of: the trip scheduled once, the rows placed, every row figured by its effect, and Least Detour's sort and cap.
    @Test(.timeLimit(.minutes(5))) func fiveHundredRowsAreFiguredAndSorted() throws {
        var stops: [Stop] = []
        for i in 0..<180 {
            let band = i / 12, step = i % 12
            let longitude = -116 + 0.8 * Double(band % 2 == 0 ? step : 11 - step)
            stops.append(waypoint("Stop \(i)", day: i / 3, c(40 + 0.5 * Double(band), longitude), dwell: 30))
        }
        let trip = Trip(name: "Sixty days", startDay: Montana.saturday, dayCount: 60, stops: stops)
        var legs: [LegKey: Leg] = [:]
        for (a, b) in zip(stops, stops.dropFirst()) {
            let meters = a.place.coordinate.distance(to: b.place.coordinate) * 1.2
            legs[LegKey(a.id, b.id)] = drive(a.place.coordinate, b.place.coordinate, seconds: meters / 25, meters: meters)
        }
        let days = DaySettings(start: Montana.eightAM)
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: [:], legs: legs, days: days)
        let line = RouteLine.make(layout: TripDayLayout.make(trip: trip, start: nil, schedule: schedule, lights: [:], suggestions: []))
        let candidates = (0..<500).map { i -> AlongCandidate in
            let leg = line.legs[(i * 7) % line.legs.count]
            let spot = offset(from: leg.from, to: leg.to, fraction: 0.05 + Double((i * 37) % 90) / 100, meters: Double((i * 131) % 7_500))
            let number = String(i)
            return candidate("Place " + String(repeating: "0", count: 3 - number.count) + number, spot, id: "p\(i)", kinds: [.food])
        }

        let clock = ContinuousClock()
        var milliseconds: [Double] = []
        var figured = 0, shown = 0
        for _ in 0..<3 {
            let elapsed = clock.measure {
                let baseline = InsertionBaseline(trip: trip, start: nil, windows: [:], legs: legs, days: days)
                let rows = AlongRow.rows(from: candidates, route: line, trip: trip, start: nil).rows.map { row in
                    row.figured(by: Insertion.effect(adding: row, chip: .food, place: place(row.candidate.name, row.candidate.coordinate),
                                                     dwellMinutes: 45, tripVehicleKind: .gas, from: baseline))
                }
                figured = rows.count
                shown = AlongRanker.rank(rows, order: .leastDetour, cap: 20, maxDetourMinutes: nil).rows.count
            }
            milliseconds.append(Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15)
        }
        print("AlongRowCost: \(figured) rows figured and sorted (\(shown) shown) on a 60-day trip of 180 stops, three runs: "
              + milliseconds.map { "\(Int($0.rounded())) ms" }.joined(separator: ", "))
        #expect(figured == 500 && shown == 20)   // that the work was done; its time is reported, not judged
    }
}
