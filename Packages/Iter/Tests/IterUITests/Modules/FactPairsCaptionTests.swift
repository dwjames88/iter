import SwiftUI
import Testing

@testable import IterUI

/// A fact may carry a caption, a spoken sentence and a caption that is a button; a pair may be tapped (DESIGN 2.5, 4.6, 9). A fact with
/// none of them is the fact it always was: the same value, the same words for VoiceOver. How the captioned and tappable pairs are drawn
/// and sized is the Costs suite's business (`CostsReferenceTests`, `CostsViewTests`); the Panel references and `ModulesSnapshotTests` prove
/// the plain ones did not move.
@MainActor
@Suite("Fact pairs captions")
struct FactPairsCaptionTests {
    private typealias Fact = FactPairs.Fact

    private static func requireSendable<T: Sendable>(_ value: T) -> T { value }

    @Test func aFactWithoutACaptionIsTodaysFact() {
        let fact = Fact("Dates", "Dec 8 – 11")
        #expect(fact.caption == nil && fact.captionIsAction == false && fact.spoken == nil && fact.isTappable, "tappable unless it says not, and only read with an `onTap`")
        #expect(fact == Fact("Dates", "Dec 8 – 11"))
        #expect(fact.id == "Dates")
        // The words are the ones the cell has always read, today's dash included: the Costs views pass their own sentence.
        #expect(FactPairs([fact]).spoken(fact) == "Dates, Dec 8 – 11")
        let dash = Fact("Lodging", "–")
        #expect(FactPairs([dash]).spoken(dash) == "Lodging, –")
        #expect(FactPairs([fact], columns: 4).isButton(fact) == false)
        #expect(FactPairs([fact]).onTap == nil && FactPairs([fact]).onCaption == nil)
    }

    @Test func factsWithCaptionsAreHashableAndSendable() {
        let plain = Fact("Fuel", "$48.64")
        let captioned = Fact("Fuel", "$48.64", caption: "15.7 gal")
        let action = Fact("Fuel", "–", caption: "Choose Vehicle", captionIsAction: true)
        let spoken = Fact("Fuel", "$48.64", caption: "15.7 gal", spoken: "Fuel, 48 dollars 64 cents")
        let notTappable = Fact("Fuel", "$48.64", isTappable: false)
        #expect(Set([plain, captioned, action, spoken, notTappable]).count == 5, "each field is part of the fact's identity")
        #expect(Set([captioned, Fact("Fuel", "$48.64", caption: "15.7 gal")]).count == 1)
        #expect(Self.requireSendable(action) == action)
    }

    /// "Stops, 3, 1 skipped": one element, the caption last.
    @Test func aCaptionIsReadLast() {
        let stops = Fact("Stops", "3", caption: "1 skipped")
        #expect(FactPairs([stops]).spoken(stops) == "Stops, 3, 1 skipped")
    }

    /// A tappable pair is read as the same one sentence: the button trait is added by the view, the words do not change; and so is a pair
    /// that opts out of the tap (the header's Dates), which is a plain readout among buttons.
    @Test func aTappablePairReadsTheSameSentence() {
        let stops = Fact("Stops", "3", caption: "1 skipped")
        #expect(FactPairs([stops], onTap: { _ in }).spoken(stops) == "Stops, 3, 1 skipped")
        #expect(FactPairs([stops], onTap: { _ in }).onTap != nil)
        let dates = Fact("Dates", "Dec 8 – 11", isTappable: false)
        #expect(FactPairs([dates], onTap: { _ in }).spoken(dates) == "Dates, Dec 8 – 11")
    }

    /// DESIGN 9: "Fuel, 48 dollars 64 cents, 15.7 gallons" (it names no price). The sentence is the caller's whole: the caption is in it.
    @Test func aSpokenSentenceReplacesTheDefault() {
        let fuel = Fact("Fuel", "$48.64", caption: "15.7 gal", spoken: "Fuel, 48 dollars 64 cents, 15.7 gallons")
        #expect(FactPairs([fuel]).spoken(fuel) == "Fuel, 48 dollars 64 cents, 15.7 gallons")
    }

    /// A caption that is a button is its own element, named by its title; the pair's own sentence is label and value, and "Choose Vehicle"
    /// is spoken once.
    @Test func anActionCaptionIsAButtonOfItsOwnAndIsSpokenOnce() {
        let unspoken = Fact("Fuel", "–", caption: "Choose Vehicle", captionIsAction: true)
        let pairs = FactPairs([unspoken], onCaption: { _ in })
        #expect(pairs.isButton(unspoken))
        #expect(pairs.spoken(unspoken) == "Fuel, –", "no sentence given: label and value, the button says its title")
        // What the Costs bar passes: label and value spoken, the caption left out (`CostPairValue.spoken`).
        let given = Fact("Fuel", "–", caption: "Choose Vehicle", captionIsAction: true, spoken: "Fuel, no data")
        #expect(pairs.spoken(given) == "Fuel, no data")
        #expect(!pairs.spoken(given).contains("Choose Vehicle") && !pairs.spoken(unspoken).contains("Choose Vehicle"))
    }

    /// With nobody to tell, an action caption is a line, and is read as one.
    @Test func anActionCaptionWithoutAClosureIsALine() {
        let fuel = Fact("Fuel", "–", caption: "Choose Vehicle", captionIsAction: true)
        let pairs = FactPairs([fuel])
        #expect(pairs.isButton(fuel) == false)
        #expect(pairs.spoken(fuel) == "Fuel, –, Choose Vehicle")
        let noTitle = Fact("Fuel", "–", captionIsAction: true)
        #expect(FactPairs([noTitle], onCaption: { _ in }).isButton(noTitle) == false, "no caption, no button")
    }
}
