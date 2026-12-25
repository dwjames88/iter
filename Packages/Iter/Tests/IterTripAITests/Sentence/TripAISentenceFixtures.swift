import Foundation
@testable import IterTripAI
import IterModel

// Shared values for the sentence core's tests. No test reads the clock: every "today" is built here from fixed components.
enum SentenceFixture {
    static let denver = TimeZone(identifier: "America/Denver")!
    static let utc = TimeZone(identifier: "UTC")!
    static let enUS = Locale(identifier: "en_US")

    /// Local `hour` on the day in `zone`; weeks start on `firstWeekday` (1 Sunday, 2 Monday).
    static func context(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, zone: TimeZone = denver, firstWeekday: Int = 1) -> DateContext {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = enUS
        calendar.firstWeekday = firstWeekday
        let now = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
        return DateContext(now: now, timeZone: zone, calendar: calendar)
    }

    /// The tests' "now": 2027-05-01T12:00-06:00 (18:00 UTC), a Saturday.
    static let may1 = context(2027, 5, 1)

    static let camry = GarageName(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "2023 Toyota Camry LE/SE")
    static let tacoma = GarageName(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "2019 Toyota Tacoma")
    static let garage = [camry, tacoma]

    static func read(_ text: String, garage: [GarageName] = garage, at context: DateContext = may1) -> TripReading {
        BasicTripSentenceParser.parse(text, garage: garage, dates: context)
    }

    static func day(_ iso: String) -> LocalDay { LocalDay(iso: iso)! }

    static func leg(_ seconds: Double) -> Leg {
        let here = Coordinate(latitude: 47.5, longitude: -111.3)
        return Leg(from: here, to: here, seconds: seconds, meters: 0, isEstimate: false)
    }
}

extension TripReading {
    /// The words a read value came from, as he wrote them.
    func wordsOf<V>(_ read: Read<V>?) -> String? { read?.words.map { words($0) } }
}
