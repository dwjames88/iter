import Foundation
import IterModel

// His sentence as tokens that remember where they sit in it, so every value read can carry the words it came from
// (`Read.words`). Pure. Folding follows `FindIntent.classify` and `DiscoveryNames.tokens`: case, accents and width are
// ignored and apostrophes dropped ("McDonald's" == "mcdonalds"). Digits of any script are read as digits.

/// One token of his sentence.
struct SentenceToken: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case word
        /// Digits ("12", "1,200": a grouping comma only between groups of exactly three) or a number word ("three", "twenty-one").
        case number(Int)
        /// "12th", "second", "twenty-first".
        case ordinal(Int)
        /// Digits with a decimal part: never a count.
        case decimal
        /// "$200", "$189.50" in cents; nil when it has more than two decimals (refused, never rounded).
        case money(Int?)
        /// "2027-06-12"; nil when no such day exists.
        case isoDate(LocalDay?)
        /// , ; . ! ? :
        case separator
        /// → or ->
        case arrow
        /// a free-standing - – —
        case dash
        case slash
        /// anything else (quotes, brackets): ignored by every reader
        case symbol
    }

    var kind: Kind
    /// Lower case, no accents, no apostrophes; for a separator, the character itself.
    var folded: String
    var range: Range<String.Index>
    /// Written in capitals, at least two letters ("MT"): a two-letter state code counts only when it is.
    var isCapitals: Bool
    /// Any letter in upper case ("Glacier", "d'Alene", "McDonald"): a word he wrote as part of a name.
    var hasUpper: Bool = false
    /// Written with digits ("12", "2nd"), not a number word ("two"): a place never starts with one.
    var isDigits: Bool = false

    var isWordLike: Bool {
        switch kind {
        case .word, .number, .ordinal: true
        default: false
        }
    }

    var number: Int? { if case .number(let n) = kind { n } else { nil } }
    var ordinal: Int? { if case .ordinal(let n) = kind { n } else { nil } }
}

enum SentenceText {
    // MARK: Tokens

    static func tokens(_ text: String) -> [SentenceToken] {
        var out: [SentenceToken] = []
        var i = text.startIndex
        let end = text.endIndex
        while i < end {
            let c = text[i]
            let next = text.index(after: i)
            if c.isWhitespace { i = next; continue }
            if c == "$", next < end, digit(text[next]) != nil, let n = readNumber(text, from: next) {
                let cents: Int? = switch n.fraction {
                case nil: n.whole * 100
                case let f? where f.places == 1: n.whole * 100 + f.value * 10
                case let f? where f.places == 2: n.whole * 100 + f.value
                default: nil
                }
                out.append(token(.money(cents), text, i..<n.end))
                i = n.end
                continue
            }
            if digit(c) != nil, let n = readNumber(text, from: i) {
                i = numberToken(n, text, from: i, into: &out)
                continue
            }
            if c.isLetter {
                i = wordTokens(text, from: i, into: &out)
                continue
            }
            switch c {
            case "\u{2192}":
                out.append(token(.arrow, text, i..<next))
            case "-" where next < end && text[next] == ">":
                out.append(token(.arrow, text, i..<text.index(after: next)))
                i = text.index(after: next)
                continue
            case "-", "\u{2013}", "\u{2014}":
                out.append(token(.dash, text, i..<next))
            case ",", ";", ".", "!", "?", ":", "\u{3001}", "\u{FF0C}":
                out.append(SentenceToken(kind: .separator, folded: String(c), range: i..<next, isCapitals: false))
            case "/":
                out.append(token(.slash, text, i..<next))
            case "&":
                out.append(SentenceToken(kind: .word, folded: "and", range: i..<next, isCapitals: false))
            default:
                out.append(token(.symbol, text, i..<next))
            }
            i = next
        }
        return out
    }

    /// The words of `range` exactly as he wrote them.
    static func phrase(_ text: String, _ tokens: [SentenceToken], _ range: Range<Int>) -> Range<String.Index> {
        tokens[range.lowerBound].range.lowerBound..<tokens[range.upperBound - 1].range.upperBound
    }

    // MARK: The literal-words rule

    /// The tokens where `needle` occurs in `tokens` word for word (case, accents and apostrophes aside; commas, dashes and
    /// arrows must match too; quotes and brackets are ignored), starting and ending on whole tokens; the first occurrence.
    /// It answers WHERE; whether a model's text may be kept at all is `DiscoveryNames.occursLiterally` (the house matcher),
    /// checked first. The value kept is then his words at this place, never the model's spelling.
    static func locate(_ needle: String, in tokens: [SentenceToken]) -> Range<Int>? {
        locateAll(needle, in: tokens).first
    }

