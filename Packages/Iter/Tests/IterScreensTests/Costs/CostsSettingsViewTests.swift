import IterCosts
import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// A form as the references and the probes draw it. On the Mac, whole and unscrolled at its own height, as the house's Mac sheets draw
/// theirs (`NewTripForm`). On iOS as it is: an iOS `Form` is a collection view with lazy cells and no full ideal height, so the probe's
/// tall canvas holds it instead. The navigation stack and its toolbar are the sheet's, which an offscreen window does not draw.
@MainActor @ViewBuilder
func costsWholeForm(_ form: some View) -> some View {
    #if os(macOS)
    form.scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
    #else
    form
    #endif
}

/// Trip Settings' page, whole; "Drive into a new area" hidden unless asked for, as the form's default.
@MainActor
func costsSettingsPage(_ model: TripSettingsModel, refused: TripSettingsPage.Refusals = TripSettingsPage.Refusals(),
                       showsDriveIntoNewArea: Bool = false) -> some View {
    costsWholeForm(TripSettingsPage(model: model, showsDriveIntoNewArea: showsDriveIntoNewArea, refused: refused))
}

/// The stop's road section where it stands: at the top of module 2a, titled "This stop".
@MainActor
func costsStopCard(_ model: StopRoadModel, refused: String? = nil) -> some View {
    IterUI.ModuleCard(title: CostsWords.thisStop) { ThisStopRoadSection(model: model, onChooseVehicle: {}, refused: refused) }
}

/// The Trip Settings, This stop and Stay screens' behaviour. The offscreen accessibility tree cannot be read on the build machine, so nothing here presses a
/// control or reads a role: the rules the views own are their internal statics, called directly with the app's own models on the
/// Montana sample (`CostsSettingsSample`); what was built, in what order and how big, is measured through `iterProbe` frames, on whichever
/// platform runs the target. Every render is the harness's, which settles before it returns; no test waits on a clock, and each probe test
/// requires a part it expects, so an empty render fails. What only a run can show (focus, a dialog, VoiceOver) is left to the hosted suites.
extension CostsViewTests {
    private typealias Page = TripSettingsPage

    // MARK: Rules the views own

    /// DESIGN 2.13: "8 h", half hours, "No limit"; each step written as the Day pane writes a duration (`CostsFormat`), and spoken in words.
    @Test func drivingLimitReadsAsTheDayPaneWritesIt() {
        let english = CostsSettingsSample.english
        func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ") }
        #expect(Page.limitText(.minutes(480), locale: english) == CostsFormat.duration(minutes: 480, locale: english))
        #expect(plain(Page.limitText(.minutes(480), locale: english)) == "8 h")
        #expect(plain(Page.limitText(.minutes(510), locale: english)) == "8 h 30 min")
        #expect(Page.limitText(.noLimit, locale: english) == "No limit")
        #expect(Page.limitSpoken(.minutes(510)) == CostsWords.spokenDuration(minutes: 510))
        #expect(Page.limitSpoken(.noLimit) == "No limit")
        #expect(TripSettingsModel.drivingLimits.last == .noLimit, "the stepper's last step is No limit")
    }

    /// The system pickers take a `Date`; the trip keeps a day and a time of day. Read in UTC, neither moves with the device's zone: midnight
    /// UTC on Jun 12 is still the evening of Jun 11 in Denver.
    @Test func thePickersKeepTheDayAndTheTimeAsTyped() {
        for time in [LocalTime(hour: 0, minute: 0), LocalTime(hour: 7, minute: 0), LocalTime(hour: 23, minute: 59)] {
            #expect(SettingsClock.time(SettingsClock.date(time)) == time)
        }
        let day = LocalDay(year: 2027, month: 6, day: 12)
        let picked = Picked()
        let binding = SettingsClock.date(of: day) { picked.day = $0 }
        binding.wrappedValue = Date(timeIntervalSince1970: 1_812_758_400)
        #expect(picked.day == day)
        #expect(LocalDay(binding.wrappedValue, in: SettingsClock.utc) == day)
    }

    private var isMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// 2.8 and R12-6: Cancel commits nothing; it closes an untouched draft and asks about a changed one or a figure typed.
    @Test func cancelAsksWhenChangedOrTyped() {
        #if os(macOS)
        // The Mac's Cancel never asks: it closes and discards, whatever was changed or typed (the trap of REVIEW-12 finding 11).
        #expect(!Page.cancelAsks(hasChanges: false, typing: false))
        #expect(!Page.cancelAsks(hasChanges: true, typing: false))
        #expect(!Page.cancelAsks(hasChanges: false, typing: true))
        #else
        #expect(!Page.cancelAsks(hasChanges: false, typing: false))
        #expect(Page.cancelAsks(hasChanges: true, typing: false))
        #expect(Page.cancelAsks(hasChanges: false, typing: true), "typed, not committed: Cancel asks and commits nothing")
        let model = CostsSettingsSample.montanaLoop().settings()
        #expect(!Page.cancelAsks(hasChanges: model.hasChanges, typing: false), "untouched: Cancel closes")
        model.setDrivingLimit(.noLimit)
        #expect(Page.cancelAsks(hasChanges: model.hasChanges, typing: false), "changed: Cancel asks")
        #endif
    }

