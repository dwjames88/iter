import Foundation
import IterCosts
import IterFeatures
import IterModel
import IterUI
import SwiftUI

/// Go ▸ Tonight (DESIGN 7.1, R11-5, R12-5): one row under the title, tonight's stay as booked, "Lodge at Whitefish Lake · WF-2231 · $189.00"
/// or "… · WF-2231 · 3 nights · $567.00" (the booking, even past the trip's end: the Day pane's Lodging and Summary show the in-trip share,
/// on purpose), an unpriced stay by its name alone, and the plan's arrival there trailing; on a night with no stay "No place to stay", in the
/// Day pane's words and look. The arrival reads "Arrive about 3:14 PM" when it is an estimate (a flexible stop timed forward, 4.4), as the
/// Day pane's Arrive pair reads for the same day. The builder is the trip-cost model's
/// (`TripCostsModel.tonight(dayIndex:arrival:arrivalZone:arrivalIsAbout:)`), the one the
/// Next Trip card's night line shares; on the last day with no stay it gives nil and the host shows no module.
///
/// With `onOpenStay` the whole module is one button that opens the stop's card at its Stay module (the host's), and says so where it can be
/// seen: a trailing chevron, drawn as Go's own rows that open something draw it, and the hint "Opens the stay". A night with no stay opens nothing
/// and shows no chevron (Find a Place to Stay is phase 3's).
struct TonightModule: View {
    let value: TonightValue
    /// The device's zone and day: the arrival carries its zone's abbreviation where that clock differs, and its weekday on another date
    /// (6.1, `CostsFormat.time`).
    let deviceZone: TimeZone
    let today: LocalDay
    let onOpenStay: (() -> Void)?

    @Environment(\.locale) private var locale

    init(_ value: TonightValue, deviceZone: TimeZone, today: LocalDay, onOpenStay: (() -> Void)? = nil) {
        self.value = value
        self.deviceZone = deviceZone
        self.today = today
        self.onOpenStay = onOpenStay
    }

    /// "Arrive about 3:14 PM", "Arrive 2:54 PM"; nil when the plan has no arrival there.
    func arrival(locale: Locale) -> String? {
        value.arrival.map {
            CostsWords.tonightArrival(CostsFormat.time($0, zone: value.arrivalZone, deviceZone: deviceZone, paneDay: today, today: today, locale: locale),
                                      isAbout: value.arrivalIsAbout)
        }
    }

    /// What VoiceOver reads, one element (DESIGN 9): "Tonight. Lodge at Whitefish Lake · WF-2231 · $189.00. Arrive about 3:14 PM".
    func spoken(locale: Locale) -> String {
        CostsWords.sentences([value.title, value.booking ?? CostsWords.noPlaceToStay, arrival(locale: locale)].compactMap { $0 })
    }

    var opensStay: Bool { onOpenStay != nil && !value.noPlaceToStay }

    /// What VoiceOver adds after the sentence when the module opens the stay; the button's hint.
    var hint: String? { opensStay ? CostsWords.tonightOpensTheStay : nil }

    var body: some View {
        if let onOpenStay, opensStay {
            Button(action: onOpenStay) {
                card.iterFocusRing(cornerRadius: IterRadius.module).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .iterProbe("go.tonight")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(locale: locale))
            .accessibilityHint(hint ?? "")
            .accessibilityAddTraits(.isButton)
        } else {
            card
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(locale: locale))
        }
    }

    private var card: some View {
        IterUI.ModuleCard(title: value.title) {
            let arriving = self.arrival(locale: locale)
            HStack(alignment: .center, spacing: IterSpace.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                        stay.fixedSize()
                        Spacer(minLength: IterSpace.sm)
                        if let arriving { arrivalText(arriving) }
                    }
                    VStack(alignment: .leading, spacing: IterSpace.xxs) {
                        stay
                        if let arriving { arrivalText(arriving) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if opensStay {
                    Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(IterColor.textTertiary).accessibilityHidden(true)
                        .iterProbe("go.tonight.chevron")
                }
            }
        }
    }

    @ViewBuilder private var stay: some View {
        if let booking = value.booking {
            Text(booking).font(IterFont.subheadline).foregroundStyle(IterText.primary).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        } else if value.noPlaceToStay {
            StatusLabel(role: .warning, title: CostsWords.noPlaceToStay)
        }
    }

    private func arrivalText(_ text: String) -> some View {
        Text(text).font(IterFont.subheadline).foregroundStyle(IterText.secondary).monospacedDigit().fixedSize()
    }
}

