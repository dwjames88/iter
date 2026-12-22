import Foundation
import Testing
@testable import IterCosts

/// The EPA file's date, read from the bundle's manifest for the Garage's foot (DESIGN 2.14).
@Suite struct EPAManifestTests {
    @Test func theBundledFileIsDatedNovember20th2026InUTC() throws {
        // MANIFEST.json: "epaFileDate": "2026-11-20", the date in the EPA's zip listing.
        #expect(try EPAManifest.fileDate() == Date(timeIntervalSince1970: 1_795_132_800))
    }

    @Test func aManifestThatCannotBeReadIsATypedError() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.cleanup() }
        let unreadable = EPACatalogError.malformed(file: "MANIFEST.json")
        #expect(throws: unreadable) { try EPAManifest.fileDate(in: scratch.url) }
        try scratch.write("MANIFEST.json", "not json")
        #expect(throws: unreadable) { try EPAManifest.fileDate(in: scratch.url) }
        try scratch.write("MANIFEST.json", #"{"source":{}}"#)
        #expect(throws: unreadable) { try EPAManifest.fileDate(in: scratch.url) }
        try scratch.write("MANIFEST.json", #"{"source":{"epaFileDate":"20 November 2026"}}"#)
        #expect(throws: unreadable) { try EPAManifest.fileDate(in: scratch.url) }
        try scratch.write("MANIFEST.json", #"{"source":{"epaFileDate":"2024-02-29"}}"#)
        #expect(try EPAManifest.fileDate(in: scratch.url) == Date(timeIntervalSince1970: 1_709_164_800))
    }
}
