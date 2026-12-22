import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import IterUI
#if canImport(AppKit)
import AppKit
#endif

/// One way to draw a component: an appearance, Increase Contrast, a text size and a clock.
/// The references of the redesign's components live in `Design/snapshots/redesign/components/`, never in `rebuild/`.
struct SnapshotVariant: Sendable {
    var name: String
    var appearance: SnapshotAppearance = .light
    var contrast: ColorSchemeContrast = .standard
    var typeSize: DynamicTypeSize?
    /// The environment's locale, which is how a component learns the clock: `en_US` is 12-hour, `en_GB` 24-hour.
    var locale: Locale = Locale(identifier: "en_US")
    /// How much taller the canvas is, for the text size that grows the content.
    var heightScale: CGFloat = 1

    static let light = SnapshotVariant(name: "light-12h")
    static let dark = SnapshotVariant(name: "dark-12h", appearance: .dark)
    static let increaseContrast = SnapshotVariant(name: "contrast-12h", contrast: .increased)
    static let ax3 = SnapshotVariant(name: "ax3-12h", typeSize: .accessibility3, heightScale: 2.6)
    static let clock24 = SnapshotVariant(name: "light-24h", locale: Locale(identifier: "en_GB"))
    /// The text sizes at which the action tiles change layout (DESIGN 4.6). iOS only: the Mac does not scale text.
    static let xLarge = SnapshotVariant(name: "xl-12h", typeSize: .xLarge, heightScale: 1.4)
    static let xxLarge = SnapshotVariant(name: "xxl-12h", typeSize: .xxLarge, heightScale: 1.6)

    /// What every component is drawn in: light, dark, Increase Contrast, the AX3 text size, and the 24-hour clock (the
    /// others use the 12-hour clock). The Mac does not scale text, so AX3 is drawn on iOS only; on the Mac the same
    /// variants stand without it.
    #if os(iOS)
    static let standard: [SnapshotVariant] = [.light, .dark, .increaseContrast, .ax3, .clock24]
    #else
    static let standard: [SnapshotVariant] = [.light, .dark, .increaseContrast, .clock24]
    #endif
}

@MainActor
enum ComponentSnapshot {
    static let folder = "redesign/components"

    static func url(name: String, variant: SnapshotVariant) -> URL {
        Snapshot.referenceDirectory(folder: folder).appendingPathComponent("\(name)-\(variant.name)\(Snapshot.suffix).png")
    }

    /// `ITER_SNAPSHOT_RECORD_COMPONENTS=1` writes only these references; `ITER_SNAPSHOT_RECORD=1` writes every snapshot test's.
    static var isRecording: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["ITER_SNAPSHOT_RECORD_COMPONENTS"] == "1" || env["ITER_SNAPSHOT_RECORD"] == "1"
    }

    /// Draws `view` on the paper ground in every variant and compares each with its reference. A missing reference is a
    /// failure, not a recording: record with `ITER_SNAPSHOT_RECORD=1`.
    static func assertMatches(_ view: some View, name: String, size: CGSize, axHeightScale: CGFloat? = nil, variants: [SnapshotVariant] = SnapshotVariant.standard,
                              tolerance: ImageDiff = ImageDiff(), sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for variant in variants {
            let canvas = CGSize(width: size.width, height: ceil(size.height * (variant.typeSize != nil ? (axHeightScale ?? variant.heightScale) : 1)))
            // Top-leading in the canvas: a taller-than-canvas rendering is cut at the bottom, never at both ends.
            let staged = Stage { view }.frame(width: canvas.width, height: canvas.height, alignment: .topLeading).clipped()
            let actual = try await Snapshot.image(staged, appearance: variant.appearance, size: canvas, contrast: variant.contrast,
                                                  typeSize: variant.typeSize, locale: variant.locale)
            let url = url(name: name, variant: variant)
            if isRecording {
                try Snapshot.write(actual, to: url)
                print("Snapshot: recorded \(url.path)")
                continue
            }
            guard let reference = PNG.image(at: url) else {
                Issue.record("No reference for \(name)-\(variant.name) at \(url.path). Record with ITER_SNAPSHOT_RECORD=1.", sourceLocation: sourceLocation)
                continue
            }
            let result = tolerance.compare(actual, reference)
            result.reportCount("\(name)-\(variant.name)")
            if result.passed { continue }
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("IterSnapshotFailures/\(name)-\(variant.name)-\(UUID().uuidString.prefix(8))", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? Snapshot.write(actual, to: dir.appendingPathComponent("actual.png"))
            try? Snapshot.write(reference, to: dir.appendingPathComponent("reference.png"))
            if let diff = result.diffImage { try? Snapshot.write(diff, to: dir.appendingPathComponent("diff.png")) }
            Issue.record("Snapshot \(name)-\(variant.name) differs from reference: \(result.summary); \(Snapshot.machineNote). Files in \(dir.path)", sourceLocation: sourceLocation)
        }
    }

    /// The ground a component is drawn on: First Light paper, padded, top-leading.
    private struct Stage<Content: View>: View {
        @ViewBuilder var content: Content
        @Environment(\.self) private var env

        var body: some View {
            content
                .fixedSize(horizontal: false, vertical: true)   // the content's own height, never squeezed into the canvas
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(IterColor.resolve("background/window", in: env))
        }
    }
}
