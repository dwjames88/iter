import Foundation
import Testing
import IterModel
@testable import IterFeatures

/// What the voice core must never become: a store of Apple's places (W3's condition: no value of it can be encoded), a reader of the clock,
/// the network or a location, a URL or navigation hop (W10), a SwiftUI or App Intents client, a second place for words, or a way for a
/// stay's private booking fields to reach a sentence (the Iter lead, 06:28Z).
@Suite struct TripAIVoiceGuardTests {
    typealias F = TripAIVoiceFixture

    /// The package root, from this file's own path (`Tests/IterFeaturesTests/TripAI/Voice/`).
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    static let sources = packageRoot.appendingPathComponent("Sources/IterFeatures/TripAI/Voice")
    /// A source scan runs where the package's sources can be read (the Mac) and is skipped where they cannot (a simulator); with the root
    /// readable, a missing source folder fails, never passes by not looking.
    static let sourcesReadable = FileManager.default.isReadableFile(atPath: packageRoot.appendingPathComponent("Package.swift").path)

    /// Each file's code lines, comment lines left out.
    static func files() throws -> [(name: String, code: [String])] {
        try FileManager.default.contentsOfDirectory(atPath: sources.path).filter { $0.hasSuffix(".swift") }.sorted().map { name in
            let text = try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
            return (name, text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") })
        }
    }

    /// No value of the voice core can be written: each may hold a name that came from Apple Maps (DESIGN 1.7, W3).
    @Test func noVoiceValueCanBeEncodedOrDecoded() {
        let types: [Any.Type] = [
            VoiceContext.self, TripSummaryFacts.self, RelativeDay.self, TripPick.self, TripPick.Basis.self, VoiceEmpty.self,
            TripResolution.self, DayResolution.self, NextStopResolution.self, NightResolution.self, VoiceTime.self, NextMoveFacts.self,
            NextMoveFacts.LeaveWord.self, DayDriveFacts.self, RemainingDrive.self, TonightFacts.self, TonightFacts.Stay.self,
            TonightFacts.Night.self, TripTotalsFacts.self, AddStopCandidate.self, PlaceResolution.self, AddStopFacts.self,
            GasPriceFacts.self, VoiceOpenRequest.self, VoiceChoice.self, VoiceShortcut.self, VoiceShortcut.Intent.self,
            UnlockedStayDetails.self, StaySnippetFacts.self, VoiceDistance.self,
        ]
        for type in types {
            #expect(!(type is any Encodable.Type), "\(type) can be encoded")
            #expect(!(type is any Decodable.Type), "\(type) can be decoded")
        }
    }

    /// No spoken facts type has a field for any case of the one list of private stay fields, at any depth: a sentence is built only from
    /// these, so it cannot say one. Checked on a filled value of each, by the fields' names and their file keys; a case added to the list
    /// is checked with no edit here.
    @Test(arguments: PrivateStayField.allCases)
    func noSpokenFactsTypeHasAPrivateField(_ field: PrivateStayField) {
        let spoken = Self.spokenValues
        let names = [String(describing: field), field.rawValue].map { $0.lowercased() }
        for value in spoken {
            for label in Self.labels(of: value) {
                #expect(!names.contains { label.lowercased().contains($0) }, "\(type(of: value)) has \(label)")
            }
        }
    }

    /// The same by TYPE (REVIEW-11 F): no stored property of a spoken facts type, at any depth, is a URL, a private stay field's value or
    /// the stay's stored fields, whatever it is called ("bookingURL", "reference", "code"). Read from the type of each child, an optional's too.
    @Test func noSpokenFactsTypeHoldsAUrlOrAPrivateStayFieldWhateverItsName() {
        for value in Self.spokenValues {
            for held in Self.heldTypes(of: value) {
                #expect(!Self.privateTypeNames.contains { held.contains($0) }, "\(type(of: value)) holds a \(held)")
            }
        }
        // The guard sees what it is for: a URL, an optional URL, a private field case, the unlocked details, a stay's stored fields.
        struct Leaky { var reference: URL?; var code: PrivateStayField? }
        #expect(Self.heldTypes(of: Leaky(reference: nil, code: nil)).contains { held in Self.privateTypeNames.contains { held.contains($0) } })
        #expect(Self.heldTypes(of: Leaky(reference: nil, code: nil)).count == 2)
        for held in [String(describing: URL.self), String(describing: UnlockedStayDetails.self), String(describing: StopCostFields.self)] {
            #expect(Self.privateTypeNames.contains { held.contains($0) }, "\(held)")
        }
    }

    static let privateTypeNames = ["URL", "PrivateStayField", "UnlockedStayDetails", "StopCostFields"]

    /// The type of every stored property of `value`, nested values of ours included, as written ("Optional<URL>", "String").
    static func heldTypes(of value: Any, depth: Int = 0) -> [String] {
        guard depth < 8, !(value is Date || value is TimeZone || value is Locale || value is UUID || value is DayPaneFlag) else { return [] }
        return Mirror(reflecting: value).children.flatMap { child in
            [String(describing: type(of: child.value))] + heldTypes(of: child.value, depth: depth + 1)
        }
    }

    /// A filled value of every type a spoken function or a follow-up list is built from (N22: the candidates and trips of a list too).
    static var spokenValues: [Any] {
        [F.nextMoveAtOne(), F.sundayFacts(CostsPreviewData.montana()), F.tonightAtOne, F.montanaTotals, F.addWhitefish, F.gasAt3199,
         TonightFacts.Stay(name: "Lodge at Whitefish Lake", nights: 1, totalCents: 18_900), F.montanaTrip,
         AddStopCandidate(id: "a", name: "Whitefish", locality: "Montana", dayIndex: 1, detourMinutes: 14, figureLine: "14 minutes more, 6.2 miles more"),
         VoiceChoice(title: "Montana Loop", subtitle: "June 12 to 13")]
    }

    /// B5 made structural: no spoken value holds a distance as a bare number. Every figure of a distance sits in a `VoiceDistance`, which
    /// holds both units, so the words cannot speak one unit's figure in the other's name. (A day flag carries its own unit beside its
    /// figure and is worded by `DayPaneFlag.spoken`; it is not opened here.)
    @Test func noSpokenValueHoldsABareDistance() {
        for value in Self.spokenValues {
            for label in Self.labels(of: value) where label.lowercased().contains("tenths") || label.lowercased().contains("meters") {
                #expect(label == "tenthsOfMiles" || label == "tenthsOfKilometers", "\(type(of: value)) holds \(label)")
            }
        }
    }

    /// Every stored property name of `value`, nested values of ours included; Foundation's own values are not opened, and the depth is
    /// bounded, so a reference cycle inside one cannot loop.
    static func labels(of value: Any, depth: Int = 0) -> [String] {
        guard depth < 8, !(value is Date || value is TimeZone || value is Locale || value is UUID || value is DayPaneFlag) else { return [] }
        return Mirror(reflecting: value).children.flatMap { child in
            (child.label.map { [$0] } ?? []) + labels(of: child.value, depth: depth + 1)
        }
    }

    /// The rest of the core's limits, read from its sources: three files; no coding, no clock, no zone or locale of the device, no
    /// network, no file, no URL or navigation type, no SwiftUI or App Intents; words (a string literal) only in `VoiceText.swift`; and no
    /// function of `VoiceText` takes the unlocked snippet's details or a stored stay field.
    @Test(.enabled(if: TripAIVoiceGuardTests.sourcesReadable)) func theSourcesKeepTheCoresLimits() throws {
        let files = try Self.files()
        #expect(files.map(\.name) == ["VoiceFacts.swift", "VoiceResolver.swift", "VoiceText.swift"])
        let forbidden = ["Codable", "Encodable", "Decodable", "NSCoding", "Date()", "Date.init(", "Date.now", "= .now", "TimeZone.current",
                         "Locale.current", "Calendar.current", "?? .current", "(.current)", "autoupdatingCurrent", "URLSession", "URL(",
                         "AppNavigator", "FileManager", "UserDefaults", "CLLocation", "import SwiftUI", "import AppIntents", "import MapKit"]
        for file in files {
            for line in file.code {
                for word in forbidden {
                    #expect(!line.contains(word), "\(file.name): \(line)")
                }
                if file.name != "VoiceText.swift" {
                    #expect(!line.contains("\""), "\(file.name) holds words: \(line)")
                } else {
                    for word in ["UnlockedStayDetails", "StaySnippetFacts", "PrivateStayField", "stayURL", "stayConfirmation", "stayNotes"] {
                        #expect(!line.contains(word), "VoiceText.swift reaches a private stay field: \(line)")
                    }
                }
            }
        }
    }
}
