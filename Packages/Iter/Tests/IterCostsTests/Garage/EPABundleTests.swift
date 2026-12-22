import CryptoKit
import Foundation
import Testing
@testable import IterCosts

/// The bundle itself (`Resources/EPA`, packed by Tools/epa/pack-epa.sh with `compression_tool -a lzfse`), read the way the app reads it.
/// Run this suite first: it settles whether `compression_tool`'s output decodes with Foundation and with Compression on the device.
@Suite struct EPABundleTests {
    @Test func everyPackedFileDecodesWithFoundationToTheManifestsHash() throws {
        let directory = EPACatalog.bundledDirectory
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appending(path: "MANIFEST.json")))
        #expect(manifest.files.count == 45 && manifest.files.first?.name == "years.json", "years.json and one file for each of 44 years")
        for file in manifest.files {
            let packed = try Data(contentsOf: directory.appending(path: file.name))
            #expect(packed.count == file.bytes && sha256(packed) == file.sha256, "\(file.name) as shipped")
            guard let jsonBytes = file.jsonBytes, let jsonSHA256 = file.jsonSHA256 else { continue }
            let json = try (packed as NSData).decompressed(using: .lzfse) as Data
            #expect(json.count == jsonBytes && sha256(json) == jsonSHA256, "\(file.name) decompressed")
        }
    }

    @Test func theBundledCatalogueOpens() async throws {
        let catalog = EPACatalog()
        let years = try await catalog.years()
        #expect(years.count == 44 && years.first == 2027 && years.last == 1984)
        #expect(try await catalog.makes(year: 2027).contains("Toyota"))
    }

    @Test func aFullWalkOfTheBundleFindsEveryVehicleValid() async throws {
        var count = 0, ids = Set<Int>(), years = Set<Int>(), invalid: [Int] = []
        for year in try await EPACatalog().years() {
            // A new catalog per year, so only one year is ever held.
            let one = EPACatalog()
            for make in try await one.makes(year: year) {
                for model in try await one.models(year: year, make: make) {
                    for entry in try await one.trims(year: year, make: make, model: model) {
                        count += 1
                        ids.insert(entry.epaID)
                        years.insert(entry.year)
                        if !isValid(entry.vehicle(), from: entry) { invalid.append(entry.epaID) }
                    }
                }
            }
        }
        print("EPA bundle walk: \(count) entries, \(ids.count) distinct EPA ids, \(invalid.count) invalid, years \(years.min() ?? 0) to \(years.max() ?? 0)")
        #expect(invalid.isEmpty, "\(invalid.prefix(10))")
        #expect(count == 50_639 && ids.count == 50_639)
        #expect(years.count == 44 && years.min() == 1984 && years.max() == 2027)
    }
}

private func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

/// The parts of MANIFEST.json the tests read. `years.json` has no `jsonBytes`: it is not packed.
private struct Manifest: Decodable {
    struct File: Decodable {
        var name: String
        var bytes: Int
        var sha256: String
        var jsonBytes: Int?
        var jsonSHA256: String?
    }

    var files: [File]
}
