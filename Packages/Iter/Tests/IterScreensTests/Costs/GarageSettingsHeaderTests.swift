import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The Garage section of the iPhone's and iPad's Settings list carries its own heading, "Garage", above the vehicle rows, in the style of
/// that list's other section headings ("Map", "About"): a vehicle card and Add Vehicle with nothing above them saying what they were left
/// the screen's hierarchy unclear. The Mac's Settings tab is titled Garage already, so the shared `GarageView` draws no heading.
/// `GarageSections` takes the heading from its host (`header:`); the iOS screen passes `CostsWords.Garage.title`, which the last test
/// reads in that screen's source, because the screen is in the app target and no package test can build it.
extension CostsViewTests {
    /// The iOS Settings list as far as the Garage: its Map section above, then the Garage's sections with the heading the host gives them.
    private func settings(_ garage: GarageModel, header: String?) -> some View {
        List {
            Section { Text("Map Style") } header: { Text("Map").iterProbe("garage.mapHeader") }
            GarageSections(model: garage, header: header, onAdd: {}, onEdit: { _ in })
        }
    }

    /// With vehicles: the heading is one line of its own above the first vehicle's row and below the Map section, and says Garage.
    @Test func theGarageSectionHasAHeadingAboveItsVehicles() async throws {
        let garage = GarageSamples.garage()
        let probe = try await CostsSnapshot.frames(settings(garage, header: CostsWords.Garage.title), width: 402, height: 900)
        let header = try #require(probe.frame("garage.header"), "the Garage section has a heading")
        let first = try #require(probe.frame("garage.row.\(garage.rows[0].title)"))
        #expect(header.maxY <= first.minY + 0.5, "above the first vehicle: \(header) \(first)")
        #expect(header.height > 8 && header.width > 20, "a line of text, not an empty header: \(header)")
        #expect(CostsWords.Garage.title == "Garage")
    }

    /// With no vehicle: the empty state sits under the same heading.
    @Test func theEmptyGarageHasTheHeadingToo() async throws {
        let probe = try await CostsSnapshot.frames(settings(GarageSamples.garage([]), header: CostsWords.Garage.title), width: 402, height: 900)
        #expect(probe.frame("garage.header") != nil, "the Garage section has a heading with no vehicle")
    }

    /// The heading is the host's: given none (the Mac's Garage tab, whose window says Garage), nothing is drawn above the rows.
    @Test func withoutAHeadingNothingIsDrawnAboveTheRows() async throws {
        let garage = GarageSamples.garage()
        let bare = try await CostsSnapshot.frames(settings(garage, header: nil), width: 402, height: 900)
        #expect(bare.frame("garage.header") == nil)
        let tab = try await CostsSnapshot.frames(GarageView(model: garage, onAdd: {}, onEdit: { _ in }), width: 440, height: 800)
        #expect(tab.frame("garage.header") == nil, "the Garage tab's list says Garage in its window, not in a second title")
    }

    /// The same text style as the other headings of that list: the Map heading and the Garage heading are the same height.
    @Test func theGarageHeadingIsDrawnLikeTheListsOtherHeadings() async throws {
        let garage = GarageSamples.garage()
        let named = settings(garage, header: CostsWords.Garage.title)
        let probe = try await CostsSnapshot.frames(named, width: 402, height: 900)
        let header = try #require(probe.frame("garage.header"))
        let map = try #require(probe.frame("garage.mapHeader"))
        #expect(abs(header.height - map.height) < 0.5, "the same text style: \(header) \(map)")
    }

    /// The iOS screen hands the Garage its heading: this reads the screen's source for the call, the one fact no package test can build.
    @Test func theIPhoneSettingsScreenGivesTheGarageItsHeading() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { url = url.deletingLastPathComponent() }   // the file, Costs, IterScreensTests, Tests, Iter, Packages: now the repository
        let text = try String(contentsOf: url.appending(path: "iOS/Sources/Settings/IOSSettingsScreen.swift"), encoding: .utf8)
        let call = try #require(text.range(of: "GarageSections("), "the screen draws the Garage's sections")
        let line = String(text[call.lowerBound...].prefix(while: { $0 != "\n" }))
        #expect(line.contains("header: CostsWords.Garage.title"), "the screen's call gives the section its heading: \(line)")
    }
}
