import IterCosts
import IterFeatures
import IterUI
import SwiftUI

/// Trip Settings' page: its types, the order of its sections, the rules it decides by and the words it writes, apart from its state so each
/// is called directly by the tests (the offscreen accessibility tree cannot be read, so nothing is pressed), and its two stateless row
/// builders.
extension TripSettingsPage {
    /// The sentence under each field whose last entry the model refused.
    struct Refusals: Equatable {
        var yourPrice: String?
        var custom: String?
        var budget: String?
    }

    /// The page's typed fields, in the order Done commits them (the form's).
    enum Field: CaseIterable, Hashable {
        case custom, yourPrice, budget

        var refusal: WritableKeyPath<Refusals, String?> {
            switch self {
            case .custom: \.custom
            case .yourPrice: \.yourPrice
            case .budget: \.budget
            }
        }

        /// Its parts report under "settings.<probe>." ("settings.yourPrice.field.error").
        var probe: String {
            switch self {
            case .custom: "custom"
            case .yourPrice: "yourPrice"
            case .budget: "budget"
            }
        }
    }

    /// The sheet's sections, top to bottom (DESIGN 2.13, R15-2). The page draws them from this list and nothing else. Vehicle and fuel
    /// comes first, so the gas price is found where he looks first: at 375 pt, at the sheet's large detent, Your price is on the first
    /// screen without scrolling. Then Trip, Each day, Lodging and Shown in.
    enum SettingsSection: Hashable { case trip, eachDay, vehicle, lodging, shownIn }
    static let sectionOrder: [SettingsSection] = [.vehicle, .trip, .eachDay, .lodging, .shownIn]

    // MARK: Words

    /// "8 h", "8 h 30 min", "No limit".
    static func limitText(_ limit: DrivingLimit, locale: Locale) -> String {
        switch limit {
        case .noLimit: CostsWords.noLimit
        case .minutes(let minutes): CostsFormat.duration(minutes: minutes, locale: locale)
        }
    }

    static func limitSpoken(_ limit: DrivingLimit) -> String {
        switch limit {
        case .noLimit: CostsWords.noLimit
        case .minutes(let minutes): CostsWords.spokenDuration(minutes: minutes)
        }
    }

    // MARK: Rules

    /// Cancel never commits what is being typed. On the iPhone it closes an untouched draft and asks "Discard Changes?" when the draft was
    /// changed or a figure is typed (2.8, R12-6). On the Mac it never asks: a sheet's Cancel closes and discards, and Esc is Cancel (the
    /// confirmation, with a field holding the cursor and the system's dismiss action silent, was the trap: see `TripSettingsForm`).
    static func cancelAsks(hasChanges: Bool, typing: Bool) -> Bool {
        #if os(macOS)
        false
        #else
        hasChanges || typing
        #endif
    }

    /// The sheet holds against a swipe or a click outside while the draft has changes or a figure is typed: the iPhone only. On the Mac that
    /// hold also held the Esc key, which must be Cancel.
    static func holdsAgainstDismissal(hasChanges: Bool, typing: Bool) -> Bool {
        #if os(macOS)
        false
        #else
        hasChanges || typing
        #endif
    }

    /// What Done found as it committed the typed figures. The page closes whichever it is (a refused figure is not kept; the trip keeps the one it
    /// had), so this is for the tests and for any caller that wants the sentence.
    enum DoneStep: Equatable {
        /// Every figure being typed was taken: write the draft and close.
        case write
        /// The model refused this field's figure: the sheet stays, its sentence under it.
        case refused(Field, String)
        /// Custom is on show with no figure (chosen without one, or emptied in this very move, which the model clears back to Combined):
        /// the sheet stays, Custom stays shown and its field takes the cursor.
        case heldOnCustom
    }

    /// One typed figure through its setter: the model's answer, and whether the commit moved the basis off Custom (Custom on show before
    /// it, the model's basis not Custom after it).
    @MainActor static func commit(_ field: Field, _ text: String, to model: TripSettingsModel,
                                  customAsked: Bool) -> (result: PriceEntryResult, leftCustom: Bool) {
        let customShown = customAsked || model.values.basis == .custom
        let result = switch field {
        case .custom: model.setCustomMPG(text)
        case .yourPrice: model.setYourPrice(text)
        case .budget: model.setNightlyBudget(text)
        }
        return (result, field == .custom && customShown && model.values.basis != .custom)
    }

    /// Done: every figure still being typed (the fields' mirrors) is committed now, in the form's order, in the same action, never left to
    /// a focus change that may land after the write. The first that is refused or that leaves Custom holds the sheet; a Custom field no
    /// longer on show commits nothing. With nothing held, Custom still on show with no figure holds it too.
    @MainActor static func done(typed: [Field: String], customAsked: Bool, model: TripSettingsModel) -> DoneStep {
        for field in Field.allCases {
            guard let text = typed[field] else { continue }
            if field == .custom, !showsCustomField(asked: customAsked, basis: model.values.basis) { continue }
            let (result, leftCustom) = commit(field, text, to: model, customAsked: customAsked)
            if let message = result.message { return .refused(field, message) }
            if leftCustom { return .heldOnCustom }
        }
        return customAsked && model.values.basis != .custom ? .heldOnCustom : .write
    }

    /// Done, whole: the typed figures are committed (each the model refuses is not kept), then the draft is written. It never holds; the page
    /// closes the sheet after it.
    @MainActor static func finishDone(typed: [Field: String], customAsked: Bool, model: TripSettingsModel) {
        _ = done(typed: typed, customAsked: customAsked, model: model)
        model.done()
    }

    /// The Custom field shows only while Custom is chosen or being chosen (frames 16 and 17, as Summary); a commit from it while it is not
    /// on show (it went away under a half-typed figure when Combined was chosen) is dropped.
    static func showsCustomField(asked: Bool, basis: FuelBasis) -> Bool { asked || basis == .custom }

    /// The line under a field: a prompt first, a warning only after a refused commit. The Custom field, while Custom is
    /// asked, shows the model's sentence in the prompt's look; a figure he commits and the model refuses shows as the warning instead. Other
    /// fields only ever show a warning. A warning goes when the field's figure changes; the prompt does not.
    static func lines(_ field: Field, asked: String?, refusal: String?) -> (prompt: String?, warning: String?) {
        if refusal != nil { return (nil, refusal) }
        return (field == .custom ? asked : nil, nil)
    }

    // MARK: Rows

    /// A row that pushes its choices on the sheet's stack: its name, its current value and the house's one sign for a row that opens
    /// (`chevron.right`, footnote semibold, tertiary, hidden from VoiceOver), one button the row's full height and at least the platform's
    /// minimum target, with `hint` saying where it goes.
    func drillIn(_ title: String, value: String, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LabeledContent(title) {
                HStack(spacing: IterSpace.xs) {
                    Text(value)
                    Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(IterText.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: IterSize.hitTargetPlatform)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
    }

    /// A name over its lines, for text too long to sit beside it at 375 pt.
    func stacked(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.xs) {
            Text(title)
            ForEach(lines, id: \.self) { Text($0).font(IterFont.footnote).foregroundStyle(IterText.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}
