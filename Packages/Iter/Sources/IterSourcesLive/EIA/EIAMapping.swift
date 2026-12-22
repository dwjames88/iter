import Foundation
import IterSources

/// Pure parsing for EIA's weekly retail fuel prices: the gasoline and diesel RSS file (regular and diesel) and the keyless
/// `dnav` tables for midgrade and premium.
///
/// Every reader fails closed. A body over `maxBodyBytes`, not UTF-8, or cut short gives nothing. A figure whose line or row is
/// not exactly as expected is left out, and so is an area named twice. A price must read `d.ddd` or `dd.ddd` dollars a gallon
/// within 0.500...20.000; a week must be a real Monday no later than the fetch and no more than 35 whole UTC days before it,
/// through the end of day 35, the last day the resolver uses a figure (older could never be shown). Each figure takes its grade
/// from its own place in its own file, the RSS block's heading or the table row's series code, so one grade's price is never
/// read as another's. The publication date is the file's own (the RSS item's `pubDate`, the
/// table's "Release Date"); stated twice, not plainly, before the week's Monday or more than 10 days after it, it is nil and
/// the prices stand.
public enum EIAMapping {
    /// The largest body read. Today's files are 2.5 KB (RSS) and 32.5 KB (each table).
    public static let maxBodyBytes = 128 * 1024

    /// The RSS labels its lines with the areas' own names; cities are left out.
    static let rssAreas = Dictionary(uniqueKeysWithValues: FuelPriceArea.allCases.map { ($0.name, $0) })

    /// The area part of the tables' series codes, `EMM_<product>_PTE_<area>_DPG`; cities are left out.
    static let tableAreas: [String: FuelPriceArea] = [
        "NUS": .us, "R10": .padd1, "R1X": .padd1A, "R1Y": .padd1B, "R1Z": .padd1C, "R20": .padd2, "R30": .padd3,
        "R40": .padd4, "R50": .padd5, "R5XCA": .westCoastLessCalifornia, "SCA": .california, "SCO": .colorado,
        "SFL": .florida, "SMA": .massachusetts, "SMN": .minnesota, "SNY": .newYork, "SOH": .ohio, "STX": .texas,
        "SWA": .washington,
    ]

    private static let weekdays = ["Sun,", "Mon,", "Tue,", "Wed,", "Thu,", "Fri,", "Sat,"]
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// The figures in the file that serves `grade`: the RSS (both regular and diesel) or that grade's table.
    public static func prices(from data: Data, for grade: FuelPriceGrade, fetchedAt: Date) -> [FuelPrice] {
        guard data.count <= maxBodyBytes, let text = String(data: data, encoding: .utf8) else { return [] }
        switch grade {
        case .regular, .diesel: return rss(text, fetchedAt: fetchedAt)
        case .midgrade: return table(text, grade: .midgrade, product: "EPMM", fetchedAt: fetchedAt)
        case .premium: return table(text, grade: .premium, product: "EPMP", fetchedAt: fetchedAt)
        }
    }

    /// One item titled "Data For MM/DD/YY" whose text has `<br/>`-separated lines "3.098 ... Rocky Mountain" under the headings
    /// "Regular Gasoline Retail Price" and "On-Highway Diesel Fuel Retail Price". Any other heading ends the block it interrupts;
    /// a line whose figure is not a price ("NA ... Rocky Mountain") loses only that area.
    static func rss(_ text: String, fetchedAt: Date) -> [FuelPrice] {
        let titled = text.components(separatedBy: "<title>Data For ")
        guard titled.count == 2, text.contains("</rss>"), let week = monday(titled[1].prefix { $0 != "<" }),
              isRecent(week, fetchedAt: fetchedAt) else { return [] }
        let cdata = titled[1].components(separatedBy: "<![CDATA[")
        guard cdata.count == 2 else { return [] }
        let body = cdata[1].components(separatedBy: "]]>")
        guard body.count == 2 else { return [] }
        var grade: FuelPriceGrade?
        var found: [Found] = []
        for piece in body[0].components(separatedBy: "<br/>") {
            let words = piece.split(whereSeparator: \.isWhitespace)
            switch words.joined(separator: " ") {
            case "Regular Gasoline Retail Price": grade = .regular
            case "On-Highway Diesel Fuel Retail Price": grade = .diesel
            case "", "Summary Excerpt:", "(Dollars per Gallon)", "States": continue
            default:
                // A figure line has its dotted leader first (no figure: "NA" or blank) or second; any other line is a heading,
                // and one this reader does not know, "Cities" included, ends the block it interrupts.
                guard let dots = words.prefix(2).firstIndex(where: { $0.allSatisfy { $0 == "." } }) else {
                    grade = nil
                    continue
                }
                guard let g = grade, dots + 1 < words.count else { continue }
                found.append(Found(grade: g, name: words[(dots + 1)...].joined(separator: " "), milli: dots == 1 ? milli(words[0]) : nil))
            }
        }
        let stamped = text.components(separatedBy: "<pubDate>")
        let published = stamped.count == 2 ? pubDate(stamped[1].prefix { $0 != "<" }) : nil
        return figures(found, areas: rssAreas, week: week, published: published)
    }

