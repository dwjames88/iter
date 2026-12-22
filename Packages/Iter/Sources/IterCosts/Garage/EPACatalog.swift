import Compression
import Foundation

/// One row of the EPA fuel-economy dataset (docs/research/EPA-DATA.md of the web planner), with the year, make and model it is filed
/// under. For an electric vehicle `city`, `highway` and `combined` are MPGe; `vehicle(id:)` leaves them out on purpose.
public struct EPAEntry: Hashable, Sendable, Identifiable {
    public var year: Int
    public var make: String
    public var model: String
    public var trim: String
    public var epaID: Int
    public var kind: Vehicle.Kind
    public var fuelGrade: Vehicle.FuelGrade
    public var city: Int
    public var highway: Int
    public var combined: Int
    /// Electric and plug-in hybrid only; the dataset's figure rounded to a tenth.
    public var kWhPer100Miles: Double?
    public var rangeMiles: Int?

    public var id: Int { epaID }

    public init(year: Int, make: String, model: String, trim: String, epaID: Int, kind: Vehicle.Kind, fuelGrade: Vehicle.FuelGrade,
                city: Int, highway: Int, combined: Int, kWhPer100Miles: Double? = nil, rangeMiles: Int? = nil) {
        self.year = year
        self.make = make
        self.model = model
        self.trim = trim
        self.epaID = epaID
        self.kind = kind
        self.fuelGrade = fuelGrade
        self.city = city
        self.highway = highway
        self.combined = combined
        self.kWhPer100Miles = kWhPer100Miles
        self.rangeMiles = rangeMiles
    }

    /// A new garage vehicle from this row, named "{year} {make} {model}" like the web planner's default.
    public func vehicle(id: UUID = UUID()) -> Vehicle {
        let gasFigures = kind != .electric
        return Vehicle(id: id, name: "\(year) \(make) \(model)", year: year, make: make, model: model, trim: trim, kind: kind,
                       fuelGrade: fuelGrade, cityMPG: gasFigures ? Double(city) : nil, highwayMPG: gasFigures ? Double(highway) : nil,
                       combinedMPG: gasFigures ? Double(combined) : nil, kWhPer100Miles: kWhPer100Miles, rangeMiles: rangeMiles,
                       epaID: epaID)
    }
}

public enum EPACatalogError: Error, Equatable, Sendable {
    /// There is no `{year}.json.lzfse` in the dataset directory.
    case missingYear(Int)
    /// This file is unreadable, does not decompress to at most `maxYearBytes`, is not the shape the dataset documents, or holds another year
    /// than its name says.
    case malformed(file: String)
}

/// The web planner's EPA dataset as Tools/epa/pack-epa.sh packs it: `years.json` plus one LZFSE-compressed `{year}.json.lzfse` per year.
/// A year is read the first time it is asked for and kept; the other years are never touched.
public actor EPACatalog {
    private let directory: URL
    private var yearList: [Int]?
    private var tables: [Int: [String: [String: [EPAEntry]]]] = [:]

    public init(directory: URL) {
        self.directory = directory
    }

    /// The catalogue bundled with the app (`Resources/EPA`).
    public init() {
        self.directory = Self.bundledDirectory
    }

    /// Internal so the tests can copy files from it.
    static let bundledDirectory = (Bundle.module.resourceURL ?? Bundle.module.bundleURL).appending(path: "EPA")

    /// Newest first, as `years.json` lists them.
    public func years() throws -> [Int] {
        if let yearList { return yearList }
        do {
            let list = try JSONDecoder().decode([Int].self, from: Data(contentsOf: directory.appending(path: "years.json")))
            yearList = list
            return list
        } catch {
            throw EPACatalogError.malformed(file: "years.json")
        }
    }

    public func makes(year: Int) throws -> [String] {
        try table(year).keys.sorted(by: naturalOrder)
    }

    public func models(year: Int, make: String) throws -> [String] {
        try table(year)[make]?.keys.sorted(by: naturalOrder) ?? []
    }

    /// Every row of a model, ordered by trim.
    public func trims(year: Int, make: String, model: String) throws -> [EPAEntry] {
        try table(year)[make]?[model]?.sorted { naturalOrder($0.trim, $1.trim) || ($0.trim == $1.trim && $0.epaID < $1.epaID) } ?? []
    }

    /// The row with this EPA id in that year, or nil when the year has none. A saved vehicle finds its row by its year and id alone: ids
    /// are unique across the dataset, and the make and model it was saved with are names, not keys.
    public func entry(year: Int, epaID: Int) throws -> EPAEntry? {
        try table(year).values.flatMap { $0.values.flatMap { $0 } }.first { $0.epaID == epaID }
    }

    private func table(_ year: Int) throws -> [String: [String: [EPAEntry]]] {
        if let cached = tables[year] { return cached }
        let file = "\(year).json.lzfse", url = directory.appending(path: file)
        guard FileManager.default.fileExists(atPath: url.path) else { throw EPACatalogError.missingYear(year) }
        do {
            guard let json = try decompress(Data(contentsOf: url)) else { throw EPACatalogError.malformed(file: file) }
            let raw = try JSONDecoder().decode(RawYear.self, from: json)
            guard raw.year == year else { throw EPACatalogError.malformed(file: file) }
            var table: [String: [String: [EPAEntry]]] = [:]
            for (make, models) in raw.makes {
                for (model, rows) in models {
                    table[make, default: [:]][model] = try rows.map { row in
                        guard let entry = row.entry(year: year, make: make, model: model) else { throw EPACatalogError.malformed(file: file) }
                        return entry
                    }
                }
            }
            tables[year] = table
            return table
        } catch {
            throw EPACatalogError.malformed(file: file)
        }
    }
}

