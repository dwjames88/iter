import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The width `text` needs on one line in `font`, laid out as a view lays it out: a label whose frame is narrower than this has been cut
/// or has wrapped.
@MainActor
func costsOneLineWidth(of text: String, font: Font) async throws -> CGFloat {
    let ruler = Text(text).font(font).fixedSize().iterProbe("ruler")
    return try #require(try await CostsSnapshot.frames(ruler, width: 2_000).frame("ruler")).width
}

@MainActor
private func bar(_ values: CostsBarValues, refusal: FieldRefusal? = nil, drawsPriceFocused: Bool = false) -> CostsBar {
    CostsBar(values, onOpenSummary: {}, onChooseVehicle: {}, onCommitPrice: { _ in .saved }, onUseAverages: {}, refusal: refusal,
             drawsPriceFocused: drawsPriceFocused)
}

/// The Costs bar, the Day pane and a drive's lines laid out: the frames the views' parts report (`CostsSnapshot.frames`, the kit's
/// `iterProbe`). Everything here but the last section holds on any platform and runs on the iOS simulator as it is; targets are measured
/// against `IterSize.hitTargetPlatform`,
/// 44 on iOS and 28 on the Mac. The last section depends on the Mac's type sizes.
extension CostsViewTests {
    /// R13-3: focusing Your price never moves or resizes the field, nor the source line beside or above it; only what lies
    /// under the price row (the Summary row) may move down. At a wide row, the inspector and a narrow one, one source and two.
    @Test func theFocusCaptionNeverMovesTheFieldOrTheSource() async throws {
        for sample in [CostsPreviewValues.montana, CostsPreviewValues.mixed] {
            let values = try #require(sample.bar)
            for width: CGFloat in [1000, 440, 300] {
                let rest = try await CostsSnapshot.frames(bar(values), width: width)
                let focused = try await CostsSnapshot.frames(bar(values, drawsPriceFocused: true), width: width)
                #expect(focused.frame("field.focusCaption") != nil, "the caption shows at \(width)")
                for probe in ["field.box", "costs.gasLine"] {
                    let a = try #require(rest.frame(probe)), b = try #require(focused.frame(probe))
                    #expect(abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5,
                            "\(probe) at \(width): \(a) at rest, \(b) focused")
                }
                let below = try #require(rest.frame("costs.summary")), belowFocused = try #require(focused.frame("costs.summary"))
                #expect(belowFocused.minY >= below.minY - 0.5, "only what is under the row moves, and only down")
            }
        }
    }

    /// The caption is drawn only while the field has focus (forced here, as a render cannot focus) and only with a caption.
    @Test func theFocusCaptionIsDrawnOnlyWhileFocused() async throws {
        let montana = try #require(CostsPreviewValues.montana.bar), typed = try #require(CostsPreviewValues.typed.bar)
        let atRest = try await CostsSnapshot.frames(bar(montana), width: 440)
        let focused = try await CostsSnapshot.frames(bar(montana, drawsPriceFocused: true), width: 440)
        let typedFocused = try await CostsSnapshot.frames(bar(typed, drawsPriceFocused: true), width: 440)
        #expect(atRest.frame("field.focusCaption") == nil && focused.frame("field.focusCaption") != nil)
        #expect(typedFocused.frame("field.focusCaption") == nil, "no leg on an average, nothing to say")
    }

    /// A refusal held for the value on show is drawn under the field; one held for another value is not.
    @Test func aRefusalIsDrawnOnlyForItsValue() async throws {
        let values = try #require(CostsPreviewValues.montana.bar), price = try #require(values.yourPrice)
        let typed = try #require(CostsPreviewValues.typed.bar?.yourPrice), message = CostsPreviewValues.priceRefusal
        let refused = try await CostsSnapshot.frames(bar(values, refusal: FieldRefusal(.invalid(message), for: price)), width: 440)
        #expect(refused.frame("field.error") != nil)
        let stale = try await CostsSnapshot.frames(bar(values, refusal: FieldRefusal(.invalid(message), for: typed)), width: 440)
        #expect(stale.frame("field.error") == nil)
    }

    /// 2.5: the bar's three pairs are what push Summary; nothing on a trip's Day pane is a button before phase 3.
    @Test func theBarsPairsAreButtonsAndTheDayPanesAreNot() async throws {
        let bar = try await CostsSnapshot.frames(CostsPreviewValues.montana.costsBar(), width: 440)
        for id in ["Fuel", "Lodging", "Total"] { #expect(bar.frame("pair.\(id)") != nil, "\(id) is a button") }
        let day = try await CostsSnapshot.frames(CostsPreviewValues.montana.pane(1), width: 440)
        let buttons = day.names(withPrefix: "pair.").filter { !$0.hasSuffix(".label") && !$0.hasSuffix(".value") } + day.names(withPrefix: "dayPane.")
        #expect(buttons.isEmpty, "got \(buttons)")
    }

    /// Every control of the bar, the pane and a drive's lines is a target of at least 44 [28]: the Summary row in every state (the bar's
    /// full width), the "Gas prices  2 sources" button, Add Price under a drive, and Summary's Day pane.
    @Test func everyTargetIsAtLeastTheMinimum() async throws {
        let minimum = IterSize.hitTargetPlatform - 0.5
        for sample in [CostsPreviewValues.montana, CostsPreviewValues.sample, CostsPreviewValues.noVehicle, CostsPreviewValues.electric,
                       CostsPreviewValues.drivesLoading, CostsPreviewValues.regionalOff] {
            let frames = try await CostsSnapshot.frames(sample.costsBar(), width: 375)
            let row = try #require(frames.frame("costs.summary"))
            #expect(abs(row.width - 375) < 0.5 && row.height >= minimum, "the Summary row \(row)")
        }
        let mixed = try await CostsSnapshot.frames(CostsPreviewValues.mixed.costsBar(), width: 375)
        let sources = try #require(mixed.frame("costs.gasLine"))
        #expect(sources.height >= minimum, "\"Gas prices  2 sources\" \(sources)")
        let lines = DriveFuelLines(CostsPreviewValues.partlyPriced.driveFuel[4], onAddPrice: {})
        let drive = try await CostsSnapshot.frames(lines, width: 300)
        let add = try #require(drive.frame("drive.addPrice"))
        #expect(add.height >= minimum && add.width >= minimum, "Add Price \(add)")
        let summarys = try await CostsSnapshot.frames(CostsPreviewValues.montana.pane(1, onSelectDay: {}), width: 375)
        let pane = try #require(summarys.frame("dayPane.button"))
        #expect(pane.height >= minimum && abs(pane.width - 375) < 0.5, "Summary's Day pane \(pane)")
    }

    /// 4.4 and R12-3: Add Price's target is taken by padding, so its drive line stays one line high; only the unpriced row has one.
    @Test func addPricesLineStaysOneLine() async throws {
        let unpriced = try await CostsSnapshot.frames(DriveFuelLines(CostsPreviewValues.partlyPriced.driveFuel[4], onAddPrice: {}), width: 300)
        let row = try #require(unpriced.frame("drive.fuelRow")), line = try #require(unpriced.frame("drive.fuelLine"))
        #expect(abs(row.height - line.height) < 0.5, "the line keeps one line's height: \(row) against \(line)")
        let priced = try await CostsSnapshot.frames(DriveFuelLines(CostsPreviewValues.partlyPriced.driveFuel[3], onAddPrice: {}), width: 300)
        #expect(priced.frame("drive.addPrice") == nil)
    }

    #if os(iOS)
    /// R2 (RULINGS-REVIEW-9): Add Price's padded target is the whole 44 pt on iOS, with no half-point allowance: a reach of 14 around a
    /// footnote line of about 15.5 to 16 pt gave 43.5 to 44.0. Measured on the partly priced sample's unpriced drive.
    @Test func addPricesTargetIsTheWholeMinimumOnIOS() async throws {
        let frames = try await CostsSnapshot.frames(DriveFuelLines(CostsPreviewValues.partlyPriced.driveFuel[4], onAddPrice: {}), width: 300)
        let add = try #require(frames.frame("drive.addPrice"))
        print("measured: Add Price \(add.height) pt high")
        #expect(add.height >= IterSize.hitTargetPlatform, "Add Price \(add.height) pt high")
    }

    /// The Day pane at the content width a 375 pt phone gives it (the panel's 16 pt margins, `PanelMetrics.margin`: 375 − 2 × 16 = 343),
    /// on Montana's day 2, whose arrival is "about" and in another zone: every pair's label is whole on one line, and the zone is under the
    /// time (2.5: "on a phone the zone under the time"; the kit's FactPairs: every label on one line).
    @Test func theDayPanesLabelsAreWholeAndTheZoneIsUnderTheTimeOnAPhone() async throws {
        let width = 375 - 2 * PanelMetrics.margin
        let frames = try await CostsSnapshot.frames(CostsPreviewValues.montana.pane(1).environment(\.locale, CostsPreviewValues.locale), width: width)
        let facts = CostsPreviewValues.montana.pane(1).values(locale: CostsPreviewValues.locale).facts
        for fact in facts {
            let label = try #require(frames.frame("pair.\(fact.id).label"), "\(fact.label)")
            let intrinsic = try await costsOneLineWidth(of: fact.label, font: IterFont.caption)
            print("measured: \"\(fact.label)\" \(label.width) wide at \(width), \(intrinsic) on one line")
            #expect(label.width >= intrinsic - 0.5, "\"\(fact.label)\": \(label.width) wide at \(width), \(intrinsic) on one line")
        }
        let arrive = try #require(frames.frame("pair.Arrive about.value")), leave = try #require(frames.frame("pair.Leave.value"))
        print("measured: Arrive about's time \(arrive.width) x \(arrive.height), Leave's \(leave.width) x \(leave.height) at \(width)")
        #expect(arrive.height > leave.height * 1.5, "the zone under the time: \(arrive) against \(leave)")
    }
    #endif

    /// R6 (RULINGS-REVIEW-9): the gas line's label beside its source at the standard sizes and over it from accessibility1, so neither breaks
    /// a word. A layout switch: measured on any platform (the Mac reads the size, though it does not scale its text).
    @Test func theGasLinesLabelGoesOverItsSourceAtAccessibilitySizes() async throws {
        let sizes: [(DynamicTypeSize, stacked: Bool)] = [(.large, false), (.accessibility1, true)]
        for (size, stacked) in sizes {
            let frames = try await CostsSnapshot.frames(CostsPreviewValues.mixed.costsBar().environment(\.dynamicTypeSize, size), width: 343)
            let label = try #require(frames.frame("costs.gasLabel"), "\(size)"), source = try #require(frames.frame("costs.gasSource"), "\(size)")
            if stacked {
                #expect(label.maxY <= source.minY + 0.5, "\(size): label \(label) over source \(source)")
            } else {
                #expect(label.minY < source.maxY && source.minY < label.maxY, "\(size): label \(label) beside source \(source)")
            }
        }
    }

    /// The harness's rule (`CostsSnapshot.frames`): the caller's height wins. With none given a view takes its natural height; with one, the
    /// view is offered it (a List or a Form fills it). A column that ends in a Spacer shows both.
    @Test func framesTakesTheCallersHeightAndOtherwiseTheViewsNaturalOne() async throws {
        let column = VStack(spacing: 0) { Text("Gas price"); Spacer(minLength: 0) }.iterProbe("column")
        let natural = try #require(try await CostsSnapshot.frames(column, width: 200).frame("column"))
        let given = try #require(try await CostsSnapshot.frames(column, width: 200, height: 800).frame("column"))
        #expect(natural.height < 100, "no height given: the column is its text's height, \(natural)")
        #expect(abs(given.height - 800) < 0.5, "800 given: the column is offered all of it, \(given)")
    }

    /// The width of the reference `day-pane-zone-under-time` (read by the reference, which every platform compiles, and by the Mac's test
    /// below): the narrowest at which "Arrive about" is whole on one line and the zone is still under the time, measured on the Mac's type
    /// (a 262 pt pane, whole; 260, cut to "Arrive abo…"; the zone stays under the time to a pane of 332).
    nonisolated static let zoneUnderTimeImageWidth: CGFloat = 286

    #if os(macOS)
    // MARK: Widths that depend on the Mac's type sizes

    /// 2.5: "where that does not fit its column, the zone moves under the time". With the Mac's 15 pt values a quarter of the inspector's 416 pt pane does not hold
    /// "12:18 PM PDT" either (the lead's ruling of 23:23Z, 24 Dec: a zone may sit on its own line under the time at ANY width, the inspector included): at both widths the
    /// zone is under a whole "12:18 PM", the row is as tall as its tallest cell, and "8:00 AM" beside it is untouched. A label is never clipped ("Arrive about" is whole at
    /// the narrow one), and a time and its AM or PM never part.
    @Test func theZoneGoesUnderTheTimeWhereTheColumnIsTooNarrow() async throws {
        let pane = CostsPreviewValues.montana.pane(1).environment(\.locale, CostsPreviewValues.locale)
        // The reference's pane: its image width less the panel's margin on each side.
        let narrowWidth = Self.zoneUnderTimeImageWidth - 2 * PanelMetrics.margin
        let wide = try await CostsSnapshot.frames(pane, width: 416), narrow = try await CostsSnapshot.frames(pane, width: narrowWidth)
        let arriveWide = try #require(wide.frame("pair.Arrive about.value")), leaveWide = try #require(wide.frame("pair.Leave.value"))
        let arriveNarrow = try #require(narrow.frame("pair.Arrive about.value")), leaveNarrow = try #require(narrow.frame("pair.Leave.value"))
        #expect(arriveWide.height > leaveWide.height * 1.5, "at the inspector's 416 pt the zone is under the time on the Mac's type: \(arriveWide) against \(leaveWide)")
        #expect(arriveNarrow.height > leaveNarrow.height * 1.5, "the zone under the time: \(arriveNarrow) against \(leaveNarrow)")
        #expect(abs(leaveNarrow.height - leaveWide.height) < 0.5, "\"8:00 AM\" stays one line")
        // The zone is the only thing that drops: two lines, the time whole on the first (its AM or PM never parts from it).
        let oneLine = leaveWide.height
        #expect(abs(arriveWide.height - 2 * oneLine) < 3 && abs(arriveNarrow.height - 2 * oneLine) < 3, "two lines, not three: \(arriveWide.height), \(arriveNarrow.height) against one of \(oneLine)")
        for (name, frames) in [("416", wide), ("\(Int(narrowWidth))", narrow)] {
            let label = try #require(frames.frame("pair.Arrive about.label"))
            let intrinsic = try await costsOneLineWidth(of: "Arrive about", font: IterFont.label)
            #expect(label.width >= intrinsic - 0.5, "\"Arrive about\" is whole at \(name): \(label.width) wide, \(intrinsic) on one line")
        }
    }

    /// 2.5, frame 15: on a wide row Your price is trailing, beside the source; where the row is too narrow for both, it goes under the
    /// source's text, starting where that text starts.
    @Test func yourPriceGoesUnderTheSourceTextWhereTheRowIsTooNarrow() async throws {
        let bar = CostsPreviewValues.montana.costsBar()
        let wide = try await CostsSnapshot.frames(bar, width: 1000), narrow = try await CostsSnapshot.frames(bar, width: 300)
        let lineWide = try #require(wide.frame("costs.gasLine")), boxWide = try #require(wide.frame("field.box"))
        #expect(boxWide.minX > lineWide.maxX && boxWide.minX > 500 && boxWide.minY < lineWide.maxY, "beside, trailing: \(boxWide) \(lineWide)")
        let lineNarrow = try #require(narrow.frame("costs.gasLine")), boxNarrow = try #require(narrow.frame("field.box"))
        #expect(boxNarrow.minY >= lineNarrow.maxY - 0.5, "under the source: \(boxNarrow) \(lineNarrow)")
        let fieldNarrow = try #require(narrow.frame("costs.yourPrice")), sourceNarrow = try #require(narrow.frame("costs.gasSource"))
        #expect(abs(fieldNarrow.minX - sourceNarrow.minX) < 0.5, "starting where the source's text starts: \(fieldNarrow) \(sourceNarrow)")
    }

    /// 4.4: a source wider than its column is drawn as the model's own lines ("EIA Rocky Mountain average," / "week of Jun 7"): one line
    /// at 440, two at 180, each a line of the fuel line's height (measured at 440, where the fuel line is surely one line).
    @Test func aSourceWiderThanItsColumnTakesTheModelsLines() async throws {
        let value = CostsPreviewValues.mixed.driveFuel[2]
        #expect(value.sourceLines == ["EIA Rocky Mountain average,", "week of Jun 7"])
        #expect(CostsPreviewValues.mixed.driveFuel[3].sourceLines == ["Libby,", "entered Jun 11"])
        let wide = try await CostsSnapshot.frames(DriveFuelLines(value, onAddPrice: {}), width: 440)
        let narrow = try await CostsSnapshot.frames(DriveFuelLines(value, onAddPrice: {}), width: 180)
        let lineWide = try #require(wide.frame("drive.fuelLine")), lineNarrow = try #require(narrow.frame("drive.fuelLine"))
        let allWide = try #require(wide.frame("drive.lines")), allNarrow = try #require(narrow.frame("drive.lines"))
        #expect(abs((allWide.height - lineWide.height) - lineWide.height) < 1, "one source line at 440")
        #expect(abs((allNarrow.height - lineNarrow.height) - 2 * lineWide.height) < 1, "two source lines at 180")
    }
    #endif
}
