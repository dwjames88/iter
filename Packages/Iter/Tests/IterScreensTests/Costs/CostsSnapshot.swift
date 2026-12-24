import CoreGraphics
import Foundation
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The references of the trip-costs views: `Design/snapshots/redesign/costs/<name>-<width>-<variant>[-ios].png`, for example
/// `stat-table-by-leg-402-light-12h.png`. A comparison is the default; a missing reference is a failure, not a recording;
/// `ITER_COSTS_SNAPSHOT_RECORD=1` records, and nothing else does (not `ITER_SNAPSHOT_RECORD`, which is the screens' and components' own),
/// only ever with our own suite's filter, `IterScreensTests\.CostsReferenceTests`.
///
/// Built on the Panel's harness (`PanelVariant`, `Snapshot`, `PNG`, `ImageDiff`, and the repository root `PanelSnapshot` finds, which
/// `ITER_PANEL_REPO` overrides); the folder, the names, the tolerance and the recording switch are ours, because `PanelSnapshot`'s are the screens'.
///
/// One call draws one view at every width asked: the Mac inspector and, where wrapping shows, the two phone widths. The view is
/// staged as the panel holds it, in the panel's margin on the paper ground, so a piece is judged where it will stand.
@MainActor
enum CostsSnapshot {
    /// The inspector (440 on the Mac) first, then the phone widths drawn on the Mac: 402 and 375.
    static let widths: [CGFloat] = [PanelSize.inspector, 402, 375]

    static var folder: URL { PanelSnapshot.repoRoot.appendingPathComponent("Design/snapshots/redesign/costs", isDirectory: true) }

    /// What a reference is compared with: the house's 8 per channel and 0.01% of the pixels, where the house allows 0.5%. Measured:
    /// one changed digit differs in about 150 pixels, 0.12% of a field's image, and a missing caption line in about 750,
    /// 0.1% of the pairs', so the house's 0.5% lets both through. Unmutated renders differ from their recordings in 0 pixels, so there is no
    /// noise to allow for; 0.01% is 12 pixels of the smallest image and 118 of the largest, which a changed digit still exceeds.
    static let tolerance = ImageDiff(channelThreshold: 8, maxFraction: 0.0001)

    /// Recording is ours alone: `ITER_COSTS_SNAPSHOT_RECORD=1`. The screens' and components' `ITER_SNAPSHOT_RECORD` never writes a file here, and
    /// this never writes theirs. A missing reference is a failure, whatever is set.
    static var isRecording: Bool { ProcessInfo.processInfo.environment["ITER_COSTS_SNAPSHOT_RECORD"] == "1" }

