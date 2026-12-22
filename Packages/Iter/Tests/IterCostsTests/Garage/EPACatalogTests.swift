import Foundation
import Testing
@testable import IterCosts

/// The catalog against real data: the bundled dataset, and the spot checks the web planner's own EPA-DATA.md verified against
/// fueleconomy.gov.
@Suite struct EPACatalogTests {
    let catalog = EPACatalog()

    @Test func yearsAreAsTheDatasetListsThem() async throws {
        let years = try await catalog.years()
        #expect(years.count == 44 && years.first == 2027 && years.last == 1984)
        #expect(years.contains(2023))
    }

    @Test func aRegularGasolineCamry() async throws {
        // 2023 Toyota Camry 2.5 L automatic, 28/39/32 on regular.
        let entry = try await catalog.entry(year: 2023, make: "Toyota", model: "Camry LE/SE", id: 45724)
        #expect(entry.trim == "2.5 L, 4 cyl, Automatic (S8), FWD, 3-mode (Spt/Normal/Eco)")
        #expect(mpgFigures(entry) == [28, 39, 32])
        #expect(entry.kind == .gas && entry.fuelGrade == .regular)
        let car = entry.vehicle()
        #expect([car.cityMPG, car.highwayMPG, car.combinedMPG] == [28, 39, 32])
        #expect([car.year, car.epaID] == [2023, 45724])
        #expect([car.make, car.model, car.name] == ["Toyota", "Camry LE/SE", "2023 Toyota Camry LE/SE"])
        #expect(car.kWhPer100Miles == nil && car.rangeMiles == nil && car.tankGallons == nil)
    }

    @Test func aPickup() async throws {
        let entry = try await catalog.entry(year: 2024, make: "Ford", model: "F150 Pickup 2WD", id: 47605)
        #expect(entry.trim.hasPrefix("2.7 L"))
        #expect(mpgFigures(entry) == [19, 25, 21])
        #expect(entry.kind == .gas && entry.fuelGrade == .regular)
    }

    @Test func anElectricCarCarriesKWhAndRangeButNeverItsMPGe() async throws {
        let entry = try await catalog.entry(year: 2022, make: "Tesla", model: "Model 3 RWD", id: 45013)
        #expect(entry.kind == .electric && entry.fuelGrade == .electricity)
        #expect(entry.kWhPer100Miles == 25.5 && entry.rangeMiles == 272)
        #expect(entry.combined == 132, "the dataset's figure is MPGe, kept on the entry as filed")
        let car = entry.vehicle()
        #expect(car.kind == .electric && car.kWhPer100Miles == 25.5 && car.rangeMiles == 272)
        #expect([car.cityMPG, car.highwayMPG, car.combinedMPG] == [nil, nil, nil])
        // The dataset says 25.4929 kWh per 100 miles; the web's picker rounds it to 25.5 and costs on that, so leaves match: Montana's
        // fourth leg (169,464 m, 1053 tenths of a mile) is 1053 x 25.5 / 100 = 268.5, so 269 tenths of a kWh (25.4929 would give 268).
        let leg = TripCosts.compute(legs: [CostLeg(dayIndex: 0, distanceMeters: 169_464)], lodging: [], vehicle: car,
                                    fuel: FuelSettings(electricityPriceMilli: 160)).legs[0]
        #expect(leg.energyTenths == 269 && leg.fuelCents == 430)
    }

    @Test func aHybrid() async throws {
        let entry = try await catalog.entry(year: 2023, make: "Toyota", model: "Prius", id: 46359)
        #expect(entry.kind == .hybrid && entry.fuelGrade == .regular)
        #expect(mpgFigures(entry) == [57, 56, 57])
    }

    @Test func aDiesel() async throws {
        let entry = try await catalog.entry(year: 2023, make: "Chevrolet", model: "Silverado 2WD", id: 45772)
        #expect(entry.trim.hasPrefix("3.0 L"))
        #expect(entry.kind == .diesel && entry.fuelGrade == .diesel)
        #expect(mpgFigures(entry) == [24, 29, 26])
    }

