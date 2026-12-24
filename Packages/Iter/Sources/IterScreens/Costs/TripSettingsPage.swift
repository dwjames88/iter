import IterCosts
import IterFeatures
import IterModel
import IterUI
import SwiftUI

/// The sheet's page: the form, its title, Cancel and Done. Apart from `TripSettingsForm` so a reference can draw it whole without the
/// navigation stack, whose toolbar an offscreen window does not draw. Its rules and section order are in `TripSettingsRules.swift`.
struct TripSettingsPage: View {
    let model: TripSettingsModel
    var onOpenStartPlaces: () -> Void
    var onOpenDayStarts: () -> Void
    var onOpenVehicles: () -> Void
    /// The Fuel range check's "Needs the vehicle's tank size" row: pushes that vehicle's form. nil: the row only says so.
    var onEditVehicle: ((UUID) -> Void)?
    /// The Route section (R12-1): only where the host's routing uses its two switches.
    var showsRoute: Bool
    /// "Drive into a new area" is drawn: stored but not placed until the scheduler acts on it (2.13), so hidden by default.
    var showsDriveIntoNewArea: Bool
    /// A figure is typed and not yet committed: the form holds the swipe while it is.
    @Binding var typing: Bool
    /// Closes the sheet. The form reads the system's dismiss action ABOVE its navigation stack and gives it here: read inside the stack, on
    /// the Mac, the action did nothing (found by real input: Cancel and Done never closed the sheet; only a key the system took itself did).
    var onClose: () -> Void
    @State private var refused: Refusals
    /// What each field has typed and not committed, mirrored by the field (`InlineValueField(…, typed:)`), so Done commits it itself.
    @State private var typed: [Field: String] = [:]
    @State private var confirmingDiscard = false
    /// Custom was chosen with no figure: the model's sentence, shown under the Custom field in the prompt's look until a figure is taken.
    @State private var customAsked: String?
    @FocusState private var customFocus: Bool
    @Environment(\.locale) private var locale
    @Environment(\.rendersFieldsAsText) private var rendersAsText

    /// `onOpenStartPlaces`, `onOpenDayStarts`, `onOpenVehicles`: the three drill-in rows, which push their level on the sheet's stack.
    /// `refused` is for previews and references: the sentences the model gave for entries it refused.
    init(model: TripSettingsModel, onOpenStartPlaces: @escaping () -> Void = {}, onOpenDayStarts: @escaping () -> Void = {},
         onOpenVehicles: @escaping () -> Void = {}, onEditVehicle: ((UUID) -> Void)? = nil, showsRoute: Bool = false,
         showsDriveIntoNewArea: Bool = false, typing: Binding<Bool> = .constant(false), onClose: @escaping () -> Void = {},
         refused: Refusals = Refusals()) {
        self.model = model
        self.showsDriveIntoNewArea = showsDriveIntoNewArea
        self.onOpenStartPlaces = onOpenStartPlaces
        self.onOpenDayStarts = onOpenDayStarts
        self.onOpenVehicles = onOpenVehicles
        self.onEditVehicle = onEditVehicle
        self.showsRoute = showsRoute
        _typing = typing
        self.onClose = onClose
        _refused = State(initialValue: refused)
    }

    /// DESIGN 2.13: Days, 1 to 60.
    private static let days = 1...60

