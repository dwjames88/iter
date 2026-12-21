import SwiftUI

/// Cloud cover by height: three rows, each a label, an 8 pt bar and a percentage (DESIGN 4.6). High, mid, then low, top to
/// bottom, as the sky is. No data for a layer: an empty bar and "–".
public struct CloudBars: View {
    public struct Layer: Identifiable, Hashable, Sendable {
        public enum Height: Int, Sendable, CaseIterable { case high, mid, low }
        public var id: Int { height.rawValue }
        public var height: Height
        /// 0...1, or nil with no data.
        public var fraction: Double?

        public init(_ height: Height, _ fraction: Double?) {
            self.height = height
            self.fraction = fraction
        }
    }

    public let layers: [Layer]

    @Environment(\.locale) private var locale
    @Environment(\.self) private var env
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(high: Double?, mid: Double?, low: Double?) {
        layers = [Layer(.high, high), Layer(.mid, mid), Layer(.low, low)]
    }

    private func label(_ h: Layer.Height) -> String {
        switch h {
        case .high: String(localized: "High cloud", bundle: .module, locale: locale, comment: "Cloud cover label: high clouds")
        case .mid: String(localized: "Mid cloud", bundle: .module, locale: locale, comment: "Cloud cover label: mid-level clouds")
        case .low: String(localized: "Low cloud", bundle: .module, locale: locale, comment: "Cloud cover label: low clouds")
        }
    }

    private func token(_ h: Layer.Height) -> String {
        switch h { case .high: "cloud/high"; case .mid: "cloud/mid"; case .low: "cloud/low" }
    }

    public var body: some View {
        if typeSize >= .accessibility1 { stacked } else { grid }
    }

    /// From `accessibility1` each layer is its label and percentage over its bar, so no word is cut.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(layers) { layer in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(label(layer.height)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                        Spacer(minLength: 8)
                        Text(layer.fraction.map { NumberText.percent($0, locale: locale) } ?? "–")
                            .font(IterFont.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
                    }
                    bar(layer).frame(height: 8).iterProbe("cloud.track.\(layer.height.rawValue)")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(label(layer.height)), \(layer.fraction.map { NumberText.percent($0, locale: locale) } ?? String(localized: "no data", bundle: .module, locale: locale, comment: "VoiceOver: no value"))")
            }
        }
    }

    /// The percentage's own type: footnote semibold with tabular digits.
    private static let valueToken = TypographyToken("cloud/value", .footnote, .semibold, .standard, monoDigits: true, mac: .init(.footnote, .semibold),
                                                    "A cloud-cover percentage.")

    /// The value column is one width, sized for "100%": every track is the same length, whether its row has a percentage or a dash.
    private var valueWidth: CGFloat {
        ceil(FontMeasure.width(NumberText.percent(1, locale: locale), token: Self.valueToken, dynamicTypeSize: typeSize))
    }

    private func value(_ layer: Layer) -> some View {
        Text(layer.fraction.map { NumberText.percent($0, locale: locale) } ?? "–")
            .font(IterFont.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
            .fixedSize()
            .frame(width: valueWidth, alignment: .trailing)
    }

    private var grid: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            ForEach(layers) { layer in
                GridRow {
                    Text(label(layer.height)).font(IterFont.footnote).foregroundStyle(IterText.secondary).lineLimit(1)
                    bar(layer).frame(height: 8).frame(minWidth: 48).iterProbe("cloud.track.\(layer.height.rawValue)")
                    value(layer)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(label(layer.height)), \(layer.fraction.map { NumberText.percent($0, locale: locale) } ?? String(localized: "no data", bundle: .module, locale: locale, comment: "VoiceOver: no value"))")
            }
        }
    }

    private func bar(_ layer: Layer) -> some View {
        let fill = IterColor.resolve(token(layer.height), in: env)
        let ink = IterColor.resolve("text/primary", in: env)
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(IterColor.resolve("background/control", in: env))
                // As displayed: a value that reads "0%" leaves the track empty; one that reads 1% or more keeps its bar.
                if let f = layer.fraction, Int((f * 100).rounded(.toNearestOrEven)) > 0 {
                    // The cloud tokens are pale by design; a 1 pt secondary-ink outline keeps the amount readable at 3:1.
                    let w = max(8, g.size.width * min(f, 1))
                    Capsule().fill(fill).frame(width: w)
                    Capsule().strokeBorder(IterColor.resolve("text/secondary", in: env), lineWidth: IterStroke.thin).frame(width: w)
                }
                Capsule().strokeBorder(env.iterContrast == .increased ? ink : IterColor.resolve("text/tertiary", in: env), lineWidth: env.iterContrast == .increased ? IterStroke.thin : IterStroke.hairline)
            }
        }
    }
}
