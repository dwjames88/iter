import Foundation

/// What the bundle's `MANIFEST.json` (written by Tools/epa/pack-epa.sh) says about the EPA file it was packed from. The Garage's foot
/// shows that file's date (DESIGN 2.14), which `EPACatalog` does not expose; no year file is opened to read it.
public enum EPAManifest {
    /// The date FuelEconomy.gov gave the `vehicles.csv` the bundle was packed from (`source.epaFileDate`, "2026-11-20"), as midnight UTC of
    /// that day. It is a calendar date: read it in UTC, or a zone west of Greenwich shows the day before.
    public static func fileDate() throws -> Date {
        try fileDate(in: EPACatalog.bundledDirectory)
    }

    static func fileDate(in directory: URL) throws -> Date {
        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appending(path: "MANIFEST.json")))
            return try Date.ISO8601FormatStyle().year().month().day().parse(manifest.source.epaFileDate)
        } catch {
            throw EPACatalogError.malformed(file: "MANIFEST.json")
        }
    }

    /// The one part of the manifest read here.
    private struct Manifest: Decodable {
        struct Source: Decodable {
            var epaFileDate: String
        }

        var source: Source
    }
}
