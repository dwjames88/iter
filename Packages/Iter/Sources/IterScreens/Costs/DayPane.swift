import IterCosts
import IterFeatures
import IterModel
import IterUI
import SwiftUI

/// One day of a trip (DESIGN 2.5 Day pane; frames 15 and 20): its title and date, where it runs from and to, then its figures as two
/// rows of four pairs (Leave, Arrive, Driving, Distance / Stops, Fuel, Lodging, Day total), a Gas price line only where the day's legs
/// need one, and its flags. A day's distance and timing are read without opening anything. The schedule's instants are put into words
/// here, in the environment's clock and with the zone where it is not the device's (`CostsFormat`); every other figure is the model's text.
///
/// With `onSelectDay` it is Summary's pane (2.12, 9): a module that is one button, read "Day 2, Sunday, June 13", then the day's figures
/// as its value, then where it takes him, "Shows Day 2 in the trip". It shows that it opens with the chevron the Costs bar's Summary row
/// draws, trailing on its title's line, so the way into Summary and the way out of it to a day carry one sign. The trip's own pane opens
/// nothing and draws none.
struct DayPane: View {
    /// DESIGN 2.5: "title 24 [18] high".
    #if os(macOS)
    static let titleHeight: CGFloat = 18
    #else
    static let titleHeight: CGFloat = 24
    #endif

    let schedule: DayScheduleFacts
    let costs: DayCostValues
    let deviceZone: TimeZone
    /// The device's today: a date in another year carries its year (6.1 Date).
    let today: LocalDay
    var onSelectDay: (() -> Void)?
    /// With no costs store (a live container) the pane is the schedule's half alone: the route line, Leave, Arrive, Driving, Distance, Stops and the schedule's flags,
    /// with no Fuel, Lodging or Day total pair (no dash stands for one) and no Gas price line. `costs` then carries the day's driving and distance only.
    let showsCosts: Bool
    var showsTitle = true
    /// Moves the stop count (and any skipped count) to the end of the route line and leaves the Stops pair out of the grid (Mac day page).
    var stopsInRoute = false
    /// Leaves unknown cost pairs (Fuel, Lodging, Day total when "–") out of the grid; schedule pairs keep dashes while drives load (Mac day page).
    var omitsUnknownCosts = false
    /// Draws note-role flags (e.g. "Drives estimated") inside the pane; set false when the day page places the note beside the Moon caption under the light bar.
    var showsNoteFlags = true

    @Environment(\.locale) private var locale

    init(_ schedule: DayScheduleFacts, _ costs: DayCostValues, deviceZone: TimeZone, today: LocalDay, onSelectDay: (() -> Void)? = nil, showsCosts: Bool = true) {
        self.schedule = schedule
        self.costs = costs
        self.deviceZone = deviceZone
        self.today = today
        self.onSelectDay = onSelectDay
        self.showsCosts = showsCosts
    }

    /// What the pane draws in `locale`'s clock.
    func values(locale: Locale) -> DayPaneValues {
        var values = CostsFormat.dayPane(schedule, costs, deviceZone: deviceZone, today: today, locale: locale)
        if !showsCosts {
            let costLabels: Set<String> = [costs.fuel.label, costs.lodging.label, costs.dayTotal.label]
            values.facts.removeAll { costLabels.contains($0.label) }
            values.gasLine = nil
        }
        if stopsInRoute {
            var parts = [values.route].compactMap { $0 }
            if schedule.stops > 0 { parts.append(InflectedCount.stops(schedule.stops, locale: locale)) }
            if schedule.skipped > 0 { parts.append(CostsWords.skipped(schedule.skipped.formatted(.number.locale(locale)))) }
            values.route = parts.isEmpty ? nil : parts.joined(separator: " · ")
            values.facts.removeAll { $0.label == CostsWords.stops }
        }
        if omitsUnknownCosts {
            let costLabels: Set<String> = [costs.fuel.label, costs.lodging.label, costs.dayTotal.label]
            values.facts.removeAll { costLabels.contains($0.label) && $0.value == CostsText.unknown }
        }
        if !showsNoteFlags {
            values.flags.removeAll { $0.role == nil }
        }
        return values
    }

