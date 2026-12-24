import IterCosts
import IterFeatures
import IterUI
import SwiftUI

/// The vehicle pages' two places in a host's stack (DESIGN 2.8: a form is a sheet unless it opens from inside a sheet; then it is
/// pushed on that sheet's stack, on every platform). A host that is already a sheet (Trip Settings everywhere,
/// iOS Settings) appends one of these to its own path, with `.vehicleRoutes(picker:form:onClose:)` applied once to its stack's root.
public enum VehicleRoute: Hashable, Sendable {
    /// Add Vehicle, always through the EPA picker: iOS's Year, Make, Model and Trim lists, or the Mac's page of four pop-up buttons; then
    /// the form the trim fills, or Enter Manually's empty one.
    case add
    /// Edit Vehicle: the form of the Garage vehicle with this id.
    case edit(UUID)
}

extension View {
    /// Registers `VehicleRoute`'s pages on whatever `NavigationStack` this view sits in; apply it once, to the stack's root content.
    ///
    /// - `picker`, `form`: the models, made once per push when the route's page first appears
    ///   (`container.makeVehiclePickerModel(store:undoManager:)`, `container.makeVehicleFormModel(store:editing:undoManager:)`, over the
    ///   window's one store, with its undo manager).
    /// - `onClose(id)` after a Save that wrote, with the vehicle's id; `onClose(nil)` after Cancel, after Discard Changes on a form's
    ///   Back, or after Delete Vehicle. The host answers by popping its own path back to the page that appended the route: every page
    ///   above the route is pushed as a view destination, outside the path, and goes with it. The pages never pop a host's stack; the
    ///   system Back, with nothing changed, pops one page as it always does.
    public func vehicleRoutes(picker: @escaping @MainActor () -> VehiclePickerModel?, form: @escaping @MainActor (UUID) -> VehicleFormModel?,
                              onClose: @escaping (UUID?) -> Void) -> some View {
        navigationDestination(for: VehicleRoute.self) { VehicleRoutePage(route: $0, picker: picker, form: form, onClose: onClose) }
    }
}

/// The page a `VehicleRoute` opens, its model made once when the page first appears: the one switch from route to page. `.vehicleRoutes`
/// uses it, and so does any file of `IterScreens/Costs` that pushes a route its own way (Trip Settings' vehicle chooser), so the pages
/// are never chosen twice.
struct VehicleRoutePage: View {
    let route: VehicleRoute
    let picker: @MainActor () -> VehiclePickerModel?
    let form: @MainActor (UUID) -> VehicleFormModel?
    let onClose: (UUID?) -> Void

    var body: some View {
        switch route {
        case .add: MadeOnce(picker) { VehiclePickerEntry(picker: $0, onClose: onClose) }
        case .edit(let id): MadeOnce({ form(id) }) { VehicleFormPage(form: $0, isRoot: false, onClose: onClose) }
        }
    }
}

/// The vehicle sheet (DESIGN 2.14, 2.8), for a place that is not a sheet: the Mac's Settings window, whose Garage pane opens it as a
/// window sheet. A thin `NavigationStack` around the same pages `VehicleRoute` pushes in a host's stack: the picker's first page,
/// or the form with Cancel where a pushed one has Back. The sheet's title "Vehicle", Cancel and Add or Save are the toolbar's
/// (cancellation and confirmation placements), as Trip Settings' are. `onClose` is called as `vehicleRoutes`' is; the presenter dismisses
/// the sheet. Nothing is written before Add or Save.
public struct VehicleSheet: View {
    private let root: VehicleRoot
    private let trim: TrimRowValue.ID?
    var onClose: (UUID?) -> Void

    private enum VehicleRoot {
        case picker(VehiclePickerModel)
        case form(VehicleFormModel)
    }

