import Foundation
import Testing
@testable import IterStore

/// The two tests that run the writer. Neither runs in a normal run.
///
/// - `ITER_WRITE_V5_FIXTURE=<path of Tests/IterStoreTests/Fixtures>` writes `stores/v5/` and `model-hashes-v5.json` THERE, once,
///   and refuses if either already exists: the fixture is never regenerated.
/// - `ITER_VERIFY_V5_FIXTURE=1` runs the writer into a fresh temporary folder and compares what it made with the committed
///   fixture by CONTENT (the dumps, the hashes), not by bytes (SQLite files are not byte-identical between runs). It leaves the
///   committed files alone. It holds only on a tree whose live schema is still V5: once V6 lands the writer writes a V6 store.
@Suite("V5 fixture writer (only when asked)", .serialized)
@MainActor
struct V5FixtureWriterTests {
    @Test(.enabled(if: V5Env.writeTarget != nil, "set ITER_WRITE_V5_FIXTURE=<path of Tests/IterStoreTests/Fixtures> to write the fixture, once"))
    func writeTheFixtureOnce() async throws {
        let root = URL(fileURLWithPath: try #require(V5Env.writeTarget), isDirectory: true)
        let storesDestination = root.appending(path: "stores/v5", directoryHint: .isDirectory)
        let hashesDestination = root.appending(path: V5Committed.hashesFileName)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: storesDestination.path), !fm.fileExists(atPath: hashesDestination.path) else {
            Issue.record("the v5 fixture already exists at \(root.path): it is written once and never regenerated")
            return
        }
        guard fm.fileExists(atPath: root.appending(path: "model-hashes.json").path) else {
            Issue.record("\(root.path) is not the Fixtures folder (no model-hashes.json)")
            return
        }

        let work = try V5Sandbox.makeDirectory("writer")
        defer { try? fm.removeItem(at: work) }
        let output = try await V5FixtureWriter.run(in: work)

        // The writer must be stable: a second run in this process, into a fresh folder, gives the same content.
        let work2 = try V5Sandbox.makeDirectory("writer-again")
        defer { try? fm.removeItem(at: work2) }
        let again = try await V5FixtureWriter.run(in: work2)
        let againDifferences = try V5DumpComparison.differences(expected: output.expected, actual: again.expected)
            + V5DumpComparison.differences(expected: output.asWritten, actual: again.asWritten)
        #expect(againDifferences.isEmpty, Comment(rawValue: againDifferences.prefix(30).joined(separator: "\n")))
        #expect(output.expected == again.expected && output.asWritten == again.asWritten)
        let firstHashes = try JSONSerialization.jsonObject(with: output.hashes) as? NSDictionary
        let againHashes = try JSONSerialization.jsonObject(with: again.hashes) as? NSDictionary
        #expect(firstHashes != nil && firstHashes?.isEqual(againHashes) == true, "the hashes document is the same on a second run")
        print("V5 FIXTURE second run in the same process: \(againDifferences.count) difference(s)")
        guard againDifferences.isEmpty, output.expected == again.expected, output.asWritten == again.asWritten else { return }

        // The store must have been closed properly: an empty -wal, or none.
        let walSize = output.fileSizes["Iter.store-wal"] ?? -1
        #expect(walSize <= 0, "the -wal still holds \(walSize) bytes: a container was not released before the copy")
        guard walSize <= 0 else { return }

        try fm.createDirectory(at: storesDestination, withIntermediateDirectories: true)
        for name in V5Committed.storeFiles where fm.fileExists(atPath: output.storeFolder.appending(path: name).path) {
            try fm.copyItem(at: output.storeFolder.appending(path: name), to: storesDestination.appending(path: name))
        }
        try output.asWritten.encoded().write(to: storesDestination.appending(path: "as-written.json"))
        try output.expected.encoded().write(to: storesDestination.appending(path: "expected.json"))
        try output.hashes.write(to: hashesDestination)

        print("V5 FIXTURE WRITTEN to \(storesDestination.path)")
        print("V5 FIXTURE file sizes (bytes): \(output.fileSizes.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))")
        let e = output.expected
        print("V5 FIXTURE records: folders \(e.folders.count), places \(e.places.count), trips \(e.trips.count), stops \(e.stops.count), "
              + "tripRuns \(e.tripRuns.count), stopVisits \(e.stopVisits.count), deletions \(e.deletions.count), syncPeers \(e.syncPeers.count)")
        for line in output.directWrites { print("V5 FIXTURE direct write: \(line)") }
    }

    @Test(.enabled(if: V5Env.verify, "set ITER_VERIFY_V5_FIXTURE=1 to run the writer again and compare it with the committed fixture"))
    func aSecondRunOfTheWriterGivesTheCommittedContent() async throws {
        let before = try V5Committed.checksums()
        let folder = try V5Committed.folder
        let committedExpected = try V5Dump.decode(Data(contentsOf: folder.appending(path: "expected.json")))
        let committedAsWritten = try V5Dump.decode(Data(contentsOf: folder.appending(path: "as-written.json")))
        let committedHashes = try JSONSerialization.jsonObject(with: Data(contentsOf: V5Committed.hashesFile))

        let work = try V5Sandbox.makeDirectory("verify")
        defer { try? FileManager.default.removeItem(at: work) }
        let output = try await V5FixtureWriter.run(in: work)

        let expectedDifferences = try V5DumpComparison.differences(expected: committedExpected, actual: output.expected)
        #expect(expectedDifferences.isEmpty, Comment(rawValue: expectedDifferences.joined(separator: "\n")))
        #expect(committedExpected == output.expected, "expected.json: the whole dump, trip plans included")
        let asWrittenDifferences = try V5DumpComparison.differences(expected: committedAsWritten, actual: output.asWritten)
        #expect(asWrittenDifferences.isEmpty, Comment(rawValue: asWrittenDifferences.joined(separator: "\n")))
        #expect(committedAsWritten == output.asWritten, "as-written.json")
        let freshHashes = try JSONSerialization.jsonObject(with: output.hashes)
        #expect((committedHashes as? NSDictionary)?.isEqual(freshHashes) == true, "model-hashes-v5.json")
        print("V5 FIXTURE second run: \(expectedDifferences.count) difference(s) in expected.json, \(asWrittenDifferences.count) in as-written.json; "
              + "its own store files were \(output.fileSizes.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))")

        #expect(V5Committed.changes(from: before, to: try V5Committed.checksums()).isEmpty, "the committed files were left alone")
    }
}
