import IterCosts
import IterFeatures
import IterUI
import SwiftUI

/// The form as a page of a stack, in every hosting (DESIGN 2.14, 2.8): the model's title ("Vehicle"), its confirm word (Add, or Save
/// for a saved vehicle) in the confirmation placement, and in the cancellation placement Cancel at a sheet's root or, pushed, nothing
/// but the stack's own Back. Leaving is the same in both hostings: with nothing changed it leaves at once; with a change it asks
/// "Discard Changes?" first, a pushed form's Back is replaced by one that asks, and the sheet cannot be swiped away meanwhile. Discard
/// Changes ends the flow as Cancel does: `onClose(nil)`. A Save the model accepts closes the form: `onClose` with the vehicle's id.
/// Delete Vehicle, at the foot of a saved vehicle's form: `onClose(nil)`, with no question. The page pops nothing itself.
struct VehicleFormPage: View {
    let form: VehicleFormModel
    /// The root of `VehicleSheet`'s own stack (Edit Vehicle there), which has Cancel; otherwise pushed.
    var isRoot: Bool
    var onClose: (UUID?) -> Void
    @State private var confirming = false

    var body: some View {
        VehicleFormContent(form: form, onDelete: { [form, onClose] in Self.delete(form, onClose: onClose) })
            .navigationTitle(form.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationBarBackButtonHidden(!isRoot && form.hasChanges)
            .interactiveDismissDisabled(form.hasChanges)
            .toolbar {
                if isRoot {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(CostsWords.cancel, role: .cancel, action: leave)
                    }
                } else if form.hasChanges {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(CostsWords.Garage.back, systemImage: "chevron.backward", action: leave)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(form.confirmTitle) { Self.save(form, onClose: onClose) }.disabled(!form.canSave)
                }
            }
            .vehicleDiscardConfirmation(isPresented: $confirming) { onClose(nil) }
            .task(id: ObjectIdentifier(form)) { await form.open() }
    }

    private func leave() {
        if form.hasChanges { confirming = true } else { onClose(nil) }
    }

    /// Add or Save: the form closes whenever the model's `save()` says true, a Save with nothing to write included, so a form is never
    /// left open on figures an Undo has since taken back. A Save the model refuses leaves the form open.
    static func save(_ form: VehicleFormModel, onClose: (UUID?) -> Void) {
        if form.save() { onClose(form.vehicleID) }
    }

    /// Delete Vehicle: the model's delete, at once and as one undo step, then the form closes as Cancel closes it, `onClose(nil)`. No
    /// question first, as deleting a trip or removing a stop asks none; Undo brings the vehicle back with its default flag and its
    /// place. Figures typed and not saved go with it, without "Discard Changes?": he has just said the vehicle goes.
    static func delete(_ form: VehicleFormModel, onClose: (UUID?) -> Void) {
        form.delete()
        onClose(nil)
    }
}

/// The vehicle form (DESIGN 2.14, frame 18), the same in every hosting: Name, Kind, Fuel grade; "Fuel economy", its figures (City,
/// Highway and Combined mpg, or an electric vehicle's kWh per 100 mi and range, which a plug-in hybrid shows read-only, being costed on
/// gas) and the EPA footer; Tank and Default vehicle; and for a saved vehicle, set apart at the foot, Delete Vehicle. Every rule is the
/// model's: which rows show (`shows`), which take typing (`isEditable`), the refusal in a field's own row (`message`), "EPA 32" and Reset
/// (`epaHint`, `reset`), what the Default switch shows and whether it takes a tap (`isDefault`, `isDefaultLocked`), whether Delete
/// Vehicle is offered (`canDelete`). What is typed is never altered here. A grouped `Form`; its host adds the title and the buttons.
struct VehicleFormContent: View {
    typealias Field = VehicleFormModel.Field

