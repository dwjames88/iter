import SwiftUI

/// A score on its ramp fill with its text colour chosen from the fill's luminance (DESIGN 4.1), as a dot or a tile.
/// Under Increase Contrast it gains a 1 pt ink outline (5.1). Shared by the day strip and the week grid.
struct RampFill {
    let background: Color
    let foreground: Color

    init(score: Int, in env: EnvironmentValues) {
        let dark = env.colorScheme == .dark
        func c(_ x: RGB) -> Color { Color(.sRGB, red: Double(x.red) / 255, green: Double(x.green) / 255, blue: Double(x.blue) / 255, opacity: 1) }
        background = c(IterRamp.fill(score: score, dark: dark))
        foreground = c(IterRamp.text(score: score, dark: dark))
    }
}

/// A score in a circle: the day strip's dot, 20 [16] pt.
struct RampDot: View {
    let score: Int
    let diameter: CGFloat
    @Environment(\.self) private var env

    var body: some View {
        let fill = RampFill(score: score, in: env)
        Text(score, format: .number.locale(env.locale))
            .font(IterFont.caption2.weight(.bold).monospacedDigit())
            .foregroundStyle(fill.foreground)
            .lineLimit(1)
            .fixedSize()
            // A circle for two digits; a score of 100 widens it into a capsule rather than shrinking the text below the minimum.
            .padding(.horizontal, score >= 100 ? 3 : 0)
            .frame(minWidth: diameter, minHeight: diameter)
            .background(fill.background, in: .capsule)
            .overlay {
                if env.iterContrast == .increased { Capsule().strokeBorder(IterColor.resolve("text/primary", in: env), lineWidth: IterStroke.thin) }
                else if Double(score) < IterEvent.hairlineBelowScore { Capsule().strokeBorder(IterTone.separator, lineWidth: IterStroke.hairline) }
            }
    }
}
