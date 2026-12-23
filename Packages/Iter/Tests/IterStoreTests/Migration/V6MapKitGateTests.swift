import Foundation
import Testing

/// Where the gate reads from. Outside the suite because the suite's `.enabled` trait names it, and a trait cannot name a member of the
/// type it is attached to (the compiler reports a circular reference), the same way `DryRunEnvironment` serves `RealStoreDryRunTests`.
enum V6MapKitGateSources {
    /// `Packages/Iter/Sources`, found from this file.
    static let sources: URL? = {
        let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources", directoryHint: .isDirectory)
        return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
    }()
}

/// Apple's terms: nothing in the package writes a stay's booking text or a vehicle's figures from
/// an `MKMapItem`, and `stayMapItemID` is only ever given a Place ID (`.identifier`), a stored copy of one, a sample's literal, or nil.
/// A scan of the sources: skipped where they cannot be read (a simulator), failing on the Mac if they are missing; never passing by
/// not looking.
@Suite(.enabled(if: V6MapKitGateSources.sources != nil, "the package's Sources folder is not readable here"))
struct V6MapKitGateTests {
    static func swiftFiles() throws -> [(path: String, text: String)] {
        let root = try #require(V6MapKitGateSources.sources)
        let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        return try walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map {
            ($0.path.replacingOccurrences(of: root.path + "/", with: ""), try String(contentsOf: $0, encoding: .utf8))
        }
    }

    @Test func noFileThatUsesAMapItemWritesBookingTextOrAVehicleFigure() throws {
        let files = try Self.swiftFiles()
        #expect(files.count > 100, "the scan found too few sources to mean anything")
        let written = try Regex(#"\b(stayURL|stayConfirmation|stayNotes|cityMPG|highwayMPG|combinedMPG|kWhPer100Miles|rangeMiles|tankGallons|epaID)\s*[:=]"#)
        let offenders = files.filter { $0.text.contains("MKMapItem") && $0.text.contains(written) }.map(\.path)
        #expect(offenders.isEmpty, "\(offenders)")
    }

    @Test func aStayPlaceIDIsOnlyEverAPlaceID() throws {
        let assignment = try Regex(#"stayMapItemID\s*[:=]\s*([^,)\n]*)"#)
        // nil, a declaration, a sample's literal, a copy of a stored one, a decoded one, or a map item's `identifier`.
        let allowed = try Regex(#"^\s*(nil|String\??(\s*=\s*nil)?|"[^"]*"|([A-Za-z_][\w?!]*\.)*stayMapItemID|try c\.decode.*|.*\bidentifier\b.*)\s*$"#)
        var offenders: [String] = []
        for file in try Self.swiftFiles() {
            for (number, line) in file.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                for match in line.matches(of: assignment) {
                    let rhs = String(line[match.output[1].range!])
                    if rhs.wholeMatch(of: allowed) == nil { offenders.append("\(file.path):\(number + 1): \(rhs)") }
                }
            }
        }
        #expect(offenders.isEmpty, "\(offenders)")
    }
}
