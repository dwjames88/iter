import Foundation
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// The dry run's V5 path (`DryRunner.runV5`, `V5Oracle`) on COPIES of the committed V5 fixture, with no environment variable: a pass
/// on the fixture, a failure when one field is changed on purpose, and a check that nothing a record holds reaches the report. The
/// real-store run is `RealStoreDryRunTests`, which picks this path itself when the store's identifier is 5.x.
@Suite("V5 dry-run oracle")
@MainActor
struct V5OracleTests {
    /// A copy of the committed store, and an output folder beside it, both in fresh sandbox folders.
    struct Sandbox {
        let store: URL
        let out: URL
        var none: URL { out.appending(path: "no-old-code-dump.expected.json") }
        var work: URL { out.appending(path: "run", directoryHint: .isDirectory) }
        func remove() { try? FileManager.default.removeItem(at: store); try? FileManager.default.removeItem(at: out) }
    }

    static func sandbox(_ label: String) throws -> Sandbox {
        Sandbox(store: try V5Sandbox.copyStore(from: V5Committed.folder, label: "oracle-\(label)"),
                out: try V5Sandbox.makeDirectory("oracle-out-\(label)"))
    }

    static func message(_ lines: [String]) -> Comment { Comment(rawValue: lines.prefix(40).joined(separator: "\n")) }

    /// "entity.field" -> how many records differ in it.
    static func kinds(_ list: [StoreDifference]) -> [String: Int] {
        Dictionary(grouping: list, by: { "\($0.entity).\($0.field)" }).mapValues(\.count)
    }

    // MARK: The reader

    /// The frozen V5 classes, mirrored, dump to exactly what the V5 writer's own dump of the committed store says: the same reader the
    /// fixture proofs trust, so a pass of the dry run means "the upgrade left every V5 column as the V5 classes read it".
    @Test func theFrozenV5ReaderGivesTheCommittedAsWrittenDump() throws {
        try V5Committed.unchanged {
            let sandbox = try Self.sandbox("reader")
            defer { sandbox.remove() }
            let read = try V5Oracle.readBefore(storeURL: sandbox.store.appending(path: "Iter.store"))
            let asWritten = try V5FixtureTests.loadDump("as-written.json")
            let differences = try V5DumpComparison.differences(expected: asWritten, actual: read)
            #expect(differences.isEmpty, Self.message(differences))
            #expect(!read.flattenedFolderIDs.isEmpty, "the fixture has nested folders, so the flatten path is exercised")
            #expect(read.entityCounts.values.allSatisfy { $0 > 0 }, "all eight entities hold records")
        }
    }

    // MARK: The run

    @Test func theDryRunPassesOnACopyOfTheV5Fixture() throws {
        try V5Committed.unchanged {
            let sandbox = try Self.sandbox("pass")
            defer { sandbox.remove() }
            let runner = try DryRunner(input: sandbox.store, expectedURL: sandbox.none, out: sandbox.work)
            try runner.run()
            let report = runner.report
            #expect(report.problems.isEmpty, Self.message(report.problems))
            #expect(report.inputUnchanged)
            #expect(report.detectedSchema == "5.0.0" && report.rawVersionIdentifiers == ["5.0.0"])
            let comparison = try #require(report.comparison)
            #expect(comparison.differences.isEmpty && comparison.checks > 500, "every field of every record was looked at (\(comparison.checks))")
            #expect(try #require(report.libraryComparison).differences.isEmpty)

            // The counts: all eight entities as the committed dump has them; the upgrade adds the vehicle table, empty.
            let expected = try V5FixtureTests.loadDump("expected.json")
            let counts = try #require(report.entityCounts)
            #expect(counts.before == expected.entityCounts)
            #expect(counts.after == expected.entityCounts.merging(["vehicles": 0]) { a, _ in a })
            #expect(report.countsBefore == report.countsAfter)

            // The backup the open made: the raw files, one `.iter` per trip, backup.json.
            let backup = try #require(report.backup)
            #expect(backup.iterFiles == expected.trips.count)
            #expect(backup.rawFiles.allSatisfy { $0.contains("identical to the input") || $0.contains("absent in both") }, Comment(rawValue: "\(backup.rawFiles)"))
            #expect(backup.manifest["schemaVersionFound"] == "5.0.0")
            #expect(report.failurePath?.originalFilesUnchanged == true)
        }
    }

