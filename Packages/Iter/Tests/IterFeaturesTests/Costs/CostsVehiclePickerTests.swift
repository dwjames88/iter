import Foundation
import Testing
import IterCosts
@testable import IterFeatures

/// The vehicle picker (DESIGN 2.14) on the bundled EPA catalogue, and on folders that cannot be read. Every figure below
/// is the dataset's (Resources/EPA, the 2026-11-20 file).
@MainActor
@Suite struct CostsVehiclePickerTests {
    let en = Locale(identifier: "en_US")

    func picker(_ catalog: EPACatalog = EPACatalog(), locale: Locale? = nil) -> VehiclePickerModel {
        VehiclePickerModel(store: InMemoryCostsStore(now: { CostsPreviewData.montanaNow }), catalog: catalog, locale: locale ?? en)
    }

    /// The picker at a model's trims.
    func trims(_ year: Int, _ make: String, _ model: String, locale: Locale? = nil) async -> VehiclePickerModel {
        let opened = picker(locale: locale)
        await opened.open()
        await opened.choose(year: year)
        await opened.choose(make: make)
        await opened.choose(model: model)
        return opened
    }

    /// Waits for a choice the test started (`Task.immediate`) to end: its read lands and it publishes, or not. Never a clock. Returns at
    /// once when the test is cancelled (its time limit passed), so a read that never ends fails the test instead of holding the run.
    func ended(_ call: Task<Void, Never>) async {
        let once = GarageOnce()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                once.arm(done)
                Task.detached {
                    await call.value
                    once.fire()
                }
            }
        } onCancel: {
            call.cancel()
            once.fire()
        }
    }

    /// A scratch catalogue listing `years`, each a year file holding one model of `make`.
    func scratchCatalogue(_ years: [(year: Int, make: String)]) throws -> GarageScratchFolder {
        let folder = try GarageScratchFolder()
        try folder.write("years.json", Data("[\(years.map { String($0.year) }.joined(separator: ","))]".utf8))
        for (year, make) in years { try folder.writeYear(year, garageYear(year, make: make)) }
        return folder
    }

    @Test func pickerYears() async {
        let model = picker()
        await model.open()
        #expect(model.years.count == 44)
        #expect(model.years.first == 2027)
        #expect(model.years.last == 1984)
        #expect(model.level == .year && !model.isLoading && model.failure == nil)
    }

    @Test func pickerToCamry() async throws {
        let model = picker()
        await model.open()
        await model.choose(year: 2023)
        #expect(model.level == .make && model.year == 2023)
        #expect(model.makes.first == "Acura" && model.makes.contains("Toyota"))
        await model.choose(make: "Toyota")
        #expect(model.level == .model && model.models.contains("Camry LE/SE"))
        await model.choose(model: "Camry LE/SE")
        #expect(model.level == .trim && !model.isLoading)
        let titles = model.trims.map { $0.title }, details = model.trims.map { $0.detail }
        #expect(titles == ["2.5 L, 4 cyl, Automatic (S8), FWD, 3-mode (Spt/Normal/Eco)", "2.5 L, 4 cyl, Automatic (S8), FWD, SIDI & PFI"])
        #expect(details == ["28 city · 39 highway · 32 combined · Regular", "28 city · 39 highway · 32 combined · Regular"])
        #expect(model.trims.first?.spoken
                == "Trim, 2.5 L, 4 cyl, Automatic (S8), FWD, 3-mode (Spt/Normal/Eco), 28 miles per gallon city, 39 highway, 32 combined, Regular")
        let camry = try #require(model.trims.first { $0.entry.epaID == 45724 })
        let form = model.choose(trim: camry)
        #expect(form.name == "2023 Toyota Camry LE/SE")
        let figures: [String] = [form.combined, form.city, form.highway]
        #expect(figures == ["32", "28", "39"])
        #expect(form.kind == .gas && form.fuelGrade == .regular && form.canSave && !form.isEditing)
        #expect(VehicleFormModel.Field.allCases.allSatisfy { form.epaHint(for: $0) == nil })
        // The Montana sample's vehicle is exactly what the picker makes of 45724.
        var picked = try #require(form.vehicle)
        let sample = try #require(CostsPreviewData.montana().seed.vehicles.first?.vehicle)
        picked.id = sample.id
        #expect(picked == sample)
    }

    @Test func twoTrimsWithTheSameFiguresStayTwoRows() async throws {
        // The Camry LE/SE's two trims rate the same 28/39/32; each row is its own entry, and choosing one keeps its EPA id.
        let model = await trims(2023, "Toyota", "Camry LE/SE")
        let ids = model.trims.map { $0.id }
        #expect(ids == [45724, 47513], "a row is identified by its EPA id")
        let second = model.choose(trim: model.trims[1])
        #expect(second.save())
        let saved = try #require(second.store.vehicles.first?.vehicle)
        #expect(saved.epaID == 47513 && saved.trim == "2.5 L, 4 cyl, Automatic (S8), FWD, SIDI & PFI")
    }

    @Test func entriesWithTheSameTrimNameStaySeparate() async throws {
        // The bundled data has no two entries of one model with the same trim (the pack names them apart), so this folder makes some.
        let folder = try GarageScratchFolder()
        defer { folder.remove() }
        try folder.write("years.json", Data("[2023]".utf8))
        try folder.writeYear(2023, #"{"year":2023,"makes":{"Make":{"Model":[\#(garageRow(id: 9)),\#(garageRow(id: 3))]}}}"#)
        let model = picker(EPACatalog(directory: folder.url))
        await model.open()
        await model.choose(year: 2023)
        await model.choose(make: "Make")
        await model.choose(model: "Model")
        let titles = model.trims.map { $0.title }, ids = model.trims.map { $0.id }
        #expect(titles == ["t", "t"])
        #expect(ids == [3, 9], "two rows with one title keep two ids")
        let form = model.choose(trim: model.trims[1])
        #expect(form.save())
        #expect(form.store.vehicles.first?.vehicle.epaID == 9)
    }

    @Test func aModelWithElectricAndGasTrims() async throws {
        // 2001 Ford Ranger Pickup 2WD: eight gas trims and the Ranger EV (30965: 58 kWh/100 mi, 50 mi; the dataset's 62/54/58 is MPGe).
        let model = await trims(2001, "Ford", "Ranger Pickup 2WD")
        #expect(model.trims.count == 9)
        let gas = try #require(model.trims.first)
        #expect(gas.title == "2.3 L, 4 cyl, Automatic 5-spd, RWD" && gas.detail == "18 city · 23 highway · 20 combined · Regular")
        let electric = try #require(model.trims.last)
        #expect(electric.title == "Electric, Automatic (A1), 2WD" && electric.detail == "58.0 kWh/100 mi · 50 mi range")
        #expect(electric.spoken == "Trim, Electric, Automatic (A1), 2WD, 58.0 kilowatt hours per 100 miles, 50 miles range")
        let ev = model.choose(trim: electric)
        #expect(ev.kind == .electric && ev.fuelGrade == .electricity)
        let mpg: [String] = [ev.city, ev.highway, ev.combined]
        #expect(mpg == ["", "", ""], "MPGe is never a figure of the form")
        #expect(!ev.shows(.combined) && ev.kWhPer100Miles == "58.0" && ev.rangeMiles == "50" && ev.canSave)
        let car = model.choose(trim: gas)
        #expect(car.kind == .gas && car.combined == "20" && car.kWhPer100Miles == "" && !car.shows(.kWhPer100Miles))
    }

    @Test(arguments: ["ar_SA@numbers=arab", "fa_IR@numbers=arabext", "bn_BD@numbers=beng", "mr_IN@numbers=deva", "de_DE"])
    func aPickedVehicleSavesUnchangedInTheLocalesDigits(_ identifier: String) async throws {
        // Picker → form → Save writes each figure in the locale's own digits and decimal mark, and reads it back unchanged: a gas car, an
        // electric one, a plug-in hybrid (its read-only kWh and range included) and the Ranger EV.
        let locale = Locale(identifier: identifier)
        let store = InMemoryCostsStore(now: { CostsPreviewData.montanaNow })
        let picks: [(year: Int, make: String, model: String, id: Int)] = [
            (2023, "Toyota", "Camry LE/SE", 45724), (2022, "Tesla", "Model 3 RWD", 45013), (2023, "Toyota", "Prius Prime SE", 47229),
            (2001, "Ford", "Ranger Pickup 2WD", 30965),
        ]
        for pick in picks {
            let chooser = VehiclePickerModel(store: store, catalog: EPACatalog(), locale: locale)
            await chooser.open()
            await chooser.choose(year: pick.year)
            await chooser.choose(make: pick.make)
            await chooser.choose(model: pick.model)
            let row = try #require(chooser.trims.first { $0.entry.epaID == pick.id })
            let form = chooser.choose(trim: row)
            let texts = [form.city, form.highway, form.combined, form.kWhPer100Miles, form.rangeMiles].filter { !$0.isEmpty }
            if identifier != "de_DE" {
                #expect(texts.allSatisfy { text in !text.contains { $0.isASCII && $0.isNumber } }, "\(identifier) \(pick.id): \(texts)")
            }
            let quiet = VehicleFormModel.Field.allCases.allSatisfy { form.message(for: $0) == nil && form.epaHint(for: $0) == nil }
            #expect(quiet, "\(identifier) \(pick.id): \(texts)")
            #expect(form.save(), "\(identifier) \(pick.id)")
            #expect(garageSameFigures(store.vehicles.last?.vehicle, row.entry.vehicle()), "\(identifier) \(pick.id)")
        }
        #expect(store.vehicles.count == 4)
    }

    @Test func theFormWritesTheLocalesDigits() async throws {
        let arabic = Locale(identifier: "ar_SA@numbers=arab")
        let camry = await trims(2023, "Toyota", "Camry LE/SE", locale: arabic)
        let form = camry.choose(trim: try #require(camry.trims.first { $0.entry.epaID == 45724 }))
        #expect(form.combined == "\u{0663}\u{0662}")
        let tesla = await trims(2022, "Tesla", "Model 3 RWD", locale: arabic)
        let ev = tesla.choose(trim: try #require(tesla.trims.first { $0.entry.epaID == 45013 }))
        #expect(ev.kWhPer100Miles == "\u{0662}\u{0665}\u{066B}\u{0665}" && ev.rangeMiles == "\u{0662}\u{0667}\u{0662}")
        let german = await trims(2022, "Tesla", "Model 3 RWD", locale: Locale(identifier: "de_DE"))
        let deutsch = german.choose(trim: try #require(german.trims.first { $0.entry.epaID == 45013 }))
        #expect(deutsch.kWhPer100Miles == "25,5")
    }

    @Test func searchFiltersMakes() async {
        let model = picker()
        await model.open()
        await model.choose(year: 2023)
        let all = model.makes
        #expect(all.count == 51)
        model.search = "toy"
        #expect(model.makes == ["Toyota"])
        model.search = "TÓY"
        #expect(model.makes == ["Toyota"], "case and accents are ignored")
        await model.choose(make: "Toyota")
        #expect(model.search.isEmpty, "a new level starts unfiltered")
        model.search = "camry"
        #expect(!model.models.isEmpty && model.models.allSatisfy { $0.contains("Camry") })
        #expect(model.makes == all, "only the current level is filtered")
        model.search = ""
        await model.choose(model: "Camry LE/SE")
        model.search = "sidi"
        let ids = model.trims.map { $0.entry.epaID }
        #expect(ids == [47513])
    }

    @Test(.timeLimit(.minutes(5))) func theMainActorStaysFreeWhileAYearIsRead() async throws {
        let folder = try scratchCatalogue([(2023, "Make")])
        defer { folder.remove() }
        let model = picker(EPACatalog(directory: folder.url))
        await model.open()
        // `Task.immediate` runs the choice on this actor until it awaits the catalogue, and returns there. Read straight after, with no
        // await between: the read can land only on the main actor, which this test holds, and a year read while the main actor waited
        // for it would already be in.
        let load = Task.immediate { await model.choose(year: 2023) }
        #expect(model.level == .make && model.year == 2023 && model.isLoading && model.makes.isEmpty && model.failure == nil)
        await ended(load)
        #expect(!model.isLoading && model.makes == ["Make"])
    }

    @Test(.timeLimit(.minutes(5))) func aNewerChoiceSupersedesASlowerRead() async throws {
        let folder = try scratchCatalogue([(2024, "Make"), (2023, "Make"), (2022, "Other")])
        defer { folder.remove() }
        let model = picker(EPACatalog(directory: folder.url))
        await model.open()
        // Back out of a year still being read (no await between the choice and Back, so its read cannot have landed): when it lands, it
        // publishes nothing.
        let backedOut = Task.immediate { await model.choose(year: 2023) }
        #expect(model.level == .make && model.year == 2023 && model.isLoading)
        model.back()
        await ended(backedOut)
        #expect(model.level == .year && model.year == nil && !model.isLoading)
        #expect(model.makes.isEmpty, "the year he backed out of publishes nothing")
        // Choose a year, then another before the first lands: he ends on the later one. The catalogue reads in order, so here the older
        // read lands first and is replaced either way; that a read he has left publishes nothing is the back-out's check above.
        let older = Task.immediate { await model.choose(year: 2024) }
        let newer = Task.immediate { await model.choose(year: 2022) }
        #expect(model.year == 2022 && model.isLoading)
        await ended(older)
        await ended(newer)
        #expect(model.year == 2022 && model.makes == ["Other"] && !model.isLoading, "he ends on the later choice")
    }

    @Test(.timeLimit(.minutes(5))) func backToALevelUndoesTheChoicesBelowItAndDropsTheirReads() async throws {
        // A host's stack pops from Trim to Make: the page that appears calls back(to: .make). There is no await between choosing the
        // model and the pop, so the model's own trims read is certainly still waiting when the pop arrives.
        let folder = try scratchCatalogue([(2023, "Make")])
        defer { folder.remove() }
        let model = picker(EPACatalog(directory: folder.url))
        await model.open()
        await model.choose(year: 2023)
        await model.choose(make: "Make")
        let reading = Task.immediate { await model.choose(model: "Model") }
        #expect(model.level == .trim && model.isLoading)
        model.back(to: .make)
        #expect(model.level == .make && model.year == 2023 && model.make == nil && model.model == nil && model.trims.isEmpty)
        #expect(model.makes == ["Make"] && !model.isLoading, "the year and its makes stay")
        await ended(reading)
        #expect(model.level == .make && model.model == nil && model.trims.isEmpty && !model.isLoading, "the old model's trims land and publish nothing")
        model.back(to: .model)
        #expect(model.level == .make, "nothing happens above the current level")
    }

    @Test(.timeLimit(.minutes(5))) func eachLevelIsEnabledOnceItsListHasArrived() async throws {
        // The Mac's four pop-ups (2.14): each is enabled by the one before, once its own list is in. Make is checked with no await after
        // the choice, so while its list is certainly still being read.
        let folder = try scratchCatalogue([(2023, "Make")])
        defer { folder.remove() }
        let model = picker(EPACatalog(directory: folder.url))
        let levels: [VehiclePickerModel.Level] = [.year, .make, .model, .trim]
        let enabled = { levels.map { model.isEnabled($0) } }
        #expect(enabled() == [false, false, false, false], "nothing before the years arrive")
        await model.open()
        #expect(enabled() == [true, false, false, false])
        let reading = Task.immediate { await model.choose(year: 2023) }
        #expect(model.level == .make && model.isLoading)
        #expect(enabled() == [true, false, false, false], "Make waits for its list")
        await ended(reading)
        #expect(enabled() == [true, true, false, false])
        await model.choose(make: "Make")
        #expect(enabled() == [true, true, true, false])
        await model.choose(model: "Model")
        #expect(enabled() == [true, true, true, true])
        model.back(to: .year)
        #expect(enabled() == [true, false, false, false])
    }

    @Test func backUndoesOneLevel() async {
        let model = await trims(2023, "Toyota", "Camry LE/SE")
        model.back()
        #expect(model.level == .model && model.model == nil && model.trims.isEmpty && model.models.contains("Camry LE/SE"))
        model.back()
        #expect(model.level == .make && model.make == nil && model.models.isEmpty && model.makes.contains("Toyota"))
        model.back()
        #expect(model.level == .year && model.year == nil && model.makes.isEmpty && model.years.count == 44)
        model.back()
        #expect(model.level == .year)
    }

    @Test(.timeLimit(.minutes(5))) func unreadableCatalogueSaysSo() async throws {
        let empty = try GarageScratchFolder()
        defer { empty.remove() }
        let model = picker(EPACatalog(directory: empty.url))
        await model.open()
        #expect(model.failure == "Vehicle data could not be read")
        #expect(model.years.isEmpty && !model.isLoading)
        #expect(model.failuresLogged == 1)
        await model.open()
        #expect(model.failure == "Vehicle data could not be read" && model.failuresLogged == 1, "a second failure is not logged again")
        try empty.write("years.json", Data("[2023]".utf8))
        await model.open()
        #expect(model.years == [2023] && model.failure == nil && model.failuresLogged == 1, "it retries: the years, once they can be read")
        let manual = model.enterManually()
        manual.name = "Van"
        manual.combined = "18"
        #expect(manual.save(), "Enter Manually still works")

        let damaged = try scratchCatalogue([(2023, "Make"), (2022, "Make")])
        defer { damaged.remove() }
        try damaged.write("2023.json.lzfse", Data("this is not a packed year".utf8))
        let second = picker(EPACatalog(directory: damaged.url))
        await second.open()
        let years = second.years
        #expect(years == [2023, 2022] && second.failure == nil)
        await second.choose(year: 2023)
        #expect(second.failure == "Vehicle data could not be read" && second.makes.isEmpty && !second.isLoading)
        #expect(second.failuresLogged == 1)
        let retry = Task.immediate { await second.choose(year: 2022) }
        #expect(second.year == 2022 && second.failure == nil && second.isLoading, "the old line goes while the next year is read")
        await ended(retry)
        #expect(second.makes == ["Make"] && second.failure == nil && second.failuresLogged == 1)
    }

    @Test func theContainerMakesAPickerOnlyWithAStore() throws {
        let container = try AppContainer.test()
        #expect(container.makeVehiclePickerModel(store: nil, undoManager: nil)?.level == nil)
        #expect(container.makeVehiclePickerModel(store: InMemoryCostsStore(now: { .distantPast }), undoManager: nil)?.level == .year)
    }
}

/// A year file's JSON with one make holding one model of one row.
func garageYear(_ year: Int, make: String) -> String {
    #"{"year":\#(year),"makes":{"\#(make)":{"Model":[\#(garageRow(id: 1))]}}}"#
}

/// Resumes one waiter once: when the call it watches ends, or when the test is cancelled, whichever comes first.
final class GarageOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var waiter: CheckedContinuation<Void, Never>?
    private var fired = false

    func arm(_ continuation: CheckedContinuation<Void, Never>) {
        let now = lock.withLock { () -> Bool in
            if fired { return true }
            waiter = continuation
            return false
        }
        if now { continuation.resume() }
    }

    func fire() {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            guard !fired else { return nil }
            fired = true
            defer { waiter = nil }
            return waiter
        }
        waiting?.resume()
    }
}

/// One row, as the dataset writes it, with the trim "t".
func garageRow(id: Int) -> String {
    #"{"id":\#(id),"trim":"t","fuel":"Regular Gasoline","kind":"gas","city":20,"hwy":30,"comb":24,"kwh100":null,"range":null}"#
}

/// A temporary folder for a catalogue built or broken by a test, removed by `remove()`.
struct GarageScratchFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "IterFeaturesTests-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func write(_ name: String, _ data: Data) throws {
        try data.write(to: url.appending(path: name))
    }

    /// A year file as the bundle holds it: the JSON compressed with LZFSE.
    func writeYear(_ year: Int, _ json: String) throws {
        try write("\(year).json.lzfse", try (Data(json.utf8) as NSData).compressed(using: .lzfse) as Data)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
