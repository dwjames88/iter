import IterCosts
import IterFeatures
import IterUI
import SwiftUI

/// The Garage as a whole screen (DESIGN 2.14, frame 18): the Mac's Settings pane, and the render switch. Its sections are
/// `GarageSections`; with no vehicle it is the empty state alone. The host draws the bar and opens the vehicle pages for `onAdd` and
/// `onEdit` (`VehicleSheet`, or `VehicleRoute` on a stack that is already a sheet's). Content, never glass.
///
/// A row opens its vehicle on one click or tap, on the Mac as on iPhone (DESIGN 2.14: "a tap on a row opens that vehicle's form"), and
/// shows that it opens: a trailing chevron. The Mac's list also keeps the keyboard's way: the arrow keys select a row, Return opens it,
/// the Delete key deletes it; Control-click offers Edit Vehicle, Set Default Vehicle and Delete. iPhone: swipe for Delete and Edit
/// Vehicle; a long press for the menu. The vehicle's form holds the same two, visible and worded: the "Default vehicle" switch and Delete Vehicle.
public struct GarageView: View {
    let model: GarageModel
    var onAdd: () -> Void
    var onEdit: (UUID) -> Void
    @State private var selection: UUID?

    public init(model: GarageModel, onAdd: @escaping () -> Void, onEdit: @escaping (UUID) -> Void) {
        self.init(model: model, selection: nil, onAdd: onAdd, onEdit: onEdit)
    }

    /// With a row already selected (the Mac): previews and tests.
    init(model: GarageModel, selection: UUID?, onAdd: @escaping () -> Void, onEdit: @escaping (UUID) -> Void) {
        self.model = model
        self.onAdd = onAdd
        self.onEdit = onEdit
        _selection = State(initialValue: selection)
    }

    public var body: some View {
        Group {
            if model.isEmpty {
                GarageEmptyState(onAdd: onAdd)
            } else {
                list
            }
        }
        .navigationTitle(CostsWords.Garage.title)
    }

    #if os(macOS)
    private var list: some View {
        List(selection: $selection) {
            GarageSections(model: model, onAdd: onAdd, onEdit: onEdit, isPlated: true)
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .environment(\.isOnGlass, true)   // the rows' and the foot's text is the system's labels, as in the other tabs' forms (`IterText`), not First Light's inks
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first, let row = model.rows.first(where: { $0.id == id }) {
                Button(CostsWords.editVehicle) { onEdit(id) }
                Button(CostsWords.setDefaultVehicle) { model.setDefault(id) }.disabled(row.isDefault)
                Divider()
                Button(CostsWords.Garage.delete, role: .destructive) { model.delete(id) }
            }
        } primaryAction: { ids in
            if let id = ids.first { onEdit(id) }
        }
        .onDeleteCommand { if let selection { model.delete(selection) } }
    }
    #else
    private var list: some View {
        List { GarageSections(model: model, onAdd: onAdd, onEdit: onEdit) }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
    }
    #endif
}

/// The Garage's sections, for inside any `List` or `Form`: the iOS Settings section, and `GarageView`'s list. One row per vehicle, its name
/// over its figures, a checkmark on the default (with its word on the Mac); then a labelled Add Vehicle, the EPA credit and the data file's date. With no vehicle,
/// the empty state in a section of its own. Every word and figure is the model's.
///
/// `header` is the heading of the first section, in the list's own heading style: the iPhone's and iPad's Settings pass "Garage", because
/// their list holds other sections and the vehicle card and Add Vehicle under no heading did not say what they were. The Mac's Garage tab
/// passes none (`GarageView`): its window already says Garage, and a second title would repeat it.
public struct GarageSections: View {
    let model: GarageModel
    var header: String?
    var onAdd: () -> Void
    var onEdit: (UUID) -> Void
    #if os(macOS)
    /// The Garage tab's: the rows stand on one grey plate. Off for a form, which draws its own box.
    var isPlated = false

