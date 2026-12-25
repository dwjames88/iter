import Foundation
import Testing
import IterPlan
@testable import IterTripAI

// No type that can carry an Apple result, or anything derived from Apple's road line, is `Codable`, so nothing can write one by
// accident (DESIGN 1.7). And no network in the core.

@Suite struct AlongTransience {
    /// Fails the day any of these gains `Encodable` or `Decodable` in this module (a check at run time, so it needs no list of
    /// conformances to agree with). The one `Codable` type is the model's answer, which holds only his words.
    @Test func noValueThatCanHoldAnAppleResultIsCodable() {
        let transient: [Any.Type] = [
            AlongCandidate.self, AlongFacts.self, AlongRow.self, AlongRanking.self, Detour.self, Tenths.self, RouteLeg.self, RouteLine.self,
            CorridorTile.self, CorridorPlan.self, InsertionPoint.self, InsertionEffect.self, InsertionFigures.self, InsertionFigures.DayDriving.self, InsertionOutcome.self,
            CorridorRequest.self, AlongKind.self, AlongSource.self, AlongCategory.self, AlongRequestGroup.self, WholeUnits.self,
            StopConflict.self, AlongOrder.self,
            // Three drives, two of them Apple's road lines between an Apple place and the trip; and the trip scheduled once, with its drives.
            RoutedDrives.self, InsertionBaseline.self,
            // IterPlan's projection: derived from Apple's road line, so it is pinned here too.
            PathProjection.self,
        ]
        for type in transient {
            #expect(!(type is any Encodable.Type), "\(type) must not be Encodable")
            #expect(!(type is any Decodable.Type), "\(type) must not be Decodable")
        }
        let answer: Any.Type = CorridorRequestDTO.self
        #expect(answer is any Encodable.Type && answer is any Decodable.Type)
    }

    /// The core's sources, beside this file in the package (`Packages/Iter/Sources/IterTripAI/Along`).
    static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()      // Tests/IterTripAITests/Along
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()  // Packages/Iter
        .appendingPathComponent("Sources/IterTripAI/Along")

    /// No network and no model call in the core: its sources name no URL session, no network framework and no model framework. Runs
    /// where the package's sources can be read (the Mac's `swift test`); elsewhere it is reported skipped, never passed.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: AlongTransience.sources.path)))
    func theCoreReachesNothingOffTheDevice() throws {
        let folder = Self.sources
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        #expect(files.count >= 9)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            // No locale, time zone or calendar of the device's own: every one is passed in.
            for banned in ["URLSession", "import Network", "import FoundationModels", "import MapKit", "LanguageModelSession", ".current",
                           ".autoupdatingCurrent"] {
                #expect(!text.contains(banned), "\(file.lastPathComponent) names \(banned)")
            }
        }
    }
}
