import Foundation
import IterCosts

/// Why a typed price was not taken. Both carry the sentence the field shows under it (DESIGN 4.6: "A value outside them keeps the old one
/// and shows the StatusLabel"), so the view needs no case of its own.
public enum PriceInputError: Error, Equatable, Sendable {
    case outOfRange(message: String)
    case unreadable(message: String)

    public var message: String {
        switch self {
        case .outOfRange(let message), .unreadable(let message): message
        }
    }
}

/// A price as he types it into an InlineValueField (DESIGN 4.6): "3.199", "$3.199", or "3,199" where the comma is the decimal mark;
/// at most three decimals; $0.500 to $20.000 a gallon, $0.010 to $2.000 a kWh (`CostsText.priceRange`). Thousandths of a dollar.
public enum PriceInput {
    public static func parse(_ text: String, unit: EnergyUnit, locale: Locale) -> Result<Int, PriceInputError> {
        let message = CostsText.priceRangeMessage(unit, locale: locale)
        guard let milli = typedNumber(withoutDollarSign(text), places: 3, locale: locale) else { return .failure(.unreadable(message: message)) }
        return CostsText.priceRange(unit).contains(milli) ? .success(milli) : .failure(.outOfRange(message: message))
    }
}

/// A sum of money as he types it, a stay's total or the nightly budget (DESIGN 2.4, 2.13): cents, at most two decimals, at most
/// $10,000,000,000.00, the cost core's `maxCents`: above it the core counts a stay as unpriced, so the field refuses it rather than show
/// a figure Lodging dashes. nil when refused; the field keeps the old value.
public enum MoneyInput {
    /// The largest sum the field takes, in cents: the cost core's `maxCents`. `CostsWords.moneyRangeMessage` says it.
    public static let maxCents = 1_000_000_000_000

    public static func parse(_ text: String, locale: Locale) -> Int? {
        typedNumber(withoutDollarSign(text), places: 2, locale: locale).flatMap { $0 <= maxCents ? $0 : nil }
    }
}

/// The Custom economy as he types it (DESIGN 2.12, 2.13): mpg to one decimal, 1.0 to 200.0, in tenths ("27.5" is 275); nil when refused.
/// The trip stores `Double(tenths) / 10`, so "27.5 mpg custom" is the figure the arithmetic uses.
public enum EconomyInput {
    /// 1.0 to 200.0 mpg, in tenths. `CostsWords.customMPGRangeMessage` says it.
    public static let tenthsRange = 10...2_000

    public static func parse(_ text: String, locale: Locale) -> Int? {
        typedNumber(text, places: 1, locale: locale).flatMap { tenthsRange.contains($0) ? $0 : nil }
    }
}

/// The one parser of every numeric field: prices, money, the Custom economy, and the Garage form's kWh per 100 mi, tank, mpg and range.
/// `text` in units of 10^-`places`, or nil. The figure stored is the figure shown, so more decimals than `places` is unreadable, never
/// rounded. The decimal mark is the locale's, or "." where "." is not the locale's grouping separator. A grouping separator counts only
/// between groups of three digits ("1,234.56", "1.234,56"): typed as a decimal mark of the other convention ("189,50" in en_US, "189.50"
/// in de_DE) it is unreadable, not 100 times the figure. Digits only, in any script ("٣٫١٩٩" in Arabic reads as 3199 thousandths), no
/// sign, at most 12 before the mark.
func typedNumber(_ text: String, places: Int, locale: Locale) -> Int? {
    // A decimal digit of any script reads as its value, so a figure in the locale's own digits reads back; fractions ("½") and other
    // numerals ("Ⅷ", "五") are not digits and stay unreadable.
    let typed = String(text.trimmingCharacters(in: .whitespaces).map { character -> Character in
        guard character.unicodeScalars.count == 1, character.unicodeScalars.first?.properties.numericType == .decimal,
              let value = character.wholeNumberValue else { return character }
        return Character(String(value))
    })
    let mark = locale.decimalSeparator ?? "."
    let grouping = locale.groupingSeparator.flatMap { $0.isEmpty || $0 == mark ? nil : $0 }
    var whole = typed, decimals = ""
    if let found = (grouping == "." ? [mark] : [mark, "."]).compactMap({ typed.range(of: $0, options: .backwards) })
        .max(by: { $0.lowerBound < $1.lowerBound }) {
        whole = String(typed[..<found.lowerBound])
        decimals = String(typed[found.upperBound...])
    }
    if let grouping, whole.contains(grouping) {
        let groups = whole.components(separatedBy: grouping)
        guard (1...3).contains(groups[0].count), groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        whole = groups.joined()
    }
    func digits(_ part: String) -> Bool { part.allSatisfy { $0.isASCII && $0.isNumber } }
    guard digits(whole), digits(decimals), !(whole.isEmpty && decimals.isEmpty), whole.count <= 12, decimals.count <= places else { return nil }
    return Int(whole + decimals.padding(toLength: places, withPad: "0", startingAt: 0))
}

/// A price or a sum of money may carry the dollar sign before or after it, as he types it or as `CostsText` shows it in his locale:
/// "$3.199", "3,199 $", "‏٣٫١٩٩ US$" (Arabic, behind a right-to-left mark), "‎$۳٫۱۹۹" (Persian, behind a left-to-right mark). The marks go
/// wherever they are; one sign goes from one end.
private func withoutDollarSign(_ text: String) -> String {
    let marks: Set<Character> = ["\u{200E}", "\u{200F}", "\u{061C}"]
    var typed = text.filter { !marks.contains($0) }.trimmingCharacters(in: .whitespaces)
    for sign in ["US$", "$"] {
        if typed.hasPrefix(sign) { typed.removeFirst(sign.count); break }
        if typed.hasSuffix(sign) { typed.removeLast(sign.count); break }
    }
    return typed
}