    @Bindable var form: VehicleFormModel
    /// What the page does on Delete Vehicle (`VehicleFormPage.delete`); the button shows only while the model offers it.
    var onDelete: () -> Void
    /// Whether this build knows the vehicle's kind. WAITING ON the saved-data step, which keeps a stored kind this build does not know
    /// (an unknown stored value is kept, never erased) and will say so in the form model; until then every kind is known and this stays
    /// true. False holds the Default switch disabled until he picks a kind. When the model has the fact, it replaces this parameter.
    var kindIsKnown: Bool = true
    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case name
        case figure(Field)
    }

    /// The figure section's rows in 2.14's order; the model says which show.
    private static let figures: [Field] = [.city, .highway, .combined, .kWhPer100Miles, .rangeMiles]

    private var shownFigures: [Field] { Self.figures.filter { form.shows($0) } }

    var body: some View {
        Form {
            Section {
                EntryRow(CostsWords.Garage.name) {
                    FormEntry(title: CostsWords.Garage.name, text: $form.name).focused($focus, equals: .name)
                }
                Picker(selection: $form.kind) {
                    ForEach(Vehicle.Kind.allCases, id: \.self) { Text(CostsWords.Garage.kindName($0)).tag($0) }
                } label: { Text(CostsWords.Garage.kind) }
                if !form.gradeOptions.isEmpty {
                    Picker(selection: $form.fuelGrade) {
                        ForEach(form.gradeOptions, id: \.self) { Text(CostsText.gradeName($0)).tag($0) }
                    } label: { Text(CostsWords.fuelGrade) }
                }
            }
            #if os(iOS)
            // DESIGN's frame 18 draws Kind and Fuel grade as rows that drill in; every iOS hosting has a stack.
            .pickerStyle(.navigationLink)
            #endif
            Section {
                ForEach(shownFigures, id: \.self) { figureRow($0) }
            } header: {
                Text(CostsWords.Garage.fuelEconomy)
            } footer: {
                VStack(alignment: .leading, spacing: IterSpace.xs) {
                    if let footer = form.economyFooter { Text(footer) }
                    if let note = form.phevNote { Text(note) }
                }
            }
            Section {
                figureRow(.tankGallons)
                // The model's shown value, written by Add or Save and dropped by Cancel. On the default vehicle, and on the Garage's
                // first, it shows on and takes no tap: the default moves only by turning another vehicle's on.
                Toggle(CostsWords.Garage.defaultVehicle, isOn: $form.isDefault)
                    .disabled(!Self.defaultSwitchTakesATap(isDefaultLocked: form.isDefaultLocked, kindIsKnown: kindIsKnown))
                    .iterProbe("form.default")
            }
            if form.canDelete {
                // Set apart, in a section of its own at the foot.
                Section {
                    // The system's red on the text, bordered and not filled, last on the form, as Remove from Trip is on a stop's card; the red is
                    // said outright because a render that is not a live window does not apply the destructive role's.
                    Button(role: .destructive, action: onDelete) {
                        Label(CostsWords.deleteVehicle, systemImage: "trash").foregroundStyle(Color.red)
                    }
                        .labelStyle(.titleAndIcon)
                        .buttonStyle(.bordered)
                        // Content, as Add Vehicle and Reset are: a 44 [28] target on both platforms (`hitTargetPlatform`).
                        .controlSize(.large)
                        .iterProbe("form.delete")
                }
                .listRowBackground(Color.clear)
            }
        }
        .formStyle(.grouped)
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(CostsWords.done) { focus = nil }
            }
        }
        #endif
    }

    /// The Default switch takes a tap unless the model locks it (the default vehicle, or the first in an empty Garage: it shows on, and
    /// is disabled) or the vehicle's kind is unknown, until he picks one.
    static func defaultSwitchTakesATap(isDefaultLocked: Bool, kindIsKnown: Bool) -> Bool { !isDefaultLocked && kindIsKnown }

    /// A figure: its label, the field and its unit; under them, in the same row, the refusal and then "EPA 32" with Reset. A read-only
    /// figure (a plug-in hybrid's kWh and range) is text in secondary ink, read as one element.
    private func figureRow(_ field: Field) -> some View {
        let editable = form.isEditable(field)
        return EntryRow(field.title, labelsEntry: editable) {
            VStack(alignment: .trailing, spacing: IterSpace.xs) {
                HStack(alignment: .firstTextBaseline, spacing: IterSpace.xs) {
                    if editable {
                        FormEntry(title: field.title, text: text(field), prompt: field.prompt, field: field)
                            .focused($focus, equals: .figure(field))
                    } else {
                        Text(text(field).wrappedValue).monospacedDigit().foregroundStyle(IterText.secondary)
                    }
                    if let unit = field.unit { Text(unit).foregroundStyle(IterText.secondary) }
                }
                .iterProbe("form.entry.\(field)")
                if let message = form.message(for: field) {
                    StatusLabel(role: .warning, title: message).iterProbe("form.message.\(field)")
                }
                if let hint = form.epaHint(for: field) {
                    HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                        Text(hint).font(IterFont.footnote.monospacedDigit()).foregroundStyle(IterText.secondary)
                        Button(CostsWords.Garage.reset) { form.reset(field) }
                            .buttonStyle(.bordered)
                            // Content, as Add Vehicle and the kit's Use Averages are: a 44 [28] target on both platforms, as
                            // every tappable thing is (`hitTargetPlatform`).
                            .controlSize(.large)
                            .iterProbe("form.reset.\(field)")
                    }
                }
            }
        }
        .accessibilityElement(children: editable ? .contain : .combine)
        .iterProbe("form.row.\(field)")
    }

    private func text(_ field: Field) -> Binding<String> {
        switch field {
        case .city: $form.city
        case .highway: $form.highway
        case .combined: $form.combined
        case .kWhPer100Miles: $form.kWhPer100Miles
        case .rangeMiles: $form.rangeMiles
        case .tankGallons: $form.tankGallons
        }
    }
}

