import IterFeatures
import IterUI
import SwiftUI

/// Trip Settings (DESIGN 2.13): the one place for a trip's settings, a system sheet with a grouped `Form` in 2.13's sections and order,
/// Cancel and Done (2.8, G27). Every row is named and shows its current value without being opened; a price, the Custom figure and the
/// budget are typed in place (`InlineValueField`), and a figure the model refuses keeps the old one with the model's sentence in that
/// field's own row. The sheet is a draft (`TripSettingsModel`): Done writes it as one undo step, "Trip Settings"; Cancel drops it, and
/// asks first when something was changed ("Discard Changes?"), as does swiping the sheet away, which is held while it has changes.
///
/// A form opened from inside a sheet is pushed on that sheet's stack, on every platform. The sheet
/// owns its stack (`NavigationStack(path:)`, as the Panel's):
/// - the Start place row pushes its choices, with Current Location and Search… when the host gives them;
/// - "Different start on a day" pushes each day's own start (frame 19's one row), so Your price stays on the first screen;
/// - the Vehicle row pushes the Garage's rows as a chooser; its Add Vehicle pushes the EPA picker (Year, Make, Model, Trim, then the form
///   it fills) and Edit Vehicle the form, the Garage's own pages registered on this stack by `.vehicleRoutes`. When the form closes the
///   stack comes back to the chooser, and a vehicle just added is the one chosen for the draft. The form's Delete Vehicle deletes at once
///   (the form's own model, one undo step); the draft names no other vehicle for it, so it reads the default, or Choose Vehicle with
///   none, and the Undo that brings the vehicle back brings back its choice.
public struct TripSettingsForm: View {
    let model: TripSettingsModel
    let makePicker: (@MainActor () -> VehiclePickerModel?)?
    let makeForm: (@MainActor (UUID) -> VehicleFormModel?)?
    let useCurrentLocation: (@MainActor () async -> UUID?)?
    let searchStartPlace: (@MainActor () async -> UUID?)?
    let showsDriveIntoNewArea: Bool
    let showsRoute: Bool
    @State private var path = NavigationPath()
    /// How deep the stack was when a Garage page was pushed: its close comes back there (the chooser, or the page for the range row's).
    @State private var returnDepth = 0
    /// The open vehicle form came from Add Vehicle: the vehicle it saves is chosen for the trip.
    @State private var adding = false
    /// A figure is typed and not yet committed: a swipe would drop it, so the swipe is held as for a changed draft.
    @State private var typing = false
    /// The system's dismiss action, read here, above the navigation stack: from inside the stack it closed nothing on the Mac.
    @Environment(\.dismiss) private var dismiss

    /// - `makePicker`, `makeForm`: the Garage's models for Add Vehicle and Edit Vehicle, made for each push
    ///   (`container.makeVehiclePickerModel(store:)`, `container.makeVehicleFormModel(store:editing:)`). Without both, the chooser offers no
    ///   Add Vehicle and no Edit.
    /// - `useCurrentLocation`, `searchStartPlace`: the host's location and place search, each giving the id of a library place, or nil when
    ///   he cancelled or no fix came. Each row shows only when its closure is given.
    /// - `showsDriveIntoNewArea`: the "Drive into a new area" row. DESIGN 2.13: stored but not placed until the scheduler acts on it, so
    ///   false until then; hidden, nothing is drawn or written for it.
    /// - `showsRoute`: Avoid tolls and Avoid highways (R12-1), only once the host's routing uses them; a switch that changes nothing is not
    ///   shown.
    public init(model: TripSettingsModel, makePicker: (@MainActor () -> VehiclePickerModel?)? = nil,
                makeForm: (@MainActor (UUID) -> VehicleFormModel?)? = nil, useCurrentLocation: (@MainActor () async -> UUID?)? = nil, searchStartPlace: (@MainActor () async -> UUID?)? = nil,
                showsDriveIntoNewArea: Bool = false,
                showsRoute: Bool = false) {
        self.model = model
        self.showsDriveIntoNewArea = showsDriveIntoNewArea
        self.makePicker = makePicker
        self.makeForm = makeForm
        self.useCurrentLocation = useCurrentLocation
        self.searchStartPlace = searchStartPlace
        self.showsRoute = showsRoute
    }

    /// The Mac sheet's room for the form, a range and not one height. The sheet is this frame plus the system's own bottom bar for Cancel and Done
    /// (65 pt, measured), so `macHeight` 495 is a 560-tall sheet. A range lets the system shrink it to the window it is over (the window's height
    /// less 40 pt, so 560 in the smallest window, 761 by 600) and the form scrolls inside. Neither a fixed height (a 625-tall sheet that overhung
    /// the smallest window by 25 pt and cut Cancel and Done off) nor a minimum alone (the sheet took the whole height of whatever it was over, 728 pt
    /// in the default window, and no less than 585) fits; `CostsTripSettingsTrapTests` pins the numbers and `tcsm/measure.py` measures the sheet
    /// against its window in a real one.
    static let macMinHeight: CGFloat = 360
    static let macHeight: CGFloat = 495