    /// A pass has teeth: five fields of the upgraded picture are changed, and the run reports each, by entity and field name, once.
    @Test func aFieldChangedOnPurposeIsCountedAndNothingOfTheRecordsReachesTheReport() throws {
        try V5Committed.unchanged {
            let sandbox = try Self.sandbox("teeth")
            defer { sandbox.remove() }
            let runner = try DryRunner(input: sandbox.store, expectedURL: sandbox.none, out: sandbox.work)
            runner.tamperAfter = { picture in
                picture.stops[1].dwellMinutes += 1
                picture.places[0].facing = (picture.places[0].facing ?? 0) + 1
                picture.trips[0].name += " (changed)"
                picture.syncPeers[0].peerName = "changed"
                picture.folders.removeLast()
            }
            try runner.run()
            runner.writeReport()
            let report = runner.report
            let comparison = try #require(report.comparison)
            #expect(Self.kinds(comparison.differences) == [
                "stop.dwellMinutes": 1, "place.facing": 1, "trip.name": 1, "syncPeer.peerName": 1,
                "folder.record missing after the upgrade": 1,
            ], Self.message(comparison.differences.map(\.description)))
            #expect(!report.passed)
            #expect(report.problems.contains { $0.hasSuffix("difference(s) between the new store and the V5 reader's picture") })
            #expect(report.inputUnchanged, "a failing comparison is still not a change to the input")

            // What a person typed never reaches the files the run writes.
            let written = try [String(contentsOf: sandbox.work.appending(path: "report.json"), encoding: .utf8),
                               String(contentsOf: sandbox.work.appending(path: "report.md"), encoding: .utf8)].joined()
            let expected = try V5FixtureTests.loadDump("expected.json")
            var typed = Set<String>()
            typed.formUnion(expected.trips.flatMap { [$0.name, $0.notes] })
            typed.formUnion(expected.places.flatMap { [$0.name, $0.locality, $0.blurb, $0.notes] })
            typed.formUnion(expected.stops.flatMap { [$0.note, $0.driveNote] })
            typed.formUnion(expected.folders.map(\.name))
            typed.formUnion(expected.syncPeers.map(\.peerName))
            let probes = typed.filter { $0.count >= 6 }
            #expect(probes.count > 10, "the fixture has enough text to look for (\(probes.count))")
            for text in probes { #expect(!written.contains(text), "report.json or report.md holds record text of \(text.count) characters") }
        }
    }

    /// The comparison itself, on dumps: equal gives nothing; a change inside a trip's plan is named by its path, with no index.
    @Test func theComparisonNamesAFieldInsideAPlanWithoutItsValue() throws {
        try V5Committed.unchanged {
            let expected = try V5FixtureTests.loadDump("expected.json")
            let same = try V5Oracle.compare(expected: expected, actual: expected)
            #expect(same.differences.isEmpty && same.checks > 500)
            var changed = expected
            let tripIndex = try #require(changed.trips.firstIndex { ($0.plan?.stops.isEmpty == false) })
            changed.trips[tripIndex].plan?.stops[0].note += " (changed)"
            let result = try V5Oracle.compare(expected: expected, actual: changed)
            #expect(Self.kinds(result.differences) == ["trip.plan.stops.note": 1], Self.message(result.differences.map(\.description)))
            #expect(result.differences.allSatisfy { $0.label == nil && $0.before == "(not shown)" && $0.after == "(not shown)" })
        }
    }

    // MARK: A store below V5 still goes the old way

    /// The old code's path is untouched: a V4 store with the old code's committed dump runs as before.
    @Test func aStoreBelowV5StillGoesThroughTheOldCodesDump() throws {
        let source = try TestSupport.fixturesRoot.appending(path: "stores/v4-realistic", directoryHint: .isDirectory)
        let store = try V5Sandbox.copyStore(from: source, label: "oracle-v4")
        let out = try V5Sandbox.makeDirectory("oracle-out-v4")
        defer { try? FileManager.default.removeItem(at: store); try? FileManager.default.removeItem(at: out) }
        let runner = try DryRunner(input: store, expectedURL: source.appending(path: "expected.json"), out: out.appending(path: "run", directoryHint: .isDirectory))
        try runner.run()
        let report = runner.report
        #expect(report.problems.isEmpty, Self.message(report.problems))
        #expect(report.detectedSchema == "4.0.0" && report.oldCodeWrittenSchema == "4.0.0")
        #expect(report.entityCounts == nil, "the old path reports four entities, not eight")
        #expect(report.comparison?.differences.isEmpty == true && (report.comparison?.checks ?? 0) > 0)
    }
}