    var body: some View {
        let v = model.values
        Form {
            ForEach(Self.sectionOrder, id: \.self) { section($0, v) }
        }
        .formStyle(.grouped)
        .navigationTitle(CostsWords.tripSettings)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(CostsWords.cancel, role: .cancel) { cancel() }
                    .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(CostsWords.done) { done() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!v.canFinish)
            }
        }
        .confirmationDialog(CostsWords.discardChangesTitle, isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button(CostsWords.discardChanges, role: .destructive) { close { model.cancel() } }
            Button(CostsWords.keepEditing, role: .cancel) {}
        }
        .onChange(of: typed) { _, now in typing = !now.isEmpty }
    }

    // MARK: Sections

    @ViewBuilder private func section(_ section: SettingsSection, _ v: TripSettingsValues) -> some View {
        switch section {
        case .trip: tripSection(v)
        case .eachDay:
            eachDaySection(v)
            // Route sits under Each day (2.13), and only where the host's routing uses its two switches (R12-1).
            if showsRoute { routeSection(v) }
        case .vehicle: vehicleSection(v)
        case .lodging:
            Section(CostsWords.lodging) { field(v.nightlyBudget, .budget) }
        case .shownIn:
            Section {
                LabeledContent(CostsWords.unitsRow, value: v.unitsText).iterProbe("settings.units")
                LabeledContent(CostsWords.timeFormatRow, value: v.timeFormatText).iterProbe("settings.timeFormat")
                stacked(CostsWords.timeZonesRow, [v.timeZonesNote]).iterProbe("settings.timeZones")
            } header: {
                Text(CostsWords.shownInSection)
            } footer: {
                Text(CostsWords.changeInSettings)
            }
        }
    }

    @ViewBuilder private func tripSection(_ v: TripSettingsValues) -> some View {
        Section(CostsWords.tripSection) {
            LabeledContent(CostsWords.nameRow) {
                if rendersAsText {
                    Text(v.name)
                } else {
                    TextField(CostsWords.nameRow, text: Binding(get: { v.name }, set: { model.setName($0) }))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                }
            }
            .iterProbe("settings.name")
            DatePicker(CostsWords.startDateRow, selection: SettingsClock.date(of: v.startDay) { model.setStartDay($0) }, displayedComponents: .date)
                .datePickerStyle(.compact)
                .environment(\.timeZone, SettingsClock.utc)
                .iterProbe("settings.startDate")
            Stepper(value: Binding(get: { v.dayCount }, set: { model.setDayCount($0) }), in: Self.days) {
                LabeledContent(CostsWords.daysRow) { Text(v.dayCount, format: .number).monospacedDigit() }
            }
            .iterProbe("settings.days")
            if let warning = v.stopsMovedWarning { StatusLabel(role: .warning, title: warning).iterProbe("settings.daysWarning") }
            drillIn(CostsWords.startPlaceRow, value: v.startPlaceText, hint: CostsWords.opensStartPlaces, action: onOpenStartPlaces)
                .iterProbe("settings.startPlace")
            Picker(CostsWords.folderRow, selection: Binding(get: { v.folderID }, set: { model.setFolder($0) })) {
                ForEach(v.folders) { folder in Text(folder.name).tag(folder.id) }
            }
            .iterProbe("settings.folder")
        }
    }

    @ViewBuilder private func eachDaySection(_ v: TripSettingsValues) -> some View {
        Section(CostsWords.eachDaySection) {
            DatePicker(CostsWords.dayStartRow, selection: SettingsClock.date(of: v.dayStart) { model.setDayStart($0) },
                       displayedComponents: .hourAndMinute)
                .datePickerStyle(.compact)
                .environment(\.timeZone, SettingsClock.utc)
                .iterProbe("settings.dayStart")
            drillIn(CostsWords.differentStartRow, value: v.overridesSummary, hint: CostsWords.opensDayStarts,
                    action: onOpenDayStarts).iterProbe("settings.differentStart")
            SwitchedTimeRow(title: CostsWords.latestArrivalRow, time: v.latestArrivalOn ? v.latestArrival : nil, whenOff: nil,
                            turn: { model.setLatestArrivalOn($0) }, set: { model.setLatestArrival($0) })
                .environment(\.iterProbePrefix, "settings.latestArrival.")
                .iterProbe("settings.latestArrival")
            drivingLimit(v.drivingLimit).iterProbe("settings.drivingLimit")
            // Hidden, the row draws nothing and the draft's value is never changed, so Done writes nothing for it.
            if showsDriveIntoNewArea {
                ChoiceRow(title: CostsWords.newAreaRow) {
                    Picker(CostsWords.newAreaRow, selection: Binding(get: { v.transferTimingDefault }, set: { model.setTransferTimingDefault($0) })) {
                        ForEach(TransferTiming.allCases, id: \.self) { Text(CostsWords.transferTiming($0)).tag($0) }
                    }
                }
                .iterProbe("settings.newArea")
            }
        }
    }

    @ViewBuilder private func vehicleSection(_ v: TripSettingsValues) -> some View {
        Section(CostsWords.vehicleSection) {
            drillIn(CostsWords.vehicleRow, value: v.vehicleText, hint: CostsWords.opensVehicles, action: onOpenVehicles)
                .iterProbe("settings.vehicle")
            if !v.economy.isEmpty {
                ChoiceRow(title: CostsWords.economyRow) {
                    Picker(CostsWords.economyRow, selection: Binding(get: { customAsked != nil ? .custom : v.basis }, set: { choose($0) })) {
                        ForEach(v.economy) { Text($0.segmentTitle).tag($0.basis) }
                    }
                }
                .iterProbe("settings.economy")
                if Self.showsCustomField(asked: customAsked != nil, basis: v.basis) { field(v.customEconomy, .custom) }
                if let note = v.phevNote {
                    Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary).iterProbe("settings.phevNote")
                }
            }
            if let range = v.fuelRange { fuelRangeRows(range) }
            if let grade = v.fuelGrade {
                if v.fuelGrades.count > 1 {
                    ChoiceRow(title: CostsWords.fuelGrade) {
                        Picker(CostsWords.fuelGrade, selection: Binding(get: { grade }, set: { model.setFuelGrade($0) })) {
                            ForEach(v.fuelGrades, id: \.self) { Text(CostsText.gradeName($0)).tag($0) }
                        }
                    }
                    .iterProbe("settings.grade")
                } else {
                    LabeledContent(CostsWords.fuelGrade, value: CostsText.gradeName(grade)).iterProbe("settings.grade")
                }
            }
            field(v.yourPrice, .yourPrice, onUseAverages: { model.clearYourPrice() }, onUseSuggestion: { model.useLastPrice() })
            if !v.regionalRows.isEmpty { stacked(CostsWords.regionalAveragesRow, v.regionalRows).iterProbe("settings.regional") }
        }
    }

    // MARK: Rows

    /// A field the model may refuse: its warning stays under it until a figure is taken, or until its figure or unit changes another way
    /// (Use Averages, Undo, a vehicle of another kind). The Custom field's prompt, while Custom is asked, is not a warning and stays.
    /// What is typed is mirrored to `typed` for Done.
    private func field(_ value: PriceFieldValue, _ field: Field, onUseAverages: (() -> Void)? = nil,
                       onUseSuggestion: (() -> Void)? = nil) -> some View {
        let lines = Self.lines(field, asked: customAsked, refusal: refused[keyPath: field.refusal])
        return InlineValueField(value, onCommit: { take(field, $0) }, onUseAverages: onUseAverages, errorMessage: lines.warning,
                                onUseSuggestion: onUseSuggestion, focus: field == .custom ? $customFocus : nil, guidance: lines.prompt,
                                typed: $typed[field], escapeReverts: false)
            .onChange(of: value.text) { refused[keyPath: field.refusal] = nil }
            .onChange(of: value.unit) { refused[keyPath: field.refusal] = nil }
            .environment(\.iterProbePrefix, "settings.\(field.probe).")
            .iterProbe("settings.\(field.probe)")
    }

    /// 2.13's stepper over the half hours and "No limit", each step written as the Day pane writes a duration.
    private func drivingLimit(_ limit: DrivingLimit) -> some View {
        let steps = TripSettingsModel.drivingLimits
        return Stepper(value: Binding(get: { steps.firstIndex(of: limit) ?? 0 }, set: { model.setDrivingLimit(steps[$0]) }),
                       in: 0...(steps.count - 1)) {
            LabeledContent(CostsWords.drivingLimitRow) { Text(Self.limitText(limit, locale: locale)).monospacedDigit() }
        }
        .accessibilityLabel(CostsWords.drivingLimitRow)
        .accessibilityValue(Self.limitSpoken(limit))
    }

    // MARK: Actions

    /// Custom with no figure is refused by the model (its figure is the field's to give): the field shows with the model's sentence as its
    /// prompt and takes the cursor, Custom shown chosen meanwhile. Combined or Highway puts it away, and a figure half-typed in it is dropped
    /// with it.
    private func choose(_ basis: FuelBasis) {
        customAsked = model.setBasis(basis).message
        refused.custom = nil
        if basis != .custom { typed[.custom] = nil }
        if customAsked != nil { customFocus = true }
    }

    /// A field's own commit (focus leaving it, Return, going off screen): its sentence under it, or none. A Custom field no longer on show
    /// commits nothing.
    private func take(_ field: Field, _ text: String) {
        if field == .custom, !Self.showsCustomField(asked: customAsked != nil, basis: model.values.basis) { return }
        let message = Self.commit(field, text, to: model, customAsked: customAsked != nil).result.message
        refused[keyPath: field.refusal] = message
        // A Custom figure taken makes Custom the basis: the field stays because it is chosen, no longer because it is asked.
        if field == .custom, message == nil { customAsked = nil }
    }

    /// Done commits every figure being typed in this action, keeps what the model took, and closes. A figure the model refuses is not kept (the
    /// trip keeps the one it had, which is no price when it had none) and never holds the sheet; Custom chosen with no figure leaves the basis
    /// as it was. Nothing a person typed may leave the sheet with no way out.
    private func done() {
        Self.finishDone(typed: typed, customAsked: customAsked != nil, model: model)
        onClose()
    }

    /// Cancel commits nothing and closes, dropping the draft. On the iPhone it asks first when the draft was changed or a figure is typed
    /// (2.8, R12-6); on the Mac a sheet's Cancel never asks (`cancelAsks`).
    private func cancel() {
        if Self.cancelAsks(hasChanges: model.hasChanges, typing: !typed.isEmpty) {
            confirmingDiscard = true
        } else {
            close { model.cancel() }
        }
    }

    private func close(_ finish: () -> Void) {
        finish()
        onClose()
    }
}
