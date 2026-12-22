import Foundation
import Testing
import IterModel
import IterCosts

/// The words the cost models' inputs need (TC3-0): stamps, grades, units, a stay's price and dates, the budget warning, the Days pair, the
/// price field's range and its suggestion, the count of nights; and the economy's one decimal for kWh. In en_US on the Montana sample's
/// clock, so they read the same on any machine.
@Suite struct CostsTextInputTests {
    let en = Locale(identifier: "en_US")

    @Test func entered() {
        #expect(CostsText.entered(MontanaTrip.typedAt, now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en) == "entered Jun 11")
        // Dec 14, 2026, 5:00 AM MST, read on Jun 12, 2027: another year, so it carries its year (DESIGN 6.1).
        let december = Date(timeIntervalSince1970: 1_797_249_600)
        #expect(CostsText.entered(december, now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en) == "entered Dec 14, 2026")
    }

    @Test func gradesUnitsAndTheRange() {
        let names = [Vehicle.FuelGrade.regular, .midgrade, .premium, .diesel].map { CostsText.gradeName($0) }
        #expect(names == ["Regular", "Midgrade", "Premium", "Diesel"] as [String])
        #expect(CostsText.perUnit(.gallons) == "per gallon")
        #expect(CostsText.perUnit(.kilowattHours) == "per kWh")
        #expect(CostsText.priceRange(.gallons) == (500...20_000) as ClosedRange<Int>)
        #expect(CostsText.priceRange(.kilowattHours) == (10...2_000) as ClosedRange<Int>)
    }

    @Test func kWhPer100MilesAlwaysHasItsDecimal() {
        // DESIGN 6.1, Fuel: "kWh per 100 mi to one decimal". A whole figure keeps its ".0".
        #expect(CostsText.economy(25.0, unit: .kilowattHours, locale: en) == "25.0 kWh/100 mi")
        #expect(CostsText.economy(25, unit: .kilowattHours, locale: en) == "25.0 kWh/100 mi")
        #expect(CostsText.economy(25.5, unit: .kilowattHours, locale: en) == "25.5 kWh/100 mi")
        #expect(CostsText.economy(nil, unit: .kilowattHours, locale: en) == "–")
    }

    @Test func mpgDidNotMove() {
        #expect(CostsText.economy(32, unit: .gallons, locale: en) == "32 mpg")
        #expect(CostsText.economy(27.5, unit: .gallons, locale: en) == "27.5 mpg")
        #expect(CostsText.mpg(32, locale: en) == "32")
        #expect(CostsText.mpg(27.25, locale: en) == "27.25")
    }

    @Test func stayPrice() {
        #expect(CostsText.stayPrice(totalCents: 18_900, nights: 1, locale: en) == "$189.00 per night")
        #expect(CostsText.stayPrice(totalCents: 56_700, nights: 3, locale: en) == "$189.00 per night")
        // $500.00 does not divide by 3 in whole cents: the total with its nights, never a rounded $166.67 (A20).
        #expect(CostsText.stayPrice(totalCents: 50_000, nights: 3, locale: en) == "$500.00 for 3 nights")
        #expect(CostsText.stayPrice(totalCents: 18_900, nights: 0, locale: en) == CostsText.unknown)
    }

    @Test func overBudget() {
        // The Iter lead's words (R11-3, 02:55Z): one night names no nights; more than one always does.
        #expect(CostsText.overBudget(totalCents: 21_200, nights: 1, budgetCents: 20_000, locale: en) == "Over your $200.00 a night budget by $12.00")
        #expect(CostsText.overBudget(totalCents: 63_600, nights: 3, budgetCents: 20_000, locale: en)
                == "Over your $200.00 a night budget by $36.00 for 3 nights")
        // 50,000 − 3 × 16,600 = 200 cents over: the whole stay's amount, exact.
        #expect(CostsText.overBudget(totalCents: 50_000, nights: 3, budgetCents: 16_600, locale: en)
                == "Over your $166.00 a night budget by $2.00 for 3 nights")
        #expect(CostsText.overBudget(totalCents: 18_900, nights: 1, budgetCents: 20_000, locale: en) == nil)
        #expect(CostsText.overBudget(totalCents: 60_000, nights: 3, budgetCents: 20_000, locale: en) == nil)
        // No budget (0), no nights, or a budget times nights past Int: no line, never a wrong amount.
        #expect(CostsText.overBudget(totalCents: 18_900, nights: 1, budgetCents: 0, locale: en) == nil)
        #expect(CostsText.overBudget(totalCents: 18_900, nights: 0, budgetCents: 10_000, locale: en) == nil)
        #expect(CostsText.overBudget(totalCents: Int.max, nights: 30, budgetCents: Int.max / 2, locale: en) == nil)
    }

    @Test func dateAsDesignWritesIt() {
        // The EPA file's date, a calendar date read in UTC (DESIGN 2.14, Garage foot): the year only when it is not the current one.
        let fileDate = Date(timeIntervalSince1970: 1_795_132_800)
        let utc = TimeZone(identifier: "UTC")!
        #expect(CostsText.date(fileDate, now: MontanaTrip.now, timeZone: utc, locale: en) == "Fri, Nov 20, 2026")
        #expect(CostsText.date(fileDate, now: fileDate, timeZone: utc, locale: en) == "Fri, Nov 20")
    }

    @Test func stayDates() {
        let june12 = LocalDay(year: 2027, month: 6, day: 12)
        func dates(_ first: LocalDay, _ nights: Int) -> String {
            CostsText.stayDates(firstNight: first, nights: nights, now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en)
        }
        #expect(dates(june12, 1) == "Sat, Jun 12 → Sun, Jun 13 · 1 night")
        #expect(dates(june12, 3) == "Sat, Jun 12 → Tue, Jun 15 · 3 nights")
        // A stay into the next year: the morning after carries its year, the first night does not (DESIGN 6.1, Date).
        #expect(dates(LocalDay(year: 2027, month: 12, day: 31), 1) == "Fri, Dec 31 → Sat, Jan 1, 2028 · 1 night")
    }

    @Test func nightCounts() {
        #expect([1, 2, 3].map { CostsText.nights($0) } == ["1 night", "2 nights", "3 nights"] as [String])
        #expect(CostsText.lodgingCaption(nights: 1, unpriced: 0) == "1 night")
        #expect(CostsText.lodgingCaption(nights: 2, unpriced: 2) == "2 nights · 2 unpriced")
        #expect(CostsText.nightsInTrip(2, of: 3) == "2 of 3 nights in this trip")
    }

    @Test func daysValue() {
        #expect(CostsText.daysValue(days: 2, nights: 1) == "2 · 1 night")
        #expect(CostsText.daysValue(days: 4, nights: 3) == "4 · 3 nights")
    }

    @Test func priceRangeMessage() {
        #expect(CostsText.priceRangeMessage(.gallons, locale: en) == "Enter a price from $0.500 to $20.000")
        #expect(CostsText.priceRangeMessage(.kilowattHours, locale: en) == "Enter a price from $0.010 to $2.000")
    }

    @Test func lastUsed() {
        #expect(CostsText.lastUsed(milli: 3098, locale: en) == "Use $3.098 (last used)")
        #expect(CostsText.lastUsed(milli: nil, locale: en) == nil)
    }
}
