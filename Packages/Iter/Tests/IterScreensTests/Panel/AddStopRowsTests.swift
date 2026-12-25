import CoreGraphics
import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// G-A item 1, the second look (25 Dec, the lead's five points on hand-in 1): the Add Stop list's rows read as a person reads them. The stop the distances are measured from
// has no distance from itself; the popover's rows are the kit's Mac rows, so more places show; a divider is drawn under every row alike; the scores are in the list once the
// forecasts have come; and neither a place's name nor the distance is ever the part of a row that is cut short.

@MainActor @Suite("Add Stop: the list's rows (G-A item 1, second look)", .serialized) struct AddStopRowsTests {
    private let us = TimelineLines.us

    private func canyon() async throws -> (f: PanelFixture, id: UUID, model: BuildModel, day: Int) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let model = f.models.buildModel(for: id)
        let day = try #require(model.dayFacts.first { $0.arrive != nil }).dayIndex
        return (f, id, model, day)
    }

    /// The forecasts for the list's places, arrived: every place that has a window has its score. What the picture of the list waits for.
    private func scoresArrived(_ model: BuildModel, day: Int) async -> Bool {
        model.requestAddStopScores(forDay: day)
        return await PanelFixture.wait(.seconds(90)) { !AddStopPage.scoresPending(model.addStopList(forDay: day)) }
    }

    /// The view drawn once, the picture and what its parts report (`iterProbe`), at the size given.
    private func drawn(_ view: some View, size: CGSize) async throws -> (image: CGImage, probe: LayoutProbe) {
        let probe = LayoutProbe()
        let root = view.coordinateSpace(name: LayoutProbe.space).environment(\.iterProbe, probe).environment(\.locale, us)
            .frame(width: size.width, height: size.height, alignment: .topLeading).background(IterColor.backgroundWindow)
        return (try await Snapshot.image(root, appearance: .light, size: size), probe)
    }

    // MARK: 1. The stop the list is measured from

    @Test func theListNamesThePlaceItIsMeasuredFromAndItsRowIsFirst() async throws {
        let (_, _, model, day) = try await canyon()
        let list = model.addStopList(forDay: day)
        let anchorID = try #require(list.anchorPlaceID, "the day's last stop is a saved place of the library")
        let row = try #require(list.candidates.first { $0.place.id == anchorID })
        #expect(row.place.name == list.anchorName)
        #expect(list.candidates.first?.place.id == anchorID, "nothing is nearer to it than itself")
    }

    @Test func thePlaceTheListIsMeasuredFromHasNoDistanceFromItself() async throws {
        let (_, _, model, day) = try await canyon()
        let list = model.addStopList(forDay: day)
        let anchor = try #require(list.candidates.first { $0.place.id == list.anchorPlaceID })
        let line = AddStopPage.detailText(for: anchor, anchorPlaceID: list.anchorPlaceID, locale: us)
        #expect(line == anchor.place.locality, "\(line ?? "nil")")
        #expect(!(line ?? "").contains("0 ft") && !(line ?? "").contains("·"))
        // Every other place: the distance first, then its locality.
        let other = try #require(list.candidates.first { $0.place.id != list.anchorPlaceID && $0.distanceMeters != nil && !$0.place.locality.isEmpty })
        let text = try #require(AddStopPage.detailText(for: other, anchorPlaceID: list.anchorPlaceID, locale: us))
        let meters = try #require(other.distanceMeters)
        #expect(text == "\(TimeText.distance(meters: meters, locale: us)) · \(other.place.locality)", "\(text)")
        // A place with no locality at the anchor says nothing more; with no anchor at all a place reads as it always did.
        var bare = anchor
        bare.place.locality = ""
        #expect(AddStopPage.detailText(for: bare, anchorPlaceID: list.anchorPlaceID, locale: us) == nil)
        var free = other
        free.distanceMeters = nil
        #expect(AddStopPage.detailText(for: free, anchorPlaceID: nil, locale: us) == other.place.locality)
    }

    // MARK: 2. The popover's rows

    @Test func thePopoverUsesTheKitsMacRowsAndThePageThePhonesOwn() {
        #expect(AddStopPage.rowStyle(for: .popover) == .sidebar)
        #expect(AddStopPage.rowStyle(for: .page) == .phone)
    }

    /// What the popover shows of the list at its own size: each row's height, and how many are whole in it. The kit's Mac row with a second line is 64 pt, so 440 pt hold five whole
    /// places and a sixth cut by the edge, which tells a person the list scrolls (the lead, 25 Dec: five whole, a sixth visible).
    @Test func thePopoverShowsFivePlacesWholeAndASixthCutByItsEdge() async throws {
        let (f, id, model, day) = try await canyon()
        #expect(await scoresArrived(model, day: day))
        let size = PanelMetrics.addStopPopover
        let (_, probe) = try await drawn(AddStopPage(models: f.models, tripID: id, day: day, presentation: .popover), size: size)
        let ids = model.addStopList(forDay: day).candidates.map(\.id)
        let frames = ids.compactMap { probe.frame("addStop.row.\($0)") }
        // A row's content is whole when all but its 8 pt of bottom padding is in view.
        let whole = frames.filter { $0.maxY - 8 <= size.height + 0.5 }
        let note = "rows: \(frames.map { "\($0.height)" }); whole in \(size.height): \(whole.count); first starts at \(frames.first?.minY ?? 0), last ends at \(frames.last?.maxY ?? 0); search row \(probe.frame("addStop.search").map { "\($0.minY)–\($0.maxY)" } ?? "none"); field \(probe.frame("addStop.field").map { "\($0.minY)–\($0.maxY)" } ?? "none")"
        print("ADDSTOP popover \(note)")
        #expect(!frames.isEmpty)
        let kit = PlaceRowView.minHeight(style: .sidebar, hasDetail: true)
        #expect(frames.allSatisfy { $0.height == kit }, "each row is the kit's Mac row, \(kit): \(note)")
        #expect(whole.count >= 5, "five places whole: \(note)")
        #expect(frames.contains { $0.maxY > size.height }, "and the list is cut by the popover's edge, which tells a person it scrolls: \(note)")
        #if os(macOS)
        // The Mac's rows are 28 pt tall in their chrome, so the sixth shows its name too (the lead, 25 Dec); the iPad's touch-sized field and Search… row take 33 pt more.
        #expect(frames.count > whole.count && frames[whole.count].minY < size.height - 24, "and on the Mac the next one shows its name: \(note)")
        #endif
    }

    // MARK: 3. A divider under every row, alike

    /// The line a divider draws, from the picture: how much darker its pixels are than the ground a few pixels above it.
    private func contrast(_ pixels: Pixels, frame: CGRect, scale: CGFloat = 2) -> Double {
        let x = Int(frame.midX * scale)
        let top = Int(floor(frame.minY * scale)), bottom = Int(ceil(frame.maxY * scale))
        let ground = pixels.luma(x, max(top - 6, 0))
        var best = 0.0
        for y in max(top - 1, 0)...min(bottom + 1, pixels.height - 1) { best = max(best, ground - pixels.luma(x, y)) }
        return best
    }

    @Test(arguments: [AddStopPresentation.popover, .page]) func everyRowHasItsDividerDrawnTheSame(presentation: AddStopPresentation) async throws {
        let (f, id, model, day) = try await canyon()
        #expect(await scoresArrived(model, day: day))
        let size = presentation == .popover ? PanelMetrics.addStopPopover : CGSize(width: 402, height: 1_300)
        let (image, probe) = try await drawn(AddStopPage(models: f.models, tripID: id, day: day, presentation: presentation), size: size)
        let pixels = try #require(Pixels(image))
        // The rows the list has built are a little more than the picture holds; the lines the picture holds are the ones to read.
        let dividers = model.addStopList(forDay: day).candidates.compactMap { probe.frame("addStop.divider.\($0.id)") }.filter { $0.maxY + 2 < size.height }
        #expect(dividers.count >= 3, "\(dividers.count) dividers instantiated")
        let strengths = dividers.map { contrast(pixels, frame: $0) }
        let ys = dividers.map { $0.minY }
        print("ADDSTOP dividers \(presentation): y \(ys) contrast \(strengths.map { (($0 * 1000).rounded()) / 1000 })")
        let strongest = strengths.max() ?? 0
        #expect(strongest > 0.02, "a divider is visible at all: \(strengths)")
        #expect(strengths.allSatisfy { $0 >= strongest * 0.85 }, "the same line under every row: \(strengths) at y \(ys)")
    }

    // MARK: 4. The scores

    @Test func theScoresComeAfterTheListOpensAndTheListIsDoneWhenTheyHave() async throws {
        let (_, _, model, day) = try await canyon()
        #expect(await scoresArrived(model, day: day), "the forecasts arrive")
        let list = model.addStopList(forDay: day)
        #expect(!list.candidates.isEmpty && list.candidates.contains { $0.window?.score != nil })
        #expect(!AddStopPage.scoresPending(list))
        // A window with no score yet is pending; no window (the sun makes none) is not.
        var pending = list
        let withWindow = try #require(pending.candidates.firstIndex { $0.window != nil })
        pending.candidates[withWindow].window?.score = nil
        #expect(AddStopPage.scoresPending(pending))
        pending.candidates[withWindow].window = nil
        #expect(!AddStopPage.scoresPending(pending))
    }

    // MARK: 5. What is never cut short

    /// A row's name and its distance are whole, where the second line's park name may end in an ellipsis: at the phone's two widths and in the popover, for the places with the longest
    /// name, the longest locality and the greatest distance.
    @Test(arguments: [("page", CGFloat(375)), ("page", 402), ("popover", 400)]) func aRowsNameAndDistanceAreNeverTheCutPart(layout: String, width: CGFloat) async throws {
        let (f, id, model, day) = try await canyon()
        #expect(await scoresArrived(model, day: day))
        let presentation: AddStopPresentation = layout == "popover" ? .popover : .page
        let list = model.addStopList(forDay: day)
        let longestName = try #require(list.candidates.max { $0.place.name.count < $1.place.name.count })
        let longestLocality = try #require(list.candidates.max { $0.place.locality.count < $1.place.locality.count })
        let farthest = try #require(list.candidates.max { ($0.distanceMeters ?? 0) < ($1.distanceMeters ?? 0) })
        for c in [longestName, longestLocality, farthest] {
            // The query narrows the list to the one row, so each part of it reports under its own name.
            let only = AddStopPage(models: f.models, tripID: id, day: day, presentation: presentation, query: c.place.name)
            guard model.addStopList(forDay: day, query: c.place.name).candidates.count == 1 else { continue }
            let (_, p) = try await drawn(only, size: CGSize(width: width, height: 900))
            let key = "addStop.row.\(c.id)."
            let name = try #require(p.frame(key + "name"), "\(c.place.name): the name is drawn")
            let natural = try await CostsSnapshot.frames(Text(c.place.name).font(IterFont.headline).frame(width: name.width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                .iterProbe("t").environment(\.locale, us), width: name.width, height: 400)
            #expect(name.height >= (try #require(natural.frame("t"))).height - 0.5, "\(c.place.name) is cut short at \(layout) \(width): \(name.height) of \(natural.frame("t")?.height ?? 0)")
            if let meters = c.distanceMeters, c.place.id != list.anchorPlaceID {
                let detail = try #require(p.frame(key + "detail"), "\(c.place.name): the second line is drawn")
                let lead = TimeText.distance(meters: meters, locale: us) + " · "
                let width = try #require(try await CostsSnapshot.frames(Text(lead).font(IterFont.footnote).fixedSize().iterProbe("w").environment(\.locale, us), width: 300, height: 100).frame("w")).width
                #expect(detail.width >= width, "the distance \"\(lead)\" is whole in the second line of \(c.place.name): \(detail.width) of \(width)")
            }
        }
    }
}
