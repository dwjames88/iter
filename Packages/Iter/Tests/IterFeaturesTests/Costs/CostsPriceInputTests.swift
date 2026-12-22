import Foundation
import Testing
import IterCosts
@testable import IterFeatures

/// Typed prices, sums of money and the Custom economy (DESIGN 4.6, 2.4 2b, 2.12, 2.13): what the fields take, and the sentence they show
/// when they do not. One parser under all three: the figure stored is the figure shown.
@Suite struct CostsPriceInputTests {
    let en = Locale(identifier: "en_US")
    let de = Locale(identifier: "de_DE")
    let gasRange = "Enter a price from $0.500 to $20.000"

    @Test func acceptsThePlainDollarAndCommaForms() {
        #expect(PriceInput.parse("3.199", unit: .gallons, locale: en) == .success(3199))
        #expect(PriceInput.parse("$3.199", unit: .gallons, locale: en) == .success(3199))
        #expect(PriceInput.parse(" 3.1 ", unit: .gallons, locale: en) == .success(3100))
        #expect(PriceInput.parse("3,199", unit: .gallons, locale: de) == .success(3199))
        #expect(PriceInput.parse("3,199 $", unit: .gallons, locale: de) == .success(3199))
    }

    @Test func refusesOutOfRange() {
        #expect(PriceInput.parse("21", unit: .gallons, locale: en) == .failure(.outOfRange(message: gasRange)))
        #expect(PriceInput.parse("0.4", unit: .gallons, locale: en) == .failure(.outOfRange(message: gasRange)))
        // The bounds themselves are taken; a thousandth below the lower one is not.
        #expect(PriceInput.parse("0.499", unit: .gallons, locale: en) == .failure(.outOfRange(message: gasRange)))
        #expect(PriceInput.parse("0.5", unit: .gallons, locale: en) == .success(500))
        #expect(PriceInput.parse("20", unit: .gallons, locale: en) == .success(20_000))
        // In en_US a comma groups thousands: 3,199 dollars.
        #expect(PriceInput.parse("3,199", unit: .gallons, locale: en) == .failure(.outOfRange(message: gasRange)))
    }

    @Test func refusesUnreadable() {
        for text in ["abc", "", "$", ".", "3.1999", "3.1.9", "-3", "3 .19"] {
            #expect(PriceInput.parse(text, unit: .gallons, locale: en) == .failure(.unreadable(message: gasRange)), "\(text)")
        }
        #expect(PriceInputError.unreadable(message: gasRange).message == gasRange)
    }

    @Test func kWhBounds() {
        #expect(PriceInput.parse("0.16", unit: .kilowattHours, locale: en) == .success(160))
        #expect(PriceInput.parse("2.5", unit: .kilowattHours, locale: en)
                == .failure(.outOfRange(message: "Enter a price from $0.010 to $2.000")))
    }

    @Test func aDecimalMarkOfTheOtherConventionIsUnreadableNotAHundredTimesTheFigure() {
        #expect(MoneyInput.parse("189,50", locale: en) == nil)
        #expect(MoneyInput.parse("0,5", locale: en) == nil)
        #expect(MoneyInput.parse("189.50", locale: de) == nil)
        #expect(MoneyInput.parse("1,2,3", locale: en) == nil)
        #expect(PriceInput.parse("0,5", unit: .gallons, locale: en) == .failure(.unreadable(message: gasRange)))
        // Grouping between groups of three is still grouping.
        #expect(MoneyInput.parse("1,234.56", locale: en) == 123_456)
        #expect(MoneyInput.parse("1.234,56", locale: de) == 123_456)
        #expect(PriceInput.parse("3,199", unit: .gallons, locale: de) == .success(3199))
    }

    @Test func moneyStopsWhereTheCoreStopsCounting() {
        #expect(MoneyInput.parse("10000000000", locale: en) == 1_000_000_000_000)
        #expect(MoneyInput.parse("10,000,000,000.00", locale: en) == 1_000_000_000_000)
        #expect(MoneyInput.parse("10000000000.01", locale: en) == nil)
    }

    @Test func customEconomyIsTenthsFromOneToTwoHundred() {
        #expect(EconomyInput.parse("27.5", locale: en) == 275)
        #expect(EconomyInput.parse("27,5", locale: de) == 275)
        #expect(EconomyInput.parse("200", locale: en) == 2000)
        #expect(EconomyInput.parse("1", locale: en) == 10)
        // A second decimal is refused, not rounded: "27.25" would be shown as typed and costed otherwise.
        #expect(EconomyInput.parse("27.25", locale: en) == nil)
        #expect(EconomyInput.parse("0.9", locale: en) == nil)
        #expect(EconomyInput.parse("200.1", locale: en) == nil)
        #expect(EconomyInput.parse("$27.5", locale: en) == nil)
    }

    @Test func theOneParserForTheGarageForm() {
        // kWh per 100 mi and tank to one decimal, mpg and range whole (TC3b): the same rules at any `places`.
        #expect(typedNumber("25.5", places: 1, locale: en) == 255)
        #expect(typedNumber("272", places: 0, locale: en) == 272)
        #expect(typedNumber("272.0", places: 0, locale: en) == nil)
        #expect(typedNumber("25,55", places: 1, locale: de) == nil)
    }

    @Test func aFigureInTheLocalesOwnDigitsReadsBack() {
        // CostsText writes these locales' own digits ("‏٣٫١٩٩ US$", "‎$۳٫۱۹۹", "$३.१९९"): what a field shows must read back the same.
        for id in ["ar_EG", "fa_IR", "hi_IN@numbers=deva"] {
            let locale = Locale(identifier: id)
            let price = CostsText.price(milli: 3199, locale: locale), money = CostsText.money(cents: 123_456, locale: locale)
            #expect(price.unicodeScalars.contains { !$0.isASCII && $0.properties.numericType == .decimal }, "\(id): \(price)")
            #expect(PriceInput.parse(price, unit: .gallons, locale: locale) == .success(3199), "\(id): \(price)")
            #expect(MoneyInput.parse(money, locale: locale) == 123_456, "\(id): \(money)")
        }
        // A decimal digit of any script is a digit; a fraction or another numeral is not.
        #expect(typedNumber("٣٫٥", places: 1, locale: Locale(identifier: "ar_EG")) == 35)
        #expect(typedNumber("3½", places: 1, locale: en) == nil)
        #expect(typedNumber("Ⅷ", places: 0, locale: en) == nil)
    }

    @Test func moneyTwoDecimals() {
        #expect(MoneyInput.parse("189", locale: en) == 18_900)
        #expect(MoneyInput.parse("$189.00", locale: en) == 18_900)
        #expect(MoneyInput.parse("1,234.56", locale: en) == 123_456)
        #expect(MoneyInput.parse("1.234,56", locale: de) == 123_456)
        #expect(MoneyInput.parse(".5", locale: en) == 50)
        #expect(MoneyInput.parse("189.005", locale: en) == nil)
        #expect(MoneyInput.parse("abc", locale: en) == nil)
        #expect(MoneyInput.parse("", locale: en) == nil)
    }
}
