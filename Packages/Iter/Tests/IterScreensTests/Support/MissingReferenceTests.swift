import Foundation
import SwiftUI
import Testing
@testable import IterScreens

/// A reference that is missing is a failure and writes nothing, unless the record switch (`ITER_SNAPSHOT_RECORD=1`) is set. One rule across
/// the snapshot helpers: `PanelSnapshot` and `ComponentSnapshot` already failed on a missing reference; the two `Snapshot` copies used to
/// record it, so a test whose reference was never committed passed on its first run and wrote a file nobody had looked at. These tests point
/// the helper at a throw-away folder and give it the switch as an argument, so they never touch `Design/snapshots` or the environment.
@MainActor @Suite("Snapshot harness: a missing reference", .serialized) struct MissingReferenceTests {
    private let size = CGSize(width: 60, height: 30)

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("IterMissingReference-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func files(in dir: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() }

    @Test func aMissingReferenceFailsAndWritesNothing() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        // The comparison reports a failure (withKnownIssue fails the test when none is recorded)...
        await withKnownIssue {
            try await Snapshot.assertMatches(Text(verbatim: "Iter"), name: "no-such-reference", size: size, referencesIn: dir, records: false)
        }
        // ...and nothing exists afterwards.
        #expect(files(in: dir).isEmpty, "a missing reference must not be recorded: \(files(in: dir))")
        for appearance in SnapshotAppearance.allCases {
            #expect(!FileManager.default.fileExists(atPath: Snapshot.referenceURL(name: "no-such-reference", appearance: appearance, in: dir).path))
        }
    }

    @Test func withTheRecordSwitchTheReferenceIsWrittenAndALaterPlainRunMatchesIt() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await Snapshot.assertMatches(Text(verbatim: "Iter"), name: "recorded-here", size: size, referencesIn: dir, records: true)
        for appearance in SnapshotAppearance.allCases {
            #expect(FileManager.default.fileExists(atPath: Snapshot.referenceURL(name: "recorded-here", appearance: appearance, in: dir).path))
        }
        try await Snapshot.assertMatches(Text(verbatim: "Iter"), name: "recorded-here", size: size, referencesIn: dir, records: false)
    }

    /// A recording into a folder the test gives says nothing a script could read as "a reference was recorded unasked"; only a recording
    /// into the real reference folder (no folder given) does. The first two tests are the rule itself; the third runs the helper.
    @Test func aFolderGivenByArgumentIsNeverAnnounced() {
        let folder = URL(fileURLWithPath: "/tmp/IterMissingReference-0000")
        let url = Snapshot.referenceURL(name: "x", appearance: .light, in: folder)
        #expect(Snapshot.recordedAnnouncement(url, folder: folder) == nil, "a throw-away folder: no 'Snapshot: recorded' line")
    }

    @Test func theRealReferenceFolderIsStillAnnounced() {
        let url = Snapshot.referenceURL(name: "x", appearance: .light, in: nil)
        #expect(Snapshot.recordedAnnouncement(url, folder: nil) == "Snapshot: recorded \(url.path)")
    }

    @Test func recordingIntoAGivenFolderPrintsNothingThroughTheHelper() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        var said: [String] = []
        try await Snapshot.assertMatches(Text(verbatim: "Iter"), name: "quiet", size: size, referencesIn: dir, records: true, announce: { said.append($0) })
        #expect(said.isEmpty, "announced: \(said)")
        #expect(files(in: dir).count == 2, "both appearances were still written: \(files(in: dir))")
    }
}