    /// Done commits what the fields mirror as typed in its own action, then writes, whatever the order of focus and Return.
    @Test func doneCommitsWhatIsTypedInItsOwnAction() {
        // A figure typed and Done clicked with the field still focused: the mirror holds it, Done commits it before the write.
        let focused = CostsSettingsSample.montanaLoop().settings()
        #expect(Page.done(typed: [.yourPrice: "3.5"], customAsked: false, model: focused) == .write)
        #expect(focused.values.yourPrice.text == "$3.500", "the figure is in the draft Done writes")
        // Return in the field: whether the field's own commit ran first or not, the same text again changes nothing and Done writes.
        let returned = CostsSettingsSample.montanaLoop().settings()
        #expect(returned.setYourPrice("3.5").message == nil)
        #expect(Page.done(typed: [.yourPrice: "3.5"], customAsked: false, model: returned) == .write)
        #expect(returned.values.yourPrice.text == "$3.500")
        // Done with nothing focused and nothing typed: it writes the draft as it is.
        let idle = CostsSettingsSample.premium().settings()
        #expect(Page.done(typed: [:], customAsked: false, model: idle) == .write && idle.values.yourPrice.text == "$3.199")
        // A refused figure: Done is held with the model's sentence for that field, the old price kept.
        let refused = CostsSettingsSample.premium().settings()
        #expect(Page.done(typed: [.yourPrice: "35"], customAsked: false, model: refused)
                == .refused(.yourPrice, "Enter a price from $0.500 to $20.000"))
        #expect(refused.values.yourPrice.text == "$3.199")
        // In the form's order: a refusal further down holds Done after the fields above it are taken.
        let order = CostsSettingsSample.premium().settings()
        #expect(Page.done(typed: [.budget: "200.001", .yourPrice: "3.299"], customAsked: false, model: order)
                == .refused(.budget, "Enter an amount up to $10,000,000,000.00"))
        #expect(order.values.yourPrice.text == "$3.299")
    }

    /// Done never writes a basis the screen did not show. On premium (Custom 27.5), each way out keeps the draft,
    /// the saved trip and the segment in agreement.
    @Test func emptyingCustomNeverWritesABasisTheScreenDidNotShow() {
        // Empty, then Done: Done's own commit clears the figure, the model falls back to Combined, and Done holds on Custom.
        let done = CostsSettingsSample.premium().settings()
        #expect(Page.done(typed: [.custom: ""], customAsked: false, model: done) == .heldOnCustom)
        #expect(done.values.basis == .combined && done.values.customEconomy.text == nil, "the draft fell back; nothing was written")
        // The hold then asks Custom again, as choosing it does: the model's sentence, and a second Done holds too.
        let asked = done.setBasis(.custom).message
        #expect(asked == "Enter mpg from 1.0 to 200.0")
        #expect(Page.done(typed: [:], customAsked: asked != nil, model: done) == .heldOnCustom)

        // Empty, then Cancel: Cancel commits nothing and asks; the draft is still Custom 27.5, as shown.
        let cancel = CostsSettingsSample.premium().settings()
        #expect(Page.cancelAsks(hasChanges: cancel.hasChanges, typing: true) == !isMac, "asks on the iPhone only; either way it commits nothing")
        #expect(cancel.values.basis == .custom && cancel.values.customEconomy.text != nil)

        // Empty, then Tab away, then Done: the field's own commit, not Done's, so nothing holds; the segment reads Combined before Done.
        let tab = CostsSettingsSample.premium().settings()
        #expect(Page.commit(.custom, "", to: tab, customAsked: false).leftCustom, "the commit moved the basis off Custom")
        #expect(tab.values.basis == .combined && !Page.showsCustomField(asked: false, basis: tab.values.basis), "the segment reads Combined")
        #expect(Page.done(typed: [:], customAsked: false, model: tab) == .write)

        // Empty, then a new figure, then Done: Custom 28.0, nothing held.
        let retype = CostsSettingsSample.premium().settings()
        #expect(Page.done(typed: [.custom: "28"], customAsked: false, model: retype) == .write && retype.values.basis == .custom)

        // Spaces typed while Custom is being chosen (Montana): the same hold.
        let spaces = CostsSettingsSample.montanaLoop().settings()
        let shown = spaces.setBasis(.custom).message != nil
        #expect(Page.done(typed: [.custom: "  "], customAsked: shown, model: spaces) == .heldOnCustom)
    }

    /// Combined chosen while a Custom figure is half-typed ends on Combined: the hidden field's figure is never committed, by Done
    /// or by the field going away.
    @Test func choosingCombinedDropsAHalfTypedCustomFigure() {
        let model = CostsSettingsSample.premium().settings()
        #expect(model.setBasis(.combined).message == nil && model.values.basis == .combined)
        #expect(!Page.showsCustomField(asked: false, basis: model.values.basis), "the field is gone, so its commit is dropped")
        #expect(Page.done(typed: [.custom: "28"], customAsked: false, model: model) == .write)
        #expect(model.values.basis == .combined, "Combined, as he clicked")
    }

    /// Two roles: Price here is taken only while the model offers it. A stop's role changed under a half-typed
    /// price (Fuel to Charge, or to any other kind) drops the figure with the field, so nothing is written for a stop that takes no price.
    @Test func aRoleChangedUnderATypedPriceDropsIt() throws {
        for role in [StopRole.charge, .rest] {
            let model = CostsSettingsSample.montanaLoop().road(.libby)
            #expect(ThisStopRoadSection.takesPriceHere(model.values), "a Fuel stop of a gas trip takes a price")
            model.setRole(role)
            #expect(model.values?.role == role && !ThisStopRoadSection.takesPriceHere(model.values),
                    "\(role): no field, so the field's last commit is dropped")
        }
        #expect(!ThisStopRoadSection.takesPriceHere(CostsSettingsSample.electric().road(.libby).values), "a Fuel stop, electric trip: never")
        #expect(!ThisStopRoadSection.takesPriceHere(CostsSettingsSample.electric(libby: .charge).road(.libby).values), "Charge: never")
        #expect(ThisStopRoadSection.takesPriceHere(CostsSettingsSample.noVehicle().road(.libby).values), "no vehicle yet: a Fuel stop takes one")
        #expect(!ThisStopRoadSection.takesPriceHere(CostsSettingsSample.noVehicle(libby: .charge).road(.libby).values), "Charge, no vehicle")
    }

    /// Kind's menu (2.4; R15-4) is the model's roles, Charge right after Fuel, on every trip whatever its vehicle (a stop
    /// marked by hand is offered both): the view lists `values.roles` and adds none. Charge is named "Charge" with the `ev.charger` symbol.
    @Test func kindOffersChargeAfterFuelOnEveryTrip() throws {
        let samples: [CostsSettingsSample] = [.montanaLoop(), .electric(), .noVehicle(), .plugInHybrid()]
        for sample in samples {
            let roles = try #require(sample.road(.libby).values?.roles)
            let fuel = try #require(roles.firstIndex(of: .fuel))
            #expect(roles == StopRole.allCases && roles.dropFirst(fuel + 1).first == .charge, "\(roles)")
        }
        #expect(StopRole.charge.title == "Charge" && StopRole.charge.symbol == "ev.charger")
    }

    /// A control's edge is `control/edge` (the kit's `CostsKit.edge`), never `separator/default` alone.
    /// Read from the sources, so it is skipped where they cannot be read (a simulator) and fails on the Mac if one is missing.
    @Test(.enabled(if: costsSettingsSourceRoot != nil)) func noControlOfOursIsEdgedOnlyByTheSeparator() throws {
        let root = try #require(costsSettingsSourceRoot)
        for name in ["TripSettingsForm", "TripSettingsPage", "TripSettingsRules", "TripSettingsRows", "TripSettingsChoosers", "TripVehicleChooser",
                     "ThisStopRoadSection", "StayModule"] {
            let source = try String(contentsOf: root.appending(path: "Sources/IterScreens/Costs/\(name).swift"), encoding: .utf8)
            #expect(!source.contains("IterTone.separator"), "\(name).swift edges something with the separator")
        }
        let stay = try String(contentsOf: root.appending(path: "Sources/IterScreens/Costs/StayModule.swift"), encoding: .utf8)
        #expect(stay.contains("CostsKit.edge("), "the Stay's boxes take the kit's control edge")
    }

    /// A prompt first, a warning only after a refused commit. The asked Custom field shows the model's sentence as a
    /// prompt; a refused figure shows the warning instead; a change of the figure clears the warning and the prompt is back.
    @Test func aPromptFirstAWarningOnlyAfterARefusedCommit() {
        let sentence = "Enter mpg from 1.0 to 200.0"
        #expect(Page.lines(.custom, asked: sentence, refusal: nil) == (prompt: sentence, warning: nil), "asked, nothing typed: a prompt")
        #expect(Page.lines(.custom, asked: sentence, refusal: sentence) == (prompt: nil, warning: sentence), "a refused figure: a warning")
        #expect(Page.lines(.custom, asked: nil, refusal: nil) == (prompt: nil, warning: nil))
        #expect(Page.lines(.yourPrice, asked: sentence, refusal: nil) == (prompt: nil, warning: nil), "only Custom has a prompt")
        #expect(Page.lines(.yourPrice, asked: nil, refusal: "Enter a price from $0.500 to $20.000").warning != nil)
    }

    /// Frames 16 and 17, as Summary: the Custom field shows while Custom is the basis, or while it is being chosen (the model refused it
    /// for want of a figure and kept the old basis).
    @Test func theCustomFieldShowsWhileCustomIsChosenOrBeingChosen() {
        let montana = CostsSettingsSample.montanaLoop().settings()
        #expect(montana.values.basis == .combined && !Page.showsCustomField(asked: false, basis: montana.values.basis))
        let asked = montana.setBasis(.custom).message != nil
        #expect(asked && montana.values.basis == .combined, "Custom with no figure is refused, the basis kept")
        #expect(Page.showsCustomField(asked: asked, basis: montana.values.basis))
        let premium = CostsSettingsSample.premium().settings()
        #expect(premium.values.basis == .custom && Page.showsCustomField(asked: false, basis: premium.values.basis))
    }

    /// R12-6: a vehicle added from either chooser is the one chosen, the first one into an empty Garage too;
    /// one edited, or a Cancel, changes nothing. The chosen row is read as selected.
    @Test func aVehicleAddedFromTheChooserIsChosen() {
        let id = UUID()
        #expect(VehicleChooser.vehicleToChoose(adding: true, saved: id) == id, "added, or the first added into an empty Garage")
        #expect(VehicleChooser.vehicleToChoose(adding: false, saved: id) == nil, "edited")
        #expect(VehicleChooser.vehicleToChoose(adding: true, saved: nil) == nil, "cancelled")
        #expect(VehicleChooser.traits(isChosen: true) == .isSelected && VehicleChooser.traits(isChosen: false) == [])
    }

    /// The standalone chooser writes the trip's vehicle at once as ONE undo step on the window's manager, the trip's grade cleared in the
    /// same step (`TripCostsModel.setVehicle`), and one Undo puts both back.
    @Test func choosingInTheStandaloneChooserIsOneUndoStep() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let sample = CostsSettingsSample.twoVehicles(undoManager: undo)
        let leaf = try #require(sample.garage().chooserRows.last?.id)
        sample.store.setTripCosts(TripCostFields(fuelGrade: .premium), for: sample.tripID, actionName: CostsWords.changeVehicle, undoManager: nil)
        sample.costs.refresh()
        let before = sample.store.tripCosts(sample.tripID)
        undo.beginUndoGrouping()
        TripVehicleChooser.choose(leaf, on: sample.costs)
        undo.endUndoGrouping()
        #expect(sample.store.tripCosts(sample.tripID).vehicleID == leaf && sample.store.tripCosts(sample.tripID).fuelGrade == nil)
        #expect(sample.costs.inputs?.vehicle?.id == leaf, "the chooser's mark follows at once")
        #expect(undo.undoActionName == CostsWords.changeVehicle)
        undo.undo()
        #expect(sample.store.tripCosts(sample.tripID) == before, "one Undo puts the vehicle and the grade back")
    }

    /// A guard of the sample, not of a view: the refused state the previews and references draw carries the model's three
    /// sentences, and the model kept the old values.
    @Test func theRefusedStateIsTheModelsOwn() {
        let model = CostsSettingsSample.montanaLoop().settings()
        let refused = Page.Refusals.refusing(in: model)
        #expect(refused.yourPrice == "Enter a price from $0.500 to $20.000")
        #expect(refused.custom == "Enter mpg from 1.0 to 200.0")
        #expect(refused.budget == "Enter an amount up to $10,000,000,000.00")
        let v = model.values
        #expect(v.yourPrice.text == nil && v.customEconomy.text == nil && v.nightlyBudget.text == nil, "a refused figure keeps the old one")
    }

    // MARK: Delete Vehicle from a chooser's form

    /// From Trip Settings: Delete Vehicle in the form pushed over the sheet's chooser (the form's own model, with the window's undo
    /// manager) deletes the trip's one vehicle at once as ONE undo step, "Delete Vehicle", and closes the form choosing nothing. The trip is then as the model defines with no vehicle (2.14 States): the draft's Vehicle row reads Choose Vehicle with no
    /// rows to choose, no Economy and no Fuel grade; the Costs bar's Fuel reads "–" with Choose Vehicle under it; no trip field was
    /// rewritten. One Undo brings back the vehicle and the trip's choice of it, the Fuel pair as it was, and leaves nothing to undo.
    @Test func deletingTheTripsVehicleFromTripSettingsIsOneUndoStep() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let sample = CostsSettingsSample.montanaLoop()
        let settings = sample.settings()
        let camry = try #require(settings.values.vehicleID)
        let form = try costsSavedVehicleForm(camry, in: sample, undoManager: undo)
        let trip = sample.store.tripCosts(sample.tripID), fuel = try #require(sample.costs.bar?.fuel)
        #expect(!fuel.captionIsAction, "the sample: costed on the Camry")
        var closed: [UUID?] = []
        undo.beginUndoGrouping()
        VehicleFormPage.delete(form, onClose: { closed.append($0) })
        undo.endUndoGrouping()
        #expect(closed == [nil] && VehicleChooser.vehicleToChoose(adding: false, saved: nil) == nil, "closed, nothing chosen")
        let v = settings.values
        #expect(v.vehicleRows.isEmpty && v.vehicleID == nil && v.vehicleText == CostsWords.chooseVehicle)
        #expect(v.economy.isEmpty && v.fuelGrade == nil)
        sample.costs.refresh()
        let gone = try #require(sample.costs.bar?.fuel)
        #expect(gone.value == CostsText.unknown && gone.caption == CostsWords.chooseVehicle && gone.captionIsAction)
        #expect(sample.store.tripCosts(sample.tripID) == trip, "no trip field rewritten")
        #expect(undo.undoActionName == CostsWords.deleteVehicle)
        undo.undo()
        #expect(settings.values.vehicleID == camry && settings.values.vehicleRows.map(\.id) == [camry])
        sample.costs.refresh()
        #expect(sample.costs.inputs?.vehicle?.id == camry)
        #expect(sample.costs.bar?.fuel.value == fuel.value && sample.costs.bar?.fuel.caption == fuel.caption)
        #expect(!undo.canUndo, "one step")
    }

    /// From the standalone chooser (Summary's Vehicle row, the Costs bar's Choose Vehicle), the trip on the Leaf by its own choice:
    /// Delete Vehicle in the Leaf's form takes the Leaf off the chooser's rows (the Garage model's, read from the store) at once and closes the
    /// form choosing nothing; the trip falls back to the Garage's default, the Camry, while its own field still names the Leaf. One Undo
    /// brings the Leaf back to its place and the trip back onto it, and leaves nothing to undo.
    @Test func deletingTheTripsVehicleFromTheStandaloneChooserIsOneUndoStep() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let sample = CostsSettingsSample.twoVehicles(undoManager: undo)
        let garage = sample.garage()
        let ids = garage.chooserRows.map(\.id)
        let camry = try #require(ids.first), leaf = try #require(ids.last)
        sample.store.setTripCosts(TripCostFields(vehicleID: leaf), for: sample.tripID, actionName: CostsWords.changeVehicle, undoManager: nil)
        sample.costs.refresh()
        #expect(ids.count == 2 && sample.costs.inputs?.vehicle?.id == leaf, "the sample: the trip on the Leaf")
        let form = try costsSavedVehicleForm(leaf, in: sample, undoManager: undo)
        var closed: [UUID?] = []
        undo.beginUndoGrouping()
        VehicleFormPage.delete(form, onClose: { closed.append($0) })
        undo.endUndoGrouping()
        #expect(closed == [nil] && VehicleChooser.vehicleToChoose(adding: false, saved: nil) == nil, "closed, nothing chosen")
        #expect(garage.chooserRows.map(\.id) == [camry], "the chooser's rows, read from the store, without the Leaf")
        #expect(sample.store.tripCosts(sample.tripID).vehicleID == leaf, "no trip field rewritten")
        sample.costs.refresh()
        #expect(sample.costs.inputs?.vehicle?.id == camry, "the trip on the default")
        #expect(undo.undoActionName == CostsWords.deleteVehicle)
        undo.undo()
        #expect(garage.chooserRows.map(\.id) == [camry, leaf])
        sample.costs.refresh()
        #expect(sample.costs.inputs?.vehicle?.id == leaf, "and the trip back on it")
        #expect(!undo.canUndo, "one step")
    }

    // MARK: Built, measured

    private func probe(_ view: some View, height: CGFloat = 2_400) async throws -> LayoutProbe {
        try await CostsSnapshot.frames(view.environment(\.locale, CostsSettingsSample.english), width: PanelSize.inspector, height: height)
    }

    /// Each part was built, each starts below the one before it, and the probe saw at least these (an empty render fails here).
    private func expectInOrder(_ probe: LayoutProbe, _ names: [String], sourceLocation: SourceLocation = #_sourceLocation) throws {
        let frames = try names.map { try #require(probe.frame($0), "\($0) was not built", sourceLocation: sourceLocation) }
        for (index, pair) in zip(frames, frames.dropFirst()).enumerated() {
            #expect(pair.0.minY < pair.1.minY, "\(names[index]) \(pair.0) is not above \(names[index + 1]) \(pair.1)", sourceLocation: sourceLocation)
        }
    }

    private func expectAbsent(_ probe: LayoutProbe, _ names: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        for name in names { #expect(probe.frame(name) == nil, "\(name) was built", sourceLocation: sourceLocation) }
    }

    /// `inner` sits inside `outer` (half a point of rounding) and, when named, below `above`.
    private func expectInside(_ probe: LayoutProbe, _ inner: String, _ outer: String, below above: String? = nil,
                              sourceLocation: SourceLocation = #_sourceLocation) throws {
        let i = try #require(probe.frame(inner), "\(inner)", sourceLocation: sourceLocation)
        let o = try #require(probe.frame(outer), "\(outer)", sourceLocation: sourceLocation)
        #expect(o.insetBy(dx: -0.5, dy: -0.5).contains(i), "\(inner) \(i) is not in \(outer) \(o)", sourceLocation: sourceLocation)
        guard let above else { return }
        let a = try #require(probe.frame(above), "\(above)", sourceLocation: sourceLocation)
        #expect(i.minY >= a.maxY - 0.5, "\(inner) \(i) is not under \(above) \(a)", sourceLocation: sourceLocation)
    }

    // MARK: Trip Settings

    /// Frame 19 and 2.13: every row in DESIGN's sections and order, "Different start on a day" one row; nothing a Camry on Combined does
    /// not use (no Custom field, no plug-in note), and no Avoid tolls, Avoid highways or range check (no probe for them exists).
    @Test func tripSettingsBuildsDesignsRowsInOrder() async throws {
        let model = CostsSettingsSample.montanaLoop().settings()
        #expect(model.values.dayCount == 2 && model.values.startPlaceText == "Great Falls", "the sample")
        let rows: [Page.SettingsSection: [String]] = [
            .trip: ["settings.name", "settings.startDate", "settings.days", "settings.startPlace", "settings.folder"],
            .eachDay: ["settings.dayStart", "settings.differentStart", "settings.latestArrival", "settings.drivingLimit"],
            .vehicle: ["settings.vehicle", "settings.economy", "settings.grade", "settings.yourPrice", "settings.regional"],
            .lodging: ["settings.budget"],
            .shownIn: ["settings.units", "settings.timeFormat", "settings.timeZones"],
        ]
        let p = try await probe(costsSettingsPage(model))
        // The sections in the page's one ordered list (`sectionOrder`), so a change of order is that one line and nothing here.
        try expectInOrder(p, Page.sectionOrder.flatMap { rows[$0] ?? [] })
        #expect(Set(Page.sectionOrder) == Set(rows.keys), "every section drawn once")
        expectAbsent(p, ["settings.newArea", "settings.day.0", "settings.latestArrival.time", "settings.daysWarning", "settings.custom", "settings.phevNote",
                         "settings.yourPrice.field.useAverages", "settings.yourPrice.field.error"])
    }

    /// DESIGN 2.13: "Drive into a new area" is stored but not placed until its semantics land; hidden by default, drawn last in Each day
    /// when the placement package turns it on.
    @Test func driveIntoANewAreaIsDrawnOnlyWhenPlaced() async throws {
        let hidden = try await probe(costsSettingsPage(CostsSettingsSample.premium().settings()))
        try expectInOrder(hidden, ["settings.drivingLimit", "settings.budget"])
        expectAbsent(hidden, ["settings.newArea"])
        let placed = try await probe(costsSettingsPage(CostsSettingsSample.premium().settings(), showsDriveIntoNewArea: true))
        try expectInOrder(placed, ["settings.drivingLimit", "settings.newArea", "settings.budget"])
    }

    /// Your price easy to find once the trip is set up (DESIGN 2.13, R15-2): Vehicle and fuel is the first section, so Your price comes
    /// before the trip's own name, and it stands where it stood whatever the trip's length.
    @Test func yourPriceComesFirstAndDoesNotMoveWithTheTripsLength() async throws {
        let twoDays = CostsSettingsSample.montanaLoop().settings()
        let fourteenDays = CostsSettingsSample.montanaLoop().settings()
        fourteenDays.setDayCount(14)
        #expect(fourteenDays.values.dayCount == 14 && fourteenDays.values.stopsMovedWarning == nil)
        let p = try await probe(costsSettingsPage(twoDays))
        try expectInOrder(p, ["settings.vehicle", "settings.yourPrice", "settings.name"])
        #expect(Page.sectionOrder.first == .vehicle, "the first section the sheet draws")
        let short = try #require(p.frame("settings.yourPrice"))
        let long = try #require(try await probe(costsSettingsPage(fourteenDays)).frame("settings.yourPrice"))
        #expect(abs(short.minY - long.minY) <= 0.5, "Your price at \(short.minY) on 2 days, \(long.minY) on 14")
    }

    /// While Your price has focus, the field says what an entry would replace, in the model's words under its box: "Replaces the regional
    /// average on 5 legs" on Montana, whose five legs the week's average prices; never at rest. Drawn as the focused look draws it.
    @Test func yourPriceSaysWhatItWouldReplaceWhileFocused() async throws {
        let model = CostsSettingsSample.montanaLoop().settings()
        let field = model.values.yourPrice
        #expect(field.focusCaption == "Replaces the regional average on 5 legs")
        #expect(InlineValueField.focusCaption(field, focused: true) == field.focusCaption)
        #expect(InlineValueField.focusCaption(field, focused: false) == nil, "never at rest")
        let focused = try await probe(costsSettingsPage(model).environment(\.iterShowsFocusRing, true))
        try expectInside(focused, "settings.yourPrice.field.focusCaption", "settings.yourPrice", below: "settings.yourPrice.field.box")
        let rest = try await probe(costsSettingsPage(model))
        expectAbsent(rest, ["settings.yourPrice.field.focusCaption"])
    }

    /// 2.13: Days made shorter than the stops need says what moves, under Days, before Start place.
    @Test func aShorterTripSaysWhatMovesUnderDays() async throws {
        let model = CostsSettingsSample.montanaLoop().settings()
        model.setDayCount(1)
        #expect(model.values.stopsMovedWarning != nil, "the sample's Day 2 has stops")
        let p = try await probe(costsSettingsPage(model))
        try expectInOrder(p, ["settings.days", "settings.daysWarning", "settings.startPlace"])
    }

    /// "Different start on a day", pushed: each day its own row, Day 1 on the trip's start ("Trip default"), Day 2 its own 7:00 AM.
    @Test func eachDaysStartIsItsOwnRowOnItsLevel() async throws {
        let premium = CostsSettingsSample.premium().settings()
        #expect(premium.values.overrides[1] == LocalTime(hour: 7, minute: 0) && premium.values.overrides[0] == nil, "the sample")
        let p = try await probe(costsWholeForm(DayStartsPage(model: premium)), height: 600)
        try expectInOrder(p, ["settings.day.0", "settings.day.1"])
        try expectInside(p, "settings.day.0.default", "settings.day.0")
        try expectInside(p, "settings.day.1.time", "settings.day.1")
        expectAbsent(p, ["settings.day.0.time", "settings.day.1.default", "settings.day.2"])
    }

    /// An empty Garage: the Vehicle row (Choose Vehicle) and a gas price, no Economy, Custom or Fuel grade.
    @Test func withNoVehicleThereIsNoEconomyOrGrade() async throws {
        let p = try await probe(costsSettingsPage(CostsSettingsSample.noVehicle().settings()))
        try expectInOrder(p, ["settings.vehicle", "settings.yourPrice", "settings.budget"])
        expectAbsent(p, ["settings.economy", "settings.custom", "settings.grade"])
    }

    /// His price typed: Use Averages with the field. The source off: the last price offered under an empty field.
    @Test func aTypedPriceOffersUseAveragesAndALastPriceIsOffered() async throws {
        let typed = try await probe(costsSettingsPage(CostsSettingsSample.premium().settings()))
        try expectInside(typed, "settings.yourPrice.field.useAverages", "settings.yourPrice")
        let off = CostsSettingsSample.off().settings()
        #expect(off.values.yourPrice.text == nil)
        let offProbe = try await probe(costsSettingsPage(off))
        try expectInside(offProbe, "settings.yourPrice.field.suggestion", "settings.yourPrice", below: "settings.yourPrice.field.box")
        expectAbsent(offProbe, ["settings.yourPrice.field.useAverages"])
    }

    /// An electric vehicle: its one price, Your price per kWh, with its last price; no Economy, Fuel grade or regional rows.
    @Test func anElectricTripHasOnlyItsKilowattHourPrice() async throws {
        let model = CostsSettingsSample.electric().settings()
        #expect(model.values.yourPrice.spokenLabel == "Electricity price")
        let p = try await probe(costsSettingsPage(model))
        try expectInOrder(p, ["settings.vehicle", "settings.yourPrice", "settings.yourPrice.field.suggestion", "settings.budget"])
        expectAbsent(p, ["settings.economy", "settings.custom", "settings.grade", "settings.regional"])
    }

    /// A plug-in hybrid: "Costed on gas only." under Economy, then its Fuel grade and its one price, Your price per gallon: it
    /// has no second price, because nothing costs it on electricity.
    @Test func aPlugInHybridSaysItIsCostedOnGasOnly() async throws {
        let model = CostsSettingsSample.plugInHybrid().settings()
        #expect(model.values.phevNote == "Costed on gas only." && model.values.yourPrice.unit == "per gallon")
        let p = try await probe(costsSettingsPage(model))
        try expectInOrder(p, ["settings.economy", "settings.phevNote", "settings.grade", "settings.yourPrice", "settings.budget"])
        expectAbsent(p, ["settings.custom"])
    }

    /// Every row away from its default on the first screen: the Custom field under Economy, Latest arrival's time.
    @Test func everyEditedRowShowsItsValue() async throws {
        let model = CostsSettingsSample.premium().settings()
        let v = model.values
        #expect(v.fuelGrade == .premium && v.drivingLimit == .noLimit && v.latestArrivalOn, "the sample")
        let p = try await probe(costsSettingsPage(model))
        try expectInOrder(p, ["settings.economy", "settings.custom", "settings.grade"])
        try expectInside(p, "settings.latestArrival.time", "settings.latestArrival")
    }

    /// A refused figure keeps the old one and says why in its own row, under its box: the Custom figure, the price, the budget.
    @Test func refusedFiguresSayWhyInTheirOwnRows() async throws {
        let model = CostsSettingsSample.premium().settings()
        let p = try await probe(costsSettingsPage(model, refused: .refusing(in: model)))
        for field in ["custom", "yourPrice", "budget"] {
            try expectInside(p, "settings.\(field).field.error", "settings.\(field)", below: "settings.\(field).field.box")
        }
    }

    // MARK: The choosers

    /// Start place's choices: every place the model offers, None first, one row each in its order, the trip's checked; Current Location
    /// and Search… after them, each only with its closure.
    @Test func theStartPlaceChooserOffersTheModelsPlaces() async throws {
        let v = CostsSettingsSample.montanaLoop().settings().values
        #expect(v.startPlaces.first?.id == nil && v.startPlaces.first?.name == CostsWords.noStartPlace)
        let chosen = try #require(v.startPlaces.firstIndex { $0.id == v.startPlaceID && $0.id != nil })
        func chooser(location: Bool, search: Bool) async throws -> LayoutProbe {
            let view = StartPlaceChooser(places: v.startPlaces, chosen: v.startPlaceID, onChoose: { _ in },
                                         useCurrentLocation: location ? { nil } : nil, searchStartPlace: search ? { nil } : nil)
            return try await probe(costsWholeForm(view), height: 900)
        }
        let rows = v.startPlaces.indices.map { "chooser.row.\($0)" }
        let both = try await chooser(location: true, search: true)
        try expectInOrder(both, rows + ["chooser.currentLocation", "chooser.search"])
        #expect(both.frame("chooser.row.\(v.startPlaces.count)") == nil)
        for index in v.startPlaces.indices {
            #expect((both.frame("chooser.row.\(index).check") != nil) == (index == chosen), "row \(index)'s checkmark")
        }
        let searchOnly = try await chooser(location: false, search: true)
        try expectInOrder(searchOnly, [rows[rows.count - 1], "chooser.search"])
        expectAbsent(searchOnly, ["chooser.currentLocation"])
        let neither = try await chooser(location: false, search: false)
        try expectInOrder(neither, rows)
        expectAbsent(neither, ["chooser.currentLocation", "chooser.search"])
    }

    /// The Vehicle row's level: the Garage's rows (the Garage's own), the trip's checked, each with its own Edit Vehicle beside it; Add Vehicle
    /// under them. Edit and Add only with the Garage's pages.
    @Test func theVehicleChooserListsTheGarage() async throws {
        let v = CostsSettingsSample.twoVehicles().settings().values
        #expect(v.vehicleRows.count == 2 && v.vehicleRows.first?.id == v.vehicleID, "the sample")
        func chooser(forms: Bool) async throws -> LayoutProbe {
            let view = VehicleChooser(rows: v.vehicleRows, chosen: v.vehicleID, onChoose: { _ in }, onAddVehicle: forms ? {} : nil,
                                      onEditVehicle: forms ? { _ in } : nil)
            return try await probe(costsWholeForm(view), height: 600)
        }
        let full = try await chooser(forms: true)
        try expectInOrder(full, ["chooser.row.0", "chooser.row.1", "garage.add"])
        #expect(full.frame("chooser.row.0.check") != nil && full.frame("chooser.row.1.check") == nil)
        for (index, row) in v.vehicleRows.enumerated() { try expectInside(full, costsEditProbe(index, row), "chooser.row.\(index)") }
        let plain = try await chooser(forms: false)
        try expectInOrder(plain, ["chooser.row.0", "chooser.row.1"])
        expectAbsent(plain, ["garage.add", costsEditProbe(0, v.vehicleRows[0]), "chooser.empty"])
    }

    /// An empty Garage is the Garage's empty state (2.14), with Add Vehicle only where the host gives it.
    @Test func anEmptyGarageSaysSo() async throws {
        let offered = try await probe(VehicleChooser(rows: [], chosen: nil, onChoose: { _ in }, onAddVehicle: {}), height: 600)
        try expectInside(offered, "garage.add", "chooser.empty")
        let bare = try await probe(VehicleChooser(rows: [], chosen: nil, onChoose: { _ in }), height: 600)
        #expect(bare.frame("chooser.empty") != nil)
        expectAbsent(bare, ["garage.add", "chooser.row.0"])
    }

    /// The standalone chooser (Summary's Vehicle row, the Costs bar's Choose Vehicle) on the Garage's own model, with no Trip Settings
    /// model at all: the trip's vehicle marked; each row's choose target and its Edit control separate, side by side, each at least the
    /// platform's minimum on the control's own label; Add Vehicle under the rows; an empty Garage shows Add Vehicle alone.
    @Test func theStandaloneChooserStandsAlone() async throws {
        let sample = CostsSettingsSample.twoVehicles()
        let garage = sample.garage()
        #expect(garage.chooserRows.count == 2 && sample.costs.inputs?.vehicle?.id == garage.chooserRows.first?.id, "the Camry is the trip's")
        let chooser = TripVehicleChooser(costs: sample.costs, garage: garage, makePicker: { nil }, makeForm: { _ in nil })
        let p = try await probe(costsWholeForm(chooser), height: 600)
        try expectInOrder(p, ["chooser.row.0", "chooser.row.1", "garage.add"])
        #expect(p.frame("chooser.row.0.check") != nil && p.frame("chooser.row.1.check") == nil, "the trip's vehicle marked, the other not")
        for (index, row) in garage.chooserRows.enumerated() {
            let choose = try #require(p.frame("chooser.row.\(index).choose")), edit = try #require(p.frame(costsEditProbe(index, row)))
            #expect(choose.maxX <= edit.minX + 0.5 && !choose.insetBy(dx: 0.5, dy: 0.5).intersects(edit), "two targets: \(choose), \(edit)")
            #expect(choose.height >= IterSize.hitTargetPlatform - 0.5)
            #expect(edit.height >= IterSize.hitTargetPlatform - 0.5 && edit.width >= IterSize.hitTargetPlatform - 0.5)
        }
        let empty = CostsSettingsSample.noVehicle()
        let alone = try await probe(TripVehicleChooser(costs: empty.costs, garage: empty.garage(), makePicker: { nil }, makeForm: { _ in nil }),
                                    height: 600)
        try expectInside(alone, "garage.add", "chooser.empty")
        expectAbsent(alone, ["chooser.row.0"])
    }

    /// Delete Vehicle, drawn: each view made before the delete draws the Garage after it, holding no copy of its rows. From Trip Settings (Montana,
    /// its one vehicle deleted): the sheet's chooser level is the Garage's empty state with Add Vehicle, and the page underneath keeps its
    /// Vehicle row with no Economy and no Fuel grade; after one Undo the level has the Camry again, marked. From the standalone chooser (the
    /// trip on the Leaf, the Leaf deleted): one row, the Camry, marked as the trip's now.
    @Test func afterADeleteTheChooserAndThePageUnderneathDrawWhatIsLeft() async throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let montana = CostsSettingsSample.montanaLoop()
        let settings = montana.settings(), garage = montana.garage(undoManager: undo)
        let camry = try #require(settings.values.vehicleID)
        let level = TripSettingsLevelPage(level: .vehicles, model: settings, onAddVehicle: {}, onEditVehicle: { _ in })
        let page = costsSettingsPage(settings)
        undo.beginUndoGrouping()
        garage.delete(camry)
        undo.endUndoGrouping()
        let emptied = try await probe(level, height: 600)
        try expectInside(emptied, "garage.add", "chooser.empty")
        expectAbsent(emptied, ["chooser.row.0"])
        let underneath = try await probe(page)
        try expectInOrder(underneath, ["settings.vehicle", "settings.yourPrice", "settings.budget"])
        expectAbsent(underneath, ["settings.economy", "settings.custom", "settings.grade"])
        undo.undo()
        let back = try await probe(costsWholeForm(level), height: 600)
        try expectInOrder(back, ["chooser.row.0", "garage.add"])
        #expect(back.frame("chooser.row.0.check") != nil, "the Camry, the draft's again")
        expectAbsent(back, ["chooser.row.1", "chooser.empty"])

        let two = CostsSettingsSample.twoVehicles()
        let twoGarage = two.garage()
        let leaf = try #require(twoGarage.chooserRows.last?.id)
        two.store.setTripCosts(TripCostFields(vehicleID: leaf), for: two.tripID, actionName: CostsWords.changeVehicle, undoManager: nil)
        two.costs.refresh()
        let chooser = TripVehicleChooser(costs: two.costs, garage: twoGarage, makePicker: { nil }, makeForm: { _ in nil })
        let before = try await probe(costsWholeForm(chooser), height: 600)
        #expect(before.frame("chooser.row.0.check") == nil && before.frame("chooser.row.1.check") != nil, "the sample: the Leaf marked")
        twoGarage.delete(leaf)
        two.costs.refresh()
        let after = try await probe(costsWholeForm(chooser), height: 600)
        try expectInOrder(after, ["chooser.row.0", "garage.add"])
        #expect(after.frame("chooser.row.0.check") != nil, "the Camry, the trip's now, marked")
        expectAbsent(after, ["chooser.row.1", "chooser.empty"])
    }

    // MARK: The stop's road section

    /// Libby, a Fuel stop (2.4): Price here first, then the three distances, Kind, Skip; nothing typed, nothing to clear.
    @Test func aFuelStopOpensWithPriceHere() async throws {
        let model = CostsSettingsSample.montanaLoop().road(.libby)
        let price = try #require(model.values?.priceHere)
        #expect(price.label == "Regular" && price.unit == "per gallon" && price.text == nil)
        let p = try await probe(costsStopCard(model), height: 800)
        try expectInOrder(p, ["road.priceHere", "road.distances", "road.kind", "road.skip"])
        try expectInOrder(p, ["road.priceHere.header", "road.field.box"])
        try expectInside(p, "road.field.box", "road.priceHere")
        expectAbsent(p, ["road.clear", "road.chooseVehicle", "road.field.error"])
    }

    /// Typed: Clear beside the field, level with its box. Refused: the sentence under the box.
    @Test func aTypedPriceHereHasClearAndARefusedOneSaysWhy() async throws {
        let typed = try await probe(costsStopCard(CostsSettingsSample.libbyTyped().road(.libby)), height: 800)
        let clear = try #require(typed.frame("road.clear")), box = try #require(typed.frame("road.field.box"))
        #expect(clear.minY < box.maxY && box.minY < clear.maxY && clear.minX >= box.maxX, "Clear beside the box: \(clear), \(box)")
        let model = CostsSettingsSample.montanaLoop().road(.libby)
        let refused = try await probe(costsStopCard(model, refused: model.setPriceHere("35").message), height: 800)
        try expectInside(refused, "road.field.error", "road.priceHere", below: "road.field.box")
    }

    /// No vehicle yet, at a Fuel stop: the price field, labelled "Price here" itself (so no header repeats it), and Choose Vehicle under
    /// it, both in Price here's block. At a Charge stop with no vehicle, which never takes a price: Choose Vehicle alone under Kind. Neither
    /// has a line under Kind. An electric trip's Fuel stop, any Charge stop with a vehicle, a stop that is not for energy: no Price here at
    /// all, and no Choose Vehicle.
    @Test func priceHereIsChooseVehicleOrAbsentWhenItCannotPrice() async throws {
        let fuel = CostsSettingsSample.noVehicle().road(.libby), fuelValues = try #require(fuel.values)
        let field = try #require(fuelValues.priceHere, "a Fuel stop with no vehicle yet takes a price")
        #expect(field.label == "Price here" && field.unit == "per gallon" && field.text == nil)
        #expect(fuelValues.role == .fuel && fuelValues.showsChooseVehicle && fuelValues.refillNote == nil)
        #expect(ThisStopRoadSection.chooseVehiclePlace(fuelValues) == .priceHere)
        let none = try await probe(costsStopCard(fuel), height: 800)
        try expectInOrder(none, ["road.priceHere", "road.distances", "road.kind", "road.skip"])
        try expectInOrder(none, ["road.field.box", "road.chooseVehicle"])
        try expectInside(none, "road.field.box", "road.priceHere")
        try expectInside(none, "road.chooseVehicle", "road.priceHere")
        expectAbsent(none, ["road.priceHere.header", "road.refillNote"])
        let charge = CostsSettingsSample.noVehicle(libby: .charge).road(.libby), chargeValues = try #require(charge.values)
        #expect(chargeValues.role == .charge && chargeValues.showsChooseVehicle && chargeValues.refillNote == nil)
        #expect(ThisStopRoadSection.chooseVehiclePlace(chargeValues) == .underKind)
        let alone = try await probe(costsStopCard(charge), height: 800)
        try expectInOrder(alone, ["road.distances", "road.kind", "road.chooseVehicle", "road.skip"])
        expectAbsent(alone, ["road.priceHere", "road.field.box", "road.refillNote"])
        for model in [CostsSettingsSample.electric().road(.libby), CostsSettingsSample.electric(libby: .charge).road(.libby),
                      CostsSettingsSample.libbyCharge().road(.libby), CostsSettingsSample.montanaLoop().road(.sandpoint)] {
            let v = try #require(model.values)
            #expect(ThisStopRoadSection.chooseVehiclePlace(v) == nil, "a vehicle, or not for energy: no Choose Vehicle")
            let p = try await probe(costsStopCard(model), height: 800)
            try expectInOrder(p, ["road.distances", "road.kind", "road.skip"])
            expectAbsent(p, ["road.priceHere", "road.chooseVehicle", "road.field.box"])
        }
        #expect(CostsSettingsSample.montanaLoop().road(.sandpoint).values?.threeDistances
                == "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls")
    }

    /// A stop whose role does not refill the trip's vehicle: a Fuel stop on the electric trip, a Charge stop on the Camry's.
    /// The model's sentence is ONE line under Kind and above Skip, with no Price here and no Choose Vehicle; a Charge stop on the electric
    /// trip, which refills it, has no line. The words are the model's (`values.refillNote`), drawn as they are.
    @Test func aStopThatDoesNotRefillThisVehicleSaysSoUnderKind() async throws {
        let sentence = "Does not count as a refill for this trip's vehicle"
        let mismatched: [(StopRole, StopRoadModel)] = [(.fuel, CostsSettingsSample.electric().road(.libby)),
                                                       (.charge, CostsSettingsSample.libbyCharge().road(.libby))]
        for (role, model) in mismatched {
            let v = try #require(model.values)
            #expect(v.role == role && v.refillNote == sentence && v.priceHere == nil && !v.showsChooseVehicle, "\(role)")
            let p = try await probe(costsStopCard(model), height: 800)
            try expectInOrder(p, ["road.distances", "road.kind", "road.refillNote", "road.skip"])
            let kind = try #require(p.frame("road.kind")), note = try #require(p.frame("road.refillNote"))
            #expect(note.minX >= kind.minX - 0.5 && note.maxX <= kind.maxX + 0.5, "under Kind, within the section: \(note), \(kind)")
            expectAbsent(p, ["road.priceHere", "road.chooseVehicle", "road.field.box"])
        }
        let charging = CostsSettingsSample.electric(libby: .charge).road(.libby)
        #expect(charging.values?.role == .charge && charging.values?.refillNote == nil && charging.values?.priceHere == nil)
        let p = try await probe(costsStopCard(charging), height: 800)
        try expectInOrder(p, ["road.kind", "road.skip"])
        expectAbsent(p, ["road.refillNote", "road.priceHere", "road.chooseVehicle"])
    }

    /// The line under Kind is the model's (`StopRoadValues.refillNote`): the road section spells none of it and reads no constant for it.
    /// Read from the source, so it is skipped where the sources cannot be read (a simulator) and fails on the Mac if the file is missing.
    @Test(.enabled(if: costsSettingsSourceRoot != nil)) func theRoadSectionHoldsNoCopyOfTheRefillLine() throws {
        let root = try #require(costsSettingsSourceRoot)
        let source = try String(contentsOf: root.appending(path: "Sources/IterScreens/Costs/ThisStopRoadSection.swift"), encoding: .utf8)
        #expect(source.contains("v.refillNote"), "the line is read from the values")
        #expect(!source.contains("notARefill") && !source.contains("Does not count"), "no copy of the model's words")
    }

    // MARK: The Stay module

    /// The frame's Stay: Nights, Total price, Confirmation, Booking link with Open beside it, Notes, More from Apple Maps, Remove Booking; no
    /// budget line with no budget, no in-trip line for a stay inside the trip.
    @Test func whitefishIsBuiltAsTheFrame() async throws {
        let model = CostsSettingsSample.stay(totalCents: 18_900, booked: true).stay()
        let v = try #require(model.values)
        #expect(v.total.unit == "$189.00 per night" && v.bookingLink != nil && v.hasBooking, "the sample")
        let p = try await probe(StayModule(model: model, onMoreFromAppleMaps: {}), height: 900)
        try expectInOrder(p, ["stay.nights", "stay.total", "stay.confirmation", "stay.link", "stay.notes", "stay.appleMaps", "stay.remove"])
        try expectInside(p, "stay.link.open", "stay.link", below: "stay.confirmation")
        expectAbsent(p, ["stay.warning", "stay.inTrip", "stay.total.field.error", "stay.confirmation.open", "stay.notes.open"])
    }

    /// Over the budget: the warning under Total price, before Confirmation. Past the trip's end: the in-trip line inside Nights.
    @Test func overBudgetAndPastTheTripAreSaidWhereTheyBelong() async throws {
        let model = CostsSettingsSample.stay(nights: 3, totalCents: 63_600, budgetCents: 20_000).stay()
        let v = try #require(model.values)
        #expect(v.budgetWarning == "Over your $200.00 a night budget by $36.00 for 3 nights" && v.inTripNote == "2 of 3 nights in this trip")
        let p = try await probe(StayModule(model: model, onMoreFromAppleMaps: {}), height: 900)
        try expectInOrder(p, ["stay.nights", "stay.total", "stay.warning", "stay.confirmation"])
        try expectInside(p, "stay.inTrip", "stay.nights")
    }

    /// Unpriced: the Total price field with its prompt; no Open without a link, no Apple Maps row without a Place ID. A refused total: its
    /// sentence under the box.
    @Test func anUnpricedStayIsAnEmptyFieldAndARefusedTotalSaysWhy() async throws {
        let unpriced = CostsSettingsSample.stay(totalCents: nil).stay()
        #expect(unpriced.values?.total.text == nil && unpriced.values?.total.prompt == CostsWords.addPrompt)
        let p = try await probe(StayModule(model: unpriced, onMoreFromAppleMaps: {}), height: 900)
        try expectInOrder(p, ["stay.total", "stay.link", "stay.remove"])
        expectAbsent(p, ["stay.appleMaps", "stay.warning", "stay.link.open"])
        let priced = CostsSettingsSample.stay(totalCents: 18_900).stay()
        let refused = try await probe(StayModule(model: priced, onMoreFromAppleMaps: {}, refused: priced.setTotal("189.505").message), height: 900)
        try expectInside(refused, "stay.total.field.error", "stay.total", below: "stay.total.field.box")
    }

    // MARK: Targets

    /// DESIGN 9: every control these views draw is at least the platform's minimum target (`IterSize.hitTargetPlatform`: 44 on iOS, 28 on
    /// the Mac), so the same test holds on both: the drill-in rows, the price and figure fields' boxes, Use Averages and the suggestion
    /// row, Price here's Clear and Choose Vehicle, the Stay's boxes and buttons, and each chooser's choose targets and Edit buttons, Add
    /// Vehicle and its find rows, each measured on its own label or box. The house rule (RULINGS-REVIEW-9 R1): a segmented picker, a menu
    /// picker, a switch, a stepper and a compact date picker keep the system's own size inside a row at least 44 [28] high, so Kind, Skip
    /// and Latest arrival are measured on their rows; a frames test cannot see a system control's own hit area.
    @Test func everyTargetIsAtLeastThePlatformsMinimum() async throws {
        func tall(_ p: LayoutProbe, _ names: [String], wide: Bool = false, sourceLocation: SourceLocation = #_sourceLocation) throws {
            for name in names {
                let frame = try #require(p.frame(name), "\(name)", sourceLocation: sourceLocation)
                #expect(frame.height >= IterSize.hitTargetPlatform - 0.5, "\(name) \(frame)", sourceLocation: sourceLocation)
                if wide { #expect(frame.width >= IterSize.hitTargetPlatform - 0.5, "\(name) \(frame)", sourceLocation: sourceLocation) }
            }
        }
        try tall(try await probe(costsSettingsPage(CostsSettingsSample.montanaLoop().settings())),
                 ["settings.startPlace", "settings.differentStart", "settings.vehicle", "settings.latestArrival", "settings.yourPrice.field.box",
                  "settings.budget.field.box"])
        try tall(try await probe(costsSettingsPage(CostsSettingsSample.premium().settings())),
                 ["settings.custom.field.box", "settings.yourPrice.field.useAverages"])
        try tall(try await probe(costsSettingsPage(CostsSettingsSample.off().settings())), ["settings.yourPrice.field.suggestion"])
        try tall(try await probe(costsStopCard(CostsSettingsSample.libbyTyped().road(.libby)), height: 800),
                 ["road.clear", "road.kind", "road.skip", "road.field.box"])
        try tall(try await probe(costsStopCard(CostsSettingsSample.noVehicle().road(.libby)), height: 800), ["road.chooseVehicle"])
        try tall(try await probe(costsStopCard(CostsSettingsSample.noVehicle(libby: .charge).road(.libby)), height: 800), ["road.chooseVehicle"])
        try tall(try await probe(StayModule(model: CostsSettingsSample.stay(totalCents: 18_900, booked: true).stay(), onMoreFromAppleMaps: {}),
                                 height: 900),
                 ["stay.appleMaps", "stay.remove", "stay.confirmation.box", "stay.link.box", "stay.link.open", "stay.notes.box", "stay.total.field.box"])
        let v = CostsSettingsSample.twoVehicles().settings().values
        let vehicles = try await probe(costsWholeForm(VehicleChooser(rows: v.vehicleRows, chosen: v.vehicleID, onChoose: { _ in },
                                                                     onAddVehicle: {}, onEditVehicle: { _ in })), height: 600)
        try tall(vehicles, ["chooser.row.0.choose", "chooser.row.1.choose", "garage.add"])
        try tall(vehicles, v.vehicleRows.enumerated().map { costsEditProbe($0.offset, $0.element) }, wide: true)
        let empty = try await probe(VehicleChooser(rows: [], chosen: nil, onChoose: { _ in }, onAddVehicle: {}), height: 600)
        try tall(empty, ["garage.add"])
        let places = CostsSettingsSample.montanaLoop().settings().values
        try tall(try await probe(costsWholeForm(StartPlaceChooser(places: places.startPlaces, chosen: places.startPlaceID, onChoose: { _ in },
                                                                  useCurrentLocation: { nil }, searchStartPlace: { nil })), height: 900),
                 places.startPlaces.indices.map { "chooser.row.\($0)" } + ["chooser.currentLocation", "chooser.search"])
    }

    #if os(iOS)
    /// R6 (RULINGS-REVIEW-9): at accessibility 2 and 3 on a 375 pt phone (the module 343 wide inside the panel's 16 pt margins), Kind's
    /// name beside its menu keeps its word whole, whichever kind each stop shows: its frame at least as wide as the word. iOS only: the
    /// Mac's type does not scale.
    @Test func kindsNameStaysWholeAtAccessibilitySizes() async throws {
        let sample = CostsSettingsSample.montanaLoop()
        for size in [DynamicTypeSize.accessibility2, .accessibility3] {
            let word = try await costsWidestWord(in: CostsWords.kindRow, font: IterFont.subheadline, size: size)
            for stop in [CostsSettingsSample.StopName.logan, .lodge, .libby, .sandpoint] {
                let card = costsStopCard(sample.road(stop)).environment(\.locale, CostsSettingsSample.english).environment(\.dynamicTypeSize, size)
                let frames = try await CostsSnapshot.frames(card, width: 343, height: 1_600)
                let label = try #require(frames.frame("road.kindLabel"), "\(stop) at \(size)")
                print("measured: Kind at \(size), \(stop): \(label.width) wide, the word needs \(word)")
                #expect(label.width >= word - 0.5, "\(stop) at \(size): \"Kind\" \(label.width) wide, the word needs \(word)")
            }
        }
    }
    #endif

    /// R6 (RULINGS-REVIEW-9): Kind's name beside its menu at the standard sizes and over it from accessibility1. A layout switch, measured on
    /// any platform (the Mac reads the size, though it does not scale its text).
    @Test func kindsNameGoesOverItsMenuAtAccessibilitySizes() async throws {
        let sizes: [(DynamicTypeSize, stacked: Bool)] = [(.large, false), (.accessibility1, true)]
        for (size, stacked) in sizes {
            let card = costsStopCard(CostsSettingsSample.montanaLoop().road(.lodge)).environment(\.dynamicTypeSize, size)
            let frames = try await CostsSnapshot.frames(card, width: 343, height: 1_600)
            let label = try #require(frames.frame("road.kindLabel"), "\(size)"), menu = try #require(frames.frame("road.kindMenu"), "\(size)")
            if stacked {
                #expect(label.maxY <= menu.minY + 0.5, "\(size): \(label) over \(menu)")
            } else {
                #expect(label.minY < menu.maxY && menu.minY < label.maxY, "\(size): \(label) beside \(menu)")
            }
        }
    }
}

