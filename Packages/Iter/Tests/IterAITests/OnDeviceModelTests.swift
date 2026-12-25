import Foundation
import Testing

/// This package's root, from this file's path (`…/Packages/Iter/Tests/IterAITests/<this file>`).
let onDeviceModelPackageRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

#if os(macOS)
/// On the Mac the package is always on disk where the test was built from: the scan always runs, and a missing source fails it.
let onDeviceModelSourcesScanned = true
#else
/// Elsewhere (the simulator) the scan runs only where the host's package is readable; where it is not, it is reported skipped.
let onDeviceModelSourcesScanned = FileManager.default.fileExists(
    atPath: onDeviceModelPackageRoot.appendingPathComponent("Package.swift").path)
#endif

/// G14: every Foundation Models session in the package is made with the on-device model named,
/// `model: SystemLanguageModel.default`, the model whose availability `FoundationModelsLanguageModel.availability()` reads.
/// `LanguageModelSession` has no public property that says which model a session uses (FoundationModels' interface in the
/// macOS 27.3 SDK), so this reads the source, as `GroundingTests` does for `GroundedCoordinate(`. Whitespace and line breaks
/// after the parenthesis are skipped. A session made in a way other than `LanguageModelSession(` or
/// `LanguageModelSession.init(` (for example `.init(` against a declared type) is not seen here.
@Suite struct OnDeviceModelTests {
    /// The scan never passes by not looking: on the Mac it always runs and FAILS when the sources are not where `#filePath` says;
    /// elsewhere it runs only where the host's package is readable, and Swift Testing reports it SKIPPED where it is not.
    @Test(.enabled(if: onDeviceModelSourcesScanned, "The sources are read only where the package is on disk (always on the Mac)"))
    func everySessionNamesTheOnDeviceModel() throws {
        let manifest = onDeviceModelPackageRoot.appendingPathComponent("Package.swift")
        try #require(FileManager.default.fileExists(atPath: manifest.path), "no package at \(onDeviceModelPackageRoot.path)")
        let sourcesDirectory = onDeviceModelPackageRoot.appendingPathComponent("Sources")
        let named = "model: SystemLanguageModel.default"
        let files = try FileManager.default.subpathsOfDirectory(atPath: sourcesDirectory.path).filter { $0.hasSuffix(".swift") }
        #expect(files.count > 100)
        var sessions: [String] = []
        var unnamed: [String] = []
        for file in files {
            let text = try String(contentsOf: sourcesDirectory.appendingPathComponent(file), encoding: .utf8)
            for call in ["LanguageModelSession(", "LanguageModelSession.init("] {
                var rest = text[...]
                while let found = rest.range(of: call) {
                    let site = "\(file):\(text[..<found.lowerBound].filter { $0 == "\n" }.count + 1)"
                    sessions.append(site)
                    if !rest[found.upperBound...].drop(while: \.isWhitespace).hasPrefix(named) { unnamed.append(site) }
                    rest = rest[found.upperBound...]
                }
            }
        }
        #expect(sessions.count >= 2, "the adapter's two sessions were not found: \(sessions)")
        #expect(unnamed.isEmpty, "a session made without naming the on-device model: \(unnamed)")
        let adapter = try String(contentsOf: sourcesDirectory.appendingPathComponent("IterAI/FoundationModelsLanguageModel.swift"),
                                 encoding: .utf8)
        #expect(adapter.contains("SystemLanguageModel.default.availability"), "the availability check reads another model")
    }
}