    /// Every place `needle` occurs, in order: the validator keeps the first one the floor left unread.
    static func locateAll(_ needle: String, in tokens: [SentenceToken]) -> [Range<Int>] {
        let wanted = keys(of: Self.tokens(needle))
        guard wanted.contains(where: { $0.isWord }), !wanted.isEmpty else { return [] }
        let hay = keys(of: tokens)
        guard hay.count >= wanted.count else { return [] }
        var found: [Range<Int>] = []
        for start in 0...(hay.count - wanted.count) {
            let window = hay[start..<(start + wanted.count)]
            guard window.first!.isFirstPart, window.last!.isLastPart,
                  zip(window, wanted).allSatisfy({ $0.key == $1.key }) else { continue }
            found.append(window.first!.token..<(window.last!.token + 1))
        }
        return found
    }

    private struct Key { var key: String; var token: Int; var isWord: Bool; var isFirstPart: Bool; var isLastPart: Bool }

    private static func keys(of tokens: [SentenceToken]) -> [Key] {
        var out: [Key] = []
        for (index, t) in tokens.enumerated() {
            switch t.kind {
            case .symbol:
                continue
            case .separator, .arrow, .dash, .slash:
                let mark = t.kind == .arrow ? "\u{2192}" : t.kind == .dash ? "-" : t.folded
                out.append(Key(key: mark, token: index, isWord: false, isFirstPart: true, isLastPart: true))
            default:
                let parts = t.folded.split(separator: "-").map(String.init)
                for (p, part) in parts.enumerated() {
                    out.append(Key(key: part, token: index, isWord: true, isFirstPart: p == 0, isLastPart: p == parts.count - 1))
                }
            }
        }
        return out
    }

    // MARK: Number words

    static let cardinals: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
        "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]

    static let ordinals: [String: Int] = [
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10,
        "eleventh": 11, "twelfth": 12, "thirteenth": 13, "fourteenth": 14, "fifteenth": 15, "sixteenth": 16, "seventeenth": 17,
        "eighteenth": 18, "nineteenth": 19, "twentieth": 20, "thirtieth": 30, "fortieth": 40, "fiftieth": 50, "sixtieth": 60,
    ]

    /// "twenty" … "ninety": the words a unit may follow ("twenty one", "twenty-first").
    static func isTens(_ value: Int) -> Bool { value >= 20 && value % 10 == 0 }

    /// Words that may follow a number joined by a hyphen and still be read apart ("5-day", "five-night", "6-hour").
    static let unitWords: Set<String> = ["day", "days", "night", "nights", "hour", "hours"]

    /// Abbreviations whose full stop is part of the word, not the end of a clause ("St. Mary", "Jun. 12").
    static let abbreviations: Set<String> = [
        "st", "mt", "mtn", "ft", "pt", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    ]

    // MARK: Private

