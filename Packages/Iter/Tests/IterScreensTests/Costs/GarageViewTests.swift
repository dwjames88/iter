import IterCosts
import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// What the Garage and the vehicle pages build (DESIGN 2.14), measured through the real models over an in-memory store and the bundled
/// EPA catalogue. The offscreen accessibility tree cannot be read on the build machine (the kit's sentinel test says so), so nothing
/// here presses a control: layout is measured by `iterProbe`, and the pages' own logic is called directly. Every render is the
/// harness's, which settles before it returns; no test here waits on a clock.
extension CostsViewTests {
    private typealias Field = VehicleFormModel.Field

    /// The samples behind the previews and the references are the bundled catalogue's own rows, so they show what the picker gives.
    @Test func garageSamplesAreTheCataloguesRows() async throws {
        let catalog = EPACatalog()
        for entry in [GarageSamples.camry, GarageSamples.tesla, GarageSamples.priusPrime] {
            let rows = try await catalog.trims(year: entry.year, make: entry.make, model: entry.model)
            #expect(rows.contains(entry), "\(entry.year) \(entry.make) \(entry.model): EPA \(entry.epaID) as the catalogue has it")
        }
    }

    // MARK: The Garage

    /// 2.14: a row per vehicle in the model's order, then the labelled Add Vehicle and the foot under them. Minimum targets: each row and
    /// Add Vehicle are `hitTargetPlatform` high (44 on iOS, 28 on the Mac). The canvas holds the whole list on both platforms, so an iOS
    /// list builds every row (nothing is made fixed-size).
    @Test func eachVehicleIsARowAndAddVehicleComesUnderThem() async throws {
        let garage = GarageSamples.garage()
        let probe = try await CostsSnapshot.frames(GarageView(model: garage, onAdd: {}, onEdit: { _ in }), width: 440, height: 800)
        let rows = try garage.rows.map { row in try #require(probe.frame("garage.row.\(row.title)"), "\(row.title)") }
        let add = try #require(probe.frame("garage.add"))
        #expect(rows.count == 2 && rows[0].maxY <= rows[1].minY + 0.5, "the Camry, then the Tesla: \(rows)")
        #expect(rows.allSatisfy { $0.height >= IterSize.hitTargetPlatform - 0.5 }, "rows \(rows)")
        #expect(add.minY >= rows[1].maxY - 0.5 && add.height >= IterSize.hitTargetPlatform - 0.5, "Add Vehicle \(add)")
    }

    /// One click or tap opens a row, on the Mac as on iPhone: the row is one button on every platform, never a row that a click only
    /// selects. Nothing offscreen can be pressed, so the row's built type is read: its content is the button's label, not a sibling of
    /// a smaller button.
    @Test func aGarageRowIsOneButtonOnEveryPlatform() throws {
        let row = try #require(GarageSamples.garage().rows.first)
        let drawn = String(reflecting: type(of: GarageRowView(row: row, onEdit: {}).body))
        let button = try #require(drawn.range(of: "Button<"), "no button: the row is drawn as \(drawn)")
        let content = try #require(drawn.range(of: "GarageRowContent<"), "no row content: the row is drawn as \(drawn)")
        #expect(button.lowerBound < content.lowerBound, "the row's content is not the button's label: \(drawn)")
    }

    /// A row shows that it opens: a chevron at its trailing end, inside the row. On the default row the checkmark comes before the
    /// chevron and they do not meet, at 375 pt with a long name, which wraps (its row grows) rather than being cut.
    @Test func eachRowShowsThatItOpensAndTheMarksDoNotMeet() async throws {
        var long = GarageSamples.camry.vehicle()
        long.name = "2023 Toyota Camry LE/SE with the Nightshade Edition package and a roof box"
        let stamp = CostsPreviewData.montanaNow
        let garage = GarageSamples.garage([GarageVehicle(vehicle: long, isDefault: true, createdAt: stamp, updatedAt: stamp)]
                                          + GarageSamples.twoVehicles().dropFirst())
        let probe = try await CostsSnapshot.frames(GarageView(model: garage, onAdd: {}, onEdit: { _ in }), width: 375, height: 800)
        for row in garage.rows {
            let frame = try #require(probe.frame("garage.row.\(row.title)"), "\(row.title)")
            let chevron = try #require(probe.frame("garage.chevron.\(row.title)"), "\(row.title): its chevron")
            #expect(frame.insetBy(dx: -0.5, dy: -0.5).contains(chevron) && chevron.maxX >= frame.maxX - 0.5,
                    "\(row.title): \(chevron) in \(frame)")
        }
        let first = try #require(garage.rows.first { $0.isDefault }), second = try #require(garage.rows.first { !$0.isDefault })
        let check = try #require(probe.frame("garage.check.\(first.title)"))
        let chevron = try #require(probe.frame("garage.chevron.\(first.title)"))
        #expect(check.maxX <= chevron.minX + 0.5, "the checkmark \(check) before the chevron \(chevron)")
        #expect(probe.frame("garage.check.\(second.title)") == nil, "the checkmark is the default's only")
        let tall = try #require(probe.frame("garage.row.\(first.title)")), short = try #require(probe.frame("garage.row.\(second.title)"))
        #expect(tall.height > short.height, "the long name wraps: \(tall.height) over \(short.height)")
    }