    public var body: some View {
        NavigationStack(path: $path) {
            withVehicleRoutes(TripSettingsPage(model: model, onOpenStartPlaces: { path.append(TripSettingsLevel.startPlaces) },
                                               onOpenDayStarts: { path.append(TripSettingsLevel.dayStarts) },
                                               onOpenVehicles: { path.append(TripSettingsLevel.vehicles) },
                                               onEditVehicle: makePicker != nil && makeForm != nil ? { open(.edit($0)) } : nil,
                                               showsRoute: showsRoute, showsDriveIntoNewArea: showsDriveIntoNewArea, typing: $typing,
                                               onClose: { dismiss() }))
                .navigationDestination(for: TripSettingsLevel.self) { level in
                    let offersForms = makePicker != nil && makeForm != nil
                    TripSettingsLevelPage(level: level, model: model, useCurrentLocation: useCurrentLocation, searchStartPlace: searchStartPlace,
                                          onAddVehicle: offersForms ? { open(.add) } : nil,
                                          onEditVehicle: offersForms ? { open(.edit($0)) } : nil)
                }
        }
        .interactiveDismissDisabled(TripSettingsPage.holdsAgainstDismissal(hasChanges: model.hasChanges, typing: typing))
        #if os(macOS)
        .frame(width: IterSize.listMax)
        .frame(minHeight: Self.macMinHeight, maxHeight: Self.macHeight)
        #endif
        .tint(nil)
    }

    /// The Garage's picker pages and form, registered on this stack.
    @ViewBuilder private func withVehicleRoutes(_ page: some View) -> some View {
        if let makePicker, let makeForm {
            page.vehicleRoutes(picker: makePicker, form: makeForm, onClose: { closed($0) })
        } else {
            page
        }
    }

    private func open(_ route: VehicleRoute) {
        adding = route == .add
        returnDepth = path.count
        path.append(route)
    }

    /// After Add, Save, Cancel or Delete Vehicle: back to the page that pushed it, with a vehicle just added chosen for the draft.
    private func closed(_ saved: UUID?) {
        path.removeLast(Self.pops(pathCount: path.count, returnDepth: returnDepth))
        if let chosen = VehicleChooser.vehicleToChoose(adding: adding, saved: saved) { model.setVehicle(chosen) }
        adding = false
    }
}

/// The levels Trip Settings pushes on its own stack besides the Garage's (`VehicleRoute`).
enum TripSettingsLevel: Hashable {
    case startPlaces
    case dayStarts
    case vehicles
}

/// A level of Trip Settings' stack. It reads the draft in its own body, so it follows every change to it or to the store under it while
/// it is on screen (a choice; a vehicle deleted from the form pushed above it, which the store's revision carries to `values`), whatever
/// SwiftUI keeps of the destination closure that made it.
struct TripSettingsLevelPage: View {
    let level: TripSettingsLevel
    let model: TripSettingsModel
    var useCurrentLocation: (@MainActor () async -> UUID?)?
    var searchStartPlace: (@MainActor () async -> UUID?)?
    var onAddVehicle: (() -> Void)?
    var onEditVehicle: ((UUID) -> Void)?

    var body: some View {
        let v = model.values
        switch level {
        case .dayStarts:
            DayStartsPage(model: model)
        case .startPlaces:
            StartPlaceChooser(places: v.startPlaces, chosen: v.startPlaceID, onChoose: { model.setStartPlace($0) },
                              useCurrentLocation: useCurrentLocation, searchStartPlace: searchStartPlace)
        case .vehicles:
            VehicleChooser(rows: v.vehicleRows, chosen: v.vehicleID, onChoose: { model.setVehicle($0) }, onAddVehicle: onAddVehicle,
                           onEditVehicle: onEditVehicle)
        }
    }
}

#Preview("Montana, the Camry") { TripSettingsForm(model: CostsSettingsSample.montanaLoop().settings()) }
#Preview("No vehicle") { TripSettingsForm(model: CostsSettingsSample.noVehicle().settings()) }
#Preview("Averages off, last used") { TripSettingsForm(model: CostsSettingsSample.off().settings()) }
#Preview("Premium, $3.199 for Regular, no limit, Day 2's start") { TripSettingsForm(model: CostsSettingsSample.premium().settings()) }
#Preview("Electric") { TripSettingsForm(model: CostsSettingsSample.electric().settings()) }
#Preview("Plug-in hybrid") { TripSettingsForm(model: CostsSettingsSample.plugInHybrid().settings()) }
#Preview("Refused figures") {
    let model = CostsSettingsSample.premium().settings()
    NavigationStack { TripSettingsPage(model: model, refused: .refusing(in: model)) }
}
