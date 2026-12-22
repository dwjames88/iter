import SwiftUI
import Testing
@testable import IterScreens

/// The kit field's typed mirror (`InlineValueField(…, typed:)`). The mirror is the draft's typed text, handed to the
/// caller by one `onChange(of: draft.typed)`; so what it carries is what the draft holds, run here through the draft's own steps. That the
/// one line runs is a run item: no test can type into a field offscreen.
extension CostsViewTests {
    /// What is typed, and nothing after a commit, Esc or a new value from outside (the field runs `cancel()` for both of the last two).
    @Test func theTypedMirrorCarriesExactlyWhatIsTyped() {
        var draft = InlineValueField.Draft()
        #expect(draft.typed == nil, "nothing typed, nothing mirrored")
        draft.typed = "3.5"
        #expect(draft.typed == "3.5", "a keystroke")
        #expect(draft.take(shown: "$3.199") == "3.5" && draft.typed == nil, "a commit sends it once and clears it")
        draft.typed = "3.6"
        draft.cancel()
        #expect(draft.typed == nil, "Esc")
        draft.typed = "3.7"
        draft.cancel()
        #expect(draft.typed == nil, "a new value from outside")
        draft.typed = "$3.199"
        #expect(draft.take(shown: "$3.199") == nil && draft.typed == nil, "what is on show again sends nothing and clears it")
    }

    /// With a mirror or without, the field draws the same pixels, so every existing caller and reference of the kit is unchanged.
    @Test func aMirrorChangesNothingOnScreen() async throws {
        try await CostsSnapshot.assertIdentical(InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }),
                                                InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }, typed: .constant(nil)))
    }
}
