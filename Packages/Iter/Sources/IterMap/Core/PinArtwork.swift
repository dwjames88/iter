import IterFeatures
import IterModel
import IterUI
import SwiftUI

/// The SwiftUI drawing of every pin, rendered once into a bitmap by `PinBitmapRenderer` (DESIGN.md 3.2). Pins are content: solid
/// plates, no glass, no material (G1). Wireframe 13-components is the reference. Nothing here animates and nothing reads the
/// environment: the palette arrives as a value so a cached image is for exactly one scheme and contrast.
struct PinArtwork: View {
    let content: PinContent
    let palette: PinPalette

    var body: some View {
        let stack = VStack(spacing: 0) {
            if content.hasName && content.nameAbove { nameBlock(alignment: .bottom) }
            bodyView
            if content.hasName && !content.nameAbove { nameBlock(alignment: .top) }
        }
        .padding(content.padding)
        // The two Dynamic Type sizes are fixed: the bitmap is rendered at the standard size and scaled by the 1.25 bucket.
        .dynamicTypeSize(.large)
        if let canvas = content.canvas {
            stack.frame(width: canvas.width, height: canvas.height)
        } else {
            stack
        }
    }

    @ViewBuilder private var bodyView: some View {
        switch content.kind {
        case .result(let r): ResultPlate(result: r, selected: content.isSelected, size: content.bodySize, palette: palette)
        case .saved(let symbol, let own): CirclePin(selected: content.isSelected, palette: palette, fill: own ? palette.ink : palette.accent, ring: nil) {
            Image(systemName: symbol).font(.footnote).foregroundStyle(own ? palette.casing : palette.onAccent)
        }
        case .dropped: CirclePin(selected: true, palette: palette, fill: palette.plate, ring: palette.ink, ringWidth: 2) {
            Image(systemName: "mappin").font(.footnote.weight(.bold)).foregroundStyle(palette.ink)
        }
        case .stop(let number, let role, let otherDay): CirclePin(selected: content.isSelected, palette: palette,
                                                                  fill: otherDay ? palette.inactive : palette.accent, ring: nil) {
            stopGlyph(number: number, role: role, color: otherDay ? .white : palette.onAccent)
        }
        case .cluster(let family, let count, let best): ClusterPin(family: family, count: count, best: best, palette: palette)
        case .stopCluster(let label, let otherDay): StopClusterPin(label: label, otherDay: otherDay, palette: palette)
        case .legLabel(let text, let flag, let flagText): LabelCapsule(palette: palette) {
            if let flag {
                Image(systemName: flag == .tight ? "exclamationmark.triangle" : "xmark.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(flag == .tight ? palette.warning : palette.danger)
            }
            Text(verbatim: text).font(.caption.weight(.semibold)).foregroundStyle(palette.ink)
            if let flagText { Text(verbatim: flagText).font(.caption.weight(.semibold)).foregroundStyle(flag == .doesNotFit ? palette.danger : palette.warning) }
        }
        case .legDirection(let bearing): LegArrow(bearing: Double(bearing), palette: palette)
        case .lightLabel(let text, let window): LabelCapsule(palette: palette) {
            if let window { Image(systemName: LightText.symbol(window)).font(.footnote).foregroundStyle(palette.ink) }
            Text(verbatim: text).font(.caption2.weight(.semibold)).foregroundStyle(palette.ink)
        }
        }
    }

    @ViewBuilder private func stopGlyph(number: Int, role: StopPin.Role, color: Color) -> some View {
        switch role {
        case .stop: Text(number, format: .number).font(.footnote.bold()).monospacedDigit().foregroundStyle(color)
        case .lodging: Image(systemName: "bed.double.fill").font(.footnote).foregroundStyle(color)
        case .start: Image(systemName: "house.fill").font(.footnote).foregroundStyle(color)
        }
    }

    /// The name as the pin sets it: the one place its font, alignment and line limit are written, so that a fit can measure the width
    /// the name is laid out at (`laidOutNameWidth`) on the very text the bitmap draws.
    static func nameText(_ name: String) -> some View {
        Text(verbatim: name)
            .font(.caption2.weight(.semibold))
            .multilineTextAlignment(.center)
            .lineLimit(2)
    }

    /// How wide a selected pin's name is when it is laid out in the block the bitmap reserves for it (`PinContent.nameBlock`, 160 pt):
    /// the width of its widest line, never more than the block. What a fit counts of a name, in points at the standard size.
    @MainActor static func laidOutNameWidth(_ name: String) -> CGFloat {
        let resolution: CGFloat = 4
        let renderer = ImageRenderer(content: nameText(name).dynamicTypeSize(.large))
        renderer.proposedSize = ProposedViewSize(width: PinContent.nameBlock.width, height: nil)
        renderer.scale = resolution
        guard let image = renderer.cgImage, image.width > 0 else { return PinContent.nameBlock.width }
        return min(PinContent.nameBlock.width, CGFloat(image.width) / resolution)
    }

    private func nameBlock(alignment: Alignment) -> some View {
        Self.nameText(content.name ?? "")
            .foregroundStyle(palette.ink)
            // A halo in the casing colour so the name reads over any map.
            .shadow(color: palette.casing, radius: 1).shadow(color: palette.casing, radius: 1).shadow(color: palette.casing, radius: 1)
            .frame(width: PinContent.nameBlock.width, height: PinContent.nameBlock.height - PinMetrics.nameGap, alignment: alignment)
            .padding(alignment == .top ? .top : .bottom, PinMetrics.nameGap)
    }
}

/// A result's plate with its tail: ramp fill by score, window symbol and score; selected, the time too and an ink ring.
private struct ResultPlate: View {
    let result: PinContent.Result
    let selected: Bool
    let size: CGSize
    let palette: PinPalette

