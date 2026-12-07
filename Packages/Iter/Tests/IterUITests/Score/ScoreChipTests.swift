import Foundation
import IterModel
import SwiftUI
import Testing

@testable import IterUI

private let utc = TimeZone(identifier: "UTC")!
private let us = Locale(identifier: "en_US")
private let gb = Locale(identifier: "en_GB")

/// A clock time on 2026-12-08 in UTC.
private func at(_ h: Int, _ m: Int) -> Date { LocalDay(year: 2026, month: 12, day: 8).at(hour: h, minute: m, in: utc) }

@MainActor
@Suite("ScoreChip")
struct ScoreChipTests {
    /// DESIGN 4.1 gives the widths at the default text size. The figures come from the design tool; the measured widths use
    /// the platform's own fonts, so they are held to within five points of them, and exactly to each other below.
    @Test func widthsAreNearTheSpecFigures() {
        #if os(macOS)
        let spec: [ScoreChip.Size: (h24: CGFloat, h12: CGFloat)] = [.compact: (48, 48), .regular: (72, 88), .large: (104, 118)]
        #else
        let spec: [ScoreChip.Size: (h24: CGFloat, h12: CGFloat)] = [.compact: (52, 52), .regular: (86, 104), .large: (124, 146)]
        #endif
        for (size, figure) in spec {
            let w24 = ScoreChipMetrics.width(size: size, timeStyle: .twentyFourHour)
            let w12 = ScoreChipMetrics.width(size: size, timeStyle: .twelveHour)
            #expect(abs(w24 - figure.h24) <= 5, "\(size) 24-hour \(w24) vs \(figure.h24)")
            #expect(abs(w12 - figure.h12) <= 5, "\(size) 12-hour \(w12) vs \(figure.h12)")
        }
    }

    @Test func aTwelveHourChipIsWiderAndACompactChipHasNoTime() {
        for size in [ScoreChip.Size.regular, .large] {
            #expect(ScoreChipMetrics.width(size: size, timeStyle: .twelveHour) > ScoreChipMetrics.width(size: size, timeStyle: .twentyFourHour) + 10)
        }
        #expect(ScoreChipMetrics.width(size: .compact, timeStyle: .twelveHour) == ScoreChipMetrics.width(size: .compact, timeStyle: .twentyFourHour))
        #expect(ScoreChipMetrics.width(size: .large, timeStyle: .twelveHour) > ScoreChipMetrics.width(size: .regular, timeStyle: .twelveHour))
        #expect(ScoreChipMetrics.width(size: .regular, timeStyle: .twelveHour) > ScoreChipMetrics.width(size: .compact, timeStyle: .twelveHour))
    }

    /// The width holds the widest time the format can show, never shortened: "10:40 AM" in the 12-hour regular chip.
    @Test func theWidthHoldsTheWidestTime() {
        for size in [ScoreChip.Size.regular, .large] {
            let widest12 = ScoreChipMetrics.timeWidth(size: size, locale: us)
            let widest24 = ScoreChipMetrics.timeWidth(size: size, locale: gb)
            let spec = ScoreChipMetrics.spec(size)
            #expect(ScoreChipMetrics.width(size: size, timeStyle: .twelveHour) >= spec.padding * 2 + widest12 + spec.gap + ScoreChipMetrics.scoreFieldWidth(size: size))
            #expect(ScoreChipMetrics.width(size: size, timeStyle: .twentyFourHour) >= spec.padding * 2 + widest24 + spec.gap + ScoreChipMetrics.scoreFieldWidth(size: size))
        }
    }

    @Test func theWidthDoesNotDependOnTheScoreOrTheTime() {
        for size in ScoreChip.Size.allCases {
            var widths = Set<CGFloat>()
            for (hour, score) in [(7, 0), (10, 7), (16, 58), (19, 100), (0, nil)] as [(Int, Int?)] {
                let chip = ScoreChip(kind: .goldenEvening, time: at(hour, 40), zone: utc, score: score, size: size).environment(\.locale, us)
                let r = ImageRenderer(content: chip)
                widths.insert(r.cgImage.map { CGFloat($0.width) } ?? 0)
            }
            #expect(widths.count == 1, "size \(size): \(widths)")
        }
    }