    init(model: GarageModel, onAdd: @escaping () -> Void, onEdit: @escaping (UUID) -> Void, isPlated: Bool) {
        self.init(model: model, onAdd: onAdd, onEdit: onEdit)
        self.isPlated = isPlated
    }
    #endif

    public init(model: GarageModel, header: String? = nil, onAdd: @escaping () -> Void, onEdit: @escaping (UUID) -> Void) {
        self.model = model
        self.header = header
        self.onAdd = onAdd
        self.onEdit = onEdit
    }

    /// The first section, with the heading when the host gave one. With none the section has no header at all, not an empty one.
    @ViewBuilder private func first<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if let header {
            Section { content() } header: { Text(header).iterProbe("garage.header") }
        } else {
            Section { content() }
        }
    }

    public var body: some View {
        if model.isEmpty {
            first { GarageEmptyState(onAdd: onAdd) }
        } else {
            first {
                ForEach(model.rows) { row in
                    GarageRowView(row: row) { onEdit(row.id) }
                        .tag(row.id)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(CostsWords.Garage.delete, systemImage: "trash", role: .destructive) { model.delete(row.id) }
                            Button(CostsWords.editVehicle, systemImage: "pencil") { onEdit(row.id) }
                        }
                        #if os(macOS)
                        .padding(.vertical, isPlated ? IterSpace.xs : 0)
                        .listRowBackground(isPlated ? GaragePlate(roundsTop: row.id == model.rows.first?.id, roundsBottom: row.id == model.rows.last?.id) : nil)
                        #else
                        .contextMenu {
                            Button(CostsWords.editVehicle, systemImage: "pencil") { onEdit(row.id) }
                            Button(CostsWords.setDefaultVehicle, systemImage: "checkmark.circle") { model.setDefault(row.id) }
                                .disabled(row.isDefault)
                            Divider()
                            Button(CostsWords.Garage.delete, systemImage: "trash", role: .destructive) { model.delete(row.id) }
                        }
                        #endif
                }
            }
            Section {
                GarageAddButton(onAdd: onAdd)
                VStack(alignment: .leading, spacing: IterSpace.xs) {
                    ForEach(model.foot, id: \.self) { Text($0) }
                }
                .font(IterFont.footnote)
                .foregroundStyle(IterText.secondary)
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }
}

#if os(macOS)
/// One row's slice of the grey plate under the Mac Garage tab's vehicles, as the General tab's grouped form has it: 12 at the corners, rounded on
/// the first row and the last, so the rows are one box. The fill is the system's own and not made opaque: the list draws a selected row's
/// highlight under this background, and an opaque one hides it. The ground here is the Settings window's, never the map or glass.
struct GaragePlate: View {
    var roundsTop: Bool
    var roundsBottom: Bool

    var body: some View {
        let top = roundsTop ? IterRadius.module : 0, bottom = roundsBottom ? IterRadius.module : 0
        UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
            .fill(.fill.tertiary)
    }
}
#endif

/// 2.14 States: no vehicles, the two sentences, and Add Vehicle when there is one to offer. The Garage's and Trip Settings' chooser's (one
/// empty state; the chooser passes nil when its host gives no vehicle form).
struct GarageEmptyState: View {
    var onAdd: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(CostsWords.noVehicles, systemImage: "car")
        } description: {
            Text(CostsWords.noVehiclesDetail)
        } actions: {
            if let onAdd { GarageAddButton(onAdd: onAdd) }
        }
    }
}

/// Add Vehicle: the plus and the words, never a bare plus (2.14). Content, so the kit's large size: a 44 [28] target. The Garage's and
/// the chooser's; it reports `garage.add` to a layout probe wherever it is drawn.
struct GarageAddButton: View {
    var onAdd: () -> Void

    var body: some View {
        Button(CostsWords.addVehicle, systemImage: "plus", action: onAdd)
            .labelStyle(.titleAndIcon)
            .buttonStyle(.bordered)
            .controlSize(.large)
            .iterProbe("garage.add")
    }
}