/// The most a year file may decompress to. The biggest, 1984, is 316,474 bytes of JSON; a file that decompresses to more is not the
/// dataset's, and is refused without growing a buffer for it.
let maxYearBytes = 1_000_000

/// `packed` decompressed, or nil when it is empty, corrupt, truncated or decompresses to more than `maxYearBytes`.
private func decompress(_ packed: Data) -> Data? {
    let source = [UInt8](packed)
    var json = [UInt8](repeating: 0, count: maxYearBytes + 1)
    let count = compression_decode_buffer(&json, maxYearBytes + 1, source, source.count, nil, COMPRESSION_LZFSE)
    return (1...maxYearBytes).contains(count) ? Data(json[..<count]) : nil
}

private let english = Locale(identifier: "en")

/// Orders like `Intl.Collator('en', {numeric: true})`, which the web planner's pickers use: runs of digits compare as numbers ("2"
/// before "10", the model "300" before "911"), and case and accents only break ties. Equal-collating strings fall back to code points.
func naturalOrder(_ a: String, _ b: String) -> Bool {
    switch a.compare(b, options: .numeric, range: nil, locale: english) {
    case .orderedAscending: true
    case .orderedDescending: false
    case .orderedSame: a < b
    }
}

private let epaKinds: [String: Vehicle.Kind] = ["gas": .gas, "diesel": .diesel, "hybrid": .hybrid, "phev": .plugInHybrid, "ev": .electric]

/// The dataset's JSON as written: `{"year":2023,"makes":{make:{model:[row]}}}`.
private struct RawYear: Decodable {
    var year: Int
    var makes: [String: [String: [RawRow]]]
}

private struct RawRow: Decodable {
    var id: Int
    var trim: String
    var fuel: String
    var kind: String
    var city: Int
    var hwy: Int
    var comb: Int
    var kwh100: Double?
    var range: Int?

    /// nil when `kind` is not one of the dataset's five. The grade follows the web planner: anything but the named fuels is regular. The
    /// kWh per 100 miles is rounded to a tenth, as the web's picker does (`carFromEpa`, CarForm.js), so the entry, the vehicle and the cost all use 25.5.
    func entry(year: Int, make: String, model: String) -> EPAEntry? {
        guard let kind = epaKinds[kind] else { return nil }
        let grade: Vehicle.FuelGrade = switch fuel {
        case "Midgrade Gasoline": .midgrade
        case "Premium Gasoline": .premium
        case "Diesel": .diesel
        case "Electricity": .electricity
        default: .regular
        }
        return EPAEntry(year: year, make: make, model: model, trim: trim, epaID: id, kind: kind, fuelGrade: grade, city: city,
                        highway: hwy, combined: comb, kWhPer100Miles: kwh100.map { ($0 * 10).rounded() / 10 }, rangeMiles: range)
    }
}
