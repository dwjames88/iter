import IterFeatures
import SwiftUI

/// Siri's snippet for the light answer: Light here's compact form (DESIGN 4.6) for the same place, clock and locale as the spoken sentence,
/// from the same derivation (`LightAnswer.values`). It takes only public inputs, so IterIntents can show it while `LightHereView` and
/// `NextLightValues` stay internal; TC10c's other snippets follow this pattern. The countdown is as of the request, as the sentence is.
public struct LightAnswerSnippet: View {
    let conditions: ConditionsModel
    let place: String?
    let context: VoiceContext
    let isSample: Bool

    public init(conditions: ConditionsModel, place: String?, context: VoiceContext, isSample: Bool = false) {
        self.conditions = conditions
        self.place = place
        self.context = context
        self.isSample = isSample
    }

    public var body: some View {
        LightHereView(LightAnswer.values(conditions: conditions, context: context, isSample: isSample), place: place, form: .compact)
            .environment(\.locale, context.locale)
    }
}
