import Foundation
import IterFeatures

/// What a cluster of trip stops says (DESIGN.md 3.3): the numbers of the stops in it, never how many they are, so it cannot be read as
/// a stop's own number. Consecutive numbers are a range ("3–5"), otherwise they are listed ("2, 7"), at most three of them, then the
/// first two and "+N" ("2, 5 +2"). A member with no number shown, the lodging or the start place, adds its symbol once after the
/// numbers, and a cluster of only such members is the symbols alone. Such a member still has its place in the trip, so one that sits
/// in the cluster **bridges** the range: stops 4, 6, 7, 8 and 9 with the lodging that is stop 5 read "4–9" and a bed, while a gap
/// whose stop is not in the cluster breaks the range ("4, 7").
struct StopClusterLabel: Hashable, Sendable {
    /// The numbers of the members that show one (the stops), ascending, each once.
    var numbers: [Int]
    var hasLodging: Bool
    var hasStart: Bool
    /// The trip numbers of the members that show a symbol instead of a number, ascending: they close a gap in a range.
    var bridges: [Int]

    init(numbers: [Int], hasLodging: Bool, hasStart: Bool, bridges: [Int] = []) {
        self.numbers = Array(Set(numbers)).sorted()
        self.hasLodging = hasLodging
        self.hasStart = hasStart
        self.bridges = Array(Set(bridges)).sorted()
    }

    /// The label of the members `stops` (a stop's number and role).
    init(members stops: [(number: Int, role: StopPin.Role)]) {
        self.init(numbers: stops.filter { $0.role == .stop }.map(\.number), hasLodging: stops.contains { $0.role == .lodging },
                  hasStart: stops.contains { $0.role == .start }, bridges: stops.filter { $0.role != .stop }.map(\.number))
    }

    /// The symbols after the numbers, as SF Symbol names, lodging first.
    var symbols: [String] { (hasLodging ? ["bed.double.fill"] : []) + (hasStart ? ["house.fill"] : []) }

    /// Two or more numbers with nothing between the first and the last that is not in the cluster, as a number or as a symbol.
    private var isRange: Bool {
        guard numbers.count >= 2 else { return false }
        let inCluster = Set(numbers).union(bridges)
        return (numbers.first!...numbers.last!).allSatisfy(inCluster.contains)
    }

    /// "3–5", "2, 7", "2, 5, 7", or "2, 5 +2"; empty when no member has a number.
    var text: String {
        guard !numbers.isEmpty else { return "" }
        if isRange { return "\(numbers.first!)\u{2013}\(numbers.last!)" }
        if numbers.count <= 3 { return numbers.map(String.init).joined(separator: ", ") }
        return "\(numbers[0]), \(numbers[1]) +\(numbers.count - 2)"
    }

    private static let rangeFormat = String(localized: "Stops %lld to %lld", comment: "VoiceOver label of a map cluster of trip stops 3 to 5: first and last number")
    private static let pairFormat = String(localized: "Stops %lld and %lld", comment: "VoiceOver label of a map cluster of two trip stops: their numbers")
    private static let listFormat = String(localized: "Stops %@ and %lld", comment: "VoiceOver label of a map cluster of three trip stops: the first two numbers and the last")
    private static let moreFormat = String(localized: "Stops %lld, %lld and %lld more", comment: "VoiceOver label of a map cluster of more than three trip stops: the first two numbers and how many more")
    private static let singleFormat = String(localized: "Stop %lld", comment: "VoiceOver label of a map cluster whose only numbered stop is one")
    private static let lodgingWord = String(localized: "lodging", comment: "VoiceOver: a map cluster of trip stops holds the lodging")
    private static let startWord = String(localized: "start place", comment: "VoiceOver: a map cluster of trip stops holds the start place")
    private static let withFormat = String(localized: "with %@", comment: "VoiceOver label of a map cluster of trip stops that also holds the lodging or the start place: after the stops, 'Stops 4 to 9, with lodging'")
    private static let andFormat = String(localized: "%@ and %@", comment: "VoiceOver label of a map cluster of trip stops that holds both the lodging and the start place")
    private static let zoomHint = String(localized: "Double-tap to zoom.", comment: "VoiceOver hint of a map cluster")

    /// "Stops 3 to 5", "Stops 2 and 7", "Stops 2, 5 and 2 more", then "with lodging" and "with start place" ("with lodging and start
    /// place" for both); a cluster of only such members says "lodging, start place". Then the hint.
    var spoken: String {
        var parts: [String] = []
        switch numbers.count {
        case 0: break
        case 1: parts.append(String.localizedStringWithFormat(Self.singleFormat, numbers[0]))
        case _ where isRange: parts.append(String.localizedStringWithFormat(Self.rangeFormat, numbers.first!, numbers.last!))
        case 2: parts.append(String.localizedStringWithFormat(Self.pairFormat, numbers[0], numbers[1]))
        case 3: parts.append(String.localizedStringWithFormat(Self.listFormat, "\(numbers[0]), \(numbers[1])", numbers[2]))
        default: parts.append(String.localizedStringWithFormat(Self.moreFormat, numbers[0], numbers[1], numbers.count - 2))
        }
        let held = [hasLodging ? Self.lodgingWord : nil, hasStart ? Self.startWord : nil].compactMap { $0 }
        if numbers.isEmpty {
            parts.append(contentsOf: held)
        } else if held.count == 2 {
            parts.append(String.localizedStringWithFormat(Self.withFormat, String.localizedStringWithFormat(Self.andFormat, held[0], held[1])))
        } else if let one = held.first {
            parts.append(String.localizedStringWithFormat(Self.withFormat, one))
        }
        return parts.joined(separator: ", ") + ". " + Self.zoomHint
    }
}