    var body: some View {
        let plateHeight = size.height - PinMetrics.tail.height
        let style = result.score.map { palette.rampFill(score: $0) }
        let fill = style?.fill ?? palette.plate
        let text = style?.text ?? palette.ink
        let corner = PinMetrics.resultCorner
        VStack(spacing: -0.5) {
            ZStack(alignment: .topTrailing) {
                plate(fill: fill, text: text, corner: corner, height: plateHeight)
                if result.saved { badge.offset(x: 4, y: -4) }
            }
            tail(fill: selected ? palette.ink : fill)
        }
    }

    private func plate(fill: Color, text: Color, corner: CGFloat, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return HStack(spacing: 4) {
            if let window = result.window { Image(systemName: LightText.symbol(window)).font(.footnote).foregroundStyle(text) }
            if selected, let time = result.timeText {
                Text(verbatim: time).font(.footnote.weight(.semibold)).foregroundStyle(text).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 2)
            }
            Text(verbatim: result.score.map(String.init) ?? "–").font(.subheadline.bold()).monospacedDigit().foregroundStyle(text)
        }
        .padding(.horizontal, selected ? 8 : 6)
        .frame(width: size.width, height: height)
        .background(shape.fill(fill))
        .overlay(outline(shape))
        .background(halo(corner: corner))
    }

    /// The hairline, the low-confidence dashes, and under Increase Contrast a solid 1 pt ink outline.
    @ViewBuilder private func outline(_ shape: RoundedRectangle) -> some View {
        if result.lowConfidence {
            shape.strokeBorder(palette.ink, style: StrokeStyle(lineWidth: 1, dash: PinMetrics.lowConfidenceDash))
        } else if palette.increasedContrast {
            shape.strokeBorder(palette.ink, lineWidth: 1)
        } else {
            shape.strokeBorder(palette.hairline, lineWidth: PinMetrics.hairline)
        }
    }

    /// Unselected: a 1 pt casing halo. Selected: a 1.5 pt ink ring and a 3 pt casing outside it.
    @ViewBuilder private func halo(corner: CGFloat) -> some View {
        if selected {
            RoundedRectangle(cornerRadius: corner + PinMetrics.selectedRing, style: .continuous).fill(palette.ink)
                .padding(-PinMetrics.selectedRing)
                .background(RoundedRectangle(cornerRadius: corner + PinMetrics.selectedRing + PinMetrics.selectedHalo, style: .continuous)
                    .fill(palette.casing).padding(-(PinMetrics.selectedRing + PinMetrics.selectedHalo)))
        } else {
            RoundedRectangle(cornerRadius: corner + PinMetrics.halo, style: .continuous).fill(palette.casing).padding(-PinMetrics.halo)
        }
    }

    private func tail(fill: Color) -> some View {
        PinTail().fill(fill)
            .overlay(PinTail().stroke(selected ? palette.ink : palette.hairline, lineWidth: PinMetrics.hairline))
            .frame(width: PinMetrics.tail.width, height: PinMetrics.tail.height)
    }

    /// 13 pt ink bookmark badge at the top-trailing corner.
    private var badge: some View {
        Circle().fill(palette.ink)
            .frame(width: PinMetrics.badge, height: PinMetrics.badge)
            .overlay(Image(systemName: "bookmark.fill").resizable().scaledToFit().frame(width: 6, height: 7).foregroundStyle(palette.casing))
            .overlay(Circle().strokeBorder(palette.casing, lineWidth: 1))
    }
}

private struct PinTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// A round pin: saved place, own spot, dropped pin, trip stop.
private struct CirclePin<Glyph: View>: View {
    let selected: Bool
    let palette: PinPalette
    let fill: Color
    /// Overrides the ring (the dropped pin's 2 pt ink ring).
    let ring: Color?
    var ringWidth: CGFloat = PinMetrics.selectedRing
    @ViewBuilder let glyph: () -> Glyph

    init(selected: Bool, palette: PinPalette, fill: Color, ring: Color?, ringWidth: CGFloat = PinMetrics.selectedRing,
         @ViewBuilder glyph: @escaping () -> Glyph) {
        self.selected = selected
        self.palette = palette
        self.fill = fill
        self.ring = ring
        self.ringWidth = ringWidth
        self.glyph = glyph
    }