    /// A weekly table: one `<th class="Series5">MM/DD/YY</th>` per week, oldest first, then one `<tr class="DataRow">` per
    /// area with a `DataB` cell for each older week, a `Current2` cell for the newest, and a history link naming its series
    /// (`EMM_EPMM_PTE_R40_DPG`: midgrade, PADD 4). Below it, `<td class="Update">Release Date: MM/DD/YYYY</td>`.
    static func table(_ text: String, grade: FuelPriceGrade, product: String, fetchedAt: Date) -> [FuelPrice] {
        let headers = text.components(separatedBy: "<th class=\"Series5\">").dropFirst().map { $0.prefix { $0 != "<" } }
        let weeks = headers.compactMap(monday)
        guard text.contains("</html>"), !weeks.isEmpty, weeks.count == headers.count,
              zip(weeks, weeks.dropFirst()).allSatisfy({ $1.timeIntervalSince($0) == 7 * 86_400 }),
              let newest = weeks.last, isRecent(newest, fetchedAt: fetchedAt) else { return [] }
        var found: [Found] = []
        for row in text.components(separatedBy: "<tr class=\"DataRow\">").dropFirst() {
            var cells: [(isNewest: Bool, value: Substring)] = []
            for cell in row.components(separatedBy: "<td").dropFirst() {
                let tag = cell.prefix { $0 != ">" }
                if tag.contains("class=\"DataHist\"") {
                    guard let series = cell.components(separatedBy: "&s=").dropFirst().first?.prefix(while: { $0 != "&" }) else { break }
                    let shaped = cells.count == weeks.count && cells.dropLast().allSatisfy { !$0.isNewest } && cells.last?.isNewest == true
                    found.append(Found(grade: grade, name: String(series), milli: shaped ? milli(cells[cells.count - 1].value) : nil))
                    break
                }
                if tag.contains("class=\"DataB\"") || tag.contains("class=\"Current2\"") {
                    cells.append((tag.contains("class=\"Current2\""), cell.dropFirst(tag.count + 1).prefix { $0 != "<" }))
                }
            }
        }
        let areas = Dictionary(uniqueKeysWithValues: tableAreas.map { ("EMM_\(product)_PTE_\($0.key)_DPG", $0.value) })
        let released = text.components(separatedBy: "<td class=\"Update\">Release Date: ")
        let published = released.count == 2 ? slashDate(released[1].prefix { $0 != "<" }, yearDigits: 4)?.date : nil
        return figures(found, areas: areas, week: newest, published: published)
    }

    /// "3.098" as 3098, when it is one or two digits, a point and three digits, within 0.500...20.000 dollars a gallon.
    static func milli(_ text: Substring) -> Int? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let dollars = number(parts[0], digits: 1...2), let thousandths = number(parts[1], digits: 3...3)
        else { return nil }
        let value = dollars * 1000 + thousandths
        return (500...20_000).contains(value) ? value : nil
    }

    /// "12/14/26" as midnight UTC of 2026-12-14, when it is exactly MM/DD/YY and that day is a Monday.
    static func monday(_ text: Substring) -> Date? {
        guard let day = slashDate(text, yearDigits: 2), day.weekday == 2 else { return nil }
        return day.date
    }

    /// "Tue, 15 Dec 2026 08:38:15 EST" as midnight UTC of 2026-12-15, the day as EIA wrote it, when the weekday agrees. The
    /// time and zone are not read: the day is what is shown.
    static func pubDate(_ text: Substring) -> Date? {
        let parts = text.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 6, let weekday = weekdays.firstIndex(of: String(parts[0])), let d = number(parts[1], digits: 1...2),
              let month = months.firstIndex(of: String(parts[2])), let year = number(parts[3], digits: 4...4),
              let day = calendarDay(year, month + 1, d), day.weekday == weekday + 1 else { return nil }
        return day.date
    }

    /// Not after the fetch and through the end of day 35 after it: the same whole-day rule `FuelPriceResolver` uses when it
    /// shows a figure.
    static func isRecent(_ week: Date, fetchedAt: Date) -> Bool {
        let age = fetchedAt.timeIntervalSince(week)
        return age >= 0 && age < 36 * 86_400
    }

    /// From the week's Monday to 10 days after it.
    static func isPlausible(published: Date, week: Date) -> Bool {
        let after = published.timeIntervalSince(week)
        return after >= 0 && after <= 10 * 86_400
    }

    // MARK: Helpers

    private struct Found {
        let grade: FuelPriceGrade
        /// The RSS label or the table's series code.
        let name: String
        let milli: Int?
    }

    /// A figure for each known name given exactly once for its grade with a good price; a name given twice gives none.
    private static func figures(_ found: [Found], areas: [String: FuelPriceArea], week: Date, published: Date?) -> [FuelPrice] {
        var count: [String: Int] = [:]
        for f in found { count["\(f.grade.rawValue) \(f.name)", default: 0] += 1 }
        let stated = published.flatMap { isPlausible(published: $0, week: week) ? $0 : nil }
        return found.compactMap { f in
            guard count["\(f.grade.rawValue) \(f.name)"] == 1, let area = areas[f.name], let milli = f.milli else { return nil }
            return FuelPrice(area: area, grade: f.grade, priceMilli: milli, week: week, published: stated)
        }
    }

    /// "MM/DD/YY", or with four year digits "MM/DD/YYYY", as midnight UTC of that day with its weekday.
    private static func slashDate(_ text: Substring, yearDigits: Int) -> (date: Date, weekday: Int)? {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, let month = number(parts[0], digits: 2...2), let d = number(parts[1], digits: 2...2),
              let year = number(parts[2], digits: yearDigits...yearDigits) else { return nil }
        return calendarDay(yearDigits == 2 ? 2000 + year : year, month, d)
    }

    /// Midnight UTC of that day with its weekday (1 is Sunday), when the day exists.
    private static func calendarDay(_ year: Int, _ month: Int, _ day: Int) -> (date: Date, weekday: Int)? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        guard back.year == year, back.month == month, back.day == day, let weekday = back.weekday else { return nil }
        return (date, weekday)
    }

    /// The value of `text` when it is only ASCII digits, as many as `digits` allows.
    private static func number(_ text: Substring, digits: ClosedRange<Int>) -> Int? {
        guard digits.contains(text.count), text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(text)
    }
}