    @Test func aPremiumManual() async throws {
        let entry = try await catalog.entry(year: 2023, make: "Honda", model: "Civic 5Dr", id: 46142)
        #expect(entry.trim.hasPrefix("2.0 L") && entry.trim.contains("Manual"))
        #expect(entry.kind == .gas && entry.fuelGrade == .premium)
        #expect(mpgFigures(entry) == [22, 28, 24])
    }

    @Test func aPlugInHybridKeepsItsGasMPGAndItsElectricFigures() async throws {
        let entry = try await catalog.entry(year: 2023, make: "Toyota", model: "Prius Prime SE", id: 47229)
        #expect(entry.kind == .plugInHybrid && entry.fuelGrade == .regular)
        #expect(entry.combined == 52 && entry.kWhPer100Miles == 26 && entry.rangeMiles == 45)
        let car = entry.vehicle()
        #expect(car.combinedMPG == 52 && car.kWhPer100Miles == 26 && car.rangeMiles == 45)
    }

    @Test func eachCallToVehicleMakesANewGarageEntry() async throws {
        let entry = try await catalog.entry(year: 2023, make: "Toyota", model: "Prius", id: 46359)
        #expect(entry.vehicle().id != entry.vehicle().id)
        let fixed = UUID()
        #expect(entry.vehicle(id: fixed).id == fixed)
    }

    @Test func everyEntryOfTheThreeYearsConvertsToAValidVehicle() async throws {
        for year in [2022, 2023, 2024] {
            let invalid = try await invalidEntries(in: catalog, year: year)
            #expect(invalid.isEmpty, "\(year): \(invalid.prefix(10))")
        }
    }

    // MARK: ordering

