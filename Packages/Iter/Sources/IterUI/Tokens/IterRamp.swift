import Foundation

/// The Light Index colour ramp, as plain numbers. The fill is a continuous function of the score (0 to 100): linear
/// interpolation in sRGB between the `light/ramp/*` stops (0, 25, 50, 75, 100) of the appearance. The text on it is chosen
/// from the fill's luminance (`textTone`). Pure, so tests can check any score.
public enum IterRamp {
    public static let stopScores = [0, 25, 50, 75, 100]

    public static func clamp(_ score: Int) -> Int { min(max(score, 0), 100) }
    public static func clamp(_ score: Double) -> Double { score.isNaN ? 0 : min(max(score, 0), 100) }

    /// The stop token's colour in the given appearance. `score` must be one of `stopScores`.
    public static func stop(_ score: Int, dark: Bool) -> RGB {
        let t = TokenValues.color("light/ramp/\(score)")
        return dark ? t.darkRGB : t.lightRGB
    }

    /// The ramp fill: scores outside 0...100 clamp, stops return exactly the stop colour, between stops the channels mix
    /// linearly (each rounded to the nearest 8-bit value).
    public static func fill(score: Double, dark: Bool) -> RGB {
        let s = clamp(score)
        let i = min(Int(s / 25), 3)
        let (a, b) = (stop(stopScores[i], dark: dark), stop(stopScores[i + 1], dark: dark))
        let t = (s - Double(stopScores[i])) / 25
        func mix(_ x: Int, _ y: Int) -> Int { Int((Double(x) + (Double(y) - Double(x)) * t).rounded()) }
        return RGB(red: mix(a.red, b.red), green: mix(a.green, b.green), blue: mix(a.blue, b.blue))
    }

    public static func fill(score: Int, dark: Bool) -> RGB { fill(score: Double(score), dark: dark) }

    /// Which colour the text on a fill takes (DESIGN 4.1). Chosen from the fill's relative luminance, in both appearances:
    /// ink from 0.21 up; black from 0.179 to 0.21, where neither ink nor white reaches 4.5:1; white below 0.179.
    public enum TextTone: Sendable, Hashable { case ink, onBright, inverse }

    public static let inkLuminance = 0.21
    public static let brightLuminance = 0.179

    public static func textTone(fillLuminance l: Double) -> TextTone {
        if l >= inkLuminance { return .ink }
        if l >= brightLuminance { return .onBright }
        return .inverse
    }

    public static func textTone(score: Double, dark: Bool) -> TextTone {
        textTone(fillLuminance: fill(score: score, dark: dark).relativeLuminance)
    }

    /// Text, score and symbol colour on the fill at this score.
    public static func text(score: Double, dark: Bool) -> RGB {
        let name = switch textTone(score: score, dark: dark) {
        case .ink: "light/rampText/ink"
        case .onBright: "light/rampText/onBright"
        case .inverse: "light/rampText/inverse"
        }
        let token = TokenValues.color(name)
        return dark ? token.darkRGB : token.lightRGB
    }

    public static func text(score: Int, dark: Bool) -> RGB { text(score: Double(score), dark: dark) }

    /// Fills below this score are too close to the ground to read as a shape and get a separator hairline.
    public static var hairlineBelowScore: Double { TokenValues.dimension("event/hairlineBelowScore") }
}
