import Foundation
import Testing
@testable import IterScreens

// The iPhone Home's More menu (the circle beside the search field) held four buttons whose closures were empty: Settings, Sources & Credits, Score Legend and
// Import… (UNWIRED-INVENTORY class 1, row 13). Nothing a user can press may do nothing: an item is in the menu when it has an action, and a menu with no
// action holds no item. The shell that draws the field hands the actions in (`PanelMoreActions`); the iPhone wires Settings, Sources & Credits and Import…
// and has no Score Legend to show, so that item is not in its menu.

@MainActor @Suite("Panel: the More menu holds no item without an action") struct PanelMoreMenuTests {
    private let us = Locale(identifier: "en_US")

    /// The text of the file's `PanelMoreMenuItems` declaration, up to the next top-level declaration.
    private static func moreMenuSource() throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { url = url.deletingLastPathComponent() }   // the file, Panel, IterScreensTests, Tests: now Packages/Iter
        let text = try String(contentsOf: url.appending(path: "Sources/IterScreens/Panel/Support/PanelChrome.swift"), encoding: .utf8)
        let start = try #require(text.range(of: "public struct PanelMoreMenuItems"), "the declaration is in PanelChrome.swift")
        let rest = text[start.lowerBound...]
        let end = rest.range(of: "\n/// The items of a trip's More menu")?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    @Test func noButtonOfTheMenuHasAnEmptyClosure() throws {
        let source = try Self.moreMenuSource()
        let empty = source.components(separatedBy: "\n").filter { $0.contains("Button(") && ($0.hasSuffix("{}") || $0.contains("{ }") || $0.contains(") {}")) }
        #expect(empty.isEmpty, "buttons with an empty closure: \(empty)")
    }

    @Test func aMenuWithNoActionHoldsNoItem() {
        #expect(PanelMoreActions().isEmpty)
        #expect(PanelMoreMenuItems.items(actions: PanelMoreActions(), locale: us).isEmpty, "no action, no item")
    }

    @Test func anItemIsInTheMenuExactlyWhenItHasAnActionAndInTheOldOrder() {
        let wired = PanelMoreActions(settings: {}, sourcesAndCredits: {}, importTrips: {})   // what the iPhone wires: no Score Legend screen exists there
        let items = PanelMoreMenuItems.items(actions: wired, locale: us)
        #expect(items.map(\.title) == ["Settings", "Sources & Credits", "Import…"], "\(items.map(\.title))")
        #expect(items.map(\.kind) == [.settings, .sourcesAndCredits, .importTrips])
        #expect(items.map(\.symbol) == ["gearshape", "list.bullet.rectangle", "square.and.arrow.down"])
        let all = PanelMoreMenuItems.items(actions: PanelMoreActions(settings: {}, sourcesAndCredits: {}, scoreLegend: {}, importTrips: {}), locale: us)
        #expect(all.map(\.title) == ["Settings", "Sources & Credits", "Score Legend", "Import…"], "\(all.map(\.title))")
        #expect(!wired.isEmpty)
    }

    @Test func eachItemRunsItsOwnAction() {
        var ran: [String] = []
        let actions = PanelMoreActions(settings: { ran.append("settings") }, sourcesAndCredits: { ran.append("sources") },
                                       scoreLegend: { ran.append("legend") }, importTrips: { ran.append("import") })
        for item in PanelMoreMenuItems.items(actions: actions, locale: us) { item.action() }
        #expect(ran == ["settings", "sources", "legend", "import"], "\(ran)")
    }
}