    @Test func theWidthGrowsWithTheTextSizeUpToAccessibility1AndStopsThere() {
        let large = ScoreChipMetrics.width(size: .regular, timeStyle: .twelveHour, dynamicTypeSize: .large)
        let xxl = ScoreChipMetrics.width(size: .regular, timeStyle: .twelveHour, dynamicTypeSize: .xxLarge)
        let a1 = ScoreChipMetrics.width(size: .regular, timeStyle: .twelveHour, dynamicTypeSize: .accessibility1)
        let a3 = ScoreChipMetrics.width(size: .regular, timeStyle: .twelveHour, dynamicTypeSize: .accessibility3)
        #if os(iOS)
        #expect(xxl > large && a1 > xxl)
        #endif
        #expect(a3 == a1, "capped at accessibility1")
    }

    @Test func clockStyleFollowsTheLocale() {
        #expect(ScoreChipMetrics.TimeStyle(locale: us) == .twelveHour)
        #expect(ScoreChipMetrics.TimeStyle(locale: gb) == .twentyFourHour)
        #expect(ScoreChipMetrics.TimeStyle(locale: us.applying(ClockFormat.twentyFourHour)) == .twentyFourHour)
        #expect(ScoreChipMetrics.TimeStyle(locale: gb.applying(ClockFormat.twelveHour)) == .twelveHour)
        #expect(ScoreChipMetrics.TimeStyle(locale: gb.applying(ClockFormat.system)) == .twentyFourHour)
    }

    @Test func symbolPerKind() {
        #expect(LightText.symbol(LightWindowKind.goldenMorning) == "sunrise.fill")
        #expect(LightText.symbol(LightWindowKind.goldenEvening) == "sunset.fill")
        #expect(LightText.symbol(LightWindowKind.blueMorning) == "sun.haze.fill")
        #expect(LightText.symbol(LightWindowKind.blueEvening) == "moon.haze.fill")
        #expect(LightText.symbol(LightWindowKind.night) == "moon.stars.fill")
    }

    @Test func scoreClampsToRange() {
        #expect(ScoreChip(kind: .night, time: at(21, 0), zone: utc, score: 140).score == 100)
        #expect(ScoreChip(kind: .night, time: at(21, 0), zone: utc, score: -3).score == 0)
    }

    @Test func oldCallersStillBuildTheNewChip() {
        let chip = ScoreChip(kind: .goldenMorning, start: at(7, 24), score: 58, zone: utc, size: .small, timeStyle: .start, isLowConfidence: true)
        #expect(chip.size == .regular && chip.state == [.lowConfidence])
        #expect(ScoreChip(kind: .goldenMorning, start: at(7, 24), score: 58, zone: utc, size: .small, timeStyle: .none).size == .compact)
        #expect(ScoreChip(kind: .goldenMorning, start: at(7, 24), score: nil, zone: utc).state.contains(.noForecast))
        #expect(ScoreChip.Size.pin == .compact)
    }
}

@MainActor
@Suite("ScoreChip words")
struct ScoreChipWordsTests {

    @Test func voiceOverSentence() {
        let chip = ScoreChip(kind: .goldenMorning, time: at(7, 24), zone: utc, score: 58, band: .good, confidence: .high, dayWord: "tomorrow")
        #expect(chip.accessibilityText(locale: us) == "Sunrise, 7:24\u{202F}AM tomorrow, score 58, Good, high confidence")
        #expect(chip.accessibilityText(locale: gb) == "Sunrise, 07:24 tomorrow, score 58, Good, high confidence")
    }

    @Test func stateWords() {
        func text(_ state: ScoreChip.State, score: Int? = 58) -> String {
            ScoreChip(kind: .goldenEvening, time: at(16, 14), zone: utc, score: score, state: state, band: .good).accessibilityText(locale: us)
        }
        #expect(text([]) == "Sunset, 4:14\u{202F}PM, score 58, Good")
        #expect(text(.lowConfidence) == "Sunset, 4:14\u{202F}PM, score 58, Good, low confidence")
        #expect(text(.stale) == "Sunset, 4:14\u{202F}PM, score 58, Good, stale")
        #expect(text(.noForecast, score: nil) == "Sunset, 4:14\u{202F}PM, No forecast")
        #expect(text(.loading, score: nil) == "Sunset, 4:14\u{202F}PM, loading the score")
    }
}

