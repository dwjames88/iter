import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// PlaceRowView and TripRowView (DESIGN 4.3): the phone rows of Home and Results, and the Mac sidebar's. The rows of SAMPLE-DATA, with
/// two long names and a 16 h 32 min drive so every rule is exercised: the figure line whole, the detail dropped under a two-line name,
/// the distance dropped on a 375 pt phone.
@MainActor
@Suite(.serialized) struct RowSnapshotTests {
    private typealias S = Sample
    private static let us = Locale(identifier: "en_US")

    // MARK: Sample rows

    /// A routed drive: a router answered with traffic typical or live, and did not call its route an estimate.
    private static func routed(_ minutes: Double, _ miles: Double) -> PlaceRowView.Figure {
        .init(seconds: minutes * 60, meters: miles * 1609.344, isRouted: true)
    }

    /// A guess: straight-line before the router answers (or flagged `isEstimate`, as every drive in sample mode is).
    private static func estimate(_ minutes: Double) -> PlaceRowView.Figure { .init(seconds: minutes * 60, meters: nil, isRouted: false) }

    private static func home(_ name: String, _ figure: PlaceRowView.Figure?, _ locality: String, symbol: CategorySymbol, chip: PlaceRowView.Chip,
                             selected: Bool = false) -> PlaceRowView {
        PlaceRowView(name: name, figure: figure, detail: .init(locality), symbol: symbol, chip: chip,
                     style: .phone, isSelected: selected)
    }

    private static func result(_ name: String, kind: String, sources: Int, figure: PlaceRowView.Figure?, symbol: CategorySymbol, chip: PlaceRowView.Chip,
                               saved: Bool = false, low: Bool = false) -> PlaceRowView {
        PlaceRowView(name: name, figure: figure,
                     detail: .init(RowText.resultDetail(kind: kind, sourceCount: sources, locale: us), isSaved: saved, isLowConfidence: low),
                     symbol: symbol, chip: chip, style: .phone)
    }

    static let savedRows: [PlaceRowView] = [
        home("Mesa Arch", routed(38, 28), "Canyonlands National Park, UT", symbol: .custom("iter.butte"), chip: S.mesaChip),
        home("Delicate Arch", routed(22, 16), "Arches National Park, UT", symbol: .custom("iter.butte"), chip: S.delicateChip),
        home("Goblin Valley", routed(112, 81), "Goblin Valley State Park, UT", symbol: .custom("iter.butte"), chip: S.goblinChip),
        home("Tunnel View", routed(992, 719), "Yosemite National Park, CA", symbol: .system("mountain.2"), chip: S.tunnelChip, selected: true),
    ]

    static let resultRows: [PlaceRowView] = [
        result("Mesa Arch", kind: "Arch", sources: 1, figure: routed(38, 28), symbol: .custom("iter.arch"), chip: S.mesaChip, saved: true),
        result("Dead Horse Point", kind: "Viewpoint", sources: 1, figure: estimate(22), symbol: .system("binoculars"),
               chip: S.chip(.goldenMorning, S.at(8, 7, 23), 55, band: .fair, confidence: .high, caption: S.tomorrow)),
        result("Dead Horse Point State Park Overlook", kind: "Viewpoint", sources: 2, figure: routed(22, 16), symbol: .system("binoculars"),
               chip: S.chip(.goldenMorning, S.at(8, 7, 23), 55, band: .fair, confidence: .high, caption: S.tomorrow)),
        result("Goblin Valley", kind: "Landscape", sources: 2, figure: routed(112, 81), symbol: .system("mountain.2"),
               chip: S.chip(.goldenEvening, S.at(8, 16, 20), 100, state: .lowConfidence, band: .epic, confidence: .low, caption: S.tomorrow), low: true),
    ]

    private static let today = S.today
    private static func trip(_ name: String, _ detail: String, start: LocalDay) -> TripRowView {
        TripRowView(name: name, detail: detail, trailing: RowText.tripStart(start, today: today, locale: us), style: .phone)
    }

    /// A separator that starts under the text, as the list draws it (the circle and its gap: 48 pt in at the default size, and where a place row's
    /// text starts at every other: `PlaceRowView.textInset`).
    private struct Separator: View {
        var circleRows = false
        @Environment(\.dynamicTypeSize) private var typeSize
        @ScaledMetric(relativeTo: .headline) private var circle: CGFloat = 36
        var body: some View { Divider().padding(.leading, circleRows ? circle + 12 : PlaceRowView.textInset(style: .phone, typeSize: typeSize, circle: circle)) }
    }

