import Foundation
import Testing

// Support for the V5 fixture store tests. Nothing here names a real library location: every store these tests write or
// open is at an explicit URL inside a fresh folder of the system temporary directory, and `V5Sandbox` refuses any URL
// that is not. The committed fixture is only ever COPIED (see `V5Committed`).

struct V5SandboxError: Error, CustomStringConvertible {
    var description: String
}

enum V5Sandbox {
    /// The temporary directory with symbolic links resolved (`/var` is `/private/var` on a Mac).
    static var tempRoot: URL { FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL }

    /// A fresh `iter-v5-<label>-<UUID>` folder inside the temporary directory.
    static func makeDirectory(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "iter-v5-\(label)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try requireInsideTemp(dir)
        return dir
    }

    /// Throws unless `url` is inside the temporary directory (and not in an Application Support or group container
    /// folder, which no temporary directory is). Called before any store is created or opened.
    static func requireInsideTemp(_ url: URL) throws {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard path.hasPrefix(tempRoot.path + "/") else {
            throw V5SandboxError(description: "refusing \(path): not inside the temporary directory \(tempRoot.path)")
        }
        for forbidden in ["/Application Support/", "/Group Containers/", "/Library/Mobile Documents/"] where path.contains(forbidden) {
            throw V5SandboxError(description: "refusing \(path): inside a real library location (\(forbidden))")
        }
    }

    /// Copies `Iter.store`, `-wal` and `-shm` (those that exist) from `source` into a fresh sandbox folder and returns
    /// the folder. The copy is the only thing a test ever opens.
    static func copyStore(from source: URL, label: String) throws -> URL {
        let dir = try makeDirectory(label)
        for suffix in ["", "-wal", "-shm"] {
            let from = source.appending(path: "Iter.store" + suffix)
            guard FileManager.default.fileExists(atPath: from.path) else { continue }
            try FileManager.default.copyItem(at: from, to: dir.appending(path: "Iter.store" + suffix))
        }
        return dir
    }
}

/// The committed v5 fixture: where it is, and a guard that no test changes it.
enum V5Committed {
    static let storeFiles = ["Iter.store", "Iter.store-wal", "Iter.store-shm"]
    static let dumpFiles = ["as-written.json", "expected.json"]
    static let hashesFileName = "model-hashes-v5.json"

    /// `Fixtures/stores/v5` inside the test bundle. Never open anything in it in place.
    static var folder: URL {
        get throws { try TestSupport.fixturesRoot.appending(path: "stores/v5", directoryHint: .isDirectory) }
    }

    static var hashesFile: URL {
        get throws { try TestSupport.fixturesRoot.appending(path: hashesFileName) }
    }

    /// SHA-256 of every committed file by name (`stores/v5/<name>` and `model-hashes-v5.json`); "missing" for a file that is
    /// not there.
    static func checksums(storeFolder: URL, hashesFile: URL) -> [String: String] {
        var out: [String: String] = [:]
        for name in storeFiles + dumpFiles {
            out["stores/v5/" + name] = (try? TestSupport.sha256(storeFolder.appending(path: name))) ?? "missing"
        }
        out[hashesFileName] = (try? TestSupport.sha256(hashesFile)) ?? "missing"
        return out
    }

    static func checksums() throws -> [String: String] {
        checksums(storeFolder: try folder, hashesFile: try hashesFile)
    }

    /// Taken the first time any test of these suites touches the fixture, which is before that test does anything.
    static let atFirstTouch: [String: String] = (try? checksums()) ?? [:]

    /// The names whose bytes differ between two checksum sets.
    static func changes(from before: [String: String], to after: [String: String]) -> [String] {
        Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }.sorted()
    }

    /// Runs `body`, then requires that no committed file differs from what it was before `body` and from what it was when
    /// the suites first touched it.
    @discardableResult
    static func unchanged<T>(_ body: () throws -> T, sourceLocation: SourceLocation = #_sourceLocation) throws -> T {
        let first = atFirstTouch
        let before = try checksums()
        let result = try body()
        let after = try checksums()
        #expect(first.count == storeFiles.count + dumpFiles.count + 1, "the first reading saw every committed file",
                sourceLocation: sourceLocation)
        #expect(!first.values.contains("missing"), "every committed file is present", sourceLocation: sourceLocation)
        #expect(changes(from: before, to: after).isEmpty, "this test changed a committed file: \(changes(from: before, to: after))",
                sourceLocation: sourceLocation)
        #expect(changes(from: first, to: after).isEmpty,
                "a committed file differs from its first reading: \(changes(from: first, to: after))", sourceLocation: sourceLocation)
        return result
    }
}

/// The switches of the gated tests. Normal runs set none of them.
enum V5Env {
    private static var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// `ITER_WRITE_V5_FIXTURE=<path of Tests/IterStoreTests/Fixtures>`: write the fixture there, once.
    static var writeTarget: String? { environment["ITER_WRITE_V5_FIXTURE"].flatMap { $0.isEmpty ? nil : $0 } }

    /// `ITER_VERIFY_V5_FIXTURE=1`: run the writer into a fresh temporary folder and compare it with the committed fixture.
    static var verify: Bool { environment["ITER_VERIFY_V5_FIXTURE"] == "1" }
}
