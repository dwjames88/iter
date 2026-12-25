import CoreGraphics
import Foundation
import SwiftUI
import Testing
import IterFeatures
@testable import IterScreens

/// What one reference shows: an appearance, a clock, a text size.
struct PanelVariant: Sendable {
    var appearance: SnapshotAppearance = .light
    /// 12-hour (`en_US`) or 24-hour (`en_US@hours=h23`: the same units, the other clock).
    var is24Hour = false
    var typeSize: DynamicTypeSize?

    var locale: Locale { Locale(identifier: is24Hour ? "en_US@hours=h23" : "en_US") }
    var label: String { [appearance.rawValue, is24Hour ? "24h" : "12h", typeSize == .accessibility3 ? "ax3" : nil].compactMap { $0 }.joined(separator: "-") }

    static let light = PanelVariant()
    static let dark = PanelVariant(appearance: .dark)
    static let clock24 = PanelVariant(is24Hour: true)
    static let ax3 = PanelVariant(typeSize: .accessibility3)
}

/// The screens' references: `Design/snapshots/redesign/screens/<name>-<variant>[-ios].png`. A comparison is the default; a missing
/// reference is a failure, not a recording; `ITER_SNAPSHOT_RECORD=1` records. `ITER_PANEL_REPO` names the repository when the test is run
/// from a copy of this file (the iOS run's scratch package) whose own path says nothing about it.
@MainActor
enum PanelSnapshot {
    static var repoRoot: URL {
        if let path = ProcessInfo.processInfo.environment["ITER_PANEL_REPO"] { return URL(fileURLWithPath: path, isDirectory: true) }
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<10 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Design").path), FileManager.default.fileExists(atPath: dir.appendingPathComponent("Packages").path) { return dir }
            dir.deleteLastPathComponent()
        }
        return FileManager.default.temporaryDirectory
    }

    /// The trip inspector's page as its host draws it. On the Mac that is `PanelRoot.macInspector`, the one place the host (`TripInspector`) and the references both read; the iPad's
    /// inspector is not the Mac's and keeps the plain sidebar root.
    static func inspectorRoot(_ f: PanelFixture, models: PanelModels? = nil) -> some View {
        #if os(macOS)
        PanelRoot.macInspector(models: models ?? f.models, level: f.navigator.top ?? .home)
        #else
        // The iPad's inspector is a column of a regular-width window: its size class is regular however narrow the column (the render's own hosting says compact).
        PanelRoot(models: models ?? f.models, presentation: .sidebar, showsBars: true, closesTrip: true).environment(\.horizontalSizeClass, .regular)
        #endif
    }

    static var folder: URL { repoRoot.appendingPathComponent("Design/snapshots/redesign/screens", isDirectory: true) }
    static var isRecording: Bool { ProcessInfo.processInfo.environment["ITER_SNAPSHOT_RECORD"] == "1" }

    static func url(name: String, variant: PanelVariant) -> URL { folder.appendingPathComponent("\(name)-\(variant.label)\(Snapshot.suffix).png") }

    /// Draws `view` in `size` once per variant and compares each with its reference. The view is placed at the top-leading corner of a canvas
    /// of exactly `size`; what is taller is cut at the bottom, so a test sizes the canvas to the sheet, the column or the card it draws.
    static func assertMatches(_ view: some View, name: String, size: CGSize, variants: [PanelVariant] = [.light], tolerance: ImageDiff = ImageDiff(),
                              sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for variant in variants {
            let staged = view
                .environment(\.locale, variant.locale)
                .transformEnvironment(\.dynamicTypeSize) { if let size = variant.typeSize { $0 = size } }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
            let actual = try await Snapshot.image(staged, appearance: variant.appearance, size: size)
            let url = url(name: name, variant: variant)
            if isRecording {
                try Snapshot.write(actual, to: url)
                print("Snapshot: recorded \(url.path)")
                continue
            }
            guard let reference = PNG.image(at: url) else {
                Issue.record("No reference for \(name)-\(variant.label) at \(url.path). Record with ITER_SNAPSHOT_RECORD=1.", sourceLocation: sourceLocation)
                continue
            }
            let result = tolerance.compare(actual, reference)
            result.reportCount("\(name)-\(variant.label)")
            // ITER_SNAPSHOT_REPORT=1 prints the measured difference of every reference, passed or not: how far from the tolerance each one is.
            if ProcessInfo.processInfo.environment["ITER_SNAPSHOT_REPORT"] != nil { print("snapshot-diff \(name)-\(variant.label): \(result.summary)") }
            if result.passed { continue }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("IterSnapshotFailures/\(name)-\(variant.label)-\(UUID().uuidString.prefix(8))", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? Snapshot.write(actual, to: dir.appendingPathComponent("actual.png"))
            try? Snapshot.write(reference, to: dir.appendingPathComponent("reference.png"))
            if let diff = result.diffImage { try? Snapshot.write(diff, to: dir.appendingPathComponent("diff.png")) }
            Issue.record("Snapshot \(name)-\(variant.label) differs from reference: \(result.summary). Files in \(dir.path)", sourceLocation: sourceLocation)
        }
    }
}

private final class HeightBox: @unchecked Sendable { var value: CGFloat = 0 }

extension PanelSnapshot {
    /// The height the Go tray reports at `width` (`GoTrayHeightKey`, capped at 280): the screen is drawn once, tall, and its measurement read.
    static func goTrayHeight(_ view: some View, width: CGFloat) async throws -> CGFloat {
        let box = HeightBox()
        _ = try await Snapshot.image(view.onPreferenceChange(GoTrayHeightKey.self) { box.value = $0 }, appearance: .light, size: CGSize(width: width, height: 700))
        return box.value
    }
}

extension PanelSnapshot {
    /// The height `view` takes at `width`: drawn once, and its size read.
    static func height(_ view: some View, width: CGFloat) async throws -> CGFloat {
        let box = HeightBox()
        _ = try await Snapshot.image(view.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { box.value = $0 }, appearance: .light, size: CGSize(width: width, height: 1200))
        return box.value
    }
}

/// The sizes a screen is drawn at: on a phone the sheet's width and the height each detent gives it (the sheet's own surface is the shell's,
/// so the canvas holds the panel's content only); on the Mac the sidebar column, the inspector and the floating card.
enum PanelSize {
    #if os(iOS)
    static let widths: [CGFloat] = [402, 375]
    /// The small detent is the system's inset pill, `.height(76)` at the default size (R2), not wireframe 01's old 104 pt card.
    static func height(_ detent: PanelDetent, width: CGFloat) -> CGFloat {
        switch detent {
        case .small: 76
        case .medium: width == 402 ? 437 : 406
        case .large: width == 402 ? 780 : 718
        }
    }
    static let presentation = PanelPresentation.sheet
    /// The phone's shell passes `showsBars: false` and draws the system's Back and Share itself, so a card is recorded without the Panel's own bar.
    static let cardBar = false
    #else
    static let widths: [CGFloat] = [300]
    static func height(_ detent: PanelDetent, width: CGFloat) -> CGFloat {
        switch detent {
        case .small: 104
        case .medium: 520
        case .large: 760
        }
    }
    static let presentation = PanelPresentation.sidebar
    /// The Mac's docked card and inspector draw the Panel's own bar: Back and Share, no Close (R3).
    static let cardBar = true
    #endif
    /// The trip inspector: 400 on an iPad, 440 on the Mac.
    static var inspector: CGFloat {
        #if os(iOS)
        400
        #else
        440
        #endif
    }
    /// The Mac's floating place card: 360 wide.
    static let card: CGFloat = 360
}