    /// `name` is lowercase words, digits and hyphens, so a reference can only land in `costs/`.
    static func url(name: String, width: CGFloat, variant: PanelVariant) -> URL {
        precondition(!name.isEmpty && name.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" }, "reference name \(name)")
        return folder.appendingPathComponent("\(name)-\(Int(width))-\(variant.label)\(Snapshot.suffix).png")
    }

    /// `view` in the panel's margin, with the variant's clock and text size. The paper ground is the render's background.
    private static func staged(_ view: some View, _ variant: PanelVariant) -> some View {
        view
            .padding(PanelMetrics.margin)
            .environment(\.locale, variant.locale)
            .transformEnvironment(\.dynamicTypeSize) { if let size = variant.typeSize { $0 = size } }
    }

    /// The view's own height at `width`, rounded up to the next 10, so nothing is cut and little is left empty. Measured at its ideal height
    /// (`fixedSize` vertically), so a level taller than the measuring window is measured whole and no line of it is dropped;
    /// a view that fitted measures as before.
    private static func canvas(_ content: some View, width: CGFloat) async throws -> CGSize {
        let height = try await PanelSnapshot.height(content.fixedSize(horizontal: false, vertical: true), width: width)
        return CGSize(width: width, height: (height / 10).rounded(.up) * 10)
    }

    private static func draw(_ content: some View, size: CGSize, variant: PanelVariant) async throws -> CGImage {
        try await Snapshot.image(content.frame(width: size.width, height: size.height, alignment: .topLeading).clipped(),
                                 appearance: variant.appearance, size: size, background: IterColor.backgroundWindow)
    }

    /// Draws `view` at each of `widths`, once per variant, and compares each with its reference.
    static func assertMatches(_ view: some View, name: String, widths: [CGFloat] = [PanelSize.inspector], variants: [PanelVariant] = [.light],
                              tolerance: ImageDiff = CostsSnapshot.tolerance, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for width in widths {
            for variant in variants {
                let content = staged(view, variant)
                let actual = try await draw(content, size: canvas(content, width: width), variant: variant)
                let label = "\(name)-\(Int(width))-\(variant.label)"
                let url = url(name: name, width: width, variant: variant)
                if Self.isRecording {
                    try Snapshot.write(actual, to: url)
                    print("Snapshot: recorded \(url.path)")
                    continue
                }
                guard let reference = PNG.image(at: url) else {
                    Issue.record("No reference for \(label) at \(url.path). Record with ITER_COSTS_SNAPSHOT_RECORD=1.", sourceLocation: sourceLocation)
                    continue
                }
                let result = tolerance.compare(actual, reference)
                if result.passed { continue }
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent("IterSnapshotFailures/\(label)-\(UUID().uuidString.prefix(8))", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? Snapshot.write(actual, to: dir.appendingPathComponent("actual.png"))
                try? Snapshot.write(reference, to: dir.appendingPathComponent("reference.png"))
                if let diff = result.diffImage { try? Snapshot.write(diff, to: dir.appendingPathComponent("diff.png")) }
                Issue.record("Snapshot \(label) differs from reference: \(result.summary). Files in \(dir.path)", sourceLocation: sourceLocation)
            }
        }
    }

    /// Draws two views as `assertMatches` stages them and expects the same pixels, exactly: for a form that must look at rest as another
    /// does (a tappable pair and a plain one). Nothing is recorded; there is no reference.
    static func assertIdentical(_ first: some View, _ second: some View, width: CGFloat = PanelSize.inspector, variant: PanelVariant = .light,
                               sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let a = staged(first, variant), b = staged(second, variant)
        let sizeA = try await canvas(a, width: width), sizeB = try await canvas(b, width: width)
        #expect(sizeA == sizeB, "the two forms are not the same height", sourceLocation: sourceLocation)
        let size = CGSize(width: width, height: max(sizeA.height, sizeB.height))
        let imageA = try await draw(a, size: size, variant: variant), imageB = try await draw(b, size: size, variant: variant)
        let result = ImageDiff(channelThreshold: 0, maxFraction: 0).compare(imageA, imageB)
        #expect(result.passed, "the two forms differ: \(result.summary)", sourceLocation: sourceLocation)
    }

    /// The frames the view's parts report (`iterProbe`) when it is laid out exactly `width` wide, top-leading: what was built, measured.
    /// The view is not staged: `width` is the width the view itself gets. The caller's height wins: a `height` given is offered to the view
    /// (a List or a Form fills it), and with none the view takes its natural height, in a canvas 1200 high.
    static func frames(_ view: some View, width: CGFloat, height: CGFloat? = nil) async throws -> LayoutProbe {
        let probe = LayoutProbe()
        let canvasHeight = height ?? 1200
        let root = view
            .fixedSize(horizontal: false, vertical: height == nil)
            .frame(width: width, alignment: .topLeading)
            .coordinateSpace(name: LayoutProbe.space)
            .environment(\.iterProbe, probe)
            .frame(width: width, height: canvasHeight, alignment: .topLeading)
        _ = try await Snapshot.image(root, appearance: .light, size: CGSize(width: width, height: canvasHeight))
        return probe
    }
}
