import IterCosts
import IterFeatures
import IterUI
import SwiftUI

/// The picker's first page (`VehicleRoute.add`, and `VehicleSheet`'s root for Add Vehicle): iOS's years, or the Mac's four pop-up buttons.
/// It reads the years when it appears.
struct VehiclePickerEntry: View {
    let picker: VehiclePickerModel
    /// The Mac: a trim already chosen on the fourth pop-up button (previews and tests).
    var trim: TrimRowValue.ID? = nil
    var onClose: (UUID?) -> Void

    var body: some View {
        Group {
            #if os(macOS)
            VehiclePickerMacPage(picker: picker, trim: trim, onClose: onClose)
            #else
            VehiclePickerPage(picker: picker, level: .year, opening: nil, onClose: onClose)
            #endif
        }
        .task { await picker.open() }
    }
}

/// The form a picker page pushes: the chosen trim's, filled in, or Enter Manually's, empty. Its Back leads to the page under it.
@MainActor private func pickedForm(_ make: @escaping @MainActor () -> VehicleFormModel?, onClose: @escaping (UUID?) -> Void) -> some View {
    MadeOnce(make) { VehicleFormPage(form: $0, isRoot: false, onClose: onClose) }
}

#if os(macOS)
/// The Mac's picker page (DESIGN 2.14): four pop-up buttons, Year, Make, Model and Trim, in that order and in Tab order, each enabled as
/// the model says (`isEnabled`); under them a spinner while a level is read, the one-line failure, or the chosen trim's full title over
/// its figures, so two trims whose figures are the same can be told apart when a pop-up's face is cut. Enter Manually is
/// a button of its own under them. Cancel and Next are the toolbar's; Next, and Enter Manually, push the form on the same stack.
struct VehiclePickerMacPage: View {
    typealias Level = VehiclePickerModel.Level

    let picker: VehiclePickerModel
    var onClose: (UUID?) -> Void
    /// The trim chosen on the fourth pop-up button, held until Next (the model's `choose(trim:)` makes the form).
    @State private var trim: TrimRowValue.ID?
    @State private var next: Next?

    enum Next: Hashable {
        case trim(TrimRowValue.ID)
        case manual
    }

    init(picker: VehiclePickerModel, trim: TrimRowValue.ID?, onClose: @escaping (UUID?) -> Void) {
        self.picker = picker
        self.onClose = onClose
        _trim = State(initialValue: trim)
    }

    private var chosen: TrimRowValue? { picker.trims.first { $0.id == trim } }

    var body: some View {
        Form {
            Section {
                Picker(selection: Binding(get: { picker.year }, set: { if let year = $0 { choose(.year(year)) } })) {
                    ForEach(picker.years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
                } label: { Text(Level.year.title) }
                .disabled(!picker.isEnabled(.year))
                Picker(selection: Binding(get: { picker.make }, set: { if let make = $0 { choose(.make(make)) } })) {
                    ForEach(picker.makes, id: \.self) { Text($0).tag(String?.some($0)) }
                } label: { Text(Level.make.title) }
                .disabled(!picker.isEnabled(.make))
                Picker(selection: Binding(get: { picker.model }, set: { if let model = $0 { choose(.model(model)) } })) {
                    ForEach(picker.models, id: \.self) { Text($0).tag(String?.some($0)) }
                } label: { Text(Level.model.title) }
                .disabled(!picker.isEnabled(.model))
                Picker(selection: $trim) {
                    ForEach(picker.trims) { Text($0.title).tag(TrimRowValue.ID?.some($0.id)) }
                } label: { Text(Level.trim.title) }
                .disabled(!picker.isEnabled(.trim))
            } footer: {
                VStack(alignment: .leading, spacing: IterSpace.xs) {
                    if picker.isLoading { ProgressView().controlSize(.small) }
                    if let failure = picker.failure { StatusLabel(role: .warning, title: failure) }
                    if let chosen {
                        Text(chosen.title).font(IterFont.footnote).foregroundStyle(IterText.primary).iterProbe("picker.chosen")
                        Text(chosen.detail).font(IterFont.footnote.monospacedDigit()).foregroundStyle(IterText.secondary)
                    }
                }
            }
            Section {
                Button(CostsWords.enterManually) { next = .manual }
            }
        }
        .formStyle(.grouped)
        .pickerStyle(.menu)
        .navigationTitle(picker.title)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(CostsWords.cancel, role: .cancel) { onClose(nil) }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(CostsWords.Garage.next) { if let chosen { next = .trim(chosen.id) } }.disabled(chosen == nil)
            }
        }
        .navigationDestination(item: $next) { next in
            pickedForm({ form(for: next) }, onClose: onClose)
        }
    }

    /// A choice on one of the first three pop-up buttons. A new choice drops the trim held for Next.
    private func choose(_ choice: VehiclePickerChoice) {
        trim = nil
        choice.apply(to: picker)
    }

    private func form(for next: Next) -> VehicleFormModel? {
        switch next {
        case .manual: picker.enterManually()
        case .trim(let id): picker.trims.first { $0.id == id }.map { picker.choose(trim: $0) }
        }
    }
}
#else
/// One level of the iOS picker (DESIGN 2.14), a page of whichever stack holds it: the level's title, its search field (the model's
/// `search`, which filters the level on top), Enter Manually first so it is one tap away at every level, then the level's rows. A row
/// pushes the next level, a trim row the form it fills, Enter Manually the empty form; each row reads its level ("Year, 2023", DESIGN 9).
/// The level being read shows a spinner, or the one-line failure. Cancel on every level, beside Back.
///
/// The model stands on one level while the stack holds a page per level, and a host may own the stack. So each page brings the model to
/// itself when it appears (`back(to:)`, which undoes the choices of the pages popped above it) and then makes the choice that opened it,
/// once.
struct VehiclePickerPage: View {
    typealias Level = VehiclePickerModel.Level

