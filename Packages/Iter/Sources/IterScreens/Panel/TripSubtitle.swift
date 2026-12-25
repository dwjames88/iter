import Foundation
import IterCosts
import IterFeatures
import IterModel
import IterUI

/// The line under the Mac window's title while a trip is open (DESIGN 2.10, REVIEW-12 section C): "Jun 12–13 · 2 days · 501.0 mi". The window's title is the trip's name, shown once in the
/// chrome; this carries what the trip's header used to say about it. The distance is left out until the drives are in, rather than a wrong one stated.
public enum TripSubtitle {
    public static func text(_ header: BuildHeader, isLoadingDrives: Bool, today: LocalDay, locale: Locale) -> String {
        let dates = TimeText.dateRange(from: header.startDay, to: header.endDay, today: today, locale: locale)
        let days = InflectedCount.days(header.dayCount, locale: locale)
        guard !isLoadingDrives, let tenths = header.distanceTenths else { return "\(dates) · \(days)" }
        return "\(dates) · \(days) · \(CostsText.distance(miles: tenths, kilometers: tenths, unit: header.distanceUnit, locale: locale))"
    }
}