    private struct PhoneRows: View {
        var width: CGFloat

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("Saved Places").font(IterFont.headline).padding(.bottom, 4)
                ForEach(Array(RowSnapshotTests.savedRows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Separator() }
                    row
                }
                Text("Results").font(IterFont.headline).padding(.vertical, 8)
                ForEach(Array(RowSnapshotTests.resultRows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Separator() }
                    row
                }
                Text("Trips").font(IterFont.headline).padding(.vertical, 8)
                RowSnapshotTests.trip("Canyon Country", "Dec 8 – 11 · 9 stops", start: LocalDay(year: 2026, month: 12, day: 8))
                Separator(circleRows: true)
                RowSnapshotTests.trip("Eastern Sierra Autumn", "Jan 22 – 24, 2027 · 6 stops", start: LocalDay(year: 2027, month: 1, day: 22))
            }
            .frame(width: width, alignment: .leading)
        }
    }

    private struct SidebarRows: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("Trips").font(IterFont.footnote.weight(.semibold)).foregroundStyle(IterText.secondary).padding(.bottom, 4)
                TripRowView(name: "Canyon Country", detail: "Dec 8 – 11 · starts tomorrow", style: .sidebarNext)
                TripRowView(name: "Eastern Sierra Autumn", trailing: "Jan 22, 2027", style: .sidebar)
                Text("Results").font(IterFont.footnote.weight(.semibold)).foregroundStyle(IterText.secondary).padding(.vertical, 6)
                PlaceRowView(name: "Mesa Arch", figure: RowSnapshotTests.routed(38, 28), detail: .init("Arch · 1 source", isSaved: true),
                             symbol: .system("mountain.2"), chip: S.mesaChip, style: .sidebar)
                PlaceRowView(name: "Dead Horse Point", figure: RowSnapshotTests.routed(22, 16), detail: .init("Viewpoint · 1 source"),
                             symbol: .system("binoculars"), chip: S.chip(.goldenMorning, S.at(8, 7, 23), 55, caption: S.tomorrow), style: .sidebar)
                PlaceRowView(name: "Dead Horse Point State Park Overlook", figure: RowSnapshotTests.routed(22, 16), detail: .init("Viewpoint · 2 sources"),
                             symbol: .system("binoculars"), chip: S.chip(.goldenMorning, S.at(8, 7, 23), 55, caption: S.tomorrow), style: .sidebar)
            }
            .frame(width: 290, alignment: .leading)
        }
    }

    /// The states a row's figure line and a chip's caption can be in (DESIGN 4.1, 4.3, 6.1): a routed drive, an estimated drive, no drive; a
    /// caption with the zone's abbreviation, with an estimated zone tomorrow and today.
    private struct RowStates: View {
        private func chip(_ caption: ChipCaption?, zone: TimeZone = S.denver, day: Int = 8) -> PlaceRowView.Chip {
            S.chip(.goldenMorning, S.at(day, 7, 24), 58, zone: zone, band: .good, confidence: .high, caption: caption)
        }

        private func row(_ name: String, figure: PlaceRowView.Figure?, detail: String, chip: PlaceRowView.Chip) -> some View {
            VStack(spacing: 0) {
                PlaceRowView(name: name, figure: figure, detail: .init(detail), symbol: .custom("iter.butte"), chip: chip, style: .phone)
                RowSnapshotTests.Separator()
            }
        }

        var body: some View {
            let tomorrow = S.at(8, 7, 24)
            VStack(alignment: .leading, spacing: 0) {
                Text("The drive").font(IterFont.headline).padding(.bottom, 4)
                row("A routed drive", figure: RowSnapshotTests.routed(38, 28), detail: "Typical or live traffic", chip: chip(S.tomorrow))
                row("An estimated drive", figure: RowSnapshotTests.estimate(38), detail: "Straight line, failed, or sample", chip: chip(S.tomorrow))
                row("No drive", figure: nil, detail: "No location: the line is absent", chip: chip(S.tomorrow))
                Text("The chip's caption").font(IterFont.headline).padding(.vertical, 8)
                row("Zone abbreviation", figure: RowSnapshotTests.routed(38, 28), detail: "Offsets differ from the device's",
                    chip: chip(ChipCaption(dayWord: "tomorrow", zoneAbbreviation: "PST")))
                row("Zone guessed", figure: RowSnapshotTests.estimate(38), detail: "Tomorrow: the offset after the day",
                    chip: chip(ChipCaption.make(dayWord: "tomorrow", zoneAbbreviation: nil, zoneIsEstimate: true, zone: S.guessedZone, start: tomorrow), zone: S.guessedZone))
                row("Zone guessed", figure: RowSnapshotTests.estimate(38), detail: "Today: the offset alone",
                    chip: chip(ChipCaption.make(dayWord: nil, zoneAbbreviation: nil, zoneIsEstimate: true, zone: S.guessedZone, start: tomorrow), zone: S.guessedZone))
            }
            .frame(width: 370, alignment: .leading)
        }
    }

    /// A divider starts at the row's text edge at every size: after the circle and its 12 pt gap (48), still 48 while the circle stops growing
    /// from `accessibility1`, and at the row's edge once the circle is gone from `accessibility3` (R14, L9).
    @Test func aDividerStartsAtTheTextEdge() {
        #expect(PlaceRowView.textInset(style: .phone, typeSize: .large, circle: 36) == 48)
        #expect(PlaceRowView.textInset(style: .phone, typeSize: .xxxLarge, circle: 42) == 54)
        #expect(PlaceRowView.textInset(style: .phone, typeSize: .accessibility1, circle: 60) == 48)
        #expect(PlaceRowView.textInset(style: .phone, typeSize: .accessibility3, circle: 80) == 0)
        #expect(PlaceRowView.textInset(style: .sidebar, typeSize: .large, circle: 36) == 0)
    }

    // MARK: Snapshots

    /// iPhone 17 Pro: 402 pt wide, rows 370 pt.
    @Test func phoneRows() async throws {
        try await ComponentSnapshot.assertMatches(PhoneRows(width: 370), name: "rows-phone", size: CGSize(width: 402, height: 960), axHeightScale: 3.6)
    }

    /// The narrowest phone iOS 26 runs on: 375 pt wide, rows 343 pt. Nothing the rule keeps whole is cut off.
    @Test func narrowPhoneRows() async throws {
        try await ComponentSnapshot.assertMatches(PhoneRows(width: 343), name: "rows-phone-375", size: CGSize(width: 375, height: 960), axHeightScale: 3.8)
    }

    @Test func rowStates() async throws {
        try await ComponentSnapshot.assertMatches(RowStates(), name: "rows-states", size: CGSize(width: 402, height: 700), axHeightScale: 3.6)
    }

    @Test func sidebarRows() async throws {
        try await ComponentSnapshot.assertMatches(SidebarRows(), name: "rows-sidebar", size: CGSize(width: 322, height: 520), axHeightScale: 1.2)
    }

    /// The five custom symbols beside SF Symbols of the same kind, at three sizes: the grid, the weight and the optical size must match.
    private struct Symbols: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                ForEach([Font.title, Font.body, Font.footnote], id: \.self.hashValue) { font in
                    HStack(spacing: 22) {
                        ForEach(["iter.arch", "iter.butte", "iter.canyon", "iter.cave", "iter.bridge"], id: \.self) { CategorySymbolImage(.custom($0)) }
                        Divider().frame(height: 24)
                        ForEach(["binoculars", "mountain.2", "water.waves", "drop", "building.columns"], id: \.self) { CategorySymbolImage(.system($0)) }
                    }
                    .font(font)
                    .foregroundStyle(IterTone.ink)
                }
            }
            .frame(width: RowSnapshotTests.symbolsWidth, alignment: .leading)
        }
    }

    /// The widest row (the ten symbols at `title`, 22 pt apart) measures about 540 pt on iOS, where the Mac's smaller symbols fit 400.
    private static var symbolsWidth: CGFloat {
        #if os(iOS)
        560
        #else
        400
        #endif
    }

    @Test func customSymbols() async throws {
        try await ComponentSnapshot.assertMatches(Symbols(), name: "category-symbols", size: CGSize(width: Self.symbolsWidth + 32, height: 190))
    }

    // MARK: Measured

    /// The rows at 402 and 375 pt against DESIGN 4.3: the text column, the three-line rule, the chip centred, the figure whole.
    @Test(arguments: [(402.0, 193.0), (375.0, 166.0)]) func phoneRowsMeasured(_ phone: CGFloat, _ column: CGFloat) async throws {
        let rows = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array((Self.savedRows + Self.resultRows).enumerated()), id: \.offset) { i, row in
                row.environment(\.iterProbePrefix, "r\(i).")
            }
        }
        let width = phone - 32
        let probe = try await Measure.frames(rows, width: width, height: 1000)
        for (i, row) in (Self.savedRows + Self.resultRows).enumerated() {
            let p = "r\(i)."
            let r = probe.rect(p + "row"), text = probe.rect(p + "text"), chip = probe.rect(p + "chip"), circle = probe.rect(p + "circle")
            let figure = probe.rect(p + "figure"), name = probe.rect(p + "name")
            #if os(iOS)
            // The text column is the row's width less 48, 10 and the 119 pt chip.
            #expect(abs(text.width - column) < 0.6, "\(row.name): text column \(text.width), designer \(column)")
            #expect(abs(circle.width - 36) < 0.1 && abs(text.minX - 48) < 0.1, "\(row.name): circle \(circle.width), text starts \(text.minX)")
            #expect(abs(chip.width - 119) < 1.5, "\(row.name): chip column \(chip.width)")
            #endif
            // The chip and its day word are centred on the row's height.
            #expect(abs(chip.midY - r.midY) < 1.0, "\(row.name): chip centre \(chip.midY), row centre \(r.midY)")
            // Three lines at most; the figure is one whole line.
            let two = name.height > 30
            #expect(figure.height < 24 && figure.maxX <= text.maxX + 0.5, "\(row.name): figure \(figure)")
            if two {
                #expect(probe.frames[p + "detail"].map { $0.minY > text.maxY } ?? true, "\(row.name): the detail is dropped under a two-line name")
                #expect(r.height >= 64 - 0.5)
            } else if probe.frames[p + "detail"] != nil {
                #expect(r.height >= 76 - 0.5, "\(row.name): \(r.height) high with three lines")
                #expect(probe.rect(p + "detail").maxY <= text.maxY + 0.5)
            }
            if !two { #expect(probe.frames[p + "detail"].map { $0.minY < text.maxY } ?? true, "\(row.name): the detail is shown under a one-line name") }
        }
        #if os(iOS)
        // 16 h 32 min drive · 719 mi is 175 pt: only that row loses its distance, and only on the 375 pt phone.
        let tunnel = probe.rect("r3.figure")
        if phone >= 402 { #expect(tunnel.width > 170 && tunnel.width <= column, "Tunnel View keeps its distance at 402: \(tunnel.width)") }
        else { #expect(tunnel.width < 125, "Tunnel View shows the drive alone at 375: \(tunnel.width)") }
        // 38 min drive · 28 mi is 136 pt and fits both.
        #expect(abs(probe.rect("r0.figure").width - 136) < 3, "38 min drive · 28 mi is \(probe.rect("r0.figure").width), designer 136")
        #endif
        print("ROWS", phone, "text", probe.rect("r0.text").width, "row heights", (0..<8).map { Int(probe.rect("r\($0).row").height.rounded()) },
              "figure widths", [0, 2, 3].map { Int(probe.rect("r\($0).figure").width.rounded()) })
    }

    @Test func tripRowsMeasured() async throws {
        let row = Self.trip("Eastern Sierra Autumn", "Jan 22 – 24, 2027 · 6 stops", start: LocalDay(year: 2027, month: 1, day: 22))
        let probe = try await Measure.frames(row, width: 343, height: 200)
        #expect(probe.rect("row").height >= 60)
        // The trailing word is on the name's line, ends at the row's trailing edge.
        #expect(abs(probe.rect("trailing").midY - probe.rect("name").midY) < 2 && abs(probe.rect("trailing").maxX - 343) < 0.5)
    }

    /// The figure line by DESIGN 6.1: a routed drive reads "38 min drive · 28 mi"; anything else is a guess and says so, "about 38 min drive",
    /// with no distance. Never "0 min". Mapped one to one from `DriveTime`: `basis.isRouted`, `isEstimate`, `seconds`, `meters`.
    @Test func theFigureFollowsTheDrivesState() {
        let us = Self.us
        let routed = Self.routed(38, 28)
        #expect(routed.full(locale: us).map(plainSpaces) == "38 min drive · 28 mi" && plainSpaces(routed.drive(locale: us)) == "38 min drive")
        // A router answered but called its own route an estimate (every drive in sample mode).
        let sample = PlaceRowView.Figure(seconds: 38 * 60, meters: 45_000, isRouted: true, isEstimate: true)
        #expect(sample.full(locale: us) == nil && plainSpaces(sample.drive(locale: us)) == "about 38 min drive")
        // Straight line, before the router answers or after it failed: no distance, even when a metre figure is at hand.
        let guess = PlaceRowView.Figure(seconds: 38 * 60, meters: 45_000, isRouted: false)
        #expect(guess.full(locale: us) == nil && plainSpaces(guess.drive(locale: us)) == "about 38 min drive")
        // Never "0 min".
        #expect(plainSpaces(PlaceRowView.Figure(seconds: 12, meters: 200, isRouted: true).drive(locale: us)) == "1 min drive")
        #expect(plainSpaces(PlaceRowView.Figure(seconds: 0, meters: nil, isRouted: false).drive(locale: us)) == "about 1 min drive")
        // The distance follows the region: kilometres in Germany.
        #expect(routed.full(locale: Locale(identifier: "de_DE"))?.replacingOccurrences(of: "\u{00A0}", with: " ").contains("45 km") == true)
        #expect(routed.isRoadRoute && !sample.isRoadRoute && !guess.isRoadRoute)
    }

    /// The caption under a chip: the day word, then the zone's abbreviation when the offsets differ; an estimated zone always names its
    /// offset, alone when the day is today; VoiceOver adds that the zone is not confirmed (DESIGN 4.1).
    @Test func theCaptionFollowsTheZone() {
        let at = S.at(8, 7, 24)
        #expect(ChipCaption(dayWord: "tomorrow").text == "tomorrow")
        #expect(ChipCaption(dayWord: "tomorrow", zoneAbbreviation: "PST").text == "tomorrow · PST")
        #expect(ChipCaption(dayWord: nil, zoneAbbreviation: nil).text == nil)
        #expect(ChipCaption.make(dayWord: "tomorrow", zoneAbbreviation: nil, zoneIsEstimate: true, zone: S.guessedZone, start: at).text == "tomorrow · GMT\u{2212}7")
        #expect(ChipCaption.make(dayWord: nil, zoneAbbreviation: nil, zoneIsEstimate: true, zone: S.guessedZone, start: at).text == "GMT\u{2212}7")
        // The abbreviation of the offsets-differ rule is not shown beside an estimate: the offset is the whole statement.
        #expect(ChipCaption.make(dayWord: "tomorrow", zoneAbbreviation: "PST", zoneIsEstimate: true, zone: S.guessedZone, start: at).text == "tomorrow · GMT\u{2212}7")
        #expect(TimeText.gmtOffset(TimeZone(identifier: "Asia/Kolkata")!, at: at) == "GMT+5:30" && TimeText.gmtOffset(TimeZone(identifier: "UTC")!, at: at) == "GMT")
        #expect(TimeText.gmtOffsetSpoken(S.guessedZone, at: at, locale: Self.us) == "GMT minus 7")
        // The chip is drawn as normal; VoiceOver names the offset and says the zone is not confirmed.
        let chip = ScoreChip(kind: .goldenMorning, time: at, zone: S.guessedZone, score: 58, band: .good, confidence: .high, dayWord: "tomorrow", zoneIsEstimate: true)
        #expect(chip.accessibilityText(locale: Self.us).replacingOccurrences(of: "\u{202F}", with: " ")
                == "Sunrise, 7:24 AM tomorrow at GMT minus 7, local time zone not confirmed, score 58, Good, high confidence")
        #expect(!ScoreChip(kind: .goldenMorning, time: at, zone: S.denver, score: 58, dayWord: "tomorrow").accessibilityText(locale: Self.us).contains("not confirmed"))
    }

    @Test func theTerrainLineWords() {
        #expect(plainSpaces(RowText.terrainNote(minutes: 8, isMorning: true, locale: Self.us)) == "Ridge hides the first 8 min")
        #expect(plainSpaces(RowText.terrainNote(minutes: 10, isMorning: false, locale: Self.us)) == "Ridge hides the last 10 min")
    }

    @Test func aChipStatesItsFactsAsText() {
        #expect(Self.savedRows[0].chip?.factLine(locale: Self.us).replacingOccurrences(of: "\u{202F}", with: " ") == "Sunrise 7:24 AM tomorrow · 58 Good")
        #expect(S.tunnelChip.factLine(locale: Self.us).replacingOccurrences(of: "\u{202F}", with: " ") == "Golden hour 3:59 PM tomorrow · PST · 58 Good")
    }

    @Test func tripStartWordsCarryTheYearOnlyWhenItIsNotThisOne() {
        let today = LocalDay(year: 2026, month: 12, day: 7)
        #expect(RowText.tripStart(LocalDay(year: 2026, month: 12, day: 7), today: today, locale: Self.us) == "today")
        #expect(RowText.tripStart(LocalDay(year: 2026, month: 12, day: 8), today: today, locale: Self.us) == "tomorrow")
        #expect(RowText.tripStart(LocalDay(year: 2026, month: 12, day: 19), today: today, locale: Self.us) == "Dec 19")
        #expect(RowText.tripStart(LocalDay(year: 2027, month: 1, day: 22), today: today, locale: Self.us) == "Jan 22, 2027")
        // The Mac's sidebar: no year within 12 months of today, either way; today and tomorrow keep their words.
        func short(_ year: Int, _ month: Int, _ day: Int) -> String { RowText.tripStartShort(LocalDay(year: year, month: month, day: day), today: today, locale: Self.us) }
        #expect(short(2026, 12, 7) == "today" && short(2026, 12, 8) == "tomorrow" && short(2026, 12, 19) == "Dec 19")
        #expect(short(2027, 1, 22) == "Jan 22" && short(2027, 12, 6) == "Dec 6" && short(2027, 12, 7) == "Dec 7, 2027" && short(2028, 1, 22) == "Jan 22, 2028")
        #expect(short(2025, 12, 8) == "Dec 8" && short(2025, 12, 7) == "Dec 7, 2025")
        #expect(plainSpaces(RowText.driveFigure(seconds: 38 * 60 + 22, locale: Self.us)) == "38 min drive")
        #expect(plainSpaces(RowText.driveFigure(seconds: 25 * 60, isEstimate: true, locale: Self.us)) == "about 25 min drive")
        #expect(RowText.resultDetail(kind: "Arch", sourceCount: 1, locale: Self.us) == "Arch · 1 source")
        #expect(RowText.resultDetail(kind: "Viewpoint", sourceCount: 2, locale: Self.us) == "Viewpoint · 2 sources")
    }

    @Test func categorySymbolsFollowTheTable() {
        #expect(CategorySymbol.symbol(.arch) == .custom("iter.arch") && CategorySymbol.symbol(.viewpoint) == .system("binoculars"))
        #expect(CategorySymbol.symbol(.desert) == .custom("iter.butte") && CategorySymbol.symbol(.astro) == .system("star"))
        #expect(CategorySymbol.symbol(feature: nil, category: .coast) == .system("water.waves"))
        #expect(CategorySymbol.symbol(feature: .cave, category: .landscape) == .custom("iter.cave"))
        // None is a light-window symbol (DESIGN 2.1).
        let windowSymbols = ["sun.haze", "sunrise", "sunset", "moon.haze", "moon.stars"]
        for f in FeatureKind.allCases { #expect(!windowSymbols.contains { CategorySymbol.symbol(f).name.hasPrefix($0) }) }
    }

    @Test func rowMinimumHeightsFollowTheSpec() {
        #expect(PlaceRowView.minHeight(style: .phone, hasDetail: true) == 76 && PlaceRowView.minHeight(style: .phone, hasDetail: false) == 64)
        #expect(PlaceRowView.minHeight(style: .sidebar, hasDetail: true) == 64 && PlaceRowView.minHeight(style: .sidebar, hasDetail: false) == 48)
        #expect(TripRowView.minHeight(style: .phone) == 60 && TripRowView.minHeight(style: .sidebarNext) == 44 && TripRowView.minHeight(style: .sidebar) == 28)
    }
}