    static func fold(_ s: some StringProtocol) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
            .filter { $0 != "'" && $0 != "\u{2019}" && $0 != "\u{2018}" }
    }

    private static func digit(_ c: Character) -> Int? {
        guard c.isNumber, let v = c.wholeNumberValue, (0...9).contains(v) else { return nil }
        return v
    }

    private static func token(_ kind: SentenceToken.Kind, _ text: String, _ range: Range<String.Index>) -> SentenceToken {
        let original = text[range]
        let letters = original.filter(\.isLetter)
        return SentenceToken(kind: kind, folded: fold(original), range: range,
                             isCapitals: letters.count >= 2 && letters.allSatisfy(\.isUppercase),
                             hasUpper: letters.contains(where: \.isUppercase), isDigits: original.first.flatMap { digit($0) } != nil)
    }

    /// A run of digits (at most 12 are counted: anything longer is far out of every range here and reads as 10^12).
    private static func digits(_ text: String, from start: String.Index) -> (value: Int, count: Int, end: String.Index) {
        var value = 0, count = 0, i = start
        while i < text.endIndex, let d = digit(text[i]) {
            value = count < 12 ? value * 10 + d : 1_000_000_000_000
            count += 1
            i = text.index(after: i)
        }
        return (value, count, i)
    }

    private struct NumberRun { var whole: Int; var digitCount: Int; var grouped: Bool; var fraction: (value: Int, places: Int)?; var end: String.Index }

    private static func readNumber(_ text: String, from start: String.Index) -> NumberRun? {
        let first = digits(text, from: start)
        guard first.count > 0 else { return nil }
        var run = NumberRun(whole: first.value, digitCount: first.count, grouped: false, fraction: nil, end: first.end)
        if first.count <= 3 {
            while run.end < text.endIndex, text[run.end] == "," {
                let after = text.index(after: run.end)
                let group = digits(text, from: after)
                guard group.count == 3 else { break }
                run.whole = run.whole * 1000 + group.value
                run.digitCount += 3
                run.grouped = true
                run.end = group.end
            }
        }
        if run.end < text.endIndex, text[run.end] == "." {
            let after = text.index(after: run.end)
            let part = digits(text, from: after)
            if part.count > 0 { run.fraction = (part.value, part.count); run.end = part.end }
        }
        return run
    }

    private static func numberToken(_ n: NumberRun, _ text: String, from start: String.Index, into out: inout [SentenceToken]) -> String.Index {
        let end = text.endIndex
        // "2027-06-12"
        if n.digitCount == 4, !n.grouped, n.fraction == nil, n.end < end, text[n.end] == "-" {
            let m = digits(text, from: text.index(after: n.end))
            if m.count == 2, m.end < end, text[m.end] == "-" {
                let d = digits(text, from: text.index(after: m.end))
                if d.count == 2, d.end == end || !text[d.end].isLetter {
                    let iso = String(format: "%04d-%02d-%02d", n.whole, m.value, d.value)
                    out.append(token(.isoDate(LocalDay(iso: iso)), text, start..<d.end))
                    return d.end
                }
            }
        }
        if n.fraction != nil {
            out.append(token(.decimal, text, start..<n.end))
            return n.end
        }
        // "12th", "2nd"
        var suffixEnd = n.end
        while suffixEnd < end, text[suffixEnd].isLetter { suffixEnd = text.index(after: suffixEnd) }
        if suffixEnd > n.end, !n.grouped, ["st", "nd", "rd", "th"].contains(fold(text[n.end..<suffixEnd])) {
            out.append(token(.ordinal(n.whole), text, start..<suffixEnd))
            return suffixEnd
        }
        out.append(token(.number(n.whole), text, start..<n.end))
        // "5-day": the hyphen joins, it does not separate.
        if n.end < end, text[n.end] == "-", text.index(after: n.end) < end, text[text.index(after: n.end)].isLetter {
            return text.index(after: n.end)
        }
        return n.end
    }

    private static func wordTokens(_ text: String, from start: String.Index, into out: inout [SentenceToken]) -> String.Index {
        let end = text.endIndex
        var j = start
        var hyphens: [String.Index] = []
        while j < end {
            let ch = text[j]
            let after = text.index(after: j)
            if ch.isLetter || digit(ch) != nil { j = after; continue }
            if ch == "'" || ch == "\u{2019}", after < end, text[after].isLetter { j = after; continue }
            if ch == "-", after < end, text[after].isLetter || digit(text[after]) != nil { hyphens.append(j); j = after; continue }
            break
        }
        let folded = fold(text[start..<j])
        let parts = folded.split(separator: "-").map(String.init)
        if parts.count == 1 {
            if let n = cardinals[folded] { out.append(token(.number(n), text, start..<j)) }
            else if let n = ordinals[folded] { out.append(token(.ordinal(n), text, start..<j)) }
            else { out.append(token(.word, text, start..<j)) }
        } else if parts.count == 2, let tens = cardinals[parts[0]], isTens(tens), let unit = cardinals[parts[1]], (1...9).contains(unit) {
            out.append(token(.number(tens + unit), text, start..<j))
        } else if parts.count == 2, let tens = cardinals[parts[0]], isTens(tens), let unit = ordinals[parts[1]], (1...9).contains(unit) {
            out.append(token(.ordinal(tens + unit), text, start..<j))
        } else if parts.count == 2, let n = cardinals[parts[0]], unitWords.contains(parts[1]) {
            let hyphen = hyphens[0]
            out.append(token(.number(n), text, start..<hyphen))
            out.append(token(.word, text, text.index(after: hyphen)..<j))
        } else {
            out.append(token(.word, text, start..<j))
        }
        // "St. Mary": the full stop belongs to the abbreviation.
        if j < end, text[j] == ".", parts.count == 1, abbreviations.contains(folded) { return text.index(after: j) }
        return j
    }
}