/// Words only Go's Tonight uses.
extension CostsWords {
    /// "Arrive about 3:14 PM" or "Arrive 2:54 PM": the plan's arrival at tonight's stay, an estimate as "about 3:14 PM" (`aboutTime`).
    static func tonightArrival(_ time: String, isAbout: Bool) -> String { "\(arrive) \(isAbout ? aboutTime(time) : time)" }
    /// VoiceOver's hint on Tonight when it opens the stay.
    static let tonightOpensTheStay = "Opens the stay"
}

// MARK: - The states the previews and references draw

/// Tonight on the Montana sample (SAMPLE-DATA 6) as its trip-cost model builds it, at day 1's arrival at the lodge (about 3:14 PM: the
/// lodge is flexible, timed forward), and on Canyon Country's Thursday (2.5, Nights; an exact 2:54 PM). Every value is the model's, given
/// the day's facts as a host gives them (`DayScheduleFacts.arrive`, `.arriveZone`, `.arriveIsAbout`).
@MainActor
enum TonightSamples {
    /// Montana's first day: the device on Mountain time.
    nonisolated static let today = LocalDay(year: 2027, month: 6, day: 12)
    nonisolated static let deviceZone = CostsSettingsSample.zone

    /// "Lodge at Whitefish Lake · WF-2231 · $189.00", "Arrive about 3:14 PM".
    static func whitefish() -> TonightValue? { montanaNight(.montanaLoop()) }
    /// The lodge booked for 3 nights at $567.00 on a 2-day trip: the booking, "… · WF-2231 · 3 nights · $567.00".
    static func threeNights() -> TonightValue? { montanaNight(.stay(nights: 3, totalCents: 56_700)) }
    /// No total typed: "Lodge at Whitefish Lake · WF-2231".
    static func unpriced() -> TonightValue? { montanaNight(.stay(totalCents: nil)) }

    /// Canyon Country's Thursday, a night with no stay: "No place to stay", the plan's arrival 2:54 PM.
    static func noPlaceToStay() -> (value: TonightValue?, today: LocalDay) {
        let canyon = CostsPreviewData.canyonCountryCosts(), now = canyon.now
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }), regional: .seeded([]), now: { now },
                                   timeZone: deviceZone, locale: CostsSettingsSample.english, unit: .miles)
        model.update(canyon.basis)
        let thursday = canyon.thursday
        return (model.tonight(dayIndex: thursday.dayIndex, arrival: thursday.arrive, arrivalZone: thursday.arriveZone,
                              arrivalIsAbout: thursday.arriveIsAbout), thursday.date)
    }

    private static func montanaNight(_ sample: CostsSettingsSample) -> TonightValue? {
        let day = sample.montana.schedule[0]
        return sample.costs.tonight(dayIndex: day.dayIndex, arrival: day.arrive, arrivalZone: day.arriveZone, arrivalIsAbout: day.arriveIsAbout)
    }
}

#Preview("Priced") {
    if let value = TonightSamples.whitefish() {
        TonightModule(value, deviceZone: TonightSamples.deviceZone, today: TonightSamples.today, onOpenStay: {}).padding().frame(width: 440)
    }
}

#Preview("Three nights, past the trip's end") {
    if let value = TonightSamples.threeNights() {
        TonightModule(value, deviceZone: TonightSamples.deviceZone, today: TonightSamples.today, onOpenStay: {}).padding().frame(width: 375)
    }
}

#Preview("Unpriced: the name alone") {
    if let value = TonightSamples.unpriced() {
        TonightModule(value, deviceZone: TonightSamples.deviceZone, today: TonightSamples.today, onOpenStay: {}).padding().frame(width: 440)
    }
}

#Preview("No place to stay") {
    let none = TonightSamples.noPlaceToStay()
    if let value = none.value {
        TonightModule(value, deviceZone: TonightSamples.deviceZone, today: none.today).padding().frame(width: 440)
    }
}
