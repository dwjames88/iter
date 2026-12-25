import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// For looking at, as the lead's ruling of 11:15Z, 24 Dec asks: the Day pane with a zone under a time ("8:47 PM" over "MST"), at 375 and 402 pt, drawn the way the trip
// screen draws it (no Button around it) and the way Summary's day card draws it (a plain Button around it). The pictures go to build/tc8 for opening. On the phone the
// zone is under the time at 375 and 402 pt (asserted there); on the Mac, whose type is smaller, it is at 250 and 300 pt, so those two widths are drawn as well.
// What every picture is asserted to keep (the lead's ruling of 25 Dec, 01:22Z: the pairs rule takes fewer columns where four would break a word, so the count is not fixed
// at four everywhere): all eight labels are found; they sit on ONE grid (N share the first label's row, N is at least 2, and label i has the leading edge of label i mod N,
// each row level); at 375 and 402 pt N is 4 (PlacementPairsWholeTests pins the same for the Montana Day pane); and every row is a gap (7.5 pt) clear of the row under it.
// The count at 250 and 300 pt is not pinned here: it depends on this sample's strings, and the one grid is the claim there.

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

    /// The eight pairs, in order, as the Day pane draws them: the ids their probes carry ("Arrive" is whatever label starts with it).
    private static let ids = ["Leave", "Arrive", "Driving", "Distance", "Stops", "Fuel", "Lodging", "Day total"]

    /// All eight labels sit on one grid whatever the column count; at 375 and 402 pt it is four columns; every row is clear of the row under it.
    private func checkOneGrid(_ probe: LayoutProbe, form: String, width: Int) throws {
        let tag = "\(form) at \(width) pt"
        var labels: [CGRect] = [], bottoms: [CGFloat] = []
        for id in Self.ids {
            let key = id == "Arrive" ? try #require(probe.names(withPrefix: "pair.Arrive").first { $0.hasSuffix(".label") }, "\(tag): no Arrive label") : "pair.\(id).label"
            let name = String(key.dropFirst("pair.".count).dropLast(".label".count))
            guard let label = probe.frame(key), let value = probe.frame("pair.\(name).value") else {
                Issue.record("\(tag): the pair \"\(id)\" reports no label and value frame")
                return
            }
            labels.append(label)
            // The cell's bottom: its value, or its caption line where it has one.
            bottoms.append(max(value.maxY, probe.frame("pairCaption.\(name)")?.maxY ?? 0))
        }
        #expect(labels.count == Self.ids.count, "\(tag): found \(labels.count) of \(Self.ids.count) labels")
        let n = labels.prefix { abs($0.minY - labels[0].minY) < 0.5 }.count
        #expect(n >= 2, "\(tag): the labels are in \(n) column(s), the pairs are stacked")
        guard n >= 2 else { return }
        if width >= 375 { #expect(n == 4, "\(tag): \(n) columns where the Day pane keeps 4 (PlacementPairsWholeTests)") }
        for i in 0..<labels.count {
            #expect(abs(labels[i].minX - labels[i % n].minX) < 0.5, "\(tag): the labels do not sit on one grid of \(n) columns: \(labels.map { $0.minX.rounded() }) (\(Self.ids[i]) is not under \(Self.ids[i % n]))")
            #expect(abs(labels[i].minY - labels[i - i % n].minY) < 0.5, "\(tag): \(Self.ids[i]) is not level with its row: \(labels.map { $0.minY.rounded() })")
        }
        // Every row clears the one under it by the kit's gap, not only the first (a row's height is its tallest cell, caption included).
        for start in stride(from: 0, to: labels.count - n, by: n) {
            let rowBottom = bottoms[start..<min(start + n, bottoms.count)].max() ?? 0
            let nextTop = labels[(start + n)..<min(start + 2 * n, labels.count)].map(\.minY).min() ?? 0
            #expect(nextTop - rowBottom >= 7.5, "\(tag): the row of \(Self.ids[start]) is \(nextTop - rowBottom) pt above the next row (7.5 pt at least)")
        }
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
                // The Mac's type is smaller than the phone's: the zone drops under the time at 250 and 300 pt there, at 375 and 402 pt on the phone.
                let underTheTime = leave.height > driving.height * 1.4
                if underTheTime { wrapped.append("\(form) \(width)") }
                #if os(iOS)
                if width >= 375 { #expect(underTheTime, "\(form) at \(width) pt: the zone is not under the time (Leave \(leave.height) high, Driving \(driving.height))") }
                #endif
                try checkOneGrid(probe, form: form, width: width)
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