    #if os(macOS)
    /// On the Mac the default vehicle's mark is said in words too: "Default" beside the check, on one line with it, before it, and on no other row; the
    /// row's label, one sentence, ends with the same word.
    @Test func theDefaultVehiclesCheckHasItsWordBesideIt() async throws {
        let garage = GarageSamples.garage()
        let probe = try await CostsSnapshot.frames(GarageView(model: garage, onAdd: {}, onEdit: { _ in }), width: 440, height: 800)
        let first = try #require(garage.rows.first { $0.isDefault }), second = try #require(garage.rows.first { !$0.isDefault })
        let word = try #require(probe.frame("garage.default.\(first.title)")), check = try #require(probe.frame("garage.check.\(first.title)"))
        #expect(word.maxX <= check.minX + 0.5 && check.minX - word.maxX <= IterSpace.sm + 0.5 && word.midY > check.minY && word.midY < check.maxY, "\(word) beside \(check)")
        #expect(probe.frame("garage.default.\(second.title)") == nil, "the default's only")
        #expect(first.spoken.hasSuffix(CostsWords.Garage.defaultVehicle) && CostsWords.Garage.defaultVehicle.hasPrefix(CostsWords.Garage.defaultMark))
        #expect(!second.spoken.contains(CostsWords.Garage.defaultMark))
    }
    #endif

    /// 2.14 States: no vehicles is the empty state, with Add Vehicle (a minimum target) and no row; inside a form, the same in a section
    /// of its own.
    @Test func anEmptyGarageOffersAddVehicleAndNoRow() async throws {
        let empty = GarageSamples.garage([])
        let screen = try await CostsSnapshot.frames(GarageView(model: empty, onAdd: {}, onEdit: { _ in }), width: 440, height: 800)
        let section = try await CostsSnapshot.frames(Form { GarageSections(model: empty, onAdd: {}, onEdit: { _ in }) }, width: 440, height: 800)
        for probe in [screen, section] {
            let add = try #require(probe.frame("garage.add"))
            #expect(add.height >= IterSize.hitTargetPlatform - 0.5, "Add Vehicle \(add)")
            #expect(probe.names(withPrefix: "garage.row.").isEmpty)
        }
    }