/// A vehicle's row as drawn (2.14): its name (`headline`) over its figures (`subheadline`, secondary, tabular digits), then the caller's
/// `trailing`, at least a target high. It has no tap and no spoken sentence of its own: the caller wraps it in its tap (the Garage opens
/// the vehicle, the chooser chooses it) and reads it as `row.spoken`. The Garage's row and the chooser's (one row).
struct GarageRowContent<Trailing: View>: View {
    var row: GarageRowValue
    var trailing: Trailing

    init(_ row: GarageRowValue, @ViewBuilder trailing: () -> Trailing) {
        self.row = row
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
            VStack(alignment: .leading, spacing: IterSpace.xs) {
                Text(row.title).font(IterFont.headline).foregroundStyle(IterText.primary)
                Text(row.detail).font(IterFont.subheadline.monospacedDigit()).foregroundStyle(IterText.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .frame(minHeight: IterSize.hitTargetPlatform)
        .contentShape(.rect)
    }
}

#if os(macOS)
extension CostsWords.Garage {
    /// The word beside the checkmark on the default vehicle's row; it is spoken as `defaultVehicle`.
    static let defaultMark = "Default"
}
#endif

/// The Garage's row, on every platform one button that opens the vehicle: the content with a checkmark on the default, then a trailing
/// chevron that shows the row opens, read as the model's one sentence (which says "Default vehicle" for the checkmark; on the Mac the word
/// "Default" is drawn beside it) with the hint "Opens the vehicle". The marks keep their size and place; a long name wraps in its own column and is never cut.
struct GarageRowView: View {
    var row: GarageRowValue
    var onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) { content }
            .buttonStyle(.plain)
            .accessibilityLabel(row.spoken)
            .accessibilityHint(CostsWords.Garage.opensVehicle)
    }

    private var content: some View {
        GarageRowContent(row) {
            if row.isDefault {
                #if os(macOS)
                Text(CostsWords.Garage.defaultMark).font(IterFont.subheadline).foregroundStyle(IterText.secondary).fixedSize()
                    .iterProbe("garage.default.\(row.title)")
                #endif
                Image(systemName: "checkmark.circle")
                    .font(IterFont.headline)
                    .foregroundStyle(IterText.primary)
                    .accessibilityHidden(true)
                    .iterProbe("garage.check.\(row.title)")
            }
            Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(chevronStyle).accessibilityHidden(true)
                .iterProbe("garage.chevron.\(row.title)")
        }
        .iterProbe("garage.row.\(row.title)")
    }

    private var chevronStyle: AnyShapeStyle {
        #if os(macOS)
        AnyShapeStyle(IterText.tertiary)   // the system's on the Garage tab, as the row's text
        #else
        AnyShapeStyle(IterColor.textTertiary)
        #endif
    }
}

/// The chooser's visible Edit beside a vehicle's row: the word "Edit", read as "Edit 2023 Toyota Camry LE/SE". Borderless, so a list
/// row keeps it apart from the row's own tap; its label is at least a target in each direction, so the whole target takes the tap. It
/// opens that vehicle's form; a tap on the row itself chooses the vehicle. The trip's vehicle chooser places it beside each row.
struct GarageEditButton: View {
    var row: GarageRowValue
    var onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) {
            Text(CostsWords.Garage.edit)
                .frame(minWidth: IterSize.hitTargetPlatform, minHeight: IterSize.hitTargetPlatform)
                .contentShape(.rect)
                .iterProbe("garage.edit.\(row.title)")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Self.spoken(row))
    }

    /// What VoiceOver reads for it: the word and the vehicle's name, as the model words it.
    static func spoken(_ row: GarageRowValue) -> String { CostsWords.Garage.editSpoken(row.title) }
}

#Preview("Garage: the Camry, the default, and a Tesla") {
    GarageView(model: GarageSamples.garage(), onAdd: {}, onEdit: { _ in })
}

#Preview("Garage: empty") {
    GarageView(model: GarageSamples.garage([]), onAdd: {}, onEdit: { _ in })
}

#Preview("Garage: a section of a form") {
    Form { GarageSections(model: GarageSamples.garage(), onAdd: {}, onEdit: { _ in }) }.formStyle(.grouped)
}
