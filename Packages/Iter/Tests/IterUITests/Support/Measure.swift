import CoreGraphics
import SwiftUI
import Testing

@testable import IterUI

/// Renders a view the way the snapshots do and returns the frames its parts reported to a `LayoutProbe`: what was built, in points,
/// measured and not looked at. The view is laid out `size.width` wide, top-leading.
@MainActor
enum Measure {
    static func frames(_ view: some View, width: CGFloat, height: CGFloat = 1200, appearance: SnapshotAppearance = .light,
                       typeSize: DynamicTypeSize? = nil, locale: Locale = Locale(identifier: "en_US"),
                       contrast: ColorSchemeContrast = .standard) async throws -> LayoutProbe {
        try await render(view, width: width, height: height, appearance: appearance, typeSize: typeSize, locale: locale, contrast: contrast).probe
    }

    /// The same, with the image that was rendered, for tests that look at pixels.
    static func render(_ view: some View, width: CGFloat, height: CGFloat = 1200, appearance: SnapshotAppearance = .light,
                       typeSize: DynamicTypeSize? = nil, locale: Locale = Locale(identifier: "en_US"),
                       contrast: ColorSchemeContrast = .standard) async throws -> (probe: LayoutProbe, image: CGImage) {
        let probe = LayoutProbe()
        let root = view
            .frame(width: width, alignment: .topLeading)
            .coordinateSpace(name: LayoutProbe.space)
            .environment(\.iterProbe, probe)
            .frame(width: width, height: height, alignment: .topLeading)
        let image = try await Snapshot.image(root, appearance: appearance, size: CGSize(width: width, height: height), contrast: contrast,
                                             typeSize: typeSize, locale: locale)
        return (probe, image)
    }
}

extension LayoutProbe {
    /// A frame that must exist.
    func rect(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) -> CGRect {
        guard let f = frames[name] else {
            Issue.record("No frame reported for \(name). Reported: \(frames.keys.sorted())", sourceLocation: sourceLocation)
            return .zero
        }
        return f
    }
}

/// Rows of a timeline in one column, each reporting its parts under its own prefix ("r0.node", "r1.content"...), with the column's
/// dash phase set. The width is the column's.
struct PrefixedColumn<Content: View>: View {
    var width: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        Group(subviews: content) { rows in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in row.environment(\.iterProbePrefix, "r\(i).") }
            }
        }
        .timelineColumn()
        .frame(width: width, alignment: .leading)
    }
}
