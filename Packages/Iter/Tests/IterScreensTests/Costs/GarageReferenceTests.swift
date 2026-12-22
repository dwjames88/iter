import IterCosts
import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The Garage's and the vehicle pages' references (DESIGN 2.14, frame 18), drawn on the Mac through the real models: the Garage over an
/// in-memory store, the picker over the bundled EPA catalogue (or a folder that cannot be read), the forms from the catalogue's own rows.
/// 440 pt, the inspector; 375 where a row can wrap. A list or a form fills the height it is offered, so each is drawn at a fixed height.
/// The pages' title and buttons are the window's toolbar on the Mac, not the content's, so the PNGs show what is under the bar. Mac only,
/// as the suite is.
#if os(macOS)
extension CostsReferenceTests {
    nonisolated private static let garageHeight: CGFloat = 360
    nonisolated private static let pickerHeight: CGFloat = 420
    nonisolated private static let formHeight: CGFloat = 760
    nonisolated private static let formWidths: [CGFloat] = [PanelSize.inspector, 375]

    private func form(_ model: VehicleFormModel, height: CGFloat = CostsReferenceTests.formHeight) -> some View {
        VehicleSheet(form: model, onClose: { _ in }).frame(height: height)
    }

    // MARK: The Garage

    @Test func garageTwoVehicles() async throws {
        let view = GarageView(model: GarageSamples.garage(), onAdd: {}, onEdit: { _ in }).frame(height: Self.garageHeight)
        try await CostsSnapshot.assertMatches(view, name: "garage-two-vehicles", widths: CostsSnapshot.widths)
        try await CostsSnapshot.assertMatches(view, name: "garage-two-vehicles", variants: [.dark])
    }

    /// The Mac's standard list: the Tesla selected, as a click or the arrow keys leave it.
    @Test func garageSelected() async throws {
        let garage = GarageSamples.garage()
        let view = GarageView(model: garage, selection: garage.rows[1].id, onAdd: {}, onEdit: { _ in }).frame(height: Self.garageHeight)
        try await CostsSnapshot.assertMatches(view, name: "garage-two-vehicles-selected")
    }

    @Test func garageEmpty() async throws {
        let view = GarageView(model: GarageSamples.garage([]), onAdd: {}, onEdit: { _ in }).frame(height: Self.garageHeight)
        try await CostsSnapshot.assertMatches(view, name: "garage-empty")
    }

    // MARK: The picker (the Mac's four pop-up buttons)

    private func picker(at level: VehiclePickerModel.Level, trim: Int? = nil) async -> some View {
        let picker = GarageSamples.picker()
        await GarageSamples.walk(picker, to: level)
        return VehicleSheet(picker: picker, trim: trim, onClose: { _ in }).frame(height: Self.pickerHeight)
    }

    @Test func vehiclePickerMac() async throws {
        let sheet = await picker(at: .year)
        try await CostsSnapshot.assertMatches(sheet, name: "vehicle-picker-mac")
        try await CostsSnapshot.assertMatches(sheet, name: "vehicle-picker-mac", variants: [.dark])
    }

    @Test func vehiclePickerMacMake() async throws {
        try await CostsSnapshot.assertMatches(await picker(at: .make), name: "vehicle-picker-mac-make")
    }

    @Test func vehiclePickerMacModel() async throws {
        try await CostsSnapshot.assertMatches(await picker(at: .model), name: "vehicle-picker-mac-model")
    }

    @Test func vehiclePickerMacTrim() async throws {
        try await CostsSnapshot.assertMatches(await picker(at: .trim, trim: GarageSamples.camry.epaID), name: "vehicle-picker-mac-trim")
    }

    @Test func vehiclePickerMacFailure() async throws {
        let picker = GarageSamples.picker(GarageSamples.unreadableCatalog())
        await picker.open()
        #expect(picker.failure == CostsWords.vehicleDataUnreadable, "the failure is on show before the render")
        let sheet = VehicleSheet(picker: picker, onClose: { _ in }).frame(height: Self.pickerHeight)
        try await CostsSnapshot.assertMatches(sheet, name: "vehicle-picker-mac-failure")
    }

    // MARK: The form

    @Test func vehicleFormCamry() async throws {
        let sheet = form(GarageSamples.form(GarageSamples.camry))
        try await CostsSnapshot.assertMatches(sheet, name: "vehicle-form-camry", widths: Self.formWidths)
        try await CostsSnapshot.assertMatches(sheet, name: "vehicle-form-camry", variants: [.dark])
    }

    /// Edit Vehicle on the Garage's Camry whose Combined he changed to 30: the hint is looked up by its EPA id before the render.
    @Test func vehicleFormOverridden() async throws {
        let model = GarageSamples.editing(GarageSamples.overriddenCamry)
        await model.open()
        #expect(model.epaHint(for: .combined) == "EPA 32", "the hint is on show before the render")
        try await CostsSnapshot.assertMatches(form(model), name: "vehicle-form-overridden", widths: Self.formWidths)
    }

    @Test func vehicleFormElectric() async throws {
        let model = GarageSamples.form(GarageSamples.tesla, store: GarageSamples.store(GarageSamples.camryGarage()))
        try await CostsSnapshot.assertMatches(form(model), name: "vehicle-form-electric")
    }

    @Test func vehicleFormPlugInHybrid() async throws {
        let model = GarageSamples.form(GarageSamples.priusPrime, store: GarageSamples.store(GarageSamples.camryGarage()))
        try await CostsSnapshot.assertMatches(form(model), name: "vehicle-form-plug-in-hybrid")
    }

    /// Two refusals, one with "EPA 32" and Reset under it; and the rows stacked from `accessibility1` (the Mac does not scale its text, but
    /// the rows read the size from the environment, so the stacked form can be drawn here).
    @Test func vehicleFormRefused() async throws {
        let model = GarageSamples.refused()
        try await CostsSnapshot.assertMatches(form(model), name: "vehicle-form-refused", widths: Self.formWidths)
        try await CostsSnapshot.assertMatches(form(model, height: 1100), name: "vehicle-form-refused", variants: [.ax3])
    }

    // MARK: One form, two hostings

    /// The Garage's Camry in Edit Vehicle at the root of the sheet's own stack, and pushed as `VehicleRoute.edit` on a host's stack: the
    /// same page, so the same pixels under the bar. Both PNGs are kept for the eye; the comparison is the proof. Each form has found its
    /// EPA row before the render (the footer waits for it), and the route's factory hands over the one already opened.
    @Test func theFormIsTheSameInBothHostings() async throws {
        let inSheet = GarageSamples.editing(GarageSamples.camry.vehicle()), onStack = GarageSamples.editing(GarageSamples.camry.vehicle())
        await inSheet.open()
        await onStack.open()
        #expect(inSheet.economyFooter != nil && onStack.economyFooter != nil, "both found the Camry's row")
        let sheet = form(inSheet)
        let pushed = NavigationStack(path: .constant([VehicleRoute.edit(UUID())])) {
            Color.clear.vehicleRoutes(picker: { nil }, form: { _ in onStack }, onClose: { _ in })
        }
        .frame(height: Self.formHeight)
        try await CostsSnapshot.assertMatches(sheet, name: "vehicle-form-edit-sheet")
        try await CostsSnapshot.assertMatches(pushed, name: "vehicle-form-edit-pushed")
        try await CostsSnapshot.assertIdentical(sheet, pushed)
    }
}
#endif