    var body: some View {
        let pane = values(locale: locale)
        if let onSelectDay {
            Button(action: onSelectDay) {
                IterUI.ModuleCard { content(pane, opens: true) }
                    .iterFocusRing(cornerRadius: IterRadius.module)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pane.spoken)
            .accessibilityValue(pane.spokenFigures)
            .accessibilityHint(pane.hint)
            .accessibilityAddTraits(.isButton)
            .iterProbe("dayPane.button")
        } else {
            content(pane, opens: false)
        }
    }

    private func content(_ pane: DayPaneValues, opens: Bool) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            VStack(alignment: .leading, spacing: 0) {
                if opens {
                    HStack(spacing: IterSpace.sm) {
                        title(pane)
                        Spacer(minLength: IterSpace.sm)
                        Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(IterText.tertiary)
                            .accessibilityHidden(true)
                            .iterProbe("dayPane.chevron")
                    }
                } else if showsTitle {
                    title(pane)
                }
                if let route = pane.route {
                    Text(route).font(IterFont.subheadline).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            FactPairs(pane.facts, columns: 4, inAButton: opens)
            if let gasLine = pane.gasLine { GasPriceLine(gasLine) }
            if !pane.flags.isEmpty {
                VStack(alignment: .leading, spacing: IterSpace.xs) {
                    ForEach(Array(pane.flags.enumerated()), id: \.offset) { flagLine($0.element) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Day 2 · Sun, Jun 13", read "Day 2, Sunday, June 13" as the pane's header.
    private func title(_ pane: DayPaneValues) -> some View {
        Text(pane.title).font(IterFont.headline).foregroundStyle(IterText.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: Self.titleHeight, alignment: .leading)
            .accessibilityLabel(pane.spoken)
            .accessibilityAddTraits(.isHeader)
    }

    /// A flag is read as its word, with its one line after it (9): one element, its sentence from the values.
    private func flagLine(_ flag: DayPaneValues.Flag) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let role = flag.role {
                StatusLabel(role: role, title: flag.title)
            } else {
                Text(flag.title).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let detail = flag.detail {
                // Set past the flag's symbol, under its word: the symbol is drawn hidden in the flag's own font, so the indent is its width.
                HStack(alignment: .firstTextBaseline, spacing: IterSpace.xs) {
                    if let role = flag.role {
                        Image(systemName: role.symbol).font(IterFont.footnoteSemibold).hidden().accessibilityHidden(true)
                    }
                    Text(detail).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(flag.spoken)
    }
}

#Preview("Montana, day 2 (frame 15)") {
    CostsPreviewValues.montana.pane(1).padding().frame(width: 402)
}

#Preview("Montana, day 1") {
    CostsPreviewValues.montana.pane(0).padding().frame(width: 402)
}

#Preview("Mixed, day 2: Gas prices, 2 sources (frame 20)") {
    CostsPreviewValues.mixed.pane(1).padding().frame(width: 402)
}

#Preview("Mixed, day 1: one source named") {
    CostsPreviewValues.mixed.pane(0).padding().frame(width: 402)
}

#Preview("Sample Thursday: no place to stay, drives estimated") {
    CostsPreviewValues.sample.pane(2).padding().frame(width: 402)
}

#Preview("A leg with no price") {
    CostsPreviewValues.partlyPriced.pane(1).padding().frame(width: 402)
}

#Preview("A drive loading") {
    CostsPreviewValues.drivesLoading.pane(1).padding().frame(width: 402)
}

#Preview("Every flag") {
    CostsPreviewValues.everyFlag().pane(1).padding().frame(width: 402)
}

#Preview("24-hour clock") {
    CostsPreviewValues.montana.pane(1).padding().frame(width: 402).environment(\.locale, Locale(identifier: "en_US@hours=h23"))
}

#Preview("In Summary: one button") {
    CostsPreviewValues.montana.pane(1, onSelectDay: {}).padding().frame(width: 402)
}
