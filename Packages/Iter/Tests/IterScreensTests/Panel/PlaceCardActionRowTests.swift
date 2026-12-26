#if os(macOS)
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

/// The Mac place card's actions: always one row. Four labelled tiles where each gets 72 pt (the trip's column is 380); in the sidebar Add to Trip keeps
/// its word and takes the width that is left, and Saved, Directions and More are symbols of one size.
@MainActor @Suite("Place card: the action row on the Mac", .serialized) struct PlaceCardActionRowTests {
    private let us = TimelineLines.us

    /// The card laid out at a column's width: its actions' frames, in order, and the row's own.
    private func row(width: CGFloat) async throws -> (tiles: [CGRect], row: CGRect) {
        let f = try PanelFixture()
        f.models.openPlace(try #require(f.mesaArch).id)
        #expect(f.find.card?.isSaved == true)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: f.models).environment(\.locale, us), width: width, height: 1_200)
        let tiles = try ["Add to Trip", "Saved", "Directions", "More"].map { try #require(p.frame("tile.\($0)"), "\(p.frames.keys.sorted())") }
        return (tiles, try #require(p.frame("card.actions")))
    }

    private func expectOneRow(_ t: [CGRect], in row: CGRect, width: CGFloat) {
        #expect(t.allSatisfy { abs($0.minY - t[0].minY) < 0.1 && abs($0.maxY - t[0].maxY) < 0.1 }, "equal tops and bottoms at \(width): \(t)")
        #expect(zip(t, t.dropFirst()).allSatisfy { abs($1.minX - $0.maxX - 8) < 0.1 }, "8 apart at \(width): \(t)")
        #expect(abs(t[0].minX - PanelMetrics.margin) < 0.1 && abs(t[3].maxX - (width - PanelMetrics.margin)) < 0.1, "margin to margin at \(width): \(t)")
        #expect(abs(row.height - t[0].height) < 0.1, "the row is one tile high at \(width): \(row)")
    }

    @Test(arguments: [CGFloat(336), 380, 440]) func fourLabelledTilesWhereEachGetsItsLeastWidth(width: CGFloat) async throws {
        let (t, row) = try await row(width: width)
        expectOneRow(t, in: row, width: width)
        #expect(t.allSatisfy { abs($0.width - t[0].width) < 0.1 && $0.width >= PanelMetrics.actionTileMin && $0.height >= 44 }, "equal and at least 72 wide: \(t)")
    }

    /// The sidebar's three widths, and one point under what four tiles need.
    @Test(arguments: [CGFloat(240), 260, 320, 335]) func addToTripAndThreeSymbolsWhereTheyDoNotFit(width: CGFloat) async throws {
        let (t, row) = try await row(width: width)
        expectOneRow(t, in: row, width: width)
        #expect(t.dropFirst().allSatisfy { abs($0.width - $0.height) < 0.1 && $0.height >= PanelMetrics.target }, "three squares of one size: \(t)")
        // The word, its symbol and the insets are whole: what the first tile asks for at its narrowest is no more than it got.
        let asks = try await CostsSnapshot.frames(ActionTileCompactRow { ActionTile("Add to Trip", systemImage: "plus") {} } icons: { EmptyView() }.fixedSize().iterProbe("asks"), width: 300)
        #expect(try #require(asks.frame("asks")).width <= t[0].width + 0.1, "Add to Trip is whole in \(t[0].width): it asks for \(asks.frame("asks")?.width ?? 0)")
    }

    /// In the sidebar the tiles after the first are symbols alone, so their names are said by their accessibility labels. The tiles are the card's own, found
    /// by what it drew; the label is read from the tile's built view, because an offscreen host's accessibility tree is empty. The tooltip (`.help`, the same
    /// name) cannot be read by a package test: SwiftUI gives it to no view's `toolTip`, and its accessibility help is in that same empty tree.
    @Test func eachSymbolAloneHasAnAccessibilityLabelWithItsName() async throws {
        let f = try PanelFixture()
        f.models.openPlace(try #require(f.mesaArch).id)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: f.models).environment(\.locale, us), width: 260, height: 1_200)
        let symbols = p.frames.filter { $0.key.hasPrefix("tile.") && abs($0.value.width - $0.value.height) < 0.1 }
            .sorted { $0.value.minX < $1.value.minX }.map { String($0.key.dropFirst("tile.".count)) }
        #expect(symbols == ["Saved", "Directions", "More"], "\(p.names(withPrefix: "tile."))")
        for name in symbols {
            let spoken = name == "More" ? Self.accessibilityLabels(ActionTileMenu(name, systemImage: "ellipsis") { EmptyView() }.body)
                                        : Self.accessibilityLabels(ActionTile(name, systemImage: "bookmark").body)
            #expect(spoken == [name], "\(name) is read as \(spoken)")
        }
        #expect(Self.accessibilityLabels(Button {} label: { Label("Saved", systemImage: "bookmark") }).isEmpty, "a button's own words are not taken for a label")
    }

    /// The words given to a view by `.accessibilityLabel`, wherever it is in the view's chain of modifiers.
    private static func accessibilityLabels(_ view: Any) -> [String] {
        func words(_ value: Any) -> [String] {
            var found: [String] = []
            for child in Mirror(reflecting: value).children {
                if child.label == "verbatim", let text = child.value as? String { found.append(text) } else { found += words(child.value) }
            }
            return found
        }
        var found: [String] = []
        for child in Mirror(reflecting: view).children {
            if child.label == "content" { found += accessibilityLabels(child.value) }
            if child.label == "modifier", String(describing: type(of: child.value)).hasPrefix("AccessibilityAttachment") { found += words(child.value) }
        }
        return found
    }

    @Test func aStopsCardHasItsThreeLabelledTilesInOneRow() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id, stop = try #require(f.models.buildModel(for: id).stops.first)
        f.models.openStop(trip: id, stop: stop.id)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: f.models, stop: PlaceCardStop(trip: id, stop: stop.id)).environment(\.locale, us), width: 380, height: 2_000)
        let save = try #require(p.frame("tile.Saved") ?? p.frame("tile.Save")), t = [save] + ["Directions", "More"].compactMap { p.frame("tile.\($0)") }
        #expect(p.frame("tile.Add to Trip") == nil && t.count == 3 && t.allSatisfy { $0.minY == t[0].minY && $0.width >= PanelMetrics.actionTileMin && $0.height >= 44 }, "\(t)")
    }
}
#endif