    /// The pieces Trip Settings' chooser draws (one row, one empty state): the row's content is a target high with the caller's trailing
    /// control inside it, and the empty state offers Add Vehicle only when given one.
    @Test func theChooserDrawsTheGaragesRowAndEmptyState() async throws {
        let row = GarageSamples.garage().rows[0]
        let drawn = try await CostsSnapshot.frames(
            GarageRowContent(row) { Text(CostsWords.editVehicle).iterProbe("trailing") }.iterProbe("content"), width: 375, height: 200)
        let content = try #require(drawn.frame("content")), trailing = try #require(drawn.frame("trailing"))
        #expect(content.height >= IterSize.hitTargetPlatform - 0.5, "the row \(content)")
        #expect(content.insetBy(dx: -0.5, dy: -0.5).contains(trailing), "the trailing control in the row: \(trailing)")
        let without = try await CostsSnapshot.frames(GarageEmptyState(onAdd: nil), width: 440, height: 600)
        #expect(without.frame("garage.add") == nil, "no vehicle form from the host, no Add Vehicle")
    }

    // MARK: The picker

    /// A page makes its opening choice once and a page revealed by a pop finds the model on its own level (`back(to:)`): what each iOS level
    /// page does when it appears, in the sheet's own stack or a host's.
    @Test func aChoiceIsMadeOnceAndAPopLeavesTheModelOnTheRevealedLevel() async throws {
        let picker = GarageSamples.picker()
        await GarageSamples.walk(picker, to: .trim)
        let toyota = VehiclePickerChoice.make(GarageSamples.camry.make), camry = VehiclePickerChoice.model(GarageSamples.camry.model)
        #expect(camry.isMade(on: picker), "the Trim page's own choice: not made again")
        #expect(!toyota.isMade(on: picker), "the model stands deeper than the Model page")
        picker.back(to: toyota.opens)
        #expect(toyota.isMade(on: picker) && !camry.isMade(on: picker), "the Model page, revealed: Toyota stands, Camry LE/SE is undone")
        #expect(!VehiclePickerChoice.make("Honda").isMade(on: picker), "another make is a new choice")
        #expect(!picker.models.isEmpty, "the revealed page's list is still there")
    }

    #if os(macOS)
    /// With a trim chosen the Mac page names it in full under the pop-up buttons; with none it names nothing.
    @Test func theChosenTrimIsNamedUnderThePopUps() async throws {
        let picker = GarageSamples.picker()
        await GarageSamples.walk(picker, to: .trim)
        let chosen = try await CostsSnapshot.frames(VehiclePickerMacPage(picker: picker, trim: GarageSamples.camry.epaID, onClose: { _ in }),
                                                    width: 440, height: 600)
        let none = try await CostsSnapshot.frames(VehiclePickerMacPage(picker: picker, trim: nil, onClose: { _ in }), width: 440, height: 600)
        #expect(chosen.frame("picker.chosen") != nil)
        #expect(none.frame("picker.chosen") == nil)
    }
    #endif

    // MARK: The form

    /// 2.14: the figure rows are the ones the kind uses (the model's `shows`): a gas car's mpg, an electric car's kWh and range and never
    /// an mpg (so never MPGe), a plug-in hybrid's both; the tank for all three.
    @Test func theFormShowsTheFiguresItsKindUses() async throws {
        let cases: [(EPAEntry, [Field])] = [
            (GarageSamples.camry, [.city, .highway, .combined, .tankGallons]),
            (GarageSamples.tesla, [.kWhPer100Miles, .rangeMiles, .tankGallons]),
            (GarageSamples.priusPrime, [.city, .highway, .combined, .kWhPer100Miles, .rangeMiles, .tankGallons]),
        ]
        for (entry, fields) in cases {
            let probe = try await CostsSnapshot.frames(VehicleFormContent(form: GarageSamples.form(entry), onDelete: {}), width: 440, height: 1200)
            let shown = Field.allCases.filter { probe.frame("form.row.\($0)") != nil }
            #expect(shown == fields, "\(entry.model): \(shown)")
        }
    }