    var body: some View {
        let d = selected ? PinMetrics.circleSelected : PinMetrics.circle
        Circle().fill(fill)
            .frame(width: d, height: d)
            .overlay(glyph())
            .overlay { if palette.increasedContrast, ring == nil { Circle().strokeBorder(palette.ink, lineWidth: 1) } }
            .background {
                if selected || ring != nil {
                    // An ink ring and, outside it, a 3 pt casing.
                    Circle().fill(ring ?? palette.ink).padding(-ringWidth)
                        .background(Circle().fill(palette.casing).padding(-(ringWidth + PinMetrics.selectedHalo)))
                } else {
                    Circle().fill(palette.casing).padding(-PinMetrics.selectedRing)
                }
            }
    }
}

/// A cluster: a capsule with the best member's colour and the count for results; the member style with the count otherwise.
private struct ClusterPin: View {
    let family: PinContent.ClusterFamily
    let count: Int
    let best: Int?
    let palette: PinPalette

    var body: some View {
        switch family {
        case .result:
            HStack(spacing: 5) {
                Circle().fill(best.map { palette.rampFill(score: $0).fill } ?? palette.inactive)
                    .frame(width: PinMetrics.clusterDot, height: PinMetrics.clusterDot)
                    .overlay(Circle().strokeBorder(palette.hairline, lineWidth: PinMetrics.hairline))
                Text(count, format: .number).font(.subheadline.bold()).monospacedDigit().foregroundStyle(palette.ink)
            }
            .frame(width: PinMetrics.clusterCapsule.width, height: PinMetrics.clusterCapsule.height)
            .background(Capsule().fill(palette.plate))
            .overlay(Capsule().strokeBorder(palette.ink, lineWidth: PinMetrics.clusterOutline))
            .background(Capsule().fill(palette.casing).padding(-PinMetrics.halo))
        case .saved:
            Circle().fill(palette.accent)
                .frame(width: PinMetrics.clusterCircle, height: PinMetrics.clusterCircle)
                .overlay(Text(count, format: .number).font(.footnote.bold()).monospacedDigit().foregroundStyle(palette.onAccent))
                .background(Circle().fill(palette.casing).padding(-PinMetrics.selectedRing))
        }
    }
}

/// A cluster of trip stops: a capsule 32 high in the stop's style (the same fill, `footnote` bold white) that names the stops in it,
/// "3–5" or "2, 7" or "2, 5 +2", never how many, and after the numbers the symbol of a lodging or a start place in it. Its width is
/// `StopClusterLabel.capsuleWidth`, the same function the clusterer's footprint is made from.
private struct StopClusterPin: View {
    let label: StopClusterLabel
    let otherDay: Bool
    let palette: PinPalette

    var body: some View {
        let ink: Color = otherDay ? .white : palette.onAccent
        HStack(spacing: PinMetrics.stopClusterGap) {
            if !label.text.isEmpty { Text(verbatim: label.text).font(.footnote.bold()).monospacedDigit() }
            ForEach(label.symbols, id: \.self) { Image(systemName: $0).font(.footnote.bold()) }
        }
        .foregroundStyle(ink)
        .fixedSize()   // never "4, 6…": the numbers are the point
        .frame(width: label.capsuleWidth, height: PinMetrics.stopClusterHeight)
        .background(Capsule().fill(otherDay ? palette.inactive : palette.accent))
        .overlay { if palette.increasedContrast { Capsule().strokeBorder(palette.ink, lineWidth: 1) } }
        .background(Capsule().fill(palette.casing).padding(-PinMetrics.selectedRing))
    }
}

/// A capsule 22 high on a card fill with a hairline: leg labels and light-direction labels.
private struct LabelCapsule<Inner: View>: View {
    let palette: PinPalette
    @ViewBuilder let inner: () -> Inner

    init(palette: PinPalette, @ViewBuilder inner: @escaping () -> Inner) {
        self.palette = palette
        self.inner = inner
    }

    var body: some View {
        HStack(spacing: 4) { inner() }
            .padding(.horizontal, 8)
            .frame(height: PinMetrics.labelHeight)
            .background(Capsule().fill(palette.plate))
            .overlay(Capsule().strokeBorder(palette.increasedContrast ? palette.ink : palette.hairline,
                                             lineWidth: palette.increasedContrast ? 1 : PinMetrics.hairline))
            .background(Capsule().fill(palette.casing).padding(-PinMetrics.halo))
    }
}

/// The direction mark: a circle 20 on a card fill with a 1 pt ink ring and an arrowhead pointing the way the leg is driven.
private struct LegArrow: View {
    let bearing: Double
    let palette: PinPalette

    var body: some View {
        Circle().fill(palette.plate)
            .frame(width: PinMetrics.legDirection, height: PinMetrics.legDirection)
            .overlay(Circle().strokeBorder(palette.ink, lineWidth: 1))
            .overlay(ArrowHead().fill(palette.ink).frame(width: 9, height: 10).rotationEffect(.degrees(bearing)))
            .background(Circle().fill(palette.casing).padding(-PinMetrics.halo))
    }
}

/// A notched arrowhead, pointing up.
private struct ArrowHead: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.28))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
