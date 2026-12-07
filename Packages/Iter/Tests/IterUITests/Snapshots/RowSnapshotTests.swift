import SwiftUI
import Testing

@testable import IterUI

/// PlaceRowView and TripRowView (DESIGN 4.3): the phone rows of Home and Results, and the Mac sidebar's.
@MainActor
@Suite(.serialized) struct RowSnapshotTests {
    /// The rows of Home and Results with the content of SAMPLE-DATA: long enough that the second line has to wrap on a phone.
    private struct PhoneRows: View {
        /// The width of the rows: the phone's less 16 pt of margin each side.
        var width: CGFloat

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("Saved Places").font(IterFont.headline).padding(.bottom, 4)
                PlaceRowView(name: "Mesa Arch", subtitle: "38 min drive · Canyonlands National Park, UT", symbol: .custom("iter.butte"), chip: Sample.mesaChip,
                             factLine: "Sunrise 7:24\u{202F}AM tomorrow · 58 Good", style: .phone)
                Divider()
                PlaceRowView(name: "Delicate Arch", subtitle: "22 min drive · Arches National Park, UT", symbol: .custom("iter.butte"), chip: Sample.delicateChip,
                             factLine: "Sunset 4:14\u{202F}PM tomorrow · 31 Poor", style: .phone)
                Divider()
                PlaceRowView(name: "Tunnel View", subtitle: "16 h 32 min drive · Yosemite National Park, CA", symbol: .system("mountain.2"), chip: Sample.tunnelChip,
                             factLine: "Sunset 3:59\u{202F}PM tomorrow · 58 Good", style: .phone, isSelected: true)
                Divider()
                Text("Results").font(IterFont.headline).padding(.vertical, 8)
                PlaceRowView(name: "Mesa Arch", subtitle: "38 min drive · 28 mi · Arch", thirdLine: "Confirmed · 2 sources · Saved", symbol: .custom("iter.arch"),
                             chip: Sample.mesaChip, factLine: "Sunrise 7:24\u{202F}AM tomorrow · 58 Good", style: .phone, isResults: true)
                Divider()
                PlaceRowView(name: "Dead Horse Point State Park", subtitle: "22 min drive · 16 mi · Viewpoint", thirdLine: "Single source", symbol: .system("binoculars"),
                             chip: Sample.chip(.goldenMorning, Sample.at(8, 7, 23), 55, band: .fair, confidence: .high, caption: "tomorrow"),
                             factLine: "Sunrise 7:23\u{202F}AM tomorrow · 55 Fair", style: .phone, isResults: true)
                Divider()
                PlaceRowView(name: "Goblin Valley", subtitle: "1 h 52 min drive · 98 mi · Landscape", thirdLine: "Single source", symbol: .system("mountain.2"),
                             chip: Sample.chip(.goldenEvening, Sample.at(8, 16, 20), 100, band: .epic, confidence: .medium, caption: "tomorrow"),
                             factLine: "Sunset 4:20\u{202F}PM tomorrow · 100 Epic", style: .phone, isResults: true)
                Text("Trips").font(IterFont.headline).padding(.vertical, 8)
                TripRowView(name: "Canyon Country", detail: "Dec 8 – 11 · 9 stops", trailing: "tomorrow", style: .phone)
                Divider()
                TripRowView(name: "Eastern Sierra Autumn", detail: "Jan 22 – 24, 2027 · 6 stops", trailing: "Jan 22", style: .phone)
            }
            .frame(width: width, alignment: .leading)
        }
    }

    private struct SidebarRows: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("Trips").font(IterFont.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 4)
                TripRowView(name: "Canyon Country", detail: "Dec 8 – 11 · starts tomorrow", style: .sidebarNext)
                TripRowView(name: "Eastern Sierra Autumn", trailing: "Jan 22, 2027", style: .sidebar)
                Text("Saved Places").font(IterFont.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.vertical, 6)
                PlaceRowView(name: "Mesa Arch", subtitle: "Sunrise 7:24\u{202F}AM tomorrow", symbol: .system("mountain.2"),
                         chip: Sample.chip(.goldenMorning, Sample.at(8, 7, 24), 58), style: .sidebar)
                PlaceRowView(name: "Delicate Arch", subtitle: "Golden hour 4:14\u{202F}PM tomorrow", symbol: .system("mountain.2"),
                         chip: Sample.chip(.goldenEvening, Sample.at(8, 16, 14), 31), style: .sidebar)
                PlaceRowView(name: "Goblin Valley", subtitle: "Golden hour 4:20\u{202F}PM tomorrow", symbol: .system("mountain.2"),
                         chip: Sample.chip(.goldenEvening, Sample.at(8, 16, 20), 46), style: .sidebar)
                Text("Results").font(IterFont.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.vertical, 6)
                PlaceRowView(name: "Mesa Arch", subtitle: "38 min drive · 28 mi · Arch", thirdLine: "Single source · Saved", symbol: .system("mountain.2"),
                         chip: Sample.mesaChip, style: .sidebar, isResults: true)
                PlaceRowView(name: "Dead Horse Point", subtitle: "22 min drive · 16 mi · Viewpoint", thirdLine: "Single source", symbol: .system("binoculars"),
                         chip: Sample.chip(.goldenMorning, Sample.at(8, 7, 23), 55, caption: "tomorrow"), style: .sidebar, isResults: true)
            }
            .frame(width: 290, alignment: .leading)
        }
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
            .frame(width: 400, alignment: .leading)
        }
    }

    @Test func customSymbols() async throws {
        try await ComponentSnapshot.assertMatches(Symbols(), name: "category-symbols", size: CGSize(width: 432, height: 190))
    }

    /// iPhone 17 Pro: 402 pt wide, rows 370 pt.
    @Test func phoneRows() async throws {
        try await ComponentSnapshot.assertMatches(PhoneRows(width: 370), name: "rows-phone", size: CGSize(width: 402, height: 960), axHeightScale: 3.2)
    }

    /// The narrowest phone iOS 26 runs on (iPhone SE and the mini phones): 375 pt wide, rows 343 pt. Nothing is cut off.
    @Test func narrowPhoneRows() async throws {
        try await ComponentSnapshot.assertMatches(PhoneRows(width: 343), name: "rows-phone-375", size: CGSize(width: 375, height: 1000), axHeightScale: 3.4)
    }

    /// A long line breaks after its first part, never inside it: "38 min drive" is set in no-break spaces and stands on its own line,
    /// the rest wraps under it with no dangling separator.
    @Test func theDriveFigureStaysWhole() {
        let a = SeparatedLine.parts("16 h 32 min drive · Yosemite National Park, CA")
        #expect(a.lead == "16\u{00A0}h\u{00A0}32\u{00A0}min\u{00A0}drive" && a.rest == "Yosemite National Park, CA")
        let b = SeparatedLine.parts("22 min drive · 16 mi · Viewpoint")
        #expect(b.lead == "22\u{00A0}min\u{00A0}drive" && b.rest == "16 mi · Viewpoint")
        let c = SeparatedLine.parts("Sunrise 7:24 AM tomorrow")
        #expect(c.lead == "Sunrise 7:24 AM tomorrow" && c.rest == nil)   // nothing to keep whole: it wraps as text
    }

    @Test func sidebarRows() async throws {
        try await ComponentSnapshot.assertMatches(SidebarRows(), name: "rows-sidebar", size: CGSize(width: 322, height: 520), axHeightScale: 1.2)
    }

    @Test func categorySymbolsFollowTheTable() {
        #expect(CategorySymbol.symbol(.arch) == .custom("iter.arch") && CategorySymbol.symbol(.viewpoint) == .system("binoculars"))
        #expect(CategorySymbol.symbol(.desert) == .custom("iter.butte") && CategorySymbol.symbol(.astro) == .system("star"))
        #expect(CategorySymbol.symbol(feature: nil, category: .coast) == .system("water.waves"))
        #expect(CategorySymbol.symbol(feature: .cave, category: .landscape) == .custom("iter.cave"))
        // None is a light-window symbol (DESIGN 2.1).
        let windowSymbols = ["sun.haze", "sunrise", "sunset", "moon.haze", "moon.stars"]
        for f in FeatureKindAll.all { #expect(!windowSymbols.contains { CategorySymbol.symbol(f).name.hasPrefix($0) }) }
    }

    @Test func rowMinimumHeightsFollowTheSpec() {
        #expect(PlaceRowView.minHeight(style: .phone, isResults: false) == 64 && PlaceRowView.minHeight(style: .phone, isResults: true) == 72)
        #expect(PlaceRowView.minHeight(style: .sidebar, isResults: false) == 40 && PlaceRowView.minHeight(style: .sidebar, isResults: true) == 64)
        #expect(TripRowView.minHeight(style: .phone) == 60 && TripRowView.minHeight(style: .sidebarNext) == 44 && TripRowView.minHeight(style: .sidebar) == 28)
    }
}

import IterModel
enum FeatureKindAll { static let all = FeatureKind.allCases }