    /// Add Vehicle: the picker, then the form it fills (`AppContainer.makeVehiclePickerModel(store:undoManager:)`).
    public init(picker: VehiclePickerModel, onClose: @escaping (UUID?) -> Void) {
        self.init(picker: picker, trim: nil, onClose: onClose)
    }

    /// Edit Vehicle: the form of a vehicle in the Garage (`AppContainer.makeVehicleFormModel(store:editing:undoManager:)`). Its Delete
    /// Vehicle is the form model's own; `onClose(nil)` follows it, and the presenter dismisses.
    public init(form: VehicleFormModel, onClose: @escaping (UUID?) -> Void) {
        root = .form(form)
        trim = nil
        self.onClose = onClose
    }

    /// The picker with a trim already chosen on the Mac's fourth pop-up button: previews and tests.
    init(picker: VehiclePickerModel, trim: TrimRowValue.ID?, onClose: @escaping (UUID?) -> Void) {
        root = .picker(picker)
        self.trim = trim
        self.onClose = onClose
    }

    public var body: some View {
        NavigationStack {
            switch root {
            case .picker(let picker): VehiclePickerEntry(picker: picker, trim: trim, onClose: onClose)
            case .form(let form): VehicleFormPage(form: form, isRoot: true, onClose: onClose)
            }
        }
        .tint(nil)
        #if os(macOS)
        // The app's other Mac sheets' width (`Library/Sheets.swift`); ideals, so a reference can lay it out at the inspector's 440.
        .frame(idealWidth: 480, idealHeight: 600)
        #endif
    }
}

/// A page's model, made once when the page first appears and kept while the page is on the stack: a destination is built again on every
/// update of the view that registers it, and a link's destination is built with its row, before (or without) the tap.
struct MadeOnce<Model: AnyObject, Content: View>: View {
    private let make: @MainActor () -> Model?
    private let content: (Model) -> Content
    @State private var model: Model?

    init(_ make: @escaping @MainActor () -> Model?, @ViewBuilder content: @escaping (Model) -> Content) {
        self.make = make
        self.content = content
    }

    var body: some View {
        if let model {
            content(model)
        } else {
            Color.clear.onAppear { model = make() }
        }
    }
}

/// A choice on one of the picker's first three levels; the trim is chosen apart, as it makes the form.
enum VehiclePickerChoice: Hashable, Sendable {
    case year(Int)
    case make(String)
    case model(String)

    /// Made at once on the main actor (`Task.immediate`), so the model stands on the new level before the push returns and a pop that
    /// follows at once finds it there.
    @MainActor func apply(to picker: VehiclePickerModel) {
        Task.immediate { @MainActor in
            switch self {
            case .year(let year): await picker.choose(year: year)
            case .make(let make): await picker.choose(make: make)
            case .model(let model): await picker.choose(model: model)
            }
        }
    }

    /// The level the choice opens: a year its makes, a make its models, a model its trims.
    var opens: VehiclePickerModel.Level {
        switch self {
        case .year: .make
        case .make: .model
        case .model: .trim
        }
    }

    /// The model stands on the level this choice opens, by this choice (its read may still be running).
    @MainActor func isMade(on picker: VehiclePickerModel) -> Bool {
        guard picker.level == opens else { return false }
        switch self {
        case .year(let year): return picker.year == year
        case .make(let make): return picker.make == make
        case .model(let model): return picker.model == model
        }
    }
}

extension View {
    /// "Discard Changes?" before a vehicle form with a change is left, by Cancel at a sheet's root or by Back on a pushed form alike,
    /// worded and presented as Trip Settings asks it (the shared words).
    func vehicleDiscardConfirmation(isPresented: Binding<Bool>, onDiscard: @escaping () -> Void) -> some View {
        confirmationDialog(CostsWords.discardChangesTitle, isPresented: isPresented, titleVisibility: .visible) {
            Button(CostsWords.discardChanges, role: .destructive, action: onDiscard)
            Button(CostsWords.keepEditing, role: .cancel) {}
        }
    }
}