    @Bindable var picker: VehiclePickerModel
    var level: Level
    /// The choice on the page below that opened this one; nil for the years.
    var opening: VehiclePickerChoice?
    var onClose: (UUID?) -> Void

    var body: some View {
        List {
            Section {
                NavigationLink(CostsWords.enterManually) {
                    pickedForm({ picker.enterManually() }, onClose: onClose)
                }
            }
            Section {
                if picker.level == level {
                    if picker.isLoading { ProgressView().frame(maxWidth: .infinity) }
                    if let failure = picker.failure { StatusLabel(role: .warning, title: failure) }
                }
                rows
            }
        }
        .navigationTitle(level.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $picker.search)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(CostsWords.cancel, role: .cancel) { onClose(nil) }
            }
        }
        .onAppear {
            picker.back(to: level)
            if let opening, !opening.isMade(on: picker) { opening.apply(to: picker) }
        }
    }

    @ViewBuilder private var rows: some View {
        switch level {
        case .year: ForEach(picker.years, id: \.self) { link(String($0), opening: .year($0)) }
        case .make: ForEach(picker.makes, id: \.self) { link($0, opening: .make($0)) }
        case .model: ForEach(picker.models, id: \.self) { link($0, opening: .model($0)) }
        case .trim:
            ForEach(picker.trims) { trim in
                NavigationLink {
                    pickedForm({ picker.choose(trim: trim) }, onClose: onClose)
                } label: {
                    VStack(alignment: .leading, spacing: IterSpace.xs) {
                        Text(trim.title).font(IterFont.body)
                        Text(trim.detail).font(IterFont.subheadline.monospacedDigit()).foregroundStyle(IterText.secondary)
                    }
                }
                .accessibilityLabel(trim.spoken)
            }
        }
    }

    /// A row of the first three levels. Its page is built with the row and makes its choice only when it appears.
    private func link(_ title: String, opening choice: VehiclePickerChoice) -> some View {
        NavigationLink {
            VehiclePickerPage(picker: picker, level: choice.opens, opening: choice, onClose: onClose)
        } label: {
            Text(title)
        }
        .accessibilityLabel(level.spoken(title))
    }
}
#endif

#Preview("Picker: the first page") {
    VehicleSheet(picker: GarageSamples.picker(), onClose: { _ in })
}

#Preview("Picker: 2023 chosen") {
    let picker = GarageSamples.picker()
    VehicleSheet(picker: picker, onClose: { _ in }).task { await GarageSamples.walk(picker, to: .make) }
}

#Preview("Picker: the 2023 Toyota chosen") {
    let picker = GarageSamples.picker()
    VehicleSheet(picker: picker, onClose: { _ in }).task { await GarageSamples.walk(picker, to: .model) }
}

#Preview("Picker: the 2023 Camry LE/SE's trims, 45724 chosen") {
    let picker = GarageSamples.picker()
    VehicleSheet(picker: picker, trim: GarageSamples.camry.epaID, onClose: { _ in }).task { await GarageSamples.walk(picker, to: .trim) }
}

#Preview("Picker: the vehicle data cannot be read") {
    VehicleSheet(picker: GarageSamples.picker(GarageSamples.unreadableCatalog()), onClose: { _ in })
}

#Preview("Picker: pushed on a sheet's stack") {
    NavigationStack(path: .constant([VehicleRoute.add])) {
        Color.clear.vehicleRoutes(picker: { GarageSamples.picker() }, form: { _ in nil }, onClose: { _ in })
    }
}
