import Foundation
import Testing
@testable import IterCosts

/// The test resources: `years.json` and the 2022, 2023 and 2024 files of the web planner's dataset, copied unchanged.
func epaFixtureDirectory() throws -> URL {
    try #require(Bundle.module.resourceURL).appending(path: "Fixtures/epa")
}

/// A new, empty temporary directory, removed by `cleanup`. For the malformed-file tests and the laziness test.
struct ScratchDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "IterCostsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func write(_ name: String, _ text: String) throws {
        try Data(text.utf8).write(to: url.appending(path: name))
    }

    func copy(_ name: String, from directory: URL) throws {
        try FileManager.default.copyItem(at: directory.appending(path: name), to: url.appending(path: name))
    }

    func remove(_ name: String) throws {
        try FileManager.default.removeItem(at: url.appending(path: name))
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: url)
    }
}

/// One row, as the dataset writes it.
func row(id: Int = 1, kind: String = "gas", fuel: String = "Regular Gasoline", city: String = "20", kwh100: String = "null") -> String {
    #"{"id":\#(id),"trim":"t","fuel":"\#(fuel)","kind":"\#(kind)","city":\#(city),"hwy":30,"comb":24,"kwh100":\#(kwh100),"range":null}"#
}

func yearFile(_ year: Int, rows: String = row()) -> String {
    #"{"year":\#(year),"makes":{"Make":{"Model":[\#(rows)]}}}"#
}

extension EPACatalog {
    /// The row with this EPA id, searched where the dataset files it.
    func entry(year: Int, make: String, model: String, id: Int) async throws -> EPAEntry {
        try #require(try trims(year: year, make: make, model: model).first { $0.epaID == id })
    }
}

/// City, highway and combined as one array: written inline, `[a, b, c] == [28, 39, 32]` is ambiguous with Foundation's IndexSet and IndexPath.
func mpgFigures(_ entry: EPAEntry) -> [Int] {
    [entry.city, entry.highway, entry.combined]
}
