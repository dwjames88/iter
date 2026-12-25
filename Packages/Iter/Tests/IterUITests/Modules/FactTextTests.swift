import Foundation
import Testing

@testable import IterUI

/// The words of a pair (FactText): a time's zone may drop to its own line, a number never parts from its unit, and a no-break space the formatters already wrote is left alone.
@Suite("Fact text: zones, units and where a line may break")
struct FactTextTests {
    private let nb = "\u{00A0}", nn = "\u{202F}"

    @Test func aTrailingZoneAfterATimeIsSplitOff() {
        for (text, head, zone) in [("12:18 PM PDT", "12:18 PM", "PDT"), ("8:47\(nn)PM MST", "8:47\(nn)PM", "MST"), ("20:47 MST", "20:47", "MST"), ("10:53\(nb)AM PDT", "10:53\(nb)AM", "PDT")] {
            let split = FactText.zoneSplit(text)
            #expect(split.head == head && split.zone == zone, "\(text): \(split)")
        }
    }

    @Test func nothingElseIsAZone() {
        for text in ["8:00 AM", "5 h 3 min", "Jun 12 – 13, 2027", "267.8 mi", "$1,148.00", "2 · 1 night", "12:18 PM", "Sample data", "9 stops MPH", "1 night · 1 unpriced"] {
            #expect(FactText.zoneSplit(text).zone == nil, "\(text) has no zone")
            #expect(FactText.zoneSplit(text).head == text)
        }
    }

    @Test func aNumberAndItsUnitAreOneRun() {
        #expect(FactText.display("5 h 3 min") == "5\(nb)h 3\(nb)min")
        #expect(FactText.display("267.8 mi") == "267.8\(nb)mi")
        #expect(FactText.display("1 night · 1 unpriced") == "1\(nb)night · 1\(nb)unpriced")
        #expect(FactText.display("8:47 PM") == "8:47\(nb)PM")
        #expect(FactText.display("8:47 PM") != "8:47 PM")
    }

    @Test func theZoneKeepsItsPlainSpaceSoItAloneMayDrop() {
        #expect(FactText.display("12:18 PM PDT") == "12:18\(nb)PM PDT")
        #expect(FactText.display("20:47 MST") == "20:47 MST")
        #expect(FactText.runs(FactText.display("12:18 PM PDT")) == ["12:18\(nb)PM", "PDT"])
    }

    @Test func spacesThatAreAlreadyNoBreakAreLeftAlone() {
        for text in ["5\(nb)h 3\(nb)min", "8:00\(nn)AM", "13\(nb)h 04\(nb)min", "$48.64", "–"] { #expect(FactText.display(text) == text, "\(text)") }
    }

    @Test func noDigitIsLeftBeforeAPlainSpaceAndALetterBeyondAZone() {
        let samples = ["5 h 3 min", "10 h 17 min", "267.8 mi", "1 night · 1 unpriced", "2 · 1 night", "15.7 gal", "1 skipped", "8:47 PM", "12:18 PM PDT", "Sat, Jun 12 → Sun, Jun 13 · 1 night"]
        for sample in samples {
            let shown = FactText.display(sample), zone = FactText.zoneSplit(sample).zone
            let head = zone.map { _ in String(shown.dropLast(zone!.count + 1)) } ?? shown
            #expect(head.range(of: #"\d \p{L}"#, options: .regularExpression) == nil, "\(sample) → \(shown): a number is parted from its unit")
        }
    }

    @Test func runsSplitOnPlainSpacesOnly() {
        #expect(FactText.runs("1\(nb)night · 1\(nb)unpriced") == ["1\(nb)night", "·", "1\(nb)unpriced"])
        #expect(FactText.runs("") == [])
        #expect(FactText.runs("Whole") == ["Whole"])
    }
}
