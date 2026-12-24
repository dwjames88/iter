import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// For looking at, as the lead's ruling of 11:15Z, 24 Dec asks: the Day pane with a zone under a time ("8:47 PM" over "MST"), at 375 and 402 pt, drawn the way the trip
// screen draws it (no Button around it) and the way Summary's day card draws it (a plain Button around it). The pictures go to build/tc8 for opening. On the phone the
// zone is under the time at 375 and 402 pt (asserted there); on the Mac, whose type is smaller, it is at 250 and 300 pt, so those two widths are drawn as well. Every
// picture is asserted to keep the gap under the first row and the second row's columns under the first row's.

@MainActor @Suite("Placement: the Day pane with a zone under a time, drawn", .serialized) struct PlacementDayPaneLookTests {
    private let us = TimelineLines.us
    private let pacific = TimeZone(identifier: "America/Los_Angeles")!

    private func pane(opens: Bool) async throws -> DayPane {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        let costs = try #require(f.models.costsModel(for: id))
        let schedule = try #require(build.dayFacts.first { $0.dayIndex == 0 })
        return DayPane(schedule, costs.days[0], deviceZone: pacific, today: f.models.library.today, onSelectDay: opens ? {} : nil)
    }

    @Test func drawBothFormsAt375And402() async throws {
        var repo = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { repo = repo.deletingLastPathComponent() }
        let folder = repo.appending(path: "build/tc8", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var wrapped: [String] = []
        for (form, opens) in [("trip", false), ("summary", true)] {
            for width in [250, 300, 375, 402] {
                let drawn = try await pane(opens: opens).environment(\.locale, us).padding(.horizontal, 16)
                let probe = try await CostsSnapshot.frames(drawn, width: CGFloat(width))
                let leave = try #require(probe.frame("pair.Leave.value")), driving = try #require(probe.frame("pair.Driving.value"))
                let stops = try #require(probe.frame("pair.Stops.label"))
                // The Mac's type is smaller than the phone's: the zone drops under the time at 250 and 300 pt there, at 375 and 402 pt on the phone.
                let underTheTime = leave.height > driving.height * 1.4
                if underTheTime { wrapped.append("\(form) \(width)") }
                #if os(iOS)
                if width >= 375 { #expect(underTheTime, "\(form) at \(width) pt: the zone is not under the time (Leave \(leave.height) high, Driving \(driving.height))") }
                #endif
                #expect(stops.minY - leave.maxY >= 7.5, "\(form) at \(width) pt: the second row starts \(stops.minY - leave.maxY) pt under the first row's value")
                let arrive = probe.names(withPrefix: "pair.Arrive").first { $0.hasSuffix(".label") }
                let columns = (["pair.Leave.label"] + [arrive].compactMap { $0 } + ["pair.Driving.label", "pair.Distance.label"]).compactMap { probe.frame($0)?.minX }
                let below = ["Stops", "Fuel", "Lodging", "Day total"].compactMap { probe.frame("pair.\($0).label")?.minX }
                #expect(columns.count == 4 && below.count == 4 && zip(columns, below).allSatisfy { abs($0 - $1) < 0.5 }, "\(form) at \(width) pt: the two rows' columns do not line up: \(columns) over \(below)")
                let height: CGFloat = 260
                let image = try await Snapshot.image(drawn.frame(width: CGFloat(width)).fixedSize(horizontal: false, vertical: true).frame(width: CGFloat(width), height: height, alignment: .topLeading), appearance: .light, size: CGSize(width: CGFloat(width), height: height))
                try Snapshot.write(image, to: folder.appending(path: "daypane-zone-\(form)-\(width)\(Snapshot.suffix).png"))
            }
        }
        #expect(!wrapped.isEmpty, "no width wrapped the zone under a time: the pictures show nothing of it")
    }

    /// At the phone's largest text before the pairs stack (xxxLarge): in neither form is a label cut ("Day to…"), and both are drawn at 375 and 402 pt for looking at
    /// (build/tc8/daypane-zone-<form>-<width>-xxxlarge), where a word broken inside ("8:47 P" over "M MST") would show.
    @Test func atXXXLargeNoLabelIsCutInEitherForm() async throws {
        var repo = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { repo = repo.deletingLastPathComponent() }
        let folder = repo.appending(path: "build/tc8", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (form, opens) in [("trip", false), ("summary", true)] {
            for width in [375, 402] {
                let narrow = try await CostsSnapshot.frames(try await pane(opens: opens).environment(\.locale, us).padding(.horizontal, 16).dynamicTypeSize(.xxxLarge), width: CGFloat(width))
                let roomy = try await CostsSnapshot.frames(try await pane(opens: opens).environment(\.locale, us).padding(.horizontal, 16).dynamicTypeSize(.xxxLarge), width: 1_500)
                for name in narrow.names(withPrefix: "pair.").filter({ $0.hasSuffix(".label") }) {
                    guard let n = narrow.frame(name), let r = roomy.frame(name) else { continue }
                    #expect(n.width >= r.width - 0.5, "\(form) at \(width) pt and xxxLarge: \(name) is \(n.width) wide where it needs \(r.width): it is cut")
                }
                let height: CGFloat = 400
                let drawn = try await pane(opens: opens).environment(\.locale, us).padding(.horizontal, 16).dynamicTypeSize(.xxxLarge)
                let image = try await Snapshot.image(drawn.frame(width: CGFloat(width)).fixedSize(horizontal: false, vertical: true).frame(width: CGFloat(width), height: height, alignment: .topLeading), appearance: .light, size: CGSize(width: CGFloat(width), height: height))
                try Snapshot.write(image, to: folder.appending(path: "daypane-zone-\(form)-\(width)-xxxlarge\(Snapshot.suffix).png"))
            }
        }
    }
}
