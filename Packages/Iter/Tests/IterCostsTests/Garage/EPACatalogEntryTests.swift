import Testing
import IterCosts

/// `EPACatalog.entry(year:epaID:)`: how a saved vehicle finds its EPA row for "EPA 32" and Reset (DESIGN 2.14, 1.7).
@Suite struct EPACatalogEntryTests {
    @Test func aRowIsFoundByItsYearAndIDAlone() async throws {
        let catalog = EPACatalog()
        let camry = try #require(try await catalog.entry(year: 2023, epaID: 45724))
        #expect(camry.make == "Toyota" && camry.model == "Camry LE/SE")
        #expect(camry.trim == "2.5 L, 4 cyl, Automatic (S8), FWD, 3-mode (Spt/Normal/Eco)")
        #expect(mpgFigures(camry) == [28, 39, 32] && camry.fuelGrade == .regular)
        #expect(try await catalog.entry(year: 2022, epaID: 45724) == nil, "an id is looked for in its own year")
        #expect(try await catalog.entry(year: 2023, epaID: 0) == nil)
    }

    @Test func aYearThatCannotBeReadThrowsAsTheOtherReadsDo() async throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        try scratch.write("2023.json.lzfse", "not packed")
        let catalog = EPACatalog(directory: scratch.url)
        await #expect(throws: EPACatalogError.malformed(file: "2023.json.lzfse")) { try await catalog.entry(year: 2023, epaID: 1) }
        await #expect(throws: EPACatalogError.missingYear(2022)) { try await catalog.entry(year: 2022, epaID: 1) }
        try scratch.remove("2023.json.lzfse")
        try scratch.writeYear(2023, yearFile(2023, rows: row(id: 7)))
        let fresh = EPACatalog(directory: scratch.url)
        #expect(try await fresh.entry(year: 2023, epaID: 7)?.trim == "t")
        #expect(try await fresh.entry(year: 2023, epaID: 8) == nil)
    }
}
