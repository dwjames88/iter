import Foundation

/// DESIGN 6.1: the numbers that are not times. Region units unless Settings overrides (`Locale.applying(_:)`).
public enum NumberText {
    /// A whole score 0 to 100, no unit, no percent sign. Absent: an en dash.
    public static func score(_ score: Int?, locale: Locale = .current) -> String {
        guard let score else { return "–" }
        return min(max(score, 0), 100).formatted(.number.locale(locale))
    }

    /// "58 Good": the score, then the band word, on cards.
    public static func scoreWithBand(_ score: Int, band: ScoreBand, locale: Locale = .current) -> String {
        let n = self.score(score, locale: locale)
        let word = band.word(locale: locale)
        return String(localized: "\(n) \(word)", bundle: .module, locale: locale, comment: "A score and its band word, e.g. 58 Good")
    }

    /// "5:53 AM" then the old value struck through: the new value first, the old one after it.
    public static func change(new: String, old: String) -> AttributedString {
        var out = AttributedString(new)
        var struck = AttributedString(old)
        struck.strikethroughStyle = .single
        out += AttributedString(" ")
        out += struck
        return out
    }

    /// "Sunset 74 (was 82)": a change in words, for where it matters.
    public static func changeInWords(label: String, new: String, old: String, locale: Locale = .current) -> String {
        String(localized: "\(label) \(new) (was \(old))", bundle: .module, locale: locale, comment: "A changed value in words, e.g. Sunset 74 (was 82)")
    }

    /// "119° ESE": whole degrees and a 16-point compass word.
    public static func bearing(_ degrees: Double, locale: Locale = .current) -> String {
        let whole = Int((degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360).rounded()) % 360
        let n = whole.formatted(.number.locale(locale))
        let word = compass(degrees, locale: locale)
        return String(localized: "\(n)° \(word)", bundle: .module, locale: locale, comment: "A bearing: degrees and a compass word, e.g. 119° ESE")
    }

    private static let points = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]

    /// "ESE": the 16-point compass word, written letter by letter in the language's own cardinal abbreviations.
    public static func compass(_ degrees: Double, locale: Locale = .current) -> String {
        let d = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let word = points[Int((d / 22.5).rounded()) % 16]
        return word.map { letter -> String in
            switch letter {
            case "N": String(localized: "N", bundle: .module, locale: locale, comment: "Compass letter: north")
            case "E": String(localized: "E", bundle: .module, locale: locale, comment: "Compass letter: east")
            case "S": String(localized: "S", bundle: .module, locale: locale, comment: "Compass letter: south")
            default: String(localized: "W", bundle: .module, locale: locale, comment: "Compass letter: west")
            }
        }.joined()
    }

    /// "44%": a whole number in the region's form. `fraction` is 0...1.
    public static func percent(_ fraction: Double, locale: Locale = .current) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// "32°F" or "0°C": a whole number in the region's unit. `celsius` is metric.
    public static func temperature(celsius: Double, locale: Locale = .current) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
    }

    /// "11 mph" or "5 m/s", then the compass word when a bearing is given ("11 mph WSW"). `metersPerSecond` is metric.
    public static func wind(metersPerSecond: Double, fromDegrees: Double? = nil, locale: Locale = .current) -> String {
        let speed = locale.usesMiles
            ? Measurement(value: metersPerSecond, unit: UnitSpeed.metersPerSecond).converted(to: .milesPerHour)
            : Measurement(value: metersPerSecond, unit: UnitSpeed.metersPerSecond)
        let text = speed.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
        guard let fromDegrees else { return text }
        let word = compass(fromDegrees, locale: locale)
        return String(localized: "\(text) \(word)", bundle: .module, locale: locale, comment: "Wind speed and direction, e.g. 11 mph WSW")
    }

    /// "38.3890, −109.8677": decimal degrees to four places, with a true minus sign.
    public static func coordinates(latitude: Double, longitude: Double, locale: Locale = .current) -> String {
        func f(_ v: Double) -> String {
            v.formatted(.number.precision(.fractionLength(4)).grouping(.never).locale(locale)).replacingOccurrences(of: "-", with: "\u{2212}")
        }
        return "\(f(latitude)), \(f(longitude))"
    }
}