    @Test func makesModelsAndTrimsAreInIntlCollatorOrder() async throws {
        // collation-golden.json: every distinct make, model and trim of 2022 to 2024, in the order Node's
        // `new Intl.Collator('en', {numeric: true})` puts them (make-collation-golden.mjs wrote it).
        let golden = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: fixtureURL("collation-golden.json")))
        for (kind, names) in golden {
            for (a, b) in zip(names, names.dropFirst()) { #expect(!naturalOrder(b, a), "\(kind): \(b) must not come before \(a)") }
        }
        func ranks(_ kind: String) -> [String: Int] { Dictionary(uniqueKeysWithValues: (golden[kind] ?? []).enumerated().map { ($1, $0) }) }
        let (makeRank, modelRank, trimRank) = (ranks("makes"), ranks("models"), ranks("trims"))
        func ascending(_ names: [String], _ rank: [String: Int]) -> Bool {
            let positions = names.compactMap { rank[$0] }
            return positions.count == names.count && positions == positions.sorted()
        }
        for year in [2022, 2023, 2024] {
            let makes = try await catalog.makes(year: year)
            #expect(ascending(makes, makeRank), "makes \(year)")
            for make in makes {
                let models = try await catalog.models(year: year, make: make)
                #expect(ascending(models, modelRank), "\(year) \(make)")
                for model in models {
                    let trims = try await catalog.trims(year: year, make: make, model: model)
                    #expect(ascending(trims.map(\.trim), trimRank), "\(year) \(make) \(model)")
                }
            }
        }
    }

    @Test func numbersCompareAsNumbersAndCaseIsOnlyATieBreaker() async throws {
        #expect(naturalOrder("2", "10") && !naturalOrder("10", "2"))
        #expect(naturalOrder("Model 3", "Model 12"))
        #expect(naturalOrder("300", "911") && naturalOrder("300 AWD", "911 Carrera"))
        #expect(naturalOrder("4Runner 2WD", "228i Gran Coupe"))          // 4 before 228
        #expect(naturalOrder("Bentley", "BMW"))                          // not code-point order, where "BMW" comes first
        #expect(naturalOrder("bZ4X", "Camry"))
        #expect(!naturalOrder("Camry", "Camry"))
        // Chrysler's "300" sits before "Pacifica", Porsche's "718 ..." before "911 ...".
        let chrysler = try await catalog.models(year: 2023, make: "Chrysler")
        #expect(chrysler == ["300", "300 AWD", "Pacifica", "Pacifica AWD", "Pacifica Hybrid", "Voyager"])
        let porsche = try await catalog.models(year: 2023, make: "Porsche")
        #expect(porsche.first == "718 Boxster" && (porsche.firstIndex(of: "911 Carrera") ?? 0) > (porsche.firstIndex(of: "718 Spyder") ?? .max))
        let makes = try await catalog.makes(year: 2023)
        #expect(makes.first == "Acura" && (makes.firstIndex(of: "Bentley") ?? .max) < (makes.firstIndex(of: "BMW") ?? 0))
    }

    @Test func trimsAreOrderedAndUnknownNamesAreEmpty() async throws {
        let trims = try await catalog.trims(year: 2023, make: "Toyota", model: "Camry LE/SE")
        #expect(trims.count == 2)
        #expect(trims.map(\.trim) == trims.map(\.trim).sorted(by: naturalOrder))
        #expect(try await catalog.trims(year: 2023, make: "Toyota", model: "No Such Model").isEmpty)
        #expect(try await catalog.trims(year: 2023, make: "No Such Make", model: "Camry").isEmpty)
        #expect(try await catalog.models(year: 2023, make: "No Such Make").isEmpty)
    }

    // MARK: laziness and errors

    @Test func aYearIsReadOnDemandOnceAndOtherYearsAreNeverTouched() async throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        // Only 2023 is readable: 2022 is garbage and years.json is absent. Asking for 2023 must not look at either.
        try scratch.copy("2023.json.lzfse", from: EPACatalog.bundledDirectory)
        try scratch.write("2022.json.lzfse", "this is not json")
        let lazy = EPACatalog(directory: scratch.url)
        #expect(try await lazy.makes(year: 2023).contains("Toyota"))
        // It is then kept: deleting the file changes nothing.
        try scratch.remove("2023.json.lzfse")
        #expect(try await lazy.models(year: 2023, make: "Toyota").contains("Camry"))
        // And the other year fails only when asked for.
        await #expect(throws: EPACatalogError.malformed(file: "2022.json.lzfse")) { try await lazy.makes(year: 2022) }
    }

    @Test func aMissingYearIsATypedError() async throws {
        await #expect(throws: EPACatalogError.missingYear(1900)) { try await catalog.makes(year: 1900) }
        // The year after the newest one has no file, whatever the dataset's next refresh adds.
        let missing = try #require(try await catalog.years().max()) + 1
        await #expect(throws: EPACatalogError.missingYear(missing)) { try await catalog.trims(year: missing, make: "Toyota", model: "Camry") }
    }

    @Test(arguments: [
        ("not json", "this is not json"),
        ("wrong shape", #"{"year":2023}"#),
        ("makes is a list", #"{"year":2023,"makes":[]}"#),
        ("another year inside", #"{"year":2022,"makes":{}}"#),
        ("unknown kind", #"{"year":2023,"makes":{"Make":{"Model":[{"id":1,"trim":"t","fuel":"Hydrogen","kind":"fcv","city":1,"hwy":1,"comb":1,"kwh100":null,"range":null}]}}}"#),
        ("a field missing", #"{"year":2023,"makes":{"Make":{"Model":[{"id":1,"trim":"t","fuel":"Regular Gasoline","kind":"gas","city":1,"hwy":1,"kwh100":null,"range":null}]}}}"#),
        ("a figure that is text", #"{"year":2023,"makes":{"Make":{"Model":[{"id":1,"trim":"t","fuel":"Regular Gasoline","kind":"gas","city":"many","hwy":1,"comb":1,"kwh100":null,"range":null}]}}}"#),
    ])
    func aMalformedYearFileIsATypedError(name: String, contents: String) async throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        try scratch.writeYear(2023, contents)
        await #expect(throws: EPACatalogError.malformed(file: "2023.json.lzfse"), "\(name)") { try await EPACatalog(directory: scratch.url).makes(year: 2023) }
    }

    /// Asking a catalogue that holds only this 2023 file for 2023 must give the typed error, not a crash.
    private func expectMalformed(_ file: Data, _ name: String) async throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        try file.write(to: scratch.url.appending(path: "2023.json.lzfse"))
        await #expect(throws: EPACatalogError.malformed(file: "2023.json.lzfse"), "\(name)") { try await EPACatalog(directory: scratch.url).makes(year: 2023) }
    }

    @Test func aCorruptedPackedFileIsATypedError() async throws {
        let packed = try Data(contentsOf: EPACatalog.bundledDirectory.appending(path: "2023.json.lzfse"))
        try await expectMalformed(Data(repeating: 0xFF, count: 16) + packed.dropFirst(16), "header overwritten")
        try await expectMalformed(Data(yearFile(2023).utf8), "text that was never compressed")
        try await expectMalformed(Data(), "empty file")
    }

    @Test func aTruncatedPackedFileIsATypedError() async throws {
        let packed = try Data(contentsOf: EPACatalog.bundledDirectory.appending(path: "2023.json.lzfse"))
        try await expectMalformed(packed.prefix(packed.count / 2), "cut in half")
        try await expectMalformed(packed.dropLast(), "last byte cut")
    }

    @Test func aFileThatDecompressesPastTheLimitIsRefused() async throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        let json = yearFile(2023)
        // Valid JSON padded with spaces: only its decompressed size can make it malformed.
        try scratch.writeYear(2023, json + String(repeating: " ", count: maxYearBytes - json.utf8.count))
        #expect(try await EPACatalog(directory: scratch.url).makes(year: 2023) == ["Make"], "exactly the limit")
        try scratch.writeYear(2023, json + String(repeating: " ", count: maxYearBytes + 1 - json.utf8.count))
        await #expect(throws: EPACatalogError.malformed(file: "2023.json.lzfse")) { try await EPACatalog(directory: scratch.url).makes(year: 2023) }
    }

    @Test func aWellFormedSmallFileLoads() async throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        try scratch.writeYear(2023, yearFile(2023, rows: row(id: 7, kind: "phev", fuel: "Premium Gasoline", kwh100: "26.5")))
        try scratch.write("years.json", "[2023]")
        let small = EPACatalog(directory: scratch.url)
        #expect(try await small.years() == [2023])
        let only = try await small.entry(year: 2023, make: "Make", model: "Model", id: 7)
        #expect(only.kind == .plugInHybrid && only.fuelGrade == .premium && only.kWhPer100Miles == 26.5)
    }

    @Test func equalTrimsFallBackToTheEPAIDSoTheOrderIsStable() async throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        try scratch.writeYear(2023, yearFile(2023, rows: [row(id: 9), row(id: 3), row(id: 5)].joined(separator: ",")))
        let ids = try await EPACatalog(directory: scratch.url).trims(year: 2023, make: "Make", model: "Model").map(\.epaID)
        #expect(ids == [3, 5, 9])
    }

    @Test func yearsJSONMustBeReadable() async throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        await #expect(throws: EPACatalogError.malformed(file: "years.json")) { try await EPACatalog(directory: scratch.url).years() }
        try scratch.write("years.json", #"{"years":[2023]}"#)
        await #expect(throws: EPACatalogError.malformed(file: "years.json")) { try await EPACatalog(directory: scratch.url).years() }
    }
}