    /// The refusal sits in its field's own row, under the field; a figure it takes says nothing.
    @Test func aRefusalIsInItsFieldsRow() async throws {
        let probe = try await CostsSnapshot.frames(VehicleFormContent(form: GarageSamples.refused(), onDelete: {}), width: 440, height: 1200)
        for field in [Field.combined, .tankGallons] {
            let row = try #require(probe.frame("form.row.\(field)")), message = try #require(probe.frame("form.message.\(field)"))
            let entry = try #require(probe.frame("form.entry.\(field)"))
            #expect(row.insetBy(dx: -0.5, dy: -0.5).contains(message) && message.minY >= entry.maxY - 0.5, "\(field): \(row) \(entry) \(message)")
        }
        #expect(probe.frame("form.message.city") == nil)
        let reset = try #require(probe.frame("form.reset.combined"), "Combined 320 differs from the EPA's 32: its Reset stays")
        #expect(reset.height >= IterSize.hitTargetPlatform - 0.5, "Reset is a minimum target: \(reset)")
    }

    // MARK: The form's Default switch, Save and Delete Vehicle; the chooser's Edit

    /// The Camry (the default) then the Tesla, over one store, and the form of the vehicle `editing`, with the window's undo manager.
    private func savedForm(_ editing: EPAEntry, undo: UndoManager? = nil) throws -> (InMemoryCostsStore, VehicleFormModel) {
        let store = GarageSamples.store(GarageSamples.twoVehicles())
        let vehicle = try #require(store.vehicles.first { $0.vehicle.epaID == editing.epaID }?.vehicle, "EPA \(editing.epaID) is in the Garage")
        return (store, VehicleFormModel(store: store, catalog: nil, editing: vehicle, locale: GarageSamples.locale, undoManager: undo))
    }

    /// Delete Vehicle is drawn exactly while the model offers it (`canDelete`): at the foot of a saved vehicle's form, under the Default
    /// switch, a minimum target (44 on iOS, 28 on the Mac); never in the Add form, whichever way it is reached; and no longer once the
    /// vehicle has gone (another window deleted it), which draws without failing. The switch is in every form.
    @Test func deleteVehicleIsDrawnOnlyWhileTheModelOffersIt() async throws {
        let (store, tesla) = try savedForm(GarageSamples.tesla)
        let (_, camry) = try savedForm(GarageSamples.camry)
        let adding = GarageSamples.form(GarageSamples.priusPrime, store: GarageSamples.store(GarageSamples.twoVehicles()))
        let pages: [(String, VehicleFormModel, AnyView)] = [
            ("a saved vehicle, not the default", tesla, AnyView(VehicleSheet(form: tesla, onClose: { _ in }))),
            ("the default vehicle", camry, AnyView(VehicleSheet(form: camry, onClose: { _ in }))),
            ("Add, at a sheet's root", adding, AnyView(VehicleSheet(form: adding, onClose: { _ in }))),
            ("Add, after the picker", adding, AnyView(NavigationStack { VehicleFormPage(form: adding, isRoot: false, onClose: { _ in }) })),
        ]
        for (state, form, page) in pages {
            let probe = try await CostsSnapshot.frames(page, width: 440, height: 1200)
            let toggle = try #require(probe.frame("form.default"), "\(state): the Default switch")
            if form.canDelete {
                let delete = try #require(probe.frame("form.delete"), "\(state): Delete Vehicle")
                #expect(delete.minY >= toggle.maxY - 0.5, "\(state): Delete \(delete) under the switch \(toggle)")
                #expect(delete.height >= IterSize.hitTargetPlatform - 0.5, "\(state): Delete is a minimum target: \(delete)")
            } else {
                #expect(probe.frame("form.delete") == nil, "\(state): no Delete while the model offers none")
            }
        }
        #expect(tesla.canDelete && camry.canDelete && !adding.canDelete, "the states drawn are the ones named")
        store.deleteVehicle(id: tesla.vehicleID, actionName: CostsWords.deleteVehicle, undoManager: nil)
        #expect(!tesla.canDelete)
        let gone = try await CostsSnapshot.frames(VehicleSheet(form: tesla, onClose: { _ in }), width: 440, height: 1200)
        #expect(gone.frame("form.delete") == nil && gone.frame("form.default") != nil, "the vehicle has gone: no Delete")
    }

