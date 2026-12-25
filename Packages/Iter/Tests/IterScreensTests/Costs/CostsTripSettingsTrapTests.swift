import SwiftUI
import Testing
import IterFeatures
import IterUI
@testable import IterScreens

/// The rules behind "I can't get out of this screen" (REVIEW-12 finding 11), as values a test can run. They are not the proof: no offscreen
/// test can type into a field, press Esc or click Done in a window, and thousands that could not were green while the Mac sheet shipped
/// with no way out. The proof is real input into a real window (`~/Developer/claude/iter-trip-costs/tcsm/`: an Accessibility driver and key
/// events posted to the render copy's own process, run in a hold), and it is repeated for every change to this sheet.
private typealias Page = TripSettingsPage

extension CostsViewTests {
    /// A field that is only focused reports its own text back; that is not a keystroke, and kept as "typed" it made an untouched sheet read as
    /// typing (Cancel asked, the swipe was held). A text unlike the shown one is typed; the shown one again is not.
    @Test func aFieldThatOnlyReportsItsOwnTextHasTypedNothing() {
        var draft = InlineValueField.Draft()
        draft.set("", shown: "")
        #expect(draft.typed == nil, "focus alone")
        draft.set("$3.199", shown: "$3.199")
        #expect(draft.typed == nil, "the shown text again")
        draft.set("3.1", shown: "$3.199")
        #expect(draft.typed == "3.1", "a keystroke")
        draft.set("$3.199", shown: "$3.199")
        #expect(draft.typed == nil, "typed back to what is shown")
        draft.set("", shown: "$3.199")
        #expect(draft.typed == "", "emptied: that is typed, and Done clears the price with it")
    }

    /// Esc in a sheet's field is never the field's, so it reaches Cancel; in the Costs bar's field it puts the old text back while there is
    /// some, and passes up when there is nothing to put back.
    @Test func escInASheetsFieldGoesUpToCancel() {
        #expect(InlineValueField.escape(typed: false, reverts: false) == .passUp)
        #expect(InlineValueField.escape(typed: true, reverts: false) == .passUp, "in a sheet, even with text typed")
        #expect(InlineValueField.escape(typed: true, reverts: true) == .revert, "the bar's field")
        #expect(InlineValueField.escape(typed: false, reverts: true) == .passUp, "nothing to put back")
    }

    /// Return takes what is typed and leaves the field (one Return); with nothing typed it is the sheet's Done.
    @Test func returnIsDoneWhenNothingIsMidEdit() {
        #expect(InlineValueField.return(typed: true) == .commit)
        #expect(InlineValueField.return(typed: false) == .passUp)
    }

    /// The sheet holds against a swipe on the iPhone only; on the Mac that hold also held Esc.
    @Test func theSheetHoldsAgainstDismissalOnThePhoneOnly() {
        #if os(macOS)
        #expect(!Page.holdsAgainstDismissal(hasChanges: true, typing: true))
        #expect(!Page.holdsAgainstDismissal(hasChanges: false, typing: true))
        #else
        #expect(Page.holdsAgainstDismissal(hasChanges: true, typing: false))
        #expect(Page.holdsAgainstDismissal(hasChanges: false, typing: true))
        #expect(!Page.holdsAgainstDismissal(hasChanges: false, typing: false))
        #endif
    }

    /// Done closes whatever was typed: a price the model refuses is not kept (the trip keeps the one it had), an emptied Custom leaves the basis
    /// it fell back to, and nothing is held. `finishDone` writes the draft; the page closes after it.
    @Test func doneNeverHoldsTheSheet() {
        let refused = CostsSettingsSample.premium().settings()
        Page.finishDone(typed: [.yourPrice: "abc"], customAsked: false, model: refused)
        #expect(refused.values.yourPrice.text == "$3.199", "the figure he had is kept, the unreadable one is not")
        #expect(!refused.hasChanges, "the draft was written: the sheet can close")
        let blank = CostsSettingsSample.premium().settings()
        Page.finishDone(typed: [.yourPrice: "   "], customAsked: false, model: blank)
        #expect(!blank.hasChanges)
        let custom = CostsSettingsSample.premium().settings()
        Page.finishDone(typed: [.custom: ""], customAsked: false, model: custom)
        #expect(custom.values.basis == .combined && !custom.hasChanges, "Custom with no figure falls back and Done still closes")
        let asked = CostsSettingsSample.montanaLoop().settings()
        let message = asked.setBasis(.custom).message
        Page.finishDone(typed: [:], customAsked: message != nil, model: asked)
        #expect(asked.values.basis != .custom && !asked.hasChanges, "Custom chosen with no figure: the basis stays as it was")
    }

    /// The Mac sheet's room, measured in a real window (Accessibility reads of the render copy at 761x600, 1280x820 and 1440x900, see
    /// `tcsm/measure.py`): the system draws Cancel and Done in a bar of its own under the form's frame, 65 pt, and clamps a sheet to the window's
    /// content height less 40. The sheet is the form's frame plus that bar, so a frame of 560 made a 625-tall sheet that overhung the smallest
    /// window (761 by 600) by 25 pt and cut Cancel and Done off.
    private static let systemSheetBar: CGFloat = 65
    private static let systemSheetMargin: CGFloat = 40

    /// The tallest the sheet can be, bar included, fits the smallest window the app allows, and is the "560 tall" of a settings sheet.
    @Test func theMacSheetFitsTheSmallestWindowWithItsBar() {
        let room = IterSize.windowMinHeight - Self.systemSheetMargin
        #expect(TripSettingsForm.macHeight + Self.systemSheetBar <= room, "frame \(TripSettingsForm.macHeight) + bar > room \(room)")
        #expect(TripSettingsForm.macHeight + Self.systemSheetBar <= 560)
    }

    /// The frame is a range, not one height: the system can shrink a range to the window it is over and a fixed height cannot, so the form
    /// scrolls inside a shorter sheet and Cancel and Done stay in view.
    @Test func theMacSheetCanShrinkToAShortWindow() {
        #expect(TripSettingsForm.macMinHeight < TripSettingsForm.macHeight)
        #expect(TripSettingsForm.macMinHeight + Self.systemSheetBar <= IterSize.windowMinHeight - Self.systemSheetMargin)
    }
}
