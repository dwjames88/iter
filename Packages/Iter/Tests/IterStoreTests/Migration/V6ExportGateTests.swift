import Foundation
import Testing

/// Where the gate reads from. Outside the suite because the suite's `.enabled` trait names it, and a trait cannot name a member of the
/// type it is attached to (the compiler reports a circular reference), the same way `DryRunEnvironment` serves `RealStoreDryRunTests`.
enum V6ExportGateRoots {
    /// The repository, found from this file.
    static let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The package's `Sources`, when it can be read.
    static let packageSources: URL? = {
        let url = repository.appending(path: "Packages/Iter/Sources", directoryHint: .isDirectory)
        return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
    }()
}

/// Where a file holding every booking leaves the app. A library file is complete (a backup of everything, booking text included), and
/// so is a trip file in the complete form (Send to iPhone). Every place that makes one, that passes on a trip file's form it was given,
/// or that names the form's type, is on these lists by file and count, so a new one is a decision someone made, never an accident.
///
/// It reads the package's sources and both apps' sources. It runs wherever the package's sources can be read, and fails if either
/// app's folder cannot be found, so it never passes by not looking; on a device or simulator, where no source can be read, it does not
/// run. What it cannot see: the widget's, the rig's and the tools' sources, and any extension added later in a folder of its own (App
/// Intents, a share extension). A place there that makes one of these files must first be added to what it reads.
@Suite(.enabled(if: V6ExportGateRoots.packageSources != nil, "the package's sources are not readable here"))
struct V6ExportGateTests {
    /// The Mac and iPhone apps' `Sources`: required wherever the package's sources are read.
    static let appFolders = ["Mac/Sources", "iOS/Sources"]

    /// Every call that makes a complete file, by what it calls: a library file, the two files Send to iPhone writes, and the library
    /// file's one public builder, and the Montana sample (CostsSettingsSample), which builds one in memory over an in-memory container and
    /// imports it; it never encodes or writes it. A caller that encodes or writes one does not belong on this list.
    static let completeFileMakers: [String: [String: Int]] = [
        "exportLibrary(": [
            "Mac/Sources/Shell/ShellCommands.swift": 1,
            "Mac/Sources/Shell/WindowShell.swift": 1,
            "Packages/Iter/Sources/IterFeatures/Library/LibraryModel.swift": 1,
            "Packages/Iter/Sources/IterFeatures/Library/SendFile.swift": 1,
            "iOS/Sources/Sharing/SharingCenter.swift": 1,
        ],
        "SendFile.trip(": ["Mac/Sources/Shell/SendToIPhone.swift": 1],
        "SendFile.library(": ["Mac/Sources/Shell/SendToIPhone.swift": 1],
        "ITERFileV2.library(": [
            "Packages/Iter/Sources/IterScreens/Costs/CostsSettingsSample.swift": 1,
            "Packages/Iter/Sources/IterStore/Repositories/LibraryStore+Documents.swift": 1,
        ],
    ]

    /// Every call of the three functions that make a trip file whose form is the literal `.complete`.
    static let completeTripFileCallers: [String: Int] = [
        "Packages/Iter/Sources/IterFeatures/Library/SendFile.swift": 1,
    ]

    /// Every call of those three that passes on a form it was given rather than writing `.shared` or `.complete` itself.
    static let formsPassedOn: [String: Int] = [
        "Packages/Iter/Sources/IterFeatures/Library/LibraryModel.swift": 1,
        "Packages/Iter/Sources/IterStore/Repositories/LibraryStore+Documents.swift": 1,
    ]

    /// Every place the form's type is named: its declaration and the three functions' parameters.
    static let formTypeNamed: [String: Int] = [
        "Packages/Iter/Sources/IterFeatures/Library/LibraryModel.swift": 1,
        "Packages/Iter/Sources/IterStore/Documents/ITERFileV2.swift": 2,
        "Packages/Iter/Sources/IterStore/Repositories/LibraryStore+Documents.swift": 1,
    ]

    /// The text of every Swift file under the package's sources and both apps', by path from the repository, comment lines left out.
    static func codeFiles() throws -> [(path: String, text: String)] {
        var roots = [try #require(V6ExportGateRoots.packageSources)]
        for folder in appFolders {
            let url = V6ExportGateRoots.repository.appending(path: folder, directoryHint: .isDirectory)
            try #require(FileManager.default.isReadableFile(atPath: url.path), "\(folder) cannot be found: the scan would not see it")
            roots.append(url)
        }
        var out: [(path: String, text: String)] = []
        for root in roots {
            let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let url as URL in walker where url.pathExtension == "swift" {
                let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
                let code = lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
                out.append((url.path.replacingOccurrences(of: V6ExportGateRoots.repository.path + "/", with: ""), code))
            }
        }
        return out
    }

    static func occurrences(of pattern: String, in text: String) -> Int { text.components(separatedBy: pattern).count - 1 }

    /// The `form:` argument of every call of `exportTrip(`, `exportV2(` and `ITERFileV2.trip(`, as written, across line breaks.
    static func formArguments(in text: String) throws -> [String] {
        let label = try Regex(#"(?:^|[^A-Za-z0-9_])form:\s*([^,)\s]+)"#)
        var out: [String] = []
        for name in ["exportTrip(", "exportV2(", "ITERFileV2.trip("] {
            var from = text.startIndex
            while let call = text.range(of: name, range: from..<text.endIndex) {
                from = call.upperBound
                if text[..<call.lowerBound].hasSuffix("func ") { continue }
                var depth = 1, end = call.upperBound
                while end < text.endIndex, depth > 0 {
                    if text[end] == "(" { depth += 1 } else if text[end] == ")" { depth -= 1 }
                    end = text.index(after: end)
                }
                if let match = String(text[call.upperBound..<end]).firstMatch(of: label), let value = match.output[1].substring {
                    out.append(String(value))
                }
            }
        }
        return out
    }

    @Test func everyCompleteFileIsMadeWhereItIsAllowed() throws {
        let files = try Self.codeFiles()
        #expect(files.count > 300, "the scan found too few sources to mean anything")
        for (call, allowed) in Self.completeFileMakers {
            var found: [String: Int] = [:]
            for file in files {
                let count = Self.occurrences(of: call, in: file.text) - Self.occurrences(of: "func " + call, in: file.text)
                if count > 0 { found[file.path] = count }
            }
            #expect(found == allowed, "\(call) is called somewhere new: \(found)")
        }
    }

    @Test func everyTripFileSaysItsFormWhereItIsAllowed() throws {
        var complete: [String: Int] = [:], passedOn: [String: Int] = [:], named: [String: Int] = [:], spelledOut: [String] = []
        let typeName = try Regex(#"\bTripForm\b"#)
        for file in try Self.codeFiles() {
            for form in try Self.formArguments(in: file.text) where form != ".shared" {
                if form == ".complete" { complete[file.path, default: 0] += 1 } else { passedOn[file.path, default: 0] += 1 }
            }
            let mentions = file.text.matches(of: typeName).count
            if mentions > 0 { named[file.path] = mentions }
            if file.text.contains("TripForm.complete") { spelledOut.append(file.path) }
        }
        #expect(complete == Self.completeTripFileCallers, "a complete trip file is made somewhere new: \(complete)")
        #expect(passedOn == Self.formsPassedOn, "a form is passed on somewhere new, or written other than .shared or .complete: \(passedOn)")
        #expect(named == Self.formTypeNamed, "the form's type is named somewhere new: \(named)")
        #expect(spelledOut.isEmpty, "the complete form written out in full: \(spelledOut)")
    }
}