/// A saved vehicle's form as the chooser's Edit pushes it (`makeVehicleFormModel(store:editing:undoManager:)`, here without the bundle's
/// catalogue, which Delete does not read), with the window's undo manager: the form that offers Delete Vehicle.
@MainActor
private func costsSavedVehicleForm(_ id: UUID, in sample: CostsSettingsSample, undoManager: UndoManager?) throws -> VehicleFormModel {
    let vehicle = try #require(sample.store.vehicles.first { $0.vehicle.id == id }?.vehicle, "the vehicle is in the Garage")
    let form = VehicleFormModel(store: sample.store, catalog: nil, editing: vehicle, locale: sample.locale, undoManager: undoManager)
    #expect(form.canDelete && form.vehicleID == id, "a saved vehicle's form, which shows Delete Vehicle")
    return form
}

/// Where a chooser row's Edit button reports: the Garage's own name for it (`garage.edit.<title>`), under the row's prefix.
private func costsEditProbe(_ index: Int, _ row: GarageRowValue) -> String { "chooser.row.\(index).garage.edit.\(row.title)" }

/// What a picker's binding hands back, kept on the main actor where the binding runs.
@MainActor
private final class Picked {
    var day: LocalDay?
}

/// The package's root (the folder holding `Package.swift`), found from this file; nil where the sources cannot be read (a simulator).
private let costsSettingsSourceRoot: URL? = {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    return FileManager.default.isReadableFile(atPath: root.appending(path: "Package.swift").path) ? root : nil
}()