    /// Delete Vehicle's tap reaches the form model's `delete()` and closes the form with `onClose(nil)` at once: with figures typed and
    /// not saved, no "Discard Changes?" comes between (the page's own path never goes through its Cancel). The undo step is the model's,
    /// in the form's window.
    @Test func deleteVehicleReachesTheFormsDeleteAndClosesWithoutAsking() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let (store, tesla) = try savedForm(GarageSamples.tesla, undo: undo)
        tesla.name = "Road trip car"
        #expect(tesla.hasChanges)
        var closed: [UUID?] = []
        undo.beginUndoGrouping()
        VehicleFormPage.delete(tesla, onClose: { closed.append($0) })
        undo.endUndoGrouping()
        #expect(closed == [nil], "closed once, choosing nothing: \(closed)")
        #expect(!store.vehicles.contains { $0.vehicle.id == tesla.vehicleID }, "the model deleted this vehicle")
        #expect(undo.undoActionName == CostsWords.deleteVehicle, "through the form's own undo manager")
    }

    /// Add or Save closes the form whenever the model's `save()` says true, a Save that writes nothing included; a Save the model refuses
    /// leaves it open.
    @Test func theFormClosesWhenTheModelSaves() throws {
        let (_, tesla) = try savedForm(GarageSamples.tesla)
        var closed: [UUID?] = []
        VehicleFormPage.save(tesla, onClose: { closed.append($0) })
        #expect(closed == [tesla.vehicleID], "nothing changed, the model says saved: the form closes with its vehicle")
        let refused = GarageSamples.refused()
        var stayed: [UUID?] = []
        VehicleFormPage.save(refused, onClose: { stayed.append($0) })
        #expect(stayed.isEmpty, "a Save the model refuses leaves the form open")
    }

    /// On the default vehicle the switch shows on and takes no tap: the view binds the model's shown value and disables it while the
    /// model locks it. A vehicle that is not the default shows it off and takes a tap; an unknown kind would hold it disabled
    /// (WAITING ON the saved-data step: the fact is passed in until the form model has it).
    @Test func theDefaultVehiclesSwitchShowsOnAndTakesNoTap() throws {
        let (_, camry) = try savedForm(GarageSamples.camry)
        let (_, tesla) = try savedForm(GarageSamples.tesla)
        #expect(camry.isDefault && !VehicleFormContent.defaultSwitchTakesATap(isDefaultLocked: camry.isDefaultLocked, kindIsKnown: true))
        #expect(!tesla.isDefault && VehicleFormContent.defaultSwitchTakesATap(isDefaultLocked: tesla.isDefaultLocked, kindIsKnown: true))
        #expect(!VehicleFormContent.defaultSwitchTakesATap(isDefaultLocked: tesla.isDefaultLocked, kindIsKnown: false))
    }

    /// The chooser's visible Edit beside a row says "Edit" and is read with the vehicle's name; its label is a minimum target.
    @Test func theChoosersEditButtonSaysWhichVehicle() async throws {
        let garage = GarageSamples.garage()
        let row = try #require(garage.chooserRows.first)
        #expect(GarageEditButton.spoken(row) == "Edit 2023 Toyota Camry LE/SE")
        let probe = try await CostsSnapshot.frames(GarageEditButton(row: row, onEdit: {}), width: 440, height: 200)
        let edit = try #require(probe.frame("garage.edit.\(row.title)"))
        #expect(edit.height >= IterSize.hitTargetPlatform - 0.5 && edit.width >= IterSize.hitTargetPlatform - 0.5, "Edit \(edit)")
    }
}