/// What "valid" means for a vehicle built from an EPA row: it says what it is, an electric one has kWh and no MPG, every other one has
/// positive MPG, and a plug-in hybrid also has its electric figures.
func isValid(_ car: Vehicle, from entry: EPAEntry) -> Bool {
    let mpg = [car.cityMPG, car.highwayMPG, car.combinedMPG]
    let named = car.epaID == entry.epaID && car.year == entry.year && car.make == entry.make && car.model == entry.model && !car.name.isEmpty
    switch car.kind {
    case .electric: return named && mpg.allSatisfy { $0 == nil } && (car.kWhPer100Miles ?? 0) > 0 && car.fuelGrade == .electricity
    case .plugInHybrid: return named && mpg.allSatisfy { ($0 ?? 0) > 0 } && (car.kWhPer100Miles ?? 0) > 0 && car.rangeMiles != nil
    case .gas, .diesel, .hybrid: return named && mpg.allSatisfy { ($0 ?? 0) > 0 } && car.kWhPer100Miles == nil && car.fuelGrade != .electricity
    }
}

func invalidEntries(in catalog: EPACatalog, year: Int) async throws -> [Int] {
    var invalid: [Int] = []
    for make in try await catalog.makes(year: year) {
        for model in try await catalog.models(year: year, make: make) {
            for entry in try await catalog.trims(year: year, make: make, model: model) where !isValid(entry.vehicle(), from: entry) {
                invalid.append(entry.epaID)
            }
        }
    }
    return invalid
}