/// A form row of a label and what it holds: side by side, sharing their first baseline, the entry trailing; from `accessibility1` the label
/// over the entry, so neither is squeezed (DESIGN 9: rows grow, nothing truncates). A field named by the label hides the drawn label from
/// VoiceOver, so the name is read once.
private struct EntryRow<Content: View>: View {
    var label: String
    var labelsEntry: Bool
    var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ label: String, labelsEntry: Bool = true, @ViewBuilder content: () -> Content) {
        self.label = label
        self.labelsEntry = labelsEntry
        self.content = content()
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: IterSpace.xs) {
                title
                content
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                title
                Spacer(minLength: 0)
                content
            }
        }
    }

    private var title: some View { Text(label).accessibilityHidden(labelsEntry).iterProbe("form.label.\(label)") }
}

/// A text field, trailing, a figure's in tabular digits and with the keyboard its figure takes on iOS (a number pad for whole figures, a
/// decimal pad for tenths). Snapshot renders draw it as text (the harness flag), so the pixels do not depend on a text engine's timing.
private struct FormEntry: View {
    var title: String
    @Binding var text: String
    var prompt: String? = nil
    /// The figure it holds; nil for the name.
    var field: VehicleFormModel.Field? = nil

    @Environment(\.rendersFieldsAsText) private var rendersAsText

    var body: some View {
        Group {
            if rendersAsText {
                Text(text.isEmpty ? prompt ?? "" : text)
                    .foregroundStyle(text.isEmpty ? IterText.tertiary : IterText.primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                TextField(title, text: $text, prompt: prompt.map { Text($0) })
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .keyboardType(field.map { $0.places == 0 ? .numberPad : .decimalPad } ?? .default)
                    #endif
            }
        }
        .font(field == nil ? IterFont.body : IterFont.body.monospacedDigit())
    }
}

#Preview("Form: the 2023 Camry LE/SE, picked") {
    VehicleSheet(form: GarageSamples.form(GarageSamples.camry), onClose: { _ in })
}

#Preview("Form: Edit Vehicle pushed on a sheet's stack") {
    NavigationStack(path: .constant([VehicleRoute.edit(UUID())])) {
        Color.clear.vehicleRoutes(picker: { nil }, form: { _ in GarageSamples.editing(GarageSamples.camry.vehicle()) }, onClose: { _ in })
    }
}

#Preview("Form: Combined changed to 30, EPA 32 and Reset") {
    VehicleSheet(form: GarageSamples.editing(GarageSamples.overriddenCamry), onClose: { _ in })
}

#Preview("Form: an electric vehicle") {
    VehicleSheet(form: GarageSamples.form(GarageSamples.tesla, store: GarageSamples.store(GarageSamples.camryGarage())), onClose: { _ in })
}

#Preview("Form: a plug-in hybrid") {
    VehicleSheet(form: GarageSamples.form(GarageSamples.priusPrime, store: GarageSamples.store(GarageSamples.camryGarage())),
                 onClose: { _ in })
}

#Preview("Form: two figures refused") {
    VehicleSheet(form: GarageSamples.refused(), onClose: { _ in })
}
